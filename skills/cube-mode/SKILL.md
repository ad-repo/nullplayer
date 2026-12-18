---
name: cube-mode
description: Cube mode — six ClassicPro `.wal` skins on the faces of one turnable 3D cube, one player whose faces are six skins. Covers the face-mode `.wal` controller, the cube's window/scene/mirrors, turning and snapping, the size menu, the content the cube owns (one library browser, one visualization engine) and how it reaches every face, and how to launch, drive and debug it; also the Viz Cube (six visualization engines on the same cube, every skin mode) and the turning both share (`CubeTurntable`). Use when changing anything in `Windows/Cube/`, the `.wal` hosting seams it uses (`WinampModernViewHosting`, `WinampModernFaceHosting`, `WinampModernHostedSurfaces`), or when a cube face draws or behaves differently from the same skin in `.wal` mode.
---

# Cube mode

Six ClassicPro (cPro) `.wal` skins on a cube in one borderless window. The face snapped forward is a
live, interactive `.wal` player; the cube turns by drag, momentum or ⌘-arrow; **Skins ▸ cPro-Cube**
switches to it and picks the skin on each face. The cube's size is UI Size's (below).

**The rule: skins are costumes, the cube owns the content.** A face keeps what makes it that skin —
its graph, scripts, chrome, and the page (tab) it has open. The library browser and the visualization
engine are the cube's: one of each, shown by whichever face is in front, and pictured on every other
face that shows them. Playback, queue, EQ, shuffle/repeat and artwork were already shared app state.

## Files

