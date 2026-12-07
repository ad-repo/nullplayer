// motion.cpp - see motion.h

#include "dance/motion.h"
#include "dance/frame.h"
#include <algorithm>
#include <cmath>

namespace dance {

namespace {

// index k with times[k] <= t < times[k+1]; -1 before the first key
int KeyBefore(const std::vector<float>& times, double t)
{
    int lo = 0, hi = (int)times.size();   // first index with times > t
    while (lo < hi) {
        const int mid = (lo + hi) / 2;
        if ((double)times[mid] <= t) lo = mid + 1; else hi = mid;
    }
    return lo - 1;
}

}  // namespace

void SampleClip(const RigModel& rig, int clip, double t, Pose* inOut)
{
    if (!inOut || clip < 0 || clip >= (int)rig.clips.size()) return;
    const RigClip& c = rig.clips[clip];
    const double dur = c.duration;
    if (!(dur > 0) || !std::isfinite(t)) return;
    if (inOut->local.size() < rig.joints.size()) return;
    t = std::fmod(t, dur);
    if (t < 0) t += dur;
    if (t >= dur) t = 0;

    for (const RigTrack& tr : c.tracks) {
        if (tr.joint < 0 || tr.joint >= (int)rig.joints.size() || tr.times.empty()) continue;
        const int stride = tr.path == RigTrack::R ? 4 : 3;
        const int n = (int)tr.times.size();
        if ((int)tr.values.size() < n * stride) continue;
        int k = KeyBefore(tr.times, t);
        int k0, k1;
        float f = 0;
        if (k < 0) { k0 = k1 = 0; }
        else if (k >= n - 1) { k0 = k1 = n - 1; }
        else {
            k0 = k; k1 = k + 1;
            if (!tr.step) {
                const double span = (double)tr.times[k1] - (double)tr.times[k0];
                f = span > 0 ? (float)((t - (double)tr.times[k0]) / span) : 0.f;
            }
        }
        const float* a = &tr.values[k0 * stride];
        const float* b = &tr.values[k1 * stride];
        JointPose& jp = inOut->local[tr.joint];
        if (tr.path == RigTrack::R) {
            const Quat qa = { a[0], a[1], a[2], a[3] };
            const Quat qb = { b[0], b[1], b[2], b[3] };
            jp.r = (k0 == k1 || f == 0.f) ? qa : Slerp(qa, qb, f);
        } else {
            Vec3 v = { a[0] + (b[0] - a[0]) * f, a[1] + (b[1] - a[1]) * f, a[2] + (b[2] - a[2]) * f };
            if (k0 == k1 || f == 0.f) v = { a[0], a[1], a[2] };
            if (tr.path == RigTrack::T) jp.t = v; else jp.s = v;
        }
    }
}

ClipPlayer::ClipPlayer() : t_(0), rate_(1.f), first_(true) {}

void ClipPlayer::Start()
{
    t_ = 0;
    rate_ = 1.f;
    first_ = true;
}

void ClipPlayer::Advance(float dtSec, float bpmS, float clipBpm, float rateMin, float rateMax, float duration)
{
    const float dt = SanitizeDt(dtSec);
    float target = 1.f;
    if (clipBpm > 0.f && bpmS > 0.f) {
        target = bpmS / clipBpm;
        const float lo = std::min(rateMin, rateMax), hi = std::max(rateMin, rateMax);
        target = std::min(std::max(target, lo), hi);
    }
    if (first_) {
        rate_ = target;
        first_ = false;
    } else {
        const float maxStep = 0.5f * dt;
        const float d = target - rate_;
        rate_ += std::min(std::max(d, -maxStep), maxStep);
    }
    t_ += (double)dt * (double)rate_;
    if (duration > 0.f) t_ = std::fmod(t_, (double)duration);
}

} // namespace dance

// ---- keyframe tracks (spec 4.4, 6.3, 6.6, 8.3) ----

