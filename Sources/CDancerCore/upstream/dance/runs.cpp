// runs.cpp - see runs.h

#include "dance/runs.h"
#include <cmath>

namespace dance {

namespace {

bool Finite(double x) { return std::isfinite(x); }

}  // namespace

float TrackLeadCounts(float smoothingSec, float bpmS, float countRate)
{
    if (!std::isfinite(smoothingSec) || !std::isfinite(bpmS) || !std::isfinite(countRate)) return 0.f;
    if (smoothingSec <= 0.f || bpmS <= 0.f || countRate <= 0.f) return 0.f;
    const float lead = smoothingSec * bpmS / 60.f * countRate;
    return std::isfinite(lead) ? lead : 0.f;
}

RunPlayer::RunPlayer()
    : rig_(nullptr), reg_(nullptr), bc_(nullptr), phrase_(-1), safeMotion_(-1), countRate_(1.f), plays_(1),
      length_(8), endPlays_(1), startBeat_(0), startSec_(0), lastRunCount_(0), minRunSec_(0), blend_(0),
      fadingOut_(false), nSlots_(0), piece_(-1), root_(false), rootYaw_(0), rootX_(0), rootZ_(0)
{
    for (int i = 0; i < kMaxComposeLayers; i++) slots_[i] = Slot{};
}

void RunPlayer::Bind(const RigModel& rig, const Registry& reg, const BoundCharacter& bc)
{
    rig_ = &rig;
    reg_ = &reg;
    bc_ = &bc;
    const double m = reg.tuning.minRunSec;
    minRunSec_ = (Finite(m) && m > 0) ? m : 0;
    const double b = reg.tuning.layerBlendCounts;
    blend_ = (Finite(b) && b > 0) ? b : 0;
    safeLayer_ = Layer();
    safeLayer_.role = "primary";
    safeLayer_.start = 0; safeLayer_.end = 8; safeLayer_.weight = 1.f; safeLayer_.stretch = false;
    Clear(0, 0);
}

void RunPlayer::Clear(double startBeat, double nowSec)
{
    phrase_ = -1;
    safeMotion_ = -1;
    countRate_ = 1.f;
    plays_ = 1;
    length_ = 8;
    endPlays_ = 1;
    startBeat_ = Finite(startBeat) ? startBeat : 0;
    startSec_ = Finite(nowSec) ? nowSec : 0;
    lastRunCount_ = 0;
    fadingOut_ = false;
    nSlots_ = 0;
    piece_ = -1;
    root_ = false;
    rootYaw_ = rootX_ = rootZ_ = 0.f;
    nextMotion_ = -1;
    nextYaw_ = nextX_ = nextZ_ = 0.f;
}

bool RunPlayer::AddLayer(int motion, bool accent, float weight, unsigned regionMask, float start, float end,
                         bool stretch)
{
    if (nSlots_ >= kMaxComposeLayers || !reg_ || !bc_ || !rig_) return false;
    if (motion < 0 || motion >= (int)reg_->motions.size()) return false;
    if (motion >= (int)bc_->motionUsable.size() || !bc_->motionUsable[motion]) return false;
    const Motion& m = reg_->motions[motion];
    const bool isClip = m.kind == "clip";
    float duration = 0.f;
    if (isClip) {
        const int c = motion < (int)bc_->motionClip.size() ? bc_->motionClip[motion] : -1;
        if (c < 0 || c >= (int)rig_->clips.size()) return false;
        duration = rig_->clips[c].duration;
        if (!(duration > 0.f) || !std::isfinite(duration)) return false;
    }
    Slot& s = slots_[nSlots_++];
    s.motion = motion;
    s.accent = accent;
    s.weight = weight;
    s.regionMask = regionMask;
    s.start = start;
    s.end = end;
    s.stretch = stretch;
    // ruling "Clip time across repeats": a whole-phrase layer keeps its time across the plays of one run; a
    // non-looping track motion would then hold its last key for the whole run, so it counts per play instead
    s.whole = start <= 0.f && end >= (float)length_ && (isClip || m.loop);
    s.clip = isClip;
    s.clipDuration = duration;
    s.needStart = true;
    s.lastAct = -1;
    return true;
}

void RunPlayer::Start(const RunPlan& plan, double startBeat, double nowSec)
{
    if (plan.phrase < 0) {
        if (plan.safeMotion >= 0) { StartSafe(plan.safeMotion, startBeat, nowSec); return; }
        Clear(startBeat, nowSec);   // Neutral: an empty 8-count run
        return;
    }
    Clear(startBeat, nowSec);
    if (!reg_ || !bc_ || plan.phrase >= (int)reg_->phrases.size()) return;
    const dance::Phrase& p = reg_->phrases[plan.phrase];
    phrase_ = plan.phrase;
    countRate_ = (std::isfinite(plan.countRate) && plan.countRate > 0.f) ? plan.countRate : 1.f;
    plays_ = plan.plays >= 1 ? plan.plays : 1;
    endPlays_ = plays_;
    length_ = p.lengthCounts >= 1 ? p.lengthCounts : 8;
    const bool phraseOk = plan.phrase < (int)bc_->phraseUsable.size() && bc_->phraseUsable[plan.phrase];
    if (!phraseOk) return;   // the planner never picks an unusable phrase; play nothing rather than crash
    for (const Layer& l : p.layers) {
        const int mi = reg_->FindMotion(l.motion);
        const bool accent = l.role == "accent";
        const bool usable = mi >= 0 && mi < (int)bc_->motionUsable.size() && bc_->motionUsable[mi];
        if (!usable) {
            if (accent) continue;   // 13.2: an unusable accent is dropped and the phrase still plays
            nSlots_ = 0;            // 13.2: an unusable primary makes the phrase unusable
            return;
        }
        if (nSlots_ >= kMaxComposeLayers) break;
        if (!AddLayer(mi, accent, l.weight, LayerRegionMask(*reg_, reg_->motions[mi], l), l.start, l.end, l.stretch)) {
            if (accent) continue;
            nSlots_ = 0;
            return;
        }
    }
}

void RunPlayer::StartSafe(int motion, double startBeat, double nowSec)
{
    Clear(startBeat, nowSec);
    if (!reg_ || motion < 0 || motion >= (int)reg_->motions.size()) return;
    safeMotion_ = motion;
    // safeLayer_ (built in Bind) has no regions: the mask is every region the motion touches; no Layer is made here
    AddLayer(motion, false, 1.f, LayerRegionMask(*reg_, reg_->motions[motion], safeLayer_), 0.f, (float)length_, false);
}

void RunPlayer::StartPiece(int piece, int motion, int lengthCounts, double startBeat, double nowSec, float countRate)
{
    Clear(startBeat, nowSec);
    countRate_ = (std::isfinite(countRate) && countRate > 0.f) ? countRate : 1.f;
    if (!reg_ || motion < 0 || motion >= (int)reg_->motions.size()) return;
    piece_ = piece;
    length_ = lengthCounts >= 1 ? lengthCounts : 4;
    AddLayer(motion, false, 1.f, LayerRegionMask(*reg_, reg_->motions[motion], safeLayer_), 0.f, (float)length_, false);
}

void RunPlayer::SetRoot(float yawDeg, float x, float z)
{
    root_ = true;
    rootYaw_ = std::isfinite(yawDeg) ? yawDeg : 0.f;
    rootX_ = std::isfinite(x) ? x : 0.f;
    rootZ_ = std::isfinite(z) ? z : 0.f;
}

void RunPlayer::SetNext(int motion, float yawDeg, float x, float z)
{
    nextMotion_ = (reg_ && motion >= 0 && motion < (int)reg_->motions.size()) ? motion : -1;
    nextYaw_ = std::isfinite(yawDeg) ? yawDeg : 0.f;
    nextX_ = std::isfinite(x) ? x : 0.f;
    nextZ_ = std::isfinite(z) ? z : 0.f;
}

void RunPlayer::Extend(int plays, double boundarySec)
{
    const long long add = plays >= 1 ? plays : 1;
    if (endPlays_ < (1LL << 40)) endPlays_ += add;
    if (Finite(boundarySec)) startSec_ = boundarySec;
}

void RunPlayer::SetFadingOut() { fadingOut_ = true; }

double RunPlayer::RunCount(double beatPosition) const
{
    if (!Finite(beatPosition)) return lastRunCount_;
    const double c = (beatPosition - startBeat_) * (double)countRate_;
    return c > 0 ? c : 0;
}

double RunPlayer::CountInPhrase(double beatPosition) const
{
    const double c = std::fmod(RunCount(beatPosition), (double)length_);
    return c > 0 ? c : 0;
}

int RunPlayer::Update(double beatPosition, double nowSec, float dtSec, float bpmS, float leadCounts,
                      ActiveLayer* layers)
{
    const double run = RunCount(beatPosition);
    lastRunCount_ = run;
    const double len = (double)length_;
    // 8.4: a run whose end boundary comes before minRunSec plays one more full phrase (each time)
    if (Finite(nowSec)) {
        while (run >= (double)endPlays_ * len && nowSec - startSec_ < MinRunSec() && endPlays_ < (1LL << 40))
            endPlays_++;
    }
    const long long play = (long long)std::floor(run / len);
    const double cip = run - (double)play * len;
    const float lead = (std::isfinite(leadCounts) && leadCounts > 0.f) ? leadCounts : 0.f;
    const double b = blend_;
    // 7.5 rule 5: the run continued into this play (or keeps playing as the outgoing run of a crossfade, 8.5), so
    // the tails of the previous play wrap into it
    const bool wrapped = b > 0 && play >= 1 && (play < endPlays_ || fadingOut_);

    // pass 1: the state of each slot (0 absent, 1 in its window, 2 in its tail), its activation, its count in the
    // layer and its tail position
    int state[kMaxComposeLayers];
    long long act[kMaxComposeLayers];
    double local[kMaxComposeLayers], tailPos[kMaxComposeLayers];
    unsigned covered = 0;   // the regions of the primaries in their window this frame (whole layers included)
    for (int i = 0; i < nSlots_; i++) {
        const Slot& s = slots_[i];
        state[i] = 0; act[i] = play; local[i] = 0; tailPos[i] = 0;
        const double st = (double)s.start, en = (double)s.end;
        if (s.whole) { state[i] = 1; local[i] = run; }
        else if (st <= cip && cip < en) { state[i] = 1; local[i] = cip - st; }
        else if (b > 0 && cip >= en && cip < en + b) {                       // rule 4: the tail in this play
            state[i] = 2; tailPos[i] = cip - en; local[i] = cip - st;
        } else if (wrapped && cip + len >= en && cip + len < en + b) {      // rule 5: the tail of the previous play
            state[i] = 2; act[i] = play - 1; tailPos[i] = cip + len - en; local[i] = cip + len - st;
        }
        if (state[i] == 1 && !s.accent) covered |= s.regionMask;
    }
    int k = 0;
    for (int i = 0; i < nSlots_; i++) {
        Slot& s = slots_[i];
        if (state[i] == 0) { s.lastAct = -1; continue; }
        float ramp = 1.f;
        unsigned hold = 0;
        if (state[i] == 1 && !s.whole && b > 0 && local[i] < b) {
            // rule 3; a layer at count 0 ramps in on a wrapped play only: in the first play the run crossfade (8.5)
            // blends it, and one that also played at the end of the previous play (end = length) has nothing to blend
            // from
            const bool atZero = s.start <= 0.f;
            if (!atZero || (wrapped && (double)s.end < len)) ramp = Smoothstep01((float)(local[i] / b));
        } else if (state[i] == 2) {
            // rule 4, per region: the regions the incoming primaries cover are held at the full weight, the others
            // (and every region of an accent) ramp down
            if (!s.accent) hold = covered & s.regionMask;
            if (s.accent || hold != s.regionMask) ramp = 1.f - Smoothstep01((float)(tailPos[i] / b));
        }
        bool restart = false;
        if (s.whole) restart = s.needStart;                        // once per run
        else restart = act[i] != s.lastAct;                        // each activation, each play (not in its tail)
        s.lastAct = act[i];
        if (s.clip) {
            const Motion& m = reg_->motions[s.motion];
            if (restart) players_[i].Start();                     // t = 0 on the layer's first frame (9.2)
            else players_[i].Advance(dtSec, bpmS, m.clipBpm, m.rateMin, m.rateMax, s.clipDuration);
        }
        if (restart) s.needStart = false;
        double count = local[i];
        if (!s.clip) count += (double)lead;
        if (layers) {
            ActiveLayer& a = layers[k];
            a.motion = s.motion;
            a.accent = s.accent;
            a.weight = s.weight * ramp;                           // rule 7
            a.regionMask = s.regionMask;
            a.count = count;
            a.clip = s.clip ? &players_[i] : nullptr;
            a.span = s.end - s.start;
            a.stretch = s.stretch;
            a.outgoing = state[i] == 2;
            a.ramp = ramp;
            a.baseWeight = s.weight;
            a.holdMask = hold;
            a.root = root_ && !s.clip;
            a.rootYawDeg = rootYaw_;
            a.rootX = rootX_;
            a.rootZ = rootZ_;
            // SURI (spike, flow): past a piece's end (the lead) its natural successor goes on, from its own root
            if (piece_ >= 0 && nextMotion_ >= 0 && !s.clip && count >= len) {
                a.motion = nextMotion_;
                a.count = count - len;
                a.rootYawDeg = nextYaw_;
                a.rootX = nextX_;
                a.rootZ = nextZ_;
            }
        }
        k++;   // rule 9: one layer per slot at most (rule 6), so k <= nSlots_ <= kMaxComposeLayers
    }
    return k;
}

double RunPlayer::EndCounts(double nowSec) const
{
    long long e = endPlays_;
    if (Finite(nowSec) && lastRunCount_ >= (double)e * (double)length_ && nowSec - startSec_ < MinRunSec()) e++;
    return (double)e * (double)length_;
}

bool RunPlayer::AtEnd(double beatPosition, double nowSec) const
{
    if (!Finite(nowSec)) return false;
    return RunCount(beatPosition) >= (double)endPlays_ * (double)length_ && nowSec - startSec_ >= MinRunSec();
}

double RunPlayer::EndBeat(double nowSec) const
{
    return startBeat_ + EndCounts(nowSec) / (double)countRate_;
}

size_t RunPlayer::CapacitySignature() const
{
    size_t h = (size_t)2166136261u;
    auto mix = [&h](size_t v) { h ^= v; h *= (size_t)16777619u; };
    mix((size_t)(const void*)slots_);
    mix((size_t)(const void*)players_);
    mix(sizeof(slots_));
    mix(sizeof(players_));
    mix((size_t)kMaxComposeLayers);
    return h;
}

float CrossfadeSeconds(float crossfadeCounts, float bpmS, const FadeTuning& f)
{
    const double lo = (Finite(f.minSec) && f.minSec > 0) ? f.minSec : 0.0;
    const double hi = (Finite(f.maxSec) && f.maxSec >= lo) ? f.maxSec : lo;
    if (!Finite(bpmS) || bpmS <= 0.f || !Finite(crossfadeCounts)) return (float)hi;
    double s = (double)crossfadeCounts * 60.0 / (double)bpmS;
    if (!Finite(s)) return (float)hi;
    if (s < lo) s = lo;
    if (s > hi) s = hi;
    return (float)s;
}

float Smoothstep01(float x)
{
    if (!(x > 0.f)) return 0.f;   // also NaN
    if (x >= 1.f) return 1.f;
    return x * x * (3.f - 2.f * x);
}

Crossfade::Crossfade() : seconds_(0), elapsed_(0), active_(false), fromFrozen_(false) {}

void Crossfade::Bind(int jointCount)
{
    const JointPose identity = { { 0, 0, 0 }, { 0, 0, 0, 1 }, { 1, 1, 1 } };
    frozen_.local.assign(jointCount > 0 ? (size_t)jointCount : 0u, identity);
    base_.local.assign(frozen_.local.size(), identity);
    velR_.assign(frozen_.local.size(), Vec3{ 0, 0, 0 });
    velT_.assign(frozen_.local.size(), Vec3{ 0, 0, 0 });
    coast_ = false;
    seconds_ = 0;
    elapsed_ = 0;
    active_ = fromFrozen_ = false;
}

void Crossfade::Begin(float seconds, bool fromFrozen)
{
    elapsed_ = 0;
    if (!Finite(seconds) || seconds <= 0.f) {
        seconds_ = 0;
        active_ = fromFrozen_ = false;
        return;
    }
    seconds_ = seconds;
    active_ = true;
    fromFrozen_ = fromFrozen;
}

void Crossfade::Start(float seconds) { Begin(seconds, false); }

void Crossfade::RetargetCoasting(const Pose& visible, const Pose& prev, float dtPrev, float seconds, float tauSec)
{
    const size_t n = frozen_.local.size();
    if (visible.local.size() != n || prev.local.size() != n || &visible == &frozen_ || !Finite(dtPrev) ||
        dtPrev <= 1e-4f || !Finite(tauSec) || tauSec <= 0.f) {
        Retarget(visible, seconds);
        return;
    }
    const float kMaxRadPerSec = 25.f;   // a glitch between the two poses must not fling the source
    for (size_t j = 0; j < n; j++) {
        const JointPose& a = prev.local[j];
        const JointPose& b = visible.local[j];
        base_.local[j] = b;
        frozen_.local[j] = b;
        Quat d = Normalize(Mul(Conjugate(a.r), b.r));   // b = a * d: the local turn over dtPrev
        if (d.w < 0.f) { d.x = -d.x; d.y = -d.y; d.z = -d.z; d.w = -d.w; }
        const float s = std::sqrt(d.x * d.x + d.y * d.y + d.z * d.z);
        const float ang = 2.f * std::atan2(s, d.w);
        float w = ang / dtPrev;
        if (w > kMaxRadPerSec) w = kMaxRadPerSec;
        velR_[j] = s > 1e-7f ? Vec3{ d.x / s * w, d.y / s * w, d.z / s * w } : Vec3{ 0, 0, 0 };
        velT_[j] = Vec3{ (b.t.x - a.t.x) / dtPrev, (b.t.y - a.t.y) / dtPrev, (b.t.z - a.t.z) / dtPrev };
    }
    Begin(seconds, true);
    coast_ = active_;
    coastTau_ = tauSec;
}

void Crossfade::Retarget(const Pose& visible, float seconds)
{
    coast_ = false;
    if (visible.local.size() != frozen_.local.size()) { Begin(seconds, fromFrozen_); return; }
    if (&visible != &frozen_)
        for (size_t j = 0; j < frozen_.local.size(); j++) frozen_.local[j] = visible.local[j];
    Begin(seconds, true);
}

void Crossfade::Advance(float dtSec)
{
    if (!active_ || !Finite(dtSec) || dtSec <= 0.f) return;
    elapsed_ += (double)dtSec;
    if (elapsed_ >= (double)seconds_) { active_ = fromFrozen_ = false; coast_ = false; return; }
    if (coast_ && fromFrozen_) {
        // the source coasts: it moves on by vel * tau * (1 - exp(-t / tau)) from the retarget pose
        const float tau = coastTau_;
        const float k = tau * (1.f - std::exp(-(float)elapsed_ / tau));
        for (size_t j = 0; j < frozen_.local.size(); j++) {
            const Vec3& v = velR_[j];
            const float w = std::sqrt(v.x * v.x + v.y * v.y + v.z * v.z);
            const JointPose& b = base_.local[j];
            JointPose& f = frozen_.local[j];
            f.r = w > 1e-7f ? Normalize(Mul(b.r, FromAxisAngle(Vec3{ v.x / w, v.y / w, v.z / w }, w * k))) : b.r;
            f.t = Vec3{ b.t.x + velT_[j].x * k, b.t.y + velT_[j].y * k, b.t.z + velT_[j].z * k };
        }
    }
}

float Crossfade::Weight() const
{
    if (!active_) return 1.f;
    return Smoothstep01((float)(elapsed_ / (double)seconds_));
}

} // namespace dance
