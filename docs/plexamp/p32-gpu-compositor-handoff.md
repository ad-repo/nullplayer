# Plexamp P32 handoff: the frame composited on the GPU

> Like every handoff here, this is narrative from the agent that wrote it. Check each claim against the
> code before relying on it. Delete this file when P32 closes; a finished handoff is removed, not marked done.

## The task

`tasks/PLEXAMP_TASKS.md` **P32**, with the rendering half of **P37 (5)**. Plexamp skins draw every frame
with Core Graphics on the main thread. The heavy skins cost too much for 60 fps in a live window:

| Skin | ms a frame now | ms at the start |
|---|---|---|
| nano | 2.9 | 5.0 |
| Wheel | 2.5 | 6.9 |
| Tracer | 7.0 | 16.4 |
| Amp | 9.6 | 13.3 |
| Flow | 14.1 | 29.0 |
| Glass | 14.4 | 31.9 |

These are `PlexampFrameCostTests` figures: a debug build at 780×1520 px. A live 960×640 window on a
Retina screen has about twice the pixels, so Glass and Flow run at roughly 30–35 fps live.

**Exit:** Glass and Flow under 16 ms a frame at 960×640 in a live Retina window, measured with `sample`
(below), and the oracle means not worse (below).

The user approved this rework in so many words: "yes", to starting the GPU compositor, and again with
"do all of those rows". The previous agent did not start it. Don't stop to re-ask.

## Repository state

```text
worktree: /Users/ad/Library/Application Support/MarkdownViewer/Reviews/clone-nullplayer-BDA37EFD/worktree
branch:   feat/plexamp-skins (tracks origin/main; no remote branch yet)
HEAD:     517f3a5b8, 95 commits ahead of origin/main, origin/main merged in at 24c2a136b
status:   clean except the untracked TASKS.md (a scratch list, never committed)
```

- **Nothing is pushed.** No issue exists yet and no PR is open. The user has been asked whether to
  create the issue, push and open the PR, and hasn't answered. Commit locally only; don't push.
- **Full suite:** 5,167 tests, 49 skipped, 0 failures, at `aef892103`.
- **`swift test --filter Plexamp`:** 56 tests pass. That run includes `PlexampRenderSweepTests` (all 47
  corpus skins, about 16 s) and `PlexampFrameCostTests`.

## How a frame is drawn today

Everything below runs on the main thread, from the view's display link.

1. `PlexampSkinMainView.tick` (`Windows/PlexampSkin/PlexampSkinMainView.swift`) is driven by a
   `CADisplayLink`, at 60 fps; at rest it draws 4 times a second.
2. `drawFrame` calls `host.update` (`PlexampSkinHost.swift`), which writes the machine's inputs from the
   engine and returns the content (queue, covers, fields).
3. `stage.frame(window:pixelRatio:)` (`PlexampSkin/PlexampSkinStage.swift`) does the rest:
   - runs the skin program;
   - lays out a `PlexampScene` (Yoga);
   - makes one window-sized sRGB `CGContext`;
   - calls `renderer.draw(scene, …)`.

   With the queue beside the player it draws three scenes into that one context: the `full` scene for the
   backdrop only, the player scene at `playerRect`, and the `below` scene in `columnRect`, plus the queue
   scrim and `drawHostClose`.
4. `drawFrame` then compares the frame's whole bitmap with the last one (`samePixels`) to decide whether
   the skin is resting, and sets the image as `layer.contents`.

**`PlexampRenderer.draw(_ n:in:)`** (`PlexampSkin/Render/PlexampRenderer.swift`, about line 153) draws
each node recursively into the CG context. In order, it:
- sets the `hovered` and `pressed` inputs, eases motion and `entrance` (an animated node coming in), and
  reads opacity and `waitFor`;
- draws a node turned in 3D through `drawTurned`: flattened offscreen, then the GPU `warp`;
- applies `applyTransform`, `fixed`, and the rubber-band `bleed`;
- sets the blend mode (`blendModes`) and the shadow (`setShadow`, a CPU blur);
- opens a transparency layer when there is opacity, a blend or a shadow. `layerArea` bounds it to the
  area the node actually paints;
