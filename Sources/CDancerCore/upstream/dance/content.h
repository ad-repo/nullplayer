// content.h
//
// Phase 17 M1: dance content plumbing. Diagnostics, the KnownFields tables that drive the generic
// JSON validator, safe file reading, the content index and the tuning profile (spec 4.1, 4.2, 4.8, 13.5).
// Plain data types only: no nlohmann here (the json-taking parsers live in dance/content_json.h).
#pragma once

#include "dance/pose.h"
#include "dance/quat.h"
#include "dance/rig.h"
#include <filesystem>
#include <string>
#include <vector>

namespace dance {

// Motion is the kind-agnostic table (used when "kind" is missing or unknown); MotionTracks and MotionClip add the
// per-kind required members and reject the other kind's members (appended so existing values keep their numbers).
enum class EntityKind : int { Index, Tuning, Style, Motion, Phrase, Character, MotionTracks, MotionClip };

struct Diag { std::string code, file, pointer, message; };

struct Diagnostics {
    std::vector<Diag> items;
    void Add(const char* code, const std::string& file, const std::string& pointer, const std::string& message);
    bool HasErrors() const;
    void Sort();                    // by file, then pointer, then code (stable)
    std::string ToText() const;     // one line per item: "CODE file#pointer message"
};

// One known JSON member. pointer is a JSON-pointer pattern with "*" matching any array index or object key,
// e.g. "/tracks/*/keyframes/*/count". type is one of "string","number","integer","bool","array","object".
// When several patterns match a node, the one with the fewest "*" wins.
struct FieldSpec { const char* pointer; const char* type; bool required; };

// The ONLY source the validator uses for UNKNOWN_FIELD / MISSING_FIELD / WRONG_TYPE.
const std::vector<FieldSpec>& KnownFields(EntityKind k);

// rel must be relative, use '/', have no '..', no drive, no leading '/', end in ".json"; else PATH_OUTSIDE_ROOT.
bool IsValidContentPath(const std::string& rel);
bool ReadContentFile(const std::filesystem::path& root, const std::string& rel, std::string* text, Diagnostics* d);

struct ContentIndex { std::string schemaVersion, tuning; std::vector<std::string> styles, phrases, motions, characters; };

struct ActivityLevels { double low = 0.35, medium = 0.65, high = 0.9; };
struct FadeTuning { double minSec = 1.2, maxSec = 3.0; };
struct TimingTuning { double lockConf = 0.8, softConf = 0.5, freeRunAfterSec = 4, recoverConf = 0.6, recoverSec = 2, freeRunBpm = 90; };
struct WarmupTuning { double seconds = 6, lowEnergy = 0.35, maxSeconds = 20; };

struct Tuning {
    ActivityLevels activityLevels;
    FadeTuning fade;
    double stateFadeSec = 2.0;
    double minRunSec = 8.0;
    int styleHoldCounts = 16;
    double styleSwitchRatio = 1.25;
    TimingTuning timing;
    WarmupTuning warmup;
    double peakSeconds = 6;
    double smoothingSec = 0.12;
    double maxJointSpeedDegPerSec = 720;
    double accentMaxDeg = 15;
    double accentMaxH = 0.02;
    double latencyMs = 0;
    double layerBlendCounts = 0.5;   // 7.5: the blend of a layer that starts or ends inside a phrase, in counts
};

// Every *.json under root except index.json listed exactly once; INDEX_MISMATCH per offending path.
void CheckIndexComplete(const std::filesystem::path& root, const ContentIndex& idx, Diagnostics* d);

// ---- styles and characters (spec 4.3, 4.7) -------------------------------------------------------

struct PoolEntry {
    std::string phrase; float weight;
    bool menuOnly = false;   // SURI (spike): listed in the dance menu, never drawn automatically
};
struct Style {
    std::string id, name, fallbackStyle, role;
    float bpmMin = 0, bpmMax = 0;
    std::vector<float> countRates;
    float energyTarget = 0.5f, energyWidth = 1.0f, minConfidence = 0;
    std::vector<PoolEntry> phrasePool;
};
struct JointEntry { std::string bone; bool hasLimits; LimitsDeg limits; Quat rotationCorrection; };
struct Character {
    std::string id, matchJointPrefix, matchFile;
    bool hasJoint[(int)Joint::Count];
    JointEntry joints[(int)Joint::Count];
    std::string neutralClip;
    float neutralTime;
    bool hasNeutralOffset[(int)Joint::Count];
    Vec3 neutralOffsetDeg[(int)Joint::Count];
    std::vector<std::string> capabilities, fallback;
    Character();
};

bool IsValidId(const std::string& id);   // 4.1 pattern, at most 64 characters
bool IsValidTag(const std::string& tag); // ^[a-z0-9-]{1,32}$

// ---- motions, phrases, registry (spec 4.4-4.6, 7.2, 13.5) ---------------------------------------

// q: a rotationDeg key's rotation, prepared at load (PrepareTrack, spec 18: no Euler conversion per frame)
struct Key { float count; Vec3 value; Quat q = QuatIdentity(); };
struct Track { Joint joint; std::string property;   /* "rotationDeg" | "translationH" */
               std::string interpolation; std::vector<Key> keyframes;
               // M6 (spec 18): filled by PrepareTrack at load, so EvaluateTracks compares no strings per frame. A
               // track built in memory without it (tests, tools) is evaluated from the strings, with the same result.
               bool prepared = false;
               unsigned char kind = 2;     // 0 rotationDeg, 1 translationH, 2 other (ignored)
               unsigned char interp = 2;   // 0 step, 1 linear, 2 cubic
};
// Fills a track's kind, interp and key rotations from its strings and values (motion.cpp). Call after any change.
void PrepareTrack(Track* t);
struct Motion { std::string id, kind /* "tracks"|"clip" */, category; std::vector<std::string> tags, fallback;
                float intensityMin, intensityMax;
                // tracks
                float durationCounts; bool loop; std::vector<Joint> requiredJoints, optionalJoints; std::vector<Track> tracks;
                // clip
                std::string clip; float clipBpm, rateMin, rateMax; std::vector<Region> regions; bool inPlace; };
// regions empty = not given (all regions the motion touches).
struct Layer { std::string motion, role; float start, end, weight; std::vector<Region> regions; bool stretch; };
struct Phrase { std::string id; int lengthCounts; std::vector<std::string> tags; float intensity, energyTarget,
                energyWidth; int repeatMin, repeatMax; float crossfadeCounts; std::vector<Layer> layers;
                std::string name; };   // name: optional, for the figure's dance menu ("" = derived from the id)
struct Registry {
    ContentIndex index; Tuning tuning;
    std::vector<Style> styles; std::vector<Phrase> phrases; std::vector<Motion> motions; std::vector<Character> characters;
    int FindStyle(const std::string& id) const;  int FindPhrase(const std::string& id) const;
    int FindMotion(const std::string& id) const; int FindCharacter(const std::string& id) const;   // -1 if absent
};

std::vector<Region> MotionRegions(const Motion& m);   // tracks: the regions of its track joints; clip: its regions

// Layer rules of 7.2 plus the region-subset and cycle checks of 4.6, for one phrase against a registry's motions.
// LAYER_CONFLICT / LAYER_RANGE at /layers/<i>. A layer whose motion is unknown is skipped for region/cycle checks
// (UNKNOWN_REFERENCE is LoadContent's job) but still counts as covering every count.
void CheckPhraseLayers(const Phrase& p, const std::string& file, const Registry& reg, Diagnostics* d);

// Phase 17 M5: a character descriptor file outside the content folder (5.2 step 1: the <model stem>.dance.json
// sidecar next to the model). The same checks as a content character file: size (TOO_LARGE over 1 MB), JSON
// (PARSE_ERROR, depth), the field walker and the value checks. Diagnostics name the file by its file name. On any error
// returns false with the diagnostics sorted, and *out is left untouched. Never throws.
bool LoadCharacterFile(const std::filesystem::path& file, Character* out, Diagnostics* d);

// Reads index.json, every listed file, validates all (per file + cross-file), sorts diagnostics.
// On any error: returns false, *out untouched. Lists stay in index order (= content order, 4.1).
bool LoadContent(const std::filesystem::path& root, Registry* out, Diagnostics* d);

// SURI (spike): whether LoadContent / LoadFlowGraph read the local-only content (<root>/local, git-ignored, never
// packaged). On by default (MilkDrop, previews); the unit tests turn it off so they test the shipped content only.
void SetLocalContentEnabled(bool on);
bool LocalContentEnabled();

}  // namespace dance
