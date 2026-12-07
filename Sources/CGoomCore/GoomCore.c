#include "GoomCore.h"

#include <stdlib.h>
#include "goom.h"
#include "goom_tools.h"
#include "goom_filters.h"
#include "inkblot.h"
#include "Goom2k4Core.h"

struct GoomCore {
    PluginInfo *info;
    int pendingMode; /* upstream forceMode: 0 none, 1..NB_FX */
    int classic;     /* the 2k4 effect is on */
    Goom2k4Core *goom2k4; /* made on its first update, freed when another effect is forced */
};

/* Indexed by the *_MODE constants, so each name stays on its mode whatever their order. */
static const char *const effectNames[GOOM_CORE_EFFECT_COUNT] = {
    [NORMAL_MODE] = "Normal", [WAVE_MODE] = "Wave", [CRYSTAL_BALL_MODE] = "Crystal Ball",
    [SCRUNCH_MODE] = "Scrunch", [AMULETTE_MODE] = "Amulette", [WATER_MODE] = "Water",
    [HYPERCOS1_MODE] = "Hypercos 1", [HYPERCOS2_MODE] = "Hypercos 2", [YONLY_MODE] = "Y Only",
    [SPEEDWAY_MODE] = "Speedway",
    /* NullPlayer port additions */
    [SPIRAL_MODE] = "Spiral", [VORTEX_MODE] = "Vortex", [FLOWER_MODE] = "Flower",
    [HEART_MODE] = "Heart", [PENTAGRAM_MODE] = "Pentagram", [OOH_UGH_MODE] = "Ooh/Ugh",
    [INKBLOT_MODE] = "Inkblot", [GOOM_CORE_2K4_EFFECT] = "2k4",
};
_Static_assert(GOOM_CORE_2K4_EFFECT == NB_FX && GOOM_CORE_EFFECT_COUNT == NB_FX + 1
               && NB_FX == NB_ZOOM_MODES, "one name per Goom effect, then 2k4");
_Static_assert(GOOM_CORE_INKBLOT_EFFECT == INKBLOT_MODE, "Inkblot's effect index");
_Static_assert(GOOM_CORE_INK_SCHEME_COUNT == INKBLOT_SCHEMES, "one count of Inkblot schemes");

GoomCore *GoomCore_create(int width, int height) {
    GoomCore *core = calloc(1, sizeof *core);
    if (core == NULL) return NULL;
    core->info = goom_init((guint32)width, (guint32)height);
    if (core->info == NULL) {
        free(core);
        return NULL;
    }
    return core;
}

void GoomCore_destroy(GoomCore *core) {
    if (core == NULL) return;
    Goom2k4Core_destroy(core->goom2k4);
    goom_close(core->info);
    free(core);
}

const uint32_t *GoomCore_update(GoomCore *core, const int16_t *pcm) {
    if (core->classic) {
        if (core->goom2k4 == NULL)
            core->goom2k4 = Goom2k4Core_create(core->info->screen.width, core->info->screen.height);
        if (core->goom2k4 != NULL) return Goom2k4Core_update(core->goom2k4, pcm);
        /* Out of memory: carry on with Goom2k26 rather than show nothing. */
    }
    int mode = core->pendingMode;
    core->pendingMode = 0;
    /* fps 0: no fps overlay; no title or message, so Goom draws no text. */
    return goom_update(core->info, (gint16 (*)[512])pcm, mode, 0, NULL, NULL);
}

void GoomCore_forceEffect(GoomCore *core, int index) {
    if (index < 0 || index >= GOOM_CORE_EFFECT_COUNT) return;
    core->classic = index == GOOM_CORE_2K4_EFFECT;
    core->pendingMode = core->classic ? 0 : index + 1;   /* 2k4 takes no forced mode */
    if (core->classic) return;
    Goom2k4Core_destroy(core->goom2k4);
    core->goom2k4 = NULL;
}

void GoomCore_seed(GoomCore *core, int seed) {
    goom_random_free(core->info->gRandom);
    core->info->gRandom = goom_random_init(seed);
}

void GoomCore_setHold(GoomCore *core, int hold) {
    core->info->update.holdMode = hold != 0;
}

int GoomCore_currentEffect(const GoomCore *core) {
    return core->classic ? GOOM_CORE_2K4_EFFECT : core->info->update.zoomFilterData.mode;
}

void GoomCore_setInkScheme(GoomCore *core, int index) {
    inkblot_set_scheme(core->info, index);
}

const char *GoomCore_inkSchemeName(int index) {
    return inkblot_scheme_name(index);
}

GoomCoreInkColors GoomCore_inkSchemeColors(int index) {
    unsigned paper, ink, line;
    inkblot_scheme_colors(index, &paper, &ink, &line);
    return (GoomCoreInkColors){ paper, ink, line };
}

const char *GoomCore_effectName(int index) {
    return (index >= 0 && index < GOOM_CORE_EFFECT_COUNT) ? effectNames[index] : "";
}
