# Plexamp skin shapes

A Plexamp skin's window can take a shape (Shape, in the player's menu, Windows and Skins ▸ Plexamp; ⌥⌘] and
⌥⌘[; or the button on hover, which Boxed has beside the traffic lights): one for all skins, or with *Same Shape for All
Skins* off each its own. A skin the shape doesn't suit stays Boxed. Boxed is Plexamp desktop's one
opaque window and the only thing the oracle can judge; everything here leaves it byte-identical.

| What | Where |
|---|---|
| the shapes: name, room round the player, where their meshes go, the listener's choice | `PlexampSkin/Shape/PlexampSkinShape.swift` |
| a frame in planes: backdrop, player, queue | `PlexampSkinStage.planes`, `PlexampSkin/Shape/PlexampPlanes.swift`, `PlexampPass` |
| meshes, and the way through them and back | `PlexampSkin/Shape/PlexampShapeMesh.swift` |
| a shape that moves, what it is told of the music, and its own presses and drags (`press`, `drag`, `release`; the view knows no shape's) | `PlexampSkin/Shape/PlexampShapeMotion.swift`, `PlexampSongRing.swift`, `PlexampSolid.swift`, `PlexampGatefold.swift`, `PlexampTurning.swift`, `PlexampDiorama.swift` |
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
goes under them in planes. The backdrop runs on behind a queue with a ground of its own too, which Boxed leaves black: a
shape can show it past the column. It starts out black, as Boxed's window is where a skin paints nothing: Glass's
queue column was see-through without it. A `post` or `feedback` root draws its children inside its own paint, so it splits by
pass (`paint`, `dc.pass`): its fill is the backdrop's and its drawing the objects'.

Measured 2026-12-30 over the 101 corpus skins at 960×640 (`PlexampPlanesTests`): 99 split into a backdrop and objects with
clear room round them. Put back together, all but four are within 0.7 of Boxed's frame (mean, 0 to 255): Glass 6.3, whose
queue is see-through over what Boxed leaves black, and Liquid 5.0, Morphogen 4.3 and Kaleido 1.6, which have blurs or
blends that need the backdrop under them.
Planes cost 0.3 ms a frame more than one picture (debug build, 960×640 at 2x: Glass 8.4 to 8.6, Lava 9.6 to 10.3).

## Unboxed

The player and queue planes with no backdrop. Under each lies a **halo** (`PlexampShapeMesh.isHalo`): the backdrop itself,
shown through the plane's blurred alpha and fading out 16 points round it. It is dark round Vinyl's words and light round
Lava's, since a skin's words were made to be read on its backdrop; a black halo hid the dark words of about half the corpus.
Blurred alpha under 0.03 gets none, or a shade over the whole player (AmpBoy's, 11%) turns into a veil; AmpBoy keeps a faint one.

All 101 skins were looked at on 2026-12-30 (`PlexampPlanesTests` with `PLEXAMP_RENDER_OUT` writes `<skin>-unboxed.png`). None
needs a layer kept: Cassette stands without its deck. A queue column that paints its own ground (9x, Swiss) stays a panel.
Bleeding Edge and Splat don't split and are greyed out (`suits`); the test fails if the list and the corpus disagree.

## Song-shaped

The player at 0.8 of its size inside an outline of 400 points, spaced evenly round a superellipse from the top clockwise and
pushed out by the track's loudness (`PlexampSkinTrackDetails.loudness`). The outline is filled with the backdrop spread
wider (`Paint.ground`), so any skin fits, where the mockup rearranged Bloom's parts by hand. Loudness is spread over its own
range, or a loud record is a plain ring; a stream, or a track not analysed yet, is one. The played part sinks to a third
and is lit in the cover's accent (`artAccent`).

A press on the outline where the skin has no control seeks (`share(at:)`, `Gesture.outline`), a drag goes on round it from
anywhere, and one inside it drags the window. Its edges don't resize where they seek (`seeks`), so the
strip's corner does, or any edge for a stream.

## Solid and Gatefold

Both put the player on one face and the queue on another, so the skin is laid out at `flatSize`, two equal halves
(`isHalved`, `PlexampWindowLayout`), the queue's the right one whatever `queueAt` says. A skin with no queue gets the cover
there. `PlexampEye` is the perspective, in CSS's angles. There is no depth buffer: each motion leaves out the faces
turned from the eye and orders the rest itself, so a press can't find the hidden queue either.

Solid's side takes the colours at the edges of the pictures it joins (`Paint.edge`). It is 3 by 4, or a device's own
proportions where the skin gives them (`scale.fit`: Wheel, GBA SP, Nintendo DS, Silverline; `faceAspect`). It starts still,
where the mockup spins and bobs, and stays as it is left. Gatefold's outer side is the `cover` plane, which hides the player
from the pointer. Its pages are boards 11% of a page thick, with the cover's colours round their sides (`PlexampSolid.rim`), and
the hinge is on whichever face comes to lie inside. The slit their rounded edges leave there is closed by a strip.

Both are turned by dragging any part that is no control (`PlexampTurning`), all the way round, and moved by ⌘-drag anywhere or the bar. Solid, as
Gatefold, turns only once the pointer is 4 points from the press, so a double click's flip runs on through a small move (`testASmallMoveAfterADoubleClickKeepsTheFlip`). Gatefold's
right page also folds on its hinge, from over the player to behind it (`fold`, -179.5 to 179.5 degrees), by its free edge:
the outer quarter of the page where there is no control, the board's side there, and a strip of 6% over the controls too, as queue rows reach the edge
(`grabs`). With the pages together the player's own free edge does too: with the page behind it, that is the one in reach. 140 points of
drag fold it all the way at any size (`travel`), or the pointer runs off a laptop's screen; from flat a drag either way opens it.
Let go, the page goes on by itself to the next of over, open and behind (`rest`), one a drag: left where it was let go, it was hard to open or shut fully.
Shut, its back has the artist and title down it (`PlexampSpine`, the `spine` plane), on both boards' sides with only the groove
between them filled; words too long for it wait two seconds and go by (cut short under Reduce Motion),
dark on a cover with light edges, and fading in over the last of the fold. Shut or opened, by a drag too, it comes to face the eye, its back in view. A click opens or shuts it, and a double click does the same once. The page nearer the eye is drawn last, told by which side of the
plane halfway between the two the eye is on. Its room is 152 points, as a wide sleeve on edge and tilted reaches far past the player. The room doesn't
grow with the player, so the slab is drawn smaller in a pose that would take a corner out of the window (`PlexampEye.scale`), and the sleeve in a large
window or a low wide one (the Gatefold's `scale`). All 101 skins were rendered on 2026-12-30 and a sample looked at.

**The top band:** a shape gives the skin the 28 points Boxed has under its traffic lights (`topInset`), without the desktop's round close button
(`hasHostClose`). Without them every skin sat high, its top against the edge and its bottom empty. A halved shape's queue
keeps 3% of its face clear on each side, off the hinge and the rounded edge, and its own two side margins are made alike
(`isOnOwnFace`): most skins leave out the left one beside the player (`styleBeside`), as Plexamp shows in Boxed.

## Diorama

The backdrop on the front of a thick board (`PlexampSolid.rim`), the cover on its back, and the queue and the player standing out
in front of it. It is turned by hand all the way round and flipped by a double click, as Solid (`PlexampFlippedMotion` is
both), so a plain drag no longer moves the window; until 2026-12-31 it leant 15 degrees after the pointer. The skin's `queue` key
isn't a flip here, as the queue is on the front. Its window is fitted as Gatefold's is.

- **Cut out thick:** what is solid on the two planes has dark sides, copies of the plane a point and a half apart (`Paint.side`). Only what
  is by a part some 20 points across, told by the shadow's blur: sides under words smear them.
- **One depth** for the queue and the player: with one behind the other, a turn hid a strip of the queue and took its clicks.
- The shadow lies close behind, or a turn slides it out as a second copy of the words.
- Bare board is no point of the player (`flat(at:)`), as what is beside it there is another control's place. From behind only
  the sides are drawn, so nothing hidden is found.
- It is drawn smaller in a pose that would leave the window (`PlexampEye.scale`), as Solid.
- What stands out is set lower on the board, and to the side, by what the resting tilt shifts it (`shift`), or it hangs over the top.
- A cover much narrower than its face is shown whole, over itself darkened (`drawCover`).

## Scatter

`PlexampScatter` cuts the whole player (`.whole`, backdrop and all) into rectangles, each a `.panel` with its own offset, turn
and place in the stack. Pressing one on no control lifts it to the top and drags it; ⌘-drag or the bar moves them all.

- **The cut** (`areas(of:)`) is read off the last frame's scene: a box over a third of the player is opened for what is in it,
  parts that overlap are joined, and more than eight are joined, the smallest first. The queue's column is one more. What a layer
  over nearly the whole player shows between them (Baize's table, Amrta's cover) becomes a piece where the gap is large.
  `PlexampPlanesTests` fails if any skin has a control on no piece. It checks only the centres of the qualifying controls
  within the player: small and large ones are excluded and the queue's column is not checked, so it does not catch every missing control.
  With the page scrolled into a queue below, the player is whole (`isScrolled`), as the queue lies across the pieces; they go back with the page.
- **One window** holds them all, not one each: `margins` is the room it has on each side, growing while a piece is dragged and
  fitted when it is let go, with the player's own frame staying put. A piece goes 480 points out at most.
- **Where they were left** is kept for each skin (`plexampScatter.<skin>`) by a piece's middle as a share of the player, so it
  holds at another size: a kept offset is brought within reach (`reach`) when it is cut again. The cut is looked over once a second
  and redone only when the layout changed. Measured 2026-12-31 over the 101 corpus skins (debug build, `areas(of:)`): 0.4 ms a cut on average,
  3.1 ms at worst, at most 10 pieces, so it is not cached.
- **Unbox the Pieces** in the Shape menu (`isUnboxed`) shows each piece as Unboxed does: its objects in their halo, no background, no
  shadow. One choice for every skin; Bleeding Edge and Splat keep theirs, being all background.
- **Closing one:** the piece under the pointer has a ✕ on its top right corner (`PlexampPieceClose`). It stays closed for that
  skin (`Place.isClosed`), and the last one has none, as there would be nothing left to click.
- **The shadows** are each piece's own mesh (`Paint.cast`), not `SkinWindowShadow`, which came late and lay apart from the
  pieces. The 16 points they reach take clicks.
- Shape ▸ Reset Pieces (`reset`) puts this skin's pieces back where they first lay, closed ones too. They stay apart: the player is
  whole only while the page is scrolled into the queue (`isScrolled`).

Under Reduce Motion no shape moves by itself: the outline changes at once with the track, and the slab and the sleeve turn at once.
No shape moves with the beat at all: the user dislikes a window that shakes to the music (2026-12-30). Spill and Membrane were
built and taken out the same day, as weak.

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
the window's: a soft edge or a halo takes clicks, so a shadow is `SkinWindowShadow`'s own window, but for Scatter, whose parts move (`drawsShadow`).
A control takes clicks all over, its clear parts too: `padControls` lays black at 1/255 under each one's frame, or a queue
row would be missed between its words and the click go to the app behind. Not under one over half the player.
`ignoresMouseEvents` is never written on a skin's window: written once, even `false`, it ends all this for good.

## Rules

- A shape that answers a plain drag itself (`takesDrags`) moves by ⌘-drag, over its controls too, and says so in a tooltip,
  as the ClassicPro cube does (`cube-mode`).
- `PlexampSkinWindow.performDrag` moves a shaped window itself: AppKit's drag stops the window's clear top at the menu bar,
  152 points short for a Gatefold.
- Everything in `PlexampSkinMainView` works in the **flat player's** points. `viewPoint` brings a pointer event in,
  `shownPoint` and `shownRect` go out, for a menu's place or an accessibility frame. A `convert(event…)` anywhere else is
  a bug in a shape.
- A drag holds the triangle it began on (`grip`), so a seek pulled past the shape's edge stays at its end, and over another
  piece that lies on top of it. A new press stops a turn that is running on (`PlexampTurning.hold`); a drag keeps its momentum.
- **A slow skin doesn't hold the shape up** (`PlexampTurns`): a turn that is still running when the skin or shape changes (a same-name
  reload too: `changed()` bumps `generation`) is not shown once the change is in. At a tick that finds the skin's frame still being drawn, a shape turned by hand is
  drawn alone, with the skin as last painted, and that frame's own picture is dropped when it is in. Measured on Apollonian (18 ms a frame,
  debug build): the shape at 58 fps, the skin at 50. Holding the skin still instead was tried and disliked. `PLEXAMP_FRAME_LOG` logs these as `PLEXAMP_TURN`.
- Reading the outline takes some 80 ms (an earlier measure) and the strip's place (`spot`) some 6 ms in a debug build (measured 2026-12-31 at 960×640), so both are read once for a still shape
  (`readOutline`, `controlsPlaced`), and never as it is grabbed. A window moved by a drag re-reads the strip's place only if its place changed (`onlyIfMoved`).
- A frame is shown when its planes or its meshes differ from the last's. A shape that moves by itself (`motion`) has to give
  the same meshes twice running once it is still, or the skin never rests.
- Only `Paint.plane` and `.panel` lead the pointer to the player (`isPlayer`); grounds, halos and lines are passed over.
- The shadow's outline is taken again when the picture's size changes, and every `outlineInterval` for a shape whose outline
  moves, or an old one shows through. Where the whole shape moves (Gatefold, Solid) even that trails behind,
  as a ghost of the sleeve half open: the shadow is hidden until the meshes are still.
- The saved frame is the player's, without the room (`frameForPersistence`), as a launch restores it before the skin, and
  so its shape, is loaded.
- **It docks by what is seen** (`PlexampShapeEdges`): the box round the picture's solid pixels, not the player's frame. It is read once
  the shape is still after a change the listener made (shape, skin, size, a turn, a piece moved or closed), never with the track, and the
  windows docked to it follow and are its child windows anew (`movesOfWindowsDockedAllRound`), sliding
  there (`PlexampDockGlide`): one that stayed a child without touching it
  could hold a drag of the player in place, as it moves along and is snapped to. A macOS window's frame is
  always a rectangle, so the Scatter's gaps are in the box. Song-shaped docks by the player's
  frame, which its outline stands out from: docked by the outline's peaks, a window would have a gap to the rest of it.
- **A shaped window** (`PlexampFittedWindow`, `fitsWindow`; the Gatefold and the Diorama so far): still, the window is the picture's box and has its real outline,
  by the window server's private `SLSSetWindowShape`; nothing public does it. The player's view keeps its size and reaches past the window
  (`PlexampWindowContent.trim`), so nothing is drawn anew. Before a frame with other meshes the window has its room back. Measured:
  - The outline must touch all four of the window's edges. One that doesn't jumps by its inset when the window moves, and takes no clicks.
  - The outline is cut 50 ms after the size is set: at once, 1 to 3 of 40 changes flash for a frame, a `CATransaction.flush` between them or not; later, none of 120.
  - The shadow is a window of its own, which is carried along as this one changes: it is away until the window is fitted, and fades in.
  - Setting the window's size takes the outline off; moving, redrawing and hiding it don't. It takes 0.15 ms.
  - It is fitted a tick after its edges are read: a docked window let go of in the same turn is still carried along.
    A new skin's edges are read the same way, so a skin change refits it too (`takeEdges` gives the window its room back first).
  - The window's content view is `PlexampWindowContent`, not the player's view: what is asked of a content view (`dockingInsets`) it passes on.
- **Sized by its own edges** (`PlexampShapeResize`): 6 points inside what is seen, 18 at a corner, the opposite side staying. A control or the page that
  folds keeps an edge, not a corner. Gatefold and Solid keep their proportions. Drags are measured from the press's own place: by the time a big player
  has its room back, the pointer is on its way.
- **The strip** (Minimize, Shape, resize) lies on the skin, on the solid place nearest its bottom right (`spot`), and is hidden while the shape is turned.
- Edges are read once the shape has been still for 0.15 s (`isAtRest`): let go of half way, it is still for a frame or two before it
  goes on, and the docked windows would follow it there first.
- The window is changed under `isReshaping`: a change of shape is not a move, so nothing snaps. AppKit still moves a docked child
  window with its parent's origin, so `setPlayerFrame` puts each docked window back where it was after the room changes.

- The side a shape is left on (the sleeve shut, the slab on its back) is kept for each shape
  (`plexampShapeTurned.<shape>`, `motionAsLeft`), as each change of shape makes its `motion` anew. It is kept when the turn comes to
  rest (a flick's inertia runs on past the release), when the shape changes mid-turn, and on quit (`keepShapeSide`).

## Adding a shape

A case in `PlexampSkinShape` with its `title`, `room` and `meshes`, the last in a file of its own once it is more than a
line. A vertex is in window points, y down, homogeneous: give a turned plane its `w` and drawing and picking both follow.
`testAPointGoesThroughAShapeAndBack` takes every case by itself. Compare it with its mockup,
`~/Library/Application Support/NullPlayer/PlexampShapes/index.html` (not committed: album art and Plexamp captures), and
show the user before the next one starts.

`flat` exists in debug builds only: Boxed's picture through all of the above, for testing it.
