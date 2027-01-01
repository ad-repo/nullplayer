# AIMP layout and bindings

What `AIMPSkinRenderer` implements, and what it does not yet.

## How a frame is made

1. **Read once, as the skin loads.** The model is plain typed values, built through their own
   initialisers; a skin's XML forms and `Schema.xml` are one source of them, read in the
   `AIMPSkinMarkup+…` files (controls, items and bindings, the index) and `AIMPSkinResources.swift`,
   so a reader of another format builds the same model directly. The index reads every form into typed `AIMPSkinItem`s
   (docking: `AIMPSkinItem.Layout`, `AIMPSkinDock`) and `AIMPSkinControl`s (an identity, its class
   with what that class alone reads: `AIMPControlClass`; bindings by target pin, placement, picture,
   text, and what a press, right-click, hold or long click does: `AIMPSkinControl.Input`), and
   `Schema.xml`'s providers into `AIMPSkinIndex.Provider`; links are `AIMPSkinLink`s with their
   expressions compiled and what they read resolved (`AIMPSkinSource`, against
   `AIMPSkinIndex.Names`). Colours are read by `AIMPSkinColor` and fonts by `AIMPSkinFont`, one
   reader each; `Schema.xml`'s resources are `AIMPSkinResource`s, resolved through one resolver
   (`AIMPSkin.resource`). Actions are `AIMPAction`. No XML is kept or read after loading, with one
   exception: a control a script restyled (`AIMPSkinState.Object.properties`) is read again from
   its markup (`AIMPSkinControl.Markup`) with the script's values over its own, once per set of
   them; a control with no markup is never restyled. The windows' sizing and hover sources are worked out here
   too (`AIMPSkinIndex.sizing`, `hoverSources`).
2. **Laid out.** `AIMPSkinLayout` places the shown items and, in each, the controls it shows, in
   drawing order, resolving how each looks (`AIMPSkinLayout.Look`: everything the painter needs,
   from a key's frame and caption to a list's rows in view) and what it offers the pointer. It
   measures each item once a frame. Once laid out, each playlist scroll bar is sized by the
   playlist laid out last before it (`withScrolling`): its thumb in proportion to the rows in
   view, but a thumb picture with nothing to stretch by (no slice margins, no stretch rows) keeps
   its own height (`AIMPSkinLayout.thumb`; AIMP 5.40 draws CyberLink PowerPlayer's 31-px thumb 31
   px over a 42-row playlist, and the same picture sliced 6 and 6 about twice that).
3. **Painted.** `AIMPSkinPainter` draws the laid-out tree, pictures layer then controls layer,
   switching once on each control's `Look`, on `AIMPSkinCanvas`'s primitives. All on the CPU, so a
   frame's cost is its area: it draws at the UI size times the backing scale, capped at 2, and at 1
   when that frame would pass `maximumFramePixels` (4 Mpx), never at a scale in between, which
   resamples every picture (IZOT: 16 fps at 2, 13 at 1.54, 30 at 1). The decision is
   `AIMPSkinPolicy.renderScale`, which `AIMPSkinMainView.renderScale` asks. The big photo decks (a natural size over 1 Mpx: most `-4K` decks, Revox, Teac,
   Mayak, IZOT, 44 of the corpus) draw at 1 and are scaled up on screen.
4. **Read.** The frame's click targets, tooltips, named rects, pointer handlers, gauges and search
   font come from the tree (`AIMPSkinLayout.Tree.offers`), not from drawing. A window's natural
   size is measured from layouts alone (`AIMPSkinRenderer.naturalSize`).

