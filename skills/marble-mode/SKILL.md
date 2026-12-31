---
name: marble-mode
description: Marble mode — after a while untouched, or from the menu, every NullPlayer window turns into a 3D marble that drops to the bottom of the screen, can be tossed, and brings the windows back on a double-click. Covers how the windows are hidden and keep drawing, the live pictures, the SceneKit physics and its traps, the hand, the four styles and their shader, the MacBook motion sensor, the idle rules, and how to test it offscreen. Use when changing anything in `Windows/Marble/`, or when windows stay invisible or a new window kind does not turn into a marble. Also Balloon mode, the same engine with balloons that rise.
---

# Marble mode

**Windows ▸ Window Toys ▸ Marble Mode ▸**, and the player's right-click menu, in every skin family: one marble per open
window, showing that window live. Off by default (When Idle ▸ Off). It knows no family; keep it so.

| File (`Windows/Marble/`) | What it owns |
|---|---|
| `MarbleMode.swift` | Settings (`marbleIdleMinutes`, `marbleStyle`, `marbleSize`, `marbleFollowsTilt`), `MarbleSize`, the idle watch, dropping |
| `../WindowStandIn.swift` | Hiding and restoring the windows, `StandInBlockers` (what blocks a drop); shared with `tamagotchi-mode`, the blockers also with `App/Skinning/SkinPerSong.swift` |
| `MarbleMode+Menu.swift` | The one submenu both menus show, and a right-click on a marble |
| `../WindowToys.swift` | **Window Toys ▸**, its ticks, and the toys' right-click menu |
| `MarbleKind.swift` | Marbles or balloons: names, key, styles, `BallPhysics` (`rises` is the one switch between them) |
| `BalloonGeometry.swift` | How a balloon hangs, floats and rights itself: `upright`, `buoyancy`, `drift`, `righted` |
| `BalloonFlight.swift` | What a balloon's body does each frame that a marble's does not: lift, wind, the pull to the glass, hanging |
| `MarbleFeed.swift` | The live pictures: which window is photographed when |
| `MarbleFeed+Trace.swift` | The `MARBLE_FEED_TRACE` log (debug builds only) |
| `../NSWindow+KeptDrawing.swift` | Keeps the hidden windows drawing |
| `MarbleOverlay.swift` | `MarbleOverlay` (the panel), `MarbleView` (presses, accessibility) |
| `MarbleWorld.swift` | The scene and its physics |
| `MarbleGeometry.swift` | Radii, start places, the hand's pull, screen gravity, the Dock's block |
| `MarbleMaterial.swift` | The four styles, the studio they reflect, the shadow |
| `MarbleTilt.swift` | The accelerometer and lid sensor in Apple silicon MacBooks |
| `Breeze.swift` | The wind a moving Mac makes for the balloons, from the accelerometer and gyroscope |
| `BalloonMaterial.swift` | The balloons' styles: colours, shapes, strings and basket |
| `MarbleLens.swift` | From the world to the screen and back: flat, or with depth for the balloons |
| `MarbleGame.swift` | The games: `MarbleGameKind` (names, order), the `MarbleGame` protocol, `GameGeometry` |
| `HoopsGame.swift`, `BubblesGame.swift` | One game each: its targets, rules and looks |
| `GameEffects.swift` | What a score sets off: sparks, shock ring, streaks, words |
| `ArcadeFont.swift` | The games' lettering, Silkscreen |
| `MarbleScoreboard.swift` | The arcade scoreboard over the marbles: rolling digits, hi-score |
| `DockShape.swift` | Where the Dock is: `poll()`, called once a frame |

## Balloon mode

**Windows ▸ Window Toys ▸ Balloon Mode ▸** (⇧⌘B) is a second `MarbleMode` (`MarbleMode.balloons`) with its own settings (`balloonIdleMinutes`,
`balloonStyle`, `balloonSize`, `balloonLift`, `balloonInflation`, `balloonFollowsTilt`). `WindowStandIn` lets only one of them up at a time. The idle watch is one for both kinds (`MarbleMode.startIdleWatch`: one clock, one input monitor, one timer; the first kind whose minutes have passed drops).

- What differs is in `MarbleKind`, and in the looks of its styles (`BalloonMaterial.swift`: latex, foil, hot air). The world asks `BallPhysics` (`rises`),
  never the kind.
- Gravity's sign is turned (`weight` below 0), so a tilted Mac sends balloons to the highest side.
- The body is a plain ball. Each style's shape is a geometry shader, which hands the point on the ball on as the varying `ball`. SceneKit puts the surface and
  fragment stages in one function: a local of the same name in both draws magenta, with nothing logged. So the surface stage is in braces; look at the renders. The string or basket is a child of the ball, sized by its
  scale, with no physics and no hit area. `BalloonFlight.hang` turns the ball upright by itself (`BalloonGeometry.upright`, `righted`), whatever the body's tumble.
  A press hits the sphere, and below it the stretch (`MarbleMaterial.reachBelow`: latex 0.25, hot air 0.34 of a radius) as an ellipse, upright only (`MarbleWorld.marble(at:)`).
