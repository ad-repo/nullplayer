---
name: marble-mode
description: Marble mode — after a while untouched, or from the menu, every NullPlayer window turns into a 3D marble that drops to the bottom of the screen, can be tossed, and brings the windows back on a double-click. Covers how the windows are hidden, the SceneKit physics and its traps, the hand, the four styles and their shader, the MacBook motion sensor, the idle rules, and how to test it offscreen. Use when changing anything in `Windows/Marble/`, or when windows stay invisible or a new window kind does not turn into a marble.
---

# Marble mode

**Windows ▸ Marble Mode ▸**, and the player's right-click menu, in every skin family: one marble per open
window, showing that window's picture. Off by default (When Idle ▸ Off). It knows no family; keep it so.

| File (`Windows/Marble/`) | What it owns |
|---|---|
| `MarbleMode.swift` | Settings (`marbleIdleMinutes`, `marbleStyle`, `marbleSize`, `marbleFollowsTilt`), `MarbleSize`, the idle watch, dropping |
| `../WindowStandIn.swift` | Hiding and restoring the windows, `StandInBlockers` (what blocks a drop); shared with `tamagotchi-mode` |
| `MarbleMode+Menu.swift` | The one submenu both menus show |
| `MarbleOverlay.swift` | `MarbleOverlay` (the panel), `MarbleView` (presses, accessibility) |
| `MarbleWorld.swift` | The scene and its physics |
| `MarbleGeometry.swift` | Radii, start places, the hand's pull, screen gravity, the Dock's block |
| `MarbleMaterial.swift` | The four styles, the studio they reflect, the shadow |
| `MarbleTilt.swift` | The accelerometer and lid sensor in Apple silicon MacBooks |
| `DockShape.swift` | Where the Dock is: `poll()`, called once a frame |

`Utilities/NSView+Picture.swift` takes the pictures: `cacheDisplay`, plus a readback of each visualization.
Other GPU-drawn views (the Metal spectrum) come out blank. Pictures are taken once a drop, not live.

## Hiding the windows

- **Alpha 0, never `orderOut`.** The windows stay `isVisible`, so docking, child windows and the saved
  session see nothing change. macOS passes clicks through an alpha-0 window and reports it occluded.
- **Never write `ignoresMouseEvents` on a skin window.** Written once, even `false`, the window stops
  passing clicks at alpha 0. `WMPVideoSurface` already writes the video window's, so `hide` switches that one.
  The overlay's own is switched by a 60 Hz look at the pointer.
- Windows on other screens become marbles too, on the player's screen, and are hidden with the rest.
- The windows are `WindowManager.visibleWindows()`, plus the DSP windows (`SoundEffectWindowController.openWindows`),
  the debug console and the Viz Cube (`WindowStandIn.openWindows`). A window kind the window manager does not list goes in `WindowStandIn.openWindows`.
- A script's new alpha while marbled is kept and given to the window on return, zero included: the observer ignores
  the mode's own writes by `WindowStandIn`'s `HiddenWindow.writing`, not by the value.
- **Blockers:** `.fullScreen` covers a `.fullScreen` style, a `.screenSaver`-level window (ProjectM and PeppyMeter's
  custom fullscreen) and the Cube's zen. `.modal` covers a modal session, an attached sheet, and a visible `.modalPanel`
  window (the account and station dialogs, which have neither).
- **The windows come back by themselves** when the set of open windows or the skin changes (the skin includes the Cube's
  face skins), the displays change, Compact Mode starts (its sweep would otherwise adopt the panel), the Dock icon is clicked, or a file is opened from Finder (`WindowManager.handleAppReopen`, which both paths call).