**Resizing.** A window shows only a frame drawn at the canvas size it last settled to
(`AIMPSkinMainView.settledCanvas`); any other is dropped whole, feedback and all, as `.wal` drops a
frame of an old size. Shown, it was cropped to the window and scaled over it: stretched shrinking,
its right and bottom items cut off growing (A4 Negative, ABP Black). A sizing drag's step is drawn
in place on the main thread (`render(clock:inPlace:)`), as `.wal` draws a new canvas in the
transaction that sizes its window, measured from its own drawing alone (`presentation: .dragStep`:
the two pointer-revealed variants are for the release's frame, which `endResize` asks for). That is
affordable because a new size no longer costs a fresh resampling: a nine-slice piece of one opaque
colour (every panel middle A4 Negative slices) is filled, not stretched (`AIMPSkinCanvas
.drawStretched`), pixel for pixel the same; slicing was 70% of a drag frame. A4 Negative at 2×,
debug: 31 → 17.6 ms a drag frame, 6 at one size (`same-size`). On the same drag driver it now trails
the pointer less than cPro Bento does (48–96 ms median against 135).

A picture of over 4,096 px, sliced or stretched whole, is resampled once per size, scale and smoothing
and kept (`AIMPSkinCanvas.resampled`): CYBERWAVE at 2×, playing, optimised: 15.2 → 8.6 ms a frame of 16.7,
107 → 69% of a core (M5, #1295). A sizing drag, where each size is a new key, costs no
more than before: CyberLink PowerPlayer, 777x764 at 2×, 10.8 ms a frame before and 9.9 after.

`AIMPSkinDataflow` is what layout and painter both read of one frame: what bindings read, and
what that makes of a control (`AIMPSkinDataflow+Controls.swift`: visibility, bound values,
providers, texts and animator frames).

## Forms

`AIMPMainForm.xml` (and `PlaylistFrame.xml`, `MusicLibraryFrame.xml`…) is a `layout` root with
nested `items/item` (`LayoutContainer`, `LayoutItem`, `LayoutTexture`, `LayoutTabbedGroup`,
`LayoutSplitView`…) and, under each item, `controls/control`. Every node's settings are
`properties/property` children named by `name`, valued by `value`, `link`, or a nested `ID`.

An AIMP 3.0 deck (`MainFrame.xml`) sizes from its edges where `main.ini`'s `[MainFrame]` gives a
`SizingHitTestAreaWidth`. Its root `layout` locks a side with `AllowResizeByWidth`/`AllowResizeByHeight`
`0`: one side locked, it sizes by the other alone (AIMP 5.40 grows Millenium AIO v1.0 from its
bottom edge, not its right); both locked, it is fixed (Glass Elegant at 332x475). An AIMP 4 deck of nothing but side
panels, one with `AllowResizeByHeight` False, keeps its height: AIMP 5.40 widens LP, a 300-px cover beside its docked
playlist, by its right edge, leaving a gap between the two, and moves the window for a drag at its bottom (#1382).
One whose only `laClient` item locks both sides keeps its size: AIMP 5.40 moves CYBERWAVE and Nexus by their edges (#1404).
The band a drag sizes from (`AIMPSkinSizing.edges`) runs that deep inside the skin's visible
edge and as far out over its soft shadow. AIMP 5.40 takes only the inside: on Black Glass v3.1,
whose shadow is 5 px, a press 8 px up sizes and one at 1 or 4 px does not, which read as "no
resize" (#1296).
The resize cursor is set from the press's own test (`sizingCursor`): in `mouseMoved`, and again
when the band moves under a still pointer (`refreshSizingCursor`: a refit, a window move). Not a
cursor rect, which stayed an arrow at times after the window moved.

## Items

1. Docked items take their edge first: `Alignment` `laTop`, `laBottom`, `laLeft`, `laRight`, sized
   by `Size`/`SizeMinimal`. Top and bottom bars dock before left and right panels, whatever the
   document order or `AlignmentLevel`, so the bars span the item and the panels stand between them
   (`AIMPSkinAlignment.dockOrder`; black-boxed in AIMP 5.40 with BLACK ONIX's screen reordered and
   re-aligned, ad-repo/nullplayer#896). Each edge takes its items by `AlignmentLevel`, level 0 first,
   so against the edge (Denon Classic Style's amplifier under its equalizer under its deck), then in
   document order. Tops before bottoms, and left and right panels taking turns in document order,
   are unmeasured: they tell only where bars overflow. An item with no size of its own is as big as
   its children laid out: bars stack, side panels and shared clients sit in a row.
2. Items with no `Alignment` run down from the top with the `laTop` bars, one queue, whatever the
   `LayoutDirection` (Soot's caption bar over its transport keys), so over the side panels too
   (BLACK ONIX's title row); a zero height falls through to step 3, but one whose `AutoSize` is False,
   over a client, is as tall as what it holds (Mizizi Twiga V3's deck, 158 px over its playlist as in
   AIMP 5.40; the only one of 791 corpus skins it moves, 2026-12-24).
3. `laClient` items get what remains, none where the bars overflow the item (the layout keeps what
   is left as four edges, not a `CGRect`, which reads a negative height flipped: Gilly AIO's
   playlist read 190 px tall in a 94-px window while its size was searched, and bars after an
   overflowing one were placed from the wrong edge); one inset by more margin than its room has
   none either. Several share it along the parent's `LayoutDirection`. With none written (AIMP 5.40,
   synthetic skins, 2026-12-22, `AIMPOracle/pairs/2026-12-22-shot-list/132`), an item docked `laLeft`
   or `laRight` stacks them down, one docked `laTop`, `laBottom` or nowhere sets them across, a
   `laClient` one goes the way its parent does, and a form's root is across
   (`AIMPSkinItem.Layout.init(_:parentIsRow:)`). They go in `AlignmentLevel` order (AIMP 5.40: Soot's
   Prev, PlayPause and Next, written Next first, and its title bar's menu key, level 0 written last),
   but a `LayoutSplitView`'s panes go as written (AIMP 5.40 sets AndroEvolution's playlist pane, level
   1, left of its file-info pane, level 0; ad-repo/nullplayer#1168), those with `AutoHide` after the others by
   `AutoHideParentSizeThreshold` (M5's Mini Player: its title, from 300 px, left of its seek bar, from 500, written
   first; #1384): each takes its `Size`, else the larger of its `SizeMinimal`
   and what it holds needs (LX-tix's cover beside its info panel), and those whose `SizeMaximal`
   allows split the rest evenly (`AIMPSkinAlignment.share`: Office 2016's ribbon groups, Red Bias's
   library beside its playlist, FLAT DARK's caption: a 64-px icon, the title, 192 px of keys). A split view's
   panes split it in proportion to those minimums instead, evenly when none has one, and a pane left no room is not
   drawn: AIMP 5.40 gives M5's seek bar (200) and title (80) 261 and 119 px in a 780-px Mini Player, 711 and 299 in a
   1,410-px one, and its second title, with no minimum, none (2026-12-31, #1384; of 27 corpus skins with a split view of
   several clients, it moves M5, Mareala 4 and Green meadow, wider than they open). An
   empty client (Soot's filler over its version and credits) gets no room beside one that can grow,
   and what is left over where each of the others is held to a size. Empty means no size along the
   row, no picture or colour, no control shown and only empty items inside (`AIMPSkinLayout.isHollow`):
   M5's fallback title panel, 100 px tall at least and its one panel shown only while the full title
   is not, takes none of its top row in AIMP 5.40.
   In a form the user sizes, a client that can fill only so much leaves the rest to one that can
   fill any and stops at no size of its own (`AIMPSkinLayout.usableRoom`; with none such, they share as
   above): one whose parts all stop at a `SizeMaximal`, with nothing of its own
   around them (Red Bias's cover and track info, at the right of its spectrum in AIMP 5.40 at 920 and
   1,700 px), and a tabbed group whose page docks along the row (Groover v3.2's 320-px sidebar). The
   second is not AIMP's: 5.40 shares Groover's row by its clients' `SizeMinimal`s (320 to 850: its
   equalizer page starts at 323, 376 and 492 in windows 1,182, 1,375 and 1,800 px wide), so its Now
   playing page, which has none, gets no room and its playlist about 50 px.
   An `AutoHide` side panel whose threshold its parent's `SizeMaximal` never reaches takes no height and
   is not drawn (`AIMPSkinLayout.neverShows`: Red House's, from 460 px in a deck capped at 400; no other
   of 646 installed skins has one).
   In a form the user cannot size (none in `sizing`, the dock site's item holding one included:
   `AIMPSkinIndex.fixedItems`), where the room holds every client at its frame size (its picture's,
   `AIMPSkinLayout.size`), each starts there and the rest is shared as above: AIMP 5.40 draws
   Himera's 885-px deck whole beside its 354-px playlist site in a 1261-px window. Black-box
   (Himera's `liCaption` edited): with no picture the deck takes no room (376-px window); with
   `SizeMaximal` 600 it still draws 885 px. A form the user sizes keeps the even split (unseen there).
4. `AlignmentMargins` (l, t, r, b; may be negative) insets the result. An item whose negative
   margins leave it a slot of 0 or less still sits at its margins at its own size, and the run
   moves on by the slot (`inSlot` insets from the slot's edges, not a standardised `CGRect`). Seen
   in AIMP 5.40 for `laTop` (hm Touch's 30-px title-bar fill, margins 74,-227,14,0, is 30 px tall;
   it stood 424 px tall over the display) and with no `Alignment` (TEAC CD-RW890's NEXT key);
   `laBottom`, `laLeft` and `laRight` follow the same rule, unseen there. hm Touch's fill lands in
   the title bar, at 174,24, as in AIMP 5.40.
   Before any of this, an item with `AutoHide` True leaves the layout while its parent is smaller
   than its `AutoHideParentSizeThreshold` along its axis (across for side panels and a row's
   clients, down for bars), or, with none given, too small to hold it (80 corpus skins; Soot's
   all-in-one view, from 550 px wide). A client whose own `Visibility` binding decides it keeps
   showing below its threshold: AIMP 5.40 shows A4 Negative's compact player (`liPlaybackControl`,
   threshold 800, bound to show while the full one does not) at 460, 751 and 830 px, dragged down
   across 800 too. Unbound clients (Soot's triggers) and bound side panels (Soot's pills) keep the
   threshold; why AIMP spares this one combination is not known. Such an item shows whenever it fits, whatever `Visible` the
   editor saved (Soot's trigger is saved hidden). Bindings and scripts read it hidden from the
   next frame on (`AIMPSkinState.Script.autoHidden`, which the runtime gathers from the windows on screen:
   Soot's size triggers drive scripted counters, so the frame cannot settle it alone; the probe
   settles the scripts and draws again when it changed). A deck sized to what it shows can feed that
   round and round (Soot's `AioTrigger`, hidden, hides the AIO pane, the deck narrows, and narrow it
   shows the trigger again: 410 ↔ 752 px every frame, A119); a set offered back within a second of the
   one before holds what either hides until a frame offers another (`AIMPSkinAutoHideHold`).
   `AIMPSkinAlignment` holds these rules once: which children take part (a tabbed group's pages by what
   is measured), what they add up to, each edge's order and the clients' shares. `AIMPSkinLayout`
   lays out and measures by them, a frame's size (`size`) and the least (`leastSize`) by one rule
   (`AIMPSkinLayout.Measure`: what the item holds, each child in its slot with its margins, as
   `AIMPSkinAlignment.content` adds it up, no smaller than its `SizeMinimal`); the renderer's
   natural size and AIMP 3.0's reader (`AIMPSkinAIMP3.Shape`) measure by them too.
5. An item paints its `Color`, then its `Texture` as the picture fills (`format.md` § ACLIMG32:
   nine-sliced, tiled or centred). A colour is a number (the property's `value`, LX-tix; a nested `Value`, Unsquareable) or a
   `TACLResourceColor` by `ID`, which may name another (`Skin.Color.Content.Background` →
   `….Dark`: the themes scripts switch by repointing). An item of any class bound to a `State`
   shows the frame of its texture that the binding reads, as AIMP 5.40 does: X-Metal's `MainDock`
   (`LayoutTexture`), Sento Dark Elegance's equalizer panel (its "EQ DISABLED" frame while the
   equalizer is off), FLAT DARK's and Tascam Fireone's window borders (frame 1 while the window is
   active). An `.acs3` colour is a Delphi one, `$00BBGGRR` and opaque (`AIMPSkinDialect.delphiColors`).
   So is a form's own font `Color` with no alpha, but for 0, which draws no text (AIMP 5.40, a synthetic
   skin and Analogue's About links; `AIMPSkinFont.init(declared:over:clearIsDelphi:)`).
6. A form opens at its `Schema.xml` `InitialSize`, held between the least and the most its contents
   take (`AIMPSkinRenderer.initialSize`; AIMP 5.40, same synthetic skins); a side of 0, or no
   `InitialSize`, is the least. **Not as AIMP, on purpose** (#1377, the maintainer's decision, 2026-12-31): a deck the
   user can make taller, with no `InitialSize` and no room for one row of its playlist, opens with room for 10
   (`playlistRoom`): iTunes10 498 px tall, where AIMP 5.40 opens a 145-px strip, and 35 more of the 797. Its least size
   is unchanged, and a size the user set is kept. Under 3 rows was tried and turned down: 199 skins, most of them compact
   decks that show a track or two. A scroll view asks for its own `SizeMinimal` height and no more, and
   takes at most what it scrolls (or that minimum, if larger); a bar takes its own height; a client
   stops at its `SizeMaximal`. So Soot's settings (0,710) open 648 tall: 575 scrolled + 18 margin +
   45 caption + 10 shadow. A main form with no
   picture to size it (flat fills only) at the least its docked parts' `SizeMinimal`s allow; a docked item
   whose `AutoSize` is False keeps its own size whatever it holds. A tabbed group whose active page
   is hidden shows its first shown page. A main form opens tall enough to give each form docked in
   it its site's `SizeMinimal` beside the rest (Trident 3's 299-px playlist under its 242-px deck,
   not an 18-px strip of it). A form sized by a picture in a `laClient` item also holds the parts
   docked around that item: each sibling whose texture is a tile (under 64 px one way,
   `AIMPSkinPolicy.pictureSide`) and that holds no picture adds the room the layout gives it
   (`AIMPSkinLayout.size`, with its `AlignmentMargins`), a side one its width, a top or bottom one
   (or one with no `Alignment`) its height. Beside a picture client and a dock site's `SizeMinimal`,
   a side strip adds its width to theirs (Himera: 885 + 354 + 22 = 1261); a dock site whose form
   starts hidden or undocked adds nothing (`AIMPSkinLayout.siteHolds`). A `laNone` item lies over the room and adds none. A
   part `AutoHide` hides when the window is small adds nothing to the least size, and a part bound
   to show while it is hidden adds its room when the least size, measured once without, is under
   its threshold (`AIMPSkinLayout.leastWindowSize`; AIMP 5.40: A4 428x516, its full player hidden
   below 762 and its compact one shown; Bliss Dark SMod 920x565, its switcher shown above 908). A
   docked panel with no texture, only a `SizeMinimal`, is not counted (counting them too
   double-counted Tunes' library and W8 Dark's alternate title bars; no skin is seen to need it). Ground truth, AIMP 5.40 on a fresh profile: Gilly Matt&Glossy's `VIS`
   opens at 206×185, a 176×121 screen between 15-px sides under a 15-px top over a 49-px bottom;
   its soft shadow is drawn in those strips (visible frame 184×163), and its `SizeMaximal` 600×500
   is the window with that shadow (visible 578×478). A form with no picture and no `SizeMinimal`
   anywhere opens at its first bar, a texture 64 px one way and more than 1 px the other
   (`AIMPSkinPolicy.isBar`): AimpModern's Mini Player, 596×25 (every control's margins add up to
   that too), had opened at the unskinned 360×96 with its art stretched down it (#1157).
7. Every item's picture draws first, then every control, an item's own before its children's: a
   parent's control lies under its children's controls and over their pictures (the Mayaks'
   meter glass under their level bars; Kenwood KX-800's keys over its panels).

## Controls

`PlaceInfo`: `anchors` (left, top, right, bottom), `margins` from each side of the parent, `Size`.
Anchored to both sides of an axis: stretch between the margins; to one: keep that margin; to neither:
keep the margins' proportion. Margins on an unanchored side are stale from the editor and ignored.
A picture bigger than its control every way, with no margins or stretch spans to slice it by, is drawn
at its own size, grown from the anchored sides (from the middle on a side anchored both ways or
neither): a key in the painter (its rect kept), any other control in the layout, so its mask, hit
targets and nested controls follow (`AIMPSkinPainter.ownSizeRect`; Pioneer RT-707's reel, Antares'
speaker cones). A control with no size is not grown.

| Class | Drawn |
|---|---|
| `Button`, `Panel`… | `Skin` frame 0 (1 hovered, 2 pressed, 3 disabled); a frame left over after whole runs of `FramesPerState` (default 4) is the hit mask, so buttons can share a rect; of four frames, the first blank and the last drawn, the last is where it is hit (Akai CS-F33's RESET), unless the key is on an AIMP action and draws nothing even pressed: then the fourth is the action's disabled look and the key is hit by its blank resting pixels, so clicks reach the keys under it (RealPlayer 10–15's and the WMP 11/12 skins' A-B keys over their transport rows, which AIMP 5.40 lets through); a button (not a panel) whose `.acs3` picture or AIMP 3.0 bitmap names a hit mask (`format.md`) is hit only on that frame's drawn pixels, a centred picture's at its own size, before any of these rules, and the frame is still drawn where a state shows it (#1242); a caption from `Caption` (`@Lng:N;` → the user's language, else `English.lng`: `AIMPSkinLanguage`) inside the skin's content margins, centred unless `Alignment` says otherwise. A `Panel`'s `CoverFrame` goes over the panel and the controls it holds, mirrored with the panel (`FlipHorizontally`/`FlipVertically`); 0, -1 and the frame already shown change nothing (AIMP 5.40: the Onkyo M-504's VU dials over their backlight panels; Denon Classic Style's meters are one panel each, the dial over a colour fill) |
| `Switch` | as a button, plus `FramesPerState` frames on while its action's `State` is 1 (shuffle, repeat, stay on top, mute). A named hit mask works as a button's: Gentator's ring-shaped mute switch lets clicks through to its transport keys (#1242); any other switch without a mask frame is hit by its whole rect |
| `TextDisplay` | text from a `FileInfo` binding's `TextFormat` (`%Title`, `%Artist`, `%Album`), read as a number through the link's `Expression` when it has one (Sony Media Tower's `%IN` through `Value MOD 10000` shows 1, not "01"); bound to nothing, its own `Template` (window titles, labels, RealPlayer 11's skin-info lines: 4,874 displays in 279 corpus skins); bound to `FileInfo` with neither a `Template` nor a `TextFormat`, nothing (Pandemic AIO Simple's header, Tristania's running line, ZiX v3.6's dash, as AIMP 5.40 leaves them; #1385); a left press on it goes to a key under it, whatever `Action` the text has, and a right-click to the text (`AIMPSkinTarget.pressed`; AIMP 5.40 on J.R Black on Black's menu row and Antares' track title, #1379); `WordWrap` True or a `MultiLine` `Layout` breaks it into lines down from the top; `AutoSize` `csHeight` makes it as tall as its lines |
| `Slider*`, `SeekBar` | track frame 0, progress frame 1 over the whole track clipped to the value, or to the middle of a `SkinThumb` riding the track (`AIMPSkinPainter.filledRect`: AIMP 5.40 runs AndroEvolution's seek fill unbroken into its end-cap thumb), `SkinThumb` |
| `SliderMasked` | a filmstrip of positions (knob rotation, tape reel): the value picks the frame; a last frame named its `HitTestMask` (on its `Skin`, else on the resource) is never drawn, the positions spread over the frames before it (K-2's record-size switch: three sizes, two pictures, `HitTestMask="2"`); read for its grey only if grey, a flat one leaves a press stepping (K-2's glass-lid sliders, solid black) |
| `RunningLine` | the playing track (`%R - %T`) unless a `DisplayValue` binding says otherwise; scrolling not yet |
| `Gauge` | `DisplayValue` 0–100 shown as its `Kind` says (`AIMPControlClass.Gauge`): a bar, frame 0 whole and frame 1, its lit twin, revealed up to the value, never squeezed (a one-frame picture is the lit bar alone), from the left (`gkHorizontal`, 0, the default), the right (`gkHorizontalI`, 1) or the bottom (`gkVertical`, 2), as AIMP 5.40 lights A simple series' two meters and 220V AIO's upright pair; or a filmstrip of positions (`gkSequence`, 3: VU needles), the value picking the frame. VU meters read `prvVisual.LevelL/R`, about 0–145: 200 × the RMS of a ~13 ms block, as AIMP 5.40 lights 220V AIO's bars (`AIMPSkinFrameFeedback.level(rms:)`; the extremes still run wider, row 201). Of the installed skins' native gauges (2026-12-24), 2,222 are filmstrips and 597 bars (365 with no `Kind`, 52 `gkHorizontalI`, 180 `gkVertical`), each bar 1 or 2 frames (4 have 3) |
| `Animator` | a filmstrip: `AnimationFrameIndex` when bound; else, while its `Accessibility` binding is non-zero (or, unbound, while playing), one frame per `AnimationInterval` ms (none set: it holds its first frame, AIMP's default), reversed while `AnimationReversed` is |
| `TimeDisplay` | a 13-frame strip (0–9, separator, minus, blank) showing the bound seconds as `MM:SS` in `Digits` places, `HH:MM:SS` in eight or more. The time left is negative: `-00:50` in six places and in eight (no hours), `00:50` in five (`AIMPSkinPainter.timeText`, #1404). One whose `Size` is narrower than its digits (187 of the installed skins' 1,081 displays, most one digit wide) is as wide as them, growing away from the sides it is anchored to, about its middle with none (`AIMPSkinPainter.timeRect`): AIMP 5.40 on Luminescence, Kvadro, Andro and Magmatic 2 (#1383) |
| `SpectrumDisplay` | `ColumnsCount` bars `ColumnsIndent` apart, heights from the spectrum, in `Color` (a Delphi colour in `.acs3` and `.acs4`, `AIMPSkinDialect.delphiFlatColors`: FUi's, Protoss's). **The spectrum is AIMP's own**, not the Classic window's display bands (`AudioEngine.spectrumData`: per-region normalised, clamped, square-rooted, 0.90 decay a frame, which pinned the bars high, flattened the middle and lagged): `AIMPSkinAnalyzer` (`Windows/AIMPSkin/`) takes the full-precision stereo PCM (`addFullStereoConsumer`, only while a spectrum or visualization control is seen and playing) through the shared `Visualization/PCMSpectrum` FFT (2048 points, the `.wal` analyzer's core), into 128 log bands, 60 Hz–16 kHz, each the max over its bins, on a −60…−12 dB window, rising 60 and falling 3.0 full scales a second. `Orientation="asoBottom"` hangs the bars from the display's top (ZiX v3.6's reflection; 25 installed skins). `Source` picks the channel (`ssLeft`, `ssRight`, else the mix: 7themes' two displays, the left one `FlipHorizontally`, bass at the centre). Every value is fitted to AIMP 5.40 (harness § *Comparing a spectrum with AIMP's*). The runtime clock runs at 60 Hz while a spectrum shows and plays, else 30. Peak lines (A133): one pixel over each bar in `PeakColor` (`.acs4` `SpectrumDisplay`; AIMP 3.0 `[Spectrum]`), none where `DisablePeaks` is `1` or `True` (`AIMPControlClass.Spectrum.peaksDisabled`); a `PeakLimits` picture replaces it: a ladder of dashes gives its first lit cell as the marker (7themes: a 5×2 dash), and one with no second lit run (ZiX v3.6: 300×40, solid; 51 installed skins) is the whole display, of which the one-pixel line reveals its slice. A peak rises with its bar, holds `AIMPSkinPainter.peakHold` (0.02 s) after its bar last reached it, then falls at `AIMPSkinPainter.peakFall` (33 px) a second, through `AIMPSkinGauges` (`Windows/AIMPSkin/AIMPSkinRuntime.swift`) |
| `VisualDisplay` (AIMP 2: `MultiDisplay`) | the visualization screen, in the mode `AIMPVisualMode` holds: NullPlayer's spectrum, a scope, analog VU meters (PeppyMeter's `vintage` face), its visual effects (`effects`: one `SkinEffectsSurfaceView` a display over the frame's `visualizations` rects, on `SkinEffectSelection.aimp`, the family's own choice, never the Visualizations window's; what the skin draws over the display goes on top, `AIMPSkinFrame.effectsCover`; `AIMPSkinMainView+Effects`), or off (the default, as AIMP 5.40's), which leaves the skin's picture behind it (Hameleon's logo) showing. Its right click opens `pmDisplay`, AIMP 3.0's `MultiDisplay` included. `acVisualNext` / `acVisualPrev` (AIMP 2's VisNext and VisPrev keys) step it, each effect a stop of its own; the choice is kept per skin (`AIMPSkinStore`); `AIMP_RENDER_VISUAL=<mode>` renders one |
| `CoverArtDisplay` | the playing track's artwork filling its rect inside its mask frame, blurred by `BlurLevel` (Soot's backdrop); with none, the skin's frame 0 and then its `CoverFrame` (AIMP 5.40: FUi_Dark's triangle, WMP9's note under its gloss, Unminable's glyph, whose frame 0 is also its mask) |
| `EqualizerDisplay` | its `Skin`, the preamp level as a line in `ColorPreamp` and the bands as a smooth curve in `ColorCurve`, ±12 dB over its height; a clear colour, or `.acs3`'s `clNone`, draws no line |
| `BlurredGlass` | what is drawn under it so far, blurred by `BlurLevel` (0–100), inside its skin's `MaskFrame` (on the control's `Skin` or its resource), tinted by its `Color` |
| `SpectrogramDisplay` | the spectrum over the last seconds (`AIMPSkinSpectrogram`): newest at the right edge (`FlipHorizontally`: left), 33.5 px a second; frequency up from the bottom (`FlipVertically`: down) on AIMP's scale (100 Hz 1.8% up, 1 kHz 17.4%, 10 kHz 75.5%, the top near 22 kHz); `ColorBackground` blended toward `ColorContent` by level, over its `Skin`. Its link makes no difference (Dark's `LevelL` panels show the same). The runtime keeps 30 s of the 75-band spectrum, only for a skin with one |
| `PageSelector` | a cell a frame wide for each page of the group its `Action` link's `Pages` names, from its top left; the shown page's in frame 1, the rest frame 0; a click on a cell shows its page (M5, Red Bias, A4, Soot) |
| `DigitsDisplay` | `Digits` frames of a digit strip (0–9 first), zero-padded, stepped by frame width + `IndentBetweenDigits`; a number below zero shows its magnitude, the minus not a digit, as AIMP 5.40 writes it in declared `Digits` (without them not captured, row 211; `AIMPSkinPainter.digitsNumber`, #1404); value from the `DisplayValue` binding and its `Expression`. One digit of a one-frame image is a plain picture (Vega's cassette sticker) |
| `Rating` | five frames of its star picture (fewer if the strip is too narrow, at least one), stepped by frame width + `IndentBetweenFrames` (negative overlaps: MESS v1.1's 38-px stars at -10, five in 150 px), frame 1 up to the `DisplayValue` rating, frame 0 after; `Visibility` from `MarkAvailable`, true while a local file plays, rated or not (as AIMP marks any file it plays; a stream or server track shows none) |

A double click on the slider or knob of an effect, the speed or the pitch puts it back to its default in every
skin (#1299, the maintainer's decision): the skin's own right-click reset where it has one, else
`AIMPSkinProvider.effectDefault`. Volume, balance, position and the equalizer have none.

What a slider or knob moves (`AIMPSkinProvider`): `prvSpeed` and `prvTempo` are NullPlayer's
tempo-preserving speed (1× held near the middle); `prvPitch` is its pitch shift, the Reference
Tuning offset, ±1,200 cents end to end (off near the middle; it replaces a Reference Tuning chosen
in NullPlayer's menu). AIMP's sound effects (`prvTrueBass`, `prvReverb`, `prvEcho`, `prvChorus`,
`prvFlanger`, `prvEnhancer`; AIMP 2's CHORUS, FLANGER, ECHO and REVERB sliders) have no NullPlayer
counterpart: they draw at off, as AIMP shows them with its effects off, take no drag, and move only
when a skin's script sets them.

Controls nest: a control's own `controls/control` are placed inside its rect (Cassette-3D's `Panel` of animators).
A control is a window inside its item: it draws and takes clicks only within the item's rect
(Telos's 478x330 backdrop panels in their 110-px areas), and one wholly outside it does not show,
unless the item's `ClipChildren` is False (`AIMPSkinItem.clipsChildren`): then its controls draw
and take clicks whole, past its edge (Liada's separator lines across their rows' edges, Unity
2016's title past its `liTrackInfo`, as AIMP 5.40 shows them). Unsaid is True: AIMP 5.40's own
conversions of older skins write True on all but 54 of 8,129 items that leave it unsaid. In the
catalogue 272 items say False (112 skins) and 1,790 True; the rest leave it unsaid. A control with an opacity or blend that
holds others draws with them as one layer, then goes over what is under it with its own opacity
and blend (Telos's dim `bmAddition` mask holding its `bmMultiply` picture: a faint pattern, as
AIMP 5.40 shows it). An item laid out with no room on an axis (0 px wide or high, a bare anchor)
clips nothing: AIMP 5.40 draws Soot's 110-px tree-pane footer (`pafTreeBottom`, its toggles and
track info) from its 0-px `liAioTreeBottom` over the tree above it. A key whose resting picture is empty lets a click through to a key under it
and takes it where none is (FLAT DARK's keys, drawn only while pressed, measured in AIMP 5.40).
A control whose picture names a `MaskFrame` (on its `Skin`, or on the resource that names) shows
itself and the controls in it only inside that frame's shape, filled as the picture fills: A4's
keys are their state's fill seen through a glyph (133 corpus skins).

## Visibility

- `Visible` or `InitialVisible` `False` hides.
- A `LayoutTabbedGroup` shows one page: the one a key, click or script turned it to, which holds
  until its `ActivePage` binding's reading changes (Sharp GF-777's function switch turns `Function`
  over `FunctionStateCounter`, which its script then moves after it: `AIMPSkinState+Overrides`);
  else the page that binding reads (Soot's playlist page while `LyricsVisibility` is 0); else at the
  start its first not saved hidden, else its first (`AIMPSkinIndex.initialPages`; the editor saves
  the pages it was not showing hidden). A script's `Visible` holds over `Visibility` bindings the
  same way, until their reading changes. In a group no `ActivePage` binding turns, a script's
  `Visible` true on a page its own bindings leave on turns the group to it, until one of its pages
  comes on by its bindings (Sharp GF-777's seek group shows `FF` alone, and `Null` again as its
  APLD count is back at 0; Analogue's graph key steps its display graph a view at a time). Not as
  the skin loads (or on the later tick its budget puts one off to), from a script a key or a timer fires, in a
  group its pages' bindings do not turn: AIMP runs those only on a press (G.O.A.T. opens on its full caption, Unfavourable on its first page). A
  script's text `'true'`/`'false'` for `Visible` or `Enabled` reads as Delphi reads a Boolean, in
  any case (Analogue's `Set('visible', 'true')`). A page's own `Visible`/`InitialVisible` says only that: it shows
  while it is the active page, and so do `Visibility` bindings that read off: a group always shows a
  page (CyberLink PowerPlayer's black and silver looks are two pages, each on by its colours' page number,
  0 as the skin opens; `AIMPSkinDataflow.isShownPage`, #1299; Unsquareable starts on its second, playlist
  view; RealPlayer's
  equalizer window holds one page saved hidden). A page with no size or picture of its own fills
  the group, whatever its alignment (Kantaris-Teyp's decks).
- A page the window's own size picks does not size the window. Soot's `MainTabbed` reads `AIOMode`, which reads
  `AioTrigger`, an item `AutoHide` shows from 550 px (`AIMPSkinIndex.pageFollowsWindowSize`; a client its own
  `Visibility` binding decides does not count): its wide view's width
  is not taken as the least, or the deck could not go back under 550.
- A page turned in a form the user cannot size keeps the window's size within the limits of the
  pages it then shows (`AIMPSkinSizing.apply(.turned)`): at least their natural size, measured on
  them (`AIMPSkinRenderer.naturalSize` with the state), at most what their `Size` and `SizeMaximal`
  let it take (`AIMPSkinRenderer.mostSize`, `AIMPSkinAlignment.most`: bars span the item, a row is
  as low as its lowest part, room nothing docked fills does not grow it); a script's `Width` or
  `Height` is held to them too. AIMP 5.40 turns Flo 4K's 3840x21 bar to its Mode 2 page (a
  272x100 picture, `SizeMaximal` 272,100) at 272x100, its top-left kept, and back on the bar's page
  (its 22-px client beside an empty panel) keeps 272 px, 22 tall, until the bar's hover script
  widens it to the screen. Only a turn of a group's page does this (`AIMPSkinState.Object.activePage`
  moved), not a dock site's form or a counter moving the layout, which refit a fixed form as an item
  shown does. A turn to a page bigger than the form grows it, one smaller leaves it as it is: 27
  turns in 8 installed skins grow a form (Flo 4K, Kantaris-Teyp's speakers, GP Equalizer, Eclipse's
  options, AIMP Modern's visualization, Ora Mulih's editor; 2026-12-14, not checked in AIMP but
  Flo's).
- A page turned in a form the user sizes keeps the window's size (`AIMPSkinSizing.turn`): grown to the
  pages' least, held to a width they fix, else as the user left it. AIMP 5.40: Groover sized to 1200x900 or
  1300x700 is that on every page, at 1172 wide grows to its equalizer page's 1182 and stays there on the
  next, and maximized stays maximized and restores to the size it had; Bento goes from 800 px to its basic
  view's fixed 346 and grows from there to its other views' least, 483 and 701. In a form with nothing to
  take its height as it starts (`AIMPSkin.startStretching` false), a page moves the height by its own: AIMP
  5.40 opens Kantaris-Teyp 2.1.2.1 at 461x383, 561 tall with its track-info bar, 596 with its wave bar too,
  and gives each back; it lets no one size that window, where NullPlayer does. Its 1.9.7.5, whose
  playlist takes the height, goes from 423 to 601 with its info bar and stays there, as here. NullPlayer's own cap, four
  times the least, bounds only what a drag asks for and the opening size, never a size the window had. A
  page that fixes its width takes a maximized form out of it, at the size it had; not checked in AIMP, nor
  is a maximized form staying so as a docked form is shown or hidden. A skin that wants a page's
  own size sets it: A4's layout keys put the deck back to its least from any size. A docked form shown or
  hidden, or a layout counter moved, takes the new natural width and its height by the room it moved; the
  width is not checked in AIMP for a form the user has widened.
- A label keeps the box its skin gave it and ends a longer text in "...", a fixed one too: AIMP 5.40 cuts
  Red Bias's " Layout:" to "L..." in its 39 px, and Groover's row of frequencies. Only `AutoSize`
  (`csWidth`, `csHeight`) sizes one to its text (`AIMPSkinLayout.autoSized`).
- A control's `BlendingModeOpacity` (0–255) is its opacity until a script fades it (75 corpus
  skins; Soot's 0 over its swipe surfaces); `BlendingMode` `bmAddition` adds.
- A `Bindings/link` with `TargetPin="Visibility"` hides when its value is 0. The value is its
  `Source`'s: an item's visibility (1/0), or a provider pin. It is shaped by `Expression`
  (`AIMPSkinExpression`: `not value`, `value=1`, `value<>50`, `div`, `mod`). From loosest:
  `or`/`xor`, `and`, `not`, comparisons, `+ -`, `* / div mod shl shr`, as AIMP 5.40 reads them:
  comparisons chain left to right, so `Value1 = Value2 =Value3` compares the first answer's 0 or 1 with
  `Value3` (Luminescence, the only skin with one, #1383); a commutator's input nothing is bound to
  reads 0 (its `Value1`; 183 commutators in 70 installed skins name one); `NOT Value = 1` is `not (value = 1)`, `not` is logical (#894). A `not` right after an
  operator (`2 * not value`) binds to its operand alone; not measured in AIMP. A `not` after its
  operand negates it: `Value NOT` is `not value`, as AIMP 5.40 reads Lux & Nox's tab keys (#1118);
  the corpus writes only that bare form (19 links, 4 skins), so `value = 1 not` is unmeasured.
  Its operators on numbers are the scripts' too (`AIMPSkinExpression.Operator.apply`): `and`, `or`,
  `xor` bitwise on whole numbers, as Pascal's on integers (so logical on 1 and 0); a zero divisor
  nil, the unshaped value kept, where a script raises an error its `except` catches.
- Host values (`AIMPSkinSource.PlayerPin`, read by `AIMPSkinHostState.value`): player state, volume, balance 50, elapsed seconds, time of
  day, `AIMPMainForm.NightMode` (the Mac's dark appearance; the probe's sample player,
  `AIMPSkinPlayerSnapshot.probe` in the test target, is dark: 15 corpus skins
  pick their automatic theme by it). Anything not modelled, including script objects, is 0, except Vega's `CounterPosition`,
  fed elapsed seconds.
- A resource whose `Resource` is a `link` is an alias for another resource (`Skin.BodyFace_` →
  `Skin.BodyFace_4`); `AIMPSkin.image` follows it.
- A window the user sizes whose key or script hides the last item that takes its height (a
  `laClient` or side panel, down to one that holds nothing shown: `AIMPSkinLayout.stretchesDown`)
  is held to the height of what it still shows, and takes no height drag; its width still sizes.
  Shown again, it goes back to the height it had (`AIMPSkinRenderer.collapsedHeight`,
  `AIMPSkinSizing.collapse`). AIMP 5.40 sizes RealPlayer 10's 700x480 window, or one the user made
  630 tall, to 700x118 (caption over transport bar) when its playlist key hides `LCon`, and back to
  480 or 630; RealPlayer 11, 12 and 15 go to 686x114, 664x93 and 700x102. A form with nothing to
  take its height as it starts is not held (unseen in AIMP). The size kept for the next load is
  the user's height, not the held one.
  What `AutoHide` hid, and what its bindings hide with it, still takes the height: it hides for
  want of room, and held to what is left the window would keep it hidden. AIMP 5.40 relaunches Arc
  and G.O.A.T. on a kept equalizer page at full height (790x480, 630x496), and Windows Media Player
  10 and 11 on their kept compact pages held (704x76, 686x135; #1130).

## Providers and skin state

`Schema.xml`'s `providers` are the skin's own dataflow (`AIMPSkinDataflow`):
- `LogicalOperatorCommutator`: `Result` = `Expression` over `value1…valueN`, each a link; with no
  `Expression`, `value1` (28 corpus skins: Office 2016's volume read-out).
- `LogicalOperatorMultiplexer`: `Result` = the `ValueN` its `Switch` link picks (1-based; 0 past the
  values): FLAT DARK's length/remaining read-out, the Elfa and Jupiter reels, Electronica's needle.
- `LogicalOperatorCounter` / `ScriptableOperatorCounter`: `Position`, held in `AIMPSkinState`, else
  a bound `Position` link, else `PositionDefault`. A companion form whose `Schema.xml` entry binds
  its `Visibility` to a counter's `Position` follows the counter as it turns, never at load: it opens
  as `InitialVisible` says (TASCAM CD-RW750's EQUALIZER and PLST: `AIMPSkinIndex.windowCounters`).

`AIMPSkinState` is what the skin keeps for itself, in three parts by how often they move:
- `script`: what keys, bindings and scripts set. On one of the skin's objects (a control, item,
  form or provider: what `FindObject` finds) it is one typed record, `script[name]`, an
  `AIMPSkinState.Object`: a tabbed group's page (keys bound to a group's `ActivePage` or a tab's
  `Visibility` turn it), a counter's position, shown or hidden, docked, moved, restyled, a timer
  switched or retimed. Resource aliases, script variables and config belong to no one object;
- `animation`: what moves every frame while playing, `animation[name]`, an `AIMPSkinState.Motion`:
  a timer fired, an animator's frame, a lamp, the inputs a script last ran on;
- `lists`: where the skin's own playlist stands (scrolled, the rows selected and the anchor, searched).
  Its library lists are NullPlayer's browser, which keeps its own.

A change outside `animation` can move the layout (`layoutMoved(from:)`): the window then measures
its content again. A record with nothing set is no record (`AIMPSkinState.Records`), so equal
states are equal however they got there. A new field goes in the record or part it belongs to and
in `AIMPSkinState.Changes.fields`, which the round-trip test checks by count.

## Scripts

`AIMPSkinScript` runs a `ScriptableOperatorCounter`'s script when the value bound to its `Position`
changes. The subset it runs, and the host calls, are in its doc comment. Anything else stops that
run (`Unsupported`) and the skin keeps its state. Vega's `ChangeCassetteScript` is the worked case:
the cassette keys turn tab pages, `VisibilityCassette` computes the cassette number, the script
repoints `Skin.BodyFace_` to that sticker.

How a script runs, file by file:

| Step | Where |
|---|---|
| Decoded (`FSXMLBIN`) and compiled once as the skin loads, into a typed tree (`Program`, `Statement`, `Expression`, operators as enums; a call's routine or built-in resolved). A tree it does not take is an `AM0008` warning and the script is left out | `+Decoder`, `+Syntax`, `AIMPSkinScript.Library` |
| One `Engine` per job owns the skin, the player's snapshot, the state the scripts leave, what they ask of the player, the budget, and the guards: a counter's script that moves its own counter only moves it; AIMP's EQ bands written in it are asked for once per NullPlayer band. A run that stops leaves nothing behind. It belongs to no actor: it reads only the values it was given | `+Engine` |
| What the window asks (`Job`: the load, a frame, a counter set, stepped or moved, a handler) runs through `perform`, jobs of one request on one budget, each from the state the one before left; each job's `Outcome` is its `AIMPSkinState.Changes` and its commands. The window runs them on the AIMP queue (`AIMPSkinScriptScheduler`), never on main | `+Jobs`, `AIMPSkinState+Changes` |
| `Run` executes one program on the engine: its scopes (dynamic, as FastScript's), `with` objects and binding sets | `+Run` |
| `FindObject(name)` is resolved once into a `HostObject` (the player's through `AIMPSkinProvider`, `prvEqualizer`, an effect, or the skin's own element and provider); `Set` and `Get` take a typed `Property`. A player value a script sets in AIMP's units (balance −1…1, EQ and preamp in dB, speed as a multiplier) is turned into the one unit every provider has, 0–1, and asked as `AIMPSkinCommand.set(provider, value)`, as sliders, knobs, keys and the wheel ask; `AIMPSkinProvider.value(script:)` and `script(value:)` are the conversion, and the host alone turns 0–1 into the engine's units. A script's seek stays `AIMPSkinCommand.seek(seconds:)`, a transport move held short of the end | `+HostBridge` |
| The Delphi functions that read nothing of the skin, one table | `+Builtins` |
| Binding sets a script holds, as `AIMPSkinLink`s read through the dataflow | `+Bindings` |

As the skin is shown, the scripts bound to an input run first, on where it stands (`Engine.settle`),
then each script named after a form (`AIMPMainForm.script`: the reel decks hide their position
preview there, the amplifiers set their tone knobs), the main form's first, then the main form's
`OnLoaded` handler, then the bound scripts whose input those moved (`Engine.loaded`, which says why;
the probe runs it too). A window's tick
is `Engine.frame`: timers, visualization handlers and animators, then the scripts whose input moved.

A run is the program's own `begin … end.` block, then `Execute`; a unit without `Execute` (Arc's
empty `SOFMaster`) is only its block. `Execute`'s parameters are the event's, by name: `State`
(a counter, `var`), `EventData` (a form's events), `Sender, Arguments` (handlers), `Data`
(visualization handlers); a counter's `var` parameter is its state whatever it is called (Red
Bias's `Execute(var ALayout: Integer)`). `var X: T = v` and parameter defaults (`Count: Integer = 5`)
start at their value. Host calls for things NullPlayer lacks finish neutrally: `ExecuteColorPicker`
reads as cancelled, `ApplySkin` and `Randomize` do nothing, `IsFadingEnabled` is false.

A form's window is a script's to read and place by `Left`, `Top`, `Width` and `Height` on the form's
name (`AIMPMainForm` or a companion), in skin pixels on its screen's visible area, of its canvas, as
AIMP's window is the canvas. `Get` reads the place the window gave when the job was asked for
(`AIMPSkinHostState.places`, taken with the rest of the host state; a form with no window yet reads
0), so a `Set` does not read back until a job asked for after the window carried it out: not later
in the same job, nor in one already waiting on the AIMP queue (`AIMPSkinScriptScheduler`). `Set` asks `AIMPSkinCommand.place`, which the window controller
carries out, never the player: the deck's view moves the deck (brought back within reach of a
screen) or sizes it (`AIMPSkinSizing.scripted`: at least its natural size, at most the skin's
`SizeMaximal`, else the screen, since a canvas is a bitmap; a fixed form keeps the size through
refits and the store keeps it), and a companion's move is kept as its place from the deck
(`AIMPSkinFormWindowMaterializer.place`), so a form not shown yet opens there. The Mini Player is the
exception: it keeps no place, so its script `Set` moves a shown one only and a hidden one opens in the
deck's place (#1163; `placeMiniPlayer`), not where the script put it. Of anything that is no
form, these four are properties as any other. Flo 4K widens its 24-px bar to the screen this way
(`(Left + Width / 2) * 2` of the bar its first show centres, kept with `ConfigSet`); Pioneer RT-707
and its family set their playlist over the deck at load (the deck's corner +423, +87); the size
setters of Soot, M5, Red Bias and A4 run on their theme and restore keys. `CurrentDPI` reads 96: a
skin pixel is AIMP's at 96 DPI (Flo divides by `CurrentDPI / 96`). How AIMP counts these on a
multi-monitor desktop is unmeasured.

An item's `SizeMinimal` and `SizeMaximal` a script sets (`.Width`, `.Height`, `.All`), and its
`AlignmentMargins` (`.Left` … `.Bottom`, `.All`), lay the frame out (`AIMPSkinItem.Layout.scripted`,
read through `AIMPSkinLayout.layout(of:)`), and the least size reads them too. A fixed window refits
to them as to an item shown (`AIMPSkinRenderer.scriptedNatural`): one that opens at its least takes
the new least either way, one sized by its picture only grows to a least that no longer fits. Flo
4K's slip timer steps a counter to 30 whose script widens its empty `LayoutTexture` panel to the
screen less 24 px: AIMP 5.40 leaves its 3840x21 bar a 24-px stub at the right edge, the rest
see-through, the window as wide as it was (the slip fits it). Soot 4.0.1's settings timer
(`SetCustomLabelsDelayed`) sizes its two rows of settings to the widest line of hidden caption
templates (`AutoSize` displays whose `Template` writes `\n` between captions, a line break: the
only skin that writes one), adds its content's side margins and its side pane's width, and sets
its dialog layer to that width pulled back by as much: AIMP 5.40 shows the window 727 px wide (746
as written), rows at 230 and 460; NullPlayer 731, its captions a few pixels wider in the Mac's
stand-in font. `ActualWidth` and `ActualHeight` read what is laid out, at the window's size, else
the size the form opens at (`AIMPSkinScript.Engine.actualSize`); a control that shows nowhere is
placed by its `PlaceInfo`, as big as its text when it sizes to it. Either is at most 32,767, a
Windows window's side: Soot's 400,000-px colour bar reads short of the 380,000 its
`ColorbarHandler` tests for, and AIMP 5.40 draws the bar plain. A control's `PlaceInfo.Size.Width`
and `Height` read as written until a script sets them, and lay it out as set (Soot's footer grows
to its toggles and info as they show, `AIOInfoAltAnimTimerAction`). Any other property a script
`Get`s reads as the script set it, else as the control's markup writes it, by dotted path (Soot's
info strip swaps the suffix of its title's `Font.ID` as it moves on and off the cover; read as 0,
it lost its font). A form's `Monitor.Width` and `Monitor.Height` read its screen's size
(`AIMPSkinHostState.monitors`): Soot turns its small-screen layout on below 750 px. An item's
`Alignment` and `AutoHideParentSizeThreshold` take what a script set, at load too (Soot's
all-in-one mode docks its playlist's tab column `laRight` and hides it below 500 px). An item's
`OnResize` handler runs each time a frame draws it at another size than the last, and the first
time it is drawn (`AIMPSkinMainView.noteResized`; the probe runs each once after its first frame;
a handler whose own runs flip its item back and forth, within half a second of each, stops after three
flips, until the item settles on a new size):
Soot works out the room for its large cover, its library mode and its split's flip side so. An
item's `AlignmentMargins.<side>`
reads as set, else as written. One set as the skin loads is
not kept: AIMP 5.40 opens G.O.A.T. with its caption at the written 136 px and Unfavourable with its
menu shut, though their unbound size counters run then, on 0 (52 px; 282 px, open), and so do
Redaw, Redly, GrooveM2 and Mareala 2 and 4 (their captures). 63 installed skins' scripts set
`SizeMinimal`, 14 `SizeMaximal`, 13 `AlignmentMargins`; 19 read `ActualWidth` or `ActualHeight`
(2026-12-14). A timer's `Action` bound to a counter's `Position` with
no `Expression` steps it by one, as a key so bound does (`Engine.fireTimers`; 32 links in 6 installed skins,
Soot's animation timers among them). `CurrentValue` in a link's `Expression` is the target's own
value (`AIMPSkinDataflow.currentValue`): a counter's held `Position`, else its `PositionDefault`; an
animator's `AnimationFrameIndex`, else 0. Flo 4K's retract pushes its slip counter's 30 + 1 = 31 and
steps it back to rest at 0 (A138). A scripted counter's push that reads `CurrentValue` does not run as the skin loads:
it stands at its default until its source moves (a plain counter's is read through its binding), else the load run leaves it at −1 and the
slip never climbs (the counter's rest at −2 before A138 was the push of 0 at load).

Names are read without regard to case, as AIMP 5.40 reads them: `FindObject`'s object
(`AIMPSkinIndex.objectName`), a `Set`/`Get` property (`AIMPSkinScript.Property`) and a provider's
pin (`Result`, `Position`). Measured on Himera 1.1 under Wine (2026-12-11): its tone sliders write
`'bandvalue1'`… and read `'position'`, its middle one finds its low one as `'L_Low'` for `L_low`, and
the curve AIMP saved (`[AIMPSoundOut.DSP] FFTEqualizer.Bands`) matches the script only so. A
script's `BandValue<n>` is AIMP's band n folded into NullPlayer's ten (`AIMPSkinPlayerSnapshot.eqBand`,
AIMP 5's even bands on NullPlayer's frequencies, as Fantasy's band picker labels them: 31, 43, 63, 87…
Hz): a job's writes to one NullPlayer band average, except that a band a control of the skin moves
itself keeps its value over a script's write to the AIMP band beside it in the same NullPlayer band
(`AIMPSkinIndex.controlledBands`; -Flo-4K's script fills the bands between its sliders, and
averaged in, each slider sank towards its neighbours on every run). `Length` of an array is its
element count. `AIMPToneControlTests` checks one skin per tone-script variant, and its opt-in sweep
(`AIMP_EQ_SWEEP=1`) every skin whose scripts write the EQ.

A script's operators are a binding expression's (`AIMPSkinExpression.Operator.apply`), with
text on top: `+` joins text, `in` tests a set, and a comparison compares text unless a number
meets a number or text that reads as one (`'1.0' = 1`), as Delphi's variants do. A zero divisor
raises (`Raised`, Delphi's `EDivByZero`), which the skin's `except` catches; uncaught, it ends
the run where it was raised and what ran before it stands, as in FastScript (Marantz 5030's
position script divides by a `PositionMax` of 0 with nothing loaded).

A skin's `try … except` does not catch `Unsupported` (nor `exit`, nor the budget running out): an
interpreter gap shows as a script that stops (`AIMP_RENDER_SCRIPTS=1`), not as the skin's fallback
quietly taking over. Its `finally` runs whatever happens. Every crawled script finishes so (`AIMP_RENDER_SCRIPTS=1`:
3,489 of 3,489).

## Playlist and library windows

A skin's playlist form (`PLWin`, `_Playlist_`, `PlaylistWindow`, `PlaylistFrame`, `PlaylistForm`)
opens as a window of its own (`AIMPSkinFormWindowMaterializer`). Its library form (`MusicLibraryFrame`,
any form whose lists are `MLTable`/`MLGroupingTree`) never does: NullPlayer's own library window
serves, because a skin's library frame often carries file and transport keys of its own. Only a
library form docked in the deck stays the skin's, and only while it is docked now, by its site or a
script's `Dock`/`Undock` (`AIMPSkinSurfaceSource`, `AIMPSkinDataflow.isDocked`). The skin's forms stand for NullPlayer's through the shared
`SkinSurfaceRouter` (the View menu, a restored session and the skin's keys reach the same window):
keys bound to the form's `Visible` show and hide them, `Maximize` fills the screen. They size from
their edges where `Schema.xml` gives the form `SizingHitTestAreaWidth`, are no smaller than their
docked bars' `SizeMinimal`, and leave their list at least 160 px (`AIMPSkinPolicy.listRoom`; the
other measuring thresholds sit beside it).

**The equalizer is the skin's wherever it holds band sliders** (`AIMPSkinEqualizerPlace`, over
`AIMPSkinIndex.equalizerPaths`; 499 of 791 corpus skins, 2026-12-24): in an equalizer form (ZEN's
`EquaForm`), in the deck, or on a page of another form, in that order. NullPlayer's Equalizer window
then never opens, whoever asks (menu, E key, the skin's `acEqualizerShow` or curve). An undocked
window of its own toggles; one docked in the deck, or on a page of the playlist's form, is only ever
opened, its menu item ticked and inert while it shows, as a `.wmz` skin's is, and a skin switch does
not carry an outgoing one (an open incoming one is revealed with its page or form). A page in the
deck or a playlist form's whose gates read off is turned only by a counter that opens them
(`AIMPSkinState+Pages` `counterOpensPage`): one the group's `ActivePage` binds, or, in a group with
none, one the page's own `Visibility` reads (Kubeba, Mizizi Twiga V3). A named panel between the
window and the sliders must show: `isShown` and the reveal check it, except in a window of its own,
whose sliders a skin may hide while its equalizer is off (CD-BOX). A docked form's placement starts
at its dock site: the site's deck tabs turn to it, and a hidden item around the site is revealed
with it. A form with the curve and no sliders (Prolux's `EqualizerFrame`) is none, as its bands
cannot be moved, nor is a page the menu cannot turn to, except an AIMP 3.0 skin's floating one
(`standsForEqualizer`).

A texture that is no picture (nine-sliced or tiled) round parts is a floor for its item's size, not its
size, in the window as it opens and as it draws: GrooveM2's 26-px frame stretches round its Mini Player's
160-px cover and keys (`AIMPSkinLayout+Measure.swift` `stretchesAround`, #1303). A window the user cannot size
opens taller when keys hung from the top of its page would fall under its bottom edge, where the page takes the
room: AIMP 5.40 opens GrooveM2's settings at 224 px, three check boxes short, and lets the user drag it
(`AIMPSkinWindowMeasure.swift` `keyShortfall`).

A Mini Player is no bigger than the page it shows adds up to (`openingSize`, or its least size if that is
more), whatever its other pages or its first picture (`naturalSize`). AIMP 5.40 gives this size exactly for 10 of
12 measured (2026-12-28; GrooveM2 450x170, W10 302x446, Metro Color 321x511); Ora Mulih v2.5's is 463 wide where
NullPlayer's is 770, M5's 352 where it is 394.

The deck's other windows (visualization, speakers, amplifiers, info panels) are sized form by form,
as `.wal` layouts and `.wmz` views are (`AIMPSkinIndex.sizing(main:companions:forms:schema:)`): one
sizes when `Schema.xml` gives it `SizingHitTestAreaWidth` **and** its root item a `SizeMaximal`,
unless that item says `AllowResizeByWidth` and `AllowResizeByHeight` False. It grows up to that
maximum (a side 0: four times its natural size), a side its root item locks stays natural. A band
alone is not enough: Gilly puts one on every form, tray and drop wheel included. Ground truth, AIMP
5.40: Gilly Matt&Glossy's `VIS` (root `SizeMaximal=600,500`, no locks) sizes both ways and stops
at 600 wide. A form with a tabbed group where one page locks both sides and one holding a `VisualDisplay` locks
neither also sizes, by its band alone and on the unlocked pages only, up to what the page holds (`Sizing.pagesLock`): AIMP 5.40
drags ZiX v3.6's equalizer window (340x164) on its Visualization page, to 670 wide (its 640-px screen and
strips), takes it back to 340x164 on the other two pages, and leaves it there when Visualization shows
again. Without a `VisualDisplay` there it stays fixed (`tasks/AIMP_TASKS.md` row 199). The Mini Player (`TrayControl`) is the exception: its band alone sizes it, along the
sides that neither its root item, its start page nor the one client filling each, all the way down, locks (M5's height
lock is three levels under its start page, #1384). AIMP 5.40 drags Analogue's 239 to 539 wide and
AimpModern's 596 to 746, their heights held by their start pages (#1161); the photo-real decks' trays
lock both sides and stay fixed.

A sizable window shows the part of its canvas that is drawn, so a skin whose soft shadow changes with
its window's `Active` (Analogue's: 16 px wider a side while key) resizes its window at every focus change.
The deck holds its canvas through that (`AIMPSkinMainWindowController.refitTopLeft`) as the forms do,
a drag under way keeps its spot (`SkinnedWindowDrag.windowOriginMoved`), and the deck reads as key
until its first measure, so a saved corner is always the one of the window in use.

| Control | Drawn and done |
|---|---|
| `<control link="Playlist">` | NullPlayer's playlist in `Resources`' fonts and colours; click, Shift- and Command-click select rows, double click plays, wheel, Delete, Return; right-click: NullPlayer's playlist menu (`PlaylistMenuBuilder` through `AIMPSkinPlaylistMenuTarget`), the library source's playlists below its Play |
| `SearchEdit` on `Playlist.QuickSearch` (a named `SearchEdit` with that binding) | the search over the box; a click types into a field over it; rows hold every word. Its `Focused` pin is being typed into and `Text` (and `Cancel`) a search set; Escape clears the search and keeps the empty box focused, Return ends typing, as AIMP 5.40 does (`AIMPSkinSource.searchBox`, read by the skin's hint commutators: Soot's `SearchStateAIO` hides the "Quick search" caption over the box while either holds). Left-aligned text, the hint and the field typed into, starts past the picture's left content margin, 4 px at least (A4 Negative's 26, clear of its magnifier), as AIMP 5.40 draws it. Its `Color` (ARGB; `-1` no colour, as an AIMP 3 box's) fills it only where it has no picture of its own: AIMP 5.40 fills Equinox's navy and leaves Tristania_AIO's and UrbanStyle's textures as they are |
| `<control link="PlaylistSearch">` (classless, `.acs3`'s legacy box) | the same search over the box; its `Focused` and `Text` pins are not indexed and read 0, whatever the search state |
| `SearchEdit` on `MLTable`/`MLGroupingTree.QuickSearch` | the empty box, inert: the library browser has its own search |
| `TabControl` whose `Action` is a tabbed group's `Pages` | a tab per page from the row's start, captioned by the page's `DisplayName` through the `.lng` strings, each its caption's width plus `TextOffsetsActive` either side (at least its picture's, at most `AutoSizeMaxWidth`), at its picture's height; the shown page's in frame 1, the rest frame 0, in `FontActive` and `Font`; a click on a tab shows its page (Bliss_AIO's main tabs, A4's and Dark's settings tabs, as AIMP 5.40 draws them; `AIMPControlClass.pageTabs`) |
| `PlaylistTabs`, `TabControl` on `prvPlaylistManager` | the library source's playlists, after the queue's own tab, "Now Playing", where it is none of them (`AIMPSkinPlayerSnapshot.playlistTabs`), the open one lit in frame 1, `IndentBetweenTabs` apart, in the row `TabsOffset` sets in. Only whole tabs draw, from the one `AIMPSkinTabScroll` starts at; the wheel and the `ScrollUp`/`ScrollDown` keys move it. In a row each is its picture's width, or with `AutoSize` its name's, at most `AutoSizeMaxWidth`; a longer name ends in "…". A double click opens a playlist: it replaces the queue, its tab lit, a spinner for its name, until its tracks are in; one with no track that can be loaded leaves the queue as it is. A server's playlists are listed only while it is the one connected (`SourcePlaylists.refresh`). AIMP 5.40 instead turns to the next playlist by the wheel and keys, which here would replace the queue. A right-click opens the control's `PopupMenu`, or `pmPlaylistTabs` where the skin names none: NullPlayer's playlist menu, the playlists first in it |
| `TabControl` on `prvMusicLibraryManager` | one lit tab, "Music Library", in the row `TabsOffset` sets in from the control's edges (FUi's library tabs 170 px in, after its title; `AIMPSkinControl.Tabs.row(in:)`) |
| `<control link="MLGroupingTree">`, `<control link="MLTable">` | the list's fill (`Look.libraryArea`), with NullPlayer's library browser over it in the window (`AIMPSkinLibraryHost`): over the lists' union where they lie together, over the largest alone where their union is more than a quarter bigger than they are (Soot's tree down the left, its table top right over its playlist: the browser over the table); a script's `Style.RowContentOffsets.Top`/`Bottom` on `MLTable` (BECHA's row-spacing key: 8, 4 or 2 a side) adds what passes 2 + 2 to the browser's rows |

**The library lists are NullPlayer's library browser**, never a second one (review round 4,
blocker 1): the real `ClassicLibraryBrowserView`, hosted through `EmbeddedLibraryBrowserSurface` as
`.wal` hosts it, so every source (local files, Plex, Jellyfin, Emby, Subsonic, radio), its tabs,
search and history work. The renderer draws only the list area's fill and the skin's chrome around it;
the probe's renders therefore show filled list areas.

**The deck's library is wherever its lists are now**, not where the skin wrote them. Soot's `AIOMode`
script moves `liMlTreeView` and `liMlTable` out of `MusicLibraryFrame` into the deck once it is 550 px
wide, and back below that. `AIMPSkinSurfaceSource` walks what each item holds now
(`AIMPSkinDataflow.items(in:)`, `controls(in:own:)`, which the layout draws from too), so the wide
deck's lists are the library the menu ticks and turns, and the narrow deck has none.

- **Which page is turned.** Only a page the user turns: a group whose `ActivePage` follows a value of
  the skin's (Soot's `MainTabbed`, its deck's width) is left out (`isTurnedByUser`). One bound to a
  counter (Soot's `liAioContent`, `AIONowPlayingScreen`) is turned by the counter, as the skin's key
  does it (`counterTurn`), so what else reads the counter follows.
- **No page.** An item written hidden and bound to nothing (Office2016's `Library_TAB`, Toloka's
  `FonotekaContainer`) is shown and hidden itself.
- **Lists that come and go.** A library the user opened follows them
  (`AIMPSkinMainWindowController.followLibraryLists`, checked when the skin's state changes, not at each
  frame): in the deck NullPlayer's window closes, out of it the window opens again, as Soot's `AIOMLRestore`
  puts back its own, at the frame it had (kept across a skin switch and a move). One the deck showed unasked opens
  nothing. The lists must stay half a second: Soot's go in and out four times as it loads.
  A menu close cancels a move still pending. A library the user opened in the deck carries across a skin switch
  while its page shows, or while its return to NullPlayer's window is still pending (half a second), and comes out
  with the browse mode the deck's browser had (else the native window's, `nativeLibraryBrowseMode`). A library form
  docked in the deck is handed over the same way as its lists, and reopens when a script undocks it.
  A toggle made while a counter turn is out waits for it (`whenCountersLand`), as the page it reads moves with it.
  A counter turn a skin switch or a handoff sends is not a press: its script may not ask for a user-only action.

List colours come from `Style` (`.acs4`, a nested `Value`) or `StyleContent` (`.acs5`, the value
itself), ARGB: `RowColor1`/`2`, `RowColorSelected`, `RowColorSelectedText`, `RowColorText`,
`ColorContent`. The library's colour the browser as AIMP 5.40 draws its lists (ad-repo/nullplayer#1055):
its rows alternate `RowColor1` and `RowColor2`, filling the list even with no rows (FUi Dark's 43-px
stripes), so `RowColor1` (else `.acs5`'s `BackgroundColor`) is the browser's background, which has
one; then the selected row's and the row text. `ColorContent` and `ColorText` are not drawn: AIMP 5.40
sets them aside as it converts an `.acs4` (FUi's orange `LayoutContainer1` stays under its white
rows). An `.acs4`'s flat values here are Delphi colours (`AIMPSkinDialect.delphiFlatColors`:
FUi's `RowColorSelected` 52479 is yellow, as the converter writes it over, -13312); nested ones are ARGB.

**The skin's own playlist lights its rows as AIMP 5.40 does** (ad-repo/nullplayer#1042): a playing
row that is not selected in `Playing`; a selected one in its `…Focused` look while the list has the
keyboard (its window in front, the quick search not typed into) and its `…Inactive` one otherwise,
else its plain state's (`.acs3` declares none); the focused row (the last clicked, right-clicked or moved to by a key)
inside a 1-pixel dotted rectangle in `FocusRectColor`, every other pixel of its fill's edge
(`AIMPSkinCanvas.dots`), whatever has the keyboard. `FocusRectColor` is ARGB in `.acs3` too: 0,
or a colour without alpha (DS v1.1), draws none; AIMP 3's `[Playlist]` `FocusColor` is a Delphi
colour, 0 black (Polymeric Sunrise). Each new track, and the playing one when a skin loads, becomes
the one row selected and focused (`AIMPSkinRuntime.followPlayingRow`), when the quick search shows it;
then Return plays it and Delete removes it, as AIMP 5.40 does (4X All-in-One).

Menus by name: `pmPlaylistMain` and `pmMisc` (NullPlayer's playlist menu), `pmDelete` and
`pmSorting` (its Remove and Misc sections, `.wal`'s `PE_REM` and `PE_MISC`), `pmAdd` (add a URL,
folder or files), `pmMLMisc` and
`pmMLMainMenu` (adding to the library, rescanning it). `pmMLGroupingTree`, `pmMLTable`,
`pmMLGroupingPresets` and `pmMLDelete` have no stand-in and open the player menu. Pins:
`Playlist` `Count`, `Duration` (`dd:hh:mm:ss` as text), `Size` (MB as text); `prvMusicLibraryManager`
`BackgroundTaskCount`. `MLTable` `Count`/`Duration`/`Size` and `GroupingPresets` read nothing (the
duration written `dd:hh:mm:ss` too: AIMP 5.40 shows Soot's empty library as `0 / 00:00:00:00 / 0 B`).
A search box's `Cancel` reads as its `Text` (`AIMPSkinSource.searchBox`): Soot shows its ✕ while
something is typed and its search icon otherwise, as AIMP 5.40 does (ad-repo/nullplayer#1040). A key no click works but
its `Accessibility` turns off shows its disabled frame (Soot's search box, its empty fourth frame).

The playlist takes `ItemIndents` and `HeaderIndents` (l, t, r, b) where the skin gives them: a row's
switch and text start its left indent in, its time and marks end its right one in, its lines sit
its top one down (Soot's 22 and 10: switch at 27, text at 46, 50-px rows, as AIMP 5.40 draws it); a
header the same by its own. A header band is at least its `HeaderBackground` picture's height
(Soot's 41 px). A switch shows its second frame, switched on (AIMP 5.40: Soot's filled dot, 4X's
tick and filled square): every track plays in NullPlayer. A group's header lights in
`HeaderBackgroundColors` `Selected` (by focus `SelectedFocused`, `SelectedInactive`) while every
row of its group is selected (4X's orange "test", Soot's grey). A skin that indents its rows
lights a row whole, its switch inside it (Soot); one that does not, from its text (4X).
`HeaderExpandButtonPosition` `ebpRight` draws the expand button at the header's right, its totals
ending clear of it, and takes no room before the switch (AIMPify in AIMP 5.40: "1 / 1:00" then the
button; 105 installed skins ask for it, counted in the load gate's run 2026-12-20).
**Show Track Details** in its right-click menu (on by default, for every skin,
`AIMPSkinStore.playlistShowsDetails`) hides each row's number, second line and rating marks when off:
the two looks skins' preview pictures show (ad-repo/nullplayer#1175). AIMP keeps them as three
options (Preferences ▸ Playlist ▸ Appearance, or per playlist), not in the skin. A one-line row is its
two-line height less the second line and the gap above it, its title and length where they were: AIMP
5.40 draws Analogue's 42 px as 25, Soot's 49 as 33 and 4X's 30 as 17. Every one-line row is as tall as the
tallest title font of any row state asks, its own title centred (a test copy of Analogue: 41 px). To capture either look, write
`Flags` under `[Playlist.Manager]` in the oracle's `Profile/AIMP.ini` before launch: 2047 is AIMP's
default, less 8 (track number), 32 (second line) and 1024 (rating) is 983. Also measured there: 2
groups, 4 durations, 16 switches, 512 expand buttons.
A `TabControl` on the library's `DataSources` captions its one tab "Local files", as AIMP 5.40
names Soot's first source.

## Where windows open

A form's window opens, the first time, where the user last left it with this skin
(`AIMPSkinStore`); otherwise where `Schema.xml`'s `Placement` on its form says
(`AIMPSkin.Companion.DeclaredPlacement`):
`value` 0 left of the deck, 1 above, 2 right, 3 below; `margins` (l, t, r, b): beside the deck the
window stands `t` below its top (Vilma M-212C's right speaker, -626: bottoms level), above or below it
is centred, `b` or `t` clear (K-2's open glass lid, Sharp GF-777's handle). A form beside the deck
whose layout takes height (`AIMPSkinLayout.stretchesDown`, whose placed reading also drops an item
saying `AllowResizeByHeight` False or giving a `SizeMaximal` height) opens as tall as the deck's
natural size less `t` and `b`, never under its own (`AIMPSkinRenderer.placedSize`): AIMP 5.40
opens MMD3 Rainbow's colour themes 194 tall beside its 216-px deck (`t` 22), a 169-px picture over
an empty client, Kantaris-Teyp's speakers, CD-BOX's playlist, vinyl's instruments and bbm-aio's
playlist control at their decks' heights, and synthetic forms beside Arctur's 281-px deck 270 tall
at `t` 11 and 241 at 40, whatever their client holds, sizable or not. These keep their own:
EuphoriaLux2's equalizer, one item that runs down from the top, and Smoke_And_Flame's, one client
that keeps its height (174 and 131); Kvadro's options and Sambakati's equalizer, clients capped by
`SizeMaximal` (a synthetic client capped at 400 or at 250 tall stays 169, one capped only across
stretches); and an AIMP 3.0 skin's equalizer, placed by `[EquaForm] Extends` (Siveria, Sprout, slim:
`AIMPSkinDialect.placedFormsTakeDeckHeight`). Measured over the 627 skins with a height-locked item,
only those windows' sizes move; CD-BOX's equalizer (178, its `t` 325) is the one not seen in AIMP.
Below the deck the same synthetic form took the deck's width less `l` and `r` (846 of 874) and its own height: not done, no corpus skin seen to need it (`tasks/AIMP_TASKS.md` row 121). Without one, by name: left
and right speakers beside the deck, anything else below. A window whose items all start hidden
(K-2's lid, shown while the lid is open) is sized by them (`AIMPSkinRenderer.naturalSize`) and shows
once they do. The deck and the window are placed by their visible edges (`WindowManager.dockingFrame(of:)`),
as they dock: beside the deck is frame line on frame line. Wherever that puts it,
`WindowManager.rescuedOrigin` then brings it onto a screen. Its
window is made only when the form is first wanted; from then it is a snap target of `WindowManager`'s
AIMP branch, so it docks, snaps, minimizes, raises and moves with the deck like a `.wmz` view.

A translucent frame band (Crysis 2 Nanosuite's grey glass) is read as shadow, so such windows dock
with their bands overlapping; the fix tried and the moves that looked wrong are `tasks/AIMP_TASKS.md`
row 54.

## Dock sites

A `LayoutDockSite` in the main form holds another of the skin's forms where AIMP would otherwise
open it as a window (`AIMPSkinDockSites`): `.acs4` names it by `ControlName`, `.acs5` by its
`AllowedForms`' `default`; `InitialDocked` `False` leaves the site empty and the form a window.
The loader mounts the form's items in the site inside one item named after the form, so the keys
bound to the form's `Visible` show and hide it in place, and the form opens no window
(`AIMPSkinDataflow.isDocked`); a docked playlist or library still stands in for NullPlayer's. The site shows
while its form does, so a form that starts hidden (`InitialVisible` False on its `Schema.xml` entry:
Telos's equalizer over its transport panel, LX-tix's playlist over its track details) leaves its room
to the rest until its key shows it; a site that holds no form (its form a window, or
`InitialDocked` False) is hidden (A4 3.2's library site left its playlist off the window). Where
its site does not hold a form NullPlayer keeps a window for, that window stands in for it
(`AIMPSkinDataflow.standIn`). `ContentExtends`
(l, t, r, b) lays the form out that far past the site, which clips it: the docked form's own window
frame falls outside. A form docked in a site starts shown or hidden as its `Schema.xml` entry's `InitialVisible`
says, also one NullPlayer has its own window for (Telos's lyrics column stays closed: its player
opens 523x340, as AIMP 5.40 opens it). A skin switch never hides a form that starts docked (the
carry only opens one), nor is its shown or hidden kept per skin: FLAT DARK's playlist and
equalizer pages start docked, not on their "Restore" placeholders. In a window the user sizes, a
docked form shown, hidden, docked or undocked refits the window as a page turn does: AIMP 5.40
gives Bliss Compact Dark's 450x647 window back its playlist site's room (450x247) when its docked
playlist closes, and takes it again when it opens. A fixed main form does the same with its
width (`AIMPSkinRenderer.fittedSize` → `docked`): Himera is 1261x700 with its playlist docked beside
the deck and 907x700 with it closed, in AIMP 5.40. Its height stays: a site above or below a fixed
deck has not been seen giving its height back (AIMP 3.0's playlist site does, by
`collapsibleItems`). The probe prints `DOCKED <form>`. At run time a script's `Dock` and `Undock`
move a form into and out of the site that names it, and `Parent :=` moves an item or control into
another item (`heldItems`); the layout follows both. The library form NullPlayer opens no window
for is read too (`AIMPSkinIndex.hold`'s `movable`), so an item a script moves out of it is laid out
where it lands: Soot's all-in-one mode puts `liMlTreeView` and `liMlTable` in the deck's
`liAioTreeViewHost` and `liAioTableHost`, as AIMP 5.40 shows its wide deck, the library browser
over the table. A form docks only into its own site: a `Dock`
given another site stops the script (`Unsupported`).

## Text

Template fields: AIMP 5.40's long names (`%TrackNumber`, `%DiskNumber`, `%PlayCount`…) and the
short ones AIMP 3 skins use, which AIMP 5.40 still reads though its list no longer names them: `%T`,
`%A` (album), `%a`/`%R` (artist), `%IN` (position, two digits: "01"; the long `%Index` unpadded:
"1", Analogue's "1 / 24"), `%TN` (track number, empty
untagged), `%TC` and `%DC` (the clock and today's date as AIMP writes them, `HH:mm:ss` and
`yyyy.MM.dd`), `%RT`/`%Rating` (`-`: AIMP's automatic rating comes from play statistics NullPlayer
does not keep), `%F` and `%D` (the file's name without its extension and its folder, as `%FileName`
and `%FileDir`), `%v` (the display's own value as text; empty for a lyrics line, which NullPlayer has not), `%Composer`, `%Comment`, `%BPM` and `%Publisher` (the playing file's tags,
read once per track by `AIMPSkinAudioEngineHost.tags`). A field AIMP does not know reads empty; a `%`
that names none is itself (`%v%` is "80%" in Moocie, Platitude and Analogue).

Times, as AIMP 5.40 writes them (measured on a test skin, 2026-12-14): `%time(HMS;:;)` is
`hh:mm:ss` and `%time(MS;:;)` `mm:ss` (minutes uncapped: `125:00`), every field two digits or more;
`Z` in the third part drops zero hours and the leading zero (`0:12`, `2:05:00`); the time left takes a
minus (`-00:50`, Ace of Hz). While nothing plays, a `prvPlayingFileInfo` template naming a field is blank,
words and all (SplashX's `%E I %S`), and one naming none is shown (J.R Black on Black's `@Lng:75;`), a call over plain words (`%Up(Main Menu)`) too. A playlist's length
read-out is `dd:hh:mm:ss` (`00:00:01:00`, `01:03:05:05`); its group header `m:ss`, `h:mm:ss`, or
from a day `d:hh:mm:ss` (`AIMPSkinFormat.days`, `length`).

`@Lng:Section\Key;` names a string of AIMP's own language files, not the skin's: it reads as the
key's words ("Quick search" for Soot's `Actions\QuickSearch`). A template a script sets
(`Set('Template', '@Lng:48;')`, Telos's options form) is expanded as the markup's is, trailing spaces
trimmed with it.

A key's caption is drawn in its `Fonts`' font for the state it is in: `Hot` under the pointer,
`Pressed` held, `Disabled` while its `Accessibility` turns it off, each read over `Normal` (an empty one
is `Normal`; `AIMPSkinControl.Text.captionFont(_:)`). AIMP 5.40 lights AndroEvolution's sidebar glyphs and
7themes' open tab ("Inf", cyan) in their `Disabled` fonts while their page shows.

Captions, displays and lists draw in the font the control names; none named is Tahoma (AIMP's
default, which macOS ships), whose narrow letters the skins are measured against. A height is drawn
as small as it asks (7themes' 1-px logo caption stays unseen, as in AIMP 5.40); 0 is 8. A height is
the line's: the letters' size is what the face's own list of sizes (`VDMX`) gives that line, else the
height over its `OS/2` line (`AIMPSkinFont.hintedSize`; Trebuchet MS at 16 is 11 px, not 14: 20 sampled
skins' text widths against AIMP 5.40's, #1301). A Windows face
the Mac lacks and the skin does not ship is drawn in `AIMPSkinFont.standIns`' Mac face at the Windows
face's own line, as `.wal` sizes its missing faces (`substituteScale(forMissing:)`), listed only where
a skin's screenshot confirms the size: Microsoft YaHei as Heiti SC, Calibri as Seravek (aero_style),
Lucida Console as Andale Mono, emboldened where bold (CMD). Any other name draws the proportional
system face, never a fixed-pitch one (`.wal`'s B131). Text may carry
AIMP's markup: `[COLOR=#rrggbb]` or `[COLOR=rrggbb]` (the corpus's usual form), `[B]`, `[I]`, `[U]`
and their closing tags (Dark v1.7's title line); `[URL=…]`…`[/URL]` keeps its text plain; any other
bracket is text.

`%UserTemplate1`, `2` and `3` read the title, the artist and the album, as AIMP 5.40 fills them on a
fresh profile (Soot's title tooltip: "Funkorama", "Kevin MacLeod", "Funk and Blues"); any other the
artist then the title, unmeasured. A text read as a value (a file's formatted tags, a concatenator's
`Result`) is the number it spells, else 1 while there is any and 0 for none, and a binding's
`Expression` reads `''` as that empty text's 0: Soot shows its two-line title while the artist is
there and its one-line title on `Value = ''`. In a concatenator's template `%ValueN` of an empty
text input is 0 (Soot's channel pill hides for a stereo track's empty channel text).

A texture resource coloured by a colour resource (`AllowColoration`, `ColorID`) is drawn in that
colour with its own alpha, the first resource of its chain that names one doing it, whichever of
them allows it (the rule in Soot's settings names it, the texture it links to allows it): AIMP 5.40 draws
Soot's black `texSeparatorMainVert` (`texSeparatorVert` in `clrSeparatorMain`) (238, 238, 238) and its
black search box light grey in the light scheme, and M5's search boxes light grey (multiplied, all
three were black). `FindResource` of AIMP's own `AlbumArt.…` colours (AIMP 6) is nil, as in AIMP
5.40: Soot's colour bar stays plain. `IsActive` of an item the window's last frame did not draw
reads 0 (where the window has no pointer, the probe's, its visibility): Soot's compact deck shows
no sort key for the all-in-one playlist it is not showing. A form's `Active` (the main form's
or a companion's) is whether its window is the key one (`AIMPSkinHostState.keyForm`): AIMP 5.40
draws GrooveM2's caption orange while its main window is active and FLAT DARK's blue frame only
round the active window. With no window to go by (the probe, the render sweep) the main form is
the active one. As the skin loads none is yet; then AIMP opens with its main window active,
whatever is in front, so a script bound to it runs again in the load job (Analogue's
playlist placement, ad-repo/nullplayer#1121).

## Not yet

`LayoutSplitView` dragging, `AllowColoration` tinting,
bundled fonts, scripts beyond the subset; bookmarks, playlist manager; the skin's
library grouping presets, delete and search boxes (accepted as inert, `docs/aimp/backlog-archive.md` A115).
