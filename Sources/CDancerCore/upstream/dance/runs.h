// runs.h
//
// Phase 17 M4 Task 3: the run player (spec 8.1, 8.3, 8.4, 9.2, 13.2). One phrase played `plays` times in a row (a
// run), held for at least tuning.minRunSec, with the layer spans, one ClipPlayer per layer and the track lead that
// compensates the smoothing lag (planning ruling "Smoothing lag").
// Phase 17 M4 Task 4: the crossfade between runs and the frozen-pose retarget (spec 8.5, 13.3).
// Phase 17 layer blend: a layer that starts or ends inside a phrase blends in and out over tuning.layerBlendCounts
// (spec 7.5).
// Per-frame code: RunPlayer Start, StartSafe and Update and every Crossfade call except Bind allocate nothing and
// throw nothing (every buffer is a fixed array or sized in Bind).
#pragma once

#include "dance/bind.h"
#include "dance/compose.h"
#include "dance/content.h"
#include "dance/motion.h"
#include "dance/planner.h"
#include "dance/rig.h"
#include <stddef.h>
#include <vector>

namespace dance {

// The lead, in counts, at which track motions are evaluated: smoothingSec * bpmS / 60 * countRate (planning ruling).
// Non-finite or negative inputs give 0.
float TrackLeadCounts(float smoothingSec, float bpmS, float countRate);

class RunPlayer {
public:
    RunPlayer();

    // rig, reg and bc must outlive the player (or the next Bind). Clears the current run. Also builds the synthetic
    // layer StartSafe uses, so a safe-motion run start allocates nothing. Reads reg.tuning.minRunSec and
    // reg.tuning.layerBlendCounts (non-finite or negative: 0, no blend).
    void Bind(const RigModel& rig, const Registry& reg, const BoundCharacter& bc);

    // Starts a run of plan.phrase (count 0 at startBeat). plan.phrase == -1 with plan.safeMotion >= 0 calls StartSafe;
    // plan.phrase == -1 without a safe motion (Neutral) is an empty 8-count run of one play. A phrase that is out of
    // range, unusable for the bound character or whose primary is unusable (the planner never picks one) gives an
    // empty run of its length (no layers, no crash). Accents whose motion is unusable are dropped (13.2). At most
    // kMaxComposeLayers layers are kept. countRate <= 0 or non-finite counts as 1; plays < 1 counts as 1.
    // nowSec is the time of startBeat: minRunSec (8.4) is measured from it. A run that starts on the grid in the
    // past (a run end at EndBeat, or a state change at floor(beat * countRate) / countRate) is given the time at
    // which the clock passed that beat, so its minimum hold counts from its first count, not from the Start call
    // (DanceEngine does this; see engine.h).
    void Start(const RunPlan& plan, double startBeat, double nowSec);

    // 13.2 step 3: the registry motion as a one-layer primary phrase of 8 counts (weight 1, every region the motion
    // touches), plays = 1, countRate = 1. An unusable or out-of-range motion gives an empty 8-count run.
    // nowSec as Start. Allocates nothing (the synthetic layer is built in Bind).
    void StartSafe(int motion, double startBeat, double nowSec);
    // SURI (spike, flow dance): one piece - the motion as a one-layer primary run of lengthCounts counts, plays = 1,
    // countRate = 1, no minimum hold (minRunSec does not apply). Allocates nothing.
    // countRate: piece counts per beat (0.5 = half time; p17-flow-tempo)
    void StartPiece(int piece, int motion, int lengthCounts, double startBeat, double nowSec, float countRate = 1.f);
    // The root base its layers carry (ActiveLayer::root); cleared by every Start.
    void SetRoot(float yawDeg, float x, float z);
    // A piece run's natural successor (motion -1: none) with the root base it continues on. The track layer is
    // sampled a little ahead of the clock (the smoothing lead); past the piece's end it samples this motion instead
    // of holding the last key, so a natural join does not hold and then skip ahead. Cleared by every Start.
    void SetNext(int motion, float yawDeg, float x, float z);

    // Continues the current run past its end instead of starting the same phrase again: adds `plays` whole phrases
    // (< 1 counts as 1) to the run end and measures a new minimum hold from boundarySec (the time of the boundary just
    // reached; see Start). Counts, clip players and layer state carry on, so nothing restarts. Allocates nothing.
    void Extend(int plays, double boundarySec);

