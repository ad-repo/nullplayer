// engine.h
//
// Phase 17 M4 Task 6: DanceEngine (spec 3, 8.5, 10.1, 12, 13.1, 13.2). One per-frame Update ties the musical clock,
// the state machine, the run player, the crossfade, the planner and the composer together.
//
// Per frame (docs/dance/architecture.md): the caller adds the audio to its BeatTracker, takes one
// Snapshot(tuning.latencyMs) and passes it to Update. Update, its callees and Status allocate nothing, throw nothing
// and touch no files (3, 18): every buffer is sized in RegisterCharacter, and Status returns pointers into the
// registry. LoadContent and RegisterCharacter allocate; call them while stopped.
#pragma once

#include "dance/bind.h"
#include "dance/compose.h"
#include "dance/content.h"
#include "dance/dance_state.h"
#include "dance/flow.h"
#include "dance/music.h"
#include "dance/musical_clock.h"
#include "dance/planner.h"
#include "dance/pose.h"
#include "dance/rig.h"
#include "dance/runs.h"
#include "dance/seeded_random.h"
#include <memory>
#include <stdint.h>
#include <string>

namespace dance {

struct SessionConfig {
    std::string styleId;     // "" = Auto; an unknown id or a core style counts as Auto
    std::string phraseId;    // "" = any; else this dance (phrase) is locked in Normal (the style should hold it)
    uint64_t seed = 0;
    float activity = 0.65f;  // clamped to 0..1 (NaN: 0.65)
    bool flow = false;       // SURI (spike): flow dance - Normal walks the flow graph's pieces (needs flow/graph.json)
};

struct EngineStatus {
    DanceState state;
    TimingMode mode;
    float bpm;               // MusicalClock::SmoothedBpm()
    const char* styleId;     // the planner's current dance style (the locked one when locked); "" when none
    const char* styleName;   // its name; "" when none
    const char* phraseId;    // the playing (incoming) run's phrase; "" for the safe motion, neutral and when stopped
    bool styleLocked;
    bool phraseLocked;       // a dance (phrase) is locked (SetPhrase / SessionConfig::phraseId)
    bool stylePending;       // a SetStyle request waits for the next Normal planning (run end or return to Normal)
    const char* pendingStyleId;   // that request's style id; "" when none or when the request is Auto
    bool fading;
    const char* status;      // "OK" | "NO_ELIGIBLE_CONTENT" | "RIG_UNSUPPORTED" | "NOT_STARTED"
    int nonFinite;           // PoseComposer::NonFiniteCount() (13.1 debug counter)
    bool flow;               // SURI (spike): the playing run is a flow piece (phraseId is then its motion id)
};

// SURI (spike): the flow root base of the playing piece (tests and the preview)
// yawDeg: the root yaw itself; headingDeg: the piece's middle heading against the camera (0 = facing it, the
// re-centre's measure: root + piece Hips yaw - FlowFrontDeg)
struct FlowRootInfo { int piece; float x, z, yawDeg; float headingDeg = 0.f; };

// Test and preview view of the playing run (no strings).
struct EngineRunInfo {
    double startBeat;        // the incoming run's count 0
    float countRate;
    int lengthCounts;        // its phrase length (8 for the safe motion and neutral)
    long long runsStarted;   // every run start since Start (state changes and run ends)
    long long runsContinued; // run ends that drew the playing phrase (or safe motion) again at the same countRate:
                             // the run was extended in place (no new run, no fade)
    bool byStateChange;      // the playing run was started by a state change (or by Start)
    PlanSource source;       // where its plan came from (Neutral = NO_ELIGIBLE_CONTENT)
    int safeMotion;          // registry motion of a safe-motion run, else -1
    bool fadeFromFrozen;     // a fade is active and its source is the frozen pose
    float fadeSeconds;       // the length of the last fade started
};

// Not copyable or movable: its run players and composer keep pointers into its own registry and binding, so a copy
// would read the source's content. Hold one engine in one place (by value, or through a unique_ptr).
class DanceEngine {
public:
    DanceEngine();
    DanceEngine(const DanceEngine&) = delete;              // also suppresses the implicit moves
    DanceEngine& operator=(const DanceEngine&) = delete;

    // 13.5 (M4: only while stopped; returns false and changes nothing while started). Loads root with LoadContent;
    // on an error the old content stays and diag gets the diagnostics (diag may be nullptr). A successful load
    // drops the registered character (call RegisterCharacter again: its indices belong to the old registry) and the
    // style lock, the pending SetStyle and the current style.
    bool LoadContent(const std::wstring& root, Diagnostics* diag);

