---
name: projectm-milkdrop
description: ProjectM/MilkDrop preset engine inside the visualization window — preset loading, controls, modes, audio sensitivity, beat sensitivity, drag-suspend behavior. Use when editing the ProjectM wrapper, preset folder logic, or its menu.
---

# ProjectM/MilkDrop Visualizer

Renders classic MilkDrop presets using OpenGL. The visualization window has two implementations (classic/modern UI modes) both embedding `VisualizationGLView` for rendering. The same window hosts the ProjectM, Geiss and Tripex engines, switchable from the right-click **Visualization Engine** submenu.

For sibling engines see [geiss-port](../geiss-port/SKILL.md) and [tripex-port](../tripex-port/SKILL.md).

## Access

Open the host window from **Windows > Visualizations** and its controls from
**Visuals > Visualizations**. The engine picker labels the projectM-backed engine **ProjectM**.
`VisualizationType.projectM` deliberately retains its legacy raw value (`ProjectM (ProjectM)`) for
existing persisted preferences; use `displayName` for user-facing text.

## What is ProjectM/MilkDrop?

- **MilkDrop** — iconic Winamp visualization plugin
- **ProjectM** — open-source reimplementation
- Presets are shader-based programs creating infinite visual variety

## Presets

NullPlayer ships 100 bundled presets. Users add their own the way they add skins: they drop `.milk` files
in `~/Library/Application Support/NullPlayer/Presets/` (`ProjectMWrapper.userPresetsFolder`; scanned
recursively, beside the bundled ones; a `Textures` folder inside it joins the texture search path).
ProjectM's engine-only items in the shared menu (`ProjectMWrapper.addMenuItems`, in
`Visualization/ProjectMPresetLibrary+Menu.swift`, targeting `ProjectMPresetLibrary`) are **Open Presets
Folder...**, which makes the folder if needed and opens it in Finder like each skin family's Open Skins
Folder..., and **Rescan Presets**, which reports the bundled and user counts. There is no folder picker
and no remembered folder: the earlier `customPresetsFolder` setting (#223 dropped its menu items, #912)
was replaced by the fixed folder.

Set Current to Default, Rate Current Preset and Favorites are built in the menu itself
(`VisualizationContextMenu.addProjectMItems`, beside the star titles they share one ratings read with) and
target the engine view: their actions are in `Visualization/VisualizationGLView+ProjectMMenu.swift`, so no
host repeats them. `VisualizationGLView.currentProjectMPreset` is the playing preset as the ratings store
keys it; the windows' rating overlay uses it too. Picking a favorite goes through the preset seam
(`selectEnginePreset`), so the host hears it through `enginePresetDidChange`: the windows close the rating
overlay, a skin's slot updates its selection.

### The preset list: one library, scanned off the main thread

**No disk access for presets runs on the main thread.** `ProjectMPresetScan.make()` (in
`ProjectMPresetLibrary.swift`) is the one place that touches the disk: the crash sentinel
(`checkAndHandlePreviousCrash`), the bundled folder, the user's presets folder, the `Textures` check and the
`.milk` walk (`milkFiles(in:)`, which drops crash-blacklisted presets). Both refuse the main queue with
`dispatchPrecondition`.

- **`ProjectMPresetLibrary.shared` owns the list.** The bundled folder, the user's presets folder and the crash
  blacklist are app-wide, so one serial queue scans them and publishes the result (`scan`, on main) with
  `didChangeNotification`. A rescan walks the folders once however many views run ProjectM (the
  Visualizations window, a `.wal` skin's window, the Viz Cube's faces, a `.wmz`/Sonique slot), and an
  engine created after the first scan starts from the cached one without walking again.
- `ProjectMWrapper.loadPresets()` (called where the engine is created, on the render thread) hops to
  main, observes the notification, and applies the cached scan or starts the launch scan
  (`scanIfNeeded`). Applying swaps the list under `renderLock` (the render thread reads it there), hands
  the texture paths to the render thread (`_pendingTexturePaths`, applied in `renderFrame` before the next
  preset load), and loads the preset that was playing when the new list still has it (so a rescan keeps
  it), else the startup preset. Then `onPresetListApplied` tells the host (`enginePresetDidChange`).
- `restoreSelection(_:)` (a window rebuild carrying the live preset across) waits for the first scan
  when it hasn't landed, through `selectionAfterScan`.
- `rescan(prepare:completion:)` runs `prepare` on the queue first: **Restore Disabled ProjectM Presets**
  clears the blacklist (which deletes the sentinel file) that way. Open Presets Folder... makes the
  folder on a global queue before opening it.
- **Ratings and favorites** (`ProjectMPresetRatingsStore`, `projectm_preset_ratings.db`) are read from
  memory: the store opens and loads the database on its own serial queue, and a write updates memory at
  once and SQLite on that queue, in order. A change made before the load lands wins over what was on
  disk (a cleared rating is kept as 0, a removed favorite as false, until relaunch). The library's first
  scan touches `shared` so the load starts beside it, ahead of the first menu. Never add a `queue.sync`
  read: the menu builds its star titles from it on the main thread. Quit is the one blocking wait:
  `applicationWillTerminate` calls `flushPendingWrites()` so a queued write is not lost at exit.

## Controls

**Keyboard:**
- **→ / ←** (or **⌘→ / ⌘←**) — Next/Previous preset
- **Shift+→ / Shift+←** — Hard cut (no blend)
- **⌘↓ / ⌘↑** — Next/Previous engine, in the Visualization Engine menu's order (the standard
  visualization keys: [visualizations](../visualizations/SKILL.md) § *Standard keys*)
