// figure_session.cpp
//
// Phase 17 M5: see figure_session.h.

#include "figure/figure_session.h"

#include "dance/bind.h"
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstring>

namespace dance {

namespace fs = std::filesystem;

const float FigureSession::kGlowFadeSec = 0.5f;

namespace {

const char* kContentErrors = "dance content has errors (see dance-errors.txt)";

wchar_t FoldAscii(wchar_t c) { return (c >= L'A' && c <= L'Z') ? (wchar_t)(c - L'A' + L'a') : c; }

// Ordinal comparison without case (ASCII letters only, so the order never depends on a locale).
bool LessNoCase(const std::wstring& a, const std::wstring& b)
{
    const size_t n = a.size() < b.size() ? a.size() : b.size();
    for (size_t i = 0; i < n; i++) {
        const wchar_t x = FoldAscii(a[i]), y = FoldAscii(b[i]);
        if (x != y) return x < y;
    }
    return a.size() < b.size();
}

bool IsGlb(const fs::path& p)
{
    const std::wstring e = p.extension().wstring();
    return e.size() == 4 && e[0] == L'.' && FoldAscii(e[1]) == L'g' && FoldAscii(e[2]) == L'l' && FoldAscii(e[3]) == L'b';
}

// 13.1-style sanitising for the glow fade-in (the engine and the tracker sanitise their own copy of dt).
float SafeDt(float dt)
{
    if (!(dt > 0.f) || !std::isfinite(dt)) return 0.f;
    return dt > 0.25f ? 0.25f : dt;
}

const std::string& Empty()
{
    static const std::string e;
    return e;
}

}  // namespace

bool FindFigureModel(const fs::path& modelsDir, fs::path* out)
{
    try {
        std::error_code ec;
        if (!fs::is_directory(modelsDir, ec)) return false;
        bool found = false;
        fs::path best;
        std::wstring bestKey;
        fs::recursive_directory_iterator it(modelsDir, fs::directory_options::skip_permission_denied, ec), end;
        if (ec) return false;
        for (; it != end; it.increment(ec)) {
            if (ec) break;
            const fs::path& p = it->path();
            if (!IsGlb(p)) continue;
            std::error_code fe;
            if (!it->is_regular_file(fe) || fe) continue;   // a directory named *.glb is skipped
            const std::wstring key = p.lexically_relative(modelsDir).generic_wstring();
            if (!found || LessNoCase(key, bestKey)) {
                found = true;
                best = p;
                bestKey = key;
            }
        }
        if (found && out) *out = best;
        return found;
    } catch (...) {
        return false;
    }
}

const wchar_t* const kDefaultFigureCharacter = L"skeleton";

std::vector<std::wstring> ListFigureCharacters(const fs::path& modelsDir)
{
    std::vector<std::wstring> names;
    try {
        std::error_code ec;
        if (!fs::is_directory(modelsDir, ec)) return names;
        fs::directory_iterator it(modelsDir, fs::directory_options::skip_permission_denied, ec), end;
        if (ec) return names;
        for (; it != end; it.increment(ec)) {
            if (ec) break;
            std::error_code de;
            if (!it->is_directory(de) || de) continue;
            if (IsGlb(it->path())) continue;   // a directory named *.glb is not a character
            fs::path found;
            if (FindFigureModel(it->path(), &found)) names.push_back(it->path().filename().wstring());
        }
        std::sort(names.begin(), names.end(), LessNoCase);
    } catch (...) {
        names.clear();
    }
    return names;
}

int ChooseFigureCharacter(const std::vector<std::wstring>& names, const std::wstring& chosen)
{
    if (names.empty()) return -1;
    auto find = [&](const std::wstring& want) {
        for (size_t i = 0; i < names.size(); i++)
            if (!LessNoCase(names[i], want) && !LessNoCase(want, names[i])) return (int)i;
        return -1;
    };
    int i = chosen.empty() ? -1 : find(chosen);
    if (i < 0) i = find(kDefaultFigureCharacter);
    return i < 0 ? 0 : i;
}

fs::path FigureCharacterDir(const fs::path& modelsDir, const std::wstring& chosen)
{
    try {
        const std::vector<std::wstring> names = ListFigureCharacters(modelsDir);
        const int i = ChooseFigureCharacter(names, chosen);
        return i < 0 ? modelsDir : modelsDir / names[i];
    } catch (...) {
        return modelsDir;
    }
}

std::wstring FigureCharacterLabel(const std::wstring& folder)
{
    std::wstring s = folder;
    if (!s.empty() && s[0] >= L'a' && s[0] <= L'z') s[0] = (wchar_t)(s[0] - L'a' + L'A');
    return s;
}

FigureSession::FigureSession()
{
    placement_.scale = 1.f;
    placement_.offset[0] = placement_.offset[1] = placement_.offset[2] = 0.f;
}

void FigureSession::Clear()
{
    engine_.Stop();
    started_ = false;
    loaded_ = false;
    model_ = FigureModel();
    order_.clear();
    danceStyles_.clear();
    pose_.local.clear();
    globals_.clear();
    pos_.clear();
    nrm_.clear();
    glow_ = 0.f;
    noDancePending_ = noDanceTaken_ = false;
    // rig_ stays until the next RegisterCharacter replaces the engine's pointer to it; clearing it here would leave
    // the engine pointing at an empty rig, which is harmless (it is stopped) but needless.
}

FigureLoadResult FigureSession::Load(const fs::path& modelsDir, const fs::path& contentDir)
{
    if (loaded_) return cached_;
    FigureLoadResult r;
    try {
        r = LoadImpl(modelsDir, contentDir);
    } catch (...) {
        r = FigureLoadResult();
        r.ok = false;
        r.toast = "the figure could not be loaded";
    }
    loadCount_++;
    if (!r.ok) {
        try { Clear(); } catch (...) {}
        return r;
    }
    loaded_ = true;
    cached_ = r;
    return r;
}

FigureLoadResult FigureSession::LoadImpl(const fs::path& modelsDir, const fs::path& contentDir)
{
    FigureLoadResult r;
    Clear();

    // 1. the model file
    fs::path modelPath;
    if (!FindFigureModel(modelsDir, &modelPath)) {
        r.toast = "no model";
        return r;
    }
    r.log.push_back("Figure: model " + modelPath.u8string());

    // 2. the model (the loader catches its own exceptions; this catch is the last guard of spec 16)
    std::string err;
    bool ok = false;
    try {
        ok = LoadFigureFile(modelPath.wstring(), &model_, &err);
    } catch (...) {
        ok = false;
        err.clear();
    }
    if (!ok) {
        r.toast = err.empty() ? "the model could not be loaded" : err;
        r.log.push_back("Figure: the model could not be loaded: " + r.toast);
        return r;
    }

    // 3. the rig
    MakeRigModel(model_, &rig_);
    order_ = ParentFirstOrder(rig_);

    // 4. the content
    Diagnostics diag;
    if (!engine_.LoadContent(contentDir.wstring(), &diag)) {
        if (diag.items.empty()) diag.Add("PARSE_ERROR", "", "", "the dance content could not be loaded");
        r.toast = kContentErrors;
        r.errorsText = diag.ToText();
        r.log.push_back("Figure: dance content has errors");
        return r;
    }
    const Registry& reg = engine_.Content();

    // 5. the sidecar (5.2 step 1): errors are reported like content errors (plan ruling 8)
    Character sidecar;
    bool hasSidecar = false;
    const fs::path sidecarPath = modelPath.parent_path() / fs::path(modelPath.stem().wstring() + L".dance.json");
    std::error_code ec;
    if (fs::exists(sidecarPath, ec)) {
        Diagnostics sd;
        if (LoadCharacterFile(sidecarPath, &sidecar, &sd)) {
            // the cross-file check of a content character file: its fallback motions must exist
            const std::string name = sidecarPath.filename().u8string();
            for (size_t k = 0; k < sidecar.fallback.size(); k++)
                if (reg.FindMotion(sidecar.fallback[k]) < 0)
                    sd.Add("UNKNOWN_REFERENCE", name, "/fallback/" + std::to_string(k),
                           "unknown motion \"" + sidecar.fallback[k] + "\"");
        }
        if (sd.HasErrors()) {
            sd.Sort();
            r.toast = kContentErrors;
            r.errorsText = sd.ToText();
            r.log.push_back("Figure: the sidecar " + sidecarPath.u8string() + " has errors");
            return r;
        }
        hasSidecar = true;
    }

    // 6. the character
    const std::string fileName = modelPath.filename().u8string();
    const Character* sc = hasSidecar ? &sidecar : nullptr;
    const DescriptorChoice choice = ChooseDescriptor(rig_, fileName, sc, reg);
    r.log.push_back("Figure: descriptor " + choice.source + (choice.desc.id.empty() ? "" : " (" + choice.desc.id + ")"));
    const CompatibilityReport rep = engine_.RegisterCharacter(rig_, sc, fileName);
    int usable = 0;
    for (const MotionCheck& m : rep.motions) if (m.usable) usable++;
    r.log.push_back("Figure: usable motions " + std::to_string(usable) + " of " + std::to_string(rep.motions.size()));
    for (const std::string& w : rep.warnings) r.log.push_back("Figure: warning " + w);
    if (rep.status != "OK") {
        r.toast = "this model cannot be posed";
        r.log.push_back("Figure: " + rep.status);
        return r;
    }

    // 7. every per-frame buffer
    danceStyles_.reserve(512);   // a reload rebuilds the list in Update without allocating (at most 512 styles)
    RebuildStyles();
    pose_ = RestPose(rig_);
    globals_.assign(rig_.joints.size(), Mat4Identity());
    pos_.assign(model_.vertices.size() * 3, 0.f);
    nrm_.assign(model_.vertices.size() * 3, 0.f);
    trace_.assign(kTraceRows, TraceRow());   // SURI (spike, diagnostics): the trace ring
    placement_ = PlaceFigure(model_.boundsMin, model_.boundsMax);
    Skin();   // the rest pose, so the buffers hold a valid mesh before the first Update
    r.ok = true;
    return r;
}

void FigureSession::Start(const std::string& styleId, uint64_t seed, float activity, const std::string& phraseId)
{
    if (!loaded_) return;
    tracker_.Reset();
    colour_ = ColourSmoother();
    glow_ = 0.f;
    noDancePending_ = noDanceTaken_ = false;
    SessionConfig s;
    s.styleId = styleId;
    s.phraseId = phraseId;
    s.seed = seed;
    s.activity = activity;
    s.flow = flow_;
    engine_.Start(s);
    started_ = true;
    CheckNoDance();
}

void FigureSession::Stop()
{
    engine_.Stop();
    started_ = false;
}

void FigureSession::CheckNoDance()
{
    if (noDancePending_ || noDanceTaken_) return;
    if (std::strcmp(engine_.Status().status, "NO_ELIGIBLE_CONTENT") == 0) noDancePending_ = true;
}

void FigureSession::Update(const FigureFrameInput& in)
{
    if (!loaded_ || !started_) return;
    // the frame order (architecture.md): Add -> one Snapshot(latencyMs) -> Update; the snapshot means "now"
    tracker_.Add(in.bass, in.mid, in.treb, in.dtSec);
    const MusicSnapshot snap = tracker_.Snapshot((float)engine_.Content().tuning.latencyMs);
    engine_.Update(snap, in.dtSec, &pose_);
    lastSnap_ = snap;
    AfterSwap();   // M6: reloaded content swapped at a run end (rare; the style list keeps its capacity)

    // SURI (spike, diagnostics): the trace ring, and a write when the clock enters free-run
    if (trace_.size() == kTraceRows) {   // sized in LoadImpl with the other per-frame buffers
        const EngineStatus es = engine_.Status();
        traceT_ += std::isfinite(in.dtSec) && in.dtSec > 0 ? in.dtSec : 0.0;
        TraceRow& r = trace_[traceNext_];
        r.t = traceT_; r.bass = in.bass; r.mid = in.mid; r.treb = in.treb; r.dt = in.dtSec;
        r.bpm = snap.bpm; r.conf = snap.confidence; r.phase = snap.beatPhase; r.energy = snap.energy;
        r.clockBpm = es.bpm;
        r.silent = snap.silent ? 1 : 0; r.mode = (unsigned char)es.mode; r.state = (unsigned char)es.state; r.pad = 0;
        traceNext_ = (traceNext_ + 1) % kTraceRows;
        if (traceCount_ < kTraceRows) traceCount_++;
        const int mode = (int)es.mode;
        // every 30 s (the file always holds the last ~2 minutes), and at once when the clock enters free-run
        const bool enteredFreeRun = mode == (int)TimingMode::FreeRun && traceLastMode_ != mode;
        if (!traceFile_.empty() && traceT_ - traceLastWrite_ >= (enteredFreeRun ? 5.0 : 30.0)) {
            traceLastWrite_ = traceT_;
            if (WriteTrace(traceFile_)) traceWrites_++;
        }
        traceLastMode_ = mode;
    }

    const float dt = SafeDt(in.dtSec);
    colour_.Step(in.wave, in.bassRel, dt);
    if (dt > 0.f) {
        glow_ += dt / kGlowFadeSec;
        if (glow_ > 1.f) glow_ = 1.f;
    }
    CheckNoDance();
}

bool FigureSession::WriteTrace(const std::wstring& path) const
{
    FILE* f = nullptr;
    // Modified for NullPlayer: _wfopen_s -> fopen on the UTF-8 path
    f = std::fopen(fs::path(path).c_str(), "w");
    if (!f) return false;
    std::fprintf(f, "t,bass,mid,treb,dt,tracker_bpm,tracker_conf,tracker_phase,energy,silent,clock_bpm,mode,state\n");
    std::fprintf(f, "# mode: 0 locked, 1 soft, 2 held, 3 free-run; state: 0 Silence, 1 Peak, 2 Warm-up, 3 Normal\n");
    const size_t start = (traceNext_ + kTraceRows - traceCount_) % kTraceRows;
    for (size_t k = 0; k < traceCount_; k++) {
        const TraceRow& r = trace_[(start + k) % kTraceRows];
        std::fprintf(f, "%.4f,%.5f,%.5f,%.5f,%.5f,%.2f,%.3f,%.3f,%.3f,%d,%.2f,%d,%d\n", r.t, r.bass, r.mid, r.treb, r.dt,
                     r.bpm, r.conf, r.phase, r.energy, (int)r.silent, r.clockBpm, (int)r.mode, (int)r.state);
    }
    std::fclose(f);
    return true;
}

void FigureSession::Skin()
{
    if (!loaded_) return;
    SkinMesh(model_, rig_, order_, pose_, &globals_, &pos_, &nrm_);
}

void FigureSession::Colour(float out[3]) const
{
    FigureNeonColour(colour_.rgb[0], colour_.rgb[1], colour_.rgb[2], colour_.bass, out);
}

FigureCardInfo FigureSession::Card() const
{
    const EngineStatus st = engine_.Status();
    FigureCardInfo c;
    c.state = st.state;
    c.mode = st.mode;
    c.styleName = st.styleName ? st.styleName : "";
    const char* ph = st.phraseId ? st.phraseId : "";
    const char* dot = std::strchr(ph, '.');
    c.phrase = dot ? dot + 1 : ph;
    c.bpm = std::isfinite(st.bpm) ? st.bpm : 0.f;
    c.locked = st.styleLocked;
    c.flow = st.flow;
    c.trackerBpm = std::isfinite(lastSnap_.bpm) ? lastSnap_.bpm : 0.f;
    c.trackerConf = std::isfinite(lastSnap_.confidence) ? lastSnap_.confidence : 0.f;
    return c;
}

const std::string& FigureSession::DanceStyleId(int i) const
{
    if (i < 0 || i >= (int)danceStyles_.size()) return Empty();
    return engine_.Content().styles[danceStyles_[i]].id;
}

const std::string& FigureSession::DanceStyleName(int i) const
{
    if (i < 0 || i >= (int)danceStyles_.size()) return Empty();
    return engine_.Content().styles[danceStyles_[i]].name;
}

int FigureSession::DanceCount(int style) const
{
    if (style < 0 || style >= (int)danceStyles_.size()) return 0;
    return (int)engine_.Content().styles[danceStyles_[style]].phrasePool.size();
}

const std::string& FigureSession::DanceId(int style, int i) const
{
    if (i < 0 || i >= DanceCount(style)) return Empty();
    return engine_.Content().styles[danceStyles_[style]].phrasePool[i].phrase;
}

std::string FigureSession::DanceName(int style, int i) const
{
    const std::string& id = DanceId(style, i);
    if (id.empty()) return std::string();
    const int pi = engine_.Content().FindPhrase(id);
    if (pi >= 0 && !engine_.Content().phrases[pi].name.empty()) return engine_.Content().phrases[pi].name;
    const size_t dot = id.find('.');
    std::string n = dot == std::string::npos ? id : id.substr(dot + 1);
    for (char& ch : n) if (ch == '-') ch = ' ';
    if (!n.empty() && n[0] >= 'a' && n[0] <= 'z') n[0] = (char)(n[0] - 'a' + 'A');
    return n;
}

void FigureSession::SetStyle(const std::string& id) { engine_.SetStyle(id); }

void FigureSession::SetDance(const std::string& phraseId) { engine_.SetPhrase(phraseId); }

void FigureSession::SetActivity(float a) { engine_.SetActivity(a); }

void FigureSession::RebuildStyles()
{
    const Registry& reg = engine_.Content();
    danceStyles_.clear();
    for (size_t i = 0; i < reg.styles.size(); i++)
        if (reg.styles[i].role != "core") danceStyles_.push_back((int)i);
    contentGen_ = engine_.ContentGeneration();
}

void FigureSession::AfterSwap()
{
    if (engine_.ContentGeneration() == contentGen_) return;
    RebuildStyles();
    engine_.SetFlow(flow_);   // the new content may have a flow graph again
    std::string name;
    if (engine_.TakeLockLost(&name)) { lockLost_ = true; lockLostName_ = name; }
}

FigureLoadResult FigureSession::Reload(const fs::path& modelsDir, const fs::path& contentDir)
{
    if (!loaded_) return Load(modelsDir, contentDir);
    FigureLoadResult r;
    Diagnostics diag;
    bool ok = false;
    try {
        ok = engine_.QueueContent(contentDir.wstring(), &diag);
    } catch (...) {
        ok = false;
        diag.Add("PARSE_ERROR", "", "", "the dance content could not be loaded");
    }
    if (!ok) {
        if (diag.items.empty()) diag.Add("PARSE_ERROR", "", "", "the dance content could not be loaded");
        r.toast = kContentErrors;
        r.errorsText = diag.ToText();
        r.log.push_back("Figure: reload: dance content has errors, the old content stays");
        return r;
    }
    AfterSwap();   // stopped: the engine swapped at once
    r.ok = true;
    r.toast = "dance content reloaded";
    r.log.push_back(engine_.ContentPending() ? "Figure: reload: new dance content at the next run end"
                                             : "Figure: reload: new dance content");
    return r;
}

bool FigureSession::TakeLockLost(std::string* styleName)
{
    if (!lockLost_) return false;
    lockLost_ = false;
    if (styleName) *styleName = lockLostName_;
    return true;
}

void FigureSession::SetFlow(bool on)
{
    flow_ = on;
    engine_.SetFlow(on);
}

bool FigureSession::TakeNoDanceToast()
{
    if (!noDancePending_ || noDanceTaken_) return false;
    noDanceTaken_ = true;
    return true;
}

} // namespace dance
