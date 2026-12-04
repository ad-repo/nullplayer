// content.cpp
//
// Phase 17 M1: see content.h.

#include "dance/content_json.h"

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <fstream>
#include <iterator>
#include <set>

namespace dance {

namespace {

const size_t kMaxFileBytes = 1024 * 1024;
const int kMaxDepth = 16;
const size_t kMaxFiles = 2000;

using nlohmann::json;
typedef std::vector<std::string> Segs;

std::string EscapeSeg(const std::string& s)
{
    std::string o;
    for (char c : s) {
        if (c == '~') o += "~0";
        else if (c == '/') o += "~1";
        else o += c;
    }
    return o;
}

std::string MakePointer(const Segs& s)
{
    std::string p;
    for (const std::string& x : s) { p += '/'; p += EscapeSeg(x); }
    return p;
}

Segs SplitPattern(const char* p)
{
    Segs out;
    const char* s = p;
    if (*s == 0) return out;
    if (*s == '/') ++s;
    std::string cur;
    for (; *s; ++s) {
        if (*s == '/') { out.push_back(cur); cur.clear(); }
        else cur += *s;
    }
    out.push_back(cur);
    return out;
}

// ---- the tables ---------------------------------------------------------------------------------

std::vector<FieldSpec> BuildIndexFields()
{
    return {
        { "/schemaVersion", "string", true },
        { "/tuning", "string", true },
        { "/styles", "array", true },
        { "/styles/*", "string", false },
        { "/phrases", "array", true },
        { "/phrases/*", "string", false },
        { "/motions", "array", true },
        { "/motions/*", "string", false },
        { "/characters", "array", false },
        { "/characters/*", "string", false },
    };
}

std::vector<FieldSpec> BuildTuningFields()
{
    return {
        { "/schemaVersion", "string", true },
        { "/activityLevels", "object", false },
        { "/activityLevels/low", "number", false },
        { "/activityLevels/medium", "number", false },
        { "/activityLevels/high", "number", false },
        { "/fade", "object", false },
        { "/fade/minSec", "number", false },
        { "/fade/maxSec", "number", false },
        { "/stateFadeSec", "number", false },
        { "/minRunSec", "number", false },
        { "/styleHoldCounts", "integer", false },
        { "/styleSwitchRatio", "number", false },
        { "/timing", "object", false },
        { "/timing/lockConf", "number", false },
        { "/timing/softConf", "number", false },
        { "/timing/freeRunAfterSec", "number", false },
        { "/timing/recoverConf", "number", false },
        { "/timing/recoverSec", "number", false },
        { "/timing/freeRunBpm", "number", false },
        { "/warmup", "object", false },
        { "/warmup/seconds", "number", false },
        { "/warmup/lowEnergy", "number", false },
        { "/warmup/maxSeconds", "number", false },
        { "/peakSeconds", "number", false },
        { "/smoothingSec", "number", false },
        { "/maxJointSpeedDegPerSec", "number", false },
        { "/accentMaxDeg", "number", false },
        { "/accentMaxH", "number", false },
        { "/latencyMs", "number", false },
        { "/layerBlendCounts", "number", false },
    };
}

std::vector<FieldSpec> BuildStyleFields()
{
    return {
        { "/schemaVersion", "string", true },
        { "/id", "string", true },
        { "/name", "string", true },
        { "/bpmRange", "object", true },
        { "/bpmRange/min", "number", true },
        { "/bpmRange/max", "number", true },
        { "/countRates", "array", false },
        { "/countRates/*", "number", false },
        { "/energy", "object", false },
        { "/energy/target", "number", false },
        { "/energy/width", "number", false },
        { "/minConfidence", "number", false },
        { "/phrasePool", "array", true },
        { "/phrasePool/*", "object", false },
        { "/phrasePool/*/phrase", "string", true },
        { "/phrasePool/*/weight", "number", true },
        { "/phrasePool/*/menuOnly", "bool", false },
        { "/fallbackStyle", "string", false },
        { "/role", "string", false },
    };
}

std::vector<FieldSpec> BuildCharacterFields()
{
    return {
        { "/schemaVersion", "string", true },
        { "/id", "string", true },
        { "/match", "object", false },
        { "/match/jointPrefix", "string", false },
        { "/match/file", "string", false },
        { "/joints", "object", true },
        { "/joints/*", "object", false },
        { "/joints/*/bone", "string", true },
        { "/joints/*/limitsDeg", "object", false },
        { "/joints/*/limitsDeg/x", "array", false },
        { "/joints/*/limitsDeg/y", "array", false },
        { "/joints/*/limitsDeg/z", "array", false },
        { "/joints/*/limitsDeg/*/*", "number", false },
        { "/joints/*/rotationCorrection", "array", false },
        { "/joints/*/rotationCorrection/*", "number", false },
        { "/neutral", "object", false },
        { "/neutral/clip", "string", false },
        { "/neutral/time", "number", false },
        { "/neutral/offsets", "object", false },
        { "/neutral/offsets/*", "array", false },
        { "/neutral/offsets/*/*", "number", false },
        { "/capabilities", "array", false },
        { "/capabilities/*", "string", false },
        { "/fallback", "array", false },
        { "/fallback/*", "string", false },
    };
}

void AddCommonMotionFields(std::vector<FieldSpec>* v)
{
    const FieldSpec c[] = {
        { "/schemaVersion", "string", true },
        { "/id", "string", true },
        { "/kind", "string", true },
        { "/category", "string", true },
        { "/tags", "array", false },
        { "/tags/*", "string", false },
        { "/intensity", "object", false },
        { "/intensity/min", "number", false },
        { "/intensity/max", "number", false },
        { "/fallback", "array", false },
        { "/fallback/*", "string", false },
    };
    v->insert(v->end(), std::begin(c), std::end(c));
}

// which: 0 = union (kind unknown), 1 = tracks, 2 = clip
std::vector<FieldSpec> BuildMotionFields(int which)
{
    std::vector<FieldSpec> v;
    AddCommonMotionFields(&v);
    const bool tr = which != 2, cl = which != 1, strict = which != 0;
    if (tr) {
        const FieldSpec t[] = {
            { "/durationCounts", "number", strict },
            { "/loop", "bool", false },
            { "/requiredJoints", "array", strict },
            { "/requiredJoints/*", "string", false },
            { "/optionalJoints", "array", false },
            { "/optionalJoints/*", "string", false },
            { "/tracks", "array", strict },
            { "/tracks/*", "object", false },
            { "/tracks/*/joint", "string", true },
            { "/tracks/*/property", "string", true },
            { "/tracks/*/interpolation", "string", false },
            { "/tracks/*/keyframes", "array", true },
            { "/tracks/*/keyframes/*", "object", false },
            { "/tracks/*/keyframes/*/count", "number", true },
            { "/tracks/*/keyframes/*/value", "array", true },
            { "/tracks/*/keyframes/*/value/*", "number", false },
        };
        v.insert(v.end(), std::begin(t), std::end(t));
    }
    if (cl) {
        const FieldSpec c[] = {
            { "/clip", "string", strict },
            { "/clipBpm", "number", strict },
            { "/rateRange", "object", false },
            { "/rateRange/min", "number", false },
            { "/rateRange/max", "number", false },
            { "/regions", "array", false },
            { "/regions/*", "string", false },
            { "/inPlace", "bool", false },
        };
        v.insert(v.end(), std::begin(c), std::end(c));
        if (!tr) {
            const FieldSpec r[] = { { "/requiredJoints", "array", false }, { "/requiredJoints/*", "string", false } };
            v.insert(v.end(), std::begin(r), std::end(r));
        }
    }
    return v;
}

std::vector<FieldSpec> BuildPhraseFields()
{
    return {
        { "/schemaVersion", "string", true },
        { "/id", "string", true },
        { "/lengthCounts", "integer", true },
        { "/name", "string", false },
        { "/tags", "array", false },
        { "/tags/*", "string", false },
        { "/intensity", "number", false },
        { "/energy", "object", false },
        { "/energy/target", "number", false },
        { "/energy/width", "number", false },
        { "/repeat", "object", false },
        { "/repeat/min", "integer", false },
        { "/repeat/max", "integer", false },
        { "/crossfadeCounts", "number", false },
        { "/layers", "array", true },
        { "/layers/*", "object", false },
        { "/layers/*/motion", "string", true },
        { "/layers/*/role", "string", true },
        { "/layers/*/start", "number", false },
        { "/layers/*/end", "number", false },
        { "/layers/*/weight", "number", false },
        { "/layers/*/regions", "array", false },
        { "/layers/*/regions/*", "string", false },
        { "/layers/*/stretch", "bool", false },
    };
}

bool TypeMatches(const json& v, const char* type)
{
    if (!strcmp(type, "string")) return v.is_string();
    if (!strcmp(type, "number")) return v.is_number();
    if (!strcmp(type, "integer")) return v.is_number_integer();
    if (!strcmp(type, "bool")) return v.is_boolean();
    if (!strcmp(type, "array")) return v.is_array();
    if (!strcmp(type, "object")) return v.is_object();
    return false;
}

struct Walker {
    const std::vector<FieldSpec>& specs;
    std::vector<Segs> pats;
    const std::string& file;
    Diagnostics* d;

