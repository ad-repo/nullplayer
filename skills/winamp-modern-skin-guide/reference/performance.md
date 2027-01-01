# Frame budget and repaint cost

Reference for the `winamp-modern-skin-guide` skill.

#### The frame budget: what repaints, and what it costs

A `.wal` scene is laid out in **skin pixels** and drawn through a scaled CTM — ×2 on Retina, more at
a larger UI Size. Two consequences dominate everything else about how this window performs, and
neither announces itself: a stutter, a lagging meter or a "heavy" UI is what you actually see.

1. **Nothing may resample the same artwork twice.** `CGContext.draw` re-filtered every bitmap in the
   window to the backing scale on *every frame*. Measured on Defix at 2×: 18.3 ms a frame, 6.7 of it
   in unnamed layers and 3.7 in the layout's own background. `WasabiSceneRenderer` now keeps each
   image pre-scaled at the size the context will put it on screen, so the per-frame draw is a blit —
   3.5 ms, with pixels identical to before (the same `.high` resample, kept rather than repeated).
   Crops are cached too: `CGImage.cropping(to:)` allocates a *fresh* image per call, so a bitmap-font
   glyph or an animation frame had a new identity every frame and missed every cache keyed on it.
2. **Only what moved may be invalidated.** A single `needsDisplay = true` on a periodic path silently
   defeats every targeted repaint in the window. The one that caused Defix's choppy cassette was
   `updateTime`, which runs at the audio engine's 10 Hz clock: three full-window repaints for every
   ten frames of a 30 Hz animation, on the same thread. The rule is that a periodic update names its
   own rects — `updateTime` the objects the renderer draws from `host.currentTime` (a
   `display="time"` readout, a `seek` slider, a seek `progressgrid`), `updateSpectrum` the `<vis>`
   and `<eqvis>` boxes, the animation clock the animating and FX rects. A readout a *script*
   maintains is not in any of those sets and does not need to be: it repaints through
   a graph change (`ScriptChange.graph`) when the script writes it, which is when it changes.

Everything derived from the scene is cached and dropped together (`invalidateRectCaches`), and the
renderer memoizes its scene walk against the graph's own `mutationGeneration`. A node's **geometry**
is a function of the graph; its **bitmap** is not — play/pause artwork, the shuffle and repeat lamps,
the EQ buttons and every `cfgattrib` switch are resolved from the host and the config store, so a
memoized node has its image re-resolved on the way out.

#### The visualization has a clock of its own, because the audio's rate is not a frame rate (B51)

The `<vis>` boxes used to repaint only when a spectrum notification arrived. That sounds like the
right beat and is not: `AudioEngine` taps `mixerNode` with a **2048-frame buffer**, so one arrives
about every 46 ms and everything in a `<vis>` moved at **21 fps** however fast the display ran. The
1/60 throttle in `updateSpectrum` never had anything to throttle.

`WinampModernMainView` now runs its own clock, invalidating **only the vis rects**:

- **60 Hz when a `mode="2"` box is on screen** — the scope has a genuinely new 576-sample chunk every
  13 ms, and below 60 the trace visibly steps.
- **30 Hz otherwise.** An analyzer's bands only change at the FFT's ~21 Hz; frames past 30 animate
  nothing but falloff between two identical sets of bars.
- **No repaints while the window is occluded**; the timer keeps running (~0.5%) so the idle check
  still retires it.
- **It stops itself** once the audio is quiet and no bar or cap is still falling, so an idle player
  pays nothing — stricter than the old path, which re-entered on every notification.

**What that costs, measured** (`sample`, Big Bento Modern, playing, scope visible): a vis-rect repaint
is ~4 ms, so 60 Hz is ~16–24% of a core against ~8% at 21 fps. Drawing the scope itself is **7 samples
out of 3744** — the visualization is never the cost; what the repaint drags with it is.

And what it dragged with it named a bigger problem, fixed as **B52** below: in the same trace
`layout()` was ~10% of a core, **345 of its 369 samples in `browserNodes()` → `layoutNodes()` →
`append`**. The general rule it taught: before spending frames, check whether the frame is expensive
because of what you are drawing or because a cache upstream is never surviving.

#### A cache nobody trusted: 460 discarded scenes a second (B52, 2026-08-26)

The memoized scene and layout walks were being thrown away ~460 times a second on Big Bento Modern
while a track played. The report blamed `mutationGeneration` — something must be bumping it every
frame — and that was the smaller half. `WINAMP_MODERN_MUTATION_TRACE=1`, which prints writes **and
re-solves** in the same line, found two mechanisms and neither was a script writing per frame:

1. **`tickTargetAnimation` notified on every tick.** The target animation (`setTargetA` +
   `gotoTarget`) runs at 60 Hz per animating object and called `notifyGraphDidMutate()` each time —
   a whole-window `needsLayout` + `needsDisplay` — **whether or not the tick changed anything.** It
   writes rounded integers, so most ticks of a slow fade write the value the object already has.
   Big Bento rotates 17 `Bento:InfoLine` rows through a target-alpha fade that never stops while a
   track is loaded, so the skin sits in that state permanently. It now notifies only when a write
   landed, and an **alpha-only** tick takes the object-targeted repaint seam
   (`requestRepaint(for:)`) instead of a relayout.
2. **`invalidateRectCaches()` dropped the renderer's scene by hand**, on every notification, times
   every container window the notification fans out to — plus `updateAnimationTimer()` on the way
   past. That cache is keyed on the graph's own generation: a mutation invalidates it *without being
   told*, and a non-mutation must not. The drop is gone; the inputs the generation genuinely cannot
   see keep explicit calls (layout switch, resize, theme, playback state, UI Size).

