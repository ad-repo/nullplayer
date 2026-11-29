# B488 — cPro `.wal` skins pinned the CPU: full context

Status on 2026-11-28: **the fix is accepted by the user** ("ok yes i am happy with it") at 24% CPU in
release on `cPro__Winamp_Classic`, playing, window visible. It ships on `fix/b488-cpro-settle-layout`
together with this document, its tests and its docs, which closes M97 (the row that tracked shipping
it). The closed row is B488 in [`backlog-archive.md`](backlog-archive.md).

This document supersedes `~/.claude/plans/b488-handoff.md` (outside the repo). That handoff's
evidence is in `~/.claude/plans/b488-evidence/`.

## The defect

On a ClassicPro (cPro) `.wal` skin with music playing, the app held about 150% CPU, and every
Accessibility menu read (`menu.applescript current <pid> Modern`) took 20–40 s. That broke the site
skin-screenshot sweep (intakes #15/#16). The cause is cPro's beat meter. `beat.m` writes the
`beatvisB.left` and `beatvisB.right` bars' geometry (`x`, `w`) about 87 times a second per bar. lldb on the
live app showed real changes (`w` 19→0, 22→0) on every tick. Every layer of the `.wal` engine
treated each of those writes as a reason to redo work for the whole scene.

## How it got in

B300 (commit `3070b264`, 2026-11-19) hung `ClassicProTabStrip.fitLabels()` on `geometryDidSettle`.
Its first line was a full-scene width lookup. The settle gate's doc comment said a timer advancing
an animation "(cPro's beat display, every 10 ms) costs nothing". B300 trusted the comment and didn't
measure how often the callback fired. Nothing in the process measured CPU: headless sweeps don't run
timers in real time or with playback, live checks compare pixels, and review didn't ask how often
new code runs.

## Root cause, layer by layer, and the fix for each

Each finding was measured with `sample` on the live app, window visible and music playing.

1. **Layout keyed on a graph-wide counter.** `layoutNodes()` and the scene cache keyed on
   `graph.sceneGeneration`, so one beat write discarded every window's layout. The settle's
   `resolvedFrame` lookups then re-solved all eight of the skin's containers.
   - **Fix:** per-object stamps in `WasabiObjectGraph.swift`.
     - `sceneSubtreeStamp` records a write anywhere in the object's subtree.
     - `sceneFamilyStamp` records a write to the object or one of its children.
     - `wholeSceneStamp` covers `markAllDirty`.
   - `sceneGeneration(under: container)` now moves only for the container that was written.
   - The renderer remembers per object whether it is a resize target (`resizeTargetMemo`, keyed by
     stable ID), and the type registry folds with one shared POSIX locale. Together they took the
     per-node cost out of the resize diff. Without the memo the review-round rewrite measured cPro at
     45% debug instead of 39%: a third of the settle was folding type names.
2. **Every layout re-solved the whole tree.**
   - **Fix:** the walk memo (`WasabiRendererWalkMemo.swift`, `WasabiWalkSnapshot`/`WasabiWalkRecorder`).
     A scene or layout walk copies every subtree whose stamps, frame, clip, masks and inherited alpha
     match the previous walk, and re-solves only what moved. A node of the previous walk is found by
     its object (an `ObjectIdentifier` index built once per walk), and the recorder is passed to
     `append` explicitly.
   - `WINAMP_MODERN_NO_WALK_MEMO=1` turns it off, and `WINAMP_MODERN_WALK_MEMO_CHECK=1` compares it
     against a full walk.
3. **Every beat write repainted the whole window.** 99.9% of frames were whole-window repaints.
   - **Fix:** scene damage.
     - The memoized walk diffs against the previous walk, matching each new node to the old one by
       its object (the recorder's index of the previous walk). An old node nothing matched was removed.
     - The damage is the union of `paintedBox` (frame ∩ clip) for every node that moved, appeared or
       disappeared.
   - Script geometry writes (`writeGeometry`), `setVisible` and `notifyObjectDidMutate` reach the view
     as `ScriptChange.scene(object)`, on the runtime's one change channel (`didChange`). The view repaints the damage once per run-loop turn, from `layout()`
     (`repaintSceneDamage`), instead of setting `needsDisplay = true`. A frame now covers about
     10–12% of the window.
   - Auxiliary windows hear the same changes through `addAuxiliaryChangeSink(owner:changed:)`, and
     ignore any whose object is in another container (`owns`), so the main window's beat meter costs
     them nothing.
4. **Every frame recorded every node.**
   - **Fix:** `WasabiDrawList.mayDraw(_:)`. The list knows the partial frame's dirty rects (`regions`).
     A node whose clip misses all of them is not recorded, and neither is a playlist row outside them.
     This is safe because every node draws inside `node.clipping`.
5. **Every frame refreshed the scene four times.** The draw and the region's three readers
   (`regionCuts`, `windowRegion`, `regionBoxes`) each re-resolved every node's alpha and artwork.
   - **Fix:** `frameScene`, resolved once per `drawScene`. It follows the pattern of `frameWaveform`
     and `frameVisRows`.
   - `componentHolders()` (asked every turn by `layout()` and the vis clock) now reads the walked
     scene, `currentScene()`, not the refreshed one.
6. **Layer FX ran in a closed window.** The About window's `animationscreen` is a realtime warp, and
   it ran every animation tick with the window closed. That was 7% of the main thread.
   - **Fix:** `refreshLayerFXMeshes` skips layers whose window isn't visible (`effectiveVisibility`).
7. **The window drew 155 frames a second.** It measured 155 with `WINAMP_MODERN_PAINT_RATE=1`, for a
   60–120 Hz panel. Four clocks each triggered their own frame on their own run-loop turn: the beat
   script (~87 Hz), the vis (30), the animation timer (30) and the playback clock (30).
   - **Fix:** `WinampModernFrames` paces partial frames with the view's `CADisplayLink`
     (`NSView.displayLink(target:selector:)`, macOS 14), preferring 60 Hz. One pump per tick takes
     everything owed since the last frame.
   - 60 Hz is the fastest step any `.wal` clock is designed to: a target animation's.
   - A new canvas (resize, display move, UI Size) still renders synchronously and whole.
   - It now draws a steady 60 frames a second.
8. **Repaints with nothing to draw.**
   - The song ticker repainted at 30 Hz though the title fit. The renderer now notes per text object
     whether its last draw scrolled (`tickerScrolls`), and the view repaints a ticker only while it
     scrolls, or before it has been drawn at all.
   - The clock repainted the time readout and seek bar on every tick (~30 Hz). It now repaints only
     when a readout's text changes (`WasabiTextMetrics.content`) or a bar's position crosses a device
     pixel (`paintedClock`).
9. **The tab strip workaround is reverted (staged).** Commit `2314f0b4` moved `fitLabels`' width
   lookup below the `squeezed` guard. The handoff's open question was why that lookup was so
   expensive when it should have hit a cached layout. Answer: the layout was keyed on the graph-wide
   counter (item 1), so every lookup was a full re-solve of every container. With items 1 and 2 the
   lookup is cheap, so the reorder and its test (`testARowThatFitsNeverResolvesTheStripsWidth`) were
   reverted to the original order. Both reverts are staged.

**What remains above Bento is real work.** The beat script still resizes two bars about 87 times a
second. Each resize costs a settle: one memoized layout walk (~28 debug samples per 3 s) plus
Wasabi's `onResize` delivery to the resized objects, which the skin listens for (~46). A rejected
idea: gating `fitLabels` on the strip's subtree stamps. That costs ~1% of the main thread in
release, which isn't worth a stamp scheme that has to track ancestor geometry.

## Measurements (trust these)

All on `cPro__Winamp_Classic` at 500×500, window visible and confirmed on screen, music confirmed
playing. CPU is the `top` average of the last 10 of 11 readings at 3 s intervals.

| Build | State | CPU | Frames/s | Menu read |
|---|---|---|---|---|
| Release | origin/main (`7ce03735`) | **125%** (119–139) | — | — |
| Release | this branch, final | **24%** (21–25) | 60 | 4.4–4.8 s |
| Release | this branch, before display pacing | 28–29% | 155 | 5.1–5.5 s |
| Release | this branch, paused | 18% | — | 4.8–5.1 s |
| Debug | origin/main | ~153% | — | 20–40 s |
| Debug | this branch | **39%** | — | 5.6 s |
| Debug | `2222-cPro__Bento`, this branch (reference) | 28% | — | 4.8 s |

Debug progression during the work: 153 → 141 → 129 → 116 → 68 → 62 → 58 → 55 → 39%.

On the release build, the final main thread is ~17%, the raster queue ~4–5%, and the rest ~2–3%.
The main-thread busy time splits like this:

| Item | Share of main thread |
|---|---|
| Frame recording | 4.5% |
| Core Animation commit | 3.5% |
| Beat script timers | 2.5% |
| Settle | 1.8% |
| `layout()` | 1.4% |
| Vis tick | 1% |

**Menu reads.** The remaining 4–5 s happens on any `.wal`: it is AppKit populating
`ContextMenuBuilder.buildMenuBarUIMenu` for Accessibility. B488's "under 1 s" target came from a
reading with the skin switched off.

## Numbers NOT to trust

- **~21–23% "after"** in commit `2314f0b4`'s message, the B488 archive entry
  ([`backlog-archive.md`](backlog-archive.md)) and the changelog wording. Those instances ran in
  Compact Mode with every window hidden. The archive entry also describes the `fitLabels` reorder
  as the fix, and that reorder is now reverted.
- Release readings of **12%**, **4%** and **5%** (2026-11-28). In each, either the wrong skin loaded
  (a release build ignores `-winampModernSkinPath`; use `-winampModernSkinName`), the window was
  under the terminal (an occluded window draws nothing), or nothing was playing.
- **70%** on the release build with the temporary `TMP_REQ` stack-logging instrument on.
- The **~100%** the user saw on `cPro_Candeo` (debug, 2026-11-28) was with the skin's info window
  open. The user called it a false alarm. It is unmeasured.

## Quality testing done (on the final tree)

`WINAMP_MODERN_DAMAGE_CHECK=1` renders each partial frame's whole scene into a second canvas and
reports pixels that stay different for ≥1 s. Transient differences come from content on its own
clock, such as a marquee, vis caps or the clock readout. Injecting a fault (dropping the right half
of the dirty rects) produced `STALE` reports, so the check can fail. A quiet log proves nothing on
its own: it must show the `frames=` summary lines.

| Run | Frames checked | Stale |
|---|---|---|
| Playing, 45 s each: cPro Classic, cPro Bento, Big Bento Modern, Defix Hi-END 200, mmd3, Circlo_T_roniC (a scrolling 93 px title), WMP11-BlueVU, Anunaki | ~14,000 | 0 |
| `bento_tabs.sh` steps (tab clicks, Windows-menu toggles, tab menus), both cPro skins, playing | 3,500 | 0 |
| `window-interaction-matrix.sh cPro__Winamp_Classic` (25 of 25 windows opened, stretched on five edges, closed) | 27,000 | 0 |

- `bento_tabs.sh` default sequence on both cPro skins: PASS, 39 steps.
- `swift test`: 3,642 tests before the new tests were added. The only failures are the 6 in `AudioEngineOpusPreparationTests`, which also
  fail on origin/main and are tracked as M92.

**The tests run here change state, so restore it.**
- `bento_tabs.sh` steps and the window matrix change the skin's saved tab state. Run
  `bento_tabs.sh --skin <skin> reset` afterwards, then `click:"Media Library"`.
- Debug launches switch the shared library source (the user's NAS3-PLEX became "Local Files").

## Instruments added (documented in `skills/winamp-modern-skin-guide/reference/harness.md`)

- `WINAMP_MODERN_DAMAGE_CHECK=1`: the live partial-repaint check. It logs
  `DAMAGE-CHECK STALE <window> box= pixels= age=` and `DAMAGE-CHECK <window> frames= stale=` every
  500 frames. It doubles raster work, so never profile with it on.
- `WINAMP_MODERN_DAMAGE_CHECK_DUMP=<dir>`: writes the first five stale pairs as
  `stale<n>-window.png` and `stale<n>-whole.png`. Compare them as RGB: PIL's `getbbox` on RGBA looks
  only at alpha.
- `WINAMP_MODERN_NO_WALK_MEMO=1` and `WINAMP_MODERN_WALK_MEMO_CHECK=1`: the walk memo's off switch and
  its check against a full walk.
- Existing and useful: `WINAMP_MODERN_PAINT_RATE=1` (`[paint/rate]` paints/s and dirty share),
  `WINAMP_MODERN_SYNC_FRAMES=1`, `WINAMP_MODERN_MUTATION_TRACE=1`.

## How to measure it again

**Debug:** `skills/app-control/scripts/launch.sh cPro__Winamp_Classic` (plays test music), wait 30 s,
then `top -l 21 -s 3 -pid <pid> -stats cpu` and average the last 10 readings. Confirm playback with
`playback-snapshot.sh <pid>` (`mainMixerPeak` > 0).

**Release.** A release build has no autoplay (`NULLPLAYER_PLAY` is debug-only) and ignores
`-winampModernSkinPath`.
1. Launch with:
   ```
   ./scripts/kill_build_run.sh --release --log /tmp/np-rel.log -- -uiMode winampModern \
     -rememberStateEnabled NO -compactModeEnabled NO -winampModernSkinName cPro__Winamp_Classic
   ```
2. Run `winhelper raise <pid>`.
3. Start a track from the library through the window, with `winhelper dblclick` and `winhelper click`
   at window-relative points.
4. Capture the window (`winhelper capture`) and check the countdown is moving before reading CPU.

**Baseline.** For the origin/main baseline, build the same way from a worktree in the scratchpad.

## Left open (not filed; ask before filing)

- **Picture delivery.** Every frame sets the whole canvas `CGImage` (~4 MB at 2x) as the layer's
  contents: 3.5% of the main thread for commits, plus WindowServer work. Tiling or IOSurface double
  buffering would send only the dirty region. That is a redesign.
- **Animated layers** repaint `.always` on the animation clock whether or not they're playing. This
  wasn't measured on a skin where it matters.
- **cPro_Candeo's info window** at ~100% CPU (debug). Unmeasured; the user called it a false alarm.
- **4–5 s Accessibility menu reads on any `.wal`** (`buildMenuBarUIMenu`).
