#ifndef GOOM_CORE_H
#define GOOM_CORE_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/// One Goom instance (upstream `PluginInfo`). Instances are independent; not thread-safe.
typedef struct GoomCore GoomCore;

/// Number of effects: Goom's zoom-filter effects (upstream `NB_FX`), then 2k4.
#define GOOM_CORE_EFFECT_COUNT 18
/// 2k4: the original 2004 Goom (CGoom2k4Core) running free in place of Goom2k26.
#define GOOM_CORE_2K4_EFFECT 17
/// Inkblot's effect index, and its colour schemes; scheme 0 is black on white.
#define GOOM_CORE_INKBLOT_EFFECT 16
#define GOOM_CORE_INK_SCHEME_COUNT 7

GoomCore *GoomCore_create(int width, int height);
void GoomCore_destroy(GoomCore *core);

/// Advances one Goom cycle from 512 stereo int16 frames (`pcm[0..511]` left, `pcm[512..1023]`
/// right) and returns `width * height` pixels, R,G,B,A bytes in memory (alpha undefined). The
/// buffer belongs to the core and is valid until the next call.
const uint32_t *GoomCore_update(GoomCore *core, const int16_t *pcm);

/// Switches to effect `index` (0..GOOM_CORE_EFFECT_COUNT-1) on the next update. Goom keeps
/// choosing its own effects afterwards, as upstream's forced switch does. 2k4 hands the frame to
/// a Goom 2k4 core, made then and freed when another effect is forced.
void GoomCore_forceEffect(GoomCore *core, int index);
/// Reseeds Goom's own random choices (scene and effect changes), which upstream seeds from the
/// pixel buffer's address, so the sequence of choices from here on repeats. For tests. It does not
/// replay frames exactly: upstream keeps some drawing state in statics shared by every core (the IFS
/// colour and cycle, for one), and 2k4's core seeds itself from its pixel address when first updated.
void GoomCore_seed(GoomCore *core, int seed);
/// Holding stops Goom changing the effect itself; a forced effect still lands. Everything else
/// (speed, centre, scope, colours) keeps following the music. The exception is 2k4: its core
/// picks its own zoom effects and ignores the hold.
void GoomCore_setHold(GoomCore *core, int hold);
/// The effect currently running: 2k4, or Goom2k26's zoom-filter effect.
int GoomCore_currentEffect(const GoomCore *core);
const char *GoomCore_effectName(int index);
/// Inkblot's colour scheme (0..GOOM_CORE_INK_SCHEME_COUNT-1); a change cross-fades while it shows.
void GoomCore_setInkScheme(GoomCore *core, int index);
const char *GoomCore_inkSchemeName(int index);
/// A scheme's colours, 0xRRGGBB.
typedef struct { uint32_t paper, ink, line; } GoomCoreInkColors;
GoomCoreInkColors GoomCore_inkSchemeColors(int index);

#ifdef __cplusplus
}
#endif

#endif
