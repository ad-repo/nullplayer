// NullPlayer: makes a dancer character (skills/dancer) from someone's own model. An FBX is read with
// ufbx (ufbx/, MIT) and written as the GLB SURI's loader reads (figure_model.cpp: one skinned mesh); a
// GLB with one mesh is copied. Either way a descriptor (<name>.dance.json) is written when the rig is
// one this knows - 3ds Max Biped (Microsoft Rocketbox) or Mixamo - so the dance binds its joints.
//
// The FBX steps, in order:
//   1. load in glTF's space (right-handed, Y up, metres), every skinned mesh at its bind pose
//   2. one vertex per distinct (position, normal, UV, material); up to 4 weights each
//   3. every material's base-color image into one atlas (a grid of cells) and each UV into its cell;
//      alpha kept only for cut-out cards (hair, eyelashes), which the overlay discards below 0.5
//   4. turned about Y so the character faces +Z (its left hip towards +X), the way SURI's figure stands
//   5. the descriptor: the canonical joints, and neutral offsets that bring the arms down from the
//      import pose (T or A) by measuring it

#include "DancerCore.h"

#include "ufbx/ufbx.h"

#include <cgltf/cgltf.h>
#include <nlohmann/json.hpp>

#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <ImageIO/ImageIO.h>

#include <algorithm>
#include <cmath>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <functional>
#include <map>
#include <string>
#include <unordered_map>
#include <vector>