- **R** — Random preset
- **Shift+R** — Random preset (hard cut)
- **L** — Lock/unlock preset
- **C** — Cycle modes (Off → Auto-Cycle → Auto-Random)
- **F** — Toggle fullscreen
- **Escape** — Exit fullscreen

**Context Menu:**
- Current Preset (name + index)
- Next/Previous/Random Preset, Lock Preset
- Manual Only / Auto-Cycle / Auto-Random
- Cycle Interval (5s/10s/20s/30s/60s/2min)
- Presets submenu, Audio Sensitivity, Beat Sensitivity, Fullscreen
- Set Current to Default, Rate Current Preset, Favorites, and the preset-folder items (see Presets)

**Menu bar:** **Visuals → Visualizations → Restore Disabled ProjectM Presets** re-enables any presets that were auto-disabled after a suspected crash (see Crash Detection & Blacklist below). The item shows the disabled count and is disabled when there are none.

## Modes

| Mode | Behavior |
|------|----------|
| **Manual Only** | Presets only change via user input (default) |
| **Auto-Cycle** | Advances to next preset sequentially at interval |
| **Auto-Random** | Jumps to random preset at interval |

Auto-switching modes are disabled by default for stability — some presets may glitch during transitions.

Cycle mode and interval are persistent user preferences, shared by every host, read and written
through `VisualizationCycleSettings` and run by the shared `VisualizationPresetCycler` (the
`visualizations` skill § *Context menu and auto-cycle*: every engine has the same block):
- Mode: `projectM.cycleMode` (`off`, `cycle`, `random`)
- Interval: `projectM.cycleInterval` (seconds, default 30)

## Audio Sensitivity (PCM Gain)

Amplitude of audio samples fed to the visualization engine:

| Preset | Gain |
|--------|------|
| Low | 0.5× |
| Normal | 1.0× (default) |
| High | 1.5× |
| Intense | 2.0× |
| Max | 3.0× |

Persisted: `projectMPCMGain` (UserDefaults)

## Beat Sensitivity

- **Idle**: 0.2 when audio is quiet/stopped
- **Active**: user-configurable (default 1.0)

Persisted: `projectMBeatSensitivity` (UserDefaults)

## Technical

