# Plexamp skin shapes

A Plexamp skin's window can take a shape (Skins ▸ Plexamp ▸ Shape): one for all skins, or with *Same Shape for All
Skins* off each its own. A skin the shape doesn't suit stays Boxed. Boxed is Plexamp desktop's one
opaque window and the only thing the oracle can judge; everything here leaves it byte-identical.

| What | Where |
|---|---|
| the shapes: name, room round the player, where their meshes go, the listener's choice | `PlexampSkin/Shape/PlexampSkinShape.swift` |
| a frame in planes: backdrop, player, queue | `PlexampSkinStage.planes`, `PlexampSkin/Shape/PlexampPlanes.swift`, `PlexampPass` |
| meshes, and the way through them and back | `PlexampSkin/Shape/PlexampShapeMesh.swift` |
| the planes drawn on the meshes | `PlexampSkin/Shape/PlexampShapeRenderer.swift` |
| the window, its docking, full screen and saved frame | `PlexampSkinMainWindowController.wearShape`, `playerFrame` |
| pointer, menus, VoiceOver, shadow | `Windows/PlexampSkin/Shape/PlexampSkinMainView+Shape.swift` |
| minimize, Shape and the resize corner | `Windows/PlexampSkin/Shape/PlexampShapeControls.swift` |

## A frame

`PlexampSkinStage.planes` runs the program and lays the skin out once, as `frame` does, and paints it in up to three clear
pictures in pooled Metal buffers, which are the textures too, so nothing is copied. `PlexampShapeRenderer` draws them on the
shape's meshes into the `IOSurface` the window shows. All of it is on the frame thread.

The backdrop is the root's own paint and its children that cover it with nothing in them to read or touch
(`isBackdropLayer`, the split `queueBackdrop` already makes). Such a layer drawn over the objects (a grain, a vignette)
goes under them in planes. The backdrop starts out black, as Boxed's window is where a skin paints nothing: Glass's
queue column was see-through without it.

Measured 2026-12-30 over the 101 corpus skins at 960×640 (`PlexampPlanesTests`): 99 split into a backdrop and objects with
clear room round them. Put back together, 97 are within 0.2 of Boxed's frame (mean, 0 to 255); Liquid 4.7,
Morphogen 4.3, Kaleido 1.6 and Contact 1.4 have blurs, blends or overlays that need the backdrop under them.
Planes cost 0.3 ms a frame more than one picture (debug build, 960×640 at 2x: Glass 8.4 to 8.6, Lava 9.6 to 10.3).

## Unboxed

The player and queue planes with no backdrop. Under each lies a **halo** (`PlexampShapeMesh.isHalo`): the backdrop itself,
shown through the plane's blurred alpha and fading out 16 points round it. It is dark round Vinyl's words and light round
Lava's, since a skin's words were made to be read on its backdrop; a black halo hid the dark words of about half the corpus.
Blurred alpha under 0.03 gets none, or a shade over the whole player (AmpBoy's, 11%) turns into a veil; AmpBoy keeps a faint one.

All 101 skins were looked at on 2026-12-30 (`PlexampPlanesTests` with `PLEXAMP_RENDER_OUT` writes `<skin>-unboxed.png`). None
needs a layer kept: Cassette stands without its deck. A queue column that paints its own ground (9x, Swiss) stays a panel.
Bleeding Edge and Splat don't split and are greyed out (`suits`); the test fails if the list and the corpus disagree.

## Clicks through the clear parts

Which window a click goes to is decided by the window server, before the app hears of it. Measured 2026-12-30 on macOS 27
with test windows, by `NSWindow.windowNumber(at:belowWindowWithWindowNumber:)` and, for the first two rows, real clicks:

| Window | A click on a clear pixel |
|---|---|
| borderless, an `IOSurface` as the content view's own `layer.contents` | goes through |
| the same with the surface in a sublayer | the window's |
| any with a `CAMetalLayer` | the window's |
| titled, its buttons hidden and its title bar transparent | the window's |
| borderless, changed from titled in place | goes through |
| borderless, with a layer-backed subview | the window's on the subview, through elsewhere; hidden, through |

So a shape is drawn off-screen and shown as Boxed's frames are, its window is borderless, and its controls are small
subviews. **Never give the player a `CAMetalLayer`, an `MTKView` or a full-size sublayer.** Any alpha at all, 1/255 too, is
the window's: a soft edge or a halo takes clicks, and a shadow has to be `SkinWindowShadow`'s own window.
A control takes clicks all over, its clear parts too: `padControls` lays black at 1/255 under each one's frame, or a queue
row would be missed between its words and the click go to the app behind. Not under one over half the player.
`ignoresMouseEvents` is never written on a skin's window: written once, even `false`, it ends all this for good.

## Rules

- Everything in `PlexampSkinMainView` works in the **flat player's** points. `viewPoint` brings a pointer event in,
  `shownPoint` and `shownRect` go out, for a menu's place or an accessibility frame. A `convert(event…)` anywhere else is
  a bug in a shape.
- A drag holds the triangle it began on (`grip`), so a seek pulled past the shape's edge stays at its end.
- A shape's frame is shown when its planes change. One that moves by itself has to say so, or a skin at rest stops it.
- The shadow's outline is taken again when the picture's size changes, and once a second for Unboxed, whose outline moves
  with the skin (`settle`). Another shape whose outline moves has to ask as well, or an old one shows through.
- The saved frame is the player's, without the room (`frameForPersistence`), as a launch restores it before the skin, and
  so its shape, is loaded.
- The window is changed under `isReshaping`: a change of shape is not a move, so nothing snaps and no docked window follows.

## Adding a shape

A case in `PlexampSkinShape` with its `title`, `room` and `meshes`, the last in a file of its own once it is more than a
line. A vertex is in window points, y down, homogeneous: give a turned plane its `w` and drawing and picking both follow.
`testAPointGoesThroughAShapeAndBack` takes every case by itself. Compare it with its mockup,
`~/Library/Application Support/NullPlayer/PlexampShapes/index.html` (not committed: album art and Plexamp captures), and
show the user before the next one starts.

`flat` exists in debug builds only: Boxed's picture through all of the above, for testing it.