| File | What it owns |
|---|---|
| `Windows/Cube/CubeGeometry.swift` | Pure geometry: `CubeFace` bases, `CubeSize` (always a true cube, `clamped` to every face's limits; `edge(uiScale:)`, both cubes' edge at a UI Size), orientation, `facing`/`isVisible`, `projectedSize`, `trackballTurn`, `snapped`, `neighbour`, and the window maths (`requiredWindowSide`, `sceneScale(in:)`, `windowFrame(around:visible:minimumFace:)`). Tested in `CubeGeometryTests`. |
| `Windows/Cube/CubeView.swift` | `CubeView` (content view; the six real skin views are its subviews), `CubeLayerView` (layer-hosting 3D scene: per face a mirror, a hosted-subview overlay, and one layer per shared kind at that face's holder), `CubeWindow` (interceptor for ⌥-drag and ⌘-arrows). |
| `Windows/Cube/CubeTurntable.swift` | Turning, for both cubes: the one `Motion` (pressed, moving, turning, or animating on `animate`'s frame timer: spin, snap, drift) that gestures, spin, snap, `turnQuarter` (⌘-arrows) and Idle Rotation move through; it owns `geometry` and `front`, `uiSizeEdge(on:)` is UI Size's edge fitted to a screen, and `fit(to:)` sets both cubes' size and centre depth. Its host (`CubeTurntableHost`) is told `turntableWillTurn`, `turntableDidStartTurning`, `turntableDidMove`, `turntableDrawFrame` (60 a second for as long as the cube turns, moving or held still) and `turntableDidSettle(from:)`. |
| `Windows/Cube/CubeWindowController.swift` | Faces, size, layout, the shared-surface handover when a snap settles, ⌥-drag and the hidden title-bar drag (`intercept`); a `CubeTurntableHost`. |
| `Windows/Cube/CubeWindowController+Menus.swift` | The cube's menu (`cubeMenu`), for Skins ▸ cPro-Cube and the cube's right-click, built by the shared `ContextMenuBuilder.buildSkinFamilyMenu` so it reads like every family's: Switch to cPro-Cube, Get More Skins / Open Skins Folder, Idle Rotation, Zen Mode, Center on Screen, Group Skins Alphabetically, then one unchecked Face N: skin ▸ row per face where a family lists its skins. `CubeMenuTarget`'s `willHighlight` turns the cube to a hovered Face N (`turn(to:)`). |
| `Windows/Cube/CubeZenBackdrop.swift` | Zen mode: a screen-filling window under the floating cube with its own `WinampModernVisualizationSurfaceView` (`owner: .standalone` — its engine choice is its own and never written to the app's `visualizationEngineType`, no Fullscreen/Close; see `VisualizationSurfaceOwner`), its keys, right-click menu and Escape; menu bar and Dock auto-hide. `CubeWindowController.setZen` owns it. |
| `Windows/Cube/CubeState.swift` | What the cube remembers (UserDefaults: skins, front, each face's library browse mode); filling a face whose skin is not installed (`filling`: unused installed skins first, then the installed ones again, so one skin fills all six). |
| `Windows/Cube/VizCubeWindowController.swift` | The Viz Cube (below): six standalone surfaces, layout, the per-frame readback, input, open/close/toggle; `VizCubeState` (its own UserDefaults keys `vizCubeEngines`, `vizCubeFront`, `vizCubeIdleRotation`). |
| `Windows/Cube/VizCubeWindowController+Menus.swift` | The Viz Cube menu (`cubeMenu`: Show/Hide, Face N ▸ engine, Idle Rotation, Center on Screen) for Visuals ▸ Visualizations ▸ Viz Cube and the cube's right-click, and `VizCubeMenuTarget`, whose `willHighlight` turns an open cube to a hovered Face N. |
| `Windows/WinampModern/WinampModernMainWindowController+Face.swift` | `WinampModernFaceHosting`; a face is a whole `.wal` controller built with `init(faceHosting:consumerID:surfaces:)` and owns no window. |
| `Windows/WinampModern/WinampModernMainView+Hosting.swift` | `WinampModernViewHosting` — the seams a hosted view asks: active, title-bar drags, `displayLinkSource`, `mountsSharedSurfaces`, plus `holderRect(of:)`, `engineHolderID`. Every gate is `viewHosting != nil`; a `.wal` window has none. |
| `Windows/WinampModern/WinampModernHostedSurfaces.swift` | The library browser and vis engine a bridge serves. A `.wal` load makes its own; the cube makes one for all six faces. |

## How it works

- **Live front, mirrors elsewhere.** At rest only the front face's real view shows, untransformed and
  centred, so it takes input exactly as a `.wal` window. While turning, every real view is hidden and
  each face layer shows its *mirror* — the picture the face last presented (`onFramePresented`).
- **Faces keep painting while turning.** A face's frames are paced by `CubeView`'s display link
  (`displayLinkSource`), because AppKit never fires a hidden view's link. A face turned away or edge on
  stops (`visibilityOverride = false`).
- **Shared content.** Only the front face makes the shared library and engine into its holders
  (`mountsSharedSurfaces`, asked in `reconcileHostedSurfaces`' `make`), styling them as it does; a
  face that is not in front holds no entry for them, so nothing else of it can touch them. In
  `turntableDidSettle` the old front lets go (`releaseSharedSurfaces`) and the new one's layout takes them.
  - **Each face keeps its own library view.** The browser is one view, so `turntableDidSettle` saves the
    leaving face's browse mode (`CubeState.browseModes`) and puts the arriving face's back. At
    launch the front opens in the session-restored mode instead.
  - Mid-turn, each face shows the library as it last showed it in front (`libraryPictures`, its own
    mode and palette); the front's is taken as the turn begins (`showLibraryOnFaces`). A face not
    pictured yet this session borrows the front's only when its saved mode matches, else shows none.
    Pictures are cropped top-left into each face's own library holder.
  - Mid-turn, the engine is read back on every frame of the turn, held still too (`turntableDrawFrame` → `showVisualizationOnFaces`,
    `VisualizationGLView.renderOffscreenImage`) at its own size, flipped (bottom row first) and
    aspect-filled into each visible face's engine holder.
  - A face shows shared content only if its own tab holds it: tabs deliberately do not follow the cube.
- **Size is UI Size** (`CubeTurntable.uiSizeEdge(on:)`: 400 points at 100%, cut to the screen by
  `fittedEdge`), applied through `applyUIScale` for cPro-Cube (synchronous: `applyDoubleSize` reads its
  window size and docks NullPlayer's windows under it straight after, so a turn in progress, Idle
  Rotation's drift included, ends at once first, `CubeTurntable.settleNow`; Debug logs `Cube: turn ended
  at once`) and `.doubleSizeDidChange` for the Viz Cube; neither cube has a size of its own or saves one.
  The leftover `cubeSize` and `vizCubeEdge` UserDefaults keys are never read; harmless, no migration.
  Skin resize handles do nothing on a face. A skin that resizes itself (its remembered
  size after load, a layout switch, `onResize`) is put back on the cube's size (`pushSizesSoon`).
  A size clamps to every face's limits, so the cube can come out larger than UI Size gives (317 at
  50% for a skin that stops there). A face skin's own `setScale` is not heard (`applyUIScaleRequest`).
- **Each face has its own settings store.** A face loads its skin with `settingsScope` = its
  `consumerID`, so its `WinampModernConfiguration` namespace is `<skin>@cube_faceN` (`scope:`; `@`
  is a separator no archive name can produce). A scoped store is seeded once from the skin's own
  while it has nothing stored. Faces wearing one skin are
  independent, and a `.wal` window keeps the skin's own store, unchanged by the cube.
- **Faces never shade.** `WinampModernMainView.allowsLayout` asks its host
  (`WinampModernViewHosting.allowsLayout`), and the cube refuses a `shade` layout; a `.wal` window has
  no host and allows every layout. `activateLayout` asks it (the `SWITCH` button, the layout remembered from `.wal` mode) and
  so does the script runtime before it records a `switchToLayout` (`hooks.layoutSwitchAllowed`), so
  the skin never believes it shaded.
- **No cPro skins.** Switch to cPro-Cube shows `explainNoClassicProSkins` instead of opening; a
  launch whose saved mode is the cube falls back to `.winampModern` in `WindowManager.init` and shows
  it. The switch itself runs under `SkinLoadingOverlay` (about 4 s for six faces).
- **Snapping settles.** A snap takes `snapDuration` (0.6 s) on `CubeGeometry.settle`, a cubic that
  leaves at the speed a spin already had towards the target and arrives at rest, without overshoot.
- **Idle Rotation.** `idleWatch` polls the session's idle time (`CGEventSource`, every input kind,
  system-wide) every 0.5 s; at 30 s with the cube at rest and visible it drifts (`.animating(.drift, _)`)
  about a random axis that wanders at half the turn's rate (`CubeIdleRotation.rate`), and any input,
  or the window going out of sight, snaps it to the face most forward. Debug builds log `Cube: idle
  …s, drifting` and `Cube: input or hidden after drifting`. An AX menu click is not input (it posts no HID event), so a click made while it drifts leaves the drift running; see *Menus by Accessibility* below.
- **Window.** Sized to the turning square (`requiredWindowSide`), cut to the screen; the scene shrinks
  (`sceneScale`) only when a turn's projection does not fit, so it is exactly 1 at rest. It opens
  centred (`CubeTurntable.centreWindowOnScreen`, also the menu's **Center on Screen**): `clampRestoredFrame` ignores the
  saved position. ⌘-drag moves it (`Motion.moving`); a plain drag turns.

## Viz Cube

**Windows ▸ Viz Cube**, or Visuals ▸ Visualizations ▸ Viz Cube, in every skin mode: six visualization
engines on one cube in a borderless window of its own, turned exactly as cPro-Cube is (the same
`CubeTurntable`, geometry and scene). It is not a skin mode and not docked; a skin-family switch
leaves it open.

- **One visualization at a time.** It replaces the Visualizations window: `VizCubeWindowController.toggle`
  puts the Visualizations window (or a `.wal` skin's AVS window) away first, and
  `WindowManager.showProjectM` / `toggleProjectM` close the cube first. Restored at launch
  (`AppState.isVizCubeVisible`) after the launch completion, and only if no visualization window is up
  by then (`isProjectMVisible`, read live). A restore that fails to open still counts as wanted
  (`VizCubeWindowController.isWantedOpen`), so the next save keeps it; `close` clears it.
- **Faces.** Each face is a `WinampModernVisualizationSurfaceView` (`owner: .standalone`):
  its own `VisualizationGLView`, engine, menu and keys. Its engine change goes through
  `onEngineChange` into `VizCubeState.engines`, never into the app's `visualizationEngineType`.
  Defaults: ProjectM, Tripex, AVS, Goom, Corona, NullPlayer-Fractal.
- **Live front, read-back faces.** At rest only the front surface is unhidden, centred over its face
  and drawn by its own display link; the other five are hidden, so their engines are idle (hiding stops
  a `VisualizationGLView`'s link, showing starts it). While turning every surface is hidden and
  `turntableDrawFrame` reads back each visible face (`renderOffscreenImage`, at `edge × backingScale`,
  a fixed size: a size that changed every frame would rebuild the offscreen buffer every frame) into
  `CubeLayerView.setShared(.visualization, …)` at the full face. A face whose readback fails keeps its
  last picture. The readbacks run one after another on the main thread, so two instances of an engine
  never render at once.
- **Input** is the window's (`intercept`): a drag turns (the press still reaches AppKit so the window
  becomes key), ⌘-drag moves the window, ⌘-arrows turn a quarter (during a snap or spin they retarget it; during a hand turn they are swallowed,
  since the front surface would take ⌘-arrow as its own preset key), every other key goes to the front
  surface's `handleKeyDown` (plain ↑/↓ engine, ←/→ preset, R, C, P). Right-click is the front
  surface's own visualization menu (its engine changes that face only), then a Viz Cube ▸ submenu.
- **Tooltip.** Both cubes' faces carry `CubeTurntable.moveTooltip` ("⌘-drag to move the cube"): on the Viz Cube it is set on each
  face's `VisualizationGLView` (it covers the surface, and a covered view's tooltip never shows), on
  cPro-Cube on each face's `WinampModernMainView` in `install`.
- **Size.** UI Size's edge (`CubeTurntable.uiSizeEdge(on:)`), followed on `.doubleSizeDidChange` while open;
  the faces are cut to the screen it opens on or is sized on (`CubeGeometry.fittedEdge`: the visible
  frame less the 24-point margin), so 300% on a 720-point screen shows a smaller cube. Both cubes size
  in `followUISize`, which skips a cube that is turning and runs again when the turn settles: the Viz
  Cube's change waits out its turn (nothing docks to it), cPro-Cube's turn has already ended
  (`settleNow`). It is otherwise not re-fitted when the window moves to another screen. A `.wal`
  skin's `setScale` changes UI Size (`setUIScaleLevelForSkin`), so an open Viz Cube follows it like
  every other NullPlayer window: deliberate (PR #1030), not a leak of the skin's reach.
- **Driving a turn by key:** `winhelper key` goes to the key window, so after opening another
  NullPlayer window raise the cube first (`System Events`, `perform action "AXRaise"` of its window,
  the process by unix id); `defaults read NullPlayer cubeFront` shows whether the key turned it.
- **Geiss, one face at a time.** Geiss keeps one core per process. A face whose engine change would give
  a second Geiss beeps and goes back to its engine (the menus and the face's own menu both), and a
  saved duplicate restores as its face's default (`VizCubeState.engines`). Geiss already running in a
  skin's box still draws black.
- **Known limits.** A Geiss face restarts its picture every turn (hiding releases the core).
  A turn does up to three synchronous GL readbacks a frame on the main thread: measured in release at
  2x, 6–10 ms a frame at edge 500 (60 fps held) and 9–14 ms at 750 (about 36–50 fps with three faces in
  view). A face that never ran
  sets its engine up on its first readback. A skin script that opens its AVS container without going
  through `toggleProjectM` / `showProjectM` can leave both open.

## Traps already paid for

- **A `CATransaction.begin/commit` in a timer callback commits at once.** AppKit shows and hides the
  real views at the end of the runloop turn, so `CubeLayerView.apply` uses the implicit transaction;
  with its own, every snap left the window empty for one frame.
- **AppKit puts a view layer's anchor at its corner.** `apply` corrects the sublayer transform for it,
  or the vanishing point sits at the window's bottom-left.
- **The window is transparent around the cube, and clicks there go to the window behind.** So the
  scene's own right-click menu (`CubeLayerView.onRightMouseDown`) is only reachable over a mirror,
  mid-turn; at rest, Skins ▸ cPro-Cube is the way to the face menu.
- **A face must not hold a shared surface it is not showing.** When every face kept its own entry,
  each of its `make`, layout, unmount and teardown paths could reach the browser another face was
  showing; the one seen live was a face's `make` path putting its own palette on it. Now only the
  front holds them (above).
- **The library browser is one view in holders of different widths.** The Tiles grid keeps its top row
  across a width change (`ArtTileGridView.setFrameSize`); before that, faces with different column
  counts showed different parts of the library.

## Launching and driving

- `skills/app-control/scripts/launch.sh cube` builds the debug app and launches the cube, verified by
  the `Cube: loaded 6 faces, front F, size …` log line (fewer faces fails). Launching kills the running instance.
- **Keys without the mouse:** `winhelper key <pid> 123–126 command` turns a quarter. A capture right
  after the key (delay 0) catches the turn mid-way; 90–150 ms is already too late.
- **Watching a turn frame by frame:** `screencapture -v -V2 -x -R<x,y,w,h> out.mov`, then
  `ffmpeg -vsync 0 -frame_pts 1` to real frames; a one-frame defect is a brightness spike against
  both neighbours.
- **Mouse input only with the user's OK**, and only through `winhelper`, which refuses to press
  outside a NullPlayer window. A hand-rolled CGEvent drag once dragged a label in the user's browser.
- **Menus by Accessibility:** Skins ▸ cPro-Cube ▸ Face N, and UI Size, via `System Events` menu-bar paths. The
  Windows menu's cPro tab items *add and remove* a tab from the strip (and re-add it at the end); they
  do not open it.
- `bento_tabs.sh --no-launch click:<tab> …` drives the front face's tab strip (needs
  `WINAMP_MODERN_TAB_TRACE=1` and `BENTO_TABS_LOG`; see `app-control`). Give it steps: the default
  suite relaunches, which `--no-launch` refuses. Only the face on screen prints `TABS` lines.
- `WINAMP_MODERN_SURFACE_TRACE=1` logs `[surf/vis]` mount/unmount with the engine object's address —
  one address for the whole session is the shared engine.
- A covered cube window stops painting by design; `WINAMP_MODERN_ASSUME_VISIBLE=1` keeps it painting.
- **Viz Cube:** launch any skin (`skills/app-control/scripts/launch.sh <skin>`), then click Windows ▸
  Viz Cube by Accessibility (`System Events`, the process by unix id); it logs `VizCube: opened, front
  F, edge E, engines …`. `winhelper key <pid> 123–126 command` turns it and a capture with no delay
  catches the turn; a plain `126`/`125` steps the front face's engine (`defaults read NullPlayer
  vizCubeEngines`). Its menu is Visuals ▸ Visualizations ▸ Viz Cube. A restore test needs
  `launch.sh <skin> --restore` on both launches and a ⌘Q quit (`winhelper key <pid> 12 command`), with
  **Save State on Quit** enabled: `--restore` does not switch it on, and with it off quit saves no state,
  so the second launch cannot restore the cube.

## Debugging a live defect

Read `skills/live-ui-testing` first, and `winamp-modern-skin-guide/reference/harness.md` § *Debugging
a live defect*: a face is a `.wal` view, so that workflow applies unchanged. What the cube adds:

- **Decide which picture you are looking at.** At rest the front is the live view; mid-turn every
  face is a mirror (the skin's canvas) plus the cube's own layers (hosted-subview overlay, shared
  library picture, engine readback). A defect only mid-turn is in `CubeLayerView` or the feeds; one
  also at rest on the front face is the `.wal` engine's — reproduce it in `.wal` mode on the same skin
  before touching cube code.
- **A shared-surface defect** (wrong palette, missing browser, black engine): turn on
  `WINAMP_MODERN_SURFACE_TRACE=1` and check which face last mounted it, then `mountsSharedSurfaces`
  and `releaseSharedSurfaces` in `WinampModernMainView`.
- **A transition defect** (flash, jump): record the turn (above) before reading code; the frame tells
  you which layer was missing.