Alongside them, `alpha` was given its own exemption. `append` reads it only as `inheritedAlpha`, the
multiplier handed down the tree, so it moves `mutationGeneration` but not **`sceneGeneration`**, and
`sceneNodes()` re-resolves the product over the cached nodes on the way out — the same trick
`withRefreshedBitmapID` already used for host-resolved artwork. Anything else that stops moving that
counter has to be provably invisible to `append`: `visible` decides membership, `image` and `text`
can size an object, and an unrecognised attribute is not assumed harmless.

Measured with `sample`, Big Bento Modern playing with the **scope** visible (`drawOscilloscope`
non-zero, which is the check that it was not the analyzer — two different clocks):

| main thread | before | after |
|---|---|---|
| `WinampModernMainView.layout()` | 9.9% | 1.3% |
| its `layoutNodes()` → `append` re-solve | 9.2% | 0.9% |

`renderer.draw` is untouched by this and is now the largest cost in the window — that is B51's vis
clock repainting, not a cache miss.

#### Profile the process, don't reason about the frame (2026-08-24)

`WINAMP_MODERN_RENDER_TIME` measures **`renderer.draw` and nothing else**. A report of "1–2 fps" was
chased through the draw path twice before anyone sampled the app, and the two largest costs were not
in `draw` at all. One command answers it:

```sh
sample $(pgrep -f '.build/arm64-apple-macosx/debug/NullPlayer') 6 -file /tmp/np-sample.txt
```

Read the **Main Thread** tree, aggregate the `(in NullPlayer)` frames by subtree cost, and note the
idle share: the profile that named these two showed the app **43% busy**, which is already the answer
to "is it CPU-bound?" — it was not, and the remaining question was why each repaint cost so much.
Two full graph walks were hiding in plain sight:

- **`WasabiObjectGraph.objects(xmlID:)` scanned every object and sorted the result, per call.** It is
  on the playback tick (`updateTime` looks up `HiddenVolume`), so on a skin with a few thousand
  objects it was ~10% of the app's entire busy time in one lookup. Now a lazily built id index,
  dropped in `makeObject`, `discardSubtree`, and on a script writing `id`.
- **`layoutNodes()` had no cache**, and `resolvedGeometry(of:)` goes through it — which is what
  answers every `getWidth`/`getLeft`/`getGuiW` a script asks. One event reading its own layout a few
  dozen times walked the whole graph a few dozen times, and `browserNodes()` re-walked it on every
  `layout()` pass on top. Now memoized on the same generation+canvas key `sceneNodes()` uses, and
  cleared with it in `invalidateSceneCache()`.

#### Four ways to pay full price for nothing (Big Bento Modern, 2026-08-24)

Measured at `RENDER_TIME_SCALE=2` on Big Bento Modern's main window: **238 ms/frame → 37 ms/frame**.
Each of these is a general renderer defect that one heavy skin made visible.

| Fix | ms/frame |
|---|---|
| before | 238 |
| skip fully-transparent draws | 146 |
| prescale cap large enough for window-sized art | 37 |
| native tiling; spectrum bounded to the display rate | 37 |

1. **`alpha="0"` was drawn, not skipped.** The renderer set `alpha(0)` on the context and composited
   anyway. Big Bento lays `<layer id="player.resizer.disable" move="1" alpha="0">` over its **entire**
   1526×868 window as a mousetrap: that one invisible layer cost **42.8 ms/frame**, and `focus.dummy`
   another **42.0**. `draw(_:in:pressed:hovered:)` now returns early when the effective alpha
   (object × inherited) is zero. Alpha is read per frame, so an object fading in resumes drawing the
   moment it is no longer transparent.
2. **The prescale cache had a cap smaller than a window.** `maximumPrescaledPixels` was 4 M px; a
   full-window background at 2× is 5.3 M, so the entries that matter most missed the cache and were
   `.high`-resampled *every frame*. `grid#-` went 60.5 → 7.0 ms, `two.frame.2.center` 30.4 → 2.2. The
   cap is now 16.7 M (4096², a window at 4× UI Size) and the total budget 25 M px (~100 MB). **Both
   numbers are a memory/time trade, not a constant of nature** — at 50 M it measured 34 ms instead of
   37, which was not judged worth another 100 MB.
3. **`drawTiled` blitted one tile at a time**, up to 8192 `drawImage` calls per frame. It is now a
   single `CGContext.draw(_:in:byTiling:)`; the tiling axes are chosen by the size of the rect handed
   to it, so an axis that should *stretch* gets the frame's full extent and its repeats fall outside
   the clip. **The y-flip has to be applied here too** — tiling straight through drew every tiled
   background upside down across 20 corpus skins, which the sweep caught and nothing else would have.
4. **`updateSpectrum` ran at the audio block rate (~75 Hz).** Every delivery that invalidates a box
   costs a scene traversal, because `draw(_:)` repaints the whole tree clipped to the dirty rect. Big
   Bento shows **six** `<vis>` boxes once its player pane is wide enough, so the moment its splitter
   became draggable the analyzer began asking for 75 repaints a second of a 238 ms scene. Now bounded
   to 60 Hz; a frame the display was never going to show costs nothing to drop.

**Was the biggest thing inside `draw`:** text. `drawText` was 339 of 1148 draw samples, with
`WasabiResourceCache.font(identifier:size:traits:)` alone at 96 — an `NSAttributedString` attribute
dictionary was built and `NSString.draw` entered per string, per frame, and the embedded playlist did
it per row. The font lookup is fixed by B103 and the drawing by *The drawing half of `drawText`*
below.

**Sweep note:** the tiling rewrite leaves 12 of 288 corpus images differing by **maxdelta = 1** — one
LSB, from a single native tiling pass rounding differently than N individually-rounded blits. Diff in
RGB and check the magnitude before calling that a regression.