    Walker(const std::vector<FieldSpec>& s, const std::string& f, Diagnostics* dd) : specs(s), file(f), d(dd)
    {
        for (const FieldSpec& fs : specs) pats.push_back(SplitPattern(fs.pointer));
    }

    // Best spec for the node at segs: fewest wildcards among the matching patterns.
    const FieldSpec* Find(const Segs& segs) const
    {
        const FieldSpec* best = nullptr;
        int bestWild = 1 << 30;
        for (size_t i = 0; i < specs.size(); i++) {
            const Segs& p = pats[i];
            if (p.size() != segs.size()) continue;
            int wild = 0;
            bool ok = true;
            for (size_t k = 0; k < p.size() && ok; k++) {
                if (p[k] == "*") wild++;
                else if (p[k] != segs[k]) ok = false;
            }
            if (ok && wild < bestWild) { best = &specs[i]; bestWild = wild; }
        }
        return best;
    }

    void Children(const json& node, Segs& segs)
    {
        if (node.is_object()) {
            for (auto it = node.begin(); it != node.end(); ++it) {
                segs.push_back(it.key());
                Node(it.value(), segs);
                segs.pop_back();
            }
        } else if (node.is_array()) {
            for (size_t i = 0; i < node.size(); i++) {
                segs.push_back(std::to_string(i));
                Node(node[i], segs);
                segs.pop_back();
            }
        }
    }

    void Node(const json& node, Segs& segs)
    {
        const FieldSpec* fs = Find(segs);
        std::string ptr = MakePointer(segs);
        if (!fs) { d->Add("UNKNOWN_FIELD", file, ptr, "unknown field \"" + segs.back() + "\""); return; }
        if (!TypeMatches(node, fs->type)) {
            d->Add("WRONG_TYPE", file, ptr, std::string("expected ") + fs->type);
            return;
        }
        if (node.is_number_float() && !std::isfinite(node.get<double>())) {
            d->Add("NONFINITE", file, ptr, "number is not finite");
            return;
        }
        Children(node, segs);
    }

    // Collects the existing nodes matching pattern prefix pat[0..n).
    void Resolve(const json& node, const Segs& pat, size_t n, size_t idx, Segs& cur,
                 std::vector<std::pair<const json*, Segs> >* out)
    {
        if (idx == n) { out->push_back(std::make_pair(&node, cur)); return; }
        const std::string& s = pat[idx];
        if (node.is_object()) {
            for (auto it = node.begin(); it != node.end(); ++it) {
                if (s != "*" && s != it.key()) continue;
                cur.push_back(it.key());
                Resolve(it.value(), pat, n, idx + 1, cur, out);
                cur.pop_back();
            }
        } else if (node.is_array() && s == "*") {
            for (size_t i = 0; i < node.size(); i++) {
                cur.push_back(std::to_string(i));
                Resolve(node[i], pat, n, idx + 1, cur, out);
                cur.pop_back();
            }
        }
    }

