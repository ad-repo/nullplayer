// figure_model.h
//
// Phase 17 M3a: the figure model. Loads a rigged glTF 2.0 / GLB model (one skinned mesh, up to
// 4 joint influences per vertex, up to 128 joints) into plain arrays plus its animation clips,
// and bridges it to dance::RigModel. Re-implemented from the phase 16 loader (spec 16).
// Pure code: no D3D, no window. All types live in namespace dance.
#pragma once

#include "dance/pose.h"
#include "dance/rig.h"
#include <stddef.h>
#include <stdint.h>
#include <string>
#include <vector>

namespace dance {

struct FigureVertex {
    float pos[3];
    float nrm[3];
    float uv[2];
    unsigned char joint[4];
    float weight[4];   // sums to 1
};

struct FigureJoint {
    int parent;              // index into joints, -1 for a root
    float inverseBind[16];   // column-major, as in glTF
    float rootParent[16];    // world matrix of the non-joint ancestors of a root (e.g. "Armature"); identity otherwise
    float restT[3], restR[4], restS[3];   // rest pose; restR is x, y, z, w
    std::string name;
};

struct FigureClip {
    std::string name;
    float duration;
    std::vector<RigTrack> tracks;
};

struct FigureModel {
    std::vector<FigureVertex> vertices;
    std::vector<uint32_t> indices;
    std::vector<FigureJoint> joints;
    std::vector<FigureClip> clips;
    float boundsMin[3], boundsMax[3];   // bind-pose bounds
};

// Assumption: RigModel has a single rootAncestors, so all root joints must sit under the same
// non-joint ancestor chain (their rootParent matrices equal within 1e-6); otherwise loading fails
// with "model has joints under more than one armature".
// Accepts .glb bytes and .gltf JSON bytes (with embedded data: buffers). Caps of spec 16.
// On failure returns false and sets *error to an English reason; *out is left empty. Never throws.
bool LoadFigureGlb(const void* data, size_t size, FigureModel* out, std::string* error);

// Reads the file with the C runtime (at most 64 MB), then LoadFigureGlb. Never throws.
bool LoadFigureFile(const std::wstring& path, FigureModel* out, std::string* error);

// Index of the clip with this name, -1 if missing.
int FindClip(const FigureModel& m, const char* name);

// joints (skin order), rootAncestors (first root joint's rootParent), height = boundsMax.y - boundsMin.y,
// clips with tracks and animatedJoints (sorted joint indices that have a track).
void MakeRigModel(const FigureModel& m, RigModel* out);

// Phase 17 M5: CPU skinning (ported from phase 16).
// Pre-sized buffers: globals >= joints, pos/nrm == 3 * vertices; otherwise returns false and writes nothing.
// Also false (nothing written) unless rig.joints and order have the model's joint count and pose.local at least that.
// Skin matrix of joint j = G_j * inverseBind_j (G from ComputeGlobals, root ancestors included). No allocation.
// *globals is scratch: on return it holds the skin matrices (G_j * inverseBind_j), not the bare globals.
// pos gets the skinned positions, nrm the skinned normals (upper 3x3 of the blended skin matrix, normalised;
// a degenerate normal becomes (0, 1, 0)). Influences with weight <= 0 or a joint index out of range are skipped.
bool SkinMesh(const FigureModel& m, const RigModel& rig, const std::vector<int>& order, const Pose& pose,
              std::vector<Mat4>* globals, std::vector<float>* pos, std::vector<float>* nrm);

} // namespace dance
