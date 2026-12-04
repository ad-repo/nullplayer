// rig.cpp
//
// Phase 17 M1: canonical rig tables and parent-first ordering.

#include "dance/rig.h"

namespace dance {

static const char* const kJointNames[] = {
    "Hips", "Spine", "Chest", "Neck", "Head",
    "LeftShoulder", "LeftUpperArm", "LeftLowerArm", "LeftHand",
    "RightShoulder", "RightUpperArm", "RightLowerArm", "RightHand",
    "LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "RightUpperLeg", "RightLowerLeg", "RightFoot" };

static const Region kJointRegions[] = {
    Region::Core, Region::Core, Region::Core, Region::Head, Region::Head,
    Region::LeftArm, Region::LeftArm, Region::LeftArm, Region::LeftArm,
    Region::RightArm, Region::RightArm, Region::RightArm, Region::RightArm,
    Region::LeftLeg, Region::LeftLeg, Region::LeftLeg,
    Region::RightLeg, Region::RightLeg, Region::RightLeg };

static const char* const kRegionNames[] = { "core", "head", "leftArm", "rightArm", "leftLeg", "rightLeg" };

const char* JointName(Joint j)
{
    int i = (int)j;
    return (i >= 0 && i < (int)Joint::Count) ? kJointNames[i] : nullptr;
}

bool JointFromName(const std::string& s, Joint* out)
{
    for (int i = 0; i < (int)Joint::Count; ++i)
        if (s == kJointNames[i]) { if (out) *out = (Joint)i; return true; }
    return false;
}

Region RegionOf(Joint j)
{
    int i = (int)j;
    return (i >= 0 && i < (int)Joint::Count) ? kJointRegions[i] : Region::Core;
}

const char* RegionName(Region r)
{
    int i = (int)r;
    return (i >= 0 && i < (int)Region::Count) ? kRegionNames[i] : nullptr;
}

bool RegionFromName(const std::string& s, Region* out)
{
    for (int i = 0; i < (int)Region::Count; ++i)
        if (s == kRegionNames[i]) { if (out) *out = (Region)i; return true; }
    return false;
}

std::vector<int> ParentFirstOrder(const RigModel& rig)
{
    const int n = (int)rig.joints.size();
    std::vector<int> order;
    order.reserve(n);
    std::vector<char> done(n, 0);
    // Repeated passes in index order: stable, and an already parent-first rig keeps its order.
    while ((int)order.size() < n) {
        bool progress = false;
        for (int i = 0; i < n; ++i) {
            if (done[i]) continue;
            int p = rig.joints[i].parent;
            bool rootLike = (p < 0 || p >= n || p == i);
            if (rootLike || done[p]) { done[i] = 1; order.push_back(i); progress = true; }
        }
        if (!progress) {   // cycle: append the rest so every joint still appears once
            for (int i = 0; i < n; ++i) if (!done[i]) { done[i] = 1; order.push_back(i); }
        }
    }
    return order;
}

} // namespace dance
