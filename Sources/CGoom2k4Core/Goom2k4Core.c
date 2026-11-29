#include "goom2k4_names.h"
#include "Goom2k4Core.h"

#include <stdlib.h>
#include "goom.h"

struct Goom2k4Core {
    PluginInfo *info;
    uint32_t *rgba; /* the frame swizzled to R,G,B,A */
    size_t size;
};

Goom2k4Core *Goom2k4Core_create(int width, int height) {
    Goom2k4Core *core = calloc(1, sizeof *core);
    if (core == NULL) return NULL;
    core->size = (size_t)width * (size_t)height;
    core->rgba = malloc(core->size * sizeof *core->rgba);
    core->info = core->rgba ? goom_init((guint32)width, (guint32)height) : NULL;
    if (core->info == NULL) {
        free(core->rgba);
        free(core);
        return NULL;
    }
    return core;
}

void Goom2k4Core_destroy(Goom2k4Core *core) {
    if (core == NULL) return;
    goom_close(core->info);
    free(core->rgba);
    free(core);
}

const uint32_t *Goom2k4Core_update(Goom2k4Core *core, const int16_t *pcm) {
    /* forceMode 0: Goom picks its own effects. fps 0: no fps overlay; no title or message, so
     * no text is drawn. */
    const uint32_t *bgra = goom_update(core->info, (gint16 (*)[512])pcm, 0, 0, NULL, NULL);
    /* Little-endian COLOR_BGRA: bytes B,G,R,A, so swap the first and third. */
    for (size_t i = 0; i < core->size; i++) {
        uint32_t v = bgra[i];
        core->rgba[i] = (v & 0xFF00FF00u) | (v >> 16 & 0xFFu) | (v & 0xFFu) << 16;
    }
    return core->rgba;
}
