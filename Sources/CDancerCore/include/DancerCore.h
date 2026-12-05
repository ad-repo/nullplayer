#ifndef DANCER_CORE_H
#define DANCER_CORE_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/// MilkDrop 3.0.S's dancing figure (© SaarSin, BSD-3, https://github.com/SaarSin/MilkDrop3-SURI):
/// its figure session (model, dance content, beat tracker, dance engine, CPU skinning) behind a C
/// ABI. One instance is independent of another; not thread-safe.
typedef struct DancerCore DancerCore;

DancerCore *DancerCore_create(void);
void DancerCore_destroy(DancerCore *core);

/// Loads a character, the subfolder of `modelsDir` named `character` (case ignored; "" or a missing
/// name picks SURI's default, then the first), and the dance content in `danceDir`. Returns 1 on
/// success; else 0, with the reason (SURI's toast text, in English) copied into `reason`. A core
/// loads once: a second load returns the first result, so another character takes a new core.
int DancerCore_load(DancerCore *core, const char *modelsDir, const char *character, const char *danceDir,
                    char *reason, size_t reasonSize);

/// Makes a character folder `outDir` (`<name>.glb`, and `<name>.dance.json` for a Biped or Mixamo rig)
/// from an .fbx (converted: one skinned mesh, its color maps in one `atlasSize` atlas, turned to face
/// +Z) or a one-mesh .glb (copied). Returns 1 on success, else 0; `note` gets the reason, or on success
/// a warning (an unknown rig) or "".
int DancerCore_convert(const char *input, const char *outDir, const char *name, int atlasSize, char *note, size_t noteSize);

/// The base-color texture files an .fbx names and does not embed, one basename per line, into `out`.
/// Returns 0 when the file cannot be read.
int DancerCore_fbxTextureFiles(const char *fbx, char *out, size_t size);

/// A new dance: `styleId` "" is Auto; `activity` 0..1. Does nothing unless loaded.
void DancerCore_start(DancerCore *core, const char *styleId, uint64_t seed, float activity);
void DancerCore_stop(DancerCore *core);

/// One displayed frame: raw bass, mid and treble levels and the wall-clock seconds since the last
/// call. Then `skin` writes the posed mesh into the position and normal buffers.
void DancerCore_update(DancerCore *core, float bass, float mid, float treb, float dt);
void DancerCore_skin(DancerCore *core);

/// The mesh. Positions and normals are 3 floats per vertex and change with `skin`; UVs (2 floats per
/// vertex) and indices are fixed at load. Valid while the core is loaded.
int DancerCore_vertexCount(const DancerCore *core);
int DancerCore_indexCount(const DancerCore *core);
const float *DancerCore_positions(const DancerCore *core);
const float *DancerCore_normals(const DancerCore *core);
const float *DancerCore_uvs(const DancerCore *core);
const uint32_t *DancerCore_indices(const DancerCore *core);

/// Where the figure stands: a model point p maps to v = p * scale + offset, in units where the
/// view's height spans y in [-1, 1].
void DancerCore_placement(const DancerCore *core, float *scale, float offset[3]);

/// The model's first material: its base-color factor (RGBA) and its embedded base-color image
/// (PNG or JPEG bytes; NULL and size 0 when there is none).
void DancerCore_baseColor(const DancerCore *core, float rgba[4]);
const uint8_t *DancerCore_texture(const DancerCore *core, size_t *size);

/// The dance styles of the content, in content order (the core style excluded).
int DancerCore_styleCount(const DancerCore *core);
const char *DancerCore_styleId(const DancerCore *core, int index);
const char *DancerCore_styleName(const DancerCore *core, int index);
void DancerCore_setStyle(DancerCore *core, const char *styleId);
/// Flow dance (1, SURI's default) or Classic (0).
void DancerCore_setFlow(DancerCore *core, int flow);

/// Diagnostics: the dance clock's BPM, the beat tracker's own BPM estimate and its confidence 0..1.
void DancerCore_tempo(const DancerCore *core, float *clockBpm, float *trackerBpm, float *trackerConfidence);
/// SURI's beat trace: the last ~2 minutes of tracker input and output, written as CSV to `path`
/// every 30 s and when the clock loses the beat. NULL or "" writes nothing.
void DancerCore_setTraceFile(DancerCore *core, const char *path);

#ifdef __cplusplus
}
#endif

#endif