namespace {

using json = nlohmann::json;
namespace fs = std::filesystem;

struct Vec3 { double x, y, z; };

void Copy(const std::string& s, char* out, size_t size) {
    if (!out || size == 0) return;
    std::strncpy(out, s.c_str(), size - 1);
    out[size - 1] = 0;
}

std::string Str(ufbx_string s) { return std::string(s.data, s.length); }

std::string Lower(std::string s) {
    for (auto& c : s) c = (char)std::tolower((unsigned char)c);
    return s;
}

// A material whose alpha cuts (hair cards, eyelashes); any other alpha is ignored.
bool IsCutOut(const std::string& names) {
    const std::string l = Lower(names);
    for (const char* k : {"opacity", "alpha", "hair", "lash", "transp"})
        if (l.find(k) != std::string::npos) return true;
    return false;
}

bool EndsWith(const std::string& s, const std::string& tail) {
    return s.size() >= tail.size() && s.compare(s.size() - tail.size(), tail.size(), tail) == 0;
}

// ---- the rig ----------------------------------------------------------------------------------------

struct Rig {
    std::map<std::string, std::string> joints;   // canonical -> bone name
    bool biped = false;
};

// Canonical joint -> bone suffixes after the rig's prefix ("Bip01 ", "mixamorig:"), first match wins.
// Biped leaves Neck out: mapped, it tipped Rocketbox's head back on every motion.
const std::vector<std::pair<const char*, const char*>> kBiped = {
    {"Hips", "Pelvis"}, {"Spine", "Spine"}, {"Chest", "Spine2|Spine1"}, {"Head", "Head"},
    {"LeftShoulder", "L Clavicle"}, {"LeftUpperArm", "L UpperArm"}, {"LeftLowerArm", "L Forearm"}, {"LeftHand", "L Hand"},
    {"RightShoulder", "R Clavicle"}, {"RightUpperArm", "R UpperArm"}, {"RightLowerArm", "R Forearm"}, {"RightHand", "R Hand"},
    {"LeftUpperLeg", "L Thigh"}, {"LeftLowerLeg", "L Calf"}, {"LeftFoot", "L Foot"},
    {"RightUpperLeg", "R Thigh"}, {"RightLowerLeg", "R Calf"}, {"RightFoot", "R Foot"},
};
const std::vector<std::pair<const char*, const char*>> kMixamo = {
    {"Hips", "Hips"}, {"Spine", "Spine"}, {"Chest", "Spine2|Spine1"}, {"Neck", "Neck"}, {"Head", "Head"},
    {"LeftShoulder", "LeftShoulder"}, {"LeftUpperArm", "LeftArm"}, {"LeftLowerArm", "LeftForeArm"}, {"LeftHand", "LeftHand"},
    {"RightShoulder", "RightShoulder"}, {"RightUpperArm", "RightArm"}, {"RightLowerArm", "RightForeArm"}, {"RightHand", "RightHand"},
    {"LeftUpperLeg", "LeftUpLeg"}, {"LeftLowerLeg", "LeftLeg"}, {"LeftFoot", "LeftFoot"},
    {"RightUpperLeg", "RightUpLeg"}, {"RightLowerLeg", "RightLeg"}, {"RightFoot", "RightFoot"},
};

Rig MapRig(const std::vector<std::string>& names) {
    auto has = [&](const std::string& n) { return std::find(names.begin(), names.end(), n) != names.end(); };
    auto fill = [&](const std::string& prefix, const std::vector<std::pair<const char*, const char*>>& table) {
        std::map<std::string, std::string> out;
        for (const auto& [canonical, suffixes] : table) {
            std::string all = suffixes;
            for (size_t start = 0; start <= all.size();) {
                const size_t bar = std::min(all.find('|', start), all.size());
                const std::string bone = prefix + all.substr(start, bar - start);
                if (has(bone)) { out[canonical] = bone; break; }
                start = bar + 1;
            }
        }
        return out;
    };
    Rig rig;
    for (const auto& n : names) {
        if (EndsWith(n, "Pelvis") && has(n.substr(0, n.size() - 6) + "L Thigh")) {
            rig.joints = fill(n.substr(0, n.size() - 6), kBiped);
            rig.biped = true;
            return rig;
        }
        if (EndsWith(n, "Hips") && has(n.substr(0, n.size() - 4) + "LeftUpLeg")) {
            rig.joints = fill(n.substr(0, n.size() - 4), kMixamo);
            return rig;
        }
    }
    return rig;
}

// The yaw (about +Y) that turns the character to face +Z: its left hip (or shoulder) towards +X.
double FacingYaw(const Rig& rig, const std::map<std::string, Vec3>& pos) {
    for (const char* side : {"UpperLeg", "UpperArm"}) {
        auto l = rig.joints.find(std::string("Left") + side), r = rig.joints.find(std::string("Right") + side);
        if (l == rig.joints.end() || r == rig.joints.end() || !pos.count(l->second) || !pos.count(r->second)) continue;
        const Vec3 a = pos.at(l->second), b = pos.at(r->second);
        return std::atan2(a.z - b.z, a.x - b.x);
    }
    return 0.0;
}

// The descriptor SURI reads beside the model (dance/bind.cpp): the joints, and neutral offsets that
// lower each upper arm from its import angle to 12 degrees off the body (the Minion's T-pose takes 75,
// Rocketbox's A-pose 40, both fitted by eye first). Positions are with the character facing +Z.
json Descriptor(const Rig& rig, const std::string& id, const std::map<std::string, Vec3>& pos) {
    json joints = json::object();
    for (const auto& [canonical, bone] : rig.joints) joints[canonical] = {{"bone", bone}};
    json offsets = json::object();
    for (const char* side : {"Left", "Right"}) {
        auto upper = rig.joints.find(std::string(side) + "UpperArm"), lower = rig.joints.find(std::string(side) + "LowerArm");
        if (upper == rig.joints.end() || lower == rig.joints.end() || !pos.count(upper->second) || !pos.count(lower->second)) continue;
        const Vec3 a = pos.at(upper->second), b = pos.at(lower->second);
        const double fromDown = std::atan2(std::fabs(b.x - a.x), a.y - b.y) * 180.0 / M_PI;   // 0 down, 90 level
        const double lower_ = std::max(0.0, std::round(fromDown - 12.0));
        offsets[std::string(side) + "UpperArm"] = {0, 0, side[0] == 'L' ? -lower_ : lower_};
    }
    if (rig.biped) offsets["Head"] = {15, 0, 0};   // Biped's head bone rests tipped back (Rocketbox, by eye)
    return {{"schemaVersion", "3.1.0"}, {"id", id}, {"joints", joints},
            {"neutral", {{"offsets", offsets}}}, {"fallback", {"core.sway", "core.head-nod"}}};
}

bool WriteFile(const fs::path& path, const void* data, size_t size) {
    std::ofstream f(path, std::ios::binary);
    f.write((const char*)data, (std::streamsize)size);
    return (bool)f;
}

// ---- images -----------------------------------------------------------------------------------------

CGImageRef LoadImage(const ufbx_texture* t, const fs::path& dir) {
    CGImageSourceRef src = nullptr;
    if (t->content.size > 0) {
        CFDataRef d = CFDataCreate(nullptr, (const UInt8*)t->content.data, (CFIndex)t->content.size);
        src = CGImageSourceCreateWithData(d, nullptr);
        CFRelease(d);
    } else {
        std::string rel = Str(t->relative_filename), abs = Str(t->filename);
        std::replace(rel.begin(), rel.end(), '\\', '/');
        std::replace(abs.begin(), abs.end(), '\\', '/');
        const std::string base = fs::path(abs.empty() ? rel : abs).filename().string();
        for (const fs::path& p : {fs::path(abs), dir / rel, dir / "Textures" / base, dir / base}) {
            std::error_code ec;
            if (p.empty() || !fs::is_regular_file(p, ec)) continue;
            const std::string s = p.string();
            CFURLRef url = CFURLCreateFromFileSystemRepresentation(nullptr, (const UInt8*)s.c_str(), (CFIndex)s.size(), false);
            src = CGImageSourceCreateWithURL(url, nullptr);
            CFRelease(url);
            if (src) break;
        }
    }
    if (!src) return nullptr;
    CGImageRef image = CGImageSourceCreateImageAtIndex(src, 0, nullptr);
    CFRelease(src);
    return image;
}

// One atlas cell: the image scaled to cell x cell, RGBA8 premultiplied, top row first (glTF's V).
void DrawCell(CGImageRef image, int cell, bool keepAlpha, uint8_t* out, size_t rowBytes) {
    std::vector<uint8_t> px((size_t)cell * cell * 4, 0);
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(px.data(), cell, cell, 8, (size_t)cell * 4, cs, kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(cs);
    if (!ctx) return;
    CGContextSetInterpolationQuality(ctx, kCGInterpolationHigh);
    CGContextSetBlendMode(ctx, kCGBlendModeCopy);
    CGContextDrawImage(ctx, CGRectMake(0, 0, cell, cell), image);
    CGContextRelease(ctx);
    for (int y = 0; y < cell; y++)
        for (int x = 0; x < cell; x++) {
            uint8_t* s = &px[((size_t)y * cell + x) * 4];
            if (!keepAlpha && s[3] < 255) {   // an alpha the material does not cut with: undo it
                for (int k = 0; k < 3; k++) s[k] = s[3] ? (uint8_t)std::min(255, s[k] * 255 / s[3]) : 0;
                s[3] = 255;
            }
            std::memcpy(out + (size_t)y * rowBytes + (size_t)x * 4, s, 4);
        }
}

std::vector<uint8_t> EncodePng(std::vector<uint8_t>& rgba, int size) {
    std::vector<uint8_t> out;
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(rgba.data(), size, size, 8, (size_t)size * 4, cs, kCGImageAlphaPremultipliedLast);
    CGImageRef img = ctx ? CGBitmapContextCreateImage(ctx) : nullptr;
    CFMutableDataRef data = CFDataCreateMutable(nullptr, 0);
    CGImageDestinationRef dst = img ? CGImageDestinationCreateWithData(data, CFSTR("public.png"), 1, nullptr) : nullptr;
    if (dst) {
        CGImageDestinationAddImage(dst, img, nullptr);
        if (CGImageDestinationFinalize(dst)) out.assign(CFDataGetBytePtr(data), CFDataGetBytePtr(data) + CFDataGetLength(data));
        CFRelease(dst);
    }
    CFRelease(data);
    if (img) CGImageRelease(img);
    if (ctx) CGContextRelease(ctx);
    CGColorSpaceRelease(cs);
    return out;
}

// ---- the GLB ----------------------------------------------------------------------------------------

struct Bin {
    std::vector<uint8_t> data;
    json views = json::array(), accessors = json::array();
    int View(const void* p, size_t n) {
        while (data.size() % 4) data.push_back(0);
        views.push_back({{"buffer", 0}, {"byteOffset", data.size()}, {"byteLength", n}});
        data.insert(data.end(), (const uint8_t*)p, (const uint8_t*)p + n);
        return (int)views.size() - 1;
    }
    template <typename T>
    int Accessor(const std::vector<T>& v, int components, int componentType, const char* type, json extra = json::object()) {
        json a = {{"bufferView", View(v.data(), v.size() * sizeof(T))}, {"componentType", componentType},
                  {"count", v.size() / components}, {"type", type}};
        a.update(extra);
        accessors.push_back(a);
        return (int)accessors.size() - 1;
    }
};

bool WriteGlb(const fs::path& path, const json& doc, const std::vector<uint8_t>& bin) {
    std::string js = doc.dump();
    while (js.size() % 4) js.push_back(' ');
    std::vector<uint8_t> b = bin;
    while (b.size() % 4) b.push_back(0);
    std::vector<uint8_t> out;
    auto u32 = [&](uint32_t v) { for (int k = 0; k < 4; k++) out.push_back((uint8_t)(v >> (8 * k))); };
    u32(0x46546C67); u32(2); u32((uint32_t)(12 + 8 + js.size() + 8 + b.size()));
    u32((uint32_t)js.size()); u32(0x4E4F534A);
    out.insert(out.end(), js.begin(), js.end());
    u32((uint32_t)b.size()); u32(0x004E4942);
    out.insert(out.end(), b.begin(), b.end());
    return WriteFile(path, out.data(), out.size());
}

ufbx_matrix YawMatrix(double yaw) {
    ufbx_matrix m = {};
    const double c = std::cos(yaw), s = std::sin(yaw);
    // x' = x cos + z sin, z' = -x sin + z cos: turns a direction at angle `yaw` from +X (towards +Z) onto +X
    m.m00 = c; m.m02 = s; m.m11 = 1; m.m20 = -s; m.m22 = c;
    return m;
}

// ---- FBX --------------------------------------------------------------------------------------------

struct Corner {
    const void* mesh; uint32_t vertex, cell; float n[3], uv[2];
    bool operator==(const Corner& o) const { return std::memcmp(this, &o, sizeof(Corner)) == 0; }
};
struct CornerHash {
    size_t operator()(const Corner& c) const {
        size_t h = 1469598103934665603ull;
        const uint8_t* p = (const uint8_t*)&c;
        for (size_t i = 0; i < sizeof(Corner); i++) h = (h ^ p[i]) * 1099511628211ull;
        return h;
    }
};

int ConvertFbx(const fs::path& input, const fs::path& outDir, const std::string& name, int atlasSize, std::string* why) {
    ufbx_load_opts opts = {};
    opts.target_axes = ufbx_axes_right_handed_y_up;
    opts.target_unit_meters = 1.0;
    opts.space_conversion = UFBX_SPACE_CONVERSION_MODIFY_GEOMETRY;
    opts.generate_missing_normals = true;
    opts.ignore_animation = true;
    ufbx_error error;
    ufbx_scene* scene = ufbx_load_file(input.string().c_str(), &opts, &error);
    if (!scene) { *why = "the FBX could not be read: " + Str(error.description); return 0; }
    struct Free { ufbx_scene* s; ~Free() { ufbx_free_scene(s); } } freeScene{scene};

    // Joints: every bone a skin binds to, and their ancestors; each with its bind-pose world matrix.
    std::vector<const ufbx_node*> joints;
    std::map<const ufbx_node*, int> jointOf;
    std::map<const ufbx_node*, ufbx_matrix> bindWorld;
    std::function<int(const ufbx_node*)> addJoint = [&](const ufbx_node* n) -> int {
        if (!n || n->is_root) return -1;
        auto it = jointOf.find(n);
        if (it != jointOf.end()) return it->second;
        addJoint(n->parent);
        jointOf[n] = (int)joints.size();
        joints.push_back(n);
        return jointOf[n];
    };
    for (const ufbx_skin_deformer* skin : scene->skin_deformers)
        for (const ufbx_skin_cluster* c : skin->clusters)
            if (c->bone_node) { addJoint(c->bone_node); bindWorld[c->bone_node] = c->bind_to_world; }
    if (joints.empty()) { *why = "the model has no skin: it needs a skeleton to dance"; return 0; }
    for (const ufbx_node* n : joints)
        if (!bindWorld.count(n)) bindWorld[n] = n->node_to_world;

    // Geometry: every skinned mesh at its bind pose, in world space.
    std::vector<float> pos, nrm, uv;
    std::vector<uint32_t> cellOf;   // per vertex, for the UV remap once the grid is known
    std::vector<uint16_t> jnt;
    std::vector<float> wgt;
    std::vector<uint32_t> indices;
    std::vector<const ufbx_material*> materials;
    std::unordered_map<Corner, uint32_t, CornerHash> corners;
    for (const ufbx_mesh* mesh : scene->meshes) {
        if (mesh->skin_deformers.count == 0 || mesh->skin_deformers.data[0]->clusters.count == 0) continue;
        const ufbx_skin_deformer* skin = mesh->skin_deformers.data[0];
        const ufbx_skin_cluster* first = skin->clusters.data[0];
        const ufbx_matrix toWorld = ufbx_matrix_mul(&first->bind_to_world, &first->geometry_to_bone);
        std::vector<uint32_t> tri(mesh->max_face_triangles * 3);
        for (size_t f = 0; f < mesh->num_faces; f++) {
            const uint32_t mi = mesh->face_material.count ? mesh->face_material.data[f] : 0;
            const ufbx_material* mat = mi < mesh->materials.count ? mesh->materials.data[mi] : nullptr;
            auto found = std::find(materials.begin(), materials.end(), mat);
            const uint32_t cell = (uint32_t)(found - materials.begin());
            if (found == materials.end()) materials.push_back(mat);
            const uint32_t n = ufbx_triangulate_face(tri.data(), tri.size(), mesh, mesh->faces.data[f]);
            for (uint32_t k = 0; k < n * 3; k++) {
                const uint32_t ix = tri[k];
                Corner key = {};
                key.mesh = mesh; key.vertex = mesh->vertex_indices.data[ix]; key.cell = cell;
                const ufbx_vec3 n0 = mesh->vertex_normal.exists ? ufbx_get_vertex_vec3(&mesh->vertex_normal, ix) : ufbx_vec3{0, 1, 0};
                const ufbx_vec2 t0 = mesh->vertex_uv.exists ? ufbx_get_vertex_vec2(&mesh->vertex_uv, ix) : ufbx_vec2{0, 0};
                key.n[0] = (float)n0.x; key.n[1] = (float)n0.y; key.n[2] = (float)n0.z;
                key.uv[0] = (float)t0.x; key.uv[1] = (float)t0.y;
                auto [it, fresh] = corners.emplace(key, (uint32_t)(pos.size() / 3));
                indices.push_back(it->second);
                if (!fresh) continue;
                const ufbx_vec3 p = ufbx_transform_position(&toWorld, ufbx_get_vertex_vec3(&mesh->vertex_position, ix));
                ufbx_vec3 q = ufbx_transform_direction(&toWorld, n0);
                const double len = std::sqrt(q.x * q.x + q.y * q.y + q.z * q.z);
                if (len > 0) { q.x /= len; q.y /= len; q.z /= len; }
                pos.insert(pos.end(), {(float)p.x, (float)p.y, (float)p.z});
                nrm.insert(nrm.end(), {(float)q.x, (float)q.y, (float)q.z});
                uv.insert(uv.end(), {std::clamp(key.uv[0], 0.f, 1.f), 1.f - std::clamp(key.uv[1], 0.f, 1.f)});
                cellOf.push_back(cell);
                // the four heaviest weights, normalised
                std::vector<std::pair<float, uint16_t>> w;
                const ufbx_skin_vertex sv = skin->vertices.data[key.vertex];
                for (uint32_t i = 0; i < sv.num_weights; i++) {
                    const ufbx_skin_weight sw = skin->weights.data[sv.weight_begin + i];
                    const ufbx_node* bone = skin->clusters.data[sw.cluster_index]->bone_node;
                    if (bone && jointOf.count(bone)) w.push_back({(float)sw.weight, (uint16_t)jointOf[bone]});
                }
                std::sort(w.begin(), w.end(), [](auto& a, auto& b) { return a.first > b.first; });
                w.resize(4, {0.f, 0});
                const float sum = w[0].first + w[1].first + w[2].first + w[3].first;
                for (int i = 0; i < 4; i++) {
                    jnt.push_back(w[i].second);
                    wgt.push_back(sum > 0 ? w[i].first / sum : (i == 0 ? 1.f : 0.f));
                }
            }
        }
    }
    if (indices.empty()) { *why = "the model has no skinned mesh"; return 0; }

    // Rig, facing and the joints' positions with the character turned to face +Z.
    std::vector<std::string> names;
    for (const ufbx_node* n : joints) names.push_back(Str(n->name));
    const Rig rig = MapRig(names);
    std::map<std::string, Vec3> rest;
    for (const ufbx_node* n : joints) {
        const ufbx_matrix& m = bindWorld[n];
        rest[Str(n->name)] = {m.m03, m.m13, m.m23};
    }
    const ufbx_matrix yaw = YawMatrix(FacingYaw(rig, rest));
    for (size_t i = 0; i < pos.size(); i += 3) {
        const ufbx_vec3 p = ufbx_transform_position(&yaw, {pos[i], pos[i + 1], pos[i + 2]});
        const ufbx_vec3 q = ufbx_transform_direction(&yaw, {nrm[i], nrm[i + 1], nrm[i + 2]});
        pos[i] = (float)p.x; pos[i + 1] = (float)p.y; pos[i + 2] = (float)p.z;
        nrm[i] = (float)q.x; nrm[i + 1] = (float)q.y; nrm[i + 2] = (float)q.z;
    }
    for (auto& [node, m] : bindWorld) m = ufbx_matrix_mul(&yaw, &m);
    for (const ufbx_node* n : joints) {
        const ufbx_matrix& m = bindWorld[n];
        rest[Str(n->name)] = {m.m03, m.m13, m.m23};
    }

    // Atlas.
    int grid = 1;
    while ((size_t)(grid * grid) < materials.size()) grid++;
    const int cell = atlasSize / grid;
    std::vector<uint8_t> atlas((size_t)atlasSize * atlasSize * 4, 255);
    const fs::path dir = input.parent_path();
    for (size_t i = 0; i < materials.size(); i++) {
        const ufbx_material* m = materials[i];
        uint8_t* origin = atlas.data() + ((size_t)(i / grid) * cell * atlasSize + (i % grid) * cell) * 4;
        const ufbx_texture* tex = m ? (m->pbr.base_color.texture ? m->pbr.base_color.texture : m->fbx.diffuse_color.texture) : nullptr;
        CGImageRef image = tex ? LoadImage(tex, dir) : nullptr;
        if (image) {
            DrawCell(image, cell, IsCutOut(Str(m->name) + " " + Str(tex->filename)), origin, (size_t)atlasSize * 4);
            CGImageRelease(image);
        } else {   // no image: the material's color (white without one)
            const ufbx_vec4 c = m ? m->pbr.base_color.value_vec4 : ufbx_vec4{1, 1, 1, 1};
            for (int y = 0; y < cell; y++)
                for (int x = 0; x < cell; x++) {
                    uint8_t* p = origin + ((size_t)y * atlasSize + x) * 4;
                    p[0] = (uint8_t)std::clamp(c.x * 255.0, 0.0, 255.0); p[1] = (uint8_t)std::clamp(c.y * 255.0, 0.0, 255.0);
                    p[2] = (uint8_t)std::clamp(c.z * 255.0, 0.0, 255.0); p[3] = 255;
                }
        }
    }
    for (size_t v = 0; v < cellOf.size(); v++) {
        const uint32_t c = cellOf[v];
        uv[v * 2] = (uv[v * 2] + (float)(c % grid)) / (float)grid;
        uv[v * 2 + 1] = (uv[v * 2 + 1] + (float)(c / grid)) / (float)grid;
    }
    const std::vector<uint8_t> png = EncodePng(atlas, atlasSize);
    if (png.empty()) { *why = "the texture atlas could not be encoded"; return 0; }

    // The GLB: the joints as nodes (bind pose), one mesh node, one skin.
    Bin bin;
    std::vector<float> lo = {1e30f, 1e30f, 1e30f}, hi = {-1e30f, -1e30f, -1e30f};
    for (size_t i = 0; i < pos.size(); i++) { lo[i % 3] = std::min(lo[i % 3], pos[i]); hi[i % 3] = std::max(hi[i % 3], pos[i]); }
    json attributes = {
        {"POSITION", bin.Accessor(pos, 3, 5126, "VEC3", {{"min", lo}, {"max", hi}})},
        {"NORMAL", bin.Accessor(nrm, 3, 5126, "VEC3")},
        {"TEXCOORD_0", bin.Accessor(uv, 2, 5126, "VEC2")},
        {"JOINTS_0", bin.Accessor(jnt, 4, 5123, "VEC4")},
        {"WEIGHTS_0", bin.Accessor(wgt, 4, 5126, "VEC4")},
    };
    const int indexAccessor = bin.Accessor(indices, 1, 5125, "SCALAR");
    std::vector<float> ibm;
    json nodes = json::array(), roots = json::array();
    for (size_t j = 0; j < joints.size(); j++) {
        const ufbx_node* n = joints[j];
        const ufbx_matrix world = bindWorld[n];
        const ufbx_matrix inv = ufbx_matrix_invert(&world);
        for (int c = 0; c < 4; c++) ibm.insert(ibm.end(), {(float)inv.cols[c].x, (float)inv.cols[c].y, (float)inv.cols[c].z, c == 3 ? 1.f : 0.f});
        const bool hasParent = n->parent && jointOf.count(n->parent);
        ufbx_matrix local = world;
        if (hasParent) {
            const ufbx_matrix parentInv = ufbx_matrix_invert(&bindWorld[n->parent]);
            local = ufbx_matrix_mul(&parentInv, &world);
        }
        const ufbx_transform t = ufbx_matrix_to_transform(&local);
        json node = {{"name", Str(n->name)},
                     {"translation", {t.translation.x, t.translation.y, t.translation.z}},
                     {"rotation", {t.rotation.x, t.rotation.y, t.rotation.z, t.rotation.w}},
                     {"scale", {t.scale.x, t.scale.y, t.scale.z}}};
        json children = json::array();
        for (const ufbx_node* c : n->children)
            if (jointOf.count(c)) children.push_back(jointOf[c]);
        if (!children.empty()) node["children"] = children;
        nodes.push_back(node);
        if (!hasParent) roots.push_back((int)j);
    }
    const int ibmAccessor = bin.Accessor(ibm, 16, 5126, "MAT4");
    nodes.push_back({{"name", name}, {"mesh", 0}, {"skin", 0}});
    roots.push_back((int)joints.size());
    const int imageView = bin.View(png.data(), png.size());
    json jointList = json::array();
    for (size_t j = 0; j < joints.size(); j++) jointList.push_back((int)j);
    json doc = {
        {"asset", {{"version", "2.0"}, {"generator", "NullPlayer dancer converter (ufbx)"}}},
        {"scene", 0}, {"scenes", {{{"nodes", roots}}}}, {"nodes", nodes},
        {"meshes", {{{"name", name}, {"primitives", {{{"attributes", attributes}, {"indices", indexAccessor}, {"material", 0}}}}}}},
        {"skins", {{{"joints", jointList}, {"inverseBindMatrices", ibmAccessor}}}},
        {"materials", {{{"name", "atlas"}, {"alphaMode", "MASK"},
                        {"pbrMetallicRoughness", {{"baseColorTexture", {{"index", 0}}}, {"metallicFactor", 0}, {"roughnessFactor", 1}}}}}},
        {"textures", {{{"source", 0}}}},
        {"images", {{{"bufferView", imageView}, {"mimeType", "image/png"}}}},
        {"accessors", bin.accessors}, {"bufferViews", bin.views},
        {"buffers", {{{"byteLength", bin.data.size()}}}},
    };
    std::error_code ec;
    fs::create_directories(outDir, ec);
    if (!WriteGlb(outDir / (name + ".glb"), doc, bin.data)) { *why = "the character could not be written"; return 0; }
    if (rig.joints.empty()) {
        *why = "the skeleton is not a Biped (Rocketbox) or Mixamo rig: few dance moves will fit it";
        return 1;
    }
    const std::string desc = Descriptor(rig, "char.user-" + name, rest).dump(2) + "\n";
    WriteFile(outDir / (name + ".dance.json"), desc.data(), desc.size());
    return 1;
}

// ---- GLB --------------------------------------------------------------------------------------------

int CopyGlb(const fs::path& input, const fs::path& outDir, const std::string& name, std::string* why) {
    cgltf_options opt = {};
    cgltf_data* d = nullptr;
    if (cgltf_parse_file(&opt, input.string().c_str(), &d) != cgltf_result_success || !d) { *why = "the GLB could not be read"; return 0; }
    struct Free { cgltf_data* d; ~Free() { cgltf_free(d); } } freeData{d};
    if (d->skins_count == 0) { *why = "the model has no skin: it needs a skeleton to dance"; return 0; }
    if (d->meshes_count != 1) { *why = "the GLB has " + std::to_string(d->meshes_count) + " meshes; the dancer takes one (export it as FBX instead)"; return 0; }
    std::vector<std::string> names;
    std::map<std::string, Vec3> rest;
    for (cgltf_size j = 0; j < d->skins[0].joints_count; j++) {
        const cgltf_node* n = d->skins[0].joints[j];
        if (!n->name) continue;
        float m[16];
        cgltf_node_transform_world(n, m);
        names.push_back(n->name);
        rest[n->name] = {m[12], m[13], m[14]};
    }
    const Rig rig = MapRig(names);
    const double yaw = FacingYaw(rig, rest);
    if (std::fabs(yaw) > M_PI / 6) { *why = "the character does not face +Z (glTF's front): re-export it facing forward, or as FBX"; return 0; }
    std::error_code ec;
    fs::create_directories(outDir, ec);
    fs::copy_file(input, outDir / (name + ".glb"), fs::copy_options::overwrite_existing, ec);
    if (ec) { *why = "the character could not be written"; return 0; }
    if (rig.joints.empty()) { *why = "the skeleton is not a Biped (Rocketbox) or Mixamo rig: few dance moves will fit it"; return 1; }
    const std::string desc = Descriptor(rig, "char.user-" + name, rest).dump(2) + "\n";
    WriteFile(outDir / (name + ".dance.json"), desc.data(), desc.size());
    return 1;
}

}  // namespace

int DancerCore_convert(const char* input, const char* outDir, const char* name, int atlasSize, char* note, size_t noteSize) {
    std::string why;
    int ok = 0;
    try {
        const fs::path in = fs::u8path(input), out = fs::u8path(outDir);
        const std::string ext = Lower(in.extension().string());
        if (ext == ".fbx") ok = ConvertFbx(in, out, name, atlasSize > 0 ? atlasSize : 1024, &why);
        else if (ext == ".glb") ok = CopyGlb(in, out, name, &why);
        else why = "pick an .fbx or .glb file";
    } catch (const std::exception& e) {
        why = std::string("the model could not be converted: ") + e.what();
        ok = 0;
    }
    Copy(why, note, noteSize);
    return ok;
}

int DancerCore_fbxTextureFiles(const char* fbx, char* out, size_t size) {
    ufbx_load_opts opts = {};
    opts.ignore_animation = true;
    opts.ignore_geometry = true;
    ufbx_scene* scene = ufbx_load_file(fbx, &opts, nullptr);
    if (!scene) { Copy("", out, size); return 0; }
    std::string list;
    for (const ufbx_material* m : scene->materials) {
        const ufbx_texture* t = m->pbr.base_color.texture ? m->pbr.base_color.texture : m->fbx.diffuse_color.texture;
        if (!t || t->content.size > 0) continue;
        std::string f = Str(t->filename).empty() ? Str(t->relative_filename) : Str(t->filename);
        std::replace(f.begin(), f.end(), '\\', '/');
        const std::string base = fs::path(f).filename().string();
        if (!base.empty() && list.find(base + "\n") == std::string::npos) list += base + "\n";
    }
    ufbx_free_scene(scene);
    Copy(list, out, size);
    return 1;
}
