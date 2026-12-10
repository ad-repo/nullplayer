---
name: fluid-vis
description: NullPlayer-Fluid, the app's own GPU fluid-art engine — an acrylic pour (puddle pours in rings, ribbons stretched by a tilting canvas, cells with lacy rims, a glossy plastic, mercury or aluminum finish) on a stable-fluids solver in GLSL fragment passes, poured on a calm clock that the music only nudges, through FluidDirector, palettes as presets, with a headless render harness. Use when changing the pour, the paint, the look, the audio mapping, a palette, or its performance.
---

# NullPlayer-Fluid

NullPlayer's own fluid-art visualizer: an **acrylic pour**. `VisualizationType.fluid`
("NullPlayer-Fluid").

- Paint streams onto a canvas in rings of colour. The music tilts the canvas, and the paint flows
  into ribbons.
- Cells open with lacy white rims, and the whole surface has a glossy, resin-like plastic finish.

Like every engine it answers the preset seam (see `visualizations`). It plays in the Visualizations
window, a `.wal` visualization box, the `.wmz` / Sonique effects area and the Viz Cube with no host
code of its own.

**History.** It was first three fluid-simulation looks (Ink, Marble and Smoke: dye in water). The
user judged that none of them was fluid *art*, and asked for one visualization: acrylic pour with
a realistic plastic look (2026-12-08). Don't drift back toward dye-in-water.

**Method.** The solver is Jos Stam's *Stable Fluids* on the GPU (GPU Gems ch. 38), in the pass
order of Pavel Dobryakov's WebGL-Fluid-Simulation (MIT). The acrylic behaviour is built on top
(no reference was found for it):

- **A pour is a mass source.** An incompressible projection cancels any outward push, so a pour
  enters the divergence as a source. Its mean is taken back evenly (`u_sink`) so the closed box
  stays solvable. The projection then spreads each puddle outward, pushing earlier rings out:
  puddle-pour tree rings.
- **Tilt × thickness.** A uniform force is a pure gradient, which the projection removes (gravity
  does nothing to a single-density fluid). So the tilt pushes in proportion to the paint's
  thickness: thick paint flows downhill and stretches the rings into ribbons.
- **Colour as a unit vector.** Each pixel stores which palette colour it is, as a unit vector at
  angle `2π·layer / count`. Advection blends vectors and then renormalises them. Colours therefore
  never mix into mud, edges stay crisp however stretched, and the palette wraps without a seam.
- **Cells** are stamped where the stream lands: the open sites of a jittered grid. Cells crossing
  0.5 in the `b` channel form the rim, and the flow carries and stretches them like real cells.

## Files

`Sources/NullPlayer/Visualization/Fluid/`:

- **`FluidEngine.swift`**: the GL targets, the pass sequence (pour, `simulate`, `present`) and the
  audio observers.
- **`FluidEngine+Settings.swift`**: the palette presets, the Custom colours, the one menu item
  (Fluid Settings…), and the panel's API (`paletteColors`, `setColor`).
- **`FluidSettingsWindow.swift`**: `FluidSettingsWindowController`, the settings panel: Finish,
  Palette, the palette's colour wells, Intensity. The user called the earlier three submenus
  (with a colour-panel item per slot) clunky; keep the controls in this one panel.
- **`FluidShaders.swift`**: the GLSL for each `Pass`, on `GLProgram.fullScreenVertex`'s full-screen
  triangle.
- **`FluidModel.swift`**: pure Swift, the settings model.
  - `FluidPalette`: the presets.
  - `FluidFinish`: Plastic, Mercury or Aluminum; `look` holds each one's present pass, relief, normal
    step and band relief.
  - `FluidIntensity`: the Intensity setting.
  - `FluidPourSplat`: one frame of one pour.
- **`FluidDirector.swift`**: pure Swift, turns the music into `FluidPourSplat`s and a tilt.

It also uses two shared files: `GLProgram` and `BeatFeed`.

## The frame

