// bind.h
//
// Phase 17 M1: choosing a character descriptor and binding it to a model rig (spec 5.2, 5.3, 6.4, 9.1).
#pragma once

#include "dance/content.h"
#include "dance/pose.h"
#include "dance/rig.h"
#include <string>
#include <utility>
#include <vector>

namespace dance {

struct DescriptorChoice {
    std::string source;   // "sidecar" | "match.file" | "match.jointPrefix" | "mixamo" | "generic"
    Character desc;
};

// sidecar: the parsed <model>.dance.json or nullptr. modelFileName: file name only (e.g. "skeleton-30k-slim.glb").
DescriptorChoice ChooseDescriptor(const RigModel& rig, const std::string& modelFileName,
                                  const Character* sidecar, const Registry& reg);
Character MixamoDescriptor(const RigModel& rig);    // 5.2 step 4 (bones as found: with or without "mixamorig:")
int MixamoMatchCount(const RigModel& rig);          // canonical joints that resolve by the Mixamo table
Character GenericDescriptor(const RigModel& rig);   // 5.2 step 5

struct MotionCheck { std::string id; bool usable; std::string reason; };   // "" | "MISSING_JOINT <Joint>" | "MISSING_CLIP <name>" | "EMPTY_CLIP <name>"

struct CompatibilityReport {
    std::string status;                             // "OK" | "RIG_UNSUPPORTED"
    std::vector<Joint> mapped, missing;
    std::vector<std::string> warnings;              // "MISSING_BONE <Joint> <bone>", "NONUNIFORM_SCALE <first joint>[ (+N more)]",
                                                    // "NEGATIVE_SCALE <first joint>[ (+N more)]" (determinant of a global 3x3 < 0),
                                                    // "NONFINITE_NEUTRAL <joint name>" (that joint uses its rest pose),
                                                    // "BAD_HEIGHT" (rig.height not finite or <= 0; RigHeight uses 1)
    std::vector<MotionCheck> motions;               // registry order
    std::vector<std::pair<std::string, std::vector<std::string>>> phrasesPerStyle;   // style id -> usable phrase ids (pool order)
};

struct BoundCharacter {
    int modelJoint[(int)Joint::Count];              // -1 = absent
    std::vector<int> order;                         // ParentFirstOrder
    std::vector<Region> modelRegion;                // per model joint: region of the nearest mapped ancestor-or-self, else Core
    std::vector<Quat> correction;                   // per model joint (identity default); already baked into `neutral` -
                                                    // per-frame ApplyCharacterDeltas calls from `neutral` pass correction = nullptr
    std::vector<bool> hasLimits;
    std::vector<LimitsDeg> limits;                  // per model joint
    Pose neutral;                                   // rest -> neutral clip sample -> neutral.offsets + correction; correction is applied here ONCE
    std::string neutralClip;
    float neutralTime;
    std::vector<int> motionClip;                    // per registry motion: model clip index, or -1
    std::vector<bool> motionUsable, phraseUsable;   // per registry motion / phrase
    int safeMotion = -1;                            // 13.2 step 3, resolved at bind time (FindSafeMotion); -1 = none
    // user 2026-11-26: a turned neutral clip (Idle_02: chest -12 deg) - the engine's output turns the whole figure by
    // `facing` at `facingJoint` (the hips: rotation and position, in the hips' parent frame) so the chest faces the
    // camera; the neutral and every motion stay as captured. Identity (w = 1) / -1 = no turn. facingDeg: for reports.
    Quat facing{ 0.f, 0.f, 0.f, 1.f };
    float facingDeg = 0.f;
    int facingJoint = -1;
    // user 2026-11-29: the neutral's Hips yaw against the rest pose (deg, + = the figure's left; Idle_02: -23). A
    // recorded flow piece faces the camera when its Hips delta yaw cancels it (flow re-centre, DanceEngine).
    float neutralHipsYawDeg = 0.f;
    BoundCharacter();
};

// 13.2 step 3: the first usable motion of desc.fallback, then the first usable one among the fallback lists of those
// motions (one level). Ids not in the registry are skipped. Returns a registry motion index or -1. Allocates: bind time only.
int FindSafeMotion(const Registry& reg, const Character& desc, const std::vector<bool>& motionUsable);

CompatibilityReport BindCharacter(const RigModel& rig, const Character& desc, const Registry& reg, BoundCharacter* out);

} // namespace dance