    // M6, 13.5 reload (any time, not per frame: it parses files and allocates). Loads and validates root into a new
    // registry and flow graph, and binds the registered character to it; the active content is not touched. False on a
    // content error or when the new content cannot pose the character (diag gets why; nothing changes). On success the
    // content is active at once when the engine is stopped, else pending until the next run end inside Update, where
    // it swaps: the new run fades from the frozen visible pose, the clock and the states run on (their tuning applies
    // at the next Start), the style lock, the dance lock and the current style are found again by id. A locked style
    // that is gone goes back to Auto (TakeLockLost). A second call while one is pending replaces it (two registries at
    // most). Without a registered character it is LoadContent.
    bool QueueContent(const std::wstring& root, Diagnostics* diag);
    bool ContentPending() const { return (bool)pending_; }
    long long ContentGeneration() const { return contentGen_; }   // +1 at every content swap (and LoadContent)
    // True once after a swap dropped the style lock because its style is gone; *name gets that style's name
    bool TakeLockLost(std::string* name);

    // 5.3: ChooseDescriptor(rig, modelFileName, sidecar, registry) then BindCharacter, and sizes every per-frame
    // buffer (two run players, the composer, the crossfade, the raw poses and the visible pose). The engine keeps a
    // pointer to `rig`, which must outlive the engine or the next RegisterCharacter; the sidecar is copied. Stops
    // a running session. A report whose status is not "OK" leaves the engine outputting the neutral pose (or nothing
    // for a rig without joints) with status RIG_UNSUPPORTED.
    CompatibilityReport RegisterCharacter(const RigModel& rig, const Character* sidecar, const std::string& modelFileName);

    // Starts a session: clock, state machine (WarmUp), PRNG(seed), history, a WarmUp run at beat 0, and a fade of
    // stateFadeSec from the neutral pose. Without content or a registered character the engine stays NOT_STARTED.
    // The style comes from s.styleId only: a SetStyle request still pending (made while stopped, or not yet applied)
    // is dropped, so the UI passes the user's style through SessionConfig at turn-on.
    void Start(const SessionConfig& s);

    // One frame (see the order in engine.cpp and architecture.md). *out is resized only when its joint count differs
    // (the caller keeps one Pose, so after the first frame nothing allocates). Before Start, or with an unsupported
    // rig, *out is the neutral pose.
    void Update(const MusicSnapshot& m, float dtSec, Pose* out);

    // "" = Auto. Applied at the next planning in Normal (the next run end, or the return to Normal); until then
    // Status() shows it as stylePending / pendingStyleId. An unknown id or a core style counts as Auto. Not per frame: it looks the id up (no allocation, but a string compare loop).
    void SetStyle(const std::string& styleId);
    // Locks one dance (phrase) in Normal: every Normal run plays it while it is usable; "" or an unknown id releases
    // the lock. Unlike SetStyle it takes effect at the next beat (a crossfade), not at the run end: a recorded dance
    // can run for a minute. A pending SetStyle is applied at the same switch. Not per frame (an id lookup).
    void SetPhrase(const std::string& phraseId);
    // Clamped to 0..1 (NaN ignored). The intensities follow at once; the plays and activityFit at the next plan.
    void SetActivity(float a);
    void Stop();

