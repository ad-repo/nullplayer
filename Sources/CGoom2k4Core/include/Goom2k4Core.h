#ifndef GOOM2K4_CORE_H
#define GOOM2K4_CORE_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/// One instance of the original 2004 Goom (goom2k4-0), running free: it picks its own zoom
/// effects, tentacles, stars and IFS from the music. Not thread-safe.
typedef struct Goom2k4Core Goom2k4Core;

Goom2k4Core *Goom2k4Core_create(int width, int height);
void Goom2k4Core_destroy(Goom2k4Core *core);

/// Advances one cycle from 512 stereo int16 frames (`pcm[0..511]` left, `pcm[512..1023]` right)
/// and returns `width * height` pixels, R,G,B,A bytes in memory (alpha undefined), valid until
/// the next call.
const uint32_t *Goom2k4Core_update(Goom2k4Core *core, const int16_t *pcm);

#ifdef __cplusplus
}
#endif

#endif
