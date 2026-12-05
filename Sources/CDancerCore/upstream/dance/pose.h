// pose.h
//
// Phase 17 M1: character-space pose maths (spec 6.1, 6.4, 6.7).
#pragma once

#include "dance/mat4.h"
#include "dance/quat.h"
#include "dance/rig.h"
#include <vector>

namespace dance {

struct JointPose { Vec3 t; Quat r; Vec3 s; };
struct Pose { std::vector<JointPose> local; };            // one per RigModel joint

Pose RestPose(const RigModel& rig);

// One parent-first sweep, writing G_j for every joint straight into *globals. No allocation.
// rotDelta / transH are per model joint (nullptr = none; identity / zero = none).
// correction: per model joint (nullptr = identity). It is applied ONCE, when the neutral pose N is built
// (BoundCharacter::neutral already contains it); every per-frame call that starts from N passes nullptr.
// Guard: *globals must already hold >= rig.joints.size() entries (the caller sizes it once, e.g. when binding)
// and pose->local likewise; otherwise the call returns without touching anything.
void ApplyCharacterDeltas(const RigModel& rig, const std::vector<int>& order,
                          const Quat* rotDelta, const Vec3* transH, const Quat* correction,
                          Pose* pose, std::vector<Mat4>* globals);

// Same guard and no allocation: *globals must hold >= rig.joints.size() entries.
void ComputeGlobals(const RigModel& rig, const std::vector<int>& order, const Pose& pose, std::vector<Mat4>* globals);

struct LimitsDeg { float lo[3]; float hi[3]; };            // x, y, z in character-space Euler (6.3)
// True when either Euler triple of `relative` (ToEulerDeg or its EulerAltDeg) is inside the limits.
bool WithinLimits(const Quat& relative, const LimitsDeg& lim);
// Clamps the Euler triple of `relative` to the limits: an inside triple is kept; otherwise the ToEulerDegNearest
// triple is clamped (for rotations within +-90 that is ToEulerDeg, as before). Large rotations clamp sensibly.
Quat LimitRelativeRotation(const Quat& relative, const LimitsDeg& lim);
Vec3 ClampAccentDeg(const Vec3& eulerDeg, float weight, float maxDeg);    // each component (v*weight) clamped to +-maxDeg
                                                                          // (pass ToEulerDegNearest of the delta)

} // namespace dance