**Textures.** The velocity grid is 128 texels on the short side:
- velocity: RG16F pair;
- pressure: R16F pair;
- divergence and curl: one R16F texture each.

The **paint** is an RGBA16F pair at the viewport's size, capped at 1024 on the short side:
- `rg`: colour vector;
- `b`: cells;
- `a`: thickness.

The canvas starts cleared to `(1, 0, 0, 0)`, the base coat (colour 0).

**Passes**, run once per physics step, except `pour` and `present`, which run once per frame however many steps it takes. The frame's elapsed time is split into equal steps of about
1/60 s, so 30fps and 60fps move the flow at the same speed. A step may stretch to 1.25/60 s, so a
60fps frame that runs a little long is still one step; a frame takes at most 8 steps, so a stall
drops the rest. Every target's long side is held within `GL_MAX_TEXTURE_SIZE` and a 4M-texel budget
(a very thin `.wmz` effects rect asked for an 81920-wide grid), and a failed allocation retries:

1. **pour**: each active pour's disc (radius 0.025 of the height) takes the pour's current colour,
   its cell pattern and thickness 1.
2. **curl**, then **vorticity**: confinement at 2, a little organic wobble. Plus `tilt × thickness`.
3. **divergence**: subtracts each pour's Gaussian source (1.5× the disc), adds `u_sink`, and walls
   mirror.
4. **scale** (warm start × 0.8), 20 **jacobi** passes, then **gradient**.
5. **advect**: the velocity, faded by viscosity 1.5/s.
6. **advectPaint**: the colour vector renormalised, and thickness levelling at 0.08/s.
7. **present**, by `FluidFinish`. Plastic and Mercury share `surface`:
   - **Colour:** the band colour, anti-aliased with `fwidth`. Cells take the colour two steps on,
     inside a lace rim.
   - **Height:** `0.12·thickness + 0.05·colour luminance·bandRelief + rims − cells`. The normal comes from
     heights `normalStep` paint texels apart, at `relief`.
   - **plastic** (relief 18, step 1): diffuse, a sharp specular (power 140), a broad sheen, a
     Fresnel studio reflection, and a softbox glint across the canvas.
   - **The metals: the palette plays no part.** The user asked for realistic mercury, not a
     colour tint, and rejected palette-tinted chrome. They liked both metal looks below and asked
     to keep both, so there are three finishes.
   - **mercury** (relief 12, step 3, band relief 0, so colour bands add no terraces): the whole
     canvas is one pool of liquid silver, reflectance 0.78 with Schlick Fresnel, reflecting a
     procedural studio (floor, wall, ceiling, a window with mullions, a strip light). The
     reflected room shifts across the canvas, floor to ceiling top to bottom, so the flat pool has
     a mirror's contrast. The lights sit just outside the flat pool's view, so only slopes catch
     them.
   - **aluminum** does not use `surface`: beads of liquid metal on a pale table. What made it read
     as metal beads, in order:
     - **aluminumMask** pass, into a mipmapped texture. Thick paint is metal. As its thickness
       levels away, it breaks into droplets that shrink and vanish (a thinning film dewets): a
       field peaking at jittered points against a rising threshold. Cells are holes.
     - **Domes.** Height is `sqrt` of the mask at mip 4 (plus `log2(size/360)`), so each bead
       shows a small bent studio. Adding a sharper edge term made a flat skirt (a fried egg).
     - **B-spline sampling** (`smoothMask`) of the low mips. Plain bilinear's slope jumps at each
       texel, and the normals showed as facets and crosses.
     - **A lit studio.** Lit ceiling with a softbox, dark walls with a window, bright table below
       the horizon: silver top, dark ring, light rim. A dark ceiling made black ink.
     - The outline comes from a smoothed mask. A soft shadow falls down-right, with a faint contact
       line. Reflectance 0.78, with Schlick Fresnel.

A resize clears the painting. This is marked with a `ponytail:` comment.

## Audio (`FluidDirector`)

