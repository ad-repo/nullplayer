// content_entities.cpp
//
// Phase 17 M1: motions, phrases, the layer rules, the registry and the atomic loader (spec 4.4-4.6, 7.2, 13.5).
// Split from content.cpp. The walker (ValidateFields) is the only source of UNKNOWN_FIELD / MISSING_FIELD /
// WRONG_TYPE / NONFINITE; the parsers here fill defaults and add value checks.

#include "dance/content_json.h"

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <functional>
#include <map>
#include <set>

namespace dance {

namespace {

using nlohmann::json;

size_t Utf8Count(const std::string& s)
{
    size_t n = 0;
    for (unsigned char c : s) if ((c & 0xC0) != 0x80) n++;
    return n;
}

bool Num(const json& o, const char* key, double* out)
{
    if (!o.is_object()) return false;
    auto it = o.find(key);
    if (it == o.end() || !it->is_number()) return false;
    double v = it->get<double>();
    if (!std::isfinite(v)) return false;
    *out = v;
    return true;
}

const json* Sub(const json& o, const char* key, bool wantObject)
{
    if (!o.is_object()) return nullptr;
    auto it = o.find(key);
    if (it == o.end()) return nullptr;
    if (wantObject ? !it->is_object() : !it->is_array()) return nullptr;
    return &*it;
}

std::string Fmt(const char* f, double a, double b, double c = 0)
{
    char buf[128];
    snprintf(buf, sizeof(buf), f, a, b, c);
    return buf;
}

// Reads o[key] into *dst if present, finite and in [lo, hi]; OUT_OF_RANGE at ptr otherwise. Returns true when stored.
bool Ranged(const json& o, const char* key, const std::string& ptr, double lo, double hi, double* dst,
            const std::string& file, Diagnostics* d)
{
    double v;
    if (!Num(o, key, &v)) return false;
    if (v < lo || v > hi) {
        d->Add("OUT_OF_RANGE", file, ptr, Fmt("%g is outside %g..%g", v, lo, hi));
        return false;
    }
    *dst = v;
    return true;
}

bool IdAt(const json& o, const char* key, const std::string& ptr, std::string* dst, const std::string& file, Diagnostics* d)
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

void ReadTags(const json& j, std::vector<std::string>* out, const std::string& file, Diagnostics* d)
{
    const json* a = Sub(j, "tags", false);
    if (!a) return;
    if (a->size() > 16) d->Add("OUT_OF_RANGE", file, "/tags", "at most 16 tags");
    for (size_t i = 0; i < a->size(); i++) {
        if (!(*a)[i].is_string()) continue;
        std::string s = (*a)[i].get<std::string>();
        if (!IsValidTag(s)) d->Add("OUT_OF_RANGE", file, "/tags/" + std::to_string(i), "tag must match ^[a-z0-9-]{1,32}$");
        else out->push_back(s);
    }
}

void ReadFallback(const json& j, std::vector<std::string>* out, const std::string& file, Diagnostics* d)
{
    const json* a = Sub(j, "fallback", false);
    if (!a) return;
    if (a->size() > 4) d->Add("OUT_OF_RANGE", file, "/fallback", "at most 4 entries");
    for (size_t i = 0; i < a->size(); i++) {
        if (!(*a)[i].is_string()) continue;
        std::string s = (*a)[i].get<std::string>();
        if (!IsValidId(s)) d->Add("OUT_OF_RANGE", file, "/fallback/" + std::to_string(i), "\"" + s + "\" is not a valid motion id");
        else out->push_back(s);
    }
}

// A list of joint names. Unknown names and repeats within the list: OUT_OF_RANGE at the entry.
void ReadJoints(const json& j, const char* key, std::vector<Joint>* out, const std::string& file, Diagnostics* d)
{
    const json* a = Sub(j, key, false);
    if (!a) return;
    for (size_t i = 0; i < a->size(); i++) {
        if (!(*a)[i].is_string()) continue;
        std::string p = std::string("/") + key + "/" + std::to_string(i);
        Joint jt;
        if (!JointFromName((*a)[i].get<std::string>(), &jt)) { d->Add("OUT_OF_RANGE", file, p, "unknown canonical joint"); continue; }
        if (std::find(out->begin(), out->end(), jt) != out->end()) { d->Add("OUT_OF_RANGE", file, p, "joint is listed twice"); continue; }
        out->push_back(jt);
    }
}

// A region list: at least one, unique, valid names. Empty result with no diagnostics means the key was absent.
void ReadRegions(const json& j, const std::string& base, std::vector<Region>* out, const std::string& file, Diagnostics* d)
{
    const json* a = Sub(j, "regions", false);
    if (!a) return;
    if (a->empty()) { d->Add("OUT_OF_RANGE", file, base, "at least one region is required"); return; }
    for (size_t i = 0; i < a->size(); i++) {
        if (!(*a)[i].is_string()) continue;
        std::string p = base + "/" + std::to_string(i);
        Region r;
        if (!RegionFromName((*a)[i].get<std::string>(), &r)) { d->Add("OUT_OF_RANGE", file, p, "unknown region"); continue; }
        if (std::find(out->begin(), out->end(), r) != out->end()) { d->Add("OUT_OF_RANGE", file, p, "region is listed twice"); continue; }
        out->push_back(r);
    }
}

bool Contains(const std::vector<Joint>& v, Joint j) { return std::find(v.begin(), v.end(), j) != v.end(); }

void ReadTrack(const json& t, size_t ti, const Motion& m, bool durationOk, Track* out, bool* valid,
               const std::string& file, Diagnostics* d)
{
    std::string base = "/tracks/" + std::to_string(ti);
    *valid = false;
    bool jointOk = false, propOk = false;
    if (t.contains("joint") && t["joint"].is_string()) {
        if (!JointFromName(t["joint"].get<std::string>(), &out->joint))
            d->Add("OUT_OF_RANGE", file, base + "/joint", "unknown canonical joint");
        else if (!Contains(m.requiredJoints, out->joint) && !Contains(m.optionalJoints, out->joint))
            d->Add("OUT_OF_RANGE", file, base + "/joint", "joint is neither in requiredJoints nor in optionalJoints");
        else jointOk = true;
    }
    if (t.contains("property") && t["property"].is_string()) {
        std::string p = t["property"].get<std::string>();
        if (p != "rotationDeg" && p != "translationH")
            d->Add("OUT_OF_RANGE", file, base + "/property", "property must be \"rotationDeg\" or \"translationH\"");
        else if (p == "translationH" && t.contains("joint") && t["joint"].is_string() && t["joint"].get<std::string>() != "Hips")
            d->Add("OUT_OF_RANGE", file, base + "/property", "translationH is only allowed on Hips");
        else { out->property = p; propOk = true; }
    }
    out->interpolation = "cubic";
    if (t.contains("interpolation") && t["interpolation"].is_string()) {
        std::string ip = t["interpolation"].get<std::string>();
        if (ip != "step" && ip != "linear" && ip != "cubic")
            d->Add("OUT_OF_RANGE", file, base + "/interpolation", "interpolation must be step, linear or cubic");
        else out->interpolation = ip;
    }

    const json* ks = Sub(t, "keyframes", false);
    bool keysOk = false;
    if (ks) {
        std::string kp = base + "/keyframes";
        if (ks->size() < 2) {
            d->Add("BAD_KEYFRAMES", file, kp, "a track needs at least 2 keyframes");
        } else if (ks->size() > 256) {
            d->Add("OUT_OF_RANGE", file, kp, "at most 256 keyframes");
        } else {
            keysOk = true;
            std::vector<double> counts;
            std::vector<double> vals;   // 3 per key
            for (size_t k = 0; k < ks->size(); k++) {
                const json& key = (*ks)[k];
                std::string p = kp + "/" + std::to_string(k);
                double c = 0;
                bool okC = Num(key, "count", &c);
                const json* v = Sub(key, "value", false);
                bool okV = false;
                Key kk;
                kk.count = (float)c;
                kk.value = Vec3{ 0, 0, 0 };
                if (v) {
                    if (v->size() != 3) d->Add("OUT_OF_RANGE", file, p + "/value", "value needs exactly 3 numbers");
                    else {
                        okV = true;
                        double comp[3] = { 0, 0, 0 };
                        for (int a = 0; a < 3; a++) {
                            if (!(*v)[a].is_number() || !std::isfinite((*v)[a].get<double>())) { okV = false; continue; }
                            comp[a] = (*v)[a].get<double>();
                            if (propOk) {
                                // any facing (user 2026-11-10); spike (Rokoko): recorded dances travel on the floor, Hips up to +-1 h
                                double lim = out->property == "rotationDeg" ? 180.0 : 1.0;
                                if (std::fabs(comp[a]) > lim) {
                                    d->Add("OUT_OF_RANGE", file, p + "/value/" + std::to_string(a),
                                           Fmt("%g is outside +-%g", comp[a], lim));
                                    okV = false;
                                }
                            }
                        }
                        kk.value = Vec3{ (float)comp[0], (float)comp[1], (float)comp[2] };
                        vals.push_back(comp[0]); vals.push_back(comp[1]); vals.push_back(comp[2]);
                    }
                }
                if (!okC || !v || !okV) keysOk = false;
                counts.push_back(c);
                out->keyframes.push_back(kk);
            }
            // structure: only when every key was readable
            if (keysOk) {
                bool bad = false;
                std::string why;
                if (counts.front() != 0) { bad = true; why = "the first keyframe count must be 0"; }
                for (size_t k = 1; k < counts.size() && !bad; k++)
                    if (!(counts[k] > counts[k - 1])) { bad = true; why = "keyframe counts must strictly increase"; }
                if (!bad && durationOk && std::fabs(counts.back() - m.durationCounts) > 1e-4) {
                    bad = true; why = "the last keyframe count must equal durationCounts";
                }
                if (!bad && m.loop) {
                    size_t last = vals.size() - 3;
                    for (int a = 0; a < 3; a++)
                        if (std::fabs(vals[a] - vals[last + a]) > 1e-4) { bad = true; why = "a looping track must end where it starts"; break; }
                }
                if (bad) { d->Add("BAD_KEYFRAMES", file, kp, why); keysOk = false; }
            }
        }
    }
    *valid = jointOk && propOk && keysOk;
}

void ParseTracksPart(const json& j, Motion* out, const std::string& file, Diagnostics* d)
{
    double dur = 0;
    bool durationOk = Ranged(j, "durationCounts", "/durationCounts", 0.25, 64, &dur, file, d);
    if (durationOk) out->durationCounts = (float)dur;
    if (j.contains("loop") && j["loop"].is_boolean()) out->loop = j["loop"].get<bool>();

    ReadJoints(j, "requiredJoints", &out->requiredJoints, file, d);
    if (const json* r = Sub(j, "requiredJoints", false))
        if (r->empty()) d->Add("OUT_OF_RANGE", file, "/requiredJoints", "at least one required joint");
    // optional joints: disjoint from the required ones
    if (const json* a = Sub(j, "optionalJoints", false)) {
        for (size_t i = 0; i < a->size(); i++) {
            if (!(*a)[i].is_string()) continue;
            std::string p = "/optionalJoints/" + std::to_string(i);
            Joint jt;
            if (!JointFromName((*a)[i].get<std::string>(), &jt)) { d->Add("OUT_OF_RANGE", file, p, "unknown canonical joint"); continue; }
            if (Contains(out->requiredJoints, jt)) { d->Add("OUT_OF_RANGE", file, p, "joint is also in requiredJoints"); continue; }
            if (Contains(out->optionalJoints, jt)) { d->Add("OUT_OF_RANGE", file, p, "joint is listed twice"); continue; }
            out->optionalJoints.push_back(jt);
        }
    }

    const json* ts = Sub(j, "tracks", false);
    if (!ts) return;
    if (ts->size() < 1 || ts->size() > 64) d->Add("OUT_OF_RANGE", file, "/tracks", "tracks must have 1..64 entries");
    std::set<std::pair<int, std::string> > seen;
    for (size_t i = 0; i < ts->size(); i++) {
        const json& t = (*ts)[i];
        if (!t.is_object()) continue;
        Track tr;
        tr.joint = Joint::Hips;
        bool valid = false;
        ReadTrack(t, i, *out, durationOk, &tr, &valid, file, d);
        if (!tr.property.empty() && !seen.insert(std::make_pair((int)tr.joint, tr.property)).second && valid) {
            d->Add("OUT_OF_RANGE", file, "/tracks/" + std::to_string(i), "a second track for the same joint and property");
            valid = false;
        }
        if (valid) { PrepareTrack(&tr); out->tracks.push_back(tr); }
    }
}

void ParseClipPart(const json& j, Motion* out, const std::string& file, Diagnostics* d)
{
    if (j.contains("clip") && j["clip"].is_string()) {
        std::string c = j["clip"].get<std::string>();
        size_t n = Utf8Count(c);
        if (n < 1 || n > 128) d->Add("OUT_OF_RANGE", file, "/clip", "clip name must be 1..128 characters");
        else out->clip = c;
    }
    double bpm;
    if (Num(j, "clipBpm", &bpm)) {
        if (bpm != 0 && (bpm < 40 || bpm > 220)) d->Add("OUT_OF_RANGE", file, "/clipBpm", "clipBpm must be 0 or 40..220");
        else out->clipBpm = (float)bpm;
    }
    if (const json* r = Sub(j, "rateRange", true)) {
        double lo = out->rateMin, hi = out->rateMax;
        Ranged(*r, "min", "/rateRange/min", 0.25, 1, &lo, file, d);
        Ranged(*r, "max", "/rateRange/max", 1, 4, &hi, file, d);
        out->rateMin = (float)lo; out->rateMax = (float)hi;
    }
    std::vector<Region> regs;
    ReadRegions(j, "/regions", &regs, file, d);
    if (!regs.empty()) out->regions = regs;
    if (const json* a = Sub(j, "requiredJoints", false)) {
        std::vector<Joint> js;
        ReadJoints(j, "requiredJoints", &js, file, d);
        if (a->empty()) d->Add("OUT_OF_RANGE", file, "/requiredJoints", "at least one required joint");
        else if (!js.empty()) out->requiredJoints = js;
    }
    if (j.contains("inPlace") && j["inPlace"].is_boolean()) out->inPlace = j["inPlace"].get<bool>();
}

const char* const kReservedTags[] = { "idle", "warmup", "peak", "free-run" };

bool IsReserved(const std::string& t)
{
    for (const char* r : kReservedTags) if (t == r) return true;
    return false;
}

bool IsQuarter(double v) { double q = v * 4; return std::fabs(q - std::floor(q + 0.5)) < 1e-6; }

}  // namespace

// ---- motions ------------------------------------------------------------------------------------

bool ParseMotion(const json& j, const std::string& file, Motion* out, Diagnostics* d)
{
    size_t before = d->items.size();
    *out = Motion();
    out->intensityMin = 0.3f; out->intensityMax = 1.0f;
    out->loop = true;
    out->rateMin = 0.8f; out->rateMax = 1.25f;
    out->inPlace = true;

    EntityKind ek = EntityKind::Motion;
    std::string kind;
    if (j.is_object() && j.contains("kind") && j["kind"].is_string()) kind = j["kind"].get<std::string>();
    if (kind == "tracks") ek = EntityKind::MotionTracks;
    else if (kind == "clip") ek = EntityKind::MotionClip;
    ValidateFields(ek, j, file, d);
    if (!j.is_object()) return d->items.size() == before;
    if (j.contains("schemaVersion") && j["schemaVersion"].is_string()) CheckSchemaVersion(j, file, d);
    IdAt(j, "id", "/id", &out->id, file, d);

    if (j.contains("kind") && j["kind"].is_string()) {
        if (ek == EntityKind::Motion) d->Add("OUT_OF_RANGE", file, "/kind", "kind must be \"tracks\" or \"clip\"");
        else out->kind = kind;
    }
    if (j.contains("category") && j["category"].is_string()) {
        std::string c = j["category"].get<std::string>();
        static const char* const cats[] = { "groove", "isolation", "step", "wave", "accent", "idle" };
        bool ok = false;
        for (const char* k : cats) if (c == k) ok = true;
        if (!ok) d->Add("OUT_OF_RANGE", file, "/category", "category must be groove, isolation, step, wave, accent or idle");
        else out->category = c;
    }
    ReadTags(j, &out->tags, file, d);
    if (const json* in = Sub(j, "intensity", true)) {
        double lo = out->intensityMin, hi = out->intensityMax;
        bool a = Ranged(*in, "min", "/intensity/min", 0, 1, &lo, file, d);
        bool b = Ranged(*in, "max", "/intensity/max", 0, 1, &hi, file, d);
        (void)a; (void)b;
        if (lo > hi) d->Add("OUT_OF_RANGE", file, "/intensity", "min must not exceed max");
        else { out->intensityMin = (float)lo; out->intensityMax = (float)hi; }
    }
    ReadFallback(j, &out->fallback, file, d);

    if (ek == EntityKind::MotionTracks) ParseTracksPart(j, out, file, d);
    else if (ek == EntityKind::MotionClip) {
        out->requiredJoints.push_back(Joint::Hips);
        for (int r = 0; r < (int)Region::Count; r++) out->regions.push_back((Region)r);
        ParseClipPart(j, out, file, d);
    }
    return d->items.size() == before;
}

std::vector<Region> MotionRegions(const Motion& m)
{
    if (m.kind == "clip") return m.regions;
    std::vector<Region> out;
    for (int r = 0; r < (int)Region::Count; r++)
        for (const Track& t : m.tracks)
            if (RegionOf(t.joint) == (Region)r) { out.push_back((Region)r); break; }
    return out;
}

// ---- phrases ------------------------------------------------------------------------------------

bool ParsePhrase(const json& j, const std::string& file, Phrase* out, Diagnostics* d)
{
    size_t before = d->items.size();
    *out = Phrase();
    out->intensity = 0.5f; out->energyTarget = 0.5f; out->energyWidth = 1.0f;
    out->repeatMin = 1; out->repeatMax = 2; out->crossfadeCounts = 2.0f;
    ValidateFields(EntityKind::Phrase, j, file, d);
    if (!j.is_object()) return d->items.size() == before;
    if (j.contains("schemaVersion") && j["schemaVersion"].is_string()) CheckSchemaVersion(j, file, d);
    IdAt(j, "id", "/id", &out->id, file, d);
    if (j.contains("name") && j["name"].is_string()) {   // shown in the figure's dance menu
        const std::string n = j["name"].get<std::string>();
        size_t len = 0;
        for (unsigned char ch : n) if ((ch & 0xC0) != 0x80) len++;
        if (len < 1 || len > 40) d->Add("OUT_OF_RANGE", file, "/name", "name must be 1..40 characters");
        else out->name = n;
    }

    if (j.contains("lengthCounts") && j["lengthCounts"].is_number_integer()) {
        long long v = j["lengthCounts"].get<long long>();
        // spike (Rokoko): a whole recorded dance is one phrase, any whole number of counts up to the motion limit
        if (v < 4 || v > 64) d->Add("OUT_OF_RANGE", file, "/lengthCounts", "lengthCounts must be 4..64");
        else out->lengthCounts = (int)v;
    }
    ReadTags(j, &out->tags, file, d);
    {
        double v = out->intensity;
        Ranged(j, "intensity", "/intensity", 0, 1, &v, file, d);
        out->intensity = (float)v;
    }
    if (const json* e = Sub(j, "energy", true)) {
        double t = out->energyTarget, w = out->energyWidth;
        Ranged(*e, "target", "/energy/target", 0, 1, &t, file, d);
        Ranged(*e, "width", "/energy/width", 0.05, 2, &w, file, d);
        out->energyTarget = (float)t; out->energyWidth = (float)w;
    }
    if (const json* r = Sub(j, "repeat", true)) {
        double lo = out->repeatMin, hi = out->repeatMax;
        Ranged(*r, "min", "/repeat/min", 1, 8, &lo, file, d);
        Ranged(*r, "max", "/repeat/max", 1, 8, &hi, file, d);
        if (lo > hi) d->Add("OUT_OF_RANGE", file, "/repeat", "min must not exceed max");
        else { out->repeatMin = (int)lo; out->repeatMax = (int)hi; }
    }
    {
        double v = out->crossfadeCounts;
        Ranged(j, "crossfadeCounts", "/crossfadeCounts", 0.5, 8, &v, file, d);
        out->crossfadeCounts = (float)v;
    }

    const json* ls = Sub(j, "layers", false);
    if (!ls) return d->items.size() == before;
    if (ls->size() < 1 || ls->size() > 4) d->Add("OUT_OF_RANGE", file, "/layers", "layers must have 1..4 entries");
    for (size_t i = 0; i < ls->size(); i++) {
        const json& l = (*ls)[i];
        Layer ly = Layer();
        ly.weight = 1.0f; ly.start = 0; ly.end = (float)out->lengthCounts;
        std::string base = "/layers/" + std::to_string(i);
        if (!l.is_object()) { out->layers.push_back(ly); continue; }
        IdAt(l, "motion", base + "/motion", &ly.motion, file, d);
        bool roleOk = false;
        if (l.contains("role") && l["role"].is_string()) {
            std::string r = l["role"].get<std::string>();
            if (r != "primary" && r != "accent") d->Add("OUT_OF_RANGE", file, base + "/role", "role must be \"primary\" or \"accent\"");
            else { ly.role = r; roleOk = true; }
        }
        if (roleOk && ly.role == "accent") ly.weight = 0.3f;
        double w;
        if (Num(l, "weight", &w)) {
            double lo = 0.1, hi = 1.0;
            if (roleOk && ly.role == "accent") { lo = 0.05; hi = 0.5; }
            if (!roleOk) { lo = 0.05; hi = 1.0; }
            if (w < lo || w > hi) d->Add("OUT_OF_RANGE", file, base + "/weight", Fmt("%g is outside %g..%g", w, lo, hi));
            else ly.weight = (float)w;
        }
        double s = ly.start, e = ly.end;
        bool hasS = Num(l, "start", &s), hasE = Num(l, "end", &e);
        bool sOk = true, eOk = true;
        if (hasS && (s < 0 || !IsQuarter(s))) { d->Add("OUT_OF_RANGE", file, base + "/start", "start must be a multiple of 0.25, at least 0"); sOk = false; }
        if (hasE && (!IsQuarter(e) || (out->lengthCounts > 0 && e > out->lengthCounts))) {
            d->Add("OUT_OF_RANGE", file, base + "/end", "end must be a multiple of 0.25 and at most lengthCounts"); eOk = false;
        }
        if (sOk && eOk && out->lengthCounts > 0) {
            if (s >= e) d->Add("OUT_OF_RANGE", file, base + (hasS ? "/start" : "/end"), "start must be below end");
            else { ly.start = (float)s; ly.end = (float)e; }
        }
        ReadRegions(l, base + "/regions", &ly.regions, file, d);
        if (l.contains("stretch") && l["stretch"].is_boolean()) ly.stretch = l["stretch"].get<bool>();
        out->layers.push_back(ly);
    }
    return d->items.size() == before;
}

void CheckPhraseLayers(const Phrase& p, const std::string& file, const Registry& reg, Diagnostics* d)
{
    const int n = (int)p.layers.size();
    std::vector<std::vector<Region> > regs(n);
    for (int i = 0; i < n; i++) {
        const Layer& ly = p.layers[i];
        std::string base = "/layers/" + std::to_string(i);
        int mi = reg.FindMotion(ly.motion);
        if (mi < 0) { regs[i] = ly.regions; continue; }
        const Motion& m = reg.motions[mi];
        if (m.kind == "clip" && ly.role == "accent")   // ruling I2 (M3a): a clip has no bounded delta to clamp (7.4 step 3)
            d->Add("OUT_OF_RANGE", file, base + "/motion", "clip motions cannot be accents (use a tracks motion)");
        std::vector<Region> mr = MotionRegions(m);
        if (!ly.regions.empty()) {
            bool subset = true;
            for (Region r : ly.regions) if (std::find(mr.begin(), mr.end(), r) == mr.end()) subset = false;
            if (!subset) d->Add("LAYER_RANGE", file, base + "/regions", "regions must be a subset of the regions the motion touches");
            regs[i] = ly.regions;
        } else {
            regs[i] = mr;
        }
        if (m.kind == "tracks" && !ly.stretch && m.durationCounts > 0) {
            double ratio = (ly.end - ly.start) / m.durationCounts;
            double rn = std::floor(ratio + 0.5);
            if (rn < 1 || std::fabs(ratio - rn) > 1e-4)
                d->Add("LAYER_RANGE", file, base, "the cycle of the motion does not divide the layer span (set stretch to fit one cycle)");
        }
    }

    std::set<int> reported;
    bool gapReported = false;
    const int steps = p.lengthCounts * 4;
    for (int k = 0; k < steps; k++) {
        const float c = k * 0.25f;
        int owner[(int)Region::Count];
        for (int r = 0; r < (int)Region::Count; r++) owner[r] = -1;
        int accent = -1;
        bool anyPrimary = false;
        for (int i = 0; i < n; i++) {
            const Layer& ly = p.layers[i];
            if (!(ly.start <= c && c < ly.end)) continue;
            if (ly.role == "primary") {
                anyPrimary = true;
                for (Region r : regs[i]) {
                    int ri = (int)r;
                    if (owner[ri] >= 0 && owner[ri] != i) {
                        if (reported.insert(i).second)
                            d->Add("LAYER_CONFLICT", file, "/layers/" + std::to_string(i), "a second primary layer covers a region that is already taken");
                    } else owner[ri] = i;
                }
            } else if (ly.role == "accent") {
                if (accent >= 0 && accent != i) {
                    if (reported.insert(i).second)
                        d->Add("LAYER_CONFLICT", file, "/layers/" + std::to_string(i), "a second accent layer is active at the same count");
                } else accent = i;
            }
        }
        if (!anyPrimary && !gapReported) {
            gapReported = true;
            char buf[96];
            snprintf(buf, sizeof(buf), "no primary layer is active at count %g", c);
            d->Add("LAYER_CONFLICT", file, "/layers", buf);
        }
    }
}

// ---- registry -----------------------------------------------------------------------------------

namespace {
template <class T> int FindById(const std::vector<T>& v, const std::string& id)
{
    for (size_t i = 0; i < v.size(); i++) if (v[i].id == id) return (int)i;
    return -1;
}
}  // namespace

int Registry::FindStyle(const std::string& id) const { return FindById(styles, id); }
int Registry::FindPhrase(const std::string& id) const { return FindById(phrases, id); }
int Registry::FindMotion(const std::string& id) const { return FindById(motions, id); }
int Registry::FindCharacter(const std::string& id) const { return FindById(characters, id); }

// ---- the loader ---------------------------------------------------------------------------------

namespace {

struct Edge { int to; std::string pointer; };

// Depth-first search; one FALLBACK_CYCLE per back edge, at the file and pointer of the edge.
void FindCycles(const std::vector<std::vector<Edge> >& adj, const std::vector<std::string>& files, Diagnostics* d)
{
    const int n = (int)adj.size();
    std::vector<int> color(n, 0);   // 0 white, 1 on the stack, 2 done
    std::function<void(int)> visit = [&](int u) {
        color[u] = 1;
        for (const Edge& e : adj[u]) {
            if (color[e.to] == 1) d->Add("FALLBACK_CYCLE", files[u], e.pointer, "the fallback chain leads back to an entity on the chain");
            else if (color[e.to] == 0) visit(e.to);
        }
        color[u] = 2;
    };
    for (int u = 0; u < n; u++) if (color[u] == 0) visit(u);
}

bool ReadEntity(const std::filesystem::path& root, const std::string& rel, std::set<std::string>* seen, json* j, Diagnostics* d)
{
    namespace fs = std::filesystem;
    if (!IsValidContentPath(rel)) return false;                 // PATH_OUTSIDE_ROOT already reported by ParseIndex
    if (rel == "index.json") return false;                     // listing itself: INDEX_MISMATCH already reported
    if (!seen->insert(rel).second) return false;               // listed twice: INDEX_MISMATCH already reported
    std::error_code ec;
    if (!fs::is_regular_file(root / fs::u8path(rel), ec)) return false;   // INDEX_MISMATCH already reported
    std::string text;
    if (!ReadContentFile(root, rel, &text, d)) return false;
    return ParseJsonText(text, rel, j, d);
}

}  // namespace

static const size_t kMaxLocalMotions = 1600;   // SURI (spike): local/index.json (the 2,000-file cap still applies)
static bool g_localContent = true;

void SetLocalContentEnabled(bool on) { g_localContent = on; }
bool LocalContentEnabled() { return g_localContent; }

static bool LoadContentImpl(const std::filesystem::path& root, Registry* out, Diagnostics* d)
{
    Diagnostics diag;
    Registry reg;
    std::set<std::string> seen;

    {
        std::string text;
        json j;
        if (!ReadContentFile(root, "index.json", &text, &diag) || !ParseJsonText(text, "index.json", &j, &diag)) {
            diag.Sort();
            d->items.insert(d->items.end(), diag.items.begin(), diag.items.end());
            return false;
        }
        seen.insert("index.json");
        ParseIndex(j, "index.json", &reg.index, &diag);
    }
    // SURI (spike): local-only content - content/dance/local is git-ignored and never packaged (data whose licence
    // forbids redistribution, tried on the user's own machine). local/index.json {"motions": [paths from the content
    // root]} adds motions; local/flow/graph.json replaces the flow graph (flow.cpp).
    {
        std::error_code ec;
        if (g_localContent && std::filesystem::is_regular_file(root / "local" / "index.json", ec)) {
            const char* kLocal = "local/index.json";
            std::string text;
            json j;
            if (ReadContentFile(root, kLocal, &text, &diag) && ParseJsonText(text, kLocal, &j, &diag)) {
                seen.insert(kLocal);
                if (!j.is_object() || !j.contains("motions") || !j["motions"].is_array() || j["motions"].size() > kMaxLocalMotions) {
                    diag.Add("SCHEMA", kLocal, "/motions", "expected an array of at most " +
                             std::to_string(kMaxLocalMotions) + " motion paths");
                } else {
                    const json& a = j["motions"];
                    for (size_t i = 0; i < a.size(); i++) {
                        const std::string p = a[i].is_string() ? a[i].get<std::string>() : std::string();
                        if (!IsValidContentPath(p) || p.rfind("local/", 0) != 0)
                            diag.Add("PATH_OUTSIDE_ROOT", kLocal, "/motions/" + std::to_string(i),
                                     "a local motion path must be a content path under local/");
                        else reg.index.motions.push_back(p);
                    }
                }
            }
        }
    }
    CheckIndexComplete(root, reg.index, &diag);

    if (!reg.index.tuning.empty()) {
        json j;
        if (ReadEntity(root, reg.index.tuning, &seen, &j, &diag)) ParseTuning(j, reg.index.tuning, &reg.tuning, &diag);
    }

    // Entities with errors of their own are kept (their ids still count) but their cross-references are not checked,
    // because a failed entry would shift the array positions that the pointers rely on.
    std::vector<std::string> sFile, pFile, mFile, cFile;
    std::vector<bool> sClean, pClean, mClean, cClean;
    for (const std::string& rel : reg.index.styles) {
        json j; Style s;
        if (!ReadEntity(root, rel, &seen, &j, &diag)) continue;
        size_t b = diag.items.size();
        ParseStyle(j, rel, &s, &diag);
        reg.styles.push_back(s); sFile.push_back(rel); sClean.push_back(diag.items.size() == b);
    }
    for (const std::string& rel : reg.index.phrases) {
        json j; Phrase p;
        if (!ReadEntity(root, rel, &seen, &j, &diag)) continue;
        size_t b = diag.items.size();
        ParsePhrase(j, rel, &p, &diag);
        reg.phrases.push_back(p); pFile.push_back(rel); pClean.push_back(diag.items.size() == b);
    }
    for (const std::string& rel : reg.index.motions) {
        json j; Motion m;
        if (!ReadEntity(root, rel, &seen, &j, &diag)) continue;
        size_t b = diag.items.size();
        ParseMotion(j, rel, &m, &diag);
        reg.motions.push_back(m); mFile.push_back(rel); mClean.push_back(diag.items.size() == b);
    }
    for (const std::string& rel : reg.index.characters) {
        json j; Character c;
        if (!ReadEntity(root, rel, &seen, &j, &diag)) continue;
        size_t b = diag.items.size();
        ParseCharacter(j, rel, &c, &diag);
        reg.characters.push_back(c); cFile.push_back(rel); cClean.push_back(diag.items.size() == b);
    }

    // duplicate ids across all entity types: reported at the later file
    {
        std::set<std::string> ids;
        auto note = [&](const std::string& id, const std::string& file) {
            if (id.empty()) return;
            if (!ids.insert(id).second) diag.Add("DUPLICATE_ID", file, "/id", "id \"" + id + "\" is already used by another entity");
        };
        for (size_t i = 0; i < reg.styles.size(); i++) note(reg.styles[i].id, sFile[i]);
        for (size_t i = 0; i < reg.phrases.size(); i++) note(reg.phrases[i].id, pFile[i]);
        for (size_t i = 0; i < reg.motions.size(); i++) note(reg.motions[i].id, mFile[i]);
        for (size_t i = 0; i < reg.characters.size(); i++) note(reg.characters[i].id, cFile[i]);
    }

    // exactly one core style
    {
        int cores = 0;
        for (const Style& s : reg.styles) if (s.role == "core") cores++;
        if (cores != 1)
            diag.Add("OUT_OF_RANGE", "index.json", "/styles", cores == 0 ? "no style has role \"core\"" : "more than one style has role \"core\"");
    }

    // styles: pool references, reserved tags, fallbackStyle
    std::vector<std::vector<Edge> > styleAdj(reg.styles.size());
    for (size_t i = 0; i < reg.styles.size(); i++) {
        if (!sClean[i]) continue;
        const Style& s = reg.styles[i];
        for (size_t k = 0; k < s.phrasePool.size(); k++) {
            std::string ptr = "/phrasePool/" + std::to_string(k) + "/phrase";
            int pi = reg.FindPhrase(s.phrasePool[k].phrase);
            if (pi < 0) {
                diag.Add("UNKNOWN_REFERENCE", sFile[i], ptr, "unknown phrase \"" + s.phrasePool[k].phrase + "\"");
                continue;
            }
            if (s.role != "core")
                for (const std::string& t : reg.phrases[pi].tags)
                    if (IsReserved(t)) {
                        diag.Add("OUT_OF_RANGE", sFile[i], ptr, "phrase tagged \"" + t + "\" belongs to the core style only");
                        break;
                    }
        }
        if (!s.fallbackStyle.empty()) {
            int fi = reg.FindStyle(s.fallbackStyle);
            if (fi < 0 || reg.styles[fi].role == "core")
                diag.Add("UNKNOWN_REFERENCE", sFile[i], "/fallbackStyle", "\"" + s.fallbackStyle + "\" is not a dance style");
            else styleAdj[i].push_back(Edge{ fi, "/fallbackStyle" });
        }
    }
    FindCycles(styleAdj, sFile, &diag);

    // motions: fallback references and cycles
    std::vector<std::vector<Edge> > motionAdj(reg.motions.size());
    for (size_t i = 0; i < reg.motions.size(); i++) {
        if (!mClean[i]) continue;
        const Motion& m = reg.motions[i];
        for (size_t k = 0; k < m.fallback.size(); k++) {
            int mi = reg.FindMotion(m.fallback[k]);
            std::string ptr = "/fallback/" + std::to_string(k);
            if (mi < 0) diag.Add("UNKNOWN_REFERENCE", mFile[i], ptr, "unknown motion \"" + m.fallback[k] + "\"");
            else motionAdj[i].push_back(Edge{ mi, ptr });
        }
    }
    FindCycles(motionAdj, mFile, &diag);

    // characters: fallback references
    for (size_t i = 0; i < reg.characters.size(); i++) {
        if (!cClean[i]) continue;
        const Character& c = reg.characters[i];
        for (size_t k = 0; k < c.fallback.size(); k++)
            if (reg.FindMotion(c.fallback[k]) < 0)
                diag.Add("UNKNOWN_REFERENCE", cFile[i], "/fallback/" + std::to_string(k), "unknown motion \"" + c.fallback[k] + "\"");
    }

    // phrases: layer motions, then the layer rules
    for (size_t i = 0; i < reg.phrases.size(); i++) {
        if (!pClean[i]) continue;
        const Phrase& p = reg.phrases[i];
        for (size_t k = 0; k < p.layers.size(); k++)
            if (reg.FindMotion(p.layers[k].motion) < 0)
                diag.Add("UNKNOWN_REFERENCE", pFile[i], "/layers/" + std::to_string(k) + "/motion", "unknown motion \"" + p.layers[k].motion + "\"");
        CheckPhraseLayers(p, pFile[i], reg, &diag);
    }

    diag.Sort();
    d->items.insert(d->items.end(), diag.items.begin(), diag.items.end());
    if (diag.HasErrors()) return false;
    *out = std::move(reg);
    return true;
}

// Nothing may escape (spec 14): an unexpected exception becomes one PARSE_ERROR and *out stays untouched.
bool LoadContent(const std::filesystem::path& root, Registry* out, Diagnostics* d)
{
    try {
        return LoadContentImpl(root, out, d);
    } catch (...) {
        d->Add("PARSE_ERROR", "", "", "internal error while loading content");
        return false;
    }
}

}  // namespace dance