The main thread still carries what genuinely belongs to it: MAKI timer ticks and the interpreter (the
VM and the graph are single-threaded by construction), and the warp's pixel loop inside `draw` for a
mesh that genuinely bends. Every corpus FX layer is a rotation, which B152 took off the pixel loop
entirely (*A rotation needs no resample* below). Both are measured, bounded and comfortably inside
the frame. What is *not* allowed there is arithmetic that could have happened elsewhere:
`BlockLevelMeter` and `PeppyMeterLevelModel` both measure on the audio-posting thread and hop
two doubles, and the FX mesh is evaluated by the animation clock before it invalidates rather than by
the paint that follows.


#### Big Bento Modern's 30 ms frame is a *repaint*, not a frame rate (2026-09-02)

`WINAMP_MODERN_RENDER_TIME` reports **30.3 ms/frame** for `main/normal` at `RENDER_TIME_SCALE=2`
(10.5 at 1×), six times cPro Bento's. That number is real and it is not a performance problem, and
the difference is worth understanding before anyone spends a day on it — this section exists because
someone already did.

**The running app, in the same skin, is nearly idle.** Release build, playing, window frontmost and
unoccluded at 1400×850:

| main thread | |
|---|---:|
| busy | **23.7%** |
| `WinampModernMainView.draw` | 16.0% |
| `drawVisualization` (of which `drawAnalyzer` 3.7%) | 5.6% |
| `drawText` | 3.3% |
| `CGContextDrawImage` | **0.8%** |

`RENDER_TIME` draws the **whole scene** every iteration. The app does not: B51's vis clock and B52's
targeted invalidation mean a steady-state frame repaints the vis rects and the readouts, not 198
nodes. So the benchmark answers *"what does a full repaint cost?"* — the price of a resize, a layout
switch or a theme change — and the profiler answers *"is this thread the constraint?"*. They are
different questions and the second one is the one users feel. **Do not tune against `RENDER_TIME`
without sampling the app first.**

**What the full repaint is made of,** for when a resize does feel slow (headless, scale 2):
`CGContextDrawImage` **75%** — `ripc_` → `argb32`, plain CPU compositing — with `drawGrid` 30% of the
thread inside it, `drawText` 4.9%, and the pre-scale cache healthy at 1% (`prescaled` 1.08%,
`resized` 0.83%; it is not re-resampling anything).

Two things that make the arithmetic misleading:

- **Overdraw is 1.33×, not 4.3×.** Count every bitmap-bearing node and Big Bento appears to paint the
  window 4.31 times over, with three near-full-window background layers stacked. Eighteen of those
  nodes carry `alpha=0` — 2.98× of window area — and the renderer already skips them. Only nodes with
  `alpha > 0` are composited, and those come to **1.33×**. There is no occlusion problem to fix here.
- **Per-pixel cost varies ~25× between an opaque copy and a translucent blend**, so area is not a
  proxy for cost. `window.background.center` is a 10×6 crop stretched over 1526×845 and opaque:
  5.16 M device pixels in **1.57 ms** (~3.3 Gpx/s). `shade.left` is a 500×500 RGBA crop of
  `shades.png` drawn into 500×178 with real alpha: 356 K device pixels in **2.64 ms**
  (~135 Mpx/s). The five `shade.*` overlays are ~4% of the painted pixels and ~31% of the frame.

**A hypothesis worth recording because it was wrong:** the pre-scale cache flushes *entirely*
(`prescaledCache.removeAll()`) when `maximumPrescaledCachePixels` is exceeded, which looks exactly
like per-frame thrash on a window this size. Raising the budget 32× moved the frame from 30.28 ms to
**29.86 ms**. Not it — and one `sed` and one test run is what that cost to find out, against an
afternoon of reasoning.

**What is genuinely still redone per frame,** both found in the release profile and both *deliberately
not fixed* — they are the B103–B106 defect class but an order of magnitude smaller than the items
that pass reached, and the thread is 23.7% busy:

- `WasabiVisStyle.decode(attributes:color:)` — **1.71%**. The visualizer's style is parsed out of XML
  attributes on every frame.
- `WasabiTextMetrics.digitCell` — inside `clockRun`'s **1.25%**. It measures all ten digits with
  uncached `NSString.size(withAttributes:)` calls, per clock object, per frame. It is a `static func`,
  so it cannot reach the instance-level width memo B106 added.

One more was measured beside them and is a **visual decision rather than a free win**, which is why
it is recorded here and not scheduled: every blit runs through the **16-bit float** pipeline
(`ripc_DrawImage` → `RGBAf16_image` → `RGBAf16_sample_RGBAf_inner`, plus
`vCGCompositePixelShape_ARGB16F_vec`), ~7% on cPro Bento. Nothing in the app sets `contentsFormat`,
`colorSpace` or a depth limit, so that is the system default on a wide-gamut display. Skin art is
8-bit PNG and `RGBA8Uint` would be lossless *for the artwork* — but the renderer also synthesizes
gradients (`$gradient`), which could band. Measure and look at it before adopting.

Fixing both would plausibly move 23.7% to ~20%, which nobody can perceive. Take them if you are in
these files anyway; do not schedule them.

#### Profile the build the user runs (2026-09-01)

A cPro report — "the skins feel slower, low fps, not smooth" — was chased through five rounds of
optimization on a **debug** build. The first four found real defects; the fifth was chasing an
artifact, and the measurement that would have said so cost ten minutes and was run last.

Main-thread **busy** fraction, cPro Bento with the drawer visualization up and audio playing:

| build | busy | idle |
|---|---:|---:|
| debug, before | 98.6% | 1.4% |
| debug, after the fixes below | 94.4% | 5.6% |
| **release, same tree** | **60.7%** | **39.3%** |

The split that matters is **algorithmic vs. merely hot**. A table rebuilt per call, a `CharacterSet`
built per character, a CoreText pass re-answering a constant — the optimizer fixes none of those, and
they are worth fixing from a debug profile alone. Ordinary code executed often is the opposite: that
is where debug-vs-release decides whether there is a problem at all. Once the named defects are gone
and what is left is `draw` and the interpreter doing genuine work, **stop and measure release** before
spending another round.

Two instrument traps this session hit, both worth knowing:

