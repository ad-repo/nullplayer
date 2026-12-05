// figure_motion.h
//
// Phase 17 M5: the figure's look that is not part of the dance: its neon colour and where it stands in the view.
// Ported from phase 16 (figure_motion.*, the neon colour of figure_render_win32.cpp and the colour smoothing of
// plugin.cpp). The figure's facing is not here: it comes only from the dance content (the Hips rotation); the
// automatic sway and slow full turn were removed by the user 2026-11-10.
// Pure code: no D3D, no window, no allocation. All types live in namespace dance.
#pragma once

namespace dance {

// The neon colour from the preset's wave colour: each channel clamped to [0, 1] (NaN -> 0), scaled to full
// brightness; a dark colour (max < 0.08) becomes cyan. bassRel (1 = average) turns the hue: (bassRel - 1) * 0.25 of
// the wheel, clamped to [-0.1, 0.33]; NaN turns nothing. White keeps no hue.
void FigureNeonColour(float r, float g, float b, float bassRel, float out[3]);

// Smooths the inputs of FigureNeonColour: the wave colour with tau 0.25 s (each input channel clamped to [0, 1],
// NaN -> 0), the relative bass with tau 1.5 s (a non-finite input is ignored; a value outside (0, 100) resets to 1).
// A dt that is not > 0 changes nothing.
struct ColourSmoother {
    float rgb[3] = { 0, 1, 1 };
    float bass = 1;
    void Step(const float wave[3], float bassRel, float dt);
};

// Where the figure stands, fixed at load from the bind-pose bounds (no audio input, spec 16 "Shaking").
// A model point p maps to view units as  v = p * scale + offset. View units: the view's height spans y in [-1, 1] (NDC height). The bind-pose height fills
// 65 % of the view, the feet sit 12 % of the view height above the bottom edge (y = -0.76), and x / z are centred
// on the bounds. A flat or non-finite height counts as 1 model unit; a non-finite bound counts as 0.
namespace FigureFrame {
const float kFill = 0.65f;   // share of the view height
const float kFeet = 0.12f;   // feet above the bottom edge, share of the view height
}
struct FigurePlacement { float scale; float offset[3]; };   // model units -> NDC-height units
FigurePlacement PlaceFigure(const float boundsMin[3], const float boundsMax[3]);

} // namespace dance