    // The run keeps playing as the outgoing run of a crossfade (8.5): from now on its plays past the end wrap as if
    // the run continued (7.5 rule 5), so the layer that ended tails and a layer at count 0 ramps in. Call it before
    // the Update of the frame on which the fade away from this run starts. Start and StartSafe clear it.
    void SetFadingOut();

    // One frame. count = (beatPosition - startBeat) * countRate (8.1); a layer is active while
    // start <= countInPhrase < end. Its count is countInPhrase - start, except that a whole-phrase layer
    // (start 0, end lengthCounts) of a looping motion counts from the run start (planning ruling "Clip time across
    // repeats"). Track layers receive count + leadCounts. Clip players restart (t = 0, not advanced on that frame)
    // when a partial layer becomes active or starts a new play, and once per run for whole-phrase layers; otherwise
    // they advance by dtSec at the rate of 9.2. Fills `layers` (room for kMaxComposeLayers) with the active ones and
    // returns their count. Also extends the run by whole phrases while its end boundary is reached before minRunSec
    // (8.4), so call it every frame (AtEnd does not depend on it: it may be asked before or after Update).
    // 7.5, with b = layerBlendCounts > 0: a layer that is not whole-phrase ramps in over [start, start + b) (weight *
    // smoothstep) and keeps playing for b counts past its end (a tail: outgoing = true, its count and clip time
    // continue). Per region, a primary's tail holds its full weight on the regions the incoming primaries of this
    // frame cover (holdMask) and ramps down on the others (ActiveLayer::ramp); an accent's tail always ramps down.
    // A tail past the phrase end plays in [0, b) of the next play only when the run continued into that play (it was
    // extended, planned with more plays, or keeps playing as a fading-out run: SetFadingOut), and a layer at count 0
    // ramps in only then (and only when it was not playing at the end of the previous play). A layer that becomes
    // active again ends its tail at once. Each slot gives at most one layer, so the count never exceeds
    // kMaxComposeLayers.
    int Update(double beatPosition, double nowSec, float dtSec, float bpmS, float leadCounts, ActiveLayer* layers);

    // True once the run's end boundary (plays phrases, plus the phrases added by the minimum hold) is reached and
    // nowSec - start >= tuning.minRunSec.
    bool AtEnd(double beatPosition, double nowSec) const;
    // The beat of the boundary at which the run is planned to end, given the extensions made by Update and, when the
    // current end boundary has already been passed before minRunSec at nowSec, one phrase more.
    double EndBeat(double nowSec) const;

    int Phrase() const { return phrase_; }        // registry phrase index; -1 for the safe motion and Neutral
    int SafeMotion() const { return safeMotion_; } // registry motion index of a safe-motion run, else -1
    int FlowPiece() const { return piece_; }       // the flow piece of a piece run, else -1
    float CountRate() const { return countRate_; }
    double StartBeat() const { return startBeat_; }
    int Plays() const { return plays_; }           // as planned (before the minimum hold)
    int LengthCounts() const { return length_; }
    int LayerCount() const { return nSlots_; }     // usable layers of this run
    double CountInPhrase(double beatPosition) const;   // fmod((beat - startBeat) * countRate, lengthCounts), >= 0
    double RunCount(double beatPosition) const;        // (beat - startBeat) * countRate, >= 0

    size_t CapacitySignature() const;              // test only: hash of the internal buffers' addresses and sizes

private:
    struct Slot {
        int motion;
        bool accent;
        float weight;
        unsigned regionMask;
        float start, end;
        bool stretch;
        bool whole;            // covers the whole phrase and counts from the run start
        bool clip;             // a clip motion (has a player)
        float clipDuration;
        bool needStart;        // whole layers: restart the player on the next active frame
        long long lastAct;     // the activation (play index) the layer played last frame, window or tail; -1 = absent
    };

    void Clear(double startBeat, double nowSec);
    bool AddLayer(int motion, bool accent, float weight, unsigned regionMask, float start, float end, bool stretch);
    double EndCounts(double nowSec) const;
    double MinRunSec() const { return piece_ >= 0 ? 0.0 : minRunSec_; }