- **`WINAMP_MODERN_VIS_STALL` is `#if DEBUG`.** A release run reports zero stalls whether or not any
  occurred. A silent instrument is "not running" until proven otherwise.
- **`sample` aggregation must not sum a recursive symbol.** Counting every frame that carries a name
  counts each level of a recursion separately: `append` read as **73%** of the main thread against a
  true **12.2%**, and `normalize` as 28.3% against 14.6%. Inclusive share counts only the *outermost*
  occurrence on each stack. Substring matching is unsafe for the same reason —
  `refreshWaveformDemand` also appears as `closure #4 in …` and `partial apply for closure #4 in …`
  on the same stack. The cross-build metric that does work is the busy fraction: leaf frames in
  `mach_msg2_trap` / `semaphore_wait` / `__psynch_cvwait` are idle, everything else is busy.

#### Five tables rebuilt per call (B103–B106, 2026-09-01)

All found by `sample` on cPro, whose graph — ClassicPro engine + CentroSUI + tabs + widgets + drawer —
is the corpus's largest. **None of the defects is cPro-specific; the reach is.** Each cost is per
object or per call, so the skin with the most objects is where an invisible cost becomes the profile.

| where | what | share |
|---|---|---:|
| `WinampModernScriptRuntime.signature(for:classGUID:)` | its 311-entry table was a **local**, rebuilt on every method invocation the interpreter makes; the class GUID was canonicalized five times in one call | 10.4% → 0.4% |
| `MakiClassGUID.canonical` | `index(_:offsetBy:)` from the start per byte pair, 16 substrings and a join: O(n²) and ~20 allocations for a 32-character constant | 5.1% → 0.3% |
| `WasabiTextMetrics.font` | cached the raw `CGFont` only, so `CTFontCreateWithGraphicsFont`, the trait conversion and the `NSFontManager`/CoreText descriptor match ran per string, per frame | 5.7% → 1.2% |
| `WalResourceRegistry.resolved` | `String.folding(options:locale:)` — a full ICU pass — per resource id, per frame, plus a `Set` allocated for a cycle guard most lookups never need | 3.4% → 0.6% |
| `WinampModernComponentRegistry.normalize` | built `CharacterSet(charactersIn:)` **inside** its filter closure, so CoreFoundation sorted a string and freed it once per character | 14.6% → 0.0% |
| `WinampModernConfiguration.safeComponent` | rebuilt `CharacterSet.alphanumerics.union(_:)` per call — that union materializes Unicode bitmap planes — twice per `storageKey`, one `storageKey` per config read | 2.5% → 0.2% |

**A `CharacterSet` built inside a frequently-called function is the recurring trap here** — two
independent instances in one profile. `CharacterSet.alphanumerics.union(_:)` and
`CharacterSet(charactersIn:)` are both allocating constructors, not constants.

Two structural fixes alongside them:

- **`refreshWaveformDemand` walked `allObjectsUnordered` twice**, asking `componentKind(of:)` about
  every object for two booleans. One pass answers both. With `surfaceID(of:)` now memoized on the
  object — dropped by `setAttribute` for the five attributes it reads, and stamped with a new graph
  `structureGeneration` so a reparent invalidates a subtree at once — the whole gate went
  **32.8% → 1.7%**.
- **`autoWidth(of:)` is reached from `append`**, so every `<text>` sized from its own content was
  measured with a full CoreText typesetting pass on every scene rebuild.
  `WasabiTextMetrics.measuredWidth(of:font:)` memoizes it. Applied only to the two sites that measure
  with exactly `[.font:]`, which is what makes the key provably complete.

#### The drawing half of `drawText` (2026-09-02)

Done, and it wanted the sweep rather than a careful reading — a careful reading got the vertical
arithmetic wrong twice.

Text now draws from **cached CoreText lines**. `WasabiTextMetrics.line(for:font:)` holds them beside
the B106 width memo, built **colourless** (`kCTForegroundColorFromContextAttributeName`) with the
colour set on the context, so a playlist row does not get one cached line per selection state. Three
of `drawText`'s four branches take it — ticker, clock cells, general non-wrapping — plus
`drawFlippedText`, the per-row playlist path. Ahead of that, four tables that were rebuilt per call
became memos or `static let`s: the attribute dictionary (keyed on font, colour, alignment and
line-break mode), `drawBitmapText`'s glyph table, the two clock-cell paragraph styles — which were
computed *properties*, so a seconds field allocated one per cell per frame — and `drawText`'s own
`measured`, which joins the B106 width memo now that the memo's key is established as complete
rather than believed.

**Every horizontal origin is unchanged.** They already were origins, computed from `measured` and
`cell.width`, so cPro2's 4px tuck and Big Bento's clock columns keep the exact arithmetic they had.
The change is only *how* the glyphs reach the screen.

**The baseline formula, which is the whole of the vertical arithmetic:**

```swift
baseline = drawFrame.maxY - NSLayoutManager().defaultBaselineOffset(for: font)   // cached per font
```

drawn **inside the local flip `drawText` already establishes**. Two things reading got wrong and a
pixel comparison settled (`WinampModernTextDrawingTests`):

- **The flip stays.** CoreText draws upright in a y-up space, and the scene's own transform is
  top-origin — so `drawText`'s mirror is what *makes* it y-up, not something to undo. Dropping it
  draws every string mirrored, and a mirrored `Ayg|H` has almost the same ink bounding box as an
  upright one. Only a pixel comparison sees it; an ink-box assertion passes.
- **The offset is TextKit's, not the font's.** Not `ascender`: at 8pt all four faces tested want 8
  while their ascenders run 6.03…7.73, and Helvetica at 17.6pt wants 18 against an ascender of
  13.55. `defaultBaselineOffset(for:)` — what AppKit's own drawing asks — agrees exactly everywhere.

**What `NSString.draw`'s rect provided besides layout,** and what became of each half:

