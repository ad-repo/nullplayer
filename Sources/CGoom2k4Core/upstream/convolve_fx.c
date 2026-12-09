/* Modified for NullPlayer 2026-12-09: the rotozoomed "GooM" logo is gone, and with it the rotozoom
 * (its tables, angle and visibility, the motif tables and the MMX path), so the effect is the bright
 * flash alone: every pixel scaled by the flash's brightness factor. The 2026-11-28 edit (h_height
 * starting at zero) went with the rotozoom tables.
 * LGPL-2.1 section 2(a). */
#include "goom_fx.h"
#include "goom_plugin_info.h"
#include "goomsl.h"
#include "goom_config.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct _CONV_DATA{
  PluginParam light;
  PluginParam factor_adj_p;
  PluginParam factor_p;
  PluginParameters params;
} ConvData;

static void convolve_init(VisualFX *_this, PluginInfo *info) {
  ConvData *data;
  (void)info;
  data = (ConvData*)malloc(sizeof(ConvData));
  _this->fx_data = (void*)data;

  data->light = secure_f_param("Screen Brightness");
  data->light.param.fval.max = 300.0f;
  data->light.param.fval.step = 1.0f;
  data->light.param.fval.value = 100.0f;

  data->factor_adj_p = secure_f_param("Flash Intensity");
  data->factor_adj_p.param.fval.max = 200.0f;
  data->factor_adj_p.param.fval.step = 1.0f;
  data->factor_adj_p.param.fval.value = 70.0f;

  data->factor_p = secure_f_feedback("Factor");

  data->params = plugin_parameters ("Bright Flash", 5);
  data->params.params[0] = &data->light;
  data->params.params[1] = &data->factor_adj_p;
  data->params.params[2] = 0;
  data->params.params[3] = &data->factor_p;
  data->params.params[4] = 0;

  _this->params = &data->params;
}

static void convolve_free(VisualFX *_this) {
  free (_this->fx_data);
}

/* each channel times iff/256, saturated */
static void create_output_with_brightness(Pixel *src, Pixel *dest, PluginInfo *info, int iff)
{
  int i;
#define sat(a) ((a)>0xFF?0xFF:(a))
  for (i = 0; i < info->screen.size; i++) {
    unsigned int f0 = src[i].val;
    unsigned int f1 = ((f0 >> R_OFFSET) & 0xFF) * iff >> 8;
    unsigned int f2 = ((f0 >> G_OFFSET) & 0xFF) * iff >> 8;
    unsigned int f3 = ((f0 >> B_OFFSET) & 0xFF) * iff >> 8;
    dest[i].val = (sat(f1) << R_OFFSET) | (sat(f2) << G_OFFSET) | (sat(f3) << B_OFFSET);
  }
#undef sat
}

static void convolve_apply(VisualFX *_this, Pixel *src, Pixel *dest, PluginInfo *info) {

  ConvData *data = (ConvData*)_this->fx_data;
  float ff;
  int iff;
  float INCREASE_RATE = 1.5;
  float DECAY_RATE = 0.955;

  ff = (FVAL(data->factor_p) * FVAL(data->factor_adj_p) + FVAL(data->light) ) / 100.0f;
  iff = (unsigned int)(ff * 256);

  if (FVAL(info->sound.last_goom_p) > 0.8)
    FVAL(data->factor_p) += FVAL(info->sound.goom_power_p) * INCREASE_RATE;
  FVAL(data->factor_p) *= DECAY_RATE;
  data->factor_p.change_listener(&data->factor_p);

  if ((ff > 0.98f) && (ff < 1.02f))
    memcpy(dest, src, info->screen.size * sizeof(Pixel));
  else
    create_output_with_brightness(src,dest,info,iff);
}

VisualFX convolve_create(void) {
  VisualFX vfx = {
      init: convolve_init,
      free: convolve_free,
      apply: convolve_apply,
      fx_data: 0
  };
  return vfx;
}