    EngineStatus Status() const;
    // The loaded content (the style list and the tuning profile for the UI). Empty until a LoadContent succeeds.
    const Registry& Content() const { return reg_; }
    double BeatPosition() const { return clock_.BeatPosition(); }   // tests
    EngineRunInfo RunInfo() const;                                  // tests and the preview
    // Tests: the pose of the last Update before PostProcess (the fade blend when a fade was active, else the incoming
    // run's composed pose). On a retarget frame it equals the previous visible pose (T7).
    const Pose& LastRaw() const;
    const Pose& Visible() const { return visible_; }   // the last output before the facing turn (tests)
    // SURI (spike, flow dance)
    const FlowGraph& Flow() const { return flow_; }
    FlowRootInfo FlowRoot() const;
    void SetFlowTuning(const FlowTuning& t) { flowTune_ = t; }   // tests and comparisons
    // flow dance on or off without a restart (MilkDrop Figure > Dance mode): a change starts a new run at the
    // next beat in Normal (as SetPhrase); on needs a flow graph in the content (else Classic)
    void SetFlow(bool on);
    bool FlowUsable() const;   // a flow graph whose every piece the bound character can play
    bool FlowOn() const { return flowOn_; }
    bool LastJoinMoving() const { return lastJoinMoving_; }       // the last flow join kept the outgoing piece dancing

private:
    int CoreStyle() const;                       // the first style with role "core", -1
    bool StyleHasUsablePhrase(int style) const;
    // Plans the run for the current state (and, in Normal, the style). returning: a state change back to Normal.
    PlanSource PlanFor(DanceState st, bool returning, RunPlan* plan);
    void StartRun(const RunPlan& plan, PlanSource src, double startBeat, bool byStateChange);
    double GridStartSec(double startBeat) const; // the time the clock passed startBeat (minRunSec starts there)
    int UpdateRun(int which, float dt, ActiveLayer* layers);
    void OutputNeutral(Pose* out) const;
    void ApplyFacing(Pose* out) const;   // the rigid output turn (BoundCharacter::facing)
    // SURI (spike, flow dance): flow plays for this style (-1 = none yet: any piece); a style without recordings
    // (trance) plays Classic
    bool FlowFor(int style) const;
    bool PlanFlow(int style, bool peak, RunPlan* plan);   // false: no piece (Classic instead)
    void StartFlowRoot(int piece);                        // the root base of a new piece run (continues the last)
    // the root base that continues piece `from` (played with the current root) into piece `to`
    void ContinueRoot(int from, int to, float* yaw, float* x, float* z) const;
    int NaturalNext(int piece) const;                     // the piece's natural successor edge, -1
    float PieceRate() const { return flowTune_.halfTime ? 0.5f : 1.f; }   // piece counts per beat
    void UpdateFlowRoot(float dt, float bpmS);            // re-centre (per frame, allocation-free)

    // M6 (13.5 reload)
    struct PendingContent { Registry reg; FlowGraph flow; BoundCharacter bc; };
    void ApplyPending();
    std::unique_ptr<PendingContent> pending_;
    long long contentGen_ = 0;
    bool lockLost_ = false;
    std::string lostStyleName_;
    std::string modelFile_;                      // RegisterCharacter's model file name and sidecar, for a rebind
    bool hasSidecar_ = false;
    Character sidecar_;

    // content and character
    Registry reg_;
    bool content_;
    const RigModel* rig_;
    BoundCharacter bc_;
    bool registered_;                            // a character is bound (status OK)
    bool rigUnsupported_;                        // the last RegisterCharacter gave RIG_UNSUPPORTED
    int coreStyle_;

    // session
    MusicalClock clock_;
    DanceStateMachine state_;
    RunPlayer runs_[2];
    int in_;                                     // the incoming (playing) run; 1 - in_ is the outgoing one
    PoseComposer composer_;
    Crossfade fade_;
    RunHistory history_;
    SeededRandom rng_;
    bool started_;
    double nowSec_;
    float activity_;
    int lockedStyle_;                            // -1 = Auto
    int lockedPhrase_;                           // -1 = any phrase of the style
    bool phraseSwitch_;                          // SetPhrase: start a new run at the next beat
    int pendingStyle_;                           // SetStyle's request, applied at the next Normal planning
    bool stylePending_;
    int style_;                                  // the planner's current dance style, -1 = none yet
    double countsInStyle_, secondsInStyle_;
    float energy_, confidence_;                  // last valid inputs for the planner (13.1)
    PlanSource source_;
    long long runsStarted_, runsContinued_;
    bool byStateChange_;
    bool lastRawBlended_ = false;

    // per-frame buffers (sized in RegisterCharacter)
    ActiveLayer layersIn_[kMaxComposeLayers];
    ActiveLayer layersOut_[kMaxComposeLayers];
    Pose rawIn_, rawOut_, blend_, visible_;
    Pose prevVisible_;                           // SURI (spike, flow): the visible pose one frame earlier
    float lastDt_ = 0.f;                         // ... and the frame time between them

    // SURI (spike, flow dance)
    FlowGraph flow_;
    FlowTuning flowTune_;
    FlowWalker walker_;
    bool flowOn_ = false;
    int flowPiece_ = -1;          // the last piece started (-1: the walk starts again)
    int flowJoin_ = 1;            // the join counts of the last PlanFlow
    float rootYaw_ = 0.f, rootX_ = 0.f, rootZ_ = 0.f;
    float FlowFrontDeg() const;   // the root + piece Hips yaw at which a flow piece faces the camera
    float flowYawRate_ = 0.f;     // deg/s: the re-centre's learned turn of the recordings (UpdateFlowRoot)
    static constexpr float kFlowYawRateMax = 10.f;
    bool lastJoinMoving_ = false;
    bool styleProvisional_ = false;   // p17-flow-tempo: the style was chosen before the clock locked
    bool styleWithoutBeat_ = false;   // the style was chosen while the clock followed no beat (held or free-run)
};

} // namespace dance
