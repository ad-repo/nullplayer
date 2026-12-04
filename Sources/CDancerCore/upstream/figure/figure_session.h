// figure_session.h
//
// Phase 17 M5: the figure session, the pure glue between the figure model, the dance content, the beat tracker, the
// dance engine and the CPU skinning (spec 5.2, 13.2, 13.5, 16, 17). Everything the figure layer needs that is not D3D
// or Win32 settings lives here, so loading, the frame order, the toasts and the card data are unit-tested headless.
//
// Lifetime (spec 16, plan rulings 7, 24): Load runs on the first turn-on and is cached after a success (the plugin's
// Stop / Start never reloads); a failed Load leaves the session empty, and the next Load tries again.
//
// Per frame (spec 3, 18): Update, Skin and the accessors allocate nothing, throw nothing and touch no files. Every
// buffer is sized in Load. Load and Start may allocate.
//
// Pure code: no D3D, no window. All types live in namespace dance.
#pragma once

#include "dance/beat_tracker.h"
#include "dance/content.h"
#include "dance/dance_state.h"
#include "dance/engine.h"
#include "dance/mat4.h"
#include "dance/musical_clock.h"
#include "dance/pose.h"
#include "dance/rig.h"
#include "figure/figure_model.h"
#include "figure/figure_motion.h"
#include <filesystem>
#include <stdint.h>
#include <string>
#include <vector>

namespace dance {

// Plan ruling 3: the first regular file with the extension .glb (any case) under modelsDir and its subfolders, by
// the path relative to modelsDir compared as ordinal text without case (ASCII letters folded, '/' separators).
// Directories named *.glb are skipped. False when there is none or the folder cannot be listed. Never throws.
bool FindFigureModel(const std::filesystem::path& modelsDir, std::filesystem::path* out);

// SURI (dancer): the characters are the direct subfolders of modelsDir that hold a model (FindFigureModel), sorted
// like FindFigureModel sorts. Empty when there are none or the folder cannot be listed. Never throws.
std::vector<std::wstring> ListFigureCharacters(const std::filesystem::path& modelsDir);
// The index of `chosen` in names (without case); else of kDefaultFigureCharacter; else 0. -1 when names is empty.
extern const wchar_t* const kDefaultFigureCharacter;   // L"skeleton": the figure before characters could be chosen
int ChooseFigureCharacter(const std::vector<std::wstring>& names, const std::wstring& chosen);
// The folder Load searches for the chosen character: modelsDir \ its subfolder, or modelsDir itself when no
// subfolder holds a model (a model straight in modelsDir still loads). Never throws.
std::filesystem::path FigureCharacterDir(const std::filesystem::path& modelsDir, const std::wstring& chosen);
// The menu label of a character folder: its name with the first letter upper case ("dancer" -> "Dancer").
std::wstring FigureCharacterLabel(const std::wstring& folder);

struct FigureLoadResult {
    bool ok = false;
    std::string toast;        // the reason after "Figure: " ("no model", "dance content has errors (see dance-errors.txt)",
                              // "this model cannot be posed", or the loader's English reason); "" when ok
    std::string errorsText;   // dance-errors.txt contents (Diagnostics::ToText); "" when there is nothing to write
    std::vector<std::string> log;   // MilkDrop3.log lines: model path, descriptor source, usable motions, warnings
};

struct FigureFrameInput {
    float bass, mid, treb;   // raw band levels (imm) for the beat tracker
    float dtSec;             // wall-clock seconds since the last displayed frame (plan ruling 4)
    float wave[3];           // the preset's wave colour
    float bassRel;           // relative bass (1 = average), turns the neon hue
};

struct FigureCardInfo {
    DanceState state;
    TimingMode mode;
    std::string styleName;   // the planner's current dance style name ("" when none)
    std::string phrase;      // the playing phrase without its style prefix (ruling 13); "" for the safe motion / neutral
    float bpm;               // the clock's smoothed BPM
    bool locked;             // the style is locked
    bool flow = false;       // the playing run is a flow piece (flow dance)
    float trackerBpm = 0;    // SURI (spike, diagnostics): the beat tracker's own estimate and confidence (0..1)
    float trackerConf = 0;
};

class FigureSession {
public:
    static const float kGlowFadeSec;   // 0.5 s glow fade-in after Start (spec 16)

    FigureSession();
    FigureSession(const FigureSession&) = delete;
    FigureSession& operator=(const FigureSession&) = delete;

    // The order: find the model; load it; MakeRigModel; LoadContent; read the sidecar <model stem>.dance.json;
    // RegisterCharacter; size the skin buffers. A second Load after a success returns the cached result. Never throws.
    FigureLoadResult Load(const std::filesystem::path& modelsDir, const std::filesystem::path& contentDir);
    bool Loaded() const { return loaded_; }
    // M6, 13.5 (Figure > Reload dance content): loads the dance content again; the model stays. Not loaded
    // yet: Load. On an error (content, or content that cannot pose the model) nothing changes: ok false, the toast
    // "dance content has errors (see dance-errors.txt)" and errorsText. On success the toast "dance content reloaded";
    // the new content is active at once when stopped, else at the dance's next run end (Update rebuilds the style
    // list then). Not per frame.
    FigureLoadResult Reload(const std::filesystem::path& modelsDir, const std::filesystem::path& contentDir);
    // True once after a reload removed the locked style (the engine went back to Auto); *styleName gets its name
    bool TakeLockLost(std::string* styleName);
    long long ContentGeneration() const { return contentGen_; }   // changes when reloaded content became active

