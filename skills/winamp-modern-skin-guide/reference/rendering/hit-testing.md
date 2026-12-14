#### Region clipping

A script can clip one control to a shape taken from a greyscale **map** bitmap. `Region` is created
by the same bare `new` as `Map`/`Timer`/`List`, and `Region.loadFromMap(map, threshold, reversed)`
settles its role; the map's red channel is read as a 0–255 position, `reversed` keeping every pixel
at or below the threshold and the plain form everything at or above. `Layer.setRegion(r)` applies it,
`Layer.setRegionFromMap(map, threshold, reversed)` is the same without the intermediate object, and
`Region.offset(dx, dy)` moves the shape in map pixels.

The renderer draws from the graph and nothing else, so `setRegion` stamps the region onto the object
as namespaced `nullplayer.script.region.*` attributes and makes a graph change — the same route
`play`/`gotoFrame` take. `WasabiSceneRenderer.applyRegionClip` turns them into a `CGContext.clip(to:
mask:)`, and the mask is decoded **without** the colour theme's gamma: a map's channels are data, not
artwork, and skins routinely put maps in a `gammagroup` (T800 puts its in `Background`) which would
move every threshold. The mask is placed at its **natural size** at the object's origin, not
stretched to the object's rect — a region is a set of map pixels. A map that cannot be resolved
leaves the object unclipped.

**A region adds to what a click can reach and never takes anything away**
(`WasabiSceneRenderer.scriptRegionContains`). A point is the object's if its artwork paints there
*or* its region covers it. Both halves were paid for. The *add* half is Itemskin (B111): its volume
display `vol` is a hollow 65x7 outline, and `volume2.maki` makes the whole strip live with
`loadFromBitmap("volumeregion")` + `setRegion`, a solid bitmap. Tested against the outline alone,
every click inside it fell through to the window, so the skin's only volume control was dead. The
*never removes* half is T800, which drags its volume across the whole strip while a threshold region
clips most of it away. The corpus gate (`RENDER_CLICKABLE=1`, 2026-09-28) moved three skins, all
falls and all unlocked: Itemskin's `vol`, BLAKK's two seek bars (`blakk.bb.seek-empty`,
`blakk.remote.seekempty`, which now seek to the clicked point) and Bio-Nid's `VolumeAnim`.

