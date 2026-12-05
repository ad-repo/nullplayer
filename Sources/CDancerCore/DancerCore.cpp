// MilkDrop 3.0.S (SURI build), Copyright (c) 2026 SaarSin, BSD 3-Clause; see upstream/LICENSE.txt.
// https://github.com/SaarSin/MilkDrop3-SURI (commit f629dfb40f9f566e5698893e36f8c1e4c610e345)
//
// Adapted for NullPlayer: SURI's FigureSession (upstream/figure/figure_session.*) behind a C ABI.
// The Win32/D3D renderer (figure_render_win32) is not ported; NullPlayer draws the skinned mesh
// itself (Sources/NullPlayer/Visualization/Dancer/). The material is read here with cgltf so the
// upstream model loader stays as it is.

#include "DancerCore.h"

#include "figure/figure_session.h"

#include <cgltf/cgltf.h>

#include <cmath>
#include <cstring>
#include <new>
#include <string>
#include <vector>

namespace fs = std::filesystem;

struct DancerCore {
    dance::FigureSession session;
    std::vector<float> uvs;
    float baseColor[4] = {1, 1, 1, 1};
    std::vector<uint8_t> texture;
};

namespace {

// The first material's base-color factor and embedded image. Failures leave the defaults.
void ReadMaterial(const fs::path& model, DancerCore* core) {
    cgltf_options opt;
    std::memset(&opt, 0, sizeof(opt));
    cgltf_data* d = nullptr;
    if (cgltf_parse_file(&opt, model.c_str(), &d) != cgltf_result_success || !d) return;
    // nullptr path, as in figure_model.cpp: a buffer that names an external file is not read.
    if (cgltf_load_buffers(&opt, d, nullptr) == cgltf_result_success && d->materials_count > 0) {
        const cgltf_pbr_metallic_roughness& pbr = d->materials[0].pbr_metallic_roughness;
        for (int k = 0; k < 4; k++)
            if (std::isfinite(pbr.base_color_factor[k])) core->baseColor[k] = pbr.base_color_factor[k];
        const cgltf_texture* tex = pbr.base_color_texture.texture;
        const cgltf_buffer_view* bv = tex && tex->image ? tex->image->buffer_view : nullptr;
        const uint8_t* bytes = bv ? (const uint8_t*)cgltf_buffer_view_data(bv) : nullptr;
        if (bytes) core->texture.assign(bytes, bytes + bv->size);
    }
    cgltf_free(d);
}

void Copy(const std::string& s, char* out, size_t size) {
    if (!out || size == 0) return;
    std::strncpy(out, s.c_str(), size - 1);
    out[size - 1] = 0;
}

}  // namespace

DancerCore* DancerCore_create(void) { return new (std::nothrow) DancerCore(); }

void DancerCore_destroy(DancerCore* core) { delete core; }

int DancerCore_load(DancerCore* core, const char* modelsDir, const char* character, const char* danceDir,
                    char* reason, size_t reasonSize) {
    if (core->session.Loaded()) return 1;
    const fs::path characterDir =
        dance::FigureCharacterDir(fs::u8path(modelsDir), fs::u8path(character ? character : "").wstring());
    const dance::FigureLoadResult r = core->session.Load(characterDir, fs::u8path(danceDir));
    if (!r.ok) {
        // SURI's toast points at dance-errors.txt, which NullPlayer does not write: its first line is shown instead.
        std::string why = r.toast;
        if (!r.errorsText.empty()) why = "dance content has errors: " + r.errorsText.substr(0, r.errorsText.find('\n'));
        Copy(why, reason, reasonSize);
        return 0;
    }
    const dance::FigureModel& m = core->session.Model();
    core->uvs.resize(m.vertices.size() * 2);
    for (size_t i = 0; i < m.vertices.size(); i++) {
        core->uvs[i * 2] = m.vertices[i].uv[0];
        core->uvs[i * 2 + 1] = m.vertices[i].uv[1];
    }
    fs::path model;
    if (dance::FindFigureModel(characterDir, &model)) ReadMaterial(model, core);
    return 1;
}

void DancerCore_start(DancerCore* core, const char* styleId, uint64_t seed, float activity) {
    core->session.Start(styleId ? styleId : "", seed, activity);
}

void DancerCore_stop(DancerCore* core) { core->session.Stop(); }

void DancerCore_update(DancerCore* core, float bass, float mid, float treb, float dt) {
    dance::FigureFrameInput in = {};
    in.bass = bass;
    in.mid = mid;
    in.treb = treb;
    in.dtSec = dt;
    in.wave[0] = in.wave[1] = in.wave[2] = 1.f;   // SURI's neon color inputs; NullPlayer draws the texture
    in.bassRel = 1.f;
    core->session.Update(in);
}

void DancerCore_skin(DancerCore* core) { core->session.Skin(); }

int DancerCore_vertexCount(const DancerCore* core) { return (int)core->session.Model().vertices.size(); }
int DancerCore_indexCount(const DancerCore* core) { return (int)core->session.Model().indices.size(); }
const float* DancerCore_positions(const DancerCore* core) { return core->session.Positions().data(); }
const float* DancerCore_normals(const DancerCore* core) { return core->session.Normals().data(); }
const float* DancerCore_uvs(const DancerCore* core) { return core->uvs.data(); }
const uint32_t* DancerCore_indices(const DancerCore* core) { return core->session.Model().indices.data(); }

void DancerCore_placement(const DancerCore* core, float* scale, float offset[3]) {
    const dance::FigurePlacement p = core->session.Placement();
    *scale = p.scale;
    for (int k = 0; k < 3; k++) offset[k] = p.offset[k];
}

void DancerCore_baseColor(const DancerCore* core, float rgba[4]) { std::memcpy(rgba, core->baseColor, sizeof(core->baseColor)); }

const uint8_t* DancerCore_texture(const DancerCore* core, size_t* size) {
    *size = core->texture.size();
    return core->texture.empty() ? nullptr : core->texture.data();
}

int DancerCore_styleCount(const DancerCore* core) { return core->session.DanceStyleCount(); }
const char* DancerCore_styleId(const DancerCore* core, int index) { return core->session.DanceStyleId(index).c_str(); }
const char* DancerCore_styleName(const DancerCore* core, int index) { return core->session.DanceStyleName(index).c_str(); }
void DancerCore_setStyle(DancerCore* core, const char* styleId) { core->session.SetStyle(styleId ? styleId : ""); }
void DancerCore_setFlow(DancerCore* core, int flow) { core->session.SetFlow(flow != 0); }

void DancerCore_tempo(const DancerCore* core, float* clockBpm, float* trackerBpm, float* trackerConfidence) {
    const dance::FigureCardInfo c = core->session.Card();
    *clockBpm = c.bpm;
    *trackerBpm = c.trackerBpm;
    *trackerConfidence = c.trackerConf;
}

void DancerCore_setTraceFile(DancerCore* core, const char* path) {
    core->session.SetTraceFile(path && *path ? fs::u8path(path).wstring() : std::wstring());
}
