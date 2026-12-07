// compose.cpp
//
// Phase 17 M3a: layer composition and global post-processing (spec 7.3-7.6, 6.7, 9.3, 10.4, 13.1).
// Phase 17 M4: split into ComposeLayers, BlendPoses and PostProcess (ruling I4); Compose calls the two halves.
//
// ComposeLayers: one parent-first sweep over the model joints (regions in 5.1 order, parents first) builds the raw
// pose and its globals together: each joint starts from neutral N, takes its layers (primaries, then accents, in a
// canonical order) using its parent's FINAL global, then intensity (per layer), then its joint limit, and only then
// its own global is computed. PostProcess: the speed limit and the smoothing run per joint on the local poses, as a
// chain of two filters: a rate limiter (its own state) followed by a low-pass toward the limiter's output.

#include "dance/compose.h"
#include "dance/frame.h"
#include <cmath>
#include <utility>

namespace dance {

namespace {

bool FiniteQ(const Quat& q) { return std::isfinite(q.x) && std::isfinite(q.y) && std::isfinite(q.z) && std::isfinite(q.w); }
bool FiniteV(const Vec3& v) { return std::isfinite(v.x) && std::isfinite(v.y) && std::isfinite(v.z); }
bool FiniteJ(const JointPose& j) { return FiniteV(j.t) && FiniteQ(j.r) && FiniteV(j.s); }

bool SameQ(const Quat& a, const Quat& b) { return a.x == b.x && a.y == b.y && a.z == b.z && a.w == b.w; }
bool SameV(const Vec3& a, const Vec3& b) { return a.x == b.x && a.y == b.y && a.z == b.z; }
bool SameJ(const JointPose& a, const JointPose& b) { return SameV(a.t, b.t) && SameQ(a.r, b.r) && SameV(a.s, b.s); }
bool IsIdentity(const Quat& q) { return q.x == 0.f && q.y == 0.f && q.z == 0.f && q.w == 1.f; }

float Clamp01(float v) { return v > 0.f ? (v < 1.f ? v : 1.f) : 0.f; }   // NaN -> 0
float Clampf(float v, float lo, float hi) { return v < lo ? lo : (v > hi ? hi : v); }

Vec3 LerpV(const Vec3& a, const Vec3& b, float t)
{
    if (SameV(a, b)) return a;
    return Vec3{ a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, a.z + (b.z - a.z) * t };
}

Quat BlendQ(const Quat& a, const Quat& b, float t)
{
    if (t <= 0.f || SameQ(a, b)) return a;
    if (t >= 1.f) return b;
    return Slerp(a, b, t);
}

// A character-space track delta scaled by weight * intensity e (7.4 steps 2 and 4). slerp(I, delta, e) scales the
// delta's SHORTEST arc, so a delta that passes 180 degrees (a dance turn) flips its axis there and the scaled pose
// jumps by 360 * (1 - e): a full turn at e = 0.5 turns a quarter, snaps to the other side and unwinds back to the start
// facing (AIST spike, user report). Here the angle th (0..180) maps to th * (e + (1 - e) * smoothstep((th - 90) / 90)):
// exactly the slerp up to 90 degrees, then a monotonic ramp that reaches the full angle at 180, where both axis
// directions give the same rotation, so the result is continuous through the half turn.
Quat ScaleDelta(const Quat& dIn, float e)
{
    if (e >= 1.f) return dIn;
    if (!(e > 0.f)) return QuatIdentity();
    Quat d = dIn;
    if (d.w < 0.f) d = Quat{ -d.x, -d.y, -d.z, -d.w };
    const float sn = std::sqrt(d.x * d.x + d.y * d.y + d.z * d.z);
    if (sn < 1e-7f) return QuatIdentity();
    const float th = 2.f * std::atan2(sn, d.w);                      // 0..pi
    float v = (th - 1.5707963f) / 1.5707963f;
    v = v < 0.f ? 0.f : (v > 1.f ? 1.f : v);
    const float f = th * (e + (1.f - e) * v * v * (3.f - 2.f * v));
    const float k = std::sin(0.5f * f) / sn;
    return Quat{ d.x * k, d.y * k, d.z * k, std::cos(0.5f * f) };
}

// row-major 3x3 times v
Vec3 Mul3(const float m[9], const Vec3& v)
{
    return Vec3{ m[0] * v.x + m[1] * v.y + m[2] * v.z, m[3] * v.x + m[4] * v.y + m[5] * v.z,
                 m[6] * v.x + m[7] * v.y + m[8] * v.z };
}

void CopyPose(const Pose& from, Pose* to, int n)
{
    for (int k = 0; k < n; k++) to->local[k] = from.local[k];
}

// canonical layer order (7.3): primaries before accents; outgoing layers (7.5 rule 8) first; then by motion, regions,
// weight, time
bool Before(const ActiveLayer& a, const ActiveLayer& b)
{
    if (a.accent != b.accent) return !a.accent;
    if (a.outgoing != b.outgoing) return a.outgoing;
    if (a.motion != b.motion) return a.motion < b.motion;
    if (a.regionMask != b.regionMask) return a.regionMask < b.regionMask;
    if (a.weight != b.weight) return a.weight < b.weight;
    if (a.count != b.count) return a.count < b.count;
    const double ta = a.clip ? a.clip->Time() : 0.0, tb = b.clip ? b.clip->Time() : 0.0;
    if (ta != tb) return ta < tb;
    if (a.span != b.span) return a.span < b.span;
    return !a.stretch && b.stretch;
}

void HashIn(size_t* h, size_t v) { *h = (*h ^ v) * (size_t)16777619u + (size_t)0x9e3779b9u; }

// the clip motion's declared regions as a mask; a hand-made clip motion without regions covers every region
unsigned ClipRegionMask(const Motion& m)
{
    if (m.regions.empty()) return kAllRegions;
    unsigned mask = 0;
    for (Region r : m.regions)
        if ((int)r >= 0 && (int)r < (int)Region::Count) mask |= RegionBit(r);
    return mask;
}

}  // namespace

unsigned LayerRegionMask(const Registry& reg, const Motion& m, const Layer& l)
{
    (void)reg;
    unsigned mask = 0;
    if (!l.regions.empty()) {
        for (Region r : l.regions)
            if ((int)r >= 0 && (int)r < (int)Region::Count) mask |= RegionBit(r);
        return mask;
    }
    if (m.kind == "clip") return ClipRegionMask(m);
    for (const Track& t : m.tracks) {
        const int j = (int)t.joint;
        if (j >= 0 && j < (int)Joint::Count) mask |= RegionBit(RegionOf(t.joint));
    }
    return mask;
}

void BlendPoses(const Pose& a, const Pose& b, float w, Pose* out)
{
    if (!out || a.local.size() != b.local.size() || out->local.size() != a.local.size()) return;
    const float t = Clamp01(w);
    const size_t n = a.local.size();
    for (size_t k = 0; k < n; k++) {
        const JointPose& ja = a.local[k];
        const JointPose& jb = b.local[k];
        JointPose r;
        if (t <= 0.f) r = ja;
        else if (t >= 1.f) r = jb;
        else r = JointPose{ LerpV(ja.t, jb.t, t), BlendQ(ja.r, jb.r, t), LerpV(ja.s, jb.s, t) };
        out->local[k] = r;   // after reading a[k] and b[k]: out may alias either
    }
}

PoseComposer::PoseComposer()
    : rig_(nullptr), bc_(nullptr), n_(0), hips_(-1), hasState_(false), nonFinite_(0)
{
    for (int k = 0; k < kMaxComposeLayers; k++) slots_[k] = Slot{ nullptr, nullptr, -1, 0u, 0.f, 0.f };
}

void PoseComposer::Bind(const RigModel& rig, const BoundCharacter& bc, const Tuning& t)
{
    rig_ = &rig;
    bc_ = &bc;
    t_ = t;
    hasState_ = false;
    nonFinite_ = 0;
    const int n = (int)rig.joints.size();
    const size_t un = (size_t)n;
    const bool ok = n > 0 && bc.neutral.local.size() >= un && bc.modelRegion.size() >= un &&
                    bc.hasLimits.size() >= un && bc.limits.size() >= un;
    n_ = ok ? n : 0;
    hipsChain_.clear();
    if (!ok) {
        rig_ = nullptr;
        bc_ = nullptr;
        return;
    }

    hips_ = bc.modelJoint[(int)Joint::Hips];
    if (hips_ >= n) hips_ = -1;
    canon_.assign(un, -1);
    for (int i = 0; i < (int)Joint::Count; i++) {
        const int k = bc.modelJoint[i];
        if (k >= 0 && k < n && canon_[k] < 0) canon_[k] = i;
    }

    // regions in 5.1 order, parents first inside each (bc.order is parent-first). Every parent of a region's
    // joint lies in the same region or in an earlier one for a normal humanoid; if not, use bc.order as is.
    sweep_.clear();
    sweep_.reserve(un);
    for (int r = 0; r < (int)Region::Count; r++)
        for (int k : bc.order)
            if (k >= 0 && k < n && (int)bc.modelRegion[k] == r) sweep_.push_back(k);
    std::vector<char> seen(un, 0);
    bool parentFirst = sweep_.size() == un;
    for (size_t s = 0; s < sweep_.size() && parentFirst; s++) {
        const int k = sweep_[s];
        const int p = rig.joints[k].parent;
        if (seen[k] || (p >= 0 && p < n && !seen[p])) parentFirst = false;
        seen[k] = 1;
    }
    if (!parentFirst) {
        sweep_.clear();
        for (int k : bc.order) if (k >= 0 && k < n) sweep_.push_back(k);
    }

    // the ancestors of the Hips, root first. An ancestor the sweep never visits keeps an identity global in g_; it
    // is stored as -1 - k so that PostProcess rebuilds exactly the parent global ComposeLayers used.
    if (hips_ >= 0) {
        std::vector<char> swept(un, 0);
        for (int k : sweep_) swept[k] = 1;
        for (int p = rig.joints[hips_].parent, guard = 0; p >= 0 && p < n && guard < n; p = rig.joints[p].parent, guard++)
            hipsChain_.push_back(swept[p] ? p : -1 - p);
        if ((int)hipsChain_.size() >= n) hipsChain_.clear();   // a parent cycle: fall back to rootAncestors
        for (size_t a = 0, b = hipsChain_.size(); a + 1 < b; a++, b--) std::swap(hipsChain_[a], hipsChain_[b - 1]);
    }

    // 13.1: the neutral every "revert" copies must itself be finite (BindCharacter already guarantees it for its
    // own output; a hand-made BoundCharacter may not)
    neutral_.local.assign(bc.neutral.local.begin(), bc.neutral.local.begin() + n);
    for (int k = 0; k < n; k++) {
        if (FiniteJ(neutral_.local[k])) continue;
        const RigJoint& rj = rig.joints[k];
        JointPose rest = { rj.restT, rj.restR, rj.restS };
        if (!FiniteJ(rest)) rest = JointPose{ Vec3{ 0, 0, 0 }, QuatIdentity(), Vec3{ 1, 1, 1 } };
        neutral_.local[k] = rest;
    }
    pose_.local = neutral_.local;
    g_.assign(un, Mat4Identity());
    for (int k = 0; k < kMaxComposeLayers; k++) clipPose_[k].local = pose_.local;
    lim_.local = pose_.local;
    out_.local = pose_.local;
}

void PoseComposer::Rebind(const RigModel& rig, const BoundCharacter& bc, const Tuning& t)
{
    // M6 (13.5 reload): Bind resets the speed limit and the smoothing, so the first frame would snap to the raw pose;
    // the state of the same rig carries over
    const bool had = hasState_;
    Pose lim = lim_, out = out_;
    const int nonFinite = nonFinite_;
    const int n = n_;
    Bind(rig, bc, t);
    if (had && n_ == n && n_ > 0 && lim.local.size() == lim_.local.size() && out.local.size() == out_.local.size()) {
        lim_.local = lim.local;
        out_.local = out.local;
        hasState_ = true;
    }
    nonFinite_ = nonFinite;
}

void PoseComposer::ResetFilter() { hasState_ = false; }

size_t PoseComposer::CapacitySignature() const
{
    size_t h = 2166136261u;
    HashIn(&h, (size_t)n_ + 1);
    HashIn(&h, sweep_.capacity()); HashIn(&h, (size_t)sweep_.data());
    HashIn(&h, hipsChain_.capacity()); HashIn(&h, (size_t)hipsChain_.data());
    HashIn(&h, canon_.capacity()); HashIn(&h, (size_t)canon_.data());
    HashIn(&h, neutral_.local.capacity()); HashIn(&h, (size_t)neutral_.local.data());
    HashIn(&h, pose_.local.capacity()); HashIn(&h, (size_t)pose_.local.data());
    HashIn(&h, g_.capacity()); HashIn(&h, (size_t)g_.data());
    for (int k = 0; k < kMaxComposeLayers; k++) {
        HashIn(&h, clipPose_[k].local.capacity());
        HashIn(&h, (size_t)clipPose_[k].local.data());
    }
    HashIn(&h, lim_.local.capacity()); HashIn(&h, (size_t)lim_.local.data());
    HashIn(&h, out_.local.capacity()); HashIn(&h, (size_t)out_.local.data());
    return h ? h : 1;
}

Mat4 PoseComposer::HipsParentGlobal(const Pose& p) const
{
    // the same products, in the same order, as the ComposeLayers sweep: bit-identical to its g_[parent]
    Mat4 g = rig_->rootAncestors;
    for (int a : hipsChain_) {
        if (a < 0) { g = Mat4Identity(); continue; }
        const JointPose& jp = FiniteJ(p.local[a]) ? p.local[a] : neutral_.local[a];
        g = Mat4Mul(g, Mat4FromTRS(jp.t, jp.r, jp.s));
    }
    return g;
}

void PoseComposer::ComposeLayers(const Registry& reg, const ActiveLayer* layers, int count, float activity,
                                 float intensityFactor, Pose* raw)
{
    if (!raw || !rig_ || !bc_ || n_ <= 0 || (int)raw->local.size() != n_) return;
    const RigModel& rig = *rig_;
    const BoundCharacter& bc = *bc_;
    const int n = n_;
    const Pose& N = neutral_;

    // ---- inputs (13.1) ----
    const float act = Clamp01(activity);
    const float factor = std::isfinite(intensityFactor) ? Clamp01(intensityFactor) : 1.f;
    if (!layers || count < 0) count = 0;
    if (count > kMaxComposeLayers) count = kMaxComposeLayers;
    const float H = RigHeight(rig);   // 1 when rig.height is not finite or <= 0
    const float accMaxDeg = (float)t_.accentMaxDeg, accMaxH = (float)t_.accentMaxH;

    // ---- usable layers in canonical order ----
    int ns = 0;
    for (int li = 0; li < count; li++) {
        const ActiveLayer& L = layers[li];
        if (L.motion < 0 || L.motion >= (int)reg.motions.size()) continue;
        const Motion& m = reg.motions[L.motion];
        const float w = Clamp01(L.weight);
        // 7.5: a blending primary (outgoing or ramping) mixes its pose in by its ramp, held regions by 1
        const float ramp = std::isfinite(L.ramp) ? Clamp01(L.ramp) : 1.f;
        const bool blend = !L.accent && (L.outgoing || ramp < 1.f);
        const unsigned hold = (blend && L.outgoing) ? (L.holdMask & L.regionMask) : 0u;
        const float wa = blend ? ((std::isfinite(L.baseWeight) && L.baseWeight > 0.f) ? Clamp01(L.baseWeight) : w) : w;
        if (blend ? (wa <= 0.f || (ramp <= 0.f && hold == 0u)) : w <= 0.f) continue;
        int clip = -1;
        if (m.kind == "clip") {
            if (L.accent) continue;   // ruling I2: the validator rejects clip accents (no bounded clip delta exists)
            if (L.motion >= (int)bc.motionClip.size()) continue;
            clip = bc.motionClip[L.motion];
            if (clip < 0 || clip >= (int)rig.clips.size() || !L.clip) continue;
        } else if (m.kind != "tracks") {
            continue;
        }
        const float lo = std::isfinite(m.intensityMin) ? m.intensityMin : 1.f;
        const float hi = std::isfinite(m.intensityMax) ? m.intensityMax : 1.f;
        const float i = Clamp01((lo + (hi - lo) * act) * factor);   // 10.4
        // 7.3: a clip writes only the joints of its declared regions, whatever mask the layer carries (M3a review M2)
        const unsigned mask = clip >= 0 ? (L.regionMask & ClipRegionMask(m)) : L.regionMask;
        Slot s = { &m, &L, clip, mask, w, i, blend, wa, ramp, hold };
        int at = ns++;
        while (at > 0 && Before(*s.l, *slots_[at - 1].l)) { slots_[at] = slots_[at - 1]; at--; }
        slots_[at] = s;
    }
    for (int s = 0; s < ns; s++) {
        const Slot& sl = slots_[s];
        if (sl.clip >= 0) {
            CopyPose(N, &clipPose_[s], n);
            SampleClip(rig, sl.clip, sl.l->clip->Time(), &clipPose_[s]);
        } else {
            const double c = std::isfinite(sl.l->count) ? sl.l->count : 0.0;
            const float span = std::isfinite(sl.l->span) ? sl.l->span : 0.f;
            EvaluateTracks(*sl.m, c, span, sl.l->stretch, &deltas_[s]);
            if (sl.l->root) {
                JointDelta& h = deltas_[s].joint[(int)Joint::Hips];
                const Quat y = FromEulerDeg(0.f, sl.l->rootYawDeg, 0.f);
                h.rot = h.hasRot ? Normalize(Mul(y, h.rot)) : y;
                h.hasRot = true;
                const Vec3 t = h.hasTrans ? Rotate(y, h.transH) : Vec3{ 0.f, 0.f, 0.f };
                h.transH = Vec3{ t.x + sl.l->rootX, t.y, t.z + sl.l->rootZ };
                h.hasTrans = true;
            }
        }
    }

    // ---- the sweep: composition (7.4) and joint limits (6.7), parents first ----
    if ((int)sweep_.size() != n) CopyPose(N, raw, n);   // joints the sweep never visits stay neutral
    for (size_t q = 0; q < sweep_.size(); q++) {
        const int j = sweep_[q];
        const int par = rig.joints[j].parent;
        const Mat4& gp = (par >= 0 && par < n) ? g_[par] : rig.rootAncestors;
        const JointPose& nj = N.local[j];
        JointPose jp = nj;
        const unsigned bit = 1u << (int)bc.modelRegion[j];
        bool touched = false, bad = false;
        bool haveP = false, haveInv = false, invOk = false;
        Quat P = QuatIdentity(), Pi = QuatIdentity();
        float inv[9];

        for (int s = 0; s < ns; s++) {
            const Slot& sl = slots_[s];
            if (!(sl.mask & bit)) continue;
            const bool accent = sl.l->accent;
            const float e = sl.w * sl.i;
            // 7.5: a blending primary: its own pose of this joint (depth wa * i from neutral; neutral where it does not
            // animate the joint) mixed in by the ramp, or by 1 on a held region
            const float mix = (sl.hold & bit) ? 1.f : sl.ramp;
            const float depth = sl.wa * sl.i;
            if (sl.blend && mix <= 0.f) continue;
            // rotScaled: r already carries the depth (a track delta scaled by ScaleDelta)
            const auto mixInR = [&](const Quat& r, bool rotScaled, const Vec3& t, const Vec3& sc) {
                const JointPose own = { LerpV(nj.t, t, depth), rotScaled ? r : BlendQ(nj.r, r, depth), LerpV(nj.s, sc, depth) };
                jp.r = BlendQ(jp.r, own.r, mix);
                jp.t = LerpV(jp.t, own.t, mix);
                jp.s = LerpV(jp.s, own.s, mix);
                touched = true;
            };
            const auto mixIn = [&](const Quat& r, const Vec3& t, const Vec3& sc) {
                const JointPose own = { LerpV(nj.t, t, depth), BlendQ(nj.r, r, depth), LerpV(nj.s, sc, depth) };
                jp.r = BlendQ(jp.r, own.r, mix);
                jp.t = LerpV(jp.t, own.t, mix);
                jp.s = LerpV(jp.s, own.s, mix);
                touched = true;
            };
            if (sl.clip >= 0) {
                // clip (7.4 step 2): the sampled local pose, only for joints of the layer's regions
                const JointPose& src = clipPose_[s].local[j];
                if (SameJ(src, nj)) { if (sl.blend) mixIn(nj.r, nj.t, nj.s); continue; }   // not animated by the clip
                if (!FiniteJ(src)) { bad = true; continue; }
                Vec3 tt = src.t;
                if (sl.m->inPlace && j == hips_ && !SameV(src.t, nj.t)) {
                    // 9.3: horizontal travel removed in character space; Y kept
                    if (!haveInv) { invOk = Mat3Inverse(gp, inv); haveInv = true; }
                    if (invOk) {
                        Vec3 d = Mat4TransformDir(gp, Vec3{ src.t.x - nj.t.x, src.t.y - nj.t.y, src.t.z - nj.t.z });
                        d.x = 0.f; d.z = 0.f;
                        const Vec3 l = Mul3(inv, d);
                        tt = Vec3{ nj.t.x + l.x, nj.t.y + l.y, nj.t.z + l.z };
                    } else {
                        tt = Vec3{ nj.t.x, src.t.y, nj.t.z };
                    }
                }
                if (sl.blend) { mixIn(src.r, tt, src.s); continue; }
                jp.r = BlendQ(jp.r, src.r, e);
                jp.t = LerpV(jp.t, tt, e);
                jp.s = LerpV(jp.s, src.s, e);
                touched = true;
                continue;
            }
            // tracks: canonical joints only (fingers etc. are never written by tracks, 5.1)
            const int c = canon_[j];
            if (c < 0) { if (sl.blend) mixIn(nj.r, nj.t, nj.s); continue; }
            const JointDelta& d = deltas_[s].joint[c];
            if (sl.blend) {
                // tracks: the rotation delta (6.4) and the Hips translation (character space, in h); scale neutral
                if ((d.hasRot && !FiniteQ(d.rot)) || (d.hasTrans && j == hips_ && !FiniteV(d.transH))) {
                    bad = true;
                    continue;
                }
                Quat r = nj.r;
                Vec3 t = nj.t;
                if (d.hasRot && !IsIdentity(d.rot)) {
                    if (!haveP) { P = Mat4Rotation(gp); Pi = Conjugate(P); haveP = true; }
                    r = Normalize(Mul(Mul(Mul(Pi, ScaleDelta(d.rot, depth)), P), nj.r));
                }
                if (d.hasTrans && j == hips_) {
                    if (!haveInv) { invOk = Mat3Inverse(gp, inv); haveInv = true; }
                    if (invOk) {
                        const Vec3 l = Mul3(inv, Vec3{ d.transH.x * H, d.transH.y * H, d.transH.z * H });
                        t = Vec3{ nj.t.x + l.x, nj.t.y + l.y, nj.t.z + l.z };
                    }
                }
                mixInR(r, true, t, nj.s);
                continue;
            }
            if (d.hasRot) {
                if (!FiniteQ(d.rot)) bad = true;
                else if (!IsIdentity(d.rot)) {
                    if (!haveP) { P = Mat4Rotation(gp); Pi = Conjugate(P); haveP = true; }
                    if (accent) {
                        // 7.4 step 3: Euler components of delta*weight clamped, applied after the primary, then
                        // scaled by the accent motion's intensity
                        const Vec3 eu = ClampAccentDeg(ToEulerDegNearest(d.rot), sl.w, accMaxDeg);
                        Quat D = FromEulerDeg(eu.x, eu.y, eu.z);
                        if (sl.i < 1.f) D = Slerp(QuatIdentity(), D, sl.i);
                        if (!IsIdentity(D)) jp.r = Normalize(Mul(Mul(Mul(Pi, D), P), jp.r));
                    } else {
                        // 7.4 step 2: slerp(R, delta (x) R_N, weight * intensity); 6.4 with the parent's final global
                        // (the scale through ScaleDelta when the joint is still neutral, so a turn past 180 degrees
                        // stays continuous; the same as the slerp below 90 degrees)
                        if (SameQ(jp.r, nj.r)) {
                            if (e > 0.f) jp.r = Normalize(Mul(Mul(Mul(Pi, ScaleDelta(d.rot, e)), P), nj.r));
                        } else {
                            const Quat target = Normalize(Mul(Mul(Mul(Pi, d.rot), P), nj.r));
                            jp.r = BlendQ(jp.r, target, e);
                        }
                    }
                    touched = true;
                }
            }
            if (d.hasTrans && j == hips_) {
                if (!FiniteV(d.transH)) bad = true;
                else {
                    Vec3 h = d.transH;
                    if (accent) {
                        h = Vec3{ Clampf(h.x * sl.w, -accMaxH, accMaxH) * sl.i, Clampf(h.y * sl.w, -accMaxH, accMaxH) * sl.i,
                                  Clampf(h.z * sl.w, -accMaxH, accMaxH) * sl.i };
                    }
                    if (!accent || h.x != 0.f || h.y != 0.f || h.z != 0.f) {
                        if (!haveInv) { invOk = Mat3Inverse(gp, inv); haveInv = true; }
                        if (invOk) {
                            const Vec3 l = Mul3(inv, Vec3{ h.x * H, h.y * H, h.z * H });   // 6.4: lin(G_p)^-1 (d H)
                            if (accent) jp.t = Vec3{ jp.t.x + l.x, jp.t.y + l.y, jp.t.z + l.z };
                            else jp.t = LerpV(jp.t, Vec3{ nj.t.x + l.x, nj.t.y + l.y, nj.t.z + l.z }, e);
                            touched = true;
                        }
                    }
                }
            }
        }

        if (bad || !FiniteJ(jp)) {   // 13.1: the joint reverts to neutral
            jp = nj;
            touched = false;
            nonFinite_++;
        }

        // 6.7, planning ruling: the joint's OWN rotation relative to its neutral local, under the parent's final
        // global: own = rot(G_j) * (rot(G_parent) * R_N)^-1. A parent's bend is inherited, never counter-rotated.
        if (touched && bc.hasLimits[j]) {
            if (!haveP) { P = Mat4Rotation(gp); Pi = Conjugate(P); haveP = true; }
            const Quat ref = Mul(P, nj.r);
            const Quat own = Mul(Mul(P, jp.r), Conjugate(ref));
            const LimitsDeg& lim = bc.limits[j];
            if (!WithinLimits(own, lim)) {
                const Quat c = LimitRelativeRotation(own, lim);
                jp.r = Normalize(Mul(Mul(Pi, c), ref));   // R = P^-1 * own' * P * R_N
            }
        }

        if (!FiniteJ(jp)) {   // 13.1, after the limit as well (a non-finite parent global can still reach it)
            jp = nj;
            nonFinite_++;
        }
        raw->local[j] = jp;
        g_[j] = Mat4Mul(gp, Mat4FromTRS(jp.t, jp.r, jp.s));
    }
}

void PoseComposer::PostProcess(const Pose& raw, float dtSec, Pose* out)
{
    if (!out || !rig_ || n_ <= 0) return;
    const int n = n_;
    if ((int)raw.local.size() != n || (int)out->local.size() != n) return;
    const Pose& N = neutral_;
    const float dt = SanitizeDt(dtSec);
    const float H = RigHeight(*rig_);   // 1 when rig.height is not finite or <= 0

    // ---- 7.6: speed limit, then smoothing ----
    if (!hasState_) {
        for (int j = 0; j < n; j++) {
            const bool ok = FiniteJ(raw.local[j]);   // 13.1: a caller's (blended) raw pose may not be finite
            if (!ok) nonFinite_++;
            lim_.local[j] = ok ? raw.local[j] : N.local[j];
            out_.local[j] = lim_.local[j];
        }
        hasState_ = true;
    } else {
        const double speed = t_.maxJointSpeedDegPerSec;
        const bool limited = std::isfinite(speed) && speed > 0;
        const float maxStep = limited ? (float)(speed * dt) : 0.f;
        const float maxT = H * dt;                         // 1 h/s
        const double tau = t_.smoothingSec;
        float k = 1.f;
        if (std::isfinite(tau) && tau > 0) k = (float)(1.0 - std::exp(-(double)dt / tau));
        for (int j = 0; j < n; j++) {
            const bool ok = FiniteJ(raw.local[j]);
            if (!ok) nonFinite_++;
            const JointPose& tgt = ok ? raw.local[j] : N.local[j];
            JointPose& L = lim_.local[j];
            JointPose& O = out_.local[j];
            if (!SameQ(L.r, tgt.r)) {
                const float a = limited ? AngleBetweenDeg(L.r, tgt.r) : 0.f;
                if (!limited || a <= maxStep) L.r = tgt.r;
                else if (maxStep > 0.f) L.r = Slerp(L.r, tgt.r, maxStep / a);
            }
            if (j == hips_ && !SameV(L.t, tgt.t)) {
                const Mat4 gp = HipsParentGlobal(raw);
                const Vec3 diff = { tgt.t.x - L.t.x, tgt.t.y - L.t.y, tgt.t.z - L.t.z };
                const Vec3 w = Mat4TransformDir(gp, diff);
                const float len = std::sqrt(w.x * w.x + w.y * w.y + w.z * w.z);
                if (len <= maxT) L.t = tgt.t;
                else if (maxT > 0.f && len > 0.f) {
                    const float f = maxT / len;
                    L.t = Vec3{ L.t.x + diff.x * f, L.t.y + diff.y * f, L.t.z + diff.z * f };
                }
            } else {
                L.t = tgt.t;
            }
            L.s = tgt.s;

            if (k >= 1.f) {
                O = L;
            } else if (k > 0.f) {
                if (!SameQ(O.r, L.r)) O.r = Nlerp(O.r, L.r, k);
                O.t = LerpV(O.t, L.t, k);
                O.s = LerpV(O.s, L.s, k);
            }
            if (!FiniteJ(O) || !FiniteJ(L)) {
                O = N.local[j];
                L = N.local[j];
                nonFinite_++;
            }
        }
    }

    CopyPose(out_, out, n);
}

void PoseComposer::Compose(const Registry& reg, const ActiveLayer* layers, int count, float activity,
                           float intensityFactor, float dtSec, Pose* out)
{
    if (!out || !rig_ || !bc_ || n_ <= 0) return;
    ComposeLayers(reg, layers, count, activity, intensityFactor, &pose_);
    if ((int)out->local.size() != n_) out->local.resize((size_t)n_);   // the caller's pose, sized once
    PostProcess(pose_, dtSec, out);
}

} // namespace dance
