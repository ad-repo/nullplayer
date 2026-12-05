// figure_model.cpp
//
// Phase 17 M3a: see figure_model.h. The only translation unit that compiles cgltf.

#include "figure_model.h"

#include <math.h>
#include <string.h>
#include <new>
#include <exception>
#include <stdio.h>
#include <algorithm>
#include <filesystem>   // Modified for NullPlayer: for fopen on a UTF-8 path

#pragma warning(push, 0)
#define CGLTF_IMPLEMENTATION
#include <cgltf/cgltf.h>   // Modified for NullPlayer: was a relative include of third_party/cgltf
#pragma warning(pop)

namespace dance {

static const size_t kMaxJoints = 128;
static const size_t kMaxTriangles = 200000;
static const size_t kMaxVertices = 1000000 < kMaxTriangles * 3 ? 1000000 : kMaxTriangles * 3;   // crafted-file limit
static const size_t kMaxKeys = 100000;   // per animation sampler
// all joint channels of all clips together, in floats (times + values): 2M floats = 8 MB, i.e. four full-size
// rotation samplers; the shipped model needs about 0.2M. Checked before each channel is allocated.
static const size_t kMaxKeyFloatsTotal = 2000000;

static bool Fail(std::string* error, const char* msg) {
    if (error) *error = msg;
    return false;
}

static bool FiniteN(const float* v, int n) {
    for (int i = 0; i < n; i++)
        if (!isfinite(v[i])) return false;
    return true;
}

// Normalises a quaternion in place; false when it is not finite or has (near) zero length.
static bool NormalizeQ(float* q) {
    if (!FiniteN(q, 4)) return false;
    float len = sqrtf(q[0] * q[0] + q[1] * q[1] + q[2] * q[2] + q[3] * q[3]);
    if (!(len > 1e-6f) || !isfinite(len)) return false;
    for (int k = 0; k < 4; k++) q[k] /= len;
    return true;
}

static int JointOf(const cgltf_skin* skin, const cgltf_node* n) {
    for (cgltf_size i = 0; i < skin->joints_count; i++)
        if (skin->joints[i] == n) return (int)i;
    return -1;
}

// Column-major 4x4 -> T, R (quaternion), S.
static void Decompose(const float* m, float* t, float* r, float* s) {
    t[0] = m[12]; t[1] = m[13]; t[2] = m[14];
    float sx = sqrtf(m[0] * m[0] + m[1] * m[1] + m[2] * m[2]);
    float sy = sqrtf(m[4] * m[4] + m[5] * m[5] + m[6] * m[6]);
    float sz = sqrtf(m[8] * m[8] + m[9] * m[9] + m[10] * m[10]);
    s[0] = sx; s[1] = sy; s[2] = sz;
    float ix = sx > 1e-12f ? 1.0f / sx : 0.0f, iy = sy > 1e-12f ? 1.0f / sy : 0.0f, iz = sz > 1e-12f ? 1.0f / sz : 0.0f;
    float r00 = m[0] * ix, r10 = m[1] * ix, r20 = m[2] * ix;
    float r01 = m[4] * iy, r11 = m[5] * iy, r21 = m[6] * iy;
    float r02 = m[8] * iz, r12 = m[9] * iz, r22 = m[10] * iz;
    float tr = r00 + r11 + r22, x, y, z, w;
    if (tr > 0.0f) {
        float k = sqrtf(tr + 1.0f) * 2.0f;
        w = 0.25f * k; x = (r21 - r12) / k; y = (r02 - r20) / k; z = (r10 - r01) / k;
    } else if (r00 > r11 && r00 > r22) {
        float k = sqrtf(1.0f + r00 - r11 - r22) * 2.0f;
        w = (r21 - r12) / k; x = 0.25f * k; y = (r01 + r10) / k; z = (r02 + r20) / k;
    } else if (r11 > r22) {
        float k = sqrtf(1.0f + r11 - r00 - r22) * 2.0f;
        w = (r02 - r20) / k; x = (r01 + r10) / k; y = 0.25f * k; z = (r12 + r21) / k;
    } else {
        float k = sqrtf(1.0f + r22 - r00 - r11) * 2.0f;
        w = (r10 - r01) / k; x = (r02 + r20) / k; y = (r12 + r21) / k; z = 0.25f * k;
    }
    float len = sqrtf(x * x + y * y + z * z + w * w);
    if (len < 1e-12f) { x = y = z = 0.0f; w = 1.0f; len = 1.0f; }
    r[0] = x / len; r[1] = y / len; r[2] = z / len; r[3] = w / len;
}

static bool HasName(const char* name, const char* want) { return name && strcmp(name, want) == 0; }

static bool LoadInto(const cgltf_data* d, FigureModel* m, std::string* error) {
    if (d->extensions_required_count > 0) return Fail(error, "model requires unsupported glTF extensions");
    for (cgltf_size i = 0; i < d->extensions_used_count; i++)
        if (HasName(d->extensions_used[i], "KHR_draco_mesh_compression") ||
            HasName(d->extensions_used[i], "EXT_meshopt_compression"))
            return Fail(error, "compressed models (Draco/meshopt) are not supported");
    if (d->meshes_count == 0) return Fail(error, "model has no mesh");

    const cgltf_mesh* mesh = &d->meshes[0];
    const cgltf_skin* skin = nullptr;
    for (cgltf_size i = 0; i < d->nodes_count && !skin; i++)
        if (d->nodes[i].mesh == mesh && d->nodes[i].skin) skin = d->nodes[i].skin;
    if (!skin) return Fail(error, "mesh has no skin");
    if (skin->joints_count == 0) return Fail(error, "skin has no joints");
    if (skin->joints_count > kMaxJoints) return Fail(error, "model has more than 128 joints");

    // Pre-pass: validate primitives and count triangles before allocating.
    size_t triangles = 0, prims = 0, vertexTotal = 0;
    for (cgltf_size p = 0; p < mesh->primitives_count; p++) {
        const cgltf_primitive& pr = mesh->primitives[p];
        if (pr.type != cgltf_primitive_type_triangles) continue;
        const cgltf_accessor *pos = nullptr, *jnt = nullptr, *wgt = nullptr;
        for (cgltf_size a = 0; a < pr.attributes_count; a++) {
            const cgltf_attribute& at = pr.attributes[a];
            if (at.index != 0) continue;
            if (at.type == cgltf_attribute_type_position) pos = at.data;
            else if (at.type == cgltf_attribute_type_joints) jnt = at.data;
            else if (at.type == cgltf_attribute_type_weights) wgt = at.data;
        }
        if (!pos) return Fail(error, "mesh has no positions");
        if (!jnt || !wgt) return Fail(error, "mesh has no JOINTS_0/WEIGHTS_0 skinning data");
        if (jnt->count != pos->count || wgt->count != pos->count) return Fail(error, "skinning data does not match the vertex count");
        if (pos->type != cgltf_type_vec3 || jnt->type != cgltf_type_vec4 || wgt->type != cgltf_type_vec4)
            return Fail(error, "unsupported vertex attribute layout");
        vertexTotal += pos->count;
        if (pos->count > kMaxVertices || vertexTotal > kMaxVertices) return Fail(error, "model has too many vertices");
        size_t n = pr.indices ? pr.indices->count : pos->count;
        triangles += n / 3;
        if (triangles > kMaxTriangles) return Fail(error, "model has more than 200,000 triangles");
        prims++;
    }
    if (prims == 0) return Fail(error, "mesh has no triangle primitives");

    // Vertices and indices.
    for (cgltf_size p = 0; p < mesh->primitives_count; p++) {
        const cgltf_primitive& pr = mesh->primitives[p];
        if (pr.type != cgltf_primitive_type_triangles) continue;
        const cgltf_accessor *pos = nullptr, *nrm = nullptr, *uv = nullptr, *jnt = nullptr, *wgt = nullptr, *wgt1 = nullptr;
        for (cgltf_size a = 0; a < pr.attributes_count; a++) {
            const cgltf_attribute& at = pr.attributes[a];
            if (at.type == cgltf_attribute_type_weights && at.index == 1) wgt1 = at.data;
            if (at.index != 0) continue;
            if (at.type == cgltf_attribute_type_position) pos = at.data;
            else if (at.type == cgltf_attribute_type_normal) nrm = at.data;
            else if (at.type == cgltf_attribute_type_texcoord) uv = at.data;
            else if (at.type == cgltf_attribute_type_joints) jnt = at.data;
            else if (at.type == cgltf_attribute_type_weights) wgt = at.data;
        }
        uint32_t base = (uint32_t)m->vertices.size();
        for (cgltf_size v = 0; v < pos->count; v++) {
            FigureVertex fv;
            memset(&fv, 0, sizeof(fv));
            if (!cgltf_accessor_read_float(pos, v, fv.pos, 3)) return Fail(error, "cannot read vertex positions");
            if (!FiniteN(fv.pos, 3)) return Fail(error, "model has non-finite vertex positions");
            if (nrm && nrm->type == cgltf_type_vec3 && nrm->count == pos->count) cgltf_accessor_read_float(nrm, v, fv.nrm, 3);
            if (!FiniteN(fv.nrm, 3)) { fv.nrm[0] = 0.0f; fv.nrm[1] = 1.0f; fv.nrm[2] = 0.0f; }
            if (uv && uv->type == cgltf_type_vec2 && uv->count == pos->count) cgltf_accessor_read_float(uv, v, fv.uv, 2);
            if (!FiniteN(fv.uv, 2)) fv.uv[0] = fv.uv[1] = 0.0f;
            cgltf_uint j[4] = { 0, 0, 0, 0 };
            if (!cgltf_accessor_read_uint(jnt, v, j, 4)) return Fail(error, "cannot read joint indices");
            if (!cgltf_accessor_read_float(wgt, v, fv.weight, 4)) return Fail(error, "cannot read joint weights");
            if (wgt1 && wgt1->type == cgltf_type_vec4 && v < wgt1->count) {
                float w1[4] = { 0, 0, 0, 0 };
                cgltf_accessor_read_float(wgt1, v, w1, 4);
                if (w1[0] > 0.0f || w1[1] > 0.0f || w1[2] > 0.0f || w1[3] > 0.0f)
                    return Fail(error, "model uses more than 4 joint influences per vertex");
            }
            float sum = 0.0f;
            for (int k = 0; k < 4; k++) {
                if (!(fv.weight[k] > 0.0f)) fv.weight[k] = 0.0f;   // also removes NaN
                sum += fv.weight[k];
            }
            if (sum > 1e-8f) {
                for (int k = 0; k < 4; k++) fv.weight[k] /= sum;
            } else {
                fv.weight[0] = 1.0f; fv.weight[1] = fv.weight[2] = fv.weight[3] = 0.0f;
                j[0] = 0;
            }
            for (int k = 0; k < 4; k++) {
                if (j[k] >= skin->joints_count) {
                    if (fv.weight[k] > 0.0f) return Fail(error, "joint index out of range");
                    j[k] = 0;
                }
                fv.joint[k] = (unsigned char)j[k];
            }
            m->vertices.push_back(fv);
        }
        size_t n = pr.indices ? pr.indices->count : pos->count;
        n -= n % 3;
        size_t firstIdx = m->indices.size();
        for (size_t i = 0; i < n; i++) {
            size_t idx = pr.indices ? cgltf_accessor_read_index(pr.indices, i) : i;
            if (idx >= pos->count) return Fail(error, "index out of range");
            m->indices.push_back(base + (uint32_t)idx);
        }
        if (!nrm) {   // no normals in the file: accumulate face normals
            for (size_t i = firstIdx; i + 2 < m->indices.size(); i += 3) {
                FigureVertex& a = m->vertices[m->indices[i]];
                FigureVertex& b = m->vertices[m->indices[i + 1]];
                FigureVertex& c = m->vertices[m->indices[i + 2]];
                float e1[3] = { b.pos[0] - a.pos[0], b.pos[1] - a.pos[1], b.pos[2] - a.pos[2] };
                float e2[3] = { c.pos[0] - a.pos[0], c.pos[1] - a.pos[1], c.pos[2] - a.pos[2] };
                float f[3] = { e1[1] * e2[2] - e1[2] * e2[1], e1[2] * e2[0] - e1[0] * e2[2], e1[0] * e2[1] - e1[1] * e2[0] };
                FigureVertex* vs[3] = { &a, &b, &c };
                for (int q = 0; q < 3; q++) for (int k = 0; k < 3; k++) vs[q]->nrm[k] += f[k];
            }
            for (size_t v = base; v < m->vertices.size(); v++) {
                float* n3 = m->vertices[v].nrm;
                float l = sqrtf(n3[0] * n3[0] + n3[1] * n3[1] + n3[2] * n3[2]);
                if (l > 1e-12f) { n3[0] /= l; n3[1] /= l; n3[2] /= l; } else { n3[0] = 0; n3[1] = 1; n3[2] = 0; }
            }
        }
    }

    if (m->vertices.empty()) return Fail(error, "mesh has no vertices");

    // Bounds from bind-pose positions.
    for (int k = 0; k < 3; k++) { m->boundsMin[k] = m->vertices[0].pos[k]; m->boundsMax[k] = m->vertices[0].pos[k]; }
    for (size_t v = 1; v < m->vertices.size(); v++)
        for (int k = 0; k < 3; k++) {
            if (m->vertices[v].pos[k] < m->boundsMin[k]) m->boundsMin[k] = m->vertices[v].pos[k];
            if (m->vertices[v].pos[k] > m->boundsMax[k]) m->boundsMax[k] = m->vertices[v].pos[k];
        }

    // Joints.
    m->joints.resize(skin->joints_count);
    for (cgltf_size i = 0; i < skin->joints_count; i++) {
        const cgltf_node* n = skin->joints[i];
        FigureJoint& j = m->joints[i];
        j.parent = n->parent ? JointOf(skin, n->parent) : -1;
        j.name = n->name ? n->name : "";
        for (int k = 0; k < 16; k++) j.rootParent[k] = (k % 5 == 0) ? 1.0f : 0.0f;
        if (n->parent && j.parent < 0)   // root joint under a non-joint node (e.g. "Armature")
            cgltf_node_transform_world(n->parent, j.rootParent);   // column-major
        if (!FiniteN(j.rootParent, 16)) return Fail(error, "model has a non-finite armature transform");
        for (int k = 0; k < 16; k++) j.inverseBind[k] = (k % 5 == 0) ? 1.0f : 0.0f;
        if (skin->inverse_bind_matrices && i < skin->inverse_bind_matrices->count)
            cgltf_accessor_read_float(skin->inverse_bind_matrices, i, j.inverseBind, 16);
        if (!FiniteN(j.inverseBind, 16)) return Fail(error, "model has non-finite inverse bind matrices");
        j.restT[0] = j.restT[1] = j.restT[2] = 0.0f;
        j.restR[0] = j.restR[1] = j.restR[2] = 0.0f; j.restR[3] = 1.0f;
        j.restS[0] = j.restS[1] = j.restS[2] = 1.0f;
        if (n->has_matrix) {
            if (!FiniteN(n->matrix, 16)) return Fail(error, "model has a non-finite joint transform");
            Decompose(n->matrix, j.restT, j.restR, j.restS);
        } else {
            if (n->has_translation) memcpy(j.restT, n->translation, sizeof(j.restT));
            if (n->has_rotation) memcpy(j.restR, n->rotation, sizeof(j.restR));
            if (n->has_scale) memcpy(j.restS, n->scale, sizeof(j.restS));
        }
        // 13.1: nothing non-finite may reach the pose; a zero-length rest rotation has no meaning either
        if (!FiniteN(j.restT, 3) || !FiniteN(j.restS, 3) || !NormalizeQ(j.restR))
            return Fail(error, "model has a non-finite joint transform");
    }

    // RigModel has one rootAncestors: every root joint must sit under the same non-joint ancestors.
    {
        const FigureJoint* first = nullptr;
        for (size_t i = 0; i < m->joints.size(); i++) {
            const FigureJoint& j = m->joints[i];
            if (j.parent >= 0) continue;
            if (!first) { first = &j; continue; }
            for (int k = 0; k < 16; k++)
                if (fabsf(j.rootParent[k] - first->rootParent[k]) > 1e-6f)
                    return Fail(error, "model has joints under more than one armature");
        }
    }

    // Animation clips: only channels that drive skin joints. A non-finite key time or value (or a zero-length
    // rotation key) rejects the whole file, like a non-finite rest transform: the file is corrupt.
    size_t keyFloats = 0;
    for (cgltf_size a = 0; a < d->animations_count; a++) {
        const cgltf_animation& an = d->animations[a];
        FigureClip clip;
        clip.name = an.name ? an.name : "";
        clip.duration = 0.0f;
        for (cgltf_size s = 0; s < an.samplers_count; s++) {
            const cgltf_accessor* in = an.samplers[s].input;
            if (!in || in->count == 0) continue;
            float t = 0.0f;
            if (cgltf_accessor_read_float(in, in->count - 1, &t, 1) && isfinite(t) && t > clip.duration) clip.duration = t;
            if (in->has_max && isfinite(in->max[0]) && in->max[0] > clip.duration) clip.duration = in->max[0];
        }
        for (cgltf_size c = 0; c < an.channels_count; c++) {
            const cgltf_animation_channel& ch = an.channels[c];
            if (!ch.target_node || !ch.sampler) continue;
            int joint = JointOf(skin, ch.target_node);
            if (joint < 0) continue;
            RigTrack tr;
            int comps;
            if (ch.target_path == cgltf_animation_path_type_translation) { tr.path = RigTrack::T; comps = 3; }
            else if (ch.target_path == cgltf_animation_path_type_rotation) { tr.path = RigTrack::R; comps = 4; }
            else if (ch.target_path == cgltf_animation_path_type_scale) { tr.path = RigTrack::S; comps = 3; }
            else continue;
            const cgltf_animation_sampler& sm = *ch.sampler;
            if (!sm.input || !sm.output || sm.input->count == 0) continue;
            bool cubic = sm.interpolation == cgltf_interpolation_type_cubic_spline;
            size_t keys = sm.input->count;
            if (keys > kMaxKeys) return Fail(error, "model has too many keyframes");
            if (sm.output->count < (cubic ? keys * 3 : keys)) continue;
            keyFloats += keys * (size_t)(1 + comps);
            if (keyFloats > kMaxKeyFloatsTotal) return Fail(error, "model has too many keyframes in total");
            tr.joint = joint;
            tr.step = sm.interpolation == cgltf_interpolation_type_step;
            tr.times.resize(keys);
            tr.values.resize(keys * comps);
            bool ok = true;
            for (size_t k = 0; k < keys && ok; k++) {
                ok = cgltf_accessor_read_float(sm.input, k, &tr.times[k], 1) != 0;
                size_t oi = cubic ? k * 3 + 1 : k;   // cubic: (in-tangent, value, out-tangent)
                ok = ok && cgltf_accessor_read_float(sm.output, oi, &tr.values[k * comps], comps) != 0;
                if (ok && (!isfinite(tr.times[k]) || !FiniteN(&tr.values[k * comps], comps) ||
                           (comps == 4 && !NormalizeQ(&tr.values[k * comps]))))
                    return Fail(error, "model has non-finite keyframes");
            }
            if (!ok) continue;
            clip.tracks.push_back(tr);
        }
        m->clips.push_back(clip);
    }
    return true;
}

bool LoadFigureGlb(const void* data, size_t size, FigureModel* out, std::string* error) {
    if (error) error->clear();
    if (!out) return Fail(error, "no output model");
    *out = FigureModel();
    memset(out->boundsMin, 0, sizeof(out->boundsMin));
    memset(out->boundsMax, 0, sizeof(out->boundsMax));
    if (!data || size < 12) return Fail(error, "model file is empty or too short");

    cgltf_options opt;
    memset(&opt, 0, sizeof(opt));
    cgltf_data* d = nullptr;
    if (cgltf_parse(&opt, data, size, &d) != cgltf_result_success || !d) {
        if (d) cgltf_free(d);
        return Fail(error, "not a valid glTF/GLB file");
    }
    bool ok = false;
    // SURI: gltf_path is nullptr on purpose: a buffer that references an external file (a uri
    // without data:) then fails to load, so a model can never make us read other files.
    // Covered by the test "LoadFigureGlb rejects buffers that reference files".
    try {
        if (cgltf_load_buffers(&opt, d, nullptr) != cgltf_result_success)
            Fail(error, "model buffers are missing or truncated");
        else if (cgltf_validate(d) != cgltf_result_success)
            Fail(error, "model data is invalid");
        else
            ok = LoadInto(d, out, error);
    } catch (const std::bad_alloc&) {
        ok = false;
        Fail(error, "model is too large");
    } catch (const std::exception&) {
        ok = false;
        Fail(error, "internal error while loading the model");
    } catch (...) {
        ok = false;
        Fail(error, "internal error while loading the model");
    }
    cgltf_free(d);
    if (!ok) {
        *out = FigureModel();
        memset(out->boundsMin, 0, sizeof(out->boundsMin));
        memset(out->boundsMax, 0, sizeof(out->boundsMax));
        if (error && error->empty()) *error = "model could not be loaded";
    }
    return ok;
}


bool LoadFigureFile(const std::wstring& path, FigureModel* out, std::string* error) {
    if (error) error->clear();
    if (!out) return Fail(error, "no output model");
    *out = FigureModel();
    memset(out->boundsMin, 0, sizeof(out->boundsMin));
    memset(out->boundsMax, 0, sizeof(out->boundsMax));
    try {
        // Modified for NullPlayer: _wfopen -> fopen on the UTF-8 path
        FILE* f = fopen(std::filesystem::path(path).c_str(), "rb");
        if (!f) return Fail(error, "cannot open the model file");
        static const long kMaxFile = 64L * 1024 * 1024;
        std::vector<unsigned char> bytes;
        bool ok = fseek(f, 0, SEEK_END) == 0;
        long len = ok ? ftell(f) : -1;
        ok = ok && len >= 0 && fseek(f, 0, SEEK_SET) == 0;
        if (!ok) { fclose(f); return Fail(error, "cannot read the model file"); }
        if (len > kMaxFile) { fclose(f); return Fail(error, "model file is larger than 64 MB"); }
        bytes.resize((size_t)len);
        size_t got = len > 0 ? fread(bytes.data(), 1, (size_t)len, f) : 0;
        fclose(f);
        if (got != (size_t)len) return Fail(error, "cannot read the model file");
        return LoadFigureGlb(bytes.data(), bytes.size(), out, error);
    } catch (...) {
        *out = FigureModel();
        return Fail(error, "model is too large");
    }
}

int FindClip(const FigureModel& m, const char* name) {
    if (!name) return -1;
    for (size_t i = 0; i < m.clips.size(); i++)
        if (m.clips[i].name == name) return (int)i;
    return -1;
}

void MakeRigModel(const FigureModel& m, RigModel* out) {
    if (!out) return;
    *out = RigModel();
    out->rootAncestors = Mat4Identity();
    out->height = m.boundsMax[1] - m.boundsMin[1];
    if (!isfinite(out->height) || !(out->height > 0.0f)) out->height = 1.0f;   // flat or bad bounds: 1 unit (13.1)
    out->joints.reserve(m.joints.size());
    bool haveRoot = false;
    for (size_t i = 0; i < m.joints.size(); i++) {
        const FigureJoint& j = m.joints[i];
        RigJoint r;
        r.name = j.name;
        r.parent = j.parent;
        r.restT = Vec3{ j.restT[0], j.restT[1], j.restT[2] };
        r.restR = Quat{ j.restR[0], j.restR[1], j.restR[2], j.restR[3] };
        r.restS = Vec3{ j.restS[0], j.restS[1], j.restS[2] };
        out->joints.push_back(r);
        if (j.parent < 0 && !haveRoot) {
            haveRoot = true;
            memcpy(out->rootAncestors.m, j.rootParent, sizeof(out->rootAncestors.m));
        }
    }
    for (size_t c = 0; c < m.clips.size(); c++) {
        RigClip rc;
        rc.name = m.clips[c].name;
        rc.duration = m.clips[c].duration;
        rc.tracks = m.clips[c].tracks;
        for (size_t t = 0; t < rc.tracks.size(); t++) rc.animatedJoints.push_back(rc.tracks[t].joint);
        std::sort(rc.animatedJoints.begin(), rc.animatedJoints.end());
        rc.animatedJoints.erase(std::unique(rc.animatedJoints.begin(), rc.animatedJoints.end()), rc.animatedJoints.end());
        out->clips.push_back(rc);
    }
}

bool SkinMesh(const FigureModel& m, const RigModel& rig, const std::vector<int>& order, const Pose& pose,
              std::vector<Mat4>* globals, std::vector<float>* pos, std::vector<float>* nrm)
{
    const size_t nj = m.joints.size(), nv = m.vertices.size();
    if (!globals || !pos || !nrm) return false;
    if (rig.joints.size() != nj || pose.local.size() < nj || order.size() != nj) return false;
    if (globals->size() < nj || pos->size() != nv * 3 || nrm->size() != nv * 3) return false;

    // G_j (root ancestors included), then in place the skin matrix G_j * inverseBind_j
    ComputeGlobals(rig, order, pose, globals);
    Mat4* skin = globals->data();
    for (size_t j = 0; j < nj; j++) {
        Mat4 ib;
        memcpy(ib.m, m.joints[j].inverseBind, sizeof(ib.m));
        skin[j] = Mat4Mul(skin[j], ib);
    }

    float* po = pos->data();
    float* no = nrm->data();
    for (size_t v = 0; v < nv; v++) {
        const FigureVertex& fv = m.vertices[v];
        float p[3] = { 0, 0, 0 }, n[3] = { 0, 0, 0 };
        for (int k = 0; k < 4; k++) {
            const float w = fv.weight[k];
            if (!(w > 0.0f) || fv.joint[k] >= nj) continue;
            const float* M = skin[fv.joint[k]].m;
            for (int r = 0; r < 3; r++) {
                p[r] += w * (M[r] * fv.pos[0] + M[4 + r] * fv.pos[1] + M[8 + r] * fv.pos[2] + M[12 + r]);
                n[r] += w * (M[r] * fv.nrm[0] + M[4 + r] * fv.nrm[1] + M[8 + r] * fv.nrm[2]);   // upper 3x3 only
            }
        }
        const float l = sqrtf(n[0] * n[0] + n[1] * n[1] + n[2] * n[2]);
        if (l > 1e-12f && isfinite(l)) { n[0] /= l; n[1] /= l; n[2] /= l; } else { n[0] = 0; n[1] = 1; n[2] = 0; }
        memcpy(po + v * 3, p, sizeof(p));
        memcpy(no + v * 3, n, sizeof(n));
    }
    return true;
}

} // namespace dance