| the rect did | now |
|---|---|
| scissored **vertically** at `drawFrame` | an explicit clip, inside the mirror. Load-bearing: a 24pt line in a 16px box differs by ~350 pixels without it |
| scissored each **clock cell** at its own cell (`.byClipping` was set for this) | an explicit per-cell clip |
| scissored **horizontally** | *deliberately not restored.* The rect was only ever widened to `max(drawFrame.width, measured)` to defeat it — B87's widened context clip was always meant to be the bound. The widening is gone |

**Two branches keep `NSString.draw`, and both say why in the code.** The **wrapping** branch: the
rect *is* the line-breaking width and `boundingRect` on the same attributes decides the block's
height, so replacing it means re-implementing line breaking to keep draw and measure agreeing, for a
case that is rare and never in a per-row loop. And **a `drawFlippedText` row too long for its
column**: `.byTruncatingTail` is not just a cut — AppKit tightens inter-character spacing by up to
`tighteningFactorForTruncation` (0.05) before truncating, and a `CTLine` reproduces the cut and not
the tightening. Measured against `NSString.draw`, the first dozen columns of an over-long row match
to the byte and the rest diverge steadily, ~85% of the ink.

**Measured** (`WINAMP_MODERN_RENDER_TIME=60 WINAMP_MODERN_RENDER_TIME_SCALE=2`, three runs after,
spread ≤1%):

| layout | before | after |
|---|---:|---:|
| cPro Bento `main/normal` | 5.51 ms/frame | **5.06–5.11** (−8%) |
| cPro Bento `notifier/normal` | 0.53 | **0.31** (−41%) |
| cPro Bento `widgets.manager/normal` | 1.25 | **1.07** (−14%) |
| Big Bento Modern `main/normal` | 30.47 | 30.14–30.32 (−0.7%, at the edge of noise) |

Big Bento Modern's main layout is the honest caveat: it is 30 ms/frame and text is not what it is
spending it on. Reach for the next win there elsewhere.

**In the build the user runs** (release, cPro Bento, drawer visualization up, playing, `sample` 10 s,
7802 main-thread samples). No release *baseline* was captured before the change, so these are shares
of the state after it, read by the outermost occurrence of each symbol — the headless table above is
the controlled before/after:

| main thread | share |
|---|---:|
| busy | 51.5% |
| `WinampModernMainView.draw` | 25.4% |
| `drawText` | **2.5%** |
| `drawSurfaceText` → `__NSStringDrawingEngine` | **3.2%** |
| `refreshLayerFXMeshes` | 1.8% |
| `textAttributes` / `measuredWidth` / `boundingRect` / `drawBitmapText` | 0.4 / 0.3 / 0.4 / 0.2% |

`drawCachedLine` and `CTLineDraw` do not appear (inlined, 1 sample) — the drawing half of `drawText`
has stopped being a cost.

**What that leaves, and it is worth naming:** *every one of those 3.2% samples is the
`drawFlippedText` truncation fallback*, reached from `drawPlaylistComponent` → `drawSurfaceText`.
Winamp draws a playlist row's title and its time into the **same** rect (`rowRect.insetBy(dx: 3)`,
one left-aligned and one right-aligned), so the title's box is the whole row and any title longer
than the row takes the exact-but-slow path. In a normally-filled playlist that is most rows, so
`drawFlippedText`'s conversion buys much less than its call count suggests.

Closing it means giving up the tightening: set `tighteningFactorForTruncation = 0` on that path and a
truncated `CTLine` matches exactly, at the cost of rows that AppKit currently squeezes to fit
truncating one character earlier instead. That is a visible change to the playlist and a decision to
take deliberately, not a free win — which is why it was not taken here.

**Sweep result** (`scripts/wal_render_sweep.sh`, all 69 archives then installed):
1993 of 1993 comparable
invariant lines identical, 585 of 590 PNGs byte-identical. The 5 that differ are antialiasing — two
skins (Formamp, K-jr, the latter shipped twice), at most 10 pixels each, at most **5/255**, with
every full-coverage and every empty pixel unchanged, so no glyph moved. The same residue shows in
the unit test on **Courier** alone, one or two pixels per string: AppKit's string drawing and a bare
`CTLineDraw` rasterize a glyph edge slightly differently. `CGContext`'s
`setShouldSubpixelQuantizePositions` closes it and is not in the public CoreGraphics headers, which
is not a trade worth making for one pixel of one face.

#### A hidden window still paints (B119, 2026-09-28)

A skin's scripts run whether or not their window is on screen, and **AppKit still displays an
ordered-out window that has been invalidated**. WMP11-BlueVU ships two VU meter containers, both
`default_visible="0"`. Its `vu.maki` runs a 10 ms timer that calls `fx_update()` on each needle, so
the *VU Meters Small* window, which nobody had opened, re-warped both needles ~100 times a second.
`nullplayer.about` and `Pledit` painted too, at ~100 and ~31 a second, all hidden.

`WinampModernMainView.isOnScreen` gates the two animation paths: the auxiliary repaint sink and
`repaintAnimatingObjects`. A window that is not visible records `repaintDeferredWhileHidden`, and
`occlusionDidChange` redraws it whole when it comes back. The value is **cached** from
`NSWindow.didChangeOcclusionStateNotification`. The first draft asked `window.occlusionState` on
every call, and at ~2,100 script notifications per second per view that one getter was **40%** of
the main thread, more than the paint it saved.

Release build, *VU Meters Large* open, a music file playing, hands off, 10 s `sample`, same binary
with an A/B switch:

| | before | after | cPro-Bento, same day |
|---|---|---|---|
| main-thread busy | 81.4% | **48.3%** | 31.8% |
| `drawWarped` | 21.9% | 17.2% | 0.0% |
| `CGDisplayListDrawInContextDelegate` | 19.0% | **0.0%** | 1.7% |

