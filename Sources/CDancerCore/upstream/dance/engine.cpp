// engine.cpp - see engine.h
//
// The frame order of Update (docs/dance/architecture.md, "Per-frame order"):
//   1. SanitizeDt; the planner's energy and confidence keep their last valid values (13.1).
//   2. clock.Update(m, dt) and state.Update(m, dt), with the same snapshot and dt; the session time advances.
//   3. A state change: the state's phrase is planned (Normal: the planner, with the style kept when it still has a
//      usable phrase, else chosen again with no hysteresis); the new run starts on the grid at
//      floor(beat * countRate) / countRate; the fade lasts stateFadeSec and goes through Retarget when a fade is
//      active (the frozen-pose rule, 8.5).
//   4. The incoming run is updated. Without a state change, when it is at its end: the next run is planned (Normal:
//      the style is chosen with hysteresis unless locked; free-run: only core free-run phrases; the other states:
//      the state's phrase again), it starts at the outgoing run's EndBeat, and the fade lasts CrossfadeSeconds of
//      the incoming phrase (Retarget when a fade is still active). The new run is then updated. When the plan is
//      the playing phrase (or safe motion) at the same countRate, the run is extended in place instead: no new run
//      and no fade, so the figure never fades into itself.
//   5. During a fade from the live outgoing run, that run is updated too (it keeps advancing and looping).
//   6. ComposeLayers of the incoming run; during a fade BlendPoses(outgoing raw or the frozen pose, incoming raw,
//      Weight()); then PostProcess once into the visible pose; then Crossfade::Advance(dt).
#include "dance/engine.h"

#include "dance/frame.h"
#include <cmath>
#include <filesystem>

