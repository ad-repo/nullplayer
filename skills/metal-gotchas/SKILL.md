---
name: metal-gotchas
description: Cross-cutting Metal pitfalls in NullPlayer's visualization code — command encoder ordering, render-to-texture y-flip, blits into a framebufferOnly drawable, Metal validation, shader availability checks, and the AudioEngine spectrum coalescing pattern that fixes Classic/Spectrum bar stuttering. Use when writing Metal pipelines or chasing visualizer jitter/crash bugs.
---

# Metal Gotchas

Cross-cutting Metal pitfalls that have bitten the visualization stack. Mode-specific shader details live in [gpu-vis-modes](../gpu-vis-modes/SKILL.md).

## Metal Command Encoders — guard the pipeline BEFORE the encoder

Never use `if let enc = cb.makeRenderCommandEncoder(...), let pl = pipeline { ... }` — if `pipeline` is nil the encoder is created but never ended, leaving the command buffer in an invalid state and causing a Metal API violation crash on `commit()`. Always guard the pipeline **before** creating the encoder:

```swift
// WRONG — encoder created but never ended if pipeline is nil:
if let enc = cb.makeRenderCommandEncoder(descriptor: rpd), let pl = pipeline {
    enc.setRenderPipelineState(pl)
    enc.endEncoding()
}
cb.commit()  // Crashes!

// CORRECT — guard pipeline first, then create encoder:
guard let pl = pipeline else { inFlightSemaphore.signal(); return }
if let enc = cb.makeRenderCommandEncoder(descriptor: rpd) {
    enc.setRenderPipelineState(pl)
    enc.endEncoding()
}
cb.commit()
```

## Wrap CVDisplayLink render callbacks in `autoreleasepool`

A `CVDisplayLink` callback runs on a dedicated thread with **no run loop**, so nothing pushes/pops the top-level autorelease pool between frames. Any autoreleased object the render path creates — Metal `nextDrawable()`, command buffers, render/blit encoders and their backing textures — is placed in that thread's pool page and **never freed**. Left running, the process leaks unbounded (multiple GB over hours/days with a visualization window open). `leaks` reports almost nothing because the objects are still referenced by the undrained pool.

Always wrap the per-frame render call inside the callback:

```swift
let callback: CVDisplayLinkOutputCallback = { _, _, _, _, _, context in
    guard let view = /* resolve weak view */ else { return kCVReturnSuccess }
    autoreleasepool {          // REQUIRED — no pool drains on this thread
        view.render()
    }
    return kCVReturnSuccess
}
```

This applies to both `SpectrumAnalyzerView` (Metal) and `VisualizationGLView` (OpenGL). Pure GL calls allocate few autoreleased objects, but the port bridges and any Foundation temporaries still leak without the pool, so wrap both. `MTKView`-driven paths (e.g. `SpectrogramPaneView`) draw on the main thread, whose run loop already drains a pool, so they don't need this.

## A blit into the drawable needs `framebufferOnly = false`

A `CAMetalLayer`'s drawables are `framebufferOnly` by default: a render pass may draw into them, and a
blit (`copy(from:to:)`) may not. Metal validation rejects the blit ("destinationTexture must not be a
framebufferOnly texture") and the debug layer aborts on it. Normal runs on the tested machine showed no
visible fault, but Apple prohibits the copy, ignored validation errors can cause undefined behavior, and
other hardware or drivers may fault. Set `metalLayer.framebufferOnly = false` for a
mode that copies into the drawable, and only while that mode is on, so the other modes keep the
framebufferOnly layer: with it off for every mode, Fire's CPU use rose from about 21.0% to 22.7% (measured
2026-12-24, Apple Silicon). `SpectrumAnalyzerView.syncFramebufferOnly()` is the example (vis_classic, and a marble's `FrameTap`).
**One function sets it, for every reason to copy, under `dataLock`**: the render thread and the main thread both call it, and
the check and the write must not interleave. A second writer that knew only of the tap closed the layer after each frame, and
vis_classic, which skips a closed drawable, stood still after its first (1.2.0). `SpectrumAnalyzerLayerTests` holds it.

A drawable vended before the switch keeps the old setting, so check `drawable.texture.isFramebufferOnly`
before the blit and skip that frame.

**Run Metal's validation on any new or changed Metal path**; it is what found this:

- `MTL_DEBUG_LAYER=1` aborts on the first violation, with the call in the crash report.
- Adding `MTL_DEBUG_LAYER_ERROR_MODE=nslog` logs each violation and carries on.

## Metal Render-to-Texture UV Y-Flip

When doing multi-pass rendering (pass A writes to an intermediate texture, pass B samples that texture), the intermediate texture is stored with `y=0` at the **top** (Metal render-target convention). But the fullscreen-quad vertex shader maps `in.uv.y=0` to the **bottom** of the screen (NDC `y=-1`). So pass B must flip y when sampling:

```metal
float2(in.uv.x, 1.0 - in.uv.y)
```

Failing to flip produces an upside-down result. Example: `FlameShaders.metal` `flame_blur_v` uses `baseUV = float2(in.uv.x, 1.0 - in.uv.y)` to read the horizontal-blur intermediate texture correctly.

## Spectrum Shader Availability

Use `SpectrumAnalyzerView.isShaderAvailable(for:)` to check if a mode's shader file exists before switching to it. This static method works without a view instance and should be used when restoring modes from UserDefaults and when building menus. The instance method `isPipelineAvailable(for:)` checks the actual compiled pipeline and is used after `setupMetal()`.

## Spectrum Jitter / Bar Stuttering

**Symptom**: Classic and CPU Spectrum modes show jerky bar movement at startup or after cycling modes between windows.

**Root cause**: `AudioEngine` dispatched a new `DispatchQueue.main.async` block every audio tap (~60 Hz). During busy main-thread periods (mode switching, window ordering, UserDefaults writes), these backed up in the queue. When the backlog cleared, multiple blocks fired in rapid succession, causing bars to jump.

**Fix**: `AudioEngine` now uses the same coalescing pattern as `StreamingAudioPlayer` — a `pendingSpectrumUpdate` flag ensures at most one dispatch is ever queued, while `latestRawSpectrum` always holds the freshest frame so data is never lost. On the main thread the pending block reads `latestRawSpectrum` and posts the notification once, then clears the flag.

**Why CPU Spectrum is more sensitive**: the Metal analyzer modes (Classic/Enhanced/Ultra) ease every rise over a few frames, which absorbs rapid-fire updates visually. The main window's CPU Spectrum has no equivalent damping, so burst updates are directly visible as bar jumps.

## Metal Default Colors

When adding a metal-family fallback skin or metal-only drawing path, do not leave palette fields nil if the modern default is bright or saturated. Missing `timeColor`, `dataColor`, `warning`, or EQ colors will fall back to the modern neon defaults, which can make metal text or traces disappear against the brushed background.

Recommended pattern:

- Set metal-family fallback text to dark neutral values
- Use muted graphite or steel fills for control wells and transport buttons
- Choose a waveform/trace color with enough contrast to remain visible on black or near-black background fills