The CG paint B119 was filed against belonged to the hidden windows. What is left is the visible
meter, repainting at the skin's own ~100 Hz, which is under this display's 120 Hz, and the main
window's own full repaints. That remainder is B152.

**Minimizing an animating window is the live check for the catch-up path.** Set `AXMinimized` on
the window through System Events, addressed by pid. Its paint rate drops while it is minimized. After
restoring it, the rate should come back and two captures half a second apart should differ.

#### A beat meter repainted the whole player (B152, 2026-09-28)

`gotoframe` on an `<animatedlayer>` ended in `notifyObjectDidMutate`, which reached the main window's
change handler as a scene change: `invalidateRectCaches`, `needsLayout` and a whole-window `needsDisplay`. It did
that on every call, including a step to the frame the layer already showed. WMP11-BlueVU's
`beatvisualization.maki` steps 12 beat layers every 10 ms (six styles × left/right, five of the six
hidden), so the player repainted its whole area at the display's full 120 Hz whenever music played.
`frame` was already scene-neutral (B104), so the memoized scene survived. It was the notification
that was too big.

A step of an already-stopped layer now takes `requestRepaint(for:)`, the object-targeted seam the
alpha fade uses. An unchanged frame repaints nothing. Stopping a self-playing layer still takes the
full notification, because the animation clock's set changes. Alongside it, the main window's
`objectRepaintRequested` is scoped with `owns(object)`, as the auxiliary sink already was. An object
in another container has no geometry in the main scene, and `setNeedsDisplay(for:)` answers
that with a whole-window repaint.

Release, *VU Meters Large* open, music playing, hands off, same binary with an A/B switch,
`WINAMP_MODERN_PAINT_RATE=1` beside a 10 s `sample`:

| | before | after | cPro-Bento, B119's day |
|---|---|---|---|
| main-thread busy | 48.5% | **42.0%** | 31.8% |
| main window | 120 paints/s, 100% | 88 paints/s, **25%** | |
| `WinampModernMainView.draw` | 29.6% | 25.7% | |
| `drawWarped` | 16.0% | 18.0% | 0.0% |

The 25% is the beat meter's own box, which genuinely animates. What was left of the gap was the VU
needle warp in the meter window. The next section covers it.

#### A rotation needs no resample (B152, 2026-09-28)

WMP11-BlueVU's needles ask for a 10×10 grid and answer `fx_onGetPixelR` with `r + angle`. That is
a rotation about the layer's centre, and **a rotation is affine however fine the grid**. The
bilinear interpolation of an affine mesh *is* that affine map, so the per-pixel loop was computing,
pixel by pixel, what one Core Graphics draw does under a transform. `WasabiLayerFXMesh.affineSourceTransform`
fits the map from three corners and checks every vertex against it (to 1e-4 of the layer). If every
vertex fits and the mesh does not wrap, `drawWarped` draws the layer's own image through the
inverse map, clipped to its box. There is no pixel loop, no intermediate raster and no new
`CGImage` per frame. A mesh that bends, or one that wraps, still takes `resample` — **except a
wrapping rotation about the centre** (`isRotationAboutCentre`: affine, determinant 1, centre fixed),
which draws unwrapped here too (B345, 2026-10-31). Stargate's 444x440 glyph ring turns with
`fx_setWrap(1)`, and the resample sampled past the image edge from the opposite side, tiling the
corners the circle leaves empty with the ring's rim. A wrap that scrolls or scales still wraps
(`testAWrappingRotationAboutTheCentreIsNotTiled`).

It also draws **sharper**. The resample rasterized the warp at the layer's point size and then
scaled it up to the backing store. The transform draw samples the source once, at device
resolution.

Release, *VU Meters Large* open, music playing, hands off, 10 s `sample`, same binary with an
A/B switch, run twice each way:

| | resample | affine draw | cPro-Bento, same day |
|---|---|---|---|
| main-thread busy | 32.1%, 35.5% | **18.7%, 18.5%** | 24.7% |
| `drawWarped` | 18.3%, 20.0% | **0.1%, 0.0%** | 0.0% |
| `WinampModernMainView.draw` | 25.9%, 28.3% | 9.7%, 10.2% | 16.8% |

The meter window painted at ~100–110/s both ways, so the saving is per frame, not fewer frames.

**Defix's reels look still, and that is right.** Defix's `CasR` is a translucent tape pack with a
hub. The cassette artwork covers the hub, so only the rotationally symmetric pack shows through,
and an exact rotation of it changes no pixel. The resample's output did change frame to frame,
by up to 170/255 in a channel, but that was resampling shimmer, not motion. Tinting the transform
draw red, live, showed it landing on both reels and turning between captures. If a "still reel"
report comes in, check what the skin's own art covers before suspecting the warp.


#### A skin switch is one main-thread stall (2026-10-02)

Reported as "switching from one `.wal` to another shows the beachball under the loading animation".
`MenuActions.selectWinampModernSkin` → `loadWinampModernSkinInPlace` → `loadSkin(at:)` runs in one
block on the main thread. `SkinLoadingOverlay`'s bars keep moving because they are Core Animation in
the render server, but the app answers no event until the block returns, so macOS shows the spinning
cursor once it passes about 2 s.

**Measure the stall, not the profile.** A `sample` tree says where the time goes, but the beachball is
decided by the longest stretch the main thread could not answer. Time an Accessibility round trip:
`AXUIElementCopyAttributeValue(app, kAXWindowsAttribute)` is answered on the app's main thread, so
calling it back to back from a probe while the menu switch runs gives that stretch directly. Drive
the switch with `menu.applescript skin <pid> Modern <name>`, which returns at once, so the probe has
to be started first. Release, the user's 0.31.x code, playing:

| switch | before | after |
|---|---:|---:|
| Big Bento Modern → cPro Bento | 2.0–2.1 s | **0.5 s** |
| cPro Bento → Big Bento Modern | 3.0 s | **1.5 s** |