namespace dance {

namespace {

// 13.2 step 3 and 4 have no phrase: the fade into a safe-motion or neutral run uses this many counts (the
// shipped core phrases' crossfadeCounts).
const float kSafeCrossfadeCounts = 2.f;

float Clamp01(float x) { return x < 0.f ? 0.f : (x > 1.f ? 1.f : x); }

float SafeRate(float r) { return (std::isfinite(r) && r > 0.f) ? r : 1.f; }

const char* StateTag(DanceState s)
{
    switch (s) {
    case DanceState::Silence: return "idle";
    case DanceState::WarmUp:  return "warmup";
    case DanceState::Peak:    return "peak";
    default:                  return nullptr;
    }
}

}  // namespace

DanceEngine::DanceEngine()
    : content_(false), rig_(nullptr), registered_(false), rigUnsupported_(false), coreStyle_(-1), in_(0), rng_(0),
      started_(false), nowSec_(0), activity_(0.65f), lockedStyle_(-1), lockedPhrase_(-1), phraseSwitch_(false), pendingStyle_(-1), stylePending_(false),
      style_(-1), countsInStyle_(0), secondsInStyle_(0), energy_(0), confidence_(0), source_(PlanSource::Neutral),
      runsStarted_(0), runsContinued_(0), byStateChange_(true)
{
    for (int i = 0; i < kMaxComposeLayers; i++) { layersIn_[i] = ActiveLayer{}; layersOut_[i] = ActiveLayer{}; }
}

bool DanceEngine::LoadContent(const std::wstring& root, Diagnostics* diag)
{
    if (started_) return false;
    Diagnostics local;
    Diagnostics* d = diag ? diag : &local;
    Registry next;
    if (!dance::LoadContent(std::filesystem::path(root), &next, d)) return false;
    reg_ = std::move(next);
    content_ = true;
    {
        // SURI (spike): the flow graph; a broken graph only disables flow mode (its diagnostics stay local)
        Diagnostics fd;
        if (!LoadFlowGraph(std::filesystem::path(root), reg_, &flow_, &fd)) flow_ = FlowGraph{};
    }
    registered_ = false;          // the bound indices belong to the old registry
    rigUnsupported_ = false;
    rig_ = nullptr;
    style_ = lockedStyle_ = pendingStyle_ = -1;   // indices into the old registry
    lockedPhrase_ = -1;
    phraseSwitch_ = false;
    stylePending_ = false;
    coreStyle_ = CoreStyle();
    clock_ = MusicalClock(reg_.tuning.timing);
    state_ = DanceStateMachine(reg_.tuning);
    pending_.reset();
    contentGen_++;
    return true;
}

bool DanceEngine::QueueContent(const std::wstring& root, Diagnostics* diag)
{
    if (!registered_ || !rig_) {
        if (started_) return false;   // cannot happen: Start needs a registered character
        return LoadContent(root, diag);
    }
    Diagnostics local;
    Diagnostics* d = diag ? diag : &local;
    std::unique_ptr<PendingContent> p(new PendingContent());
    if (!dance::LoadContent(std::filesystem::path(root), &p->reg, d)) return false;
    {
        Diagnostics fd;   // as LoadContent: a broken flow graph only disables flow mode
        if (!LoadFlowGraph(std::filesystem::path(root), p->reg, &p->flow, &fd)) p->flow = FlowGraph{};
    }
    const DescriptorChoice ch = ChooseDescriptor(*rig_, modelFile_, hasSidecar_ ? &sidecar_ : nullptr, p->reg);
    const CompatibilityReport rep = BindCharacter(*rig_, ch.desc, p->reg, &p->bc);
    if (rep.status != "OK") {
        d->Add(rep.status.c_str(), "index.json", "", "the new dance content cannot pose this model");
        return false;
    }
    if (p->bc.neutral.local.size() != rig_->joints.size()) p->bc.neutral = RestPose(*rig_);
    pending_ = std::move(p);   // replaces a pending one
    if (!started_) ApplyPending();
    return true;
}

void DanceEngine::ApplyPending()
{
    if (!pending_ || !rig_) return;
    // the locks and the current style by id: the indices belong to the old registry
    auto styleIdOf = [&](int s) { return (s >= 0 && s < (int)reg_.styles.size()) ? reg_.styles[s].id : std::string(); };
    const std::string lockedId = styleIdOf(lockedStyle_);
    const std::string lockedName = (lockedStyle_ >= 0 && lockedStyle_ < (int)reg_.styles.size())
                                 ? reg_.styles[lockedStyle_].name : std::string();
    const std::string styleId = styleIdOf(style_);
    const std::string pendingId = styleIdOf(pendingStyle_);
    const std::string phraseId = (lockedPhrase_ >= 0 && lockedPhrase_ < (int)reg_.phrases.size())
                               ? reg_.phrases[lockedPhrase_].id : std::string();

    reg_ = std::move(pending_->reg);
    flow_ = std::move(pending_->flow);
    bc_ = std::move(pending_->bc);
    pending_.reset();
    content_ = true;
    coreStyle_ = CoreStyle();

    auto danceStyle = [&](const std::string& id) {
        if (id.empty()) return -1;
        const int s = reg_.FindStyle(id);
        return (s >= 0 && reg_.styles[s].role != "core") ? s : -1;
    };
    lockedStyle_ = danceStyle(lockedId);
    if (!lockedId.empty() && lockedStyle_ < 0) { lockLost_ = true; lostStyleName_ = lockedName.empty() ? lockedId : lockedName; }
    style_ = danceStyle(styleId);
    if (style_ < 0) { style_ = lockedStyle_; countsInStyle_ = secondsInStyle_ = 0; }
    pendingStyle_ = danceStyle(pendingId);
    lockedPhrase_ = phraseId.empty() ? -1 : reg_.FindPhrase(phraseId);

    // the same rig: the buffers keep their sizes; the players and the composer point into the new content
    runs_[0].Bind(*rig_, reg_, bc_);
    runs_[1].Bind(*rig_, reg_, bc_);
    composer_.Rebind(*rig_, bc_, reg_.tuning);
    history_.Clear();
    walker_.Reset();
    flowPiece_ = -1;
    if (flowOn_ && !FlowUsable()) flowOn_ = false;
    contentGen_++;
}

bool DanceEngine::TakeLockLost(std::string* name)
{
    if (!lockLost_) return false;
    lockLost_ = false;
    if (name) *name = lostStyleName_;
    return true;
}

int DanceEngine::CoreStyle() const
{
    for (size_t i = 0; i < reg_.styles.size(); i++)
        if (reg_.styles[i].role == "core") return (int)i;
    return -1;
}

CompatibilityReport DanceEngine::RegisterCharacter(const RigModel& rig, const Character* sidecar,
                                                   const std::string& modelFileName)
{
    Stop();
    pending_.reset();   // bound for the old character
    modelFile_ = modelFileName;
    hasSidecar_ = sidecar != nullptr;
    if (sidecar) sidecar_ = *sidecar;
    const DescriptorChoice ch = ChooseDescriptor(rig, modelFileName, sidecar, reg_);
    CompatibilityReport rep = BindCharacter(rig, ch.desc, reg_, &bc_);
    rig_ = &rig;
    registered_ = rep.status == "OK";
    rigUnsupported_ = !registered_;
    style_ = lockedStyle_ = pendingStyle_ = -1;   // a new session chooses again (Start)
    lockedPhrase_ = -1;
    phraseSwitch_ = false;
    stylePending_ = false;

    // every per-frame buffer, sized once
    const size_t n = rig.joints.size();
    if (bc_.neutral.local.size() != n) bc_.neutral = RestPose(rig);
    rawIn_ = bc_.neutral;
    rawOut_ = bc_.neutral;
    blend_ = bc_.neutral;
    visible_ = bc_.neutral;
    prevVisible_ = bc_.neutral;
    runs_[0].Bind(rig, reg_, bc_);
    runs_[1].Bind(rig, reg_, bc_);
    composer_.Bind(rig, bc_, reg_.tuning);
    fade_.Bind((int)n);
    history_.Clear();
    coreStyle_ = CoreStyle();
    clock_ = MusicalClock(reg_.tuning.timing);
    state_ = DanceStateMachine(reg_.tuning);
    return rep;
}

void DanceEngine::Start(const SessionConfig& s)
{
    started_ = false;
    if (!content_ || !registered_ || !rig_) return;

    clock_.Reset();
    state_.Start();
    rng_ = SeededRandom(s.seed);
    history_.Clear();
    composer_.ResetFilter();
    nowSec_ = 0;
    activity_ = std::isfinite(s.activity) ? Clamp01(s.activity) : 0.65f;
    const int st = reg_.FindStyle(s.styleId);
    lockedStyle_ = (st >= 0 && reg_.styles[st].role != "core") ? st : -1;
    pendingStyle_ = -1;
    stylePending_ = false;
    style_ = lockedStyle_;
    lockedPhrase_ = s.phraseId.empty() ? -1 : reg_.FindPhrase(s.phraseId);
    phraseSwitch_ = false;
    countsInStyle_ = secondsInStyle_ = 0;
    energy_ = 0;
    confidence_ = 0;
    runsStarted_ = runsContinued_ = 0;
    in_ = 0;
    flowOn_ = s.flow && FlowUsable();
    walker_.Reset();
    flowPiece_ = -1;
    styleProvisional_ = false;
    styleWithoutBeat_ = false;
    rootYaw_ = rootX_ = rootZ_ = 0.f;
    flowYawRate_ = 0.f;

    // the first run: WarmUp (the state machine's start state) at beat 0, faded in from the neutral pose
    for (size_t j = 0; j < visible_.local.size(); j++) visible_.local[j] = bc_.neutral.local[j];
    RunPlan plan;
    const PlanSource src = PlanFor(state_.State(), false, &plan);
    StartRun(plan, src, 0.0, true);
    fade_.Retarget(visible_, (float)reg_.tuning.stateFadeSec);
    started_ = true;
}

void DanceEngine::Stop() { started_ = false; }

void DanceEngine::SetStyle(const std::string& styleId)
{
    const int st = reg_.FindStyle(styleId);
    pendingStyle_ = (st >= 0 && reg_.styles[st].role != "core") ? st : -1;
    stylePending_ = true;
}

void DanceEngine::SetPhrase(const std::string& phraseId)
{
    lockedPhrase_ = phraseId.empty() ? -1 : reg_.FindPhrase(phraseId);
    phraseSwitch_ = true;
}

bool DanceEngine::FlowUsable() const
{
    // the bound character can play every piece (a model without the body joints - a hand, the dog - dances Classic,
    // where the planner skips what it cannot play)
    if (flow_.Empty()) return false;
    for (const FlowPiece& p : flow_.pieces)
        if (p.motion < 0 || p.motion >= (int)bc_.motionUsable.size() || !bc_.motionUsable[p.motion]) return false;
    return true;
}

void DanceEngine::SetFlow(bool on)
{
    const bool v = on && FlowUsable();
    if (v == flowOn_) return;
    flowOn_ = v;
    if (started_) phraseSwitch_ = true;   // the playing run may be a 58-count recorded dance: switch at the next beat
}

void DanceEngine::SetActivity(float a)
{
    if (std::isfinite(a)) activity_ = Clamp01(a);
}

bool DanceEngine::StyleHasUsablePhrase(int style) const
{
    if (style < 0 || style >= (int)reg_.styles.size()) return false;
    for (const PoolEntry& e : reg_.styles[style].phrasePool) {
        const int pi = reg_.FindPhrase(e.phrase);
        if (pi >= 0 && pi < (int)bc_.phraseUsable.size() && bc_.phraseUsable[pi] && e.weight > 0.f && !e.menuOnly) return true;
    }
    return false;
}

PlanSource DanceEngine::PlanFor(DanceState st, bool returning, RunPlan* plan)
{
    const float bpmS = clock_.SmoothedBpm();
    const Tuning& t = reg_.tuning;
    plan->flowPiece = -1;
    // SURI (spike): flow mode - WarmUp and Peak walk the graph too (Silence keeps core idle)
    if (st != DanceState::Normal && st != DanceState::Silence && lockedPhrase_ < 0) {
        const int fs = lockedStyle_ >= 0 ? lockedStyle_ : style_;
        if (FlowFor(fs) && PlanFlow(fs, st == DanceState::Peak, plan)) return PlanSource::Pool;
    }
    if (st != DanceState::Normal)   // Silence, WarmUp, Peak: a core phrase with the state's tag (style lock or not)
        return PlanRun(reg_, bc_, coreStyle_, StateTag(st), bpmS, energy_, activity_, history_, &rng_, plan);

    if (stylePending_) { lockedStyle_ = pendingStyle_; stylePending_ = false; }

    // SURI (user, 2026-11-23; replaces 8.2's core free-run phrases): free-run in Normal keeps dancing - a locked dance
    // plays on, otherwise the current style's pool on the free-running clock; the style and its timers stay as they are
    const bool freeRun = clock_.Mode() == TimingMode::FreeRun;
    const bool followsBeat = clock_.Mode() == TimingMode::Soft || clock_.Mode() == TimingMode::Locked;

    int next;
    if (lockedStyle_ >= 0) next = lockedStyle_;                       // a locked style skips 10.3
    else if (freeRun && style_ >= 0 && StyleHasUsablePhrase(style_)) next = style_;   // no style choice without a beat
    else if (style_ >= 0 && styleProvisional_
             && (clock_.Mode() == TimingMode::Locked || (followsBeat && styleWithoutBeat_)))
        // p17-flow-tempo: chosen again once locked; user 2026-11-28: also once the clock follows a beat when the style
        // was chosen with none, and before the return rule below (01-house-124: Chillout chosen at 78 came back from a
        // Peak at 124 and was kept)
        next = ChooseStyle(reg_, -1, 0, 0, bpmS, energy_, confidence_, t);
    else if (returning || style_ < 0)                                 // 12: keep it if still valid, else no hysteresis
        next = (style_ >= 0 && StyleHasUsablePhrase(style_))
             ? style_ : ChooseStyle(reg_, -1, 0, 0, bpmS, energy_, confidence_, t);
    else next = ChooseStyle(reg_, style_, countsInStyle_, secondsInStyle_, bpmS, energy_, confidence_, t);
    if (next != style_) { style_ = next; countsInStyle_ = secondsInStyle_ = 0; }
    // p17-flow-tempo: a style chosen before the clock locked rests on a start-up tempo (04 chill-out at 80 read 86-90
    // for ~20 s, nearer Hip-Hop's centre) - it is chosen again, without hysteresis, at the first plan after the lock
    if (lockedStyle_ >= 0) styleProvisional_ = false;
    else if (clock_.Mode() == TimingMode::Locked) styleProvisional_ = false;
    else if (next != -1 && (styleProvisional_ || countsInStyle_ == 0)) styleProvisional_ = true;
    // user 2026-11-28: on real music the clock seldom locks (confidence under lockConf), so a style chosen with no beat
    // at all (held or free-run: the clock gliding up to the tempo) is also chosen again at the first plan once the clock
    // follows a beat (soft) - AIST Pop chosen at 78-88 played 18 s at 135, x1.5 its speed
    if (lockedStyle_ >= 0 || followsBeat) styleWithoutBeat_ = false;
    else if (next != -1 && (styleWithoutBeat_ || countsInStyle_ == 0)) styleWithoutBeat_ = true;
    // a locked dance: the phrase itself, at the style's count rate (an unusable one falls back to the style's pool)
    if (lockedPhrase_ >= 0 && lockedPhrase_ < (int)reg_.phrases.size() && lockedPhrase_ < (int)bc_.phraseUsable.size()
        && bc_.phraseUsable[lockedPhrase_]) {
        const BpmFit fit = (style_ >= 0) ? PhraseBpmFit(reg_.styles[style_], bpmS) : BpmFit{ 1.0f, 1.0f };
        plan->phrase = lockedPhrase_;
        plan->countRate = fit.countRate;
        plan->plays = RunPlays(reg_.phrases[lockedPhrase_], activity_);
        plan->safeMotion = -1;
        return PlanSource::Pool;
    }
    if (FlowFor(style_) && PlanFlow(style_, false, plan)) return PlanSource::Pool;   // SURI (spike): flow mode
    return PlanRun(reg_, bc_, style_, nullptr, bpmS, energy_, activity_, history_, &rng_, plan);
}

bool DanceEngine::FlowFor(int style) const
{
    if (!flowOn_) return false;
    // only a style locked from the menu that has no recordings (trance) plays Classic; in Auto a detected style
    // without recordings just has no preference (the detector misreads House as Trance - no switch to Classic)
    if (lockedStyle_ < 0 || style < 0 || style >= (int)reg_.styles.size()) return true;
    return flow_.StyleHasRecordings(reg_.styles[style].id);
}

bool DanceEngine::PlanFlow(int style, bool peak, RunPlan* plan)
{
    static const std::string kAny;
    const bool has = style >= 0 && style < (int)reg_.styles.size() && flow_.StyleHasRecordings(reg_.styles[style].id);
    const std::string& id = has ? reg_.styles[style].id : kAny;
    const float target = (peak ? flowTune_.energyPeak : flowTune_.energyCalm) + energy_ * flowTune_.energyMusic;
    // p17-flow-tempo: pieces recorded near the tempo a piece count plays at (half the music tempo in half time)
    const float rate = PieceRate();
    const float bpm = clock_.SmoothedBpm();
    const FlowPick pick = walker_.Next(flow_, flowPiece_, id, lockedStyle_ >= 0, target, &rng_,
                                       (std::isfinite(bpm) && bpm > 1.f) ? bpm * rate : 0.f);
    if (pick.piece < 0 || flow_.pieces[pick.piece].motion < 0) return false;
    plan->phrase = -1;
    plan->safeMotion = -1;
    plan->countRate = rate;
    plan->plays = 1;
    plan->flowPiece = pick.piece;
    flowJoin_ = pick.joinCounts;
    return true;
}

namespace {
float WrapDeg(float a) { a = std::fmod(a + 180.f, 360.f); if (a < 0.f) a += 360.f; return a - 180.f; }
}

void DanceEngine::ContinueRoot(int from, int to, float* yaw, float* x, float* z) const
{
    // continue where `from` ended: its end heading and spot, in the stage frame
    const FlowPiece& p = flow_.pieces[from];
    const FlowPiece& q = flow_.pieces[to];
    const float a = rootYaw_ * 3.14159265f / 180.f;
    const float c = std::cos(a), s = std::sin(a);
    float nx = rootX_ + c * p.endX + s * p.endZ;
    float nz = rootZ_ - s * p.endX + c * p.endZ;
    const float r = std::sqrt(nx * nx + nz * nz);
    // soft limits: no clamp at a join (UpdateFlowRoot pulls back gently); the hard clamp snapped the figure
    if (!flowTune_.softLimits && r > flowTune_.radiusH) { nx *= flowTune_.radiusH / r; nz *= flowTune_.radiusH / r; }
    *yaw = WrapDeg(rootYaw_ + p.endYawDeg - q.startYawDeg);
    *x = nx;
    *z = nz;
}

int DanceEngine::NaturalNext(int piece) const
{
    if (piece < 0 || piece >= (int)flow_.pieces.size()) return -1;
    for (const FlowEdge& e : flow_.pieces[piece].edges) if (e.natural) return e.to;
    return -1;
}

float DanceEngine::FlowFrontDeg() const
{
    // user 2026-11-29 ("in flow she keeps returning to ~20 degrees toward her right"): the root heading at which a
    // piece faces the camera. Hips yaw 0 in a piece is the neutral's facing (Idle_02: -23), not the camera; the output
    // turn (facing) then adds its own. So the camera is where the root plus the piece's Hips yaw cancel both.
    return WrapDeg(-(bc_.neutralHipsYawDeg + bc_.facingDeg));
}

void DanceEngine::StartFlowRoot(int piece)
{
    const FlowPiece& q = flow_.pieces[piece];
    if (flowPiece_ >= 0 && flowPiece_ < (int)flow_.pieces.size()) {
        float y, x, z;
        ContinueRoot(flowPiece_, piece, &y, &x, &z);
        rootYaw_ = y;
        rootX_ = x;
        rootZ_ = z;
    } else {
        rootYaw_ = WrapDeg(FlowFrontDeg() - q.startYawDeg);   // a walk start faces the camera; the spot is kept
    }
    flowPiece_ = piece;
    walker_.Played(piece, (float)flow_.pieceCounts);
}

void DanceEngine::UpdateFlowRoot(float dt, float bpmS)
{
    const int piece = runs_[in_].FlowPiece();
    if (piece < 0 || piece >= (int)flow_.pieces.size()) return;
    const FlowPiece& q = flow_.pieces[piece];
    const float bpm = (std::isfinite(bpmS) && bpmS > 1.f) ? bpmS : 120.f;
    const float tau = flowTune_.recentreCounts * 60.f / (bpm * PieceRate());
    const float k = tau > 0.f ? std::exp(-dt / tau) : 0.f;
    rootX_ *= k;
    rootZ_ *= k;
    const float r = std::sqrt(rootX_ * rootX_ + rootZ_ * rootZ_);
    if (r > flowTune_.radiusH) {
        // outside the radius: back toward it, at most limitPullHPerSec (soft) or at once (hard clamp)
        const float to = flowTune_.softLimits ? std::max(flowTune_.radiusH, r - flowTune_.limitPullHPerSec * dt)
                                              : flowTune_.radiusH;
        rootX_ *= to / r;
        rootZ_ *= to / r;
    }
    // the heading: the piece's middle heading pulled toward the camera; past headingMaxDeg back toward it, at most
    // limitTurnDegPerSec (soft) or at once (hard clamp - it snapped when the next piece's heading differed)
    const float mid = 0.5f * (q.startYawDeg + q.endYawDeg);
    const float front = FlowFrontDeg();
    const float h0 = WrapDeg(rootYaw_ + mid - front);
    // user 2026-11-29: the recordings turn slowly one way (Rokoko: +3..+9 deg per piece), and a plain pull lags behind a
    // steady turn by turn rate x tau (+10..+20 deg). The recording's known turn (FlowPiece::turnDegPerCount) is
    // cancelled in advance; a slow integral learns what is left (walks that mix recordings) (PI, Ti = 2 tau: damping
    // 0.7, settles in about 3 tau with ~4 % overshoot); it is kept within kFlowYawRateMax.
    const float countsPerSec = bpm * PieceRate() / 60.f;
    const float known = std::isfinite(q.turnDegPerCount) ? q.turnDegPerCount * countsPerSec : 0.f;
    if (tau > 0.f) {
        flowYawRate_ += h0 * dt / (2.f * tau * tau);
        flowYawRate_ = std::max(-kFlowYawRateMax, std::min(kFlowYawRateMax, flowYawRate_));
    }
    float h = h0 * k - (known + flowYawRate_) * dt;
    const float lim = flowTune_.headingMaxDeg;
    if (std::fabs(h) > lim) {
        const float sign = h > 0.f ? 1.f : -1.f;
        h = flowTune_.softLimits ? sign * std::max(lim, std::fabs(h) - flowTune_.limitTurnDegPerSec * dt) : sign * lim;
    }
    rootYaw_ = WrapDeg(h - mid + front);
    runs_[in_].SetRoot(rootYaw_, rootX_, rootZ_);
    // the natural successor goes on past the piece's end (the smoothing lead samples ahead), from its own root
    const int nat = flowTune_.seamlessNatural ? NaturalNext(piece) : -1;
    if (nat >= 0 && flow_.pieces[nat].motion >= 0) {
        float ny, nx, nz;
        ContinueRoot(piece, nat, &ny, &nx, &nz);
        runs_[in_].SetNext(flow_.pieces[nat].motion, ny, nx, nz);
    } else {
        runs_[in_].SetNext(-1, 0.f, 0.f, 0.f);
    }
}

FlowRootInfo DanceEngine::FlowRoot() const
{
    FlowRootInfo f;
    f.piece = started_ ? runs_[in_].FlowPiece() : -1;
    f.x = rootX_; f.z = rootZ_; f.yawDeg = rootYaw_;
    if (f.piece >= 0 && f.piece < (int)flow_.pieces.size()) {
        const FlowPiece& q = flow_.pieces[f.piece];
        f.headingDeg = WrapDeg(rootYaw_ + 0.5f * (q.startYawDeg + q.endYawDeg) - FlowFrontDeg());
    }
    return f;
}

double DanceEngine::GridStartSec(double startBeat) const
{
    const double beat = clock_.BeatPosition();
    const double bpmS = (double)clock_.SmoothedBpm();
    if (!(bpmS > 0) || !(beat > startBeat)) return nowSec_;
    const double back = (beat - startBeat) * 60.0 / bpmS;
    return std::isfinite(back) ? nowSec_ - back : nowSec_;
}

void DanceEngine::StartRun(const RunPlan& plan, PlanSource src, double startBeat, bool byStateChange)
{
    runs_[in_].SetFadingOut();   // 7.5 rule 5 with 8.5: the outgoing run keeps wrapping its tails during the fade
    in_ = 1 - in_;               // the playing run becomes the outgoing one
    if (plan.flowPiece >= 0 && plan.flowPiece < (int)flow_.pieces.size()) {
        StartFlowRoot(plan.flowPiece);
        runs_[in_].StartPiece(plan.flowPiece, flow_.pieces[plan.flowPiece].motion, flow_.pieceCounts, startBeat,
                              GridStartSec(startBeat), PieceRate());
        runs_[in_].SetRoot(rootYaw_, rootX_, rootZ_);
    } else {
        flowPiece_ = -1;   // any other run: the walk starts again afterwards
        runs_[in_].Start(plan, startBeat, GridStartSec(startBeat));
    }
    history_.Push(plan.phrase);
    source_ = src;
    runsStarted_++;
    byStateChange_ = byStateChange;
}

int DanceEngine::UpdateRun(int which, float dt, ActiveLayer* layers)
{
    const float bpmS = clock_.SmoothedBpm();
    // dance-motion-check (2026-11-25): no lead for flow pieces - a piece is not a loop, so the lead clamped its last
    // key for a frame and skipped the next piece's first frame (a catch-up step ~3x at every cut); the smoothing lag
    // it compensates is one frame (smoothingSec 0.03)
    const float lead = runs_[which].FlowPiece() >= 0 ? 0.f
                     : TrackLeadCounts((float)reg_.tuning.smoothingSec, bpmS, runs_[which].CountRate());
    return runs_[which].Update(clock_.BeatPosition(), nowSec_, dt, bpmS, lead, layers);
}

void DanceEngine::OutputNeutral(Pose* out) const
{
    if (!out) return;
    const size_t n = bc_.neutral.local.size();
    if (out->local.size() != n) out->local.resize(n);
    for (size_t j = 0; j < n; j++) out->local[j] = bc_.neutral.local[j];
    ApplyFacing(out);
}

void DanceEngine::ApplyFacing(Pose* out) const
{
    // user 2026-11-26: the whole figure turns so the neutral's chest faces the camera (BoundCharacter::facing) - a rigid
    // turn of the output only, so feet, fades and every captured motion stay as they were
    const int h = bc_.facingJoint;
    if (!out || h < 0 || h >= (int)out->local.size()) return;
    JointPose& jp = out->local[h];
    jp.r = Normalize(Mul(bc_.facing, jp.r));
    jp.t = Rotate(bc_.facing, jp.t);
}

void DanceEngine::Update(const MusicSnapshot& m, float dtSec, Pose* out)
{
    // 1. 13.1
    const float dt = SanitizeDt(dtSec);
    if (!started_ || !registered_) { OutputNeutral(out); return; }
    if (std::isfinite(m.energy)) energy_ = Clamp01(m.energy);
    confidence_ = std::isfinite(m.confidence) ? Clamp01(m.confidence) : 0.f;
    if (m.silent) confidence_ = 0.f;

    // 2. clock and states, same snapshot and dt
    const double beat0 = clock_.BeatPosition();
    clock_.Update(m, dt);
    const StateChange sc = state_.Update(m, dt);
    nowSec_ += (double)dt;
    const double beat = clock_.BeatPosition();
    const float bpmS = clock_.SmoothedBpm();
    const DanceState st = state_.State();
    if (st == DanceState::Normal && !sc.changed && clock_.Mode() != TimingMode::FreeRun) {
        secondsInStyle_ += (double)dt;
        countsInStyle_ += (beat - beat0) * (double)runs_[in_].CountRate();
    }

    UpdateFlowRoot(dt, bpmS);   // SURI (spike): the playing piece's re-centre

    // 3. a state change interrupts the run at once - except in flow between the walking states (WarmUp, Normal, Peak):
    // the playing piece finishes and the next one takes the new state's energy (dance-motion-check 2026-11-25: on
    // 03-hiphop-92 the false Peak flips cut a piece mid-way 5 times a minute, each a morph). Silence still cuts.
    const bool walking = [](DanceState s) { return s == DanceState::WarmUp || s == DanceState::Normal || s == DanceState::Peak; }(st);
    const bool keepPiece = sc.changed && walking && runs_[in_].FlowPiece() >= 0 && lockedPhrase_ < 0 &&
                           FlowFor(lockedStyle_ >= 0 ? lockedStyle_ : style_);
    const bool interrupt = sc.changed && !keepPiece;
    // flow plan Task 7: Normal that keeps the WarmUp piece has a style at once (the card showed none for a piece), chosen
    // as at a first plan, and marked as chosen before the beat when the clock follows none yet
    if (keepPiece && st == DanceState::Normal && style_ < 0 && lockedStyle_ < 0) {
        style_ = ChooseStyle(reg_, -1, 0, 0, clock_.SmoothedBpm(), energy_, confidence_, reg_.tuning);
        countsInStyle_ = secondsInStyle_ = 0;
        const TimingMode m = clock_.Mode();
        styleProvisional_ = style_ >= 0 && m != TimingMode::Locked;
        styleWithoutBeat_ = style_ >= 0 && m != TimingMode::Soft && m != TimingMode::Locked;
    }
    if (interrupt) {
        RunPlan plan;
        const PlanSource src = PlanFor(st, st == DanceState::Normal, &plan);
        const double rate = (double)(plan.phrase >= 0 ? SafeRate(plan.countRate) : 1.f);
        const double startBeat = std::floor(beat * rate) / rate;   // ruling "Grid start after a state change"
        const float fadeSec = sc.fadeSec > 0.f ? sc.fadeSec : (float)reg_.tuning.stateFadeSec;   // 0 = the default, with or without a fade
        if (fade_.Active()) fade_.Retarget(visible_, fadeSec);
        else fade_.Start(fadeSec);
        StartRun(plan, src, startBeat, true);
        if (st == DanceState::Normal) phraseSwitch_ = false;   // this Normal run already honours SetPhrase
    }

    // 3b. SetPhrase: a new run at the next beat in Normal, with the phrase's crossfade (a pending style applies too)
    if (phraseSwitch_ && !sc.changed && st == DanceState::Normal && std::floor(beat) > std::floor(beat0)) {
        phraseSwitch_ = false;
        RunPlan plan;
        const PlanSource src = PlanFor(st, false, &plan);
        const double rate = (double)(plan.phrase >= 0 ? SafeRate(plan.countRate) : 1.f);
        const double startBeat = std::floor(beat * rate) / rate;
        const float counts = plan.phrase >= 0 ? reg_.phrases[plan.phrase].crossfadeCounts : kSafeCrossfadeCounts;
        const float sec = CrossfadeSeconds(counts, bpmS, reg_.tuning.fade);
        if (fade_.Active()) fade_.Retarget(visible_, sec);
        else fade_.Start(sec);
        StartRun(plan, src, startBeat, false);
    }

    // 4. the incoming run; its end plans the next one. AtEnd and EndBeat do not depend on this frame's Update (the
    // minimum-hold extension in Update only happens while AtEnd is false), so the end is decided first: a run that
    // carries on is extended before its Update, and the tails of its last play wrap into the next one (7.5 rule 5).
    // A run that ends into another one is marked fading out before its Update, so it wraps in the same way (8.5).
    int nIn = 0;
    int nOut = 0;
    bool outDone = false;
    if (!interrupt && pending_ && runs_[in_].AtEnd(beat, nowSec_)) {
        // M6 (13.5): reloaded content swaps at the run end; the old runs belong to the old content, so the new run
        // fades from the frozen visible pose
        const double endBeat = runs_[in_].EndBeat(nowSec_);
        ApplyPending();
        RunPlan plan;
        const PlanSource src = PlanFor(st, false, &plan);
        const float counts = plan.phrase >= 0 ? reg_.phrases[plan.phrase].crossfadeCounts : kSafeCrossfadeCounts;
        fade_.Retarget(visible_, CrossfadeSeconds(counts, bpmS, reg_.tuning.fade));
        StartRun(plan, src, endBeat, false);
        nIn = UpdateRun(in_, dt, layersIn_);
        outDone = true;
    } else if (!interrupt && runs_[in_].AtEnd(beat, nowSec_)) {
        const double endBeat = runs_[in_].EndBeat(nowSec_);
        RunPlan plan;
        const PlanSource src = PlanFor(st, false, &plan);
        const RunPlayer& cur = runs_[in_];
        const bool same = plan.phrase == cur.Phrase() && plan.safeMotion == cur.SafeMotion() &&
                          plan.flowPiece == cur.FlowPiece() &&
                          SafeRate(plan.countRate) == cur.CountRate();   // Neutral -> Neutral counts too (no fade to itself)
        if (same) {
            // the same phrase (or safe motion) at the same rate: the run carries on in place, with no fade into
            // itself
            runs_[in_].Extend(plan.plays, GridStartSec(endBeat));
            history_.Push(plan.phrase);
            source_ = src;
            runsContinued_++;
            nIn = UpdateRun(in_, dt, layersIn_);
        } else {
            // the ended run's frame on the boundary: it keeps playing as the outgoing run (8.5), so the layer that
            // ended tails and its count-0 layer ramps in (7.5 rule 5), as in a carry-on
            runs_[in_].SetFadingOut();
            nIn = UpdateRun(in_, dt, layersIn_);
            for (int i = 0; i < nIn; i++) layersOut_[i] = layersIn_[i];   // this frame's outgoing layers
            nOut = nIn;
            outDone = true;
            // SURI (spike): a moving flow join (FineDance-style): the ended piece's recording goes on - its natural
            // successor plays as the outgoing run, from the same root - while the next piece fades in
            const int cont = (plan.flowPiece >= 0 && flowTune_.movingJoin && !fade_.Active() && cur.FlowPiece() >= 0)
                                 ? NaturalNext(cur.FlowPiece()) : -1;
            lastJoinMoving_ = false;
            // a natural join: the next piece is the recording's own continuation (the same frame) - it plays on with
            // no fade at all (a fade from the frozen pose stalled the figure at every second join)
            const bool natural = plan.flowPiece >= 0 && flowTune_.seamlessNatural && !fade_.Active() &&
                                 cur.FlowPiece() >= 0 && NaturalNext(cur.FlowPiece()) == plan.flowPiece;
            if (natural) {
                StartRun(plan, src, endBeat, false);
                nIn = UpdateRun(in_, dt, layersIn_);
            } else if (cont >= 0 && cont != plan.flowPiece && flow_.pieces[cont].motion >= 0) {
                const float bpm = (std::isfinite(bpmS) && bpmS > 1.f) ? bpmS : 120.f;
                const float counts = std::max((float)flowJoin_, flowTune_.movingJoinCounts);
                const float sec = std::max(counts * 60.f / (bpm * PieceRate()), 0.1f);
                float cy, cx, cz;
                ContinueRoot(cur.FlowPiece(), cont, &cy, &cx, &cz);
                fade_.Start(sec);
                StartRun(plan, src, endBeat, false);
                const int out = 1 - in_;
                runs_[out].StartPiece(cont, flow_.pieces[cont].motion, flow_.pieceCounts, endBeat,
                                      GridStartSec(endBeat), PieceRate());
                runs_[out].SetRoot(cy, cx, cz);
                runs_[out].SetFadingOut();
                nOut = UpdateRun(out, dt, layersOut_);
                nIn = UpdateRun(in_, dt, layersIn_);
                lastJoinMoving_ = true;
            } else {
            // (merge 2026-11-25: the plain cut into the natural successor from suri/p17-flow-joins 6bd580b is the
            // `natural` branch above - FlowTuning::seamlessNatural)
            if (plan.flowPiece >= 0) {
                // SURI (spike): a flow join fades from the frozen pose (the end of the last piece, which the next one
                // starts near) over the edge's join counts - no minimum fade, and the ended piece does not wrap
                const float bpm = (std::isfinite(bpmS) && bpmS > 1.f) ? bpmS : 120.f;
                float sec = (float)flowJoin_ * 60.f / (bpm * PieceRate());
                if (sec < 0.1f) sec = 0.1f;
                // the source coasts to rest instead of stopping dead (a recording's last piece has no continuation)
                if (flowTune_.coastSec > 0.f) fade_.RetargetCoasting(visible_, prevVisible_, lastDt_, sec, flowTune_.coastSec);
                else fade_.Retarget(visible_, sec);
            } else {
            const float counts = plan.phrase >= 0 ? reg_.phrases[plan.phrase].crossfadeCounts : kSafeCrossfadeCounts;
            const float sec = CrossfadeSeconds(counts, bpmS, reg_.tuning.fade);   // fixed from now on (13.3)
            if (fade_.Active()) fade_.Retarget(visible_, sec);
            else fade_.Start(sec);
            }
            StartRun(plan, src, endBeat, false);
            nIn = UpdateRun(in_, dt, layersIn_);
            }
        }
    } else {
        nIn = UpdateRun(in_, dt, layersIn_);
    }

    // 5. the live outgoing run keeps advancing during its fade
    if (fade_.Active() && !fade_.FromFrozen() && !outDone) nOut = UpdateRun(1 - in_, dt, layersOut_);

    // 6. compose, blend, post-process once
    const float factor = clock_.IntensityFactorSmoothed();
    composer_.ComposeLayers(reg_, layersIn_, nIn, activity_, factor, &rawIn_);
    const Pose* raw = &rawIn_;
    if (fade_.Active()) {
        const Pose* from = &fade_.Frozen();
        if (!fade_.FromFrozen()) {
            composer_.ComposeLayers(reg_, layersOut_, nOut, activity_, factor, &rawOut_);
            from = &rawOut_;
        }
        BlendPoses(*from, rawIn_, fade_.Weight(), &blend_);
        raw = &blend_;
    }
    lastRawBlended_ = raw == &blend_;
    if (prevVisible_.local.size() == visible_.local.size())   // SURI (spike, flow): for a coasting retarget
        for (size_t j = 0; j < visible_.local.size(); j++) prevVisible_.local[j] = visible_.local[j];
    lastDt_ = dt;
    composer_.PostProcess(*raw, dt, &visible_);
    fade_.Advance(dt);

    if (out) {
        const size_t n = visible_.local.size();
        if (out->local.size() != n) out->local.resize(n);
        for (size_t j = 0; j < n; j++) out->local[j] = visible_.local[j];
        ApplyFacing(out);
    }
}

const Pose& DanceEngine::LastRaw() const { return lastRawBlended_ ? blend_ : rawIn_; }

EngineStatus DanceEngine::Status() const
{
    EngineStatus s;
    s.state = state_.State();
    s.mode = clock_.Mode();
    s.bpm = clock_.SmoothedBpm();
    const bool hasStyle = style_ >= 0 && style_ < (int)reg_.styles.size();
    s.styleId = hasStyle ? reg_.styles[style_].id.c_str() : "";
    s.styleName = hasStyle ? reg_.styles[style_].name.c_str() : "";
    const int ph = started_ ? runs_[in_].Phrase() : -1;
    s.phraseId = (ph >= 0 && ph < (int)reg_.phrases.size()) ? reg_.phrases[ph].id.c_str() : "";
    const int fp = started_ ? runs_[in_].FlowPiece() : -1;
    s.flow = fp >= 0 && fp < (int)flow_.pieces.size();
    if (s.flow) {
        const int mi = flow_.pieces[fp].motion;
        s.phraseId = (mi >= 0 && mi < (int)reg_.motions.size()) ? reg_.motions[mi].id.c_str() : "";
    }
    s.styleLocked = lockedStyle_ >= 0;
    s.phraseLocked = lockedPhrase_ >= 0;
    s.stylePending = stylePending_;
    s.pendingStyleId = (stylePending_ && pendingStyle_ >= 0 && pendingStyle_ < (int)reg_.styles.size())
                     ? reg_.styles[pendingStyle_].id.c_str() : "";
    s.fading = started_ && fade_.Active();
    if (rigUnsupported_) s.status = "RIG_UNSUPPORTED";
    else if (!started_) s.status = "NOT_STARTED";
    else if (source_ == PlanSource::Neutral) s.status = "NO_ELIGIBLE_CONTENT";
    else s.status = "OK";
    s.nonFinite = composer_.NonFiniteCount();
    return s;
}

EngineRunInfo DanceEngine::RunInfo() const
{
    EngineRunInfo r;
    const RunPlayer& rp = runs_[in_];
    r.startBeat = rp.StartBeat();
    r.countRate = rp.CountRate();
    r.lengthCounts = rp.LengthCounts();
    r.runsStarted = runsStarted_;
    r.runsContinued = runsContinued_;
    r.byStateChange = byStateChange_;
    r.source = source_;
    r.safeMotion = rp.SafeMotion();
    r.fadeFromFrozen = fade_.Active() && fade_.FromFrozen();
    r.fadeSeconds = fade_.Seconds();
    return r;
}

} // namespace dance