namespace dance {

namespace {

enum class Interp { Step, Linear, Cubic };

Interp ParseInterp(const std::string& s)
{
    if (s == "step") return Interp::Step;
    if (s == "linear") return Interp::Linear;
    return Interp::Cubic;
}

// key index for a neighbour offset: loops wrap over the n-1 distinct keys (first == last), others clamp
int NeighbourIndex(int i, int n, bool loop)
{
    if (loop && n > 2) {
        const int u = n - 1;
        i %= u;
        if (i < 0) i += u;
        return i;
    }
    return std::min(std::max(i, 0), n - 1);
}

float CatmullRomF(float p0, float p1, float p2, float p3, float t)
{
    const float t2 = t * t, t3 = t2 * t;
    return 0.5f * ((2.0f * p1) + (-p0 + p2) * t + (2.0f * p0 - 5.0f * p1 + 4.0f * p2 - p3) * t2
                   + (-p0 + 3.0f * p1 - 3.0f * p2 + p3) * t3);
}

Vec3 Lerp3(const Vec3& a, const Vec3& b, float t)
{
    return Vec3{ a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, a.z + (b.z - a.z) * t };
}

Quat EulerQuat(const Key& k) { return FromEulerDeg(k.value.x, k.value.y, k.value.z); }

// segment k (keys k..k+1) and fraction f at local count c; keys are non-empty
void FindSegment(const std::vector<Key>& keys, double c, int* k, float* f)
{
    const int n = (int)keys.size();
    if (n < 2 || c <= (double)keys[0].count) { *k = 0; *f = 0; return; }
    if (c >= (double)keys[n - 1].count) { *k = n - 2; *f = 1; return; }
    int lo = 0, hi = n - 1;   // keys[lo] <= c < keys[hi]
    while (hi - lo > 1) {
        const int mid = (lo + hi) / 2;
        if ((double)keys[mid].count <= c) lo = mid; else hi = mid;
    }
    const double a = keys[lo].count, b = keys[lo + 1].count;
    *k = lo;
    *f = b > a ? (float)((c - a) / (b - a)) : 0.0f;
}

}  // namespace

void PrepareTrack(Track* t)
{
    if (!t) return;
    t->kind = t->property == "rotationDeg" ? 0 : t->property == "translationH" ? 1 : 2;
    t->interp = (unsigned char)ParseInterp(t->interpolation);
    for (Key& k : t->keyframes) k.q = t->kind == 0 ? EulerQuat(k) : QuatIdentity();
    t->prepared = true;
}

void EvaluateTracks(const Motion& m, double countInLayer, float span, bool stretch, MotionDeltas* out)
{
    if (!out) return;
    for (int j = 0; j < (int)Joint::Count; j++) {
        out->joint[j].hasRot = false;  out->joint[j].rot = QuatIdentity();
        out->joint[j].hasTrans = false; out->joint[j].transH = Vec3{ 0, 0, 0 };
    }
    const double dur = m.durationCounts;
    if (!(dur > 0) || !std::isfinite(countInLayer)) return;

    double c = countInLayer;
    if (stretch && span > 0) c = c * dur / (double)span;
    if (m.loop) { c = std::fmod(c, dur); if (c < 0) c += dur; }
    else c = std::min(std::max(c, 0.0), dur);

    for (const Track& tr : m.tracks) {
        const int ji = (int)tr.joint;
        const int n = (int)tr.keyframes.size();
        if (ji < 0 || ji >= (int)Joint::Count || n == 0) continue;
        // M6 (spec 18): a prepared track (every loaded one) needs no string compare and no Euler conversion here
        const bool rotation = tr.prepared ? tr.kind == 0 : tr.property == "rotationDeg";
        if (tr.prepared ? tr.kind > 1 : (!rotation && tr.property != "translationH")) continue;
        const Interp mode = tr.prepared ? (Interp)tr.interp : ParseInterp(tr.interpolation);
        const std::vector<Key>& ks = tr.keyframes;
        auto KeyQuat = [&tr](const Key& k) { return tr.prepared ? k.q : EulerQuat(k); };

        int k; float f;
        FindSegment(ks, c, &k, &f);
        const int k1 = std::min(k + 1, n - 1);
        if (n == 1) { k = 0; f = 0; }
        if (mode == Interp::Step) f = 0;   // hold the key at or before c (end key once reached)
        if (mode == Interp::Step && n > 1 && c >= (double)ks[n - 1].count) { k = n - 1; }

        const int i0 = NeighbourIndex(k - 1, n, m.loop), i1 = NeighbourIndex(k, n, m.loop);
        const int i2 = NeighbourIndex(k + 1, n, m.loop), i3 = NeighbourIndex(k + 2, n, m.loop);
        (void)k1;
        JointDelta& d = out->joint[ji];
        if (rotation) {
            Quat q;
            if (mode == Interp::Step || n == 1) q = KeyQuat(ks[mode == Interp::Step ? std::min(k, n - 1) : 0]);
            else if (mode == Interp::Linear) q = Slerp(KeyQuat(ks[k]), KeyQuat(ks[k + 1]), f);
            else q = CatmullRom(KeyQuat(ks[i0]), KeyQuat(ks[i1]), KeyQuat(ks[i2]), KeyQuat(ks[i3]), f);
            d.hasRot = true;  d.rot = q;
        } else {
            Vec3 v;
            if (mode == Interp::Step || n == 1) v = ks[mode == Interp::Step ? std::min(k, n - 1) : 0].value;
            else if (mode == Interp::Linear) v = Lerp3(ks[k].value, ks[k + 1].value, f);
            else {
                const Vec3 &a = ks[i0].value, &b = ks[i1].value, &cc = ks[i2].value, &e = ks[i3].value;
                v = Vec3{ CatmullRomF(a.x, b.x, cc.x, e.x, f), CatmullRomF(a.y, b.y, cc.y, e.y, f),
                          CatmullRomF(a.z, b.z, cc.z, e.z, f) };
            }
            d.hasTrans = true;  d.transH = v;
        }
    }
}

}  // namespace dance