- **Rendering**: OpenGL 4.1 Core Profile via NSOpenGLView
- **Frame Rate**: 60 FPS via CVDisplayLink
- **Audio Input**: PCM waveform data from AudioEngine
- **Beat Detection**: built-in projectM beat sensitivity
- **Rendering lifetime — the view must be in a *visible* window before it will start.** `startRendering()` requires `window.isVisible`, and the only thing that restarts a stopped link is an occlusion change resuming one that was stopped *because* of occlusion. A `VisualizationGLView` added to a window that has not been ordered in yet is refused once and never asks again: it renders black forever while everything around it draws. Any host that builds the view before showing its window must call `resumeRenderingAfterWindowTransition()` afterwards. The window views do this implicitly (their windows are on screen when the view is made); the `.wal` skin surface calls it from `setSceneVisible`/`setAuxiliaryWindow`, because a skin's AVS window is created hidden and opened later.
- **A resize that lands mid preset load is retried, not lost.** `setViewportSize` records the size
  only once `projectm_set_window_size` is applied; recording it first made the next frame's identical
  call a no-op, so projectM kept drawing at its creation size (a cast after an engine switch filled
  only the left of the frame).
- **libprojectM 4.1 always presents into framebuffer 0.** It has no render-to-FBO call. When a host has its
  own framebuffer bound (`VisualizationGLView.renderOffscreenImage`: the Viz Cube mid-turn, cPro-Cube's
  engine readback, a `.wmz`/Sonique effects box), `ProjectMWrapper.present(into:)`
  (`Visualization/ProjectMWrapper+OffscreenPresent.swift`, called from `renderFrame` with the target read
  *before* the render, since projectM leaves 0 bound) blits the frame from 0
  into it and leaves it bound, so the dancer drawn after it and the readback both see it. Without the
  copy the readback read framebuffer 0 by accident and the dancer, drawn into the empty target, was lost.
- **Drag suspend**: ProjectM rendering is suspended for the duration of any window drag (`.windowDragDidBegin` / `.windowDragDidEnd` from `WindowManager`). This prevents WindowServer stalls on Apple Silicon caused by simultaneous OpenGL compositing and window repositioning. If adding window-movement code that runs outside a drag, do NOT rely on ProjectM being suspended — the suspend is drag-scoped only.

## Crash Detection & Blacklist

libprojectM can SIGSEGV/SIGBUS on a buggy preset (bad shader compile, the null-texture deref in `FinalComposite::LoadVariables`). To keep one bad preset from crashing the app on every launch, `ProjectMWrapper` disables ("blacklists") a preset that crashes and skips it when building the preset list.