The input is eight octave-ish bands (`FluidEngine.bandBins`, 86 Hz to 11 kHz). Each band is
normalised to its own peak, floored at 30% of the loudest, then smoothed into bass, mid and treble.

The music only nudges the idle pour. The user judged the calm silent pacing the best look, and
beat-driven pours (one per 0.5 s, a tilt of up to 190) far too busy. Keep the music's reach this
small.

- **Pour.** A pour comes every 4 s. A beat (aubio's) or a kick can bring it early, but no sooner
  than 3 s after the last one, so pours land on the music without coming more often. They never
  overlap. A kick is the **raw** bass at 1.5× its half-second average; raw, because normalised
  bands read 1 on any steady level.
  - A pour lasts `0.6 + 0.3·bass` s on a wandering disc. It steps to the next palette colour every
    0.14 s, so it grows in rings.
  - Its source is `40 · (0.6 + 0.2·bass) · intensity`, and its cell share is `0.3 + 0.2·treble`.
  - The next pour continues the colour sequence.
- **Tilt.** Each pour picks a new random direction, and the slope eases toward it by the shorter
  way round at `0.25 + 0.1·mid` per second. It used to turn steadily, which read as a slow
  anticlockwise spin. The magnitude is
  `(40 + 20·mid) · intensity`.

## Palettes and settings

- **Presets** are `FluidPalette.all`: Ocean, Sunset, Galaxy, Pastel, Earth, Neon and Custom.
  - Colour 0 is the base coat.
  - Custom is five colours the user picks one by one (`fluid.customColors`, base coat first);
    `FluidPalette.all`'s Custom entry holds their defaults.
  - The preset is per view (`fluid.palette`), the cycle default is Manual Only, and arrow keys and
    the preset list step palettes.
- **Fluid Settings…** opens the panel. Its colour wells show the view's palette. Editing a colour
  of a preset copies that preset into Custom (`fluid.customColors`) and switches the view to
  Custom, so any palette can be the start of one's own. Palette and colours are disabled under
  the metals.
- **Finish** (`fluid.finish`): Plastic, Mercury or Aluminum.
- **Intensity** (`fluid.intensity`) has four settings: Subtle ×0.5, Normal ×1, Strong ×1.5 and
  Wild ×2. It scales the pours' source and the tilt.
- The custom colours, the finish and the intensity are global: a change posts `FluidEngine.settingsChanged` and
  every engine reloads.
- Reset All Visualization Preferences clears all three keys.

## Tests and the headless harness

- **`FluidRenderTests`** runs every palette offscreen at 640×360 with simulated 120 BPM music. It
  fails a palette that raises a GL error, or that leaves the canvas in its base coat (fewer than 1%
  of pixels away from the commonest colour).
  - `FLUID_RENDER_DIR=<dir>` writes a PNG every 30 frames.
  - `FLUID_SECONDS` sets the run; use 10–14 s to see ribbons form.
- **`FluidDirectorTests`** covers:
  - idle pours in silence;
  - a beat or a kick brings the next pour early, never inside 3 s;
  - rings step forward;
  - intensity scales the pour and the tilt;
  - palette ranges, and Custom built on its colour.

## Debugging a live defect

Read [`live-ui-testing`](../live-ui-testing/SKILL.md) first, then
`winamp-modern-skin-guide/reference/harness.md` § *Debugging a live defect*.

```bash
defaults write NullPlayer visualizationEngineType "NullPlayer-Fluid"
defaults write NullPlayer fluid.palette -int 2   # index into FluidPalette.all
skills/app-control/scripts/launch.sh aquamp -- -winampModernShowVisualization 1
```

- **A pass that fails to compile** logs under `GLProgram`'s label `FluidEngine <pass>`, and the
  engine reports itself unavailable.
- **Puddles that do not spread:** check the pour's `source`, and that the divergence pass gets
  `u_sources`.
- **Paint that piles into one edge:** check the tilt magnitude against the viscosity.
- **Muddy colours:** `advectPaint` has stopped renormalising `rg`.