    const RigModel* rig_;
    const Registry* reg_;
    const BoundCharacter* bc_;
    int phrase_, safeMotion_;
    float countRate_;
    int plays_, length_;
    long long endPlays_;       // plays including the minimum-hold extensions
    double startBeat_, startSec_;
    double lastRunCount_;      // the run count of the last Update
    double minRunSec_;
    double blend_;             // layerBlendCounts (7.5), >= 0
    bool fadingOut_;           // the outgoing run of a crossfade: its plays past the end wrap (SetFadingOut)
    int nSlots_;
    Slot slots_[kMaxComposeLayers];
    ClipPlayer players_[kMaxComposeLayers];
    Layer safeLayer_;          // StartSafe's synthetic layer (no regions: every region the motion touches), from Bind
    int piece_;                // StartPiece: the flow piece, else -1
    bool root_;
    float rootYaw_, rootX_, rootZ_;
    int nextMotion_ = -1;      // SetNext
    float nextYaw_ = 0.f, nextX_ = 0.f, nextZ_ = 0.f;
};

// 8.5: the length of a fade into a phrase, in seconds: crossfadeCounts * 60 / bpmS, clamped to f.minSec..f.maxSec.
// bpmS <= 0 or non-finite (no tempo) and a non-finite crossfadeCounts give f.maxSec; crossfadeCounts <= 0 gives
// f.minSec. A non-finite or negative f.minSec counts as 0, and an f.maxSec below it (or non-finite) as f.minSec.
// The result is always finite. Called once when the fade starts: its length is then fixed (13.3).
float CrossfadeSeconds(float crossfadeCounts, float bpmS, const FadeTuning& f);

// 3x^2 - 2x^3 with x clamped to 0..1; NaN gives 0.
float Smoothstep01(float x);

// One fade between runs (8.5). At most one is active. The caller owns the poses: during a fade the visible raw pose
// is BlendPoses(source, incoming raw, Weight()), where source is Frozen() when FromFrozen(), else the live outgoing
// run's raw pose, and it is post-processed once. Start and Retarget set the elapsed time to 0, so the frame that
// calls them blends with weight 0 (the source exactly); call Advance(dt) once per frame after the blend.
class Crossfade {
public:
    Crossfade();

    // Sizes the frozen pose to jointCount joints (identity rotation, zero translation, unit scale; < 0 counts as 0)
    // and ends any fade. The only call that allocates.
    void Bind(int jointCount);

    // A fade from the live outgoing run, of `seconds` (fixed from now on, 13.3). seconds <= 0 or non-finite ends the
    // fade at once (Active() false, Weight() 1).
    void Start(float seconds);

    // A retarget (a state change in the middle of a fade, or any change that must not jump): copies `visible` (the
    // last post-processed pose) into the frozen pose and starts a new fade of `seconds` from it (FromFrozen() true).
    // A `visible` whose size differs from Bind's leaves the frozen pose and the source as they were and only
    // restarts the timing as Start does. visible may be Frozen() itself.
    void Retarget(const Pose& visible, float seconds);

    // SURI (spike, flow): a retarget whose source does not stop dead: each joint keeps the motion it had (visible
    // vs prev, dtPrev apart) and coasts to rest with time constant tauSec (the frozen pose moves on by
    // vel * tau * (1 - exp(-t / tau))). A freeze stopped every joint in one frame - a visible jump at a join with no
    // continuation. Size mismatch or a bad dtPrev: as Retarget. Allocation-free.
    void RetargetCoasting(const Pose& visible, const Pose& prev, float dtPrev, float seconds, float tauSec);

    // Adds dtSec (NaN, Inf or <= 0: nothing). The fade ends (Active() false, FromFrozen() false) once the elapsed
    // time reaches its length.
    void Advance(float dtSec);

    bool Active() const { return active_; }
    float Weight() const;                          // Smoothstep01(elapsed / seconds) while active, else 1
    bool FromFrozen() const { return fromFrozen_; } // the source is the frozen pose (only while active)
    const Pose& Frozen() const { return frozen_; }
    float Seconds() const { return seconds_; }     // the length of the last fade started (0 for one that ended at once)

private:
    void Begin(float seconds, bool fromFrozen);

    Pose frozen_;
    float seconds_;
    double elapsed_;
    bool active_, fromFrozen_;
    // RetargetCoasting: the pose at the retarget, each joint's angular velocity (axis * rad/s) and translation velocity
    Pose base_;
    std::vector<Vec3> velR_, velT_;
    bool coast_ = false;
    float coastTau_ = 0.f;
};

} // namespace dance