**A region group's mask is part of the clip, for the pointer too** (B249). A group whose
`background` it does not paint (`drawbackground="0"`) clips its descendants to that bitmap's alpha
(ArmorAmp's blade-shaped spectrum screen). The mask travels down the scene with the clip rect in one
value, `WasabiClip { rect; masks }` on every node, which the draw applies and `object(at:)` tests
(`WasabiMaskClip.contains` reads the mask the draw clips to, through `WasabiResourceCache.maskContains`,
which also answers script regions; both masks are stored bottom-up and read top-down), so a control in a
masked-off corner is neither drawn nor clicked. The group's own hit region is a different question
with the same answer: a group's `background` is its region whether it paints it or not, the way a
layer's artwork is, so the group is hit through that alpha always, and only an unpainted one also
clips its children — a painted background already shows the shape the children sit on.

#### A see-through hole in the body still catches the press (2026-11-10)

The window server hands a press on an alpha-0 pixel to whatever is behind the window, before
`hitTest` is ever asked. Outside the silhouette that is right, but LiquidStar's body has a
see-through star at its centre, and a click there brought the app behind it to the front.
`WinampModernHoles` (built by `WinampModernCanvas` whenever a frame changes the outline) flood-fills
the alpha-0 pixels from the window's edge. Whatever stays unreached is a hole, and the view backs it
with alpha-1 black in a sublayer under every hosted surface (`presentHoleBacking`), which the eye
cannot see and the window server delivers. `hitTest` claims it (`self (hole)` under
`WINAMP_MODERN_DRAG_TRACE=1`). `.wal` only. A hole that opens to the edge, such as a notch or a gap
between two arms, is outside the window and stays click-through.

**A container a script creates (`dynamic="1"`) backs no hole** (`Job.backsHoles`). Those are
overlays: ipamp14's `cont.clear.ml` is a frame with a see-through client that its
`standardframeML.m` keeps over the Media Library window, and the client is how the library shows
and takes clicks. Backed, the whole 560x340 client caught every press meant for the library.

#### Hit testing: who owns a point

`object(at:)` walks the scene in reverse (`sceneNodes()` is a pre-order DFS, so reversing puts every
object ahead of its own parent and every later sibling's subtree ahead of an earlier one), then
alpha-tests the node's bitmap. **The region is every pixel the skin actually painted — `alpha > 0`,
Wasabi's own rule** (`WasabiRenderer.regionAlphaFloor`). It was `> 8` until B27, to shrug off
anti-aliased fringes, and that threshold quietly assumed artwork drawn at full opacity. A skin is
under no obligation to oblige: LOBE draws its entire button set as glassy discs whose **maximum**
alpha is 79/255, each icon engraved into its disc at alpha **3** — a hole exactly where a user aims.
Thirteen of its twenty-three main-window controls were dead at their own centre, and because the
click then fell through to whatever layer sat behind them the window read as *inert* rather than as a
button that had missed. Two things make that diagnosis reachable: its `toggle-always-on-top` uses the
same artwork and worked, because `rectrgn="1"` skips this test (the control experiment), and
`RENDER_CLICK` names the object the click **fell through to**, never the one it rejected — so check
the intended target's own artwork alpha before theorising about z-order. When lowering a region
threshold, check the skin's hover/pressed overlays: they sit directly above the control and are often
opaque, and what keeps them out of the way is `ghost="1"`, which `object(at:)` honours first.

**The gate this change needed, and its result.** Lowering a hit-test floor moves no pixels, so no render sweep applies; the regression vector is the opposite direction — a non-ghost layer with faint-but-non-zero alpha drawn *above* a control, which used to let a click through and now takes it. `WINAMP_MODERN_RENDER_CLICKABLE=1` across the installed corpus at both floors settles it: **28 skins, 231 layouts, 124 → 111** rejected-but-scripted objects and **zero rises anywhere** (2026-08-21). A *fall* is the fix working — LOBE `main/normal` 7 → 1, `main/switch` 4 → 0, micro 7 → 4. Run it that way for any future change to `object(at:)`.

Two rules about *which* objects may claim a point:

- **A container has no region of its own — its children supply one.** A `group` (or `layout`) is
  claimable only where it paints a `background`. MMD3 declares `<group id="main.mmd3" move="1">`
  **last** in its layout, covering the whole window, so accepting a bare group for `move="1"` made it
  swallow every click that was not over one of its own children: the drawer tabs, the colour-theme
  strip, and the EQ tabs (all declared *before* it) were completely dead while the play buttons
  *inside* it worked, which is exactly what the bug report said. Window dragging is a separate policy
  (below) and is unaffected.
- **`rectrgn="1"` *is* the object's region — its whole rect, artwork or not.** Skins use a bare layer
  with it as an invisible click target (Love is War Miku switches its visualization mode through
  `visual.trigger`, a layer with no image at all), and a hit test that insists on a bitmap can never
  reach one. It also **settles the alpha question**: `object(at:)` skips its bitmap alpha test for a
  `rectrgn` object, because testing the artwork anyway contradicts the attribute. Defix's four
  main-window buttons are `rectrgn="1"` icons drawn as outlines, and a click landing in a transparent
  gap fell straight past the button onto the `ButtonBG` panel behind it — so its first and fourth
  buttons (playlist and video) were completely dead while the second and third, denser under the same
  point, worked. That reads as "two of my buttons are broken", not as a hit test disagreeing with a
  declared region. Only objects that *have* a bitmap are affected; a bare `rectrgn` layer never had an
  alpha test to skip.
- **A slider's drawn thumb is the slider's, even past the slider's box** (B378, 2026-11-05, the user's
  ruling). `object(at:)` asks `lands(_:on:)` of each node, which for a slider is its frame or
  `sliderThumbFrame` (the hovered thumb, `sliderThumb`, where `drawSlider` places it), so a point on
  the thumb is the slider's before anything under it; the alpha region applies only inside the frame. Enya_Winamp_3_Skin's EQ bands are
  `w="3"` sliders under a 5-px thumb, and a press on either outer column of the knob landed on the
  bar layer behind it. The value still maps from the slider's own box, clamped.
- **A wholly clear layer a script hooks a press on is its rect** (2026-10-25). An empty region is no
  region. Official Trapt's volume and seek are `customvol.m`/`customseek.m` surfaces on
  `volume.png`/`seek.png`, transparent in every pixel, shaped by a `Map` the script reads at the
  click; alpha-tested, both were dead. Unhooked, such a layer stays see-through. 40 corpus skins
  carry a clear non-ghost layer, almost all named as traps (`resize*`, `trigger`, `*Catch`,
  `vis.mousetrap`, `*switch`); only a hooked one changes (`isClearMousetrap`).
  **Only for a button its script hooks** (2026-10-25): the view's left press and release ask
  `object(at:button: .left)`, its right ones `.right`, and the claim checks that button's events
  (`hasPressBinding(for:button:)`). Ebonitefix stacks a clear `vis` layer that opens its menu on a
  right-click over `local.cdcover`, whose double-click opens the track's folder, and the author's two
  tooltips say both work in the one box; claimed by any button, the cover was unreachable. Hover,
  menus and the harness pass no button and count either.
- **So is a hooked layer under Layer FX** (2026-10-25): the warp moves its pixels off its bitmap, so
  the bitmap's alpha says nothing about where it is drawn. Official 28 Days Later's volume knob is a
  90x90 layer whose only artwork is a 6x2 dot `fx_onGetPixelR` turns, and `player.maki` reads
  `volume.map` at the press. The runtime answers through `layerFXEnabledProvider`, never by
  evaluating the mesh. `RENDER_CLICKABLE` over the 19 gold+silver skins that enable FX and bind a
  press, rule off then on: four knobs fall off the list (28 Days Later, JRS `BassKnob`, EPS
  `VolumeKnob` on both EQ layouts, jvc.tape `volumeknob`) and nothing rises.
- **A self-playing `animatedlayer` is hit on the frame showing** — see `rendering.md` → the union of
  its frames, which still holds for one a script steps.
- **A `center_image="1"` face is hit where it is drawn** — at its own size mid-box, not mapped
  across the whole button (`centeredImageRect`, shared with the draw).
- **`animatedlayer` is clickable like `layer`.** MMD3's rotary volume/bass/treble knobs are animated
  layers whose scripts hook `onLeftButtonDown`; leaving the type out of `isInteractive` meant no click
  ever reached them.
- **A command on the *second* click or the right button makes an object claimable too** (Phase 36).
  `dblclickaction=` / `rightclickaction=` are commands like `action=`, and for a `<text>` they are
  usually the only one it has: a song title is not one of the interactive types and carries no
  `action`, so before this every double- and right-click on one fell through to the background layer
  behind it. `ghost="1"` still outranks the attribute — `object(at:)` drops a ghost before
  `isInteractive` is consulted at all, which is what keeps multipass's `ghost="1"` playlist ticker
  (which carries `dblclickaction` anyway) from swallowing clicks meant for the list.
- **A press on no control goes to the layout when its script takes presses** (B183). The stock
  notifier is nothing but `ghost="1"` artwork over a layout whose script raises the player from
  `notifier_layout.onLeftButtonDown`. So for such a layout the view's `hitTest` counts ghost artwork
  as painted (`containsVisiblePixel(at:includingGhosts:)`), and `pressTarget(at:)` hands the press
  to the layout when `object(at:)` finds nothing.
- **Ghost artwork is window, in every layout** (2026-10-20). The rule above used to stop there and
  leave any other window click-through where only ghosts paint. Dronev11's compact player is
  `ghost="1"` from edge to edge — frame, display, overlays — so every press fell through to the
  desktop and the player could not be dragged at all (`WINAMP_MODERN_DRAG_TRACE`: `hitTest … -> nil
  (no visible pixel)` over solid bezel). A ghost passes its press *on*, to the layout; it does not
  make its pixels desktop. `hitTest` now counts ghost pixels for every layout and `pressTarget`
  gives such a press to the layout, which `shouldDragWindow` drags. A ghost still never *takes* a
  press, so which control wins is unchanged; only fully transparent pixels click through.
  `WINAMP_MODERN_DRAG_PROBE` does not see this — it samples `object(at:)` through the drag policy,
  not the view's `hitTest`, and measures only each container's first layout.

#### The three action attributes (Phase 36)

An object may carry `action=`, `dblclickaction=` and `rightclickaction=` **independently**, and skins
do: multipass's song title has the last two and not the first. The view performs each on its own
gesture — `action` on the click, the other two after `onleftbuttondblclk` / `onrightclick`, both gated
on press and release agreeing on the target. Only `action` flips a togglebutton or falls through to a
`cfgattrib` binding; the other two are plain commands.

When the released object's script also handles `onLeftButtonDblClk`, the host main menu that click
asks for waits out the double-click interval, and a second press cancels it (`menuWaitsForDoubleClick`,
read from the event in flight because the request can come from the script by way of `actionRequested`).
The menu's tracking loop would otherwise take the second press: cPro2 minimal opens the menu on one
click and quits on two (B187). Script `popAtMouse` menus are not held; they return their pick.

The parameter has two spellings, decoded once in `WasabiClickAction` so the view and the probe cannot
disagree:

- a `;`-separated **tail on the action itself** — `dblClickAction="SWITCH;shade"`, 45 of the 62
  measured uses. Only the first `;` separates, so `action="SWITCHTO;optionsgroup.notifications;subpage"`
  keeps its second field.
- a sibling **`dblclickparam=` / `rightclickparam=`**, which wins when both are present.

The tail split is applied in the view's action switch, so it serves `action=` as well.

The corpus is wider than the button-shaped reading of it suggests: 62 declarations in 9 of the 17
skins, and most are not `TRACKINFO` at all but the **winshade switch** — a bitmap-less mousetrap layer
over the titlebar with `dblclickaction="SWITCH;shade"` (mmd3, multipass, winampmodern566, ZDL,
Overdrive_2), with the shade layout's own background layers carrying `SWITCH;normal` back. mmd3 also
puts the attribute on the `<layout>` itself. `RENDER_CLICK` prints `CLICK dblclickaction:` /
`CLICK rightclickaction:` for whatever it hits, which is how a mousetrap is told from the background
under it — and note the trap is only 18px tall, so a click 30px down the titlebar reports the
background and looks like a bug in the fix.

`TRACKINFO` opens a File Info **sheet** for the playing track. Never `runModal()`: the action is
reachable from a script (`sendAction`), and a modal run loop an untrusted skin can enter at will is a
hang the user cannot dismiss the app out of. `TRACKMENU` opens a track menu (File Info, Copy Title,
Reveal in Finder) at the pointer, disabled items and all when nothing is playing — a right-click that
produces no menu reads as a dead control. Neither is `SYSMENU`, which stays the host's main menu.

#### Dragging the window

`WinampModernMainView.shouldDragWindow(from:)` decides whether a press moves the window, from the
object the hit test returned:

- the **`layout`** itself — the window's own background. A skin that paints its whole frame there and
  hangs nothing but controls off it (T800) has no other handle, and without this it cannot be moved.
- **anything carrying `move="1"`** that is not a control. This is the skin *affirmatively* naming a
  handle, and it says so on far more than groups: across the 30 skins then installed `move="1"` appears
  **981 times on 14 element types** — `group` 421, `rect` 233, `layer` 151, `text` 66, `grid` 36,
  `grouplist` 34 — and honouring it only on `<group>` left 560 declarations doing nothing. Big Bento
  Modern is the measured case: its titlebar is `<grid … move="1">` over a
  `<rect id="vic_mover" move="1" fitparent="1">`, so the window could only be dragged wherever a bare
  background happened to be topmost, and it went **undraggable after a trip through shade mode and
  back** as the topmost object under the pointer changed.
  Controls are excluded even when they say `move="1"` (17 of the 981 do): a button that both acts and
  drags would swallow its own click. Winamp distinguishes those by press-and-hold, which this hit
  test does not model — see `WinampModernMainView.controlTypes`.
- a **`layer`** with no `action` — *unless a script hooks a mouse event on it*, which makes it a
  control rather than a handle (the same thing `move="0"` says explicitly, for the skins that do not
  bother to say it). Dragging the window off an invisible trigger eats the click it exists for.
- an **inert `<button>`** (B342, 2026-10-31): no `action`, `dblclickaction`, `rightclickaction`,
  `cfgattrib` or `param`, and no script bound to a mouse event. Kepler_1.1's title logo is
  `<button id="about">`, a 478x283 button opaque only over the logo, with none of those; refused as a
  control, the one title-shaped handle swallowed every press. A button with any command is still a
  control (`testAnInertButtonDragsButACommandButtonDoesNot`). The headless sweeps never call the drag
  policy, so only `WINAMP_MODERN_DRAG_TRACE` live shows it (`object=button#about drags=true`).
- never anything with `move="0"` (T800's volume strip is a layer whose script owns the drag), and
  never the named transport/title objects on the exclusion list.

`WINAMP_MODERN_RENDER_CLICKABLE=1` is the check for both hit-test rules: it lists objects a script hooks the mouse on
that the hit test rejects (with the script runtime attached, since 2026-10-25). It is not expected to be empty — several objects legitimately
share a rect and only the topmost can win — but a control the user can see should never be in it.

#### Resizing the window (Phase 89, B77)

A `.wal` window is borderless, so **the skin nominates its own resize handles**: `resize="left"`,
`"topright"`, `"bottomleft"` and the rest, hung on the layers that draw the border.
`WasabiSceneRenderer.resizeEdges(at:)` reads it, `WinampModernMainView` drags it, and
`WinampModernMainView.resizedFrame(...)` is the pure geometry form.

**597 handles in 32 of the 36 corpus skins then installed, every one of them on a `<layer>`** — winampmodern566 83,
S7Reflex 43, Nullsoft SP4 Lite 35, Styx and Itemskin 30 each, Shield_Amp 26. Most come from the
shared `standardframe` include, which is why one implementation reaches nearly the whole corpus; the
four that declare none (cPro-Bento, Overdrive_2, both Big Bento *Light* variants) resize through the
`<Wasabi:Frame>` splitter or not at all. Reach:
`rg -i -o 'resize="(topleft|topright|bottomleft|bottomright|top|bottom|left|right)"' "$corpus" --glob '*.xml' --glob '*.xui'`
— which answers 599, two of them commented out in Nullsoft SP4 Lite.

Four rules, and the first is what makes the other three cheap:

- **Topmost wins, with no special pleading.** The skins express every exception by declaration order,
  so the ordinary `object(at:)` already answers them. `standardframe.xml` lays a bare
  `<layer id="window.resize.disabler" x="10" y="15" w="-20" h="-24">` over the interior *after* the
  border layers — its own comment says *"prevents it from covering Buttons"* — declares the two corner
  grips after that again, and puts the close button on the top strip above all of them. None of those
  names appears in the implementation. (Nullsoft SP4 Lite is the same lesson from the other side: its
  author commented a full-width `resize="top"` strip out, *"causes some huge area to appear right
  around the switch button"*.)
- **The press claims only the first click.** 12 handles in 4 skins (winampmodern566, Nullsoft SP4
  Lite, mmd3, BLAKK) also carry a command on the second one, always a titlebar corner's
  `dblClickAction="SWITCH;shade"`. Claiming every press would take shade mode away from them:
  dragging resizes, double-clicking still acts. No handle in the corpus carries a plain `action=`.
- **The handle outranks the drag.** A border layer is a plain `<layer>` with no action, so
  `shouldDragWindow` accepts it — checked second, the window *moves* off the very strip the user
  grabbed to stretch it. 16 handles say `move="1"` outright (both Big Bentos, Ujola Cat, mmd3); the
  border is still a border, and each of those skins keeps a titlebar to drag by.
- **A fixed layout has no handles**, whatever its borders declare — the same rule `userResizeLimits`
  applies to the window's limits (see `compatibility/limits-and-policy.md`). Shield_Amp is the case:
  its player declares no `minimum_*`/`maximum_*` while inheriting border layers that do declare
  handles, and Winamp gives that window no affordance either.

The cursor comes from the same hit test, set in `mouseMoved` rather than from a cursor rect: a rect
can only describe the handle's *box*, and the exceptions above live in what covers that box. Promising
a resize cursor where the press does something else is precisely the BB21 defect. The cursor is
`NSCursor.resize(horizontal:vertical:top:left:)` through a `ResizeCursorTracker`
(`Utilities/NSCursor+ResizeEdges.swift`): corners get the system's diagonal frame-resize cursor on
macOS 15+, the crosshair before it, and every window family uses the same helper (#601, #741).

The size is clamped to the layout's range **before** the origin is derived from the anchored corner.
Clamping the finished frame instead leaves the origin where the unclamped drag put it, and a window
sitting at its minimum then walks across the desktop while the pointer keeps pushing.

Before this the only affordance was AppKit's own borderless edge band, about a pixel of it, which is
what a live report on Shield_Amp's playlist window described as impossible to grab.

That band is still there on a window whose layout has a range and **no** handle, the only
affordance such a window has. A layout that declares a handle drops `.resizable`
(`declaresResizeHandles`, matched on attach and on every layout switch): AppKit's band takes the press
before the view does and moves one edge only, even at a corner the skin's grip covers (B161).

#### `sysregion` is signed, and it shapes the window (Phase 34, B76)

A layer can contribute its bitmap to the **window region** instead of to the picture. The attribute
is a signed combining mode against the region built so far, and only the sign is read: a negative
value is *region only* — it paints nothing and **subtracts** its silhouette from the window; a
positive one paints as usual and **adds** its own shape back.

The bitmap behind a negative layer is a silhouette, not artwork — Ujola Cat's `window-regions.png` is
a magenta-and-white mask — and painting it puts a coloured slab across the window.
`standardframe.xml` is where this bites: its `wasabi.frame.layout` carries five `sysregion="-2"`
layers and is inherited by every `Wasabi:StandardFrame:*` flavour, so the mask landed on the playlist
window, on the synthesized library window, and on anything else framed the same way — reported as
"layered full backgrounds in different colours" and "multiple top menubars".

Absent, `0` and the non-numeric forms skins write (`"AND"`, which Anexa uses 15 times) paint as
before and shape nothing. Both negative magnitudes in the corpus are cut-aways: `-2` on the corner
and edge silhouettes of 28 skins, `-1` on winampmodern566's and S7Reflex's config drawer.

`WasabiSceneRenderer.isRegionOnly` answers the paint half; `regionCuts` / `buildWindowRegion` answer
the shape half, and `containsRegionPixel` gates `object(at:)` so a trimmed corner takes no click
either. **Measured: 108 of 312 corpus layouts change shape, across 22 of the 36 skins then installed** — mostly a
1px border and 25px corners, up to 18% on skins whose frame region trims more than a corner (Ebonite,
Sony_Walkman, Styx, Ujola Cat).

Four properties of the composition are load-bearing, and each was found by a skin rather than
reasoned out.

**It composites once, over the finished scene.** The cut is a `.destinationOut` draw of the
silhouette image after the last node, *not* a `CGContext` clip mask. A clip mask is consulted by
every drawing operation, so fractional coverage is applied once per overlapping draw and accumulates:
two opaque layers through a 50% mask leave 75% alpha with their colours blended. Across
winampmodern566's stacked player artwork that moved **8451 pixels** the region never meant to touch,
and left Ebonite's whole playlist window at alpha 76.

**Order decides the shape.** A positive `sysregion` adds back what a negative one took, so the scene
order *is* the semantic and a set of "the negative ones" cannot express it. S7Reflex lays its config
drawer *behind* the player in `main/normal`, and the drawer's two 350 and 251 px silhouettes are
followed by the `player.main` group's `sysregion="1"` — subtracting every negative layer cut away
the left third of the window (**31,289 px, 16.6%** of the layout).

**A `-2` cut is never restored** (#982, 2026-12-13; it replaced B110's narrower "a group's own
cut-out is not undone from inside it"). The restore above is S7Reflex's `-1` drawer silhouettes put
back by the later `player.main` group. Every `-2` in the corpus is a corner or edge silhouette, the
window's outline, and every later fill that put one back was a defect, so `regionCuts` moves `-2`
cuts after every fill, in their own order. XENERGY1's `player.main` art (`window/main.png`, square
and opaque at its top corners) is declared after the standard frame's `-2` corner silhouettes, and it
drew them as dark triangles. Big Bento's, S3's and S7Reflex's top corners follow their silhouettes
the same way; Leviathan loses a one-pixel fringe along its round bottom edge.

Ebonite's standard frame is the case that first showed it (B110). `wasabi.frame.dummy`
carries four `sysregion="-2"` strips that cut the client window down to *exactly* the opening in the
frame window the skin lays over it — top 30, left 10, right 17, bottom 30, that frame's inner rect to
the pixel — and beside them a `sysregion="1"` backdrop layer, `inner`, whose box (`x="11" y="17"
w="-30" h="-20"`, so 11…214 × 17…227 of a 233x230 group) overhangs that opening by 13px into the
title bar and 7px into the bottom bar and falls 19px short on the right. Restored, it printed an
opaque black bar across the frame's own glossy titlebar and under its status row, each stopping short
of the right edge where the backdrop's box ends. Reach, over the 69-skin corpus: one other image
moves, `Shield_Amp/opensource_notifier` by 125 px, and in the same direction — its `notifier.text`
group is `sysregion="1"` and declared after the three `-2` corner silhouettes, so it had been squaring
off the notifier's rounded corners by a pixel of feathering.

**The cut is binary, at half the silhouette's own strongest alpha** (#982; it was half of full
coverage). A region is a shape, not a translucency — Win32's own is — and a skin is entitled to hand
over a silhouette that is neither opaque nor clear. Ebonite cuts its four frame strips with
`wasabi.frame.dummybg`, a crop of the window's own *background texture* at alpha 179; as coverage
that left the border of every framed window at 30% opacity, which reads as a rendering fault rather
than as a shape. Half is also the midpoint of an anti-aliased edge, so a rounded corner lands where
the artwork draws it. Measured against its own strongest pixel (`alphaMask(bitmapID:rule: .halfOfStrongest)`), a silhouette drawn at
full opacity cuts exactly as before, and a faint one is still the whole shape: XENERGY1's corner
silhouettes are a flat alpha 95, and MusicshowB_version's `dummybg` (Ebonite's idiom) is 87, and
neither cut anything. Cutting at **any** alpha instead was measured and rejected: it took one more
anti-aliased pixel off the corners of 186 skins (806 images); this rule moved 24 (92), each a corner
or MusicshowB's frame strips.

**A window is never shrunk by additions alone.** Winamp builds the region up from nothing; here it
starts as the window's own rect and a layout that declares no negative `sysregion` keeps the
rectangle it has always had. 672 of the corpus's 926 declarations are positive and most are ordinary
painted artwork saying "I am part of the window" — composing a shape purely from those would decide
the shape of every skin that uses the attribute at all, on the strength of whichever layers its
author happened to mark, and take a window away wherever the union fell short. Every framed window in
the corpus opens its composition with a full-bleed positive anyway (`wasabi.standardframe.*` and
`Wasabi:MainFrame:*` all carry `sysregion="1"` on the group that fills the window), so the seeded
rect gives the same answer wherever a skin does say.

**Unless the skin marks the whole window** (B268, 2026-10-26). When every object a layout holds at
its top level is a positive `sysregion`, the region is composed from the marks alone, from nothing:
a marked group with no artwork stands for the marks it holds (its own box would be the whole window),
a standard frame is still its box (Prakrit's EQ frame marks only its border strips, and as their
union it lost its body), and an object drawn at `alpha="0"`, itself or by a group above it, adds
nothing — `hidden` is part of the cut so the cache sees a script raise it. Clock V2.76 is the case:
`Main/normal` is two marked groups, the dial case (`cadran` with a tRNS white, `main` with alpha)
and the calendar a script hides at `alpha="0"`; the yellow/blue `cache` wedges `date.maki` shows
through the dial ring overhang the case and drew as quarter discs around it. A layout with even one
unmarked top-level object is decorated, not described, and keeps its rectangle — the earlier
rules, "every positive-only layout" (233 of 1441 images) and "every `desktopalpha` one" (135),
failed on Big Bento's notifier, BOOM and Pure Inspired, which mark objects deep inside unmarked
content. Gold+silver moved Clock alone, bar a 13px outline on MMD3's slanted shade edge.
`WasabiSceneRenderer.marksWholeWindow`.

**The layout's own painted backing is a mark too** (B338, 2026-10-31): Midnight Club 2's `small` is a transparent frame layer and a marked wrapper group, and the dark display is its `background=`; without the backing in the composition the display fell outside the window and was cut away with every control on it.

**Nor by cuts alone, past half the window** (2026-10-25). Winampple_1_1's four holder windows
(`MLibrary`, `video`, `Visualizations`, the playlist) each stretch `bg.playlist` — an opaque 1x1
white — over their client at `sysregion="-2"`, 20px up and left of it, with no positive region object
in the layout. Cut from the seeded rect that took 85% of each window: the library body was desktop and
only an offset white or black strip stayed right and below ("four frames draw offset slabs"). A layout
with no positive region object whose cut would remove more than half the window keeps its rect. The
simpler rule — "no positive object, no region", which is what building from nothing implies — was
measured first and un-cut the corner silhouettes of 47 skins (179 images) whose cut-only layouts are
clearly meant to round. The half-window line moves Winampple's four images and nothing else; every
other corpus cut is 18% or less. A threshold is a stand-in, marked `ponytail:` in `buildWindowRegion`.

**A wrapper group reaches only as far as what it holds** (2026-10-17). That full-bleed positive is
an artwork-less group, and such a group counts as its box only when nothing inside it declares a
region. When its descendants do, it reaches as far as its visible leaves, any painted layer that
holds children, plus any group inside it that paints a `background` — not merely as far as their region, because a standard frame's client
content declares none and is still window. The seeded rect is cleared to that inside the wrapper's
box before the ordered pass, and the wrapper fills the same boxes when the pass reaches it.
XENERGY is the case: its `Wasabi:MainFrame:NoStatus` fills a 601x280 layout whose player and closed
config drawer end at y=146 (the rest is room for the drawer to slide into), and a 252x1 `<vis>` at
y=215, declared beside the frame, drew a flickering line on the desktop below the player. Outside a
wrapper's box the seeded rect still stands. Two broader versions were measured and rejected: bounding
the whole window by its positive declarations moved 87 corpus images, and counting leaves only
(not `background` groups) still erased Formamp's and Ebonite's client areas. The shipped rule moved
none.

**A group restores what it holds, not its box** (#982, 2026-12-13). Every positive, artwork-less
group other than a standard frame puts back its leaves (as below), not its rect — the wrapper rule
next without its pre-pass clear. XENERGY1's `player.normal.drawer.shadow` is a `sysregion="1"`
group of two wholly clear layers that its script shows under the player when the config drawer
opens; as a box it restored a 601x15 band the drawer's `-1` silhouettes had cut, and the drawer's
teal texture showed below the player. No default-state image in the corpus moved.

**A wrapper restores a leaf's artwork shape, not its box** (B429, 2026-11-11). heart_'s `player.main` holds the heart as one 310x280 layer with clear corners above the lobes; restored as a box it put the player back over the config drawer's background texture, which the drawer's own `sysregion="-1"` silhouettes had just cut, and a teal slab showed behind the heart. A leaf with a stretched bitmap contributes that bitmap's shape, wherever it has **any** alpha (`WasabiRegionMark`, `alphaMask(bitmapID:rule:)`; half coverage cut the corners and shadows of XENERGY1, heart_'s frames and intellidesign's notifier); tiled and centred leaves keep their box. Corpus render compare (2026-11-11): heart_'s slab, S7Reflex's drawer wedge outside its player art, RODE_3_Lite's vistudio (style numbers and close box no longer under a white box), Freddy_vs_Jason's status bar and the rounded corners of wTunes and Lou_Reed now follow the artwork; a leaf without one still counts as its box.

**A painted background shapes the `<vis>` its group holds** (B435, 2026-11-11). `groupRegionMask` used to apply only to a `drawbackground="0"` group; Akbank's and New_York_Minute's `vis.group.pink` paints a skyline `background` and holds a full-size `<vis>`, which ran out over the player's oval when clipped to the box. A painted group that directly holds a `<vis>` now masks to its background's alpha too; any other painted group keeps its box.

**A cut is not content, and a wrapper with no content is its box** (2026-10-24). Big Bento Modern's
`window.background.regions` is a full-window `sysregion="1"` group holding nothing but four 3x3
`regionop="-2"` corner silhouettes; its frame artwork sits beside it with a *positive* `regionop`,
which is left out of the region. Bounded by its cuts, the wrapper cleared the window to its
`sysregion="1"` titlebar and the whole body vanished — both base and Light editions, while the
native library pane kept drawing over the hole. Cut leaves are now skipped when a wrapper's content
is collected, and a wrapper left with none fills its box. The corpus sweep moved only the two Bento
editions (normal and shade); XENERGY is unchanged.

**`sysregion="0"` opts an overlay out of a region window** (B286, 2026-10-27). In a layout with
no per-pixel alpha (`layoutWantsOpaqueBacking`) every painted pixel is window, so an object that says
`sysregion="0"`, itself or by a group above it, draws `.sourceAtop`: it tints what is already there
and never adds alpha. cPro__Mecha marks exactly its watermark and overlay-word layers so; its `wm1`
(grey at alpha ≤ 44) hangs into the 5px clear resize strip below ~393 wide and came out an opaque
dark smudge. The clip is to what is drawn *before* the object, not the finished region (marked
`ponytail:` in `paintsOnlyInsideRegion`). Gold+silver moved only Prakrit's shutter controls by
maxdelta 1 (`.sourceAtop` rounding over opaque art). `desktopalpha` layouts are unchanged.

The shape reaches the **window** without any `NSWindow` work: all three `.wal` window paths — the
player, auxiliary containers, and the hosted-window materializer — already set `isOpaque = false`,
a clear `backgroundColor` and `hasShadow = false`, so an erased corner is genuinely transparent. It
is cached against the region objects' own boxes and bitmaps rather than the graph's mutation counter,
which moves for anything a script writes; a canvas-sized rebuild per frame is not affordable on a
1526×868 window.

> **The corner-alpha check.** `main`, `main/stick` and `equalizer` in Shield_Amp were always alpha 0
> — hand-drawn layouts carry the rounded alpha in their own PNGs — while `Pledit`, `MLibrary`, `AVS`
> and `Video` were a flat opaque `rgb(95,110,127)`, `component.bg` through a square corner. Sampling
> the four corner pixels of every dump is the cheapest test that this still works.

## Cases that look like dead controls (B393, B397)

- An `<animatedlayer>` a script has faded to `alpha="0"` is not hit: its union-of-frames region would otherwise cover whatever is under it (Tokyo_Drift's full-window `eq.anim` over the transport). **Unless a script binds that press on it**: Shield_Amp's faded vis animation is the only way to turn its vis back on.
- The window's fallback close corner (`hostChromeHit`) yields to any object that takes a press — a control by tag, an action, or any press a script binds, a double-click-only handler included (`takesPress`). A scripted drawer handle ends up in that corner and its press quit the app (-Lithium-).

#### An object a script faded out takes no press (B449, 2026-11-15)

A skin fades a whole panel out with `settargeta(0)` and expects its controls to stop taking presses; a
script that forgets to re-ghost one of them (Palillo's Thinger `thleft`, set once for `thright` and
never for itself) leaves a transparent button over the panel that replaced it. `object(at:)` skips an
object whose `alpha` is 0 **and** whose `targeta` is `0` (`WasabiSceneRenderer.isFadedOut`, which also covers an `animatedLayer` at alpha 0),
unless a script hooks a press on it, as it already did for an `animatedLayer` at alpha 0 (B393). A
markup `alpha="0"` hot zone has no `targeta` and stays live. `componentBucketIcon(at:)` applies the same
test: a faded `<componentbucket>` opened and closed the Playlist Editor under Palillo's EQ bands 5-7.

A bucket also yields to a control drawn **after** it (`componentBucketIcon(at:)` in
`WasabiRendererHitTesting.swift`: the topmost object at the point has an `action=` and a later scene
index; it is looked up once per call, since the hover path runs this on every mouse move). capsuleII parks its thinger under the display glass,
where the bucket's undrawn icons took the press meant for the `EQ` button and the skin's
`onLeftClick` (which slides the equalizer in) never ran; only a `WINAMP_MODERN_DEBUG_CLICK` replay,
which skips `mouseDown`, reached it (B450). Check a dead toggle with a real `winhelper click`, not the
replay.