- **Never observe `UserDefaults.didChangeNotification` with `queue: .main`.** The state save writes defaults off main while sleep
  or a quit holds main waiting for it: the two deadlock (#1292).
- Compact Mode's orphan sweep skips any `StandInPanel`: the dismissing panel fades out on its own.

## Physics traps

- **A unit is 100 points.** Bullet is made for bodies about a unit across.
- **SceneKit multiplies the two surfaces' restitution.** 0.42 on both is a dead 0.18.
- **No `continuousCollisionDetectionThreshold` on a marble.** Past that speed Bullet eats the bounce: a small marble from
  900 points came back up 10, not 274. The thick walls stop a hard throw without it.
- **Do not set a held marble's velocity.** That is unlimited force: past an edge or into a pile it shakes for as
  long as it is held. The hand is a force with a limit and damping (`handAcceleration`), and its target
  stops a point short of the walls.
- **Flush after changing the scene in a test** (`SCNTransaction.flush()`): with no run loop to commit it, a new
  gravity or physics shape silently does nothing, which reads like SceneKit ignoring it.
- **A body's `velocity` is current only in the physics callback**; elsewhere it is the last one set.
- **Rolling needs its own drag** (`rollingDrag`): SceneKit's damping fades a slow roll for 20 seconds. It is also the
  least tilt that counts, 0.3 degrees: just under what a Mac lying still reads. The sideways lean at the drop is
  taken as level (`MarbleTilt.level`), so no dead zone is needed for a desk that is not.
- **`isPlaying = false` does not stop the drawing.** Any write to the scene from the physics callback brings another
  frame, with "paused" in the log. `MarbleView.isRunning` pauses the scene too; check with `sample`, not the log.
- **The physics rolls a marble only on an edge.** On a leaning screen it rolls on the glass too: `glassRoll`, by how
  hard gravity presses it there.
- **The Dock is a kinematic block** (`DockShape` finds it, `MarbleWorld.moveDock` slides it). The panel reaches the
  screen's very edge and the Dock draws over it. No one source gives a hiding Dock's shape: the window
  server's rectangle (`SLSGetDockRectWithOrientation`, undocumented) has its edge and extent but thickness 0 even
  while it is out, and `CoreDockGetRect` caches it, one icon out of date after launch; the Dock's layer 20
  window is on screen from the start of the slide in to the end of the slide out. Hence the thickness worked out from the icon size, the slide at the Dock's measured pace, and marbles that
  come down about 0.2 s after the Dock does. Accessibility is exact but needs the user's permission. A test
  that feeds `setDock` proves only the physics: check the reader against the real Dock.
- **Rendering stops once every marble is at rest** (`onRest`); anything that moves one sets `isRunning` again. The
  rest carries the `MarbleWorld.changeCount` it had seen, and the pause is skipped if a change came after it. A frame that
  drains an edit reports no rest: the edit came after that frame's step, so the next frame judges the marbles under it.
- **Main-thread edits to the physics wait for the render thread.** Gravity, a resize, a grab's restitution and a
  release go through `MarbleWorld.edit`, which the next physics step runs. The caller sets `isRunning`, or a paused
  scene would hold them.

## The motion sensor

There is no public API. `MarbleTilt` reads HID page 0xFF00 usage 3 (transport SPU); reports begin only once
the `AppleSPUHIDDriver` with `dispatchAccel` is told to report, which needs no admin right (measured on a
Mac17,2, macOS 27.3). It is on only while there are marbles, and the driver's values are put back after. macOS
marks the service `motionRestrictedService`, so a later release may refuse; the marbles then keep plain gravity.
Only `stop()` puts the driver back: a normal quit does it through `applicationWillTerminate` (`WindowStandIn.restore()`), a crash
leaves it reporting at 16 ms until the next restart. The lid is asked for about six times a second, on the main thread, at 0.7 ms a call.

Readings are gravity in the base's axes (right, away from the user, out of the keyboard; -1 up on a desk).
`MarbleGeometry.screenGravity` turns them into gravity along the screen with the lid's angle (page 0x20 usage 0x8A,
feature report 1, whole degrees; readable without switching anything on). It is true physics, on the user's word: a
threefold tilt back sent the marbles to the top at a touch.

## Testing

- `swift test --filter 'Marble(World|Geometry)Tests'` steps the real scene offscreen in about a second.
  **Step it at uneven frame times** for anything that might shake: even ones hid a 14-point shake.
  Drops are random, so repeat a crowded case.
- `MARBLE_RENDER_DIR=<folder>` in front of it writes a picture of every style.
- Live: launch with `-- -marbleIdleMinutes 1` for the idle drop, or click the menu by Accessibility. Each marble
  is an accessibility button whose press restores. Debug builds log `Marble: …`. Capture only the panel
  (`winhelper windows`, the row named Marbles): a screen capture takes the user's other windows with it.

## Debugging a live defect

Read `skills/live-ui-testing` first. Then decide whether it is the picture (`shownPicture`), the hiding
(`winhelper windows` prints each window's alpha) or the world (reproduce it offscreen, as above).