**How it works (`ProjectMWrapper.swift`, `// MARK: - Crash Detection`):**
- The **crash sentinel** file (`~/Library/Application Support/NullPlayer/projectm_crash_sentinel.txt`) is written **only from a fatal-signal handler** (`_pmCrashSignalHandler`), never eagerly. On first preset load, `installCrashHandlersIfNeeded()` installs process-wide **SIGSEGV/SIGBUS** handlers (only those two — SIGABRT/SIGILL are left alone so Swift runtime traps aren't misread as preset crashes).
- `armCrashSentinel(presetPath:)` copies the current preset path into a signal-handler-readable C buffer and stays armed for the preset's **entire** display lifetime. If libprojectM faults at any point — load, first frame, or minutes into steady state (the #328 null-texture deref referencing a freed texture) — the handler writes the armed path to the sentinel, restores the prior disposition, and re-raises so the crash still surfaces normally.
- On the next launch, `checkAndHandlePreviousCrash()` (once per process) reads any sentinel file → the named preset crashed → it's added to the persistent blacklist (`projectMCrashedPresets` in UserDefaults) and left out by `ProjectMPresetScan.milkFiles`.
- `disarmCrashSentinel()` (called from `deinit` / `applicationWillTerminate`) clears the armed flag so a fault during/after teardown isn't blamed on the last preset.

**Why signal-driven, not time-based:** the sentinel is written *only* when a fatal signal actually fires. A clean quit, a force quit, or a dev build script's **SIGKILL** raises no catchable signal, so no sentinel is written and no healthy preset is blacklisted. An earlier fix eagerly wrote the sentinel on load and relied on a clean-teardown clear; any non-render termination left it behind and blacklisted the innocent on-screen preset (over many launches this disabled healthy presets — for some users, all of them). A settle-window variant would have fixed the false positives but missed exactly the late steady-state texture crashes the blacklist exists for; the signal handler catches those at any point in the preset's life. **Async-signal-safety:** the handler only reads file-scope globals and calls `open`/`write`/`close`/`sigaction`/`raise`; all state it touches is initialized in normal context before handlers are installed.

**Recovery:**
- **User-facing:** **Visuals → Visualizations → Restore Disabled ProjectM Presets** → `MenuActions.resetProjectMPresetBlacklist` → `ProjectMWrapper.clearCrashedPresetsBlacklist()` + reload.
- **Automatic one-time reset:** `clearErroneousBlacklistOnce()` (gated by `projectMBlacklistErroneousResetDone`) wipes the untrustworthy accumulated list once, to recover installs blacklisted by the earlier eager-sentinel behavior.

## Key Files

- `Windows/ProjectM/ProjectMWindowController.swift` — window controller (classic)
- `Windows/ProjectM/ProjectMView.swift` — container with classic chrome
- `Windows/ModernProjectM/ModernProjectMWindowController.swift` — window controller (modern)
- `Windows/ModernProjectM/ModernProjectMView.swift` — container with modern chrome
- `Visualization/VisualizationGLView.swift` — OpenGL rendering (shared)
- `Visualization/VisualizationContextMenu.swift` — the one context menu all three hosts build (`VisualizationMenuTarget` supplies the engine and the actions; `Options` whether Fullscreen/Close apply)
- `Windows/WinampModern/WinampModernVisualizationSurfaceView.swift` — the third host: the engine inside a `.wal` skin's own AVS window ([winamp-modern-skin-guide](../winamp-modern-skin-guide/reference/components.md))
- `Visualization/ProjectMWrapper.swift` — ProjectM library wrapper
- `App/ProjectMWindowProviding.swift` — protocol abstracting classic/modern

## Troubleshooting

**Black screen**: ProjectM requires OpenGL 4.1; check Console.app for projectM init errors; try reloading presets. If the view was added to a window that was still hidden, the display link was never started at all — see **Rendering lifetime** under Technical; in a `.wal` skin's window the DEBUG line `WINAMP-MODERN-VIS: resume … rendering=<0/1>` answers it directly.

**No presets loading**: verify preset files exist in the bundle or in `~/Library/Application Support/NullPlayer/Presets/` (`ProjectMWrapper.userPresetsFolder`), and read the `ProjectMPresetLibrary: Scanned N bundled and M user presets` log line.

**Fewer presets than expected / presets missing**: a preset that crashed on load was auto-disabled (see Crash Detection & Blacklist). Restore them via **Visuals → Visualizations → Restore Disabled ProjectM Presets**. If they were disabled by mistake rather than a real crash, they'll stay restored; a genuinely crashing preset disables itself again on next load.

**Choppy animation**: close other GPU-intensive apps; try a different preset.

**Black window after switching engines** (presets still logging `Preset loaded`): check the preset before the GL path. Preset 0, `$$$ Royal - Mashup (385)`, is nearly black on the `audio-long` sine sweep; step presets with the right arrow and measure. Tripex's leftover GL state does **not** blank ProjectM — an A/B with and without `resetSharedGLState()` drew the same (2026-10-17); it blanks Geiss (see [geiss-port](../geiss-port/SKILL.md)).

**Crashes during preset switching**: fixed by disabling soft cuts (blended transitions); check Console.app for `projectM` errors.

**Null texture pointer crash**: fixed by removing direct OpenGL calls from `reshape()` — the render thread now handles all viewport updates safely.
