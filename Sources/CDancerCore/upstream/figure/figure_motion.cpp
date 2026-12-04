// figure_motion.cpp
//
// Phase 17 M5: see figure_motion.h. The maths is phase 16's.

#include "figure_motion.h"

#include <math.h>

namespace dance {

namespace {
const float kColourTau = 0.25f;   // seconds
const float kBassTau = 1.5f;      // seconds (phase 16 kFigHueTau)

float Clamp01(float v) { return (v > 0.0f) ? (v < 1.0f ? v : 1.0f) : 0.0f; }   // also NaN -> 0
float Finite0(float v) { return isfinite(v) ? v : 0.0f; }
}

void FigureNeonColour(float r, float g, float b, float bassRel, float out[3])
{
    if (!out) return;
    r = Clamp01(r);
    g = Clamp01(g);
    b = Clamp01(b);
    float mx = r > g ? r : g;
    if (b > mx) mx = b;
    if (mx < 0.08f) {   // dark wave colour: cyan
        r = 0.0f; g = 1.0f; b = 1.0f; mx = 1.0f;
    }
    r /= mx; g /= mx; b /= mx;   // full brightness: the neon tube is lit

    // hue turn from the bass: louder than average turns forward, up to a third of the wheel
    float turn = (bassRel - 1.0f) * 0.25f;
    if (!(turn > -0.1f)) turn = (turn != turn) ? 0.0f : -0.1f;
    if (turn > 0.33f) turn = 0.33f;

    // RGB -> HSV (v = 1), turn the hue, back
    float mn = r < g ? r : g;
    if (b < mn) mn = b;
    const float s = 1.0f - mn;
    if (s < 1e-4f) {   // white has no hue
        out[0] = r; out[1] = g; out[2] = b;
        return;
    }
    float h;
    if (r >= g && r >= b)      h = (g - b) / s;
    else if (g >= b)           h = 2.0f + (b - r) / s;
    else                       h = 4.0f + (r - g) / s;
    h = h / 6.0f + turn;
    h -= floorf(h);
    const float h6 = h * 6.0f;
    const int i = (int)h6 % 6;
    const float f = h6 - floorf(h6);
    const float p = 1.0f - s, q = 1.0f - s * f, t = 1.0f - s * (1.0f - f);
    switch (i) {
    case 0:  out[0] = 1; out[1] = t; out[2] = p; break;
    case 1:  out[0] = q; out[1] = 1; out[2] = p; break;
    case 2:  out[0] = p; out[1] = 1; out[2] = t; break;
    case 3:  out[0] = p; out[1] = q; out[2] = 1; break;
    case 4:  out[0] = t; out[1] = p; out[2] = 1; break;
    default: out[0] = 1; out[1] = p; out[2] = q; break;
    }
}

void ColourSmoother::Step(const float wave[3], float bassRel, float dt)
{
    if (!(dt > 0.0f)) return;   // also NaN
    if (wave) {
        const float k = 1.0f - expf(-dt / kColourTau);
        for (int c = 0; c < 3; c++) {
            rgb[c] += (Clamp01(wave[c]) - rgb[c]) * k;
            if (!isfinite(rgb[c])) rgb[c] = c == 0 ? 0.0f : 1.0f;   // cannot happen with finite state; cyan if it does
        }
    }
    if (isfinite(bassRel))
        bass += (bassRel - bass) * (1.0f - expf(-dt / kBassTau));
    if (!(bass > 0.0f && bass < 100.0f))
        bass = 1.0f;
}

FigurePlacement PlaceFigure(const float boundsMin[3], const float boundsMax[3])
{
    float lo[3] = { 0, 0, 0 }, hi[3] = { 0, 0, 0 };
    for (int i = 0; i < 3; i++) {
        lo[i] = boundsMin ? Finite0(boundsMin[i]) : 0.0f;
        hi[i] = boundsMax ? Finite0(boundsMax[i]) : 0.0f;
    }
    float h = hi[1] - lo[1];
    if (!(h > 1e-6f) || !isfinite(h)) h = 1.0f;
    FigurePlacement p;
    p.scale = 2.0f * FigureFrame::kFill / h;
    p.offset[0] = -0.5f * (lo[0] + hi[0]) * p.scale;
    p.offset[1] = -1.0f + 2.0f * FigureFrame::kFeet - lo[1] * p.scale;
    p.offset[2] = -0.5f * (lo[2] + hi[2]) * p.scale;
    for (int i = 0; i < 3; i++)
        if (!isfinite(p.offset[i])) p.offset[i] = 0.0f;   // overflow on absurd bounds
    return p;
}

} // namespace dance