    // A new session: tracker Reset, engine Start, glow 0, colour smoothing reset. activity is 0..1 (the caller maps
    // Low / Medium / High through TuningProfile().activityLevels). Does nothing unless Loaded().
    // phraseId: "" = any dance of the style, else that dance is locked (SetDance).
    void Start(const std::string& styleId, uint64_t seed, float activity, const std::string& phraseId = std::string());
    void Stop();
    bool Started() const { return started_; }

    // One displayed frame: tracker.Add -> one Snapshot(latencyMs) -> engine.Update (in.dtSec passed unchanged, both
    // sanitise it), then the colour smoothing and the glow fade-in. Does nothing unless started.
    void Update(const FigureFrameInput& in);
    // Skins the last pose into Positions() / Normals() (3 floats per vertex).
    void Skin();

    const std::vector<float>& Positions() const { return pos_; }
    const std::vector<float>& Normals() const { return nrm_; }
    const FigureModel& Model() const { return model_; }
    FigurePlacement Placement() const { return placement_; }
    const Pose& LastPose() const { return pose_; }   // tests: the engine's last output

    void Colour(float out[3]) const;   // the neon colour (FigureNeonColour of the smoothed inputs)
    float Glow() const { return glow_; }

    FigureCardInfo Card() const;

    // The dance styles of the content (role "dance"), in content order.
    int DanceStyleCount() const { return (int)danceStyles_.size(); }
    const std::string& DanceStyleId(int i) const;     // "" out of range
    const std::string& DanceStyleName(int i) const;   // "" out of range

    // The dances (phrases) of dance style i, in its pool order; their names (the phrase's name, else its id without
    // the style prefix, dashes as spaces, first letter upper case). "" / 0 out of range.
    int DanceCount(int style) const;
    const std::string& DanceId(int style, int i) const;
    std::string DanceName(int style, int i) const;

    void SetStyle(const std::string& id);   // "" = Auto
    void SetDance(const std::string& phraseId);   // "" = any dance of the style; takes effect at the next beat
    void SetActivity(float a);              // 0..1
    // flow plan Task 7: flow dance (the default) or Classic; kept across Start, applied at the engine's next plan
    void SetFlow(bool on);
    bool Flow() const { return flow_; }
    const Tuning& TuningProfile() const { return engine_.Content().tuning; }

    // True once per Start when the engine's status is NO_ELIGIBLE_CONTENT ("Figure: no dance fits this model").
    bool TakeNoDanceToast();
    int LoadCount() const { return loadCount_; }   // tests: Loads that did the work (not served from the cache)

    // SURI (spike, diagnostics): the last ~2 minutes of tracker input and output, one row per frame, in a buffer sized
    // once (no per-frame allocation). Written as CSV to `path` every 30 s and when the clock enters free-run (at most
    // once per 5 s), and by WriteTrace. An empty path (the default) writes nothing.
    void SetTraceFile(const std::wstring& path) { traceFile_ = path; }
    bool WriteTrace(const std::wstring& path) const;
    int TraceWrites() const { return traceWrites_; }

private:
    FigureLoadResult LoadImpl(const std::filesystem::path& modelsDir, const std::filesystem::path& contentDir);
    void Clear();
    void CheckNoDance();
    void RebuildStyles();   // danceStyles_ from the engine's content
    void AfterSwap();       // after a content swap: the style list, the flow setting, the lost lock

    FigureModel model_;
    RigModel rig_;               // the engine keeps a pointer to it
    std::vector<int> order_;     // ParentFirstOrder(rig_)
    DanceEngine engine_;
    BeatTracker tracker_;
    ColourSmoother colour_;
    FigurePlacement placement_;
    std::vector<int> danceStyles_;   // registry indices of the dance styles

    Pose pose_;
    std::vector<Mat4> globals_;
    std::vector<float> pos_, nrm_;

    FigureLoadResult cached_;
    bool loaded_ = false;
    bool started_ = false;
    bool flow_ = true;
    float glow_ = 0.f;
    bool noDancePending_ = false, noDanceTaken_ = false;
    int loadCount_ = 0;
    long long contentGen_ = -1;
    bool lockLost_ = false;
    std::string lockLostName_;

    struct TraceRow {
        double t;
        float bass, mid, treb, dt;
        float bpm, conf, phase, energy;   // the tracker's snapshot
        float clockBpm;
        unsigned char silent, mode, state, pad;
    };
    static const size_t kTraceRows = 2 * 60 * 250;   // 2 minutes at up to 250 fps
    std::vector<TraceRow> trace_;
    size_t traceNext_ = 0, traceCount_ = 0;
    double traceT_ = 0, traceLastWrite_ = -1e9;
    int traceLastMode_ = -1;
    int traceWrites_ = 0;
    std::wstring traceFile_;
    MusicSnapshot lastSnap_ = {};
};

} // namespace dance