- draws the `backdropBlur` (reads what's drawn so far with `ctx.makeImage()`);
- runs `paint`, which dispatches on the node type: shader, feedback, post, art, text, path, icon, button,
  rating, seek, volume, seekprint, spinner, particles;
- draws exits (`drawExits`), then the children, with clip, `drawScrolled` for the queue, or
  `drawRepeat` for list motion;
- draws `blur` through `drawBlurred`: offscreen, then the GPU blur;
- ends the layer.

**The pitfall for a compositor: drawing is not pure.** The walk itself changes state, so a two-phase
design must keep it in one ordered walk:
- `draw` writes machine inputs (`hovered`, `pressed`).
- It advances motion tracks (`motion.ease` and `motion.entrance`, in `Render/PlexampMotion.swift`).
- It runs item programs (particles, warp grids, glyphs).
- It updates the list-motion state (`Render/PlexampRenderer+ListMotion.swift`).
- It updates the shader cache.

**The GPU side** (`Render/PlexampShaderRuntime.swift`):
- **Compiled pipelines** are shared through a locked `Pipelines` store, and warmed off the main thread as a
  skin loads (`warm`, called from `PlexampPresentedSkin.init`).
- **The live runtime:** the window's runtime is `live`. It compiles misses in the background, and its
  node-shader and blur results come back a frame late at most (`latest`), keyed by node and size, each
  tagged with the values it ran for.
- **Headless runtimes wait**, so test renders are exact.
- **Output:** each result is a zero-copy `CGImage` over a shared `MTLBuffer` (`makeOutput`, `image`).
- **Still waiting:** `warp`, the 3D turn, waits synchronously (Flow: 47 of 1,973 ms on the main thread).

**Effects:** `Render/PlexampRenderer+Effects.swift` holds `post` and `feedback`, the feedback warp,
`drawBlurred` and `drawBackdropBlur`.

## Where Glass's time goes

Measured with `sample` while the frame-cost test ran; the method is below. Roughly:
- **A third** is `CGContextEndTransparencyLayer`, compositing the layers.
- **A third** is Core Graphics' shadow blur (`vImageConvolve…`) on its text glows: four unfilled boxes
  with `shadowBlur` 4–6.
- **The rest** is image draws (`CGContextDrawImage`) and paths.

## Tried and rejected

Don't repeat these.

| Change | Result |
|---|---|
| Shadows on the GPU (the node offscreen, its alpha blurred by MPS and tinted) | No faster: 20.5 vs 20.4 ms. The offscreen draw, upload and wait cost what the CPU blur did |
| A pre-scaled cover cache (first try) | No gain at the time; a later version with images drawn on whole pixels was kept |
| Reading `shadowBlur` as a standard deviation (blur × 2) | Moved none of the 10 shadowed skins against the oracle (12.78 either way); kept as is |
| A frame-late 3D turn (warp) | Not done: it would draw last frame's picture in this frame's box while a card moves |

## Recommended shape

This is the "smallest sound shape" from the earlier `thermo-nuclear-code-quality-review` pass.

1. **Split the walk from the compositing.** The ordered walk stays as it is, state changes included, but
   it emits a list of layers instead of painting the window. A layer holds:
   - a picture, or a GPU texture (shader output, cover);
   - a transform (2D, or the 3D turn's homography);
   - opacity, a blend mode, a clip (rounded rect);
   - a shadow (colour, offset, sigma);
   - a blur or a backdrop blur.

   Core Graphics only draws the parts that need it (text, paths, boxes, icons, sliders) into small layers
   the size of what they cover. Group consecutive plain nodes into one layer so the count stays small.
2. **Composite the list in one Metal command buffer** and present it with a `CAMetalLayer` on the view.
   - Shadows and blurs become MPS passes on the layer's texture, with no CPU blur.
   - A backdrop blur reads the target composited so far.
   - A `post` node takes its children's composited texture as `content`.
   - A `feedback` node keeps its last texture as `previous`.
   - The 3D turn is a textured quad, so the `warp` wait disappears.
   - Nothing comes back to the CPU.
3. **Then take the work off the main thread.** The main thread hands over an input snapshot; the render
   side returns the frame and what hit-testing needs. Hit-testing reads `stage.lastScene`, `lastBelow`,
   `columnRect`, `renderer.hoveredControl` and `rowFrame`. Pointer handlers write machine inputs and run
   handlers (`PlexampSkinMainView+Pointer.swift`, `PlexampSkinHost.perform`), so they must go through the
   same queue.

**Resting.** `drawFrame` decides rest by comparing whole frames. Under the compositor there is no CPU
bitmap to compare, so rest must come from the inputs. The review rejected input-derived rest earlier
because time-driven shaders and particles would freeze, so it needs a real design. One option: a frame
is resting when no input changed, no motion track or animated property is running, and the skin has no
time-driven node. Find that out once, per tree, at expansion.

**Keep headless renders working.** The oracle and sweep tests call `stage.frame(window:pixelRatio:)`
synchronously and read a `CGImage`. Keep a headless path that composites on the GPU and reads the result
back once at the end; that's fine for tests.

## How to measure

- **Frame cost:**
  ```bash
  swift test --filter PlexampFrameCostTests
  ```
  It prints `PLEXAMP_FRAME <skin> ms=… draw=… sh.gpu=…` for each skin. To run other skins, set
  `PLEXAMP_FRAME_SKINS=glass,flow,…`. The timings come from `PlexampFrameClock.measure`, wrapped only
  around phases, never in the renderer's hot path.
- **A profile while the test runs.** Start the test with `--skip-build` in the background, find the
  `xctest` process id, then:
  ```bash
  sample <pid> 4 -file out.txt
  ```
  Total the samples by top-level CoreGraphics, vImage or Metal call and by the `NullPlayer` caller. The
  earlier scripts did this with a regular expression over each `(in <library>)` frame line.
- **Live.** Launch the debug build on a skin:
  ```bash
  skills/app-control/scripts/launch.sh plexamp:glass --no-play
  ```
  - Play through MCP: `skills/mcp-server/scripts/mcp-call.sh play '{"query":"The Cult Love"}'`.
  - Sample the app with `sample <pid> 4`.
  - In the `com.apple.main-thread` call graph, count the samples in `PlexampSkinMainView.tick` and in
    `waitUntilCompleted` or `newLibraryWithSource`.
  - Earlier result: a playing Tracer spent 2,078 of 2,104 main-thread samples in tick, 0 waiting on the
    GPU and 0 compiling.
  - `winhelper capture <windowID>` takes two frames half a second apart to show the skin still animates.
  - Pause playback when done.

## How to check fidelity

Renders will no longer be pixel-identical to Core Graphics, so the bar is Plexamp itself.
`skills/plexamp-skin-guide/reference/harness.md` § *The oracle* is the procedure.

- **Plexamp's captures** are in `~/Library/Application Support/NullPlayer/PlexampOracle/run1/`: all 47 skins
  at 960×640, 1280×800 and 640×900, paused on Nirvana at 1:30.
- **Render our side headless:**
  ```bash
  PLEXAMP_ORACLE_RENDER_OUT=<dir> PLEXAMP_ORACLE_SKINS=<a,b> PLEXAMP_ORACLE_SIZES="960x640 1280x800 640x900" \
    swift test --filter PlexampOracleRenderTests
  ```
  The fixture uses Plexamp's own cover (`cover-oracle.png`) and Nirvana's waveform
  (`seekprint-nirvana.json`).
- **Score it:**
  ```bash
  python3 -I skills/plexamp-skin-guide/scripts/oracle_compare.py "$P/run1" <dir> <dir>-cmp
  ```
  `$P` is the `PlexampOracle` folder. The score is the mean difference on 0–255 per skin and size.
- **The baseline to stay at or under:** all 47 skins average about 8.3–8.9 per size. For 114 renders of
  the 38 skins with a waveform seek bar, the mean is 8.32. Score before and after each step and compare
  them skin by skin.
- **Explained outliers**, which won't move: Raygun 32–34 and Cutout 26 at 640×900 (both place pieces by
  `seed`), Swiss 31 at 640×900 (halftone phase), Flurry about 20 (snow placed by time), Vinyl about 15
  (its background colour comes from the cover palette, P30). See P31.

## Rules that bind this work

These come from the user and CLAUDE.md; see also the auto-memory index:
- **Never push, and never open a PR,** without the user's go-ahead.
- **Plexamp only.** A change must not alter another skin family. The compositor lives in
  `PlexampSkin/Render/` and `Windows/PlexampSkin/`; shared files need the user's permission.
- **No corpus-wide sweeps beyond the 47-skin Plexamp tests,** and never re-run a long operation to get
  around a bad run: fix the cause first.
- **No new captures without asking.** Ask before wearing skins in Plexamp for new captures; the user's
  Plexamp is a live player they listen to.
- **No change to how a track's cover is chosen.** Rendering only.
- **Every rendering change gets a live check on screen,** not just reasoning.
- **Backlog rows that close are removed** from `tasks/PLEXAMP_TASKS.md`, with no "closed" notes.
- **One CHANGELOG bullet** covers Plexamp 5 skins. Edit that bullet; don't add another.

## What's on screen now

- **Plexamp desktop** is wearing Scope through its Oracle skin folder (`~/PlexampOracle/oracle/skin.json`)
  and is playing the user's playlist.
- **The NullPlayer debug build** is on Flow, paused on The Cult's "Nirvana".