All three costs were repeated work, and debug showed them as clearly as release:

- **A `CIContext` per themed sprite.** `WasabiResourceCache.themed` built a new context for every
  bitmap a colour theme touches, and creating one costs far more than the colour matrix it runs:
  767 of 2758 debug samples. One shared static context fixed it. *Superseded 2026-12-31:* both are
  gone, and `WasabiGammaTransform.apply(to:)` does the tint with integer arithmetic and no `CIContext`.
- **A full layout per `setXmlParam`.** The origin read before each write (`reportedOrigin`) resolved
  the whole layout, and the write after it invalidated that layout again, so every param a script
  wrote at start-up rebuilt the scene, whatever its key. Only `applyContainerGeometry` uses the read,
  and only on a container or layout, so it is taken only for a geometry write on a window. Both
  `setXmlParam` and `resize()` write geometry through `writeGeometry`, which owns that snapshot, so
  no caller can take it for the wrong object. Pinned by
  `testOnlyAWindowsGeometryWriteReadsItsOriginFirst`.
- **A scene fingerprint per graph write.** `graphMayHaveMovedShadowOutline` walked the whole scene
  after every write to decide whether the drop shadow's outline moved. It was moved to the end of the
  runloop turn (`scheduleGraphSettle`, `WinampModernMainView+GraphSettle`), and on 2026-10-21 it went
  altogether: the shadow now reads the drawn frame's alpha (`rendering.md` § *The window's drop
  shadow*). The animation clock's check still settles there, because it walks the same scene while
  nothing in it animates. A write's cheap half (rect caches, `needsLayout`/`needsDisplay`) stays
  synchronous.

**What is left is legitimate.** In Big Bento Modern's remaining 1.5 s, half is the skin's own
start-up scripts, and two thirds of that is `layoutNodes()` rebuilt between a script's geometry
write and its next read (`getLeft`, `getWidth`) or the `onResize` settle after each event. Each one
answers a question about a layout that really changed. Going further means resolving the layout
incrementally rather than per scene, which is a change to the layout engine, not a cache.

#### A frame is recorded on the main thread and rasterized off it (2026-10-21)