    void Required(const json& root)
    {
        for (size_t i = 0; i < specs.size(); i++) {
            if (!specs[i].required) continue;
            const Segs& pat = pats[i];
            if (pat.empty() || pat.back() == "*") continue;
            std::vector<std::pair<const json*, Segs> > parents;
            Segs cur;
            Resolve(root, pat, pat.size() - 1, 0, cur, &parents);
            for (auto& pr : parents) {
                if (!pr.first->is_object() || pr.first->contains(pat.back())) continue;
                Segs s = pr.second;
                s.push_back(pat.back());
                d->Add("MISSING_FIELD", file, MakePointer(s), "missing required field \"" + pat.back() + "\"");
            }
        }
    }
};

// ---- value helpers ------------------------------------------------------------------------------

bool IsNum(const json& o, const char* key, double* out)
{
    if (!o.is_object()) return false;
    auto it = o.find(key);
    if (it == o.end() || !it->is_number()) return false;
    double v = it->get<double>();
    if (!std::isfinite(v)) return false;
    *out = v;
    return true;
}

const json* SubObj(const json& o, const char* key)
{
    if (!o.is_object()) return nullptr;
    auto it = o.find(key);
    if (it == o.end() || !it->is_object()) return nullptr;
    return &*it;
}

// Reads o[key] into *dst if present, finite and in [lo, hi]; OUT_OF_RANGE at ptr otherwise.
void RangedNum(const json& o, const char* key, const std::string& ptr, double lo, double hi,
               double* dst, const std::string& file, Diagnostics* d)
{
    double v;
    if (!IsNum(o, key, &v)) return;
    if (v < lo || v > hi) {
        char buf[96];
        snprintf(buf, sizeof(buf), "%g is outside %g..%g", v, lo, hi);
        d->Add("OUT_OF_RANGE", file, ptr, buf);
        return;
    }
    *dst = v;
}

void CheckPathList(const json& j, const char* key, size_t minN, size_t maxN, std::vector<std::string>* out,
                   const std::string& file, Diagnostics* d)
{
    if (!j.is_object()) return;
    auto it = j.find(key);
    if (it == j.end() || !it->is_array()) return;
    std::string base = std::string("/") + key;
    if (it->size() < minN || it->size() > maxN) {
        char buf[96];
        snprintf(buf, sizeof(buf), "%zu entries, expected %zu..%zu", it->size(), minN, maxN);
        d->Add("OUT_OF_RANGE", file, base, buf);
    }
    for (size_t i = 0; i < it->size(); i++) {
        const json& e = (*it)[i];
        if (!e.is_string()) continue;
        std::string s = e.get<std::string>();
        if (!IsValidContentPath(s))
            d->Add("PATH_OUTSIDE_ROOT", file, base + "/" + std::to_string(i), "invalid content path \"" + s + "\"");
        out->push_back(s);
    }
}

}  // namespace

// ---- Diagnostics --------------------------------------------------------------------------------

void Diagnostics::Add(const char* code, const std::string& file, const std::string& pointer, const std::string& message)
{
    Diag g;
    g.code = code; g.file = file; g.pointer = pointer; g.message = message;
    items.push_back(g);
}

bool Diagnostics::HasErrors() const { return !items.empty(); }

void Diagnostics::Sort()
{
    std::stable_sort(items.begin(), items.end(), [](const Diag& a, const Diag& b) {
        if (a.file != b.file) return a.file < b.file;
        if (a.pointer != b.pointer) return a.pointer < b.pointer;
        return a.code < b.code;
    });
}

std::string Diagnostics::ToText() const
{
    // bytes below 0x20 and 0x7F become \xNN (upper-case hex), so every item stays on one line
    const auto esc = [](const std::string& s) {
        static const char hex[] = "0123456789ABCDEF";
        std::string o;
        o.reserve(s.size());
        for (char ch : s) {
            const unsigned char c = (unsigned char)ch;
            if (c < 0x20 || c == 0x7F) { o += "\\x"; o += hex[c >> 4]; o += hex[c & 15]; }
            else o += ch;
        }
        return o;
    };
    std::string t;
    for (const Diag& g : items) t += esc(g.code) + " " + esc(g.file) + "#" + esc(g.pointer) + " " + esc(g.message) + "\n";
    return t;
}

// ---- tables and walker --------------------------------------------------------------------------

const std::vector<FieldSpec>& KnownFields(EntityKind k)
{
    static const std::vector<FieldSpec> index = BuildIndexFields();
    static const std::vector<FieldSpec> tuning = BuildTuningFields();
    static const std::vector<FieldSpec> style = BuildStyleFields();
    static const std::vector<FieldSpec> character = BuildCharacterFields();
    static const std::vector<FieldSpec> motion = BuildMotionFields(0);
    static const std::vector<FieldSpec> motionTracks = BuildMotionFields(1);
    static const std::vector<FieldSpec> motionClip = BuildMotionFields(2);
    static const std::vector<FieldSpec> phrase = BuildPhraseFields();
    static const std::vector<FieldSpec> none;
    switch (k) {
    case EntityKind::Index: return index;
    case EntityKind::Tuning: return tuning;
    case EntityKind::Style: return style;
    case EntityKind::Character: return character;
    case EntityKind::Motion: return motion;
    case EntityKind::MotionTracks: return motionTracks;
    case EntityKind::MotionClip: return motionClip;
    case EntityKind::Phrase: return phrase;
    default: return none;
    }
}

void ValidateFields(EntityKind k, const json& j, const std::string& file, Diagnostics* d)
{
    if (!j.is_object()) { d->Add("WRONG_TYPE", file, "", "expected object"); return; }
    Walker w(KnownFields(k), file, d);
    Segs segs;
    w.Children(j, segs);
    w.Required(j);
}

// ---- parsing and files --------------------------------------------------------------------------

bool ParseJsonText(const std::string& text, const std::string& file, json* out, Diagnostics* d)
{
    if (text.size() > kMaxFileBytes) {
        d->Add("TOO_LARGE", file, "", "file is larger than 1 MB");
        return false;
    }
    size_t start = 0;
    if (text.size() >= 3 && (unsigned char)text[0] == 0xEF && (unsigned char)text[1] == 0xBB && (unsigned char)text[2] == 0xBF)
        start = 3;
    // depth pre-scan (before the parser sees it, so hostile nesting cannot recurse deeply)
    int depth = 0;
    bool inStr = false;
    for (size_t i = start; i < text.size(); i++) {
        char c = text[i];
        if (inStr) {
            if (c == '\\') i++;
            else if (c == '"') inStr = false;
        } else if (c == '"') {
            inStr = true;
        } else if (c == '[' || c == '{') {
            if (++depth > kMaxDepth) {
                d->Add("TOO_LARGE", file, "", "JSON nesting is deeper than 16");
                return false;
            }
        } else if (c == ']' || c == '}') {
            depth--;
        }
    }
    try {
        json parsed = json::parse(text.begin() + start, text.end(), nullptr, false);
        if (parsed.is_discarded()) {
            d->Add("PARSE_ERROR", file, "", "not valid JSON");
            return false;
        }
        if (out) *out = std::move(parsed);
        return true;
    } catch (...) {
        d->Add("PARSE_ERROR", file, "", "not valid JSON");
        return false;
    }
}

bool IsValidContentPath(const std::string& rel)
{
    if (rel.empty() || rel[0] == '/') return false;
    if (rel.find('\\') != std::string::npos || rel.find(':') != std::string::npos) return false;
    if (rel.find('\0') != std::string::npos) return false;
    if (rel.size() < 6 || rel.compare(rel.size() - 5, 5, ".json") != 0) return false;
    size_t pos = 0;
    while (pos <= rel.size()) {
        size_t e = rel.find('/', pos);
        if (e == std::string::npos) e = rel.size();
        std::string seg = rel.substr(pos, e - pos);
        if (seg.empty() || seg == "." || seg == "..") return false;
        pos = e + 1;
    }
    return true;
}

bool ReadContentFile(const std::filesystem::path& root, const std::string& rel, std::string* text, Diagnostics* d)
{
    namespace fs = std::filesystem;
    if (!IsValidContentPath(rel)) {
        d->Add("PATH_OUTSIDE_ROOT", rel, "", "invalid content path");
        return false;
    }
    try {
        fs::path full = root / fs::u8path(rel);
        std::error_code ec;
        fs::path canonRoot = fs::weakly_canonical(root, ec);
        if (ec) { d->Add("PARSE_ERROR", rel, "", "content root is not readable"); return false; }
        fs::path canonFull = fs::weakly_canonical(full, ec);
        if (ec) { d->Add("PARSE_ERROR", rel, "", "cannot resolve file"); return false; }
        fs::path r = canonFull.lexically_relative(canonRoot);
        if (r.empty() || *r.begin() == "..") {
            d->Add("PATH_OUTSIDE_ROOT", rel, "", "path resolves outside the content root");
            return false;
        }
        if (!fs::is_regular_file(canonFull, ec)) { d->Add("PARSE_ERROR", rel, "", "file not found"); return false; }
        uintmax_t sz = fs::file_size(canonFull, ec);
        if (ec) { d->Add("PARSE_ERROR", rel, "", "cannot read file"); return false; }
        if (sz > kMaxFileBytes) { d->Add("TOO_LARGE", rel, "", "file is larger than 1 MB"); return false; }
        std::ifstream f(canonFull, std::ios::binary);
        if (!f) { d->Add("PARSE_ERROR", rel, "", "cannot open file"); return false; }
        std::string s((std::istreambuf_iterator<char>(f)), std::istreambuf_iterator<char>());
        *text = std::move(s);
        return true;
    } catch (...) {
        d->Add("PARSE_ERROR", rel, "", "cannot read file");
        return false;
    }
}

// ---- schema version, index, tuning --------------------------------------------------------------

bool CheckSchemaVersion(const json& j, const std::string& file, Diagnostics* d)
{
    const char* ptr = "/schemaVersion";
    if (!j.is_object() || !j.contains("schemaVersion")) {
        d->Add("MISSING_FIELD", file, ptr, "missing required field \"schemaVersion\"");
        return false;
    }
    const json& v = j["schemaVersion"];
    if (!v.is_string()) { d->Add("WRONG_TYPE", file, ptr, "expected string"); return false; }
    std::string s = v.get<std::string>();
    int a = 0, b = 0, c = 0, n = 0;
    bool ok = sscanf(s.c_str(), "%d.%d.%d%n", &a, &b, &c, &n) == 3 && (size_t)n == s.size();
    if (ok && (a < 0 || b < 0 || c < 0)) ok = false;
    if (!ok || a != 3 || b > 1) {
        d->Add("UNSUPPORTED_VERSION", file, ptr, "schemaVersion \"" + s + "\" is not supported (need 3.0.x or 3.1.x)");
        return false;
    }
    return true;
}

bool ParseIndex(const json& j, const std::string& file, ContentIndex* out, Diagnostics* d)
{
    size_t before = d->items.size();
    *out = ContentIndex();
    ValidateFields(EntityKind::Index, j, file, d);
    if (!j.is_object()) return d->items.size() == before;
    if (j.contains("schemaVersion") && j["schemaVersion"].is_string()) {
        CheckSchemaVersion(j, file, d);
        out->schemaVersion = j["schemaVersion"].get<std::string>();
    }
    if (j.contains("tuning") && j["tuning"].is_string()) {
        out->tuning = j["tuning"].get<std::string>();
        if (!IsValidContentPath(out->tuning))
            d->Add("PATH_OUTSIDE_ROOT", file, "/tuning", "invalid content path \"" + out->tuning + "\"");
    }
    CheckPathList(j, "styles", 1, 32, &out->styles, file, d);
    CheckPathList(j, "phrases", 1, 512, &out->phrases, file, d);
    CheckPathList(j, "motions", 1, 512, &out->motions, file, d);
    CheckPathList(j, "characters", 0, 64, &out->characters, file, d);
    return d->items.size() == before;
}

bool ParseTuning(const json& j, const std::string& file, Tuning* out, Diagnostics* d)
{
    size_t before = d->items.size();
    *out = Tuning();
    ValidateFields(EntityKind::Tuning, j, file, d);
    if (!j.is_object()) return d->items.size() == before;
    if (j.contains("schemaVersion") && j["schemaVersion"].is_string()) CheckSchemaVersion(j, file, d);

    if (const json* a = SubObj(j, "activityLevels")) {
        RangedNum(*a, "low", "/activityLevels/low", 0, 1, &out->activityLevels.low, file, d);
        RangedNum(*a, "medium", "/activityLevels/medium", 0, 1, &out->activityLevels.medium, file, d);
        RangedNum(*a, "high", "/activityLevels/high", 0, 1, &out->activityLevels.high, file, d);
        const ActivityLevels& L = out->activityLevels;
        if (!(L.low < L.medium && L.medium < L.high)) {
            d->Add("OUT_OF_RANGE", file, "/activityLevels", "levels must be strictly increasing (low < medium < high)");
            out->activityLevels = ActivityLevels();
        }
    }
    if (const json* f = SubObj(j, "fade")) {
        RangedNum(*f, "minSec", "/fade/minSec", 0.2, 10, &out->fade.minSec, file, d);
        RangedNum(*f, "maxSec", "/fade/maxSec", 0.2, 10, &out->fade.maxSec, file, d);
        if (out->fade.minSec > out->fade.maxSec) {
            d->Add("OUT_OF_RANGE", file, "/fade", "minSec must not exceed maxSec");
            out->fade = FadeTuning();
        }
    }
    RangedNum(j, "stateFadeSec", "/stateFadeSec", 0.2, 10, &out->stateFadeSec, file, d);
    RangedNum(j, "minRunSec", "/minRunSec", 0, 60, &out->minRunSec, file, d);
    if (j.contains("styleHoldCounts") && j["styleHoldCounts"].is_number_integer()) {
        double dv = out->styleHoldCounts;
        RangedNum(j, "styleHoldCounts", "/styleHoldCounts", 4, 256, &dv, file, d);
        out->styleHoldCounts = (int)dv;
    }
    RangedNum(j, "styleSwitchRatio", "/styleSwitchRatio", 1, 4, &out->styleSwitchRatio, file, d);
    if (const json* t = SubObj(j, "timing")) {
        RangedNum(*t, "lockConf", "/timing/lockConf", 0, 1, &out->timing.lockConf, file, d);
        RangedNum(*t, "softConf", "/timing/softConf", 0, 1, &out->timing.softConf, file, d);
        // M6: more than 0 (0 would free-run on the first held frame)
        RangedNum(*t, "freeRunAfterSec", "/timing/freeRunAfterSec", 0.5, 30, &out->timing.freeRunAfterSec, file, d);
        RangedNum(*t, "recoverConf", "/timing/recoverConf", 0, 1, &out->timing.recoverConf, file, d);
        RangedNum(*t, "recoverSec", "/timing/recoverSec", 0, 30, &out->timing.recoverSec, file, d);
        RangedNum(*t, "freeRunBpm", "/timing/freeRunBpm", 40, 220, &out->timing.freeRunBpm, file, d);
    }
    if (const json* w = SubObj(j, "warmup")) {
        // spec 4.8 gives no range for warmup; only finiteness (walker) is enforced
        IsNum(*w, "seconds", &out->warmup.seconds);
        IsNum(*w, "lowEnergy", &out->warmup.lowEnergy);
        IsNum(*w, "maxSeconds", &out->warmup.maxSeconds);
    }
    RangedNum(j, "peakSeconds", "/peakSeconds", 1, 30, &out->peakSeconds, file, d);
    RangedNum(j, "smoothingSec", "/smoothingSec", 0, 1, &out->smoothingSec, file, d);
    RangedNum(j, "maxJointSpeedDegPerSec", "/maxJointSpeedDegPerSec", 30, 3600, &out->maxJointSpeedDegPerSec, file, d);
    RangedNum(j, "accentMaxDeg", "/accentMaxDeg", 0, 45, &out->accentMaxDeg, file, d);
    RangedNum(j, "accentMaxH", "/accentMaxH", 0, 0.1, &out->accentMaxH, file, d);
    RangedNum(j, "latencyMs", "/latencyMs", -500, 500, &out->latencyMs, file, d);
    RangedNum(j, "layerBlendCounts", "/layerBlendCounts", 0, 2, &out->layerBlendCounts, file, d);
    return d->items.size() == before;
}

// ---- styles and characters ----------------------------------------------------------------------

namespace {

bool IsIdPart(const std::string& s)
{
    if (s.empty() || s.front() == '-' || s.back() == '-') return false;
    for (size_t i = 0; i < s.size(); i++) {
        char c = s[i];
        if (c == '-') { if (s[i - 1] == '-') return false; }
        else if (!((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9'))) return false;
    }
    return true;
}

size_t Utf8Len(const std::string& s)
{
    size_t n = 0;
    for (unsigned char c : s) if ((c & 0xC0) != 0x80) n++;
    return n;
}

}  // namespace

bool IsValidTag(const std::string& s)
{
    if (s.empty() || s.size() > 32) return false;
    for (char c : s)
        if (!((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '-')) return false;
    return true;
}

bool IsValidId(const std::string& id)
{
    if (id.empty() || id.size() > 64) return false;
    size_t dot = id.find('.');
    if (dot == std::string::npos || id.find('.', dot + 1) != std::string::npos) return false;
    return IsIdPart(id.substr(0, dot)) && IsIdPart(id.substr(dot + 1));
}

namespace {

// Reads a string member (if present and a string) and checks it is a valid id; OUT_OF_RANGE at ptr otherwise.
bool IdMember(const json& o, const char* key, const std::string& ptr, std::string* dst, const std::string& file, Diagnostics* d)
{
    if (!o.is_object()) return false;
    auto it = o.find(key);
    if (it == o.end() || !it->is_string()) return false;
    std::string s = it->get<std::string>();
    if (!IsValidId(s)) {
        d->Add("OUT_OF_RANGE", file, ptr, "\"" + s + "\" is not a valid id (namespace.slug, lowercase, at most 64 characters)");
        return false;
    }
    *dst = s;
    return true;
}

bool NumAt(const json& a, size_t i, double* v)
{
    if (i >= a.size() || !a[i].is_number()) return false;
    *v = a[i].get<double>();
    return std::isfinite(*v);
}

// The array at key if present, an array, and of exactly n entries (OUT_OF_RANGE otherwise).
const json* FixedArray(const json& o, const char* key, const std::string& ptr, size_t n, const std::string& file, Diagnostics* d)
{
    if (!o.is_object()) return nullptr;
    auto it = o.find(key);
    if (it == o.end() || !it->is_array()) return nullptr;
    if (it->size() != n) {
        d->Add("OUT_OF_RANGE", file, ptr, "expected exactly " + std::to_string(n) + " entries");
        return nullptr;
    }
    return &*it;
}

}  // namespace

bool ParseStyle(const json& j, const std::string& file, Style* out, Diagnostics* d)
{
    size_t before = d->items.size();
    *out = Style();
    out->countRates.push_back(1.0f);
    out->role = "dance";
    ValidateFields(EntityKind::Style, j, file, d);
    if (!j.is_object()) return d->items.size() == before;
    if (j.contains("schemaVersion") && j["schemaVersion"].is_string()) CheckSchemaVersion(j, file, d);
    IdMember(j, "id", "/id", &out->id, file, d);

    if (j.contains("name") && j["name"].is_string()) {
        std::string n = j["name"].get<std::string>();
        size_t len = Utf8Len(n);
        if (len < 1 || len > 32) d->Add("OUT_OF_RANGE", file, "/name", "name must be 1..32 characters");
        else out->name = n;
    }
    if (const json* b = SubObj(j, "bpmRange")) {
        double lo = 0, hi = 0;
        bool okLo = IsNum(*b, "min", &lo), okHi = IsNum(*b, "max", &hi);
        if (okLo && (lo < 40 || lo > 220)) { d->Add("OUT_OF_RANGE", file, "/bpmRange/min", "min must be 40..220"); okLo = false; }
        if (okHi && (hi < 40 || hi > 220)) { d->Add("OUT_OF_RANGE", file, "/bpmRange/max", "max must be 40..220"); okHi = false; }
        if (okLo && okHi) {
            if (lo >= hi) d->Add("OUT_OF_RANGE", file, "/bpmRange", "min must be below max");
            else { out->bpmMin = (float)lo; out->bpmMax = (float)hi; }
        }
    }
    if (j.contains("countRates") && j["countRates"].is_array()) {
        const json& a = j["countRates"];
        std::vector<float> rates;
        bool bad = false;
        for (size_t i = 0; i < a.size(); i++) {
            double v;
            if (!NumAt(a, i, &v)) continue;
            std::string p = "/countRates/" + std::to_string(i);
            if (v != 0.5 && v != 1.0 && v != 2.0) { d->Add("OUT_OF_RANGE", file, p, "countRate must be 0.5, 1 or 2"); bad = true; continue; }
            if (std::find(rates.begin(), rates.end(), (float)v) != rates.end()) { d->Add("OUT_OF_RANGE", file, p, "countRate is not unique"); bad = true; continue; }
            rates.push_back((float)v);
        }
        if (!bad && !rates.empty()) out->countRates = rates;
    }
    if (const json* e = SubObj(j, "energy")) {
        double t = out->energyTarget, w = out->energyWidth;
        RangedNum(*e, "target", "/energy/target", 0, 1, &t, file, d);
        RangedNum(*e, "width", "/energy/width", 0.05, 2, &w, file, d);
        out->energyTarget = (float)t; out->energyWidth = (float)w;
    }
    {
        double mc = 0;
        RangedNum(j, "minConfidence", "/minConfidence", 0, 1, &mc, file, d);
        out->minConfidence = (float)mc;
    }
    if (j.contains("phrasePool") && j["phrasePool"].is_array()) {
        const json& a = j["phrasePool"];
        if (a.size() < 1 || a.size() > 64) d->Add("OUT_OF_RANGE", file, "/phrasePool", "phrasePool must have 1..64 entries");
        std::set<std::string> seen;
        for (size_t i = 0; i < a.size(); i++) {
            if (!a[i].is_object()) continue;
            std::string base = "/phrasePool/" + std::to_string(i);
            PoolEntry pe;
            pe.weight = 1.0f;
            bool okP = IdMember(a[i], "phrase", base + "/phrase", &pe.phrase, file, d);
            if (okP && !seen.insert(pe.phrase).second) {
                d->Add("OUT_OF_RANGE", file, base + "/phrase", "phrase \"" + pe.phrase + "\" appears twice in the pool");
                okP = false;
            }
            double w = 0;
            bool okW = IsNum(a[i], "weight", &w);
            if (okW && (w < 0.01 || w > 100)) { d->Add("OUT_OF_RANGE", file, base + "/weight", "weight must be 0.01..100"); okW = false; }
            if (a[i].contains("menuOnly") && a[i]["menuOnly"].is_boolean()) pe.menuOnly = a[i]["menuOnly"].get<bool>();
            if (okP && okW) { pe.weight = (float)w; out->phrasePool.push_back(pe); }
        }
    }
    IdMember(j, "fallbackStyle", "/fallbackStyle", &out->fallbackStyle, file, d);
    if (j.contains("role") && j["role"].is_string()) {
        std::string r = j["role"].get<std::string>();
        if (r != "dance" && r != "core" && r != "manual")
            d->Add("OUT_OF_RANGE", file, "/role", "role must be \"dance\", \"core\" or \"manual\"");
        else out->role = r;
    }
    return d->items.size() == before;
}

Character::Character()
{
    neutralTime = 0;
    for (int i = 0; i < (int)Joint::Count; i++) {
        hasJoint[i] = false;
        joints[i].hasLimits = false;
        for (int k = 0; k < 3; k++) { joints[i].limits.lo[k] = -180; joints[i].limits.hi[k] = 180; }
        joints[i].rotationCorrection = QuatIdentity();
        hasNeutralOffset[i] = false;
        neutralOffsetDeg[i].x = neutralOffsetDeg[i].y = neutralOffsetDeg[i].z = 0;
    }
}

bool ParseCharacter(const json& j, const std::string& file, Character* out, Diagnostics* d)
{
    size_t before = d->items.size();
    *out = Character();
    ValidateFields(EntityKind::Character, j, file, d);
    if (!j.is_object()) return d->items.size() == before;
    if (j.contains("schemaVersion") && j["schemaVersion"].is_string()) CheckSchemaVersion(j, file, d);
    IdMember(j, "id", "/id", &out->id, file, d);

    if (const json* m = SubObj(j, "match")) {
        if (m->contains("jointPrefix") && (*m)["jointPrefix"].is_string()) out->matchJointPrefix = (*m)["jointPrefix"].get<std::string>();
        if (m->contains("file") && (*m)["file"].is_string()) out->matchFile = (*m)["file"].get<std::string>();
    }
    if (const json* js = SubObj(j, "joints")) {
        if (js->empty()) d->Add("OUT_OF_RANGE", file, "/joints", "joints needs at least one entry");
        const char* axes[3] = { "x", "y", "z" };
        for (auto it = js->begin(); it != js->end(); ++it) {
            std::string base = "/joints/" + EscapeSeg(it.key());
            Joint jt;
            if (!JointFromName(it.key(), &jt)) { d->Add("OUT_OF_RANGE", file, base, "\"" + it.key() + "\" is not a canonical joint id"); continue; }
            if (!it.value().is_object()) continue;
            const json& e = it.value();
            JointEntry je;
            je.hasLimits = false;
            for (int k = 0; k < 3; k++) { je.limits.lo[k] = -180; je.limits.hi[k] = 180; }
            je.rotationCorrection = QuatIdentity();
            if (e.contains("bone") && e["bone"].is_string()) je.bone = e["bone"].get<std::string>();
            if (const json* l = SubObj(e, "limitsDeg")) {
                for (int k = 0; k < 3; k++) {
                    std::string p = base + "/limitsDeg/" + axes[k];
                    const json* a = FixedArray(*l, axes[k], p, 2, file, d);
                    double lo, hi;
                    if (!a || !NumAt(*a, 0, &lo) || !NumAt(*a, 1, &hi)) continue;
                    if (lo < -180 || lo > 0 || hi < 0 || hi > 180) {
                        d->Add("OUT_OF_RANGE", file, p, "limits must satisfy -180 <= lo <= 0 <= hi <= 180");
                        continue;
                    }
                    je.limits.lo[k] = (float)lo; je.limits.hi[k] = (float)hi; je.hasLimits = true;
                }
            }
            {
                std::string p = base + "/rotationCorrection";
                const json* a = FixedArray(e, "rotationCorrection", p, 4, file, d);
                double q[4];
                if (a && NumAt(*a, 0, &q[0]) && NumAt(*a, 1, &q[1]) && NumAt(*a, 2, &q[2]) && NumAt(*a, 3, &q[3])) {
                    double len = std::sqrt(q[0] * q[0] + q[1] * q[1] + q[2] * q[2] + q[3] * q[3]);
                    if (std::fabs(len - 1.0) > 1e-3) {
                        d->Add("OUT_OF_RANGE", file, p, "rotationCorrection must be a unit quaternion");
                    } else {
                        je.rotationCorrection.x = (float)q[0]; je.rotationCorrection.y = (float)q[1];
                        je.rotationCorrection.z = (float)q[2]; je.rotationCorrection.w = (float)q[3];
                    }
                }
            }
            out->hasJoint[(int)jt] = true;
            out->joints[(int)jt] = je;
        }
    }
    {
        // Two canonical joints on one bone: reject at the second one, in canonical order (5.2).
        for (int i = 0; i < (int)Joint::Count; i++) {
            if (!out->hasJoint[i] || out->joints[i].bone.empty()) continue;
            for (int k = 0; k < i; k++) {
                if (out->hasJoint[k] && out->joints[k].bone == out->joints[i].bone) {
                    d->Add("OUT_OF_RANGE", file, std::string("/joints/") + JointName((Joint)i) + "/bone",
                           std::string("bone \"") + out->joints[i].bone + "\" is already used by joint " + JointName((Joint)k) +
                           " (joints " + JointName((Joint)k) + " and " + JointName((Joint)i) + ")");
                    break;
                }
            }
        }
    }
    if (const json* n = SubObj(j, "neutral")) {
        if (n->contains("clip") && (*n)["clip"].is_string()) out->neutralClip = (*n)["clip"].get<std::string>();
        double t = 0;
        RangedNum(*n, "time", "/neutral/time", 0, 1e9, &t, file, d);
        out->neutralTime = (float)t;
        if (const json* o = SubObj(*n, "offsets")) {
            for (auto it = o->begin(); it != o->end(); ++it) {
                std::string p = "/neutral/offsets/" + EscapeSeg(it.key());
                Joint jt;
                if (!JointFromName(it.key(), &jt)) { d->Add("OUT_OF_RANGE", file, p, "\"" + it.key() + "\" is not a canonical joint id"); continue; }
                const json* a = FixedArray(*o, it.key().c_str(), p, 3, file, d);
                double v[3];
                if (a && NumAt(*a, 0, &v[0]) && NumAt(*a, 1, &v[1]) && NumAt(*a, 2, &v[2])) {
                    out->hasNeutralOffset[(int)jt] = true;
                    out->neutralOffsetDeg[(int)jt].x = (float)v[0];
                    out->neutralOffsetDeg[(int)jt].y = (float)v[1];
                    out->neutralOffsetDeg[(int)jt].z = (float)v[2];
                }
            }
        }
    }
    if (j.contains("capabilities") && j["capabilities"].is_array()) {
        const json& a = j["capabilities"];
        if (a.size() > 16) d->Add("OUT_OF_RANGE", file, "/capabilities", "at most 16 tags");
        for (size_t i = 0; i < a.size(); i++) {
            if (!a[i].is_string()) continue;
            std::string s = a[i].get<std::string>();
            if (!IsValidTag(s)) d->Add("OUT_OF_RANGE", file, "/capabilities/" + std::to_string(i), "tag must match ^[a-z0-9-]{1,32}$");
            else out->capabilities.push_back(s);
        }
    }
    if (j.contains("fallback") && j["fallback"].is_array()) {
        const json& a = j["fallback"];
        for (size_t i = 0; i < a.size(); i++) {
            if (!a[i].is_string()) continue;
            std::string s = a[i].get<std::string>();
            if (!IsValidId(s)) d->Add("OUT_OF_RANGE", file, "/fallback/" + std::to_string(i), "\"" + s + "\" is not a valid motion id");
            else out->fallback.push_back(s);
        }
    }
    return d->items.size() == before;
}

void CheckIndexComplete(const std::filesystem::path& root, const ContentIndex& idx, Diagnostics* d)
{
    namespace fs = std::filesystem;
    struct Entry { std::string path, pointer; };
    std::vector<Entry> entries;
    if (!idx.tuning.empty()) entries.push_back({ idx.tuning, "/tuning" });
    const std::pair<const char*, const std::vector<std::string>*> lists[] = {
        { "styles", &idx.styles }, { "phrases", &idx.phrases }, { "motions", &idx.motions }, { "characters", &idx.characters } };
    for (auto& l : lists)
        for (size_t i = 0; i < l.second->size(); i++)
            entries.push_back({ (*l.second)[i], std::string("/") + l.first + "/" + std::to_string(i) });

    std::set<std::string> listed;
    for (const Entry& e : entries) {
        if (!IsValidContentPath(e.path)) continue;   // already reported as PATH_OUTSIDE_ROOT by ParseIndex
        if (e.path == "index.json") {
            d->Add("INDEX_MISMATCH", "index.json", e.pointer, "index.json cannot list itself");
            continue;
        }
        if (!listed.insert(e.path).second) {
            d->Add("INDEX_MISMATCH", "index.json", e.pointer, "\"" + e.path + "\" is listed more than once");
            continue;
        }
        std::error_code ec;
        if (!fs::is_regular_file(root / fs::u8path(e.path), ec))
            d->Add("INDEX_MISMATCH", "index.json", e.pointer, "\"" + e.path + "\" does not exist");
    }

    // Enumerate the .json files under the root, counting index.json in the 2,000-file cap and stopping once it is exceeded.
    std::vector<std::string> found;
    size_t total = 0;
    bool tooMany = false;
    std::error_code ec;
    fs::recursive_directory_iterator it(root, fs::directory_options::skip_permission_denied, ec), end;
    for (; !ec && it != end; it.increment(ec)) {
        std::error_code e2;
        if (!it->is_regular_file(e2)) continue;
        fs::path rp = it->path().lexically_relative(root);
        if (rp.extension() != ".json") continue;
        std::string rel = rp.generic_u8string();
        if (++total > kMaxFiles) { tooMany = true; break; }
        if (rel == "index.json") continue;
        if (rel.rfind("flow/", 0) == 0) continue;   // SURI (spike): the flow graph has its own loader (flow.h)
        // SURI (spike): local-only content is listed by local/index.json (when enabled) - never "unlisted" here
        if (rel.rfind("local/", 0) == 0) continue;
        found.push_back(rel);
    }
    if (ec) {
        d->Add("INDEX_MISMATCH", "", "", "the content folder could not be listed: " + ec.message());
        return;
    }
    if (tooMany) {
        d->Add("TOO_LARGE", "index.json", "", "more than 2000 .json files under the content root");
        return;
    }
    std::sort(found.begin(), found.end());
    for (const std::string& rel : found)
        if (!listed.count(rel)) d->Add("INDEX_MISMATCH", rel, "", "file is not listed in index.json");
}

bool LoadCharacterFile(const std::filesystem::path& file, Character* out, Diagnostics* d)
{
    namespace fs = std::filesystem;
    Diagnostics diag;
    std::string name = "sidecar";
    try {
        name = file.filename().u8string();
        std::error_code ec;
        if (!fs::is_regular_file(file, ec)) diag.Add("PARSE_ERROR", name, "", "file not found");
        else {
            const uintmax_t sz = fs::file_size(file, ec);
            if (ec) diag.Add("PARSE_ERROR", name, "", "cannot read file");
            else if (sz > kMaxFileBytes) diag.Add("TOO_LARGE", name, "", "file is larger than 1 MB");
            else {
                std::ifstream f(file, std::ios::binary);
                if (!f) diag.Add("PARSE_ERROR", name, "", "cannot open file");
                else {
                    std::string text((std::istreambuf_iterator<char>(f)), std::istreambuf_iterator<char>());
                    json j;
                    Character c;
                    if (ParseJsonText(text, name, &j, &diag) && ParseCharacter(j, name, &c, &diag) && !diag.HasErrors()) {
                        *out = c;
                        return true;
                    }
                }
            }
        }
    } catch (...) {
        diag.Add("PARSE_ERROR", name, "", "internal error while reading the file");
    }
    if (diag.items.empty()) diag.Add("PARSE_ERROR", name, "", "the file could not be read");
    diag.Sort();
    if (d) d->items.insert(d->items.end(), diag.items.begin(), diag.items.end());
    return false;
}

}  // namespace dance
