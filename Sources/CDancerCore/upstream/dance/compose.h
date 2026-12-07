// compose.h
//
// Phase 17 M3a: layer composition and global post-processing (spec 7.3-7.6, 6.7, 9.3, 10.4, 13.1).
// Phase 17 M4: the composer is split (ruling I4) into a stateless layer pass (ComposeLayers), a pose blend
// (BlendPoses) and a stateful post-process (PostProcess), so a crossfade (8.5) blends two raw poses and
// post-processes the visible result once. Compose = ComposeLayers + PostProcess.
// Per-frame code: none of these allocates (every buffer is sized in Bind) or throws.
#pragma once

#include "dance/bind.h"
#include "dance/content.h"
#include "dance/motion.h"
#include "dance/pose.h"
#include "dance/rig.h"
#include <stddef.h>
#include <vector>

namespace dance {

const int kMaxComposeLayers = 4;

struct ActiveLayer {
    int motion;              // registry motion index
    bool accent;             // role: accent (true) or primary (false)
    float weight;            // 0..1
    unsigned regionMask;     // bit (1u << (int)Region)
    double count;            // counts since the layer started (tracks)
    ClipPlayer* clip;        // the layer's player (clip motions); Compose reads Time(), the caller advances it
    float span;              // layer end - start in counts (tracks; EvaluateTracks)
    bool stretch;            // the layer's stretch flag (tracks; EvaluateTracks)
    bool outgoing = false;   // in its blend tail past its end (7.5): composed before the other layers of its role
    // 7.5, for a primary that is blending (outgoing, or ramp < 1): the composer forms its pose at baseWeight *
    // intensity from neutral (joints of its regions it does not animate: neutral) and mixes the joint toward it by
    // ramp, or by 1 on the regions of holdMask. A ramp of 1 thus reproduces the layer's own pose exactly, whatever
    // an outgoing layer left on the joint, so nothing snaps when a tail ends. Other layers use weight as before.
    float ramp = 1.f;        // the blend ramp (weight = baseWeight * ramp)
    // The authored weight. 0 (or not finite) means "use weight": a layer whose authored weight is 0 then also has
    // weight 0 and is skipped, so a caller never needs a separate "no base weight" value.
    float baseWeight = 0.f;
    unsigned holdMask = 0;   // rule 4: the regions of an outgoing primary held at the full ramp (1)
    // SURI (spike, flow dance): a root base for a track layer - its Hips delta is turned by rootYawDeg about the
    // vertical axis and moved by (rootX, 0, rootZ) H, in character space (the piece continues where the last one ended)
    bool root = false;
    float rootYawDeg = 0.f, rootX = 0.f, rootZ = 0.f;
};

inline unsigned RegionBit(Region r) { return 1u << (int)r; }
const unsigned kAllRegions = (1u << (int)Region::Count) - 1u;

// The regionMask of a phrase layer (7.1): l.regions when set; otherwise the regions m touches (tracks: the regions of
// the joints it has tracks on; clips: m.regions, every region when a hand-made clip motion declares none).
unsigned LayerRegionMask(const Registry& reg, const Motion& m, const Layer& l);

// Per joint: slerp R, lerp T and S, with w clamped to 0..1 (NaN -> 0); w 0 gives a, w 1 gives b exactly.
// a, b and *out must have the same joint count, else nothing is written. out may alias a or b.
void BlendPoses(const Pose& a, const Pose& b, float w, Pose* out);

class PoseComposer {
public:
    PoseComposer();

    // Sizes every buffer once (poses, globals, filter state). Call again after a rebind.
    // rig and bc must outlive the composer (or the next Bind).
    void Bind(const RigModel& rig, const BoundCharacter& bc, const Tuning& t);
    // M6 (13.5 reload): Bind for new content on the same rig, keeping the speed limit and smoothing state (no snap)
    void Rebind(const RigModel& rig, const BoundCharacter& bc, const Tuning& t);