The scene walk reads the live object graph, the host and the renderer's caches, and scripts mutate
all of them on the main thread, so the walk stays there. The pixels do not. The renderer draws into
a **`WasabiDrawList`** (`WinampModern/WasabiDrawList.swift`), which has `CGContext`'s method names
and records each call as a closure over the values it was handed (`CGImage`, `CGColor`, `CTLine`,
rects, copied paths). It tracks the CTM, the clip's device bounds and the interpolation quality
itself, so the renderer's reads (pixel snapping, prescale sizes, text clipping) answer as the replay
context would. Two escape hatches cover code that needs a real context: `drawWithAppKit` for
`NSString.draw` and Cava's `NSBezierPath`, which bind `NSGraphicsContext.current` on the replaying
thread, and `record` for a whole draw function (the host chrome's gloss frame). **A recorded closure
captures values, never the renderer or a `WasabiObject`**, or it races the next script tick.

`WinampModernCanvas` (`WinampModern/`) replays the list into the window's own bitmap on a per-view
serial queue. `WinampModernFrames` (`Windows/WinampModern/WinampModernMainView+Frames.swift`) owns
the scheduling, and the view hands it two closures: `record` (the scene walk) and `present`:

- **Device resolution.** The canvas is `bounds × backingScaleFactor`, with the UI Size in `bounds`.
  The old opaque buffer ran at the display-list context's CTM 1.0 (B80), so every opaque layout was
  drawn at point resolution and stretched 2x; Anunaki's player buffer was 708x349 at 100% on a 2x
  panel. Pixel art looks the same; text and fractional-scale edges are sharper.
- **Every invalidation is a frame request.** `setNeedsDisplay(_:)` hands the rect to
  `WinampModernFrames.request`, which schedules one pump per runloop turn. One frame is in flight at
  a time; dirt that arrives meanwhile is recorded fresh when it lands. A hidden window keeps no dirt
  (`isOnScreen`) and redraws whole on reveal (`owesWholeFrame`).
- **A new canvas is one event, drawn whole.** The frames' `target` is `idle`, `canvas(Geometry)` or
  `direct` (too large for a canvas). `setFrameSize`, `viewDidChangeBackingProperties` and the move to
  a window set it, and nothing else does. A geometry the canvas was not last drawn whole at renders
  synchronously from `layout()` (`pumpNewCanvas`), so it lands in the transaction that resizes the
  layer. Any change of target drops the frame still in flight, so frames are presented strictly in
  order with one counter.
- **The picture is the layer's `contents`**, assigned by `present` as each frame lands, not a blit
  in `draw(_:)`; `updateLayer` does nothing. Blitting it colour-matched and re-formatted the whole
  image on the main thread every frame: 15.7% of cPro Bento's main thread with the canvas in Device
  RGB. With the canvas in the window's own colour space it was still 8.8%; as `contents` it is about
  1.5% (`CA::Transaction::commit`). The bitmaps are colour-matched once each as they are drawn, on
  the queue. `draw(_:)` survives only for a window too large for a canvas (`drawDirectly`).
- **The canvas keeps an alpha mirror** for the drop shadow, compared over each frame's rects with
  `vImageExtractChannel` and `memcmp`. An alpha-only `CGImage` cannot be made with `CGImage`'s own
  initializer (it answers nil); `outlineImage` makes it through an alpha-only `CGContext`.
- **Overlapping dirt is coalesced** before it is drawn (`coalesced`): one meter box invalidated by
  every script write in a turn is one rect. Without it the paint-rate probe read `rects=105%`.

Debug build, playing, `sample` against a build of the commit before (`HEAD` worktree):

| skin | main-thread busy before | after | footprint before | after |
|---|---:|---:|---:|---:|
| cPro Bento | 74.5% | **40.4%** | 420 MB | 378 MB |
| Big Bento Modern | 38.3% | **23.5%** | 693 MB | 473 MB |
| WMP11-BlueVU | 97.7% | 99.7% | 411 MB | 316 MB |

WMP11-BlueVU stays saturated by its MAKI Layer FX mesh evaluation, which is script work, not drawing.
ThreadSanitizer over six skins found no race in the new code. Translucent layouts changed for the
better: the old display-list path composited their soft edges twice (meridian's alpha 57 came out
as 95), and they now match the headless render exactly. `WINAMP_MODERN_SYNC_FRAMES=1` renders every
frame on the main thread as the A/B switch, and is byte-identical on static skins.

Not yet measured: a release-build profile.

#### A script's write costs what it moved (B488, 2026-11-28)

**The defect.** On a ClassicPro skin with music playing, the app held about 150% CPU and every
Accessibility menu read took 20–40 s. The trigger is cPro's beat meter (`beat.m`): it writes the
`beatvisB.left`/`.right` bars' `x` and `w` about 87 times a second. Every layer treated each write as a
change to the whole skin. The layers, each measured with `sample` on the live app, and the code that
fixed each:

1. **Layout keyed on a graph-wide counter.** Fixed by per-object stamps (`sceneSubtreeStamp`,
   `sceneFamilyStamp`, `wholeSceneStamp` in `WasabiObjectGraph.swift`); `sceneGeneration(under:)` moves
   only for the container written.
2. **Every walk re-solved the whole tree.** Fixed by the walk memo (`WasabiRendererWalkMemo.swift`):
   a walk copies every subtree whose stamps, frame, clip, masks and inherited alpha match the previous
   walk, matching nodes **by object**, and re-solves only what moved. The one host input no stamp sees
   is the text a sizeless `text`/`songticker` (or an `autowidthsource` group) measures its width from:
   each walk re-reads those (`sizingText(of:)`) and copies nothing when one changed, so a new track
   resizes a sizeless title even while the beat meter keeps the rest copied. It costs about 2 points
   of debug CPU on cPro Winamp Classic.
3. **Every write repainted the window.** Fixed by scene damage: the old and new boxes of what the walk
   moved, unioned per turn in `repaintSceneDamage()` (`WinampModernMainView+SceneDamage.swift`). Every
   script change reaches the windows as one `ScriptChange` (`.graph`, `.scene(object)`,
   `.repaint(object)`; a repaint naming no object is a `.graph`). An auxiliary window takes a `.scene` only
   when the object is in its container, and hears an object mutation as `.repaint`.
4. **Every frame recorded every node.** `WasabiDrawList.mayDraw(_:)` skips a node whose clip misses the
   partial frame's dirty rects; safe because every node draws inside `node.clipping`.
5. **The scene was refreshed four times a frame.** `frameScene` resolves it once per `drawScene`.
6. **Layer FX ran in a closed window** (the About window's realtime warp, 7% of main). Skipped when the
   layer's window is not visible.
7. **Four clocks drew 155 frames a second.** `WinampModernFrames` paces partial frames with the view's
   display link, preferring 60 Hz. A new canvas still renders synchronously and whole.
8. **Repaints with nothing to draw.** A song ticker repaints only while it scrolls (`tickerScrolls`); a
   clock readout or seek bar repaints only when its shown text or device pixel changes
   (`takeClockRepaint()`).

**Invariant the memo depends on.** Host inputs (playback artwork, UI Size, theme, settings) are not
graph state; they reach the walk only through `invalidateSceneCache()`. A missed call freezes in copied
subtrees until that subtree is written, where before any graph write re-solved everything.
`WINAMP_MODERN_WALK_MEMO_CHECK=1` is the probe: it re-solves each memoized walk and logs
`WALK-MEMO MISMATCH`.

**Switches.** `WINAMP_MODERN_NO_WALK_MEMO=1` re-solves every subtree (the A/B for the memo);
`WINAMP_MODERN_DAMAGE_CHECK=1` renders each partial frame's whole scene and reports pixels that stay
stale for at least a second (`DAMAGE-CHECK STALE`), with `WINAMP_MODERN_DAMAGE_CHECK_DUMP=<dir>` to write
the first five pairs as PNGs; `WINAMP_MODERN_SYNC_FRAMES=1` renders on the main thread. The damage check
doubles raster work, so never profile with it on. A quiet log proves nothing: it must show the
`frames=` summary lines.

**Measuring it again.** Release launch: `./scripts/kill_build_run.sh --release --log <file> -- -uiMode
winampModern -rememberStateEnabled NO -compactModeEnabled NO -winampModernSkinName cPro__Winamp_Classic`
(a release build has no autoplay and ignores `-winampModernSkinPath`). Then `winhelper raise <pid>`, start
a track through the window, check the countdown moves, and average the last 10 of 11 `top -l 21 -s 3`
readings. Confirm playback with `playback-snapshot.sh <pid>`.

Measured on `cPro__Winamp_Classic` at 500×500, window visible, playing: release **125% → 24%** at 60
frames a second; debug 153% → 39%; Bento 28% (debug). The 4–5 s Accessibility menu read is AppKit
populating the menu on any `.wal`, not this fix. Readings to distrust: any taken in Compact Mode with
every window hidden, any with the wrong skin loaded, and any with nothing playing.

**Known costs not addressed.**
- *Picture delivery:* every frame sets the whole canvas `CGImage` (about 4 MB at 2x) as the layer
  contents, about 3.5% of the main thread plus WindowServer work. Tiling or IOSurface double buffering
  would send only the dirty region; that is a redesign.
- *Animated layers* repaint `.always` on the animation clock whether or not they play. Not measured on a
  skin where it matters.
- *cPro_Candeo's info window* at about 100% CPU (debug) was measured with that window open and was
  reported as a false alarm; unmeasured.
- *Accessibility menu reads* of 4–5 s on any `.wal` (`ContextMenuBuilder.buildMenuBarUIMenu`).
