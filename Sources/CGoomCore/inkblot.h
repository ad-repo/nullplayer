/* NullPlayer port: the Inkblot effect (INKBLOT_MODE) — original work, not upstream Goom.
   A psychedelic Rorschach test in black and white only. The mirror line runs through the
   screen's middle and slowly turns, lurching on the beat. Ink splats on the beat, a roaming
   waveform stroke and wandering tendrils are drawn mirrored across it into Goom's feedback, which
   the mirror-symmetric flow in filters.c stirs into moving eddies round a centre that slides
   along the line; then the finished frame is mapped to solid ink, paper and contour lines that
   ripple outward with the music, and mirrored, in one of INKBLOT_SCHEMES colour schemes (paper,
   ink and line colours from real inks and papers). State: update.inkblot. */
#ifndef INKBLOT_H
#define INKBLOT_H

#include "goom_config.h"
#include "goom_plugin_info.h"
#include "goom_filters.h"

/* A flow every INKBLOT_FLOW_CYCLES (Goom builds a table over 16), blended in over as many. */
#define INKBLOT_FLOW_CYCLES 20
#define INKBLOT_BLEND_INCR (0xffff / INKBLOT_FLOW_CYCLES)
#define INKBLOT_SCHEMES 7

/* Puts zf's middle, mirror line and flow clock where the effect has them now. */
void inkblot_settle (PluginInfo *goomInfo, ZoomFilterData *zf);
/* 1 every INKBLOT_FLOW_CYCLES cycles: deliver the zoom config, so the flow moves on. */
int inkblot_flow (PluginInfo *goomInfo);
/* Draws this cycle's ink into p (the buffer the scope lines draw on). */
void inkblot_draw (PluginInfo *goomInfo, gint16 data[2][512], Pixel *p);
/* Maps the finished frame to black and white and mirrors it across the line. */
void inkblot_finish (PluginInfo *goomInfo, Pixel *frame);
void inkblot_free (PluginInfo *goomInfo);
/* Scheme 0 is black on white; a change cross-fades while Inkblot is showing. */
void inkblot_set_scheme (PluginInfo *goomInfo, int index);
const char *inkblot_scheme_name (int index);
/* A scheme's paper, ink and contour-line colours, 0xRRGGBB (0 for an index out of range). */
void inkblot_scheme_colors (int index, unsigned *paper, unsigned *ink, unsigned *line);

#endif