- The print's art is clear around the picture, so the rubber's colour shows there; the marbles' art has a backdrop.

- **Inflation** takes off part of the lift near a balloon's height (`BalloonGeometry.buoyancy`), along whichever way is up. Below Full the air drifts, so **the drawing
  never pauses** while such balloons are up; Reduce Motion stops the drift, and then they rest.
- The hand turns them as it does marbles (a trackball; a flick leaves them spinning). Righting is off until the spin is spent, or it fights the hand.
- **They have a room with depth** (`MarbleLens`; flat for marbles): the walls lean along the lines of sight, so a balloon against one is seen at the
  screen's edge at any depth, and a weak pull (`BalloonFlight.home`) brings each back to the glass. `MarbleWorld.places` is where each is *seen*; the hand works
  there and is put back into the world by `lens.placed`. The walls lean, so the hand's target stops `MarbleLens.wallInset` (the radius over the lean's cosine)
  from each edge, not a radius: a balloon held at an edge would otherwise sink into the wall.
- **The breeze** (`Breeze.swift`, on the user's word 2026-12-30): moving the Mac blows the balloons the other way, in all three directions, at a speed in
  proportion to the Mac's. The accelerometer gives no speed, so its readings less gravity are added up with a leak: a push counts, a steady ride does
  not. The gyroscope (page 0xFF00 usage 9, same driver keys and report layout, in degrees a second; its sign against the accelerometer's axes measured on a
  Mac17,2) keeps gravity right through a turn, which would else pass for a push. `Breeze.strength` is the knob. `MarbleWorld.setWind` pushes through
  the balloon's own `damping`, so it ends at the wind's speed. Marbles get no `onWind`, and the gyroscope stays off for them.
- `BREEZE_TRACE=1` (debug builds) logs both sensors and the wind at each reading.

## Games

**Next Game** (⇧⌘G) and **Game ▸**, for marbles only: the check is in `rowsMenu()`. `MarbleMode.game` is not saved and ends with the marbles; each game's best score is (`marbleHoopsBest`, `marbleBubblesBest`).

- **A menu row with a shortcut must not be greyed out by a state that changes without the menu opening.** macOS looks a key up in the menu as last built: ⇧⌘G
  failed from the second drop on (2026-12-30). A press on a marble or balloon activates the app, for the same shortcuts.
- A game lives on the render thread. `MarbleWorld` hands it the marbles once a frame (`step`) and each toss from the edit in `release`; a turn is not a toss.
  A new game is a `MarbleGameKind` case and a class; the world needs nothing.
- **Judge the whole way of a frame, not its end**: a thrown marble goes 75 points in one (`GameGeometry`).
- **`step` answers busy only for what must finish** (the hoop's move, a bubble's return), which must outlast the effects (`GameEffects.length`), or the pause freezes one half way. Drifting bubbles are not busy, so they stand still once the
  marbles rest and the drawing pauses.
- The targets are sized by the largest marble, so Marble Size is no difficulty setting (the user's word, 2026-12-30).
- The hoop's width (`halfWidth`), height (`rows`) and dead rim are what make Hoops easy or hard. By a rough estimate of casual throws, the first width and
  height let in 18%, these 41%.
- To the physics the hoop is two static balls, the rim's ends in the marbles' plane. They are built anew at each place: a body moved there would hit what it
  meets at that speed. Bubbles have no body.
- A bank shot is read from the marble's own turn beside a wall, with no contact delegate. The turn may come in the frame before the
  one that shows it, so both moves count towards how near the wall it was (`GameGeometry.bounces`).
- A bubble is hit on the marble's way against the bubble's own drift. A bubble that regrew in that frame was not there for the way, so it is hit from the next frame. A marble that lies still hits nothing, whatever drifts onto it.
- A resize moves the marbles: each game forgets their last places (no crossing or sweep runs across the jump), and a bubble that is up is put back on the screen. The moves and the game's reset are one edit, so one drain applies both.
- Reduce Motion: a bubble pops and comes back with no animation (`isCalm`), and Hoops' net and rim stay still; the words stay.
- Each score carries the session it was set in (`setGame(_:session:)`): the hi-score is kept whatever is on the screen, and the display takes only the current session's. A late score from an earlier game of the same kind still raises the record on the screen.
- A test that puts a marble somewhere steps it there twice, or the jump reads as a bank shot.

## The live pictures

- **`KeptDrawing` answers `.visible` for the hidden windows' `occlusionState`.** macOS calls a window covered when it is
  behind another app's, whatever its alpha (0.001 and 0.05 too, measured on macOS 27.3), and can at alpha 0; about 25 views in every
  family stop their clocks on that. One replaced getter on `NSWindow` reaches them all, plus a posted
  notification, since they look only when told. It is on only for `WindowStandIn.begin(keepsDrawing: true)`: Tamagotchi's windows rest.
  Display links and Metal drawables run on at alpha 0 (measured on macOS 27.3).
- `Utilities/NSView+Picture.swift` takes a picture: `cacheDisplay`, plus the newest frame of each `GPUPicturedView`, which
  `cacheDisplay` leaves blank. **A new GPU-drawn view must conform**, or its marble is blank there.
- **The view's own render thread copies the frame** (`FrameTap`), scaled on the GPU to the picture's `maxSide` before the
  readback, so a hidden window costs what its marble needs. A copy still in flight when the tap goes off is dropped (a generation
  counter), so a stale picture cannot land after the switch. The terminal black frame is copied too, past the rate limit, so a
  stopped analyzer's marble shows the clear. Calling `renderOffscreenImage` for each picture would step the
  engine a second time. It is only for the picture at the drop, before the tap has a frame.
- `shownPicture` draws each GPU-drawn view at its effective `alphaValue` (its own and its superviews' up to the
  picture's view), so a translucent overlay stays translucent in its marble.
- `MarbleFeed` photographs the windows in turn, within a main-thread budget: many open windows lower the pictures a second, not
  the app's smoothness. One unchanged for a second is looked at only four times a second.
- A new picture redraws a resting world without waking its physics; do not set `isRunning` for one.
- Still blank: VLC's video (`tasks/MISC_TASKS.md` M196) and a web page in a `.wal` skin, drawn in another process.
- Reduce Motion keeps the picture of the drop.
- `MARBLE_FEED_TRACE=1` (debug builds, `MarbleFeed+Trace.swift`) logs each window's new pictures a second and the main thread's share; an absolute folder
  path (starting with `/`) in place of `1` also gets each window's picture; a relative one such as `captures` logs but writes no pictures. A still window reads 0, which is right for a playlist and wrong for a visualizer.

## Hiding the windows

- **Alpha 0, never `orderOut`.** The windows stay `isVisible`, so docking, child windows and the saved
  session see nothing change. macOS passes clicks through an alpha-0 window and may report it occluded.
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
- **Main-thread edits to the physics wait for the render thread.** Gravity, a resize, a grab's restitution, a release
  and a style change (its materials and a balloon's tail) go through `MarbleWorld.edit`, which the next physics step runs.
  The caller sets `isRunning`, or a paused scene would hold them. `wake()` is an empty edit, for a change of wind or the Dock
  that moves nothing by itself: it keeps the frame from reporting rest. The pictures (`setPicture`, and a new style's) are written on the main
  thread without an edit: a new picture wakes nothing, and an older one cannot land on top of it.

- **Full Face takes the tumble back.** Its picture stays turned to the viewer (`MarbleStyle.facesViewer`): the body tumbles as
  ever and the ball inside it is turned against that, but for the roll in the plane of the screen. Mapped onto a tumbling
  marble it showed a seam and a bullseye at the pole. A change of style has to run the scene for resting marbles to turn.

- **A right press let go within 4 points is a click**, and opens the menu; beyond that it is a turn.
- **Turning** (right-drag, ⌥-drag) is the hold with its target left alone, plus the spin the pointer made since the last frame.
  A drag or release belongs to the button that began it: another button's events do not end or move the gesture.
  Movement no frame has seen by the release counts as one more frame, so a quick flick still spins the marble; a release slower
  than `leastSpin` leaves it still.
  Full Face turns like a dial, about its middle; the others like a trackball. While turned or left spinning (`isSpun`) a
  marble has no friction and no `glassRoll`: with its grip it runs off along the floor or stops within a quarter second.

- **The render thread never writes to `MarbleWorld.marbles`**, which the main thread reads without the lock: what it keeps of a
  marble (roll, spin) is in the marble's `Motion` object.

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
- `MARBLE_RENDER_DIR=<folder>` in front of it writes a picture of every style, and with `MarbleGameTests` of each game.
- Live: launch with `-- -marbleIdleMinutes 1` for the idle drop, or click the menu by Accessibility. Each marble
  is an accessibility button whose press restores. Debug builds log `Marble: …`. Capture only the panel
  (`winhelper windows`, the row named Marbles): a screen capture takes the user's other windows with it.

## Debugging a live defect

Read `skills/live-ui-testing` first. Then decide whether it is the picture (`shownPicture`), the hiding
(`winhelper windows` prints each window's alpha) or the world (reproduce it offscreen, as above).
