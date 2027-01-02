---
name: spectrum-analyzer-window
description: The dedicated Metal-based spectrum analyzer window — 84-bar mode list, window geometry, docking behavior, the shared smoothed analyzer curve drawn by Classic/Enhanced/Ultra, vis_classic exact mode and its waveform demand. Use when modifying the spectrum window chrome, mode list, controls, or analyzer curve.
---

# Spectrum Analyzer Window

Dedicated Metal-based spectrum analyzer providing larger, more detailed view than the main window's 19-bar analyzer. Two implementations (classic/modern UI modes) both embed `SpectrumAnalyzerView`. For per-mode shader internals see [gpu-vis-modes](../gpu-vis-modes/SKILL.md).

## Accessing

- **Click** the spectrum analyzer display in the main window
- Context Menu → Spectrum Analyzer
- Window menu → Spectrum Analyzer

## Features

- **Bar Count**: 84 bars (vs 19 in main window)
- **Rendering**: Metal GPU shaders at 60Hz
- **Window Geometry**: default 275×116 at 1×; supports horizontal + vertical stretching with skin minimum size constraints
- **Color Source**: skin's `viscolor.txt`: `Skin.spectrumBarColors` (its 16 bar rows, which the file lists top down, from the bottom up) for the bars, `spectrumPeakColor` (line 23) for the peak caps. Under a `.wal` / `.wmz` skin,
  `SpectrumView.applyHostedSpectrumColors` sets `spectrumColors` to
  `SkinnedSurfaceStyle.visualizationRamp()` (24 steps, dim text → current text) — at setup, from
  `applyPalette` and on `.hostedSurfaceStyleDidChange`; nil returns to the Classic skin's. Applied at setup
  because a `.wmz` window opened after the palette resolved gets neither of the other two. vis_classic
  ignores `spectrumColors`: its skin match is a profile choice (`vis-classic-guide` §7).

## Docking

Participates in the docking system with Main, EQ, and Playlist:
- Docks and moves with the window group
- Opens below the current vertical stack
- State saved with "Save State on Quit"

## Quality Modes

Classic's defaults are written by a reset and a switch into Classic; a Classic launch writes only
keys never saved before (a fresh install), and a Classic skin pick writes none, so a mode or profile
picked in Classic survives both (`WindowManager.seedClassicVisualizationDefaults`).

| Mode | Description |
|------|-------------|
| **Classic** | Soft rounded bars (`barCount`) in a continuous gradient of the skin palette, thin gliding peak caps (fallback when no mode is saved) |
| **Enhanced** | Filled flowing curve with a glowing crest line (mint → periwinkle across frequency) and a faint peak trace |
| **Ultra** | Dense rounded bars (rose → violet → blue → cyan across frequency) with bloom and floating peak caps, standing on the window's bottom edge |
| **Fire** | GPU fire simulation with audio-reactive flame tongues (4 color styles) |
| **JWST** | Deep space flythrough with 3D star field, JWST diffraction flares |
| **Lightning** | GPU lightning storm with fractal bolts mapped to spectrum peaks (8 color schemes) |
| **Matrix** | Falling digital rain with procedural glyphs (5 color schemes, 2 intensity presets) |
| **Snow** | Layered procedural snowfall with spectrum-shaped density, gusting drift, soft atmospheric haze |
| **EKG** | Oscilloscope-style ECG monitor with phosphor trace, medical grid, scan glow; pure peak detector — each audio onset fires one QRS, height = peak prominence |
| **vis_classic** | Exact-port vis_classic analyzer core with profile-compatible INI behavior (Classic UI default, profile "Purple Neon") |

## Switching Modes

- **Double-click** the spectrum window to cycle through modes
- **Right-click** → Mode to select specific mode
- **Left/Right arrows**: cycle flame/lightning/matrix styles (or prev/next profile in `vis_classic`)
- **[ / ]**: previous/next profile in `vis_classic`

## Spectrum Analyzer Curve

Classic, Enhanced and Ultra draw one curve: `AnalyzerCurve` (`Visualization/AnalyzerCurve.swift`, a
value type the view advances under `dataLock` each frame) keeps 128 `levels` and their `peaks`, and
each mode is a single fullscreen fragment shader that samples them with Catmull-Rom — so bar count
is a shader decision, not CPU state. Its motion is covered by `AnalyzerCurveTests`.

- **Frequency mapping**: a cropped logarithmic range from 48 Hz (no frequency labels, so the deepest
  sub range gets no columns), low-bass taper from ~42 Hz (`shapedLevel`), then a 1-2-1 blur across
  neighbours to remove comb jitter.
- **Motion**: rises ease in (60 % of the gap per frame); falls are exponential with a per-frame
  retention of `0.70 + 0.45 × decayFactor` (Instant 0.70 … Smooth 0.95). Peaks hold 0.35 s, then
  fall under constant gravity.
- **Smoothness comes from sub-pixel edges**: every height is anti-aliased in the shader, so slow
  motion never steps. Don't quantize heights to rows — that is what made the old modes judder.
- **Palette**: Classic reads `renderColorPalette`, always exactly 24 entries (0 = bottom, 23 = top;
  `setRenderPalette` truncates or pads), the same convention as the main window's CPU renderer. Enhanced and Ultra carry fixed palettes.
- **Small views**: Ultra sizes caps to the view;
  Enhanced hides its peak trace below ~40 pt. Enhanced samples the curve 16 times per pixel for a
  true crest distance, so it is in the fullscreen contents-scale cap with the other heavy shaders.

## vis_classic Exact Mode and Waveform Demand

`vis_classic` exact mode consumes the shared 576-sample waveform notification stream (`.audioWaveform576DataUpdated`), not just generic spectrum data.

- `SpectrumAnalyzerView` registers a waveform consumer only while `qualityMode == .visClassicExact`
- The registration is tied to active rendering, so hidden/occluded analyzers do not keep the waveform side path alive
- This is separate from `spectrumConsumers` — do NOT merge the two demand signals when refactoring

For full vis_classic details (profile menus, persistence, keyboard controls, INI import/export) see [vis-classic-guide](../vis-classic-guide/SKILL.md).

## Responsiveness Modes

Bar fall speed:

| Mode | Retention | Feel |
|------|-----------|------|
| Instant | 0% | No smoothing |
| Snappy | 25% | Fast and punchy (default) |
| Balanced | 40% | Middle ground |
| Smooth | 55% | Original Winamp feel |

## Key Files

- `Windows/Spectrum/SpectrumWindowController.swift` — window controller (classic)
- `Windows/Spectrum/SpectrumView.swift` — container with classic chrome
- `Windows/ModernSpectrum/ModernSpectrumWindowController.swift` — window controller (modern)
- `Windows/ModernSpectrum/ModernSpectrumView.swift` — container with modern chrome
- `Visualization/SpectrumAnalyzerView.swift` — Metal rendering + vis_classic frame upload (shared)
- `Visualization/VisClassicBridge.swift` — Swift bridge to C vis_classic core
- `Sources/CVisClassicCore/` — portable C/C++ vis_classic core + C API
- `App/SpectrumWindowProviding.swift` — protocol abstracting classic/modern

## Debugging a live defect

Read **`skills/live-ui-testing`** before diagnosing anything that only reproduces on screen, and
`winamp-modern-skin-guide/reference/harness.md` § *Debugging a live defect*, the reference
implementation of that workflow. Launch with `skills/app-control/scripts/launch.sh <skin>`, drive the
Windows menu by pid, and capture the window with `winhelper capture` — measure the pixels drawn, not
the log line that says what should have been drawn.
