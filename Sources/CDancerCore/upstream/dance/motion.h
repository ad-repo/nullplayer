// motion.h
//
// Phase 17 M3a: clip sampling and tempo-matched clip playback (spec 9.2, 9.3).
// Per-frame code: no heap allocation, no exceptions.
#pragma once

#include "dance/content.h"
#include "dance/pose.h"
#include "dance/rig.h"

namespace dance {

// Writes the clip's T/R/S at time t (wrapped to [0,duration)) into the joints it animates; other joints untouched.
// Linear (R: slerp) and step as in the file; cubic-spline samplers already hold only their key values.
// An invalid clip index, a non-positive duration or a pose with too few joints does nothing.
void SampleClip(const RigModel& rig, int clip, double t, Pose* inOut);

// One per active clip layer.
class ClipPlayer {
public:
    ClipPlayer();
    void Start();   // t = 0, rate = 1, first = true
    // rate = 1 when clipBpm or bpmS is 0; otherwise the target is clamp(bpmS/clipBpm, rateMin, rateMax),
    // approached at no more than 0.5 per second; the first Advance after Start takes the target directly.
    void Advance(float dtSec, float bpmS, float clipBpm, float rateMin, float rateMax, float duration);
    double Time() const { return t_; }
    float Rate() const { return rate_; }
private:
    double t_;
    float rate_;
    bool first_;
};

// ---- keyframe tracks (spec 4.4, 6.3, 6.6, 8.3) ----

struct JointDelta { bool hasRot; Quat rot; bool hasTrans; Vec3 transH; };   // character-space delta from neutral
struct MotionDeltas { JointDelta joint[(int)Joint::Count]; };

// countInLayer: counts since the layer started; span = end - start. Loop: cycle = durationCounts, or span when stretch.
// Non-loop: holds the last key after one cycle. Rotation keys -> quaternions (FromEulerDeg), then step / slerp / Catmull-Rom
// (neighbours wrap for loops, end keys repeated otherwise); translation component-wise the same way.
// Joints without a track get hasRot = hasTrans = false. No allocation.
void EvaluateTracks(const Motion& m, double countInLayer, float span, bool stretch, MotionDeltas* out);


} // namespace dance