    // The layer pass of one frame (7.4 and 7.6 step 1), no filter state. layers: at most 4 (extra ones are ignored),
    // already filtered to usable motions. intensityFactor: MusicalClock::IntensityFactorSmoothed(). Steps: neutral ->
    // primary (tracks: delta applied to N; clip: sampled pose, in-place Hips X/Z, only for the joints of
    // regionMask & the clip motion's declared regions) -> accent (delta*weight, Euler components clamped
    // +-accentMaxDeg, translation +-accentMaxH) -> intensity, per layer: i = lerp(min, max, activity) *
    // intensityFactor -> joint limits (own rotation). Non-finite joint -> neutral; *raw is always finite, even for a
    // non-finite bc.neutral or rig.height (13.1). A clip motion in the accent role is rejected by the content
    // validator; if one reaches here anyway it is skipped. The layers are applied in a canonical order (primaries,
    // then accents; within each, outgoing layers first (7.5); then by motion, regions, ...), so the order of the array
    // does not change the result. An outgoing primary at weight 1 then an incoming one at weight t on the same joint
    // give slerp(outgoing, incoming, t) (at intensity 1).
    // *raw must already have the joint count, else nothing is written.
    void ComposeLayers(const Registry& reg, const ActiveLayer* layers, int count, float activity, float intensityFactor,
                       Pose* raw);

    // The post-process of one frame (7.6 steps 2-3), stateful: speed limit (rotation maxJointSpeedDegPerSec * dt,
    // Hips translation 1 h/s * dt, measured under the parent global of raw), then smoothing toward the limiter's
    // output. A non-finite raw joint counts as its neutral. The output and the filter state are always finite.
    // raw and *out must already have the joint count, else nothing is written (and the state is not advanced).
    // out may alias raw.
    void PostProcess(const Pose& raw, float dtSec, Pose* out);

    // One frame = ComposeLayers into an internal raw pose, then PostProcess. *out is resized to the joint count when
    // it differs.
    void Compose(const Registry& reg, const ActiveLayer* layers, int count, float activity, float intensityFactor,
                 float dtSec, Pose* out);

    void ResetFilter();                        // next PostProcess output = its raw input

    int NonFiniteCount() const { return nonFinite_; }   // debug counter (13.1)
    size_t CapacitySignature() const;          // test only: hash of every internal buffer's capacity and address

private:
    // one usable layer of this frame: its motion, model clip (-1 = tracks), effective region mask, sanitised
    // weight and intensity, and (7.5) the held regions with their weight and the blending flag
    struct Slot { const Motion* m; const ActiveLayer* l; int clip; unsigned mask; float w; float i; bool blend;
                  float wa; float ramp; unsigned hold; };

    Mat4 HipsParentGlobal(const Pose& p) const;   // the parent global of the Hips under p (finite joints; N otherwise)

    const RigModel* rig_;
    const BoundCharacter* bc_;
    Tuning t_;
    int n_;
    int hips_;                                 // model joint of Hips, -1 if unmapped
    std::vector<int> hipsChain_;               // the Hips' ancestors, root first (PostProcess rebuilds their globals)
    std::vector<int> sweep_;                   // regions in 5.1 order, parents first
    std::vector<int> canon_;                   // per model joint: canonical joint mapped to it, -1
    Pose neutral_;                             // bc.neutral, every non-finite joint replaced (rest, else identity)
    Pose pose_;                                // Compose's raw pose (ComposeLayers -> PostProcess)
    std::vector<Mat4> g_;                      // ComposeLayers: the globals of the pose being composed
    Pose clipPose_[kMaxComposeLayers];         // per layer slot: the sampled clip pose
    MotionDeltas deltas_[kMaxComposeLayers];   // per layer slot: the evaluated tracks
    Slot slots_[kMaxComposeLayers];
    Pose lim_;                                 // speed-limiter state
    Pose out_;                                 // smoothing state = the last output
    bool hasState_;
    int nonFinite_;
};

} // namespace dance
