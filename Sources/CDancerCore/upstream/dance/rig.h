// rig.h
//
// Phase 17 M1: the canonical rig (spec 5.1): 19 joints in 6 regions, plus the
// model-side rig description the pose maths runs on.
#pragma once

#include "dance/mat4.h"
#include "dance/quat.h"
#include <string>
#include <vector>

namespace dance {

enum class Joint : int { Hips, Spine, Chest, Neck, Head,
    LeftShoulder, LeftUpperArm, LeftLowerArm, LeftHand,
    RightShoulder, RightUpperArm, RightLowerArm, RightHand,
    LeftUpperLeg, LeftLowerLeg, LeftFoot, RightUpperLeg, RightLowerLeg, RightFoot, Count };
enum class Region : int { Core, Head, LeftArm, RightArm, LeftLeg, RightLeg, Count };

const char* JointName(Joint j);                         // "Hips" ... ; nullptr for Count
bool JointFromName(const std::string& s, Joint* out);   // exact, case-sensitive
Region RegionOf(Joint j);                               // table of 5.1
const char* RegionName(Region r);                       // "core","head","leftArm","rightArm","leftLeg","rightLeg"
bool RegionFromName(const std::string& s, Region* out);

struct RigJoint { std::string name; int parent; Vec3 restT; Quat restR; Vec3 restS; };
struct RigTrack { int joint; enum Path { T, R, S } path; std::vector<float> times, values; bool step; };   // values: 3 (T,S) or 4 (R) per key
struct RigClip  { std::string name; float duration; std::vector<int> animatedJoints; std::vector<RigTrack> tracks; };
struct RigModel {
    std::vector<RigJoint> joints;   // skin order; a parent may come after its child
    Mat4 rootAncestors;             // A (6.1); identity if none
    float height;                   // H (6.1)
    std::vector<RigClip> clips;
};

// H for the pose maths: rig.height when finite and positive, else 1 model unit (13.1), so a flat or broken model
// still moves its Hips and never turns a translation into NaN.
inline float RigHeight(const RigModel& rig) { return (rig.height > 0.0f && rig.height < 3.0e38f) ? rig.height : 1.0f; }

std::vector<int> ParentFirstOrder(const RigModel& rig);   // every parent before its children; stable for ties

} // namespace dance
