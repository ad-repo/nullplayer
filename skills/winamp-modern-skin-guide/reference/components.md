# Component hosting and surfaces

Reference for the `winamp-modern-skin-guide` skill: hosted components, surface resolution and synthesis, layout, teardown, and mode integration.

#### `TOGGLE`'s parameter is a component **or a container id**

`action="TOGGLE"` addresses a component by short name or GUID (`Eq`,
`guid:{45F3F7C1-…}`) *or* names one of the skin's **own containers**, and Winamp shows/hides whichever
window that is. Resolving only through `WinampModernComponentRegistry.kind(for:)` left every
container-addressed button inert, because that registry deliberately never matches a container id.

Defix's `CONF` button is exactly one — `<button id="CONF" action="TOGGLE" param="Config">` — so its
entire configurator was unreachable: the 31 changeable backgrounds, the eight display styles, and the
songticker scrolling mode. That last one is why the symptom looked like a renderer bug rather than a
routing one: the skin ships `Disable Songticker Scrolling = 1`, its own `onDataChanged` writes
`ticker="off"`, and the only control that could turn it back on could not be opened. `TOGGLE` now
falls through to `containerWindowToggleRequested`, matching an auxiliary container by id
(case-insensitively) — so a skin button and the View menu still resolve through the same windows.

#### `default_visible="1"` — the windows a skin opens with itself

An auxiliary container that declares it is on screen the moment the skin loads, in Winamp and here
(Phase 40). The corpus: **10 containers in 8 of the 17 skins** — Defix's `Config` *and* its `pledit`,
the stock Winamp Modern skin's `Pledit` + `winamp.albumart`, Ujola Cat's `PLEdit` + `ujolaCat`, ZDL's
`EQ` + `thinger`, Overdrive_2's `Pledit`, Love is War Miku's `notifier`, Rika's and T800's
`Warp Browser`. Four parts:

The value may be Winamp's `@HAVE_LIBRARY@` markup macro rather than a literal `1`. It is resolved
across the expanded document before topology runs, so the Media Library containers in Styx,
Shield_Amp, S7Reflex and Defix enter this same path rather than being parsed as false.

- **The attribute** is decoded in `WinampModernContainerTopology` with everything else a container
  declares (`opensByDefault`; the main player is always true whatever it says), and applied by the
  controller right after `scriptsDidStart()` — so a window that opens at load is told `onSetVisible`
  with its geometry already dispatched. It opens **non-activating**: the player is what should be in
  front after a load, not the configurator behind it.
- **It is a default, not a command.** What the user last decided about that window wins over it, so a
  settings window they closed does not come back at every launch — which is why this sat unimplemented
  for eight phases. The decision lives in the **skin's own namespaced configuration**
  (`WinampModernConfiguration`, section `@nullplayer.windows`), so two skins that both ship a `Config`
  window do not share one answer, and "never said" is distinguishable from "said no"
  (`opensAtLoad(opensByDefault:remembered:)`). Only *explicit* routes record — a menu item, a skin
  button, a close box. A script's own `show()`/`hide()` does not: a skin opening one of its windows
  from a timer is describing this run, not the next one.
- **`default_x` / `default_y`** place it. Winamp reads them as desktop coordinates around a player at
  the origin; the player here is wherever the user left it, so they are applied **relative to the
  player's own** `default_x`/`default_y`, in skin pixels, y flipped, scaled by UI Size
  (`arrangedOrigin`). Winamp Modern's playlist at `default_x="354"` lands beside the player and its
  album art under that. A container that declares neither is stacked under whatever is already on
  screen, as every auxiliary window was before.
- **One suppression**, recorded in the skin's diagnostics rather than silently dropped
  (`defaultVisibilitySuppression`), and neither of them blocks the window — the menu, a skin button and
  the skin's own script still open it:
  - **`hostManagedTransient`** — a `notifier` or `tooltip` container. Matched on the id, which is the
    only name Wasabi gives these (there is no notifier GUID) — scoped to auto-opening only, so a
    mis-match costs nothing visible. The notifier *is* host-driven: `showNotifier(for:)` opens it on
    each track change (see [Notifier — track-change toast](#notifier--track-change-toast) below).

  Browser-only containers are not suppressed: their real, policy-gated WebKit surface opens when
  `default_visible="1"`, subject to the same remembered user choice.
- **The video window is exempt from the remembered choice entirely** (B97). `opensAtLoad`'s
  `hostsVideo:` term answers **false** for the container the catalog routes video to, whatever is
  remembered or declared: nothing is playing at load, so a restored video window can only be an empty
  panel — which on Itemskin is a black slab carrying its own `FS`/`1X`/`2X`/`OPTIONS` chrome, because
  its `<Wasabi:StandardFrame:VD>` script mirrors the `Video` container's visibility onto a dynamic
  `cont.clear.vd` it creates. `hostVideoOutput()` opens the window when a film starts and `autoclose`
  puts it away, so *when* it belongs on screen is a fact about the film. Neither of those records:
  playback is not the user deciding, and recording it was what wrote the stale `Video = 1` this fix
  now ignores.

  **The exemption reads the container's own `hold=`/`component=` as well as the catalog**
  (2026-10-20). `applyDefaultContainerVisibility` runs *before* `makeSurfaceCoordinator`, so the
  catalog is still nil there and `routedSurfaceKind` answers nil for every container. machina's
  `<container id="Video" hold="guid:{F0816D7B-…}" default_visible="1">` therefore opened empty at
  every launch — and the Windows menu could not close it, because a routed surface is listed under
  NullPlayer's Video Player item, which stays disabled until a film has played.

  **A persisted per-skin decision is part of the state a "clean" launch reproduces.** This defect is
  invisible to the render dump — the harness installs no windows, so nothing is ever restored — and
  invisible to a fresh profile. `defaults read NullPlayer | grep '_nullplayer_windows'` is the state
  to read before believing a window opened itself.

#### A container `name` can carry its accelerator after `%09` (2026-10-21)

`name="About%09Alt+A"` is the window's name, an escaped tab, then the shortcut Winamp right-aligns in
its Windows menu. `WinampModernContainerTopology.displayName` keeps only the part before it, and every
menu and accessibility label reads that. The corpus: wTunes (About, both vuMeters, Equalizer),
CopperdeckII, Studiosus and Winamp_Single_GUI. The shortcut itself is not bound; the skin's own
`onKeyDown` handles it where it declares one. Duplicate names are qualified with the container id by
`menuLabels` (Bio-Nid's eight `Equalizer` copies).

#### A component's chrome companion is neither listed nor restored (2026-10-26)

Winampple declares `cont.clear.ml`, `.vis` and `.vid`: frame-only containers its scripts show around
`MLibrary`, `Visualizations` and `video`, each carrying the *same* `name`. Listed, each opened as an
empty frame; and once opened from the menu the remembered `_nullplayer_windows.cont_clear_ml = 1`
reopened it at every launch. `WinampModernContainerTopology.isComponentChromeCompanion` — no
component, same display name as a container that declares one — is the one rule `skinWindows` and
`applyDefaultContainerVisibility` both read. It is markup, not the catalog, because the launch
restore runs before the catalog exists. Corpus match set (2026-10-26): Winampple's three only.

#### A window that only fakes a Windows desktop effect never opens (B101, 2026-09-04)

Two containers in the corpus draw no UI at all: they exist to supply something the Windows shell did
not, and the macOS window server already does. ClassicPro engine two declares both — `main.shadow`,
a nine-slice of `frame_alpha.png` glued 15px outside the player, and `main.aerosnap`, the 4px line
grid Winamp's snap preview outlines a half-screen with.

`WinampModernContainerTopology.isHostProvidedDesktopEffect` matches a container whose id's last
dotted component is `shadow` or `aerosnap`, and `setAuxiliaryWindow` refuses to show one **whoever
asked** — a script's `show()`, `default_visible`, or the menu. The container, its scene and its
scripts are otherwise untouched, so `close()`, `resize()` and every handler around them run as the
skin wrote them.

The reason it is a *rule* and not a fixed skin: this cost nothing until B110 gave dynamic containers
real windows, at which point `shadow.m`'s `onSetVisible → newDynamicContainer → show()` chain and
`layout.m`'s snap branch both got what they had always asked for, and cPro2 Dark Aluminum came up
with two bare outline rectangles beside the player — one unplaced in a screen corner, one across half
the desktop. A decision recorded only in prose is a decision that expires the moment the engine
around it improves.

Measured across the 69-skin corpus 2026-09-04: `aerosnap` appears twice (both the engine's own copy)
and no container in any skin ends in `shadow`.

#### `visible` on a container answers two questions, and only the declared one classifies it (B16)

`WinampModernContainerTopology` drops a container that is an **SUI-collapsed stub** — a window a skin
neutralises because its surface is embedded elsewhere. The evidence for that used to be the live
`visible` attribute, and it is the wrong attribute: `setVisible` writes the *same* key when a script
calls `hide()`, so a skin that closes its own detachable panel at startup — the ordinary thing to do
with one — erased the window from `windowContainers` for the rest of the session, taking its native
window, its Skin Windows entry and every probe line about it along with it.

The declared value is snapshotted at container creation (`declaredVisibleAttribute`,
`WasabiSkinInitializer`) and is what `isHidden` reads. **No container in the 36-skin corpus declares a
bare `visible=` at all**, so the check only ever fired on a runtime hide; the collapsed-stub case is
carried by the 1×1 size test beside it, which is what `window-overrides.xml` actually writes.

That size test reads the fixed `w`/`h` only, in both `WinampModernContainerTopology.analyze` and
`WinampModernSurfaceInventory.isWindow`. A tiny `default_w`/`default_h` is where a resizable
window starts: Winampple's `PLEdit` starts at 1×1 and its `standardframePL.maki` resizes it over the
player body every 10 ms. Every other ≤2px container in the corpus declares fixed `w`/`h` (B269).

Measured on Defix, the only skin in the corpus that does this: `CORE_SCRIPT.maki` hides `VISCON` — a
406×360 detached-visualizer window with its own `{0000000A}` holder and control bar — from
`onScriptLoaded`. `RENDER-DUMP` prints its container list *after* `scripts.start()`, so for the whole
life of the subsystem that window was never listed, never rendered, and never measured. The app was
unaffected only by luck of ordering: `setupAuxiliaryContainers` runs **before** `scripts.start()`, so
it saw the container while it was still declared-visible. Any reader added after startup would not
have. Third confirmed instance of *a blind instrument reads as a working feature*.

### Component hosting

A `.wal` skin is a whole UI suite, and skins disagree about where the playlist, equalizer, and library
*are*: cPro-Bento embeds all three in one SUI window, mmd3 ships a playlist window and no library,
CornerAmp ships playlist + EQ, Winamp Modern ships playlist + library. The engine is therefore
**component-hosting-first**:

- `WinampModernComponentRegistry` maps the standard Winamp component GUIDs to a typed
  `WinampModernComponentKind`. **GUIDs never escape the registry**, and matching is *exact* — the
  fuzzy id rule lives in `kindFromHolderIdentifier` and is only ever applied to an engine holder's id
  (`centro.windowholder.library`), never to a container id or a menu parameter. A braced GUID ends
  at its brace: MIDISUI holds `guid:{6B0EDF80-…} (Media library)`, and the label's hex letters had
  joined the digits, so its library was an inert `.other`; five Miku-family `TOGGLE` buttons write
  `guid:{…};video` and now resolve to video.
- Three element types are holders: `<windowholder hold=…>`, `<componentbucket>`, and
  `<component param=…>` (`isHolderElement`). The last is what separate-window skins use for their real
  content — mmd3's `pledit-normal.xml`, Winamp Modern's `ml-normal.xml`.
- **`hold="none"` is not an unknown component — it is "this holder holds nothing", and it must draw
  nothing.** A holder naming a GUID we do not recognize falls through to `.other`, which fills its
  whole rect with the palette's content colour so an unrecognized surface is visibly inert rather
  than invisibly absent. Reading `none` that way put an opaque slab over the artwork underneath: Big
  Bento Modern's `wdh.waveseeker` — the box it reserves for WACUP's integrated Waveform Seeker, a
  plugin we do not have — sits directly on the seek bar, which is why the seek bar rendered as a
  solid black bar (BB12). `componentReference` therefore answers nil for `none`, on all three holder
  forms, case-insensitively, and **without falling through to the id heuristic** — that fallback is
  for a holder that names nothing at all, not for one that explicitly names nothing. The narrow
  reading matters: the same element also carries `autoopen="0"`, which would have explained the
  symptom equally well and is on real, wanted holders elsewhere in the corpus (micro's playlist,
  Defix's SUI), so honouring *that* would have blanked surfaces that work today.
- `WinampModernContainerTopology.analyze` classifies each container: a real visible window or an
  SUI-collapsed stub (1×1 / `window-overrides` invisible), its `kind` (from its own `component=`
  GUID), its layout's `minimumSize`/`maximumSize`, and whether NullPlayer synthesized it.
- `WinampModernComponentHost` is the sandboxed seam supplying app-side content per kind;
  `WinampModernComponentBridge` implements it over `AudioEngine` and owns the embedded library.
- The embedded playlist carries **two** selections since Phase 39: `selectedIndex`, the *anchor* a
  click sets, and `selectedRows`, the set the Delete key, `PE_SEL`'s Select All / Invert and
  `PE_REM`'s Crop work on (`playlistSetSelection` / `playlistRemoveRows`). A click collapses both to
  one row. Both new calls have protocol defaults over the single-row ones, so a host without a
  selection model of its own — every test fake — still conforms.
- **Shift-click extends from the anchor, ⌘-click toggles a row (#1290)** —
  `WinampModernMainView+PlaylistSelection.swift`. `playlistSetSelection(_:anchor:)` carries the
  anchor, so a second Shift-click extends from the same row. ⌘ on a row only *primes* the window drag
  (B59): under 3pt the release toggles the row, over it the window moves and the selection stays.
- **A queue change re-bases the selection (M48).** `WindowManager.reloadPlaylistViews` reaches the
  controller's `playlistContentDidChange()`, which calls the bridge's `playlistQueueDidChange()`:
  the selection becomes the playing row, or empty. That callback fires *inside* every engine queue
  edit, so a bridge mutator reads the selection before calling the engine and writes it after.
- **Dragging a row moves the selection (M69).** `WinampModernMainView` holds a `playlistRowGrab`
  (`App/PlaylistRowDrag.swift`, shared with Classic and Original); each row the pointer crosses
  calls `playlistShiftRows(_:by:)`, which shifts the rows through `AudioEngine.moveTracks` (which carries the current index and shuffle order through the move) and
  writes the moved rows back as the selection. A plain press inside a multi-row selection keeps it,
  and a release that moved nothing collapses it to the pressed row. The protocol default answers the
  rows unmoved, so a host with no reordering of its own leaves the queue alone.
- **The selection bar follows playback.** On every track change the controller's `updateTrackInfo`
  calls `playlistFollowCurrentTrack()` and then `revealPlaylistRow` on every container view (the
  playlist holder usually lives in an auxiliary `pledit` window, not the player), matching what the
  classic and modern playlist views do from `.audioTrackDidChange`. Without it the bar sat on the row
  the user last clicked while playback moved on — and in skins whose palette names no
  `pledit.text.current` (mmd3) the bar is the *only* now-playing marker, so an advance looked like
  nothing happened at all. Relatedly, `drawPlaylistComponent` only lets `palette.currentText` win over
  a selected row's `selectionText` when the skin actually named a current colour; `currentText` falls
  back to `listText`, which is exactly the colour the selection background is drawn to avoid.
- **The playlist draws a scrollbar while the queue overflows (B284)** —
  `WasabiPlaylistScrollbar.swift`, at the panel's right edge, rows narrowed by its width. Art from
  the skin's `wasabi.scrollbar.vertical.background` (tiled), `.button` (the thumb, stretched, never
  shorter than its bitmap or half the track) and `.grip` (centred); width is the thumb bitmap's.
  Without art, the `wasabi.scrollbar.background`/`foreground` colours, then the list text. No arrow
  buttons and no hover/pressed art: NEO's `screenshot.jpg`, the one reference, shows none. A press
  on the thumb drags from where it was grabbed, one on the bare track centres the thumb there. A
  queue that fits draws no bar, so every sweep with the stock (fitting) queue is unchanged; see it
  with `WINAMP_MODERN_RENDER_PLAYLIST=<n>` (NEO `normal` overflows at 8).

There is **one** script runtime and **one** component host per loaded skin, shared by the main window
and every auxiliary container window. Only the main view (`drivesScripts: true`) owns the *global*
script callbacks (theme, actions, mouse, EQ) — layout switching and resizing are **container-scoped**
(below).

#### A frame the skin drew and left for Winamp to fill (B143, 2026-09-06)

A `<Wasabi:StandardFrame:*>` names its body by group id and **the frame's own
`standardframe.maki` is what instantiates it** — `newGroup(getParam("content"))`. Two cases were
already handled: a frame the skin never defines at all (B95, we supply chrome *and* content), and a
frame the skin lays out itself with the content as a sibling (Itemskin, B140). This is the third,
and it was reported as a Modern playlist window that opened as **the skin's own border, title bar
and status strip around a blank white hole**.

`<groupdef id="wasabi.standardframe.statusbar" inherit_content="scripts">` is a skin saying *"this
is my artwork; keep the scripts of the definition I am replacing"* — and the definition it replaces
is Winamp's own `standardframe.xml`, which we do not ship. So such a skin **claims** the groupdef
(the B95 hosted path never fires, because the skin drew the chrome) and **declares no script**
(nothing ever calls `newGroup`), and the content group — the component holder that *is* the playlist
— never entered the graph. Measured on TRON Legacy: `Pledit/normal`, 18 nodes, every one of them
chrome, `pledit.content.group` absent.

The corpus has exactly three: **TRON Legacy** (the reporting skin, `<Wasabi:StandardFrame:Status
content="pledit.content.group">`), **Sony Walkman** and **canum**. Four things carry the fix:

- **The trigger is the missing script, not the claimed groupdef.** A skin that ships the frame *and*
  a script keeps instantiating its own content, and a second copy under it would be the failure mode
  this replaces. Unlike `WasabiSurfaceSynthesizer`'s frame test, the bytecode is **not** read here: a
  declared script is taken at its word, because this path only ever adds a group where nothing else
  could have, and being wrong in the other direction duplicates the skin's body.
- **Both spellings of `content` are read.** `content="…"` on the XUI tag (TRON) and Wasabi's
  `notify="content,…"` on a plain `<group id="wasabi.standardframe.statusbar">` (Sony Walkman, Lobe)
  are one parameter with two syntaxes — `deliverXUIParams` already treats them as one, and so does
  this.
- **The client rect is measured, not guessed** (`WasabiStandardFrames.measuredBorder`), from the
  frame's `resize=` **strips** — the four single-edge values, never a corner. A corner sprite is as
  wide as the artwork's rounding rather than as thick as the border it joins (TRON's
  `component.top.left` is 24x19 against a 5px side), so counting corners would inset the client by
  the corner's width on every side. The strips are the parts that *stretch*, so their thickness is
  exactly the hole the artwork leaves. The check that this is the right rule is external: it yields
  `5,15,-10,-34` for TRON against the `5,15,-10,-36` corneramp_redux's author **wrote by hand** for
  the same Winamp frame.
- **A strip's thickness is its art, not its tile** (B260): the extent of the opaque pixels in its
  bitmap's cut, read from the resource registry (`WasabiSkinInitializer.resourceRegistry`) and cut
  by `WasabiResourceCache.cut` — the renderer's own rectangle, negative offsets included. Mad
  Magazine's strips are 39x37 tiles around a 4-5px edge; measured by tile, its playlist sat under the
  title. The art wins over a declared `w`/`h` on every side (EMP2's library came out at its authored
  400px wide only then); the declared size stands for a bitmap with no file (`$solid`), and a strip
  with neither contributes nothing rather than zero.
- **A side strip's flat band is not its edge** (2026-10-25, `WasabiResourceCache.edgeBounds`): a run of
  identical columns covering half the tile or more is body fill. Circlo_T_roniC's `frame-l`/`frame-r`
  are fully opaque 44px tiles around an 8px edge, and measured whole the browser's buttons overlapped
  and hid `Stop`. Rows are not trimmed by flatness alone: a top or bottom band's flat part holds the
  title or status bar, and trimming rows put YoYoBoy's playlist over its Add/Rem/Sel bar.
- **A top or bottom strip's rows of the frame's own body colour are body** (B464, B475, 2026-11-25):
  when `wasabi.frame.basetexture` (else `component.basetexture`) is one flat colour, a strip's rows
  of exactly that colour are trimmed. Trance_Critic_v2_0's `frame-tm.png` is a 27-row edge over 51
  rows of its navy base texture, and measured whole a blue band covered every hosted window;
  Official_Coldplay_skin's 30-row tiles end in its grey one, and the Thinger's icons sat under the
  status bar. **The trim never passes the title bottom or the status top**: canum, blackwhite and
  pumaSKIN write their titles over plain body-coloured strips, and AniTransformers, Blogz and
  BumbleBee their command bars, so unbounded it covered them. A title group that states no height
  ends where its `window.titlebar.title` text does (pumaSKIN's, `y=0 h=20`); that reading feeds only
  this bound, so frames the trim does not touch keep their measure. 60 gold skins changed, almost all
  a list now filling the panel the skin drew for it instead of leaving a margin of body colour.
- **A `<grid>` frame is measured by its edges** (B465). Center_Fresh's frame is one nine-slice
  `<grid>` (`component.top.middle`, `component.left`, …) with no `resize=` strips, no title group and
  no `LayoutStatus`. Measured by strips alone, its border was zero, so every hosted window's content
  covered the frame and opened bare: Art, Cava, EQ Studio, Flow and six more, while the skin's own
  Library and Playlist, which place their content by hand, wore it. Now a grid's `top`/`left`/
  `right`/`bottom` images count as the four strips, trimmed of rows matching the grid's own flat
  `middle` (not the frame base texture), with the far edges measured in from their cut's size
  (`bitmapSize`). **An edge counts only where the grid lies on that side of the window**: a grid
  inset from the edge is a panel inside the client. Morlock's modal frame holds the engine's own
  `wasabi.panel` grid (`wasabiStandardLibraryGroups`, as are `wasabi.objectframe` and
  `wasabi.window.embedded`) 35–50px in, and counted as border it left ten skins' modal windows no
  client at all. A scan for grids in the skin's own groupdefs misses these, so a corpus check must
  follow the engine's groups too. Center_Fresh measures 21/40/20/39 against the 20/41/20/42 its own
  windows use. Of the 132 gold skins whose standard frame reaches a grid of their own, only
  Technicalium's modal window changed in the render (its 1px side edges). Only i-Skin, iCandy and
  iCandy-2 place an engine panel flush, and they rendered unchanged. **A bare frame can be opaque:** the intake's transparency read missed Center_Fresh entirely
  and called the defect intermittent. Judge frames by the census shots, not by alpha. EGG and
  Anime_Shogo's one bare run (intake #14, 29–42% transparent, a different set each time) has not
  reproduced in any census since (2026-11-17 and 2026-11-25), so it is noted here, not filed.
- **No top strip, the client starts below the title** — the frame's `wasabi.titlebar` group's bottom.
  Circlo's top band is a `move` tile and two corners; measured as 0, its Color Themes list ran under
  the title, and Celica's playlist covered its own title bar.
- **A wholly transparent strip is no border** (2026-10-25): a cut that is readable but has nothing
  opaque in it is an empty box, not an unreadable one, so it neither counts nor falls back to its
  declared size. LCDx's strips are all one empty 39x37 `frame.png`; counted at their offsets, every
  framed window lost 39px on the right and 37px below, clipping the Thinger's icons to 21 rows.
- **The client always ends above the status slot** — the frame's relative `LayoutStatus` top, with
  a bottom strip or without one (B482). With LCDx's strips gone it would otherwise run under its own
  status bar; Celica's playlist had been covering its command bar, and Circlo's client now stops
  above its status text. It applied only to a frame with no bottom strip until B482: Blogz's slot is
  42px up over a 28px strip, so its playlist ended at the strip and covered the Add/Rem/Sel bar.
  Over the 61 gold skins whose slot sits above their strip, 35 changed: about 25 playlists show their
  command bar whole, and library, Pledit, Video and component windows end above an empty status band.
  Two follow from rules elsewhere: Star_Wars_Player's component window, whose holder drops to 23px,
  opens at the component-room size (B136), and Bubble_Tea's tiny default Pledit keeps a 3px list
  above a slot 68px up. 3IO's diff is only its CD `AnimatedLayer` caught on another frame.

**The synthesizer takes these frames as a last resort (B366, 2026-11-10).** `usableFrames` still
prefers a frame whose script builds its client, then the skin's own exemplar layout; only with
neither does it take a frame that has artwork and no content script (`Frame.filledByInitializer`),
because the initializer fills that frame's client. The_Official_Sims_Online_Skin's Playlist and
Library now open in its navy frame instead of NullPlayer's chrome; across gold+silver that adds a
synthesized Library or Playlist window to 37 skins (58 windows), each in the skin's frame. **The About page
keeps NullPlayer's chrome there**: the frame's border is unmeasured, the page is a fixed 380x321,
and pumaSKIN's frame drew its bottom band over the page's version line.

#### A frame may name Winamp's stock `library.content.group` without defining it (B369, 2026-11-05)

The content a frame names can itself be Winamp's: WinPlain's `ml` window is
`<Wasabi:StandardFrame:Status content="library.content.group"/>` and no file in the skin defines that
group, so its frame script's `newGroup` came back empty and the Media Library opened as the skin's
title bar around a grey body. Every skin that does define the group (Andromeda, Anime_Shogo, Cannes,
Electra, Koalla_2) defines the same thing: one `<component>` with the Media Library GUID, filling it.
`WasabiSurfaceSynthesizer.stockLibraryContentGroup` (`WasabiSurfaceStockLibrary.swift`) appends exactly that when a declared container
hands the group to a frame and the skin leaves it undefined. Corpus match set (2026-11-05): WinPlain
(silver); bronze MXP Blue/Green/Rainbow/Silver Flavour, Radio_Flash_Online, UltraBM_v1, VISION.

#### A playlist frame's `<LayoutStatus>` is the playlist's command bar (2026-10-20)

Winamp draws a component's command bar into the standard frame's `<LayoutStatus>` slot (the one
that `exclude="{system}"`s; an `includeonly="{system}"` slot holds only the system menu). For the
playlist that is Add / Rem / Sel / Misc / List, and a skin that hosts it `noshowcmdbar="1"` draws
none of its own: JRS's playlist could not be edited at all. `WasabiStandardFrames.playlistCommandBar`
creates five labelled `<Wasabi:Button>`s sending the `PE_*` actions, and the initializer builds them,
once the graph exists, into each `LayoutStatus` that `playlistCommandBarSlots(beneath:)` names: one
whose container declares the playlist GUID, in a layout with no skin `PE_Add` of its own. 89 corpus
skins draw their own buttons and most also inherit a status frame. The check runs before the bar
exists, because the bar's own `Wasabi:Button` forwards its `PE_Add` onto the `<button>` it embeds:
the old build-then-hide pass found that copy and hid Mac OS X Panther's only buttons (B222). ~220 skins gain the bar, NullPlayer's own playlist window among them where it borrows
the skin's frame. Only the playlist: the video and library components fill their own slots
differently and none of those is wired.

The bar is 114 px wide: five 22 px buttons on a 23 px stride, with labels inset 1 px. Skins that rely
on it start their `PE_Info` text 95–130 px into the slot (Moon Groove, Core-X5, corneramp, motorhead,
wasabi_player), and the original 34 px stride ran the List button under that text (B257).

#### The component bucket — Winamp's thinger (B34, 2026-08-25)

`<componentbucket>` is Winamp's scrolling strip of *installed component* icons: click one to open that
component, and the `<text display="componentbucket">` beside it names the focused one.
`CB_NEXT`/`CB_PREV` scroll it by an icon and `CB_NEXTPAGE`/`CB_PREVPAGE` by a screenful.

In Winamp the icons come from the **components**, not from the skin — no `.wal` ships thinger artwork
— so for as long as this engine published no icon set, every bucket in the corpus drew an empty box,
its caption stayed blank and all four `CB_*` were `.inert`. `WinampModernComponentBucketCatalog`
publishes one: the five surfaces `routeComponentToggle` can actually open (Playlist Editor,
Equalizer, Media Library, Visualization, Video), drawn as vector glyphs on a rounded plate. Four
things are worth knowing:

- **The caption is blank at rest (B314).** It names the icon under the pointer, and after a `CB_*`
  scroll the first icon on screen; it goes blank when the pointer leaves the icons. The Duk Side V3's
  own screenshot, taken in Winamp, shows its thinger drawn and its caption slot empty, and the old
  "first icon at rest" put `Playlist Editor` over the duck where a player's title is read. The focus
  *plate* is separate and still sits on the first icon at rest. Lobe's one-icon strip is read through
  its scroll buttons, which still name the icon.
- **The strip's state is skin-wide, not per object** (`WasabiSkinRuntime.componentBucket`). One skin
  has one thinger however many layouts draw it — Mini_Me_2 declares ten (one per variant), mmd3 three
  (`normal` plus both shades) — and a `CB_*` button names no bucket, so a per-object scroll position
  would leave the arrow in one shape scrolling something the user cannot see. `WasabiTextMetrics`
  reads the focused title through the host's `componentBucketTextProvider` (per host, beside
  `componentTextProvider`: cube mode runs six skins at once), so a caption in a *different* container than its bucket (Styx's drawer,
  ZDL's window) still follows it.
- **The box is Winamp's, the icons are ours.** `WinampModernComponentBucketLayout` reads
  `spacing`, `leftmargin`, `rightmargin` and `vertical` — the two margins run along the **scroll
  axis** in both orientations — and sizes square icons from the cross axis, capped at Winamp's 32px.
  Negative margins are honoured, not clamped (mmd3's shade buckets use `leftmargin="-3"`), and a box
  narrower than one icon plus its margins still shows one: Lobe's is 40×25, and showing nothing there
  is the empty strip again. That includes margins that eat the whole box (B337, 2026-10-31):
  `visibleCount` needs only a non-empty box on the scroll axis, so QL2's thingers (`w=50
  rightmargin=50`, the shade's 30/30, `qt.xml`'s 100/100, the only such buckets in gold+silver) show
  one icon between their arrows instead of none.
- **A bucket has no bitmap**, so it has to be named in *both* `isRenderable` and `isInteractive` or
  it can neither draw nor be clicked — the same pair `<ColorThemes:List>` needed for the same reason.
  The draw dispatch tests `componentbucket` **before** the holder branch: a bucket is a holder
  element by `isHolderElement`, and a skin whose bucket id happened to name a component would
  otherwise draw a playlist in it.
- **Legibility is not the palette's job here.** The plate is `contentBackground` (`selectionBackground`
  for the focused icon) and the glyph comes from `WinampModernSurfaceStyle.legible`, because a bucket
  sits directly on the skin's artwork and `listText` alone can land invisible on it.

**The corpus table this was planned from was wrong, and the lesson generalizes.** It was built by
grepping the shipped XML; a `.wal` draws only what its **include graph** reaches from `skin.xml`.
Three skins ship a thinger they never include — corneramp_redux ("CornerAmp has never had the thinger
but you can add it if you like"), Bio-Nid and Rika — so all three have nothing to fix and nothing to
see, and one of them was the planned live check. Two mechanical traps when re-measuring: `<include
file=…>` paths resolve **relative to the including file** (a closure that only tries the literal
string finds one bucket in thirty-six), and `Lapis_Lazuli.wal` wraps its whole skin in a subfolder,
so it has no top-level `skin.xml` at all. Live buckets in the installed set are seven: mmd3 ×3,
Lobe ×2 (one `vertical="1"`), Overdrive_2, ZDL (own `thinger` container), Styx (in an `alpha="0"`
drawer), S7Reflex (`CB_*PAGE`, vertical) and Nullsoft.Winamp.2000.SP4.Lite, whose full-width
`w="-31" relatw="1"` Thinger window shows the whole five-icon set at once and is the cheapest live
check.

#### The window layer these views sit in

Every `.wal` window is `.borderless`, which changes what AppKit will do for you:

- **`performClose(_:)` does nothing.** It simulates a click on the window's close button, and a
  borderless window has none — it beeps and returns. A skin's `action="CLOSE"` therefore has to route
  to the controller, which quits from the player window (as the classic skin's close button does) and
  hides an auxiliary one. `MINIMIZE` likewise takes the whole set of the skin's windows down together,
  and their style masks carry `.miniaturizable` — no chrome is drawn for it, but AppKit will not
  miniaturize a window whose mask forbids it. Both go through `closeRequested`/`minimizeRequested` on
  the view (every close through `requestClose()`); the view calls AppKit's window commands only as
  the fallback for a view with no controller over it (tests). Phase 24
- **A window with no close of its own closes from its corner.** When the container wears no glass
  chrome and nothing visible in the scene carries `action="CLOSE"` (`needsFallbackClose`,
  `WinampModernHostChrome.swift`), `hostChromeHit` answers `.close` for the `FallbackCloseArea`
  corner, so the view takes it ahead of its subviews and calls `requestClose()` — the base rule in
  `ui-guide` § *Every window closes*. A frame a script glues over another window
  (`windowsGluedOver`) is that window's chrome, so its close forwards to the framed window's
  `closeRequested` and the skin takes the frame down with it. Itemskin's standard frame around the
  Equalizer Studio is the case: it has no close, so the Studio could only be closed from the Windows
  menu. Auxiliary windows get their commands as each is built, so a dynamic copy a script creates
  after load closes too. Phase 24. **The corner yields to a skin control under it**: MIDISUI's
  Media Library layout has no `CLOSE`, and its only way back is a `SWITCH normal` button in that
  corner, which the corner turned into closing the player — quitting the app.
- **A window created with `NSRect(origin: .zero, …)` opens at the bottom-left corner of the screen**,
  which is where every auxiliary container window used to appear. They are placed on **first show**
  — stacked under the main window, clamped to the screen — and never repositioned again, so a window
  the user has moved stays where they put it (`placedAuxiliaryWindows`). Phase 24. A window a
  script has **moved** (`resize()`, or a pin to another window's position) counts as placed too, or
  the first show would re-tile it off the spot the script chose (Olimpiadas' notifier in its
  corner, ONYX V2's visualization over its art box; see
  `scripting.md` → *Writing back the position a window just read is not a move*).

#### Where a skin's windows go — the tiling (B56)

**There is no center stack in Winamp Modern.** A `.wal` skin's windows are whatever shape and size the
author chose, so the arrangement is a **tiling generated in one deterministic sweep**
(`WinampModernTiler`, `App/WinampModernTiler.swift`), not a placement negotiated per window as each one opens. Columns
run down from the player, each window flush under the last; one that will not fit starts the next
column to the right. Fixed order, no scoring, no iteration. The player is the anchor and never moves —
its frame is restored user state.

Two entry points, one slot sequence: `arrangeWindows()` lays out everything at once, and
`tiledOrigin(for:avoiding:)` gives a window opened later the first slot clear of what is on screen, so
it lands where the arrangement would have put it without disturbing anything already placed. **A
slot that lands on a window restarts the walk flush under that window** (`WinampModernTiler.skip(past:)`,
B157). Stepping in the opening window's own height instead left a 126pt gap on Sony_Walkman: a 145pt
playlist under a 164pt equalizer tried two slots on the equalizer and took the third. The launch sweep
never walks this way, since it tiles every window in one pass. `.wmz` shares the walk.

**A NullPlayer window is tiled once, not on every open.** `WindowManager.reopensWhereLeft` (WMP and
`.wal` only) records each window the first time a `show*` path places it — a launch restore counts —
and every reopen after that skips the reset-to-default and `positionSubWindow`, so the window stays
where the user left it. `handleCenterStackWindowWillClose` skips `slideUpWindowsBelow` in the same
families, and `hostedWindowVisibilityDidChange` never slides: a hosted close that slid the window
below into its spot made the reopened window land exactly over it (B158). Classic and Original
re-stack on every open, by design. The skin's own containers keep the same rule through `placedAuxiliaryWindows`. **"Where left" lapses when the host gives the spot
away (B154).** The tiler avoids only windows on screen, so a closed window's slot goes to the next
window that opens. On Sony_Walkman the launch-placed equalizer, once closed, reopened exactly over
the playlist that had taken its slot. So every host placement — `place`, the sweep, and
`positionSubWindow`'s tiling branch — calls `WindowManager.releaseClosedWindowSlots(under:)`, which
forgets the placement of every *closed* window whose frame the new one covers, in both registries.
That window is tiled afresh on its next open. A drag never calls it, so a window the user left
overlapping on purpose keeps its frame. `.wal` only; WMP keeps the plain rule. A controller's own `showWindow`
must never position its window: `WindowManager` places it first (W248), and a second placement there
overwrote the remembered frame for the library and Visualizations windows in every mode.

**The sweep moves a glued frame with its window (B156).** Itemskin and Ebonite keep a dynamic frame
window over each content window from script, and the pair is recorded in `windowsGluedOver`
([scripting.md](scripting.md) → *Writing back the position a window just read*). The sweep skips the
dynamic frames and tiles only the content. Leaving each frame for Itemskin's 10 ms timer to carry was
not enough: a UI Size change dispatches the frame's `onResize` in between, the script's
`syncContent()` read the frame at the content's *old* spot and dragged the content back there, off
its slot and sometimes below the screen. `moveCarryingGluedWindow` puts the follower at the offset it
had from its window before the move. It does not add the move's delta, because Ebonite's `onMove`
has already carried the frame by the time `setFrameOrigin` returns, and a second delta threw it off
by the whole distance. `[place/tile] glued` traces each carry.

Four attempts to solve this per-window failed before the sweep, and the reasons are the load-bearing
part of this section:

- **Nothing decided during skin load can be right.** Containers are created and shown *while the skin
  loads*, which is before `WindowManager` reveals the player at its restored frame, before hosted
  windows exist, and before the standard frame's layout pass settles sizes. Measured on Defix: every
  window was placed against a player at `{{0,695},{406,355}}` that finished at `{{0,677},{426,373}}`,
  and against its own size ~5% smaller than it ended up. `WindowManager.mainWindowController` is not
  even assigned yet, so its managed-window graph reports the skin as having no windows at all. The
  sweep therefore runs from the `restoreSettingsState` completion in `AppDelegate` — the first moment
  the inputs exist — and again at the end of a switch into `.wal` from another family
  (`performReloadUI`). Without that second run the skin's windows stayed where load put them, against
  a player not yet at its frame: on `Aqua_x1` after Original or Classic, the playlist, equalizer and
  library sat at the screen's left edge (M96, 2026-12-23). The switch runs the scene sweep
  (`arrangeWinampModernScene`, as Snap To Default does), not the launch one, because the native
  fallback playlist or library has already been placed against the skin's load-time windows and
  would otherwise share a slot with one of them. It tiles every visible skin window, so one the user
  had dragged away in the other family is tiled too.
- **Lay the scene out before choosing a slot.** `setAuxiliaryWindow` calls `layoutSubtreeIfNeeded()`
  first. Placing before it picks a correct slot for a size the window is about to stop having, which
  is how two menu-opened windows overlapped by 153×174 under a tiling that cannot overlap.
- **`default_x`/`default_y` are not consulted.** They are Winamp's desktop arrangement for a player at
  the origin, and they do not survive contact: Defix's put `pledit` at x 822–1228 and the media library
  at x 1120–1920, overlapping by 108px before any NullPlayer window is counted. Honouring them "when
  the slot is free" cannot produce a clean layout for such a skin — check whether a skin's authored
  arrangement is self-consistent before building on it.
- **Off the right edge, the clamp is the last resort (B153).** Overlap beats a hidden window, so a
  slot past `region.maxX` comes back onto the screen. Before the clamp, a skin wider than half the
  display (EPS, Big Bento) opened every window after column 1 off screen. But a clamp can only pull a
  slot *left*, into what is already there. At 125% on an 1800pt display it pulled Sony_Walkman's
  library 69pt over a centred player, while the 762pt left of the player stood empty. So there are
  three tries, in order. The first is the clamped slot, if it lands on nothing. The second is the
  columns left of the player, which fill right-to-left from its left edge, top down. Last comes
  whichever clamp, right-hand or onto the left edge, overlaps less. At 150% the library fits on
  neither side, and the left clamp covers 64pt of the player where the right one covered 291pt.
  `WinampModernWindowTilingTests` pins all three.
- **The notifier is not part of the arrangement.** A corner toast is host-driven and transient, and
  keeps its corner.

**Snap To Default re-runs the arrangement (B81).** The command has one routine per family, split on
`uiMode.controllerFamily` in `WindowManager.snapToDefaultPositions()`. Classic builds a stack from the
per-feature controllers; in this mode those are almost all nil, so left to fall through the command
moved the player and nothing else, and a skin-owned window dragged off the display had **no recovery
path at all** — a borderless `.wal` window with its titlebar off-screen cannot be dragged back
either. `snapWinampModernToDefaultPositions()` re-centres the player and then calls the same
`arrangeWindows()` sweep launch runs, so "default positions" means one thing in this mode rather than
two. Three details are load-bearing:

- **The player is moved here, and only here.** In the launch sweep its frame is restored user state
  and the anchor. This is an explicit reset, and a player stranded off the display is one of the
  states it has to recover, so it is re-centred first — `recenteredPlayerFrame(size:in:)`, which
  clamps the size into the visible frame so a skin larger than the display still lands with its
  top-left on screen.
- **The sweep does not own everything.** A classic-fallback playlist or library window and the
  standalone video window hang off their own controllers, not off `winampModernHostedController`.
  They are handed to `arrangeWindows(then:)` and laid out by the same tiler, flush after the skin's
  own windows. Not `tiledOrigin(for:avoiding:)` per window: that walk restarts at the player for
  each window and steps in that window's own height, and it avoids siblings' frames that are about
  to move. Measured on Sony_Walkman after a UI-Size change, it left the playlist 190pt below the
  equalizer.
- **The classic-fallback library is the tiler's, not the centre stack's (B147).** It is
  `plexBrowserWindowController`, the one window of this mode that Classic's side-dock refit
  (`refitDockedPlexBrowserToVerticalStack`, run from every `updateDockedChildWindows`) can reach.
  Nine of 79 skins get it (a library the skin neither embeds, declares nor can be synthesized into;
  the `RENDER-DUMP arrangement` line's `library` is in none of the three lists). Ungated, a Cava tiled
  under the library joined the docked cluster and widened it, the refit re-derived the dock edge
  from it, and the library moved 9pt off the player (Sony_Walkman, x 1097 → 1106). The refit and
  the remembered-frame reopen are both gated off in `.wal`, as W237 gated them in `.wmz`. Every other
  skin's library is a skin window, and `plexBrowserWindowController` is nil.
- **The notifier is excluded for free**, because `arrangeWindows()` already claims it and skips it.

**A live UI-Size change re-runs the arrangement too (B56a).** Every window changes size.
`applyUIScale` grows the skin's containers from their bottom-left corner, and `applyDoubleSize`
re-stacks the classic-fallback windows under the player as if this mode had a centre stack. The
launch tiling therefore no longer holds. Measured on Sony_Walkman at 100% → 150%: four pairs
overlapped, including the equalizer 53pt into the player. `applyUIScaleLevelChangeIfNeeded` now runs
`arrangeWinampModernScene` after an applied change. That is the Snap To Default layout, except the
player stays where it is. It is gated on `.winampModern`, so Classic and Original keep their re-stack
(zero `[place/tile]` lines on aquamp). A centred player at 125% or 150% leaves no room on its right
for the library, so it goes left of the player (B153, above). Launch and Snap To Default do the same.

Verify in the running app, never on paper: `WINAMP_MODERN_PLACE_TRACE=1` prints every placement
decision ([harness.md](harness.md)), and the finished layout is read back through the accessibility
API rather than judged by eye. Every claim above is a measurement; four earlier claims that were not
were all wrong.

#### Which layout a container opens in

`WasabiSceneRenderer.primaryLayout(of:)` — the layout named `normal`, else the container's **first
declared** one, which is Winamp's rule. `WinampModernContainerTopology.normalLayout` picks the same
way, so the geometry the topology reports and the scene the renderer draws are the same window.

It used to be `normal` *or* the sole layout when a container declared exactly one, and anything else
threw out of the initializer. `setupAuxiliaryContainers` answered that with a bare `continue`, and
the main window's own renderer answered it with the load-failure placeholder — so a skin whose player
offers several named shapes did not load **at all**. Six containers in the 31-skin corpus were
affected (B26, 2026-08-21): BLAKK's `main` (`boombox`/`remote`/`stick`) and Ebonite_2_1's `main`
(six, starting `full`) — both whole skins — LOBE's `Color Themes` (six `about*` pages carrying its
43-theme picker), and the wasabi standard `Component` shell in Anexa, Sony_Walkman and boom.

Two rules came out of it:

- a container that still cannot be opened records a `WalDiagnostic` (warning,
  `container '<id>' has no window and is unreachable`) instead of vanishing;
- `isListedInWindowMenu` rejects a `name` beginning with `:` — a Wasabi string-table reference we do
  not resolve. The standard `Component` shell is `name=":componenttitle"`, and making it openable
  otherwise puts an empty frame under that name in three skins' **Windows** menu.

The application menu keeps window ownership explicit. NullPlayer-owned surfaces are the first block
of the **Windows** menu. A loaded skin's named, menu-visible containers appear directly in a second
block after a separator, but only after `skinWindows` removes every container routed by the surface
catalog. That makes the blocks non-overlapping: playlist, EQ, library, video, and visualization use
their NullPlayer entries, while genuinely skin-owned windows use the skin block. Skin windows do not
belong in the **Skins** menu, whose loaded-skin section is for themes and skin settings. **Text Size**
is window presentation rather than skin selection, so it sits beside **UI Size** in the Windows menu
while retaining its per-skin value. The `.winampModern` Windows menu also omits NullPlayer's
**Compact Mode** and **Compact Window** entries because `.wal` skins own their compact/shade layouts.

#### Revealing an embedded surface: the script gets the last word, not the first

`revealEmbeddedSurface` sends the skin `System.onGetCancelComponent(guid, true)` and falls back to
Wasabi's `windowholder autoopen="1"` — walking up from the holder and un-hiding its ancestors — when
an explicit request leaves the scene with no visible holder of that kind (B23).

Before that fallback, a holder in **another layout of the same container** is reached by switching to
it (`revealBySwitchingLayout`), as the skin's own `action="SWITCH"` tab button would. AmpTunes_III's Video
tab is a layout of its own (`iWinamp Video`), and the `autoopen` walk only searches the active
layout, so a film started from its Media tab opened in NullPlayer's video window and jumped into the
tab only when the user picked it (2026-11-10). Not at startup: the launch-only reveal below never
switches layouts.

The launch-only library reveal is deliberately different (B25): it sends the event but does **not**
run the `autoopen` fallback. Correct object-typed `NULL` coercion repaired ClassicPro's first tab
activation, so cPro-Bento now opens its own library page and updates `active_tab` with it. Retaining
the old graph writes made the visible page disagree with the skin's bookkeeping. Explicit menu,
script-toggle, and video reveals still allow the reversible fallback because those are requests to
make a surface visible, not startup advice.

**That fallback test is synchronous, and a script is not.** Big Bento Modern is the case that showed
it (B38.2). Its component pages are siblings — `sui.components` holds seven `<group … visible="0"/>`,
one per tab — and at launch a restored session revealed both a playlist and a library. All four
reveals legitimately fell through to the fallback, because at the instant each ran the tab genuinely
was not open; we forced the library page visible; and roughly **0.6 s later** `suicore.maki` opened
the playlist tab it had decided on all along, with no idea a second page was open. Two lists, one
area, drawn on top of each other.

Two rules, and the second is the one that matters:

- `openHolders` reverts what **it** previously forced when it opens a different page. Never anything
  the script set — that path returns early — and a shared ancestor survives because it is in the new
  chain's set.
- Exclusivity is re-checked on **every layout pass**, and always resolves the same way: **the page we
  forced yields to the page the skin opened.** A reveal-time check cannot see a page that does not
  exist yet, so there is no instant at which checking once is sufficient.

Two holders count as competing pages only when their paths diverge at **siblings that each carry an
explicit `visible` attribute**. That is the shape of a tab page and not of ordinary structure: Big
Bento's `wdh.pl` and `wdh.ml` are siblings under `sui.components` and both declare `visible="0"`,
while the top bar's own visualization holder diverges from them at `player.mainframe.big`, which
declares no `visible` at all — so the meter in the header is left alone while the tab switches.

`WINAMP_MODERN_DEBUG_HOLDERS=1` is how all of this was read, and it is the only way: none of it
reproduces headlessly, because the harness sets no component host. It now also logs after each
reveal, not only after a click. The line that named the bug was a holder list containing
`library#wdh.ml2` **and** `playlist#wdh.playlist` at once; the fix is confirmed by the same line
containing exactly one content page.

#### Available components — a holder the host may claim

`autoavailable="1"` on a holder is the other half of `hold="none"`: the skin is saying *this box is
empty, and the host may fill it*. Wasabi's handshake is that the host stamps the component's GUID
into `hold`, then announces it with `System.onLookForComponent(guid)`; the skin re-reads `hold` and
decides what to do with the space. `WinampModernAvailableComponents` is that claim.

Three rules, and each is load-bearing:

- **Both halves, or no claim.** `autoavailable="1"` *and* an empty/`none` `hold`. A holder that says
  only `hold="none"` is a skin reserving space for itself; one that already names a component has
  made its own decision and outranks ours. Across the 36 skins then installed exactly **two** holders pass
  both tests, and both are `wdh.waveseeker` (Big Bento Modern and its Windows 10 edition) — every
  other `autoavailable="1"` holder in the corpus already carries a `hold="guid:…"`.
- **We claim only what we can draw.** `offered` is a set of one. Widening it to the components that
  *do* have surfaces (playlist, library, video, visualization) would let the fuzzy holder-id rule
  place a second copy of a surface the skin has already positioned.
- **The claim runs before the scripts start**, in `WinampModernSkinLoader`, because a skin reads
  `hold` from `onScriptLoaded` onwards. The announcement runs *after* `setSceneVisible(true)`,
  because the handler a skin arms there does its work from a timer that asks whether the layout is up.

**The user can decline.** `Skins → Modern → Waveform Seeker` is a per-skin checkbox, default **on**
(the strip is empty without us, so the state needing no decision is the interesting one), stored in
`WinampModernSkinState` under `@nullplayer.components` / `waveseeker`. It is built **only for a skin
that declares a claimable holder** — two of the 36 — on the same rule as the analyzer picker: an item
that changes nothing on the other 34 is worse than no item. `declaresClaimableHolder` deliberately
counts a holder that is *already claimed* as well as an available one; asking only "is this available"
would hide the toggle the moment it started working.

**Turning it off is `release`, and nothing more.** We return `hold` to `none` and stop there. The
skin's gate is re-read from its own timer, so on the next tick it hides its backing layer and shifts
its transport row back up — the exact inverse of what it did on accepting, performed by the code that
owns that arithmetic. Reversing those moves from the host would be guessing at another skin's layout.
That is also why the toggle needs no skin reload. Turning it back **on** re-claims *and* re-announces,
because the announcement is what arms the timer in the first place, and
`invalidateClaimedComponents()` drops the runtime's cached set so `isNamedWindowVisible` cannot
disagree with the `hold` it is paired with.

**Stamping without announcing is invisible.** The `hold` write is what a skin's *condition* reads, but
nothing re-evaluates that condition on its own — Big Bento arms a timer from `onLookForComponent`, and
it is that timer that compares `hold` against the GUID. `isNamedWindowVisible` must answer from what
was actually claimed for the same reason: the skin pairs the two, so a blanket `false` kept the strip
hidden however the holder was stamped.

#### Deferred host components — a skin may back the box with its own artwork

**A claimed component is drawn after the whole scene walk, not at the holder's declared z-position**
(`drawDeferredHostComponents`). Winamp gives a plugin-hosted surface a real child window, which floats
above every layer the skin draws; ours is painted inline, and for most components that is the same
thing because nothing is declared over a playlist or a video box.

The seeker is the exception, and **the skin makes it one by accepting the component**. Big Bento backs
its strip with

```xml
<layer id="waveseeker.rounder.bg" image="songticker.background.center2"
       x="5" y="88" w="0" h="35" relatw="1" ghost="1" visible="0"/>
```

— declared *after* the holder, and shown by the skin's own timer precisely *because* the handshake
succeeded. In Winamp that layer lands behind the plugin's window. Inline, it landed on top, and a
full-width dark panel over the strip is indistinguishable from a strip that never drew.

**That symptom is worth recognising by name**, because it burned a long diagnosis: the box measured a
*uniform* colour (`rgb(40,42,48)`, which is `songticker.background.center2`), the draw call ran 60×/sec
with the right frame, and even an opaque debug fill produced no pixels. A uniform fill over a
component box means something painted over it — and the covering object may be one the skin only
reveals *in response to* the component being accepted, so a draw-order dump taken at startup will not
show it. Take that dump late, or after the skin's timers have run at least once.

**The playlist is deferred too** (B292, 2026-10-27): Ryoko_Asakura declares its character art
`pledit.char` after the list's holder, and painted inline the art cut the start off every title. Each
deferred node is replayed under its own clip and alpha. Across gold+silver the only other change is a
1–2 px skin border line, a list-edge strip or a watermark that overlapped a holder and now sits under
the list (Moon_Groove pl, NEO / NEO_CLASSIC, WMP12 Portrait Connect, LCDx, Sencillo, cPro Mecha).
It needed B295 first: krazyPlayer's holder resolved 20 px too tall and the deferred list then covered
its ADD/REM bar. `WINAMP_MODERN_INLINE_PLAYLIST=1` is the A/B switch back to the inline draw.
The library's plate is the third (B462): in a window of its own it is drawn again over the scene at the
holder's exact box (never embedded in the player: Kepler's sun is drawn over it on purpose). A
synthesized window's content group carries `nullplayer.client`, which the window region keeps (B461).

#### Where a surface lives

`WinampModernSurfaceCoordinator` is the single answer, for menus, skin buttons, and restore alike:
**embedded → declared container → synthesized container → classic fallback**. `WindowManager`'s
`show*`/`toggle*`/`is*Visible` consult it before their classic paths; the fallback has its own entry
point (`showClassicSurfaceForWinampModern`) because re-entering the public toggles would route back
into the coordinator. The *type* is still `classicFallback` and the entry point is still
`showClassicSurfaceForWinampModern` — it is the classic **controller**, not the classic look: since
Phase 16 those windows paint from the skin's palette (below).

Two things about the embedded case that are easy to get wrong:

- **Revealing one is a Wasabi contract, not a search.** Winamp calls
  `System.onGetCancelComponent(guid, true)` when a component wants to be visible, and an SUI skin uses
  that to switch to the tab/drawer holding it. Detecting a holder and returning does nothing visible.
- **The script is not enough.** ClassicPro handles that event but only `if (active_tab != 0)`, and its
  `active_tab` is already 0 at startup — so it concludes it is already showing the library while
  `centro.library` has never been shown. `windowholder autoopen="1"` is the other half: the holder
  opens its own surroundings. `openHolders(for:in:)` un-hides the ancestors between an `autoopen`
  holder and its layout.
- **The `autoopen` fallback runs only when the skin did not do it itself** (B23). A skin can carry
  one component in several places — cPro-Bento holds video in its tab, its mini view *and* its
  drawer, three holders all declaring `autoopen="1"` — so forcing every one of them open after the
  script had already switched tabs put two more copies of the surface on screen. `revealEmbeddedSurface`
  now asks the scene (`hasVisibleHolder`) between the two halves.
- **A skin-drawn equalizer is embedded only when the skin declares no equalizer window** (B73).
  Winamp defines no EQ component GUID, so an equalizer is recognised from ordinary sliders carrying
  `EQ_BAND`/`EQ_PREAMP` — cPro in a drawer, mmd3 and stock Winamp Modern in a main-window drawer,
  CornerAmp in its own `eq` container. That match used to be unconditional and beat the declared
  container, which is the same trap `.video` fell into below: impulse draws EQ sliders in its player
  **and** ships a 198×158 `Equalizer` container, so the drawer won the catalog and the window became
  unreachable — routed to as the equalizer surface, and therefore absent from **Skin Windows** too.
  The gate is measured, not assumed: over the 36 skins then installed 14 declare an equalizer container
  and 4 embed, and impulse is the only skin in both sets, so this moves that one skin.
- **An embedded equalizer is open when its controls are drawn, and the menu cannot switch it**
  (B253). Every other embedded surface is as visible as the player, because revealing it is a
  component request the skin answers. The equalizer has no component, only the skin's own controls
  inside the player — Love is War Miku swaps the main face for an EQ face from its own `eq`
  togglebutton (`param=""`, the script's `onToggle` does the swap) and turns back from a second
  button on that face; Moonkore slides a drawer. So Windows → Equalizer is checked when
  `WasabiSceneRenderer.showsEqualizerControls` finds an `EQ_BAND`/`EQ_PREAMP`/`eqvis` drawn with
  room and alpha, and disabled. The coordinator names the rule once, `isSwitchedBySkin` (embedded
  with no component GUID), which both `isSurfaceVisible` and `isMenuToggleable` read. Pressing the
  skin's button for the user was weighed and left: the button that closes the face is not
  identifiable from markup (Miku's is `back`, `TOGGLE` with no param).
- **`.video` can be embedded, `.visualization` cannot** (B23). B20 made video never-embedded to stop
  Winamp Modern's *invisible* in-player holder winning over its real video window; the rule is now
  conditional on the skin declaring a **visible** video container, so an SUI skin whose only video
  surface is a tab (cPro-Bento) hosts the picture there. `hostVideoOutput()` reveals the tab, lays
  out, attaches — and places the picture **twice**, because revealing a tab sets off the skin's own
  `onResize` cascade a turn later. `VID_1X`/`VID_2X` stay inert for an embedded box: sizing it to the
  stream would resize the whole player around a tab. Switching away from the tab mid-film unparks the
  picture into NullPlayer's own window, which is `detachVideoOutput`'s existing rule.
- **Two holders of one kind on screen: the biggest box wins.** `hostedVideoSurface` used to answer
  with a dictionary's first value, so the picture landed in a different box between runs of the same
  build.
- An embedded surface owns **no `NSWindow`** and must never reach docking, compact-mode snapshots, or
  frame persistence.
- **An embedded library is revealed once at launch** (`revealEmbeddedLibraryAtStartup`, right after the
  catalog is reconciled) — cPro-Bento opens on its Media Library tab, and without this that tab is an
  empty pane until the user picks Windows → Library Browser. Only for `isEmbedded(.library)`, so a skin
  with its own library window opens nothing at launch. Not on a skin with a ClassicPro tab strip
  (`ClassicProTabStrip`): the strip restores its own tabs, and the reveal would pull a Media Library
  tab the user closed back in (B350). Nor when the library page was closed as the skin last went away
  or the player last left a layout that holds it, such as for its shade
  (`WinampModernSkinState.libraryPageWasShown`): Big Bento remembers its own collapsed player, and
  the reveal opened the library in it at every launch.

The four steps in full, since every request — a menu item, a skin button's `TOGGLE guid:…`, a restored
session — resolves through this one catalog in this one order:

1. **Embedded** — the skin already shows it inside a window it owns (above).
2. **Declared container** — the skin ships a window for it
   (`<container id="Pledit" component="guid:…">`).
3. **Synthesized container** — the skin ships none, so one is built *before initialization* from the
   skin's own `<Wasabi:StandardFrame:…>` around a `<component>` of that kind. Only in the
   separate-window arrangement, and only when a frame qualifies (see below).
4. **Classic fallback** — NullPlayer's own window, **with a diagnostic naming the prerequisite that
   failed**. Until the skin's palette loads, geometry is unchanged from the classic windows — same
   title-bar height, borders, and button boxes — so only the pixels differ. Once it has loaded,
   `SkinnedSurfaceChrome.hidesPaletteTitleBar` is true and the window wears the titleless 6pt gloss
   rim instead (see *NullPlayer-owned hosted windows are lazy*). These windows draw at the app's
   own scale, never `player width / 275`: `WindowManager.playlistChromeScale` exempts `.wal` as it
   does `.wmz`, since a `.wal` player's width is its skin's canvas, not a zoom. Slimline XP's
   1024-wide taskbar had drawn the playlist at 3.7x and snapped it 1024 wide (fixed 2026-10-24).
   The equalizer likewise opens at its own width, not the player's (`EQWindowController`, gated on
   `.wal`): its view keeps its aspect, and under Clock V2.76's 597-wide player it drew 343 wide
   between clear margins, with the close corner in one of them (fixed 2026-10-25).

Which skin lands on which step is measured per skin: see the routing table in
[compatibility.md](../compatibility.md#hosted-components).

#### ClassicPro's SUI tab strip (B350, 2026-11-01)

On a ClassicPro skin (either engine: `Cpro…` keys in `_v1`, `cpro2…` in `_v2`) the embedded pages are
tabs in a strip `CproTabs.m` owns, and `ClassicProTabStrip` is the host's whole view of it. A tab is
**open** while it is in the strip, and the Windows menu ticks exactly the open ones. Media Library and
Playlist are the Library Browser and Playlist Editor items (`tab(for:)`, routed in
`…+EmbeddedPages.swift`); every other tab, widget tabs included, is a row in the skin section
(`skinMenuEntries`), which replaces the skin's own `Web Browser` and widget-name items. The plugin
page is never listed. The last open tab cannot be closed (its item is disabled).

- **The host never edits the strip.** It sends the SUI the engine's own `switch_to_tab`: switching to a
  hidden tab pulls it back in, and a tab whose `…One.TabAutoClose.<n>` flag is set leaves the strip as it
  is switched away from. A close therefore sets the flag, switches away (to the tab and back when it was
  not the selected one), and clears the flag.
- **The flag is load-time only.** Left set, it removes a tab behind the user's back, because the engine
  reopens tabs by itself (a film switches to Video). The closed set is the host's record instead:
  `@nullplayer.tabs`/`closed` in the skin's state, snapshotted after each open and close and as the skin
  unloads. `prepareFlags` sets the closed tabs' flags before the scripts start, so the engine builds them
  hidden, and `attach` clears every flag once the strip is built.
- **The tab's own *Auto Close Tab* is withheld** from its right-click menu
  (`WinampModernScriptRuntime.withheldPopupTitles`): it set the same flag and took tabs out of the strip
  where no menu could bring them back.
- **Skins → Modern → Restore Default Tabs** (only while a strip is loaded) reloads the skin, and between
  unload and load forgets `ClassicPro`/`TabOrder_*` and the closed set: every tab open, in the engine's
  order. It has to run there, because `CproTabs.m` writes its order back from `onScriptUnloading`.

`WinampModernB350Tests` pins the host's half against a stand-in engine on both spellings;
`app-control/scripts/bento_tabs.sh` drives the real strip off `WINAMP_MODERN_TAB_TRACE` (see
[harness.md](harness.md)).

#### Synthesizing a missing window

`WasabiSurfaceInventory` walks the *expanded document* before graph creation — through `<group id>`,
XUI tags, `inherit_group`, `embed_xui`, `Wasabi:Frame` panes, standard-frame `content=`, and typed
holders — and `WasabiSurfaceSynthesizer` appends a `<groupdef>` + `<container>` for each missing
surface in a **separate-window** skin. Both run before `WasabiSkinInitializer`, so synthetic XML is
registered, inheritance-validated, instantiated, and script-bound exactly like the skin's own.

- It has to be pre-graph: reading the live graph would come too late for synthesis *and* would mistake
  cPro's script-built holders for missing surfaces.
- Redefined group ids keep expanded-document order here just as they do in the initializer. Each
  reference follows the newest definition at or before its own position (or the first definition for
  a forward reference), so a later group body cannot change an earlier container's surface inventory.
  Template children inherit the outer instance's position; inheritance and `embed_xui` edges resolve
  where their definition was declared.
- Ambiguity suppresses synthesis. A duplicate skin window is a much worse failure than a classic
  fallback.
- A frame qualifies only if the skin declares it *and* it carries the script that instantiates its
  `content=` group. The built-in `wasabi.*` shells never qualify — synthesis reads the *document's*
  groupdefs, so a seeded shell is not a candidate, and one would produce a titled empty box.
- mmd3 declares `wasabi.standardframe.*` with **no `xuitag`** (real Winamp's standard library supplies
  it). `WasabiTypeRegistry.registerXUITagAlias` fills an *unclaimed* tag pointing at an *existing*
  groupdef, before the shells are seeded, so a skin's own `xuitag=` always wins.
- **Winamp defines no equalizer component GUID.** An equalizer is recognized by its controls
  (`EQ_BAND`/`EQ_PREAMP`/`<eqvis>`) and a synthesized one uses `guid:eq`. `EQ_TOGGLE`/`EQ_AUTO` do not
  count as evidence — a button that opens the EQ is not an EQ.
- **A single-window skin is synthesized a Library and nothing else** (B442): one that embeds its playlist reaches no library of its own, and used to open NullPlayer's plain window for it. Nine corpus skins are of that shape.
- **An equalizer is never synthesized** (`synthesizableKinds` excludes it). Synthesis always builds
  the same body — a standard frame around a `<component>` holder *we* invented — and never wraps the
  skin's own controls. For the playlist and the library that holder resolves to a complete NullPlayer
  surface, so the window earns its place. The equalizer's component holder is a stand-in:
  `drawEqualizerComponent` paints eleven tracks with 3px thumbs and nothing else — no on/off, no auto,
  no presets, no band labels, no dB scale.
  **Two routes reach an equalizer and they must agree.** The menu resolves through the catalog
  (`WindowManager.routeSkinSurface`, which asks the coordinator as `.wal`'s `SkinSurfaceRouter`), while a skin's own `TOGGLE Eq` button goes through
  `WinampModernMainView.routeComponentToggle`, which checks the *auxiliary containers* before falling
  through to `WindowManager.toggleEqualizer()`. Leaving the container synthesized but unrouted made
  those two disagree: the menu opened the full classic EQ and the skin's button opened the stub. Not
  synthesizing it is what keeps them consistent — both fall past synthesis into the same window.
  Defix and T800 are the measured cases (neither declares a single EQ control); a skin that draws its
  own equalizer is matched as embedded or declared first and never reaches synthesis.
- **What that fall-through opens is a hosted window, not the standalone one** (B55). The equalizer is
  the one *component kind* in the hosted-window registry, and it is there for the reason synthesis
  rejected it: a hosted window mounts the complete `EQView` — bands, preamp, ON/AUTO/PRESETS, the
  curve — inside the skin's own standard frame, where the synthesized `<component guid:eq>` holder
  would have mounted the stub. So the order the equalizer actually resolves in is **embedded →
  declared → hosted window in the skin's frame → NullPlayer's own window**, and only the last of
  those wears the palette chrome (the gloss frame, as above). Both routes still agree because both end at
  `WindowManager.toggleEqualizer()`, which consults the coordinator, then the materializer, then the
  standalone controller — in that order, from one place.
  `EQView` draws the classic layout in a *hosted* mode: no title bar, no close button and no window
  drag (the frame owns all three), and its `Metrics` spread the ten bands, the preamp and the buttons
  across whatever width the frame gives it, so a client area wider than the 275 the artwork was cut
  for fills rather than letterboxes. Drawing and hit testing read the same `Metrics`, which is the
  only thing keeping a spread slider clickable where it is drawn. The window opens at the player's
  own width on first materialization only — never re-applied, so a window the user has resized stays
  resized.

#### The About page is a group, not a window (2026-09-01)

**`skin.about.group` is the one surface where the skin draws the contents and the host supplies the
window.** It is what Winamp instantiates on the "Skin" page of its own About box, so a skin defines
the group and never a container around it — twenty of the seventy measured skins define the group and
exactly one (Nullsoft 2000 SP4 Lite) also declares the window. Reading "no container" as "no About
page" is what left `TOGGLE guid:{D6201408-476A-4308-BF1B-7BACA1124B12}` opening NullPlayer's AppKit
panel over skins that had drawn their own.

`WasabiSurfaceSynthesizer.aboutRoute` resolves it in the same pre-graph pass as the surfaces above,
and answers one of three things:

- **a container the skin declared**, when any container's subtree hands `skin.about.group` to a frame
  as its `content` — that skin's own window is the route, and synthesizing a second one would give it
  two About windows with its own button aimed at the wrong one;
- **`nullplayer.about`**, a synthesized container holding one standard frame around the skin's group.
  Unlike the surface containers it wraps the *skin's* groupdef directly, so there is no synthetic
  content group to register;
- **`nullplayer.about` in NullPlayer's glass chrome**, for a skin with no usable frame: the page fills
  a frameless container marked `nullplayer_hostchrome`, whose view draws the gloss rim — see *No
  window wears tooltip art* below. The reason is still recorded;
- **nil**, only for a skin that defines no About page, which is what keeps NullPlayer's own panel as
  the fallback.

Two consequences worth knowing before changing it:

- **The size is the host's decision, and 380×358 is Winamp's.** Every corpus About group is
  `fitparent`, so nothing in the markup says how big the window should be; the artwork behind them is
  cut at 371×321 (Big Bento and Nullsoft 2000 at 380×321), and Nullsoft 2000 — the one skin that
  declares the window itself — asks for 388×349 around a 380×321 page. The extra height over 321 is
  the standard frame's own title bar and border, which differs per skin, so a page can sit a few
  pixels short of or past its artwork. The window is resizable.
- **It is deliberately not in the Skin Windows menu.** `isListedInWindowMenu` excludes every
  synthesized container, so the routes are the skin's own button and the skin menu bar's
  **Help → About This Skin**, which `ContextMenuBuilder.buildWinampModernHelpMenu` adds beside
  "About nullPlayer" only when `WindowManager.winampModernHasSkinAbout` is true. The two entries are
  Winamp's own two pages: one is about the player, the other about the skin.

#### NullPlayer-owned hosted windows are lazy

Spectrum, Cava, Flow, PeppyMeter, Art, Audio Analysis, Waveform, ProjectM — and the fallback equalizer —
use a second, typed window catalog. All but the equalizer are application features rather than Winamp
component GUIDs, so they must never be added to `WinampModernComponentRegistry` or to load-time
component synthesis. The equalizer is the one exception, and only on its *fallback* path: it is still
a component kind, still routed by the surface coordinator first, and reaches this catalog only once
every skin-owned step has declined (B55, above).

- `WinampModernHostedWindowRegistry` is the only production table for identity, title, geometry,
  hard minimum/maximum size, center-stack policy, and content construction. A new application-owned
  window needs one registry entry plus a `WinampModernHostedSurface` conformance on its existing
  content view; it does not need a feature branch in the synthesizer, main controller, or materializer.
- Loading a skin records only a `skinFrame` or `classicFallback` route for each id. It creates no
  graph objects, renderers, adapters, or `NSWindow`s. This is deliberately different from eager
  skin-authored auxiliary containers, whose scripts may address them during `onScriptLoaded`.
- The first show/toggle/restore request asks `WinampModernHostedWindowMaterializer` to instantiate
  one trusted subtree in the existing runtime. The container is marked
  `nullplayer_synthesized="1"`, has the synthetic host source path, and holds exactly one registered
  `guid:np.<id>` token. All three provenance checks are required; the same token written by a skin is
  unknown and inert.
- Close hides and retains the instance. Reopen reuses it; UI Size changes resize only materialized
  instances; skin/mode teardown destroys them once. If request-time construction fails, the partial
  graph/window is rolled back and the existing standalone controller opens immediately.
- **A view's client floor is a standing minimum, not a one-off grow** (B415, B427). A registry entry
  with `clientFloor` (the Equalizer Studio, 688x518 pt) needs that whole area inside whatever chrome
  the frame's script draws. `growToClientFloor` measures the chrome once, after the scripts build
  it (`canvas − holder`, in skin pixels), and keeps it (`clientChrome`). From then on
  `floorCanvas` = chrome + floor ÷ UI Size is folded into the window's `contentMinSize`, so a drag
  stops there, and `applySkinScale` grows the canvas to it, so a smaller UI Size widens the canvas
  rather than squeezing the view. `windowDidResize` holds a proposed canvas to it as well: AppKit
  stops a drag at `contentMinSize`, but a size set any other way, such as a restored frame saved at
  another UI Size, reaches the delegate unclamped. Opening the window once was where the floor used to apply, and
  then never again: Simple_Amp_'s Studio, opened at 100% and switched to 50%, came out 394x326 pt
  with its panels overlapping. The chrome stays in skin pixels and the floor in points. That is why
  the floor canvas depends on UI Size.
- **Fullscreen moves the view, never the window.** A skin window is borderless, so
  `NSWindow.toggleFullScreen` does nothing on it — the dead path every hosted window's F and
  Fullscreen menu item took until 2026-11. Every `.wal` fullscreen — a hosted window's
  `requestFullscreen` and the skin's own AVS window's `VIS_FS` / F — goes through the one
  `WinampModernFullscreen.shared`, which moves the view into a screen-filling window and back (Esc,
  the view's own F; a double-click only where the view passes clicks through, i.e. the AVS engine
  view), so two fullscreens can never stack. Every hide and teardown of a hosted window exits first,
  from `WinampModernMainView.setSceneVisible(false)` — the one seam the materializer's toggle, hide,
  script and container paths all reach before ordering the window out; exiting later would re-front
  the hidden window. The holder's layout skips the fullscreen view (it would shrink the picture into
  a corner), and exit puts a view that filled its holder back to filling it and asks for a layout, so
  a UI Size change made meanwhile is picked up. Two things the move needs: the surface's `resume()` re-pins what it
  pinned to its window (`ModernProjectMView.resume` is a GL transition restart — without it the
  picture freezes on its last frame), and `WinampModernMainView.setHostedContentActive` skips the
  surface that is fullscreen — the fullscreen window covers the holder, and the holder's occlusion
  suspended the very surface on screen.
- The hosted surface is chromeless: the Wasabi standard frame owns close, resize, keyboard, and
  artwork. The same existing feature view draws its shared `.wal`-palette fallback chrome only when
  it remains inside the standalone controller. **It does not own the drag** — see below.
- **That fallback chrome is the WMP gloss frame, with no title bar (2026-09-26).** Reported as
  *"replace the chrome default window style with the same style used in wmp mode"*: the flat
  palette title bar and bands are gone, and every standalone fallback — the spectrum family,
  waveform, ProjectM, library, playlist, equalizer and Sonos Rooms — wears
  `SkinnedSurfaceChrome.drawGlossFrame` with the undrawn top-right close target, exactly as `.wmz`
  does (`wmp-skin-guide/reference/windows/hosting.md`). The gate is
  `SkinnedSurfaceChrome.hidesPaletteTitleBar`: the WMP family, or `.winampModern` **with a loaded
  palette** — before the palette arrives these windows draw classic sprites and must keep classic
  metrics, so a gloss rim then would misplace their content. Sonos's chrome keys its palette path on
  the same gate. Only skins whose standard frames all fail synthesis reach this route; `canum` is the
  measured case (playlist, library and every hosted window). Skins that lend a frame are unchanged.
- **No window wears tooltip art as its frame — every one wears glass chrome instead (2026-09-27,
  extended 2026-09-29). This is a hard rule: nothing may show the cream tooltip box.** ClassicPro
  engine `one` (`load.xml`) builds `wasabi.frame.layout` — the body of all four of its standard
  frames — from a grid of `wasabi.tooltip.*` bitmaps and draws its `~`/`x` as text, so anything framed
  in it is a cream tooltip box that has nothing to do with the player (reported on
  `211786-Cpro_Winamp_Modern`: *"the titlebar color is different than the main window"*; and again
  for its About page, *"nothing should use that cream tooltip. everything should be chrome"*).
  `WasabiSurfaceSynthesizer.paintsOnlyTooltipArt` identifies such a frame: every bitmap — followed
  through `inherit_group` and child `<group id=…>` references — is `wasabi.tooltip.*`. Three routes
  keep it off screen, and a new window route must be a fourth, never an exception:
  - **Windows we synthesize and NullPlayer's hosted windows** — `usableFrame` refuses the frame in both
    the contract and the exemplar paths, so they take the gloss route above.
  - **The skin's About page** — with no usable frame, `makeAboutContainer(frame: nil)` builds a
    frameless container around `skin.about.group`, inset by the gloss rim. There is no exemption for
    the About page: an earlier fix kept the tooltip frame there and was rejected on sight.
  - **Windows the skin or engine declares in such a frame** — `rehostTooltipFramedContainers` drops
    the `<Wasabi:StandardFrame:*>` node and puts its `content=` group straight in the layout, inset by
    the rim. The measured case is the engine's own **Widgets Manager** (`widgets.manager`, `Modal`
    frame, `xml/widgets-manager.xml`); the eleven engine-`one` skins declare no framed windows of their
    own. `widgetsManager.m` reaches its content with a recursive `findObject`, so moving the group
    up a level is invisible to it.

  Both of the last two mark their container `nullplayer_hostchrome`
  (`WinampModernContainerTopology.hostChromeAttribute`). `WinampModernMainView.drawsHostChrome`
  then draws `SkinnedSurfaceChrome.drawGlossFrame` under the scene in the skin palette, claims every
  point for hit testing (the rim is not in the scene, so the pixel test would pass clicks through),
  closes on the shared 40×26 top-right corner target, and drags from the rest of the rim
  (`WinampModernHostChrome.swift`). Reach: the 11 installed engine-`one` cPro skins. Engine `two`
  (`load-two_alpha.xml`) paints `cpro2.genframe.*` and keeps its frame; no non-cPro skin matches.
  `WinampModernTooltipFrameTests`. The headless render dump draws the same rim (B274).
- **Clicking any window raises all of them (2026-09-27)** — the `.wal` port of W273
  (`wmp-skin-guide/reference/windows/placement.md` § *Raising the skin's windows together*). A skin's
  containers and hosted windows are not controllers, so `WindowManager.bringAllWindowsToFront` appends
  the controller's `SkinOwnedWindowsProviding.managedSkinWindows`
  (`WinampModernMainWindowController+SkinOwnedWindows.swift`: auxiliary containers, then materialized
  hosted windows in `WinampModernHostedWindowID` order) in `.wal` as it does WMP's panels in `.wmz`, and the
  raise uses `orderFrontRegardless` in both. Both `.wal` `windowDidBecomeKey`s (the controller's, for
  the player and its containers, and the hosted materializer's) defer the raise one turn. Raising
  everything can bury a glued frame under its client, so `bringAllWindowsToFront` itself calls
  `restackGluedWindows()` in `.wal` — NullPlayer's own windows (EQ, playlist, library, Sonos…) raise
  through it synchronously from their own `windowDidBecomeKey`, and would otherwise leave a frame
  buried. Classic,
  Original and NullPlayer Modern raise the same list as before.
- Window size is per registry entry and then clamped by the selected skin frame's hard resize limits.
  Center-stack sizing is a preference inside those bounds, not a replacement geometry; PeppyMeter
  therefore retains its larger authored height instead of collapsing to the spectrum-family size.
- **A hosted window opens at the player's width, in both directions.** A `.wal` player is whatever
  width the skin drew, and the registry defaults were cut for a 275px classic player, so left alone a
  wide skin opens Cava or the spectrum analyzer as a narrow column beside the player and a narrow one
  (Anaheim and micro are both 240) leaves them jutting out past it. Every hosted window therefore
  opens at the player's width and left edge — the rule the equalizer has followed in every UI mode
  (`WindowManager.winampModernHostedOpeningFrame`, applied by `applyHostedWindowDefaultWidth`). Three
  rules hold it together: it runs on **first materialization only** (a window the user has resized is
  never yanked back), never when a restored frame exists, and the skin frame's own
  `contentMinSize`/`contentMaxSize` clamp the result, so the renderer is never handed a width it
  would bounce back.
- **A UI Size change keeps a player-wide window at the player's width (B245).** `applyDoubleSize`
  scales NullPlayer's own windows by the size ratio, but a player whose `onScale` re-fits it (Nitrous
  monitor mode) does not grow by that ratio, so a playlist opened at its width hung 650 pt past the
  screen at 135%. Under Match Main Window Width (the only way NullPlayer's windows open at the
  player's width), `applyUIScaleLevelChangeIfNeeded` (`.wal` only) notes the windows as wide as the
  player (within one PLEDIT width step) before the change — a window the user sized wider keeps its
  own width — and `fitWinampModernScene` sets them to its new width and re-tiles. A player hidden
  for the change hears its `onScale` only when shown (B244), so the fit waits in
  `windowsAwaitingPlayerShow` and runs from `notifyMainWindowVisibilityChanged` once it has
  re-fitted; a skin load drops it (`forgetSkinWindowPlacement`). The classic playlist's 25 pt
  PLEDIT step is off whenever its palette frame is drawn (`PlaylistWindowController.isWidthStepped`
  is `!SkinnedSurfaceChrome.hidesPaletteTitleBar`): in `.wal` it had rounded an 1800 player width to
  1813, off the screen edge. Its 275 pt minimum stays (`hasFreeMinimumWidth`).

- **The width floor is the narrower of the registry minimum and the player itself.** This is what
  makes the paragraph above true rather than merely intended. A hosted window's floor is not really
  the registry `minimumSize`: that number is written into the synthesized frame as `minimum_w`
  (`WasabiSkinInitializer.instantiateHostedWindowAtRuntime`), and from there it becomes *both*
  `window.contentMinSize` and the renderer's own `resize(to:)` clamp. For the spectrum family that
  number is `SkinElements.SpectrumWindow.minSize` — 275, **the same as their default width** — so
  under any skin narrower than 275 the floor sat at the default and the match to a narrower player
  was arithmetically impossible. It looked like a rule that did nothing rather than a floor that
  blocked it. `WinampModernHostedWindowInstantiation.minimumSize` now caps the width floor at the
  skin's own player width, measured live by the materializer in skin pixels: a skin that draws a
  240px player is proof 240 is legible in that skin. Height floors are untouched, and the classic
  `SkinElements` constants are untouched, so Classic and Original keep their 275.
  **When a geometry rule appears to do nothing, check the clamp before the arithmetic.**

#### Borrowing a window the skin already built (2026-09-04)

Some skins never follow the `content=` contract at all. Itemskin and its siblings (K-jr, MoonLight,
Pure Inspired, and their duplicate archives) draw chrome from their frame scripts and place the
contents themselves, as a **sibling of the frame in the same layout**:

```xml
<Wasabi:StandardFrame:ML x="-8" y="7" w="15" h="3" relatw="1" relath="1"/>
<component x="33" y="55" w="-66" h="-92" relatw="1" relath="1" …/>
```

written identically in `mlibrary.xml`, `pledit-normal.xml` and `dlibrary.xml`. Those two rects are the
only statement of where such a frame's client area goes. So when no frame builds its own content,
synthesis copies one of the skin's own windows — `WasabiSurfaceSynthesizer.FrameExemplar`, applied by
`frameNodes`, which emits the frame with **no `content=`** and our content group beside it. Before
this, all eight NullPlayer-owned windows on those five skins fell back to NullPlayer's own chrome.

Four rules, each learned from a render that came out wrong first:

- **Do not guess the client rect from the frame groupdef's inner group.** That group is the artwork
  *behind* the client, not the client. Itemskin's `.static` names one at `42,48,-75,-132` while the
  chrome's hole is `24,55,-64,-91`; hosting there drew our contents across the chrome's own title
  band. The exemplar is the skin's own answer and the only reliable one.
- **The thinnest border wins, and the controls come off.** These frames are interchangeable in layout
  but not in weight — the playlist/library frame is 33/55 against the visualizer/video frame's 26/40 —
  and the thin one's chrome carries that window's own controls (`cont.clear.avs` holds `VIS_Prev`,
  `VIS_Next`, a Random toggle, `Vis_Menu` and a close bound to `TOGGLE guid:avs`, which would shut the
  skin's visualizer). A hosted caller is therefore never handed the **declared** chrome container,
  only a copy, and in that copy every object carrying an `action` or a `cfgattrib` is hidden
  (`WinampModernScriptRuntime.adoptChromeForHostedWindow`). Border layers and the mover grip carry
  neither and stay.
- **A strip that held only the hidden controls goes, and the window shrinks by it (B159).**
  Itemskin's AVS frame is 26pt on three sides and 40pt on top, and its bitmap is solid black under
  the buttons, so our windows wore a 13pt black bar. `liftHostedClient` (called from
  `adoptChromeForHostedWindow`) acts only when every hidden control is a direct child of the chrome
  layout starting inside the top strip and nothing still drawn starts there. It cuts the copy's top
  pieces to the thickest other side (`tiley="1"`, which draws 1:1 and clips where a plain layer would
  squash the bevel), starts the side pieces there, moves the client up, and takes the same height
  off the hosted layout's `minimum_h`/`default_h`. The client keeps its registry size. **Moving
  the client alone does nothing:** the chrome window is drawn over it, opaque. The shrink has two
  consumers because the chrome can be adopted at either time: the materializer applies
  `hostedChromeLift` to a window it is still building, and `hostedChromeLiftApplied` resizes one
  already on screen (Itemskin adopts at show time). Both call `WasabiSceneRenderer.layoutBoundsDidChange()`
  first; without it the cached protective minimum clamps the canvas back to the old height. Pure
  Inspired's thick bottom is border artwork, not a vacated strip, and is left alone. K-jr, MoonLight
  and Pure Inspired render byte-identical.
- **A full-bleed component states nothing.** MoonLight's video window is `w="0" h="0" relatw="1"
  relath="1"`: the contents fill the window and the chrome overlaps them. Read as a zero-thickness
  border it won "thinnest" and gave Cava a 410x281 frame clipped into a 343x220 window. An exemplar
  needs `w < 0 && h < 0`.
- **The chrome's floor is the window's floor, and it is only knowable at runtime.** Which chrome
  container a frame script instantiates is the script's decision, and a skin need not size the pair
  alike (MoonLight's video chrome is 410x281 around a 330x220 window), so no static rule pairs them.
  `adoptChromeForHostedWindow` records the created container's minimum and the materializer grows the
  window to it before anything measures the canvas. Two earlier attempts to derive it from the markup
  were both wrong and are gone.

**The window carries the border on top of the contents.** Every size in the hosted-window registry is
the size of the *client* — the spectrum's 343x145 is the bars — so a frame drawn around them makes the
window that much bigger (`Frame.floor(under:)`, `WinampModernHostedWindowInstantiation`). Treating them
as window sizes left Itemskin's 33x55 border eating most of a 343x145 window and reading as chrome far
too heavy for what it framed.

**A skin's own windows keep the frames their authors chose — the library too** (removed
2026-10-26). The pass used to re-frame a declared library in the thinner frame, since its rows are
NullPlayer's and a frame drawn for a picture costs rows. Swapping the tag swaps the frame's script,
and in Winampple each frame's script pairs its window with a `cont.clear.*` of its own: re-framed in
`StandardFrame:VID`, the library ran `standardframeVID`, which parked the opaque `cont.clear.vid`
over it and took every click, while its own `cont.clear.ml` never opened. Every skin the re-frame
reached — Itemskin, both K-jr archives, MoonLight, Winampple — had a scripted frame on both sides, so
it was removed rather than guarded.

#### A frame that builds its own client still costs the window (B140, 2026-09-05)

The section above is the *exemplar* branch — skins that lay chrome and content out side by side. The
ordinary branch has the same border and it was free: `Frame.chromeInset` answered `.zero` whenever
there was no exemplar, so the registry's client size was used as the **window** size and the frame ate
it from inside. Reported on HeadAMP, 2026-09-05, as *"thick borders/small interior and it's also
offset within the frame"*: a 343x145 meter drew in 303x75.

**Where such a frame states its client is the `param` on the `<script>` in its groupdef**, not the
markup around it: `<script file="scripts/standardframe.maki" param="25,28,-40,-70,0,0,1,1"/>` is
`x,y,w,h,relatx,relaty,relatw,relath`, applied by `standardframe.maki` to the group named by
`content=`. **51 of the 67 corpus archives write one** (`grep -rhio 'standardframe[^>]*param="[^"]*"'`),
so this is the majority shape, not HeadAMP's quirk. `WasabiSurfaceSynthesizer.clientInsets(of:definitions:)` reads
it, walking `inherit_group` through `inheritanceChain` — a skin that states none keeps exactly
the behaviour it had.

Three rules follow, and the skin itself is never edited: what changes is which frame *we* instantiate
and where *our* group sits inside it.

- **The thinnest flavour wins here too.** Selection used to be "richest first" — status bar, then no
  status bar, then static — and for a NullPlayer-owned window that is backwards: a status frame
  reserves rows for a strip whose text Winamp's own components supply and ours never do. HeadAMP's
  costs 70 rows against its no-status frame's 50, around a 145-row window. Flavours are now ordered by
  what their client rect leaves, and the old order only breaks ties — including the tie every skin
  that states no rect is in.
- **We place the client ourselves, and centre its sides only over a painted background.** The frame
  is handed **no `content=`** (the same emission the exemplar branch uses) and our group sits beside
  it. An author's *side* padding is asymmetric wherever it is padding for contents we do not supply:
  HeadAMP's `25,28,-40,-50` is 25 left against 15 right, and a meter placed there reads as pushed
  right — which is exactly what the reporter said next. So where the frame's groupdef (or one it
  inherits) carries `background=`, both sides move out to the **larger** inset; the smaller would
  draw over artwork the author kept clear, and the cost of the larger is a little of the skin's base texture on the thin side. **Without a
  `background=`, the thin side's padding is desktop**, so the skin's own sides are kept: PionNer_AMP2's
  23 against 19 showed a 4px see-through column (#556).
- **Top and bottom are always the skin's own (#556).** The first version of this rule centred them
  too, and a frame's top is its title band while its bottom is a thin bezel: mirroring one onto the
  other left a band under the client that the frame never paints — 30px of desktop on PionNer_AMP2
  (43 against 13), a 13px strip of base texture on XENERGY1 (23 against 10), and the same on Darjah 1,
  Formamp, both Love is War Mikus, the Hatsune Miku skin and PaddPreview. Keeping the skin's own
  bottom also makes a status flavour pay for its empty strip, so PionNer_AMP2 now takes its no-status
  frame.
- **The window is grown by that border**, through `Frame.floor(under:)`, the same rule the exemplar
  branch already followed.

**A hosted window's geometry is decided in two places, and they are different objects.** Sizing reads
`WinampModernHostedFrameDescriptor`; placement is emitted by
`WasabiSkinInitializer.instantiateHostedWindowAtRuntime`, which **rebuilds** a `Frame` from that
descriptor before calling `frameNodes`. A field added to `Frame` and threaded through the descriptor is
still dropped by that rebuild, and the failure is quiet and half-right: the window came out the correct
size with the client still shoved right, which is a much harder thing to read than either half being
wrong. Assert both paths; `WinampModernB140Tests` does.

**Measuring this needs the real rect, not the ASCII map.** `WINAMP_MODERN_DRAG_MAP` samples on a 3px
grid, which rounded a 15px right border to look like the 25px left one and made a first, wrong fix
read as centred. Print `holder.frame` against `renderer.canvasSize` — and at more than one width, since
the app opens these at the player's, not the layout's.

#### A client area tucks under the border (2026-09-04)

A skin can state its client a pixel inside the hole its own border leaves — Itemskin's visualizer
component is at `x="27"` against a chrome whose hole starts at 26 — and that column is painted by
nothing at all: the border is a second window and is transparent there, and the contents start a pixel
later. It reads as a hairline of desktop down the window's edge. Winamp never shows it because its own
components draw black inside a black border.

So a client area is grown by two skin pixels on every side, in three places that must agree:

| Where | What it covers |
|---|---|
| `WasabiSurfaceSynthesizer.clientBleed`, applied by `frameNodes` | the content group of a window we synthesize |
| `WinampModernMainView.mountedSurfaceBleed` | a mounted video or visualization surface in *any* container, and a library in any but the player's own window |
| `WasabiRenderer.bledHostComponentRect` | the fill behind those boxes, for the case where no view is mounted at all |

The third exists because the second is not enough: a video box is a mounted `NSView` and moved with the
view-layer fix, while the visualizer box in the same skin is painted by `drawHostComponent` and did
not — one window of the two was fixed and the other was not. **Do not gate this on the glued-chrome
pair being recorded.** That pair is learned from one script idiom (`chrome.resize(content.getLeft(),
…)`, see `borrowedWindowOrigin`); Itemskin's video frame uses it and its visualizer frame does not, so
gating on it fixed exactly one of the two. The cost of applying it unconditionally is two skin pixels
of an inline border, which for a picture box is nothing.

**The library in the player's own window is not grown** (#1260, 2026-12-27). The player draws its border
inline, so there is no second window to tuck under, and on CPro_Plasticine, whose frame is 2 to 3 px
wide, the list covered the frame's inner edge and rounded corners (`layoutHostedSubviews`,
`isPlayerView`).

**The library and the playlist stay inside the frame drawn round them** (`WasabiRendererInlineFrame.swift`,
`componentFrame(of:kind:)`). The engine insets the library by 2 px and the playlist by
1 px from a `<grid>` whose art can be wider: 3 px on CPro_Plasticine, so its dark inner line was covered.
`frame(of:)` answers the same box for a holder, so a drag measures what was pressed. In the player's window the box is cut back to the inside of
the nearest visible grid under it, by as many pixels as each side's art has before the fill colour. The
playlist widget's own filled `<rect>` is cut the same way (`plateFrame(of:)`), since it paints the whole
box, search bar included. No reference shows these panes in Winamp; the skin's own frame art is the evidence.

#### A skin change re-asks the route for every window that is open (2026-09-04)

Switching `.wal` skins is not a fresh launch, and the difference was visible: a window that fell back
to NullPlayer's own chrome under skin A is a plain `NSWindow` that nothing in `tearDownSkin` touches,
so it stayed exactly where it was under skin B — wearing the fallback under a skin that hosts it
perfectly well from a cold start. Meanwhile skin A's *hosted* windows are torn down with the skin and
nothing brought them back.

`WinampModernMainWindowController.loadSkin` therefore captures
`WindowManager.openWinampModernHostedWindowIDs()` **before** `tearDownSkin()` — every id open in either
chrome — and calls `rehomeWinampModernHostedWindows(_:)` once the new materializer exists, so
`handlesHostedWindow` answers for the incoming skin. Per id: hosted now → close the standalone through
the classic toggle (which is what stops its rendering and slides the stack back up) and open the
skin-framed one; not hosted now → make sure the fallback is up. Both helpers are gated on
`uiMode.controllerFamily == .winampModern`, and the capture reads the standalone controllers *directly*
rather than through `isCavaVisible` and its siblings, which consult the hosted route first and would
answer for the incoming skin's unopened window.

#### Dragging a hosted window must not re-run the drag (2026-09-04)

`WinampModernMainView.mouseDragged` already puts a drag through `WindowManager.windowWillMove` and sets
the origin itself, and the controller's `windowDidMove` — which serves the skin's own windows — does
nothing but announce the move. The **materializer's** delegate, serving NullPlayer-owned windows, also
re-ran `windowWillMove` + `applySnappedPosition` on every move notification, so each mouse event applied
the drag delta to the whole docked group a *second* time. A skin whose chrome is a second window parked
on ours is in that group: the frame accelerated away from its contents for the length of the drag,
snapped back when it ended, and left the pair a few pixels apart. It now skips that path while
`WindowManager.isWindowDragInProgress`. **When a hosted window behaves differently from one of the
skin's own, compare the two delegates first** — they are different objects and were never the same
shape.

#### A skin's chrome can live in a *second* window

Itemskin is the measured case: `PLEdit`, `Video`, `MLibrary` and `AVS_window` are bare boxes holding
one `<component>` each, and the frame the user sees is a separate `dynamic="1"` container
(`cont.clear.pl`, `cont.clear.vd`, …) that the window's own `Wasabi:StandardFrame:*` script keeps laid
exactly over it. Nothing in the hosting model needs to know — both are ordinary containers, and the
skin's script does the pairing. What it needs from the engine is that a window can be moved to another
window's position and that `onMove()` reaches a script at all; both are in
[scripting.md](scripting.md) → *Writing back the position a window just read* (B69).

**The census reads such a pair as a hollow frame and a duplicate window, and both are by design**
(B446). `windows.tsv` lists two windows at one rect, and the frame window, captured on its own, is a
`HOLES` hit: its centre is where the content shows through. Settle it on screen, not from the census.
`winhelper windows` gives the z-order (the frame must be listed in front of its content),
`capture-region` shows what is drawn, and a drag on the frame's title must move both. YST (Library,
Playlist, EQ Studio), WM_Player and Azenis_2 (every hosted window) all passed that check on
2026-11-25.

#### A NullPlayer-owned hosted window is one of those windows too (B110, 2026-09-03)

Ebonite frames **everything**, including the windows NullPlayer synthesizes — Flow, Cava, PeppyMeter,
the waveform, the analyzer. Two things make that work, and neither was true when the frames first
went in; both were reported as *"the frame came off the contents"*.

- **A hosted window's own delegate is the materializer, not the controller.** `windowDidMove` in
  `WinampModernHostedWindowMaterializer` is the one that fires for these, and only the *controller's*
  `windowDidMove` announces a move to the skin's script — so the frame heard nothing about any of
  them. That is why the defect was exactly "NullPlayer's own windows, and only those". The
  materializer now calls a `windowDidSettle` closure from both `windowDidMove` **and** the reveal in
  `setVisible(true:)` — the reveal because materialize → place → order-in all move the window while
  it is off screen, where AppKit posts no move notification at all.
- **A hosted window is addressable by a script.** Its container is synthesized into the same graph as
  the skin's own, so a script names it the same way, but it is in neither `auxiliaryContainers` nor
  `skinView` — so `moveContainerWindow` fell off the end of its lookup chain and every `resize()`
  aimed at one did nothing. Ebonite's frame answers its own drag with `syncContent()`
  (`comp_layout.resize(frame.getLeft(), frame.getTop(), …)`), so while that lookup failed, dragging
  the *frame* left the contents behind — while dragging the contents worked, because a frame **is** an
  auxiliary container. Any new container-addressed callback needs the same third branch; the
  measured symptom is always one direction of a pair working and the other not.

`WinampModernHostedWindowTests` pins both, and `WINAMP_MODERN_GLUE_TRACE=1` prints every glued pair,
every restack and every `.wal` window move — it is what found both halves of this in one launch.

#### A frame supplies chrome, not a drag surface (B57)

The rule: **a hosted surface passes a press it does not consume to the window drag.** The frame's
title strip is a supplement to that, never a replacement for it.

B55 read "the frame owns the chrome" as "the frame owns the drag" and gave all eight surfaces a
`guard hostedContext == nil else { return }` in `mouseDown`/`mouseDragged`/`mouseUp`. What that
actually left is measurable, and it is small. Standard-frame title strips across the 36 then-installed
skins: **corneramp_redux 15px, Anexa/Bio-Nid/Rika/T800 18px, cPro-Bento and micro 21px, Core-X5 and
S7Reflex 24px, Nullsoft 2000 SP4 Lite 27px, Defix 42px, Big Bento 45px.** A strip is a *fixed* height,
so it is a smaller share of the window the larger the window gets — on Nullsoft 2000 the hosted
projectM window (550×580) was **6%** draggable, against a body that is a handle everywhere in Classic
and Original. Two skins never reach this path at all (Overdrive_2 and Sony_Walkman have no usable
standard frame, so every hosted window falls back to the standalone one, which drags normally).

`WinampModernHostedWindowDrag` implements it on the app's existing prime-then-move idiom: the press is
primed at `mouseDown` (`windowWillPrimeDragging`) and only becomes a drag once the pointer has
travelled 3pt, which is what keeps a click a click and lets the double-clicks these surfaces carry
still fire. Movement goes through `windowWillMove` so snapping and docking are unchanged, and
`mouseUp` answers whether the press moved the window so a caller can drop the click it would
otherwise have performed on release.

Two things follow for any new hosted surface:

- **The surface gets first refusal.** Sliders, rows and buttons claim their presses before the drag
  is primed; what is left is background, and background moves the window. The equalizer is the case
  that proves it — hosted, its `Metrics` spread the preamp, the ten bands and the buttons across the
  frame's width, and only the margins around them are a handle.
- **A body that is entirely a control has no body drag, and that is correct.** `WaveformView`'s
  hosted `waveformRect` is the whole view, so every press there seeks; its handle is the frame strip,
  exactly as it is that view's own title bar when standalone. Do not invent one.

**A surface embedded in the skin's *own* window moves that window** (B60). It has no
`hostedContext`, so it primes the same helper with the window named outright —
`prime(_:window:)`:

- **The embedded library** (`ClassicLibraryBrowserView` with `isEmbeddedInSkin`) primes on whatever press
  falls through every one of its own hit tests — the blank area below the last row, an empty
  Search page — against its own `window`, which is the skin's. Rows, tabs, the scrollbar and the
  alphabet index all claim their presses first.
- **The parked video picture** (`VideoPlayerView` with `isEmbeddedInSkin`) primes against
  `window?.parent`: its own window is the child pinned over the box and must not move, so the drag
  moves the skin's window and the picture follows it as a child. A double-click still toggles
  play/pause and moves nothing.

Measured on cPro-Bento: a drag from the library's blank area and one from the playing picture each
moved the player by exactly the pointer's travel, with the picture still on its box; a drag that
starts on a row moves nothing.

#### A press that only acts on the button up is still a drag handle (B59)

The skin's *own* window has the same problem in a different place, and two rules answer it.

**A layer with no `onleftbuttondown` binding primes a drag instead of refusing one.**
`shouldPrimeWindowDrag` runs where `shouldDragWindow` has said no: the press is primed, and becomes a
drag only once the pointer has travelled 3pt — B57's threshold, so the two gestures feel like one.
Under the threshold the press is still a click and the layer's handler fires normally; over it, the
window moves and the release drops the click it would otherwise have performed.

ClassicPro is the measured case. Its toolbar is
`<layer id="doubleclick" x="0" y="0" w="0" h="27" relatw="1" wantfocus="1"/>` — the full width of the
player, pinned to the top, exactly where a person reaches for a titlebar — and the general rule
refuses it because a script hooks the mouse on it. But the only event it binds is **`onleftbuttonup`**:
it exists to catch a double-click and has nothing to do on the press, so refusing the press protected
nothing while costing four skins their entire title strip (`top24=0%` on a 500x500 player). This is
why the deferral is scoped to layers that do **not** bind the press: one that does still receives it
on the press, unchanged, which is what makes this narrow where B59 rated the general form risky.
`move="0"` and `action=` remain refusals — there the skin has said what it wants.

**A `display="time"` readout primes too** (PR 653). Its click flips elapsed/remaining — the app's own
`timeDisplayMode`, through `WinampModernHost.showsRemainingTime` — so `isInteractive` claims it, and a
claimed object no longer passes its press to the drag handle behind it. The first cut left it at
that, and dragging from the clock stopped moving the window (Electrolium: the track title dragged,
the clock did not). It has nothing to do on the press, so it takes the layer rule above rather
than a rule of its own: under 3pt a click flips the time, over it the window moves and the setting
is untouched. Measured on Electrolium with 2pt steps: a drag of +60,+30 from the clock moved the
window +56,+28 — the step that crossed the threshold is not travelled, the same as the toolbar.
A synthetic drag whose first step is large loses that whole step, which reads like a short drag.

**⌘-drag moves the window from anywhere**, ahead of the menu bar, the divider, the resize border, every
holder and every control. The corpus is why: median draggable share is **72%** across 120 containers,
but **29 of them** have a top-24px strip under 25% draggable — Ujola Cat's player is 24%, meridian's
25%, and every blocker is the skin's own declaration, so no policy change can reach them. The press
returns without being dispatched, so no script sees an event it would otherwise have had. On a playlist
row the drag is primed rather than begun, because a ⌘-click there toggles the row (#1290).

**The corpus drag numbers above are a pre-B59 baseline.** They were measured with
`WINAMP_MODERN_DRAG_PROBE` before the deferral existed, and the probe samples `shouldDragWindow` only
— it models neither the deferred drag nor the ⌘ hatch, so it still reports cPro's toolbar as 0%.
**Re-run it, and teach it both rules, before treating any of these percentages as current** — which is
the first step of any further drag work, not an optional check.

One thing measured and deliberately left alone: on some skins a large share of the face resolves to
**no object at all** (Ujola Cat 64%, meridian 66%) and returns at `guard let object = renderer.object(at:)`
before the drag branch ever runs. Whether that area is inside the shaped window or outside it has not
been checked against the region mask.

Materialized hosted windows join `WindowManager`'s managed-window graph for snapping, docking,
always-on-top, ordering, Compact Mode, state capture, and orphan checks. Unopened route descriptors
never enter that graph and have zero native-window footprint.

#### Container-scoped layout callbacks

One skin, one runtime, several windows: `layoutSwitchRequested`/`layoutResizeRequested` carry the
container's `WasabiObjectID` (derived from the receiver), and the window controller routes each to the
view that owns that container. Without the id, a playlist script resizing itself resized the player.
The controller installs both **before `scripts.start()`** — a skin that resizes from `onScriptLoaded`
does it during `start()`.

#### Resize, and why a skin needs it

Wasabi resizes synchronously and notifies as it goes, and skins carry real state in `onResize` — often
state that is assigned **nowhere else**. Three rules, each earned:

- **Seed it once after `scripts.start()`** (`view.scriptsDidStart()`), after `onScriptLoaded` and XUI
  params but before the first `updatePlaybackState()`. ClassicPro's `beat.m` sets `showBeat`/`showPromo`
  only in `onResize`, so without a seeding pass the first `onPlay` hid its display permanently.
- **Fire it whenever a script's own mutation moves something,** not only on a canvas change. The
  runtime flags geometry-affecting mutations (`setXmlParam` on a geometry/visibility key, `resize`,
  `show`/`hide`, splitter `setPosition`, `init`) and calls `geometryDidSettle` once as the outermost
  event unwinds — a handler that moves five things produces one round of `onResize`, and a timer that
  only advances an animation frame produces none. **A timer that writes geometry settles on every
  tick**, though: cPro's beat meter (`beatvisB.left`/`.right`) writes its bars' `w` about 87 times
  a second while music plays. That stays cheap only because a write invalidates its own container's
  layout and nothing else (`sceneGeneration(under:)`), and the next walk copies every subtree the write
  did not touch (`WasabiWalkSnapshot`). Before B488 the layout was keyed on the graph-wide counter, so
  each settle's `resolvedGeometryRequested` lookup (B300's `fitLabels` reads the strip's width) re-solved
  every window of the skin, and cPro Bento held ~150% CPU. A settle callback still pays one memoized
  layout per tick on such a skin: measure how often it fires before adding work to it.
  cPro's "close side view" button collapses the pane and relies on `area_right.onResize` to swap in its **open** button, which ships `visible="0"`; without
  the settle, closing the playlist hid the only control that could reopen it.
- **Fire it when the window itself is resized, in the same turn** (B160). `windowDidResize` — the
  controller's for the skin's own windows, the materializer's for hosted ones — hands the proposed
  canvas to `WinampModernMainView.hostWindowDidResize(toCanvas:live:fitWindow:)`. The view resizes
  the renderer, has the delegate put the window on the size that came back (`fitWindow`, each host
  under its own re-entrancy guard), and then does what `applyCanvasResize` does for a script's
  resize: drop the rect caches and run the diffing dispatch. Only when the canvas actually changed,
  so a UI Size change still dispatches nothing. The two entry points share that tail
  (`canvasDidChange()`) and are deliberately not one function: `applyCanvasResize` drives the
  window through `canvasSizeDidChange`, which re-derives every window's layout limits, and that is
  not per-drag-step work. Until then a window the user stretched told its scene nothing;
  `onResize` arrived only when some script's own geometry write set off `geometryDidSettle`, and a
  skin with no such write waiting never heard it. Itemskin is that skin: its frame is a second
  window whose 10 ms timer sizes it back onto its contents, and whose `onResize` is what sizes the
  contents to it, so with the event late the timer undid every step of the drag. It worked only
  while a *second* framed window was open, because that window's timer settled geometry and
  delivered the first one's overdue event — reported as "the playlist cannot be resized unless
  PeppyMeter is open".
- **A size the app put the window on is not a new canvas.** The canvas is in skin pixels and the
  window in whole points, so at most UI Sizes the window's size does not divide back to the canvas
  that produced it: 396 px is 455 pt at 115%, and 455 pt is 395.65 px. `hostWindowDidResize`
  therefore leaves the canvas alone when the window already shows it (`contentLayoutRect.size ==
  scaledCanvasSize`), which covers every echo at once — a script's `resize()`, a UI Size change,
  the delegate's own correction. Read back, each of those left a fractional canvas, and a frame
  script that copies `getWidth()` from one window to the other lost a pixel per round trip:
  Ebonite's framed windows shrank by themselves after a drag and settled a point apart from their
  frames, and Pure Inspired's framed playlist came back from a walk through UI Size at 181 wide
  instead of 395. A hosted window's `contentMinSize`/`contentMaxSize` are rounded to whole points
  for the same reason: fractional, the floor sat above the size the window was corrected to.
  `WinampModernB160Tests` and `WinampModernHostedWindowTests` walk every UI Size.
- **A drag on the skin's own `resize=` handle is a user resize.** `inLiveResize` is true only for
  AppKit's edge band. `WinampModernMainView.resizeWindow(edges:)` sets the frame itself, so it
  dispatches `onUserResize` itself, straight after the frame — which puts it behind the `onResize`
  the frame change dispatched. The delegates only ever pass `inLiveResize`: a press that is merely
  *down* on a handle must not turn a script's own `resize()` into a user resize (B110).
  Ebonite's standard frame answers only that event: dragged by its border, the frame used to
  stretch and leave its contents behind at the old size. A hosted window resized by AppKit's band
  hears `onUserResize` too, as the skin's own windows always did; before B160 the materializer
  dispatched neither event.
- **Hidden objects are still laid out.** `layoutNodes()` resolves the whole active layout including
  invisible subtrees, and backs both `resizeTargets` and `resolvedGeometry`; drawing and hit testing
  keep using `sceneNodes()`. A hidden pane with no geometry can never hear that it is wide again — a
  one-way door.

- **An object that leaves the layout resized to nothing, and hears that once.** Hidden subtrees are
  laid out (above), but a *negative* box is dropped along with everything under it, so a pane
  collapsed to zero takes its children out of `resizeTargets` entirely. `dispatchResize` therefore
  compares against the previous target set and dispatches `onResize(x, y, 0, 0)` to whatever has gone,
  which is what Wasabi does — it resizes a window to nothing rather than forgetting about it. Big
  Bento gives the SUI tab area its width back from `player.component.playlist.onResize`; closing the
  side playlist collapses that group's grandparent to 0 wide, so before this the tab area kept a 335px
  hole on every tab (BB30).

Each target hears its **own** parent-relative `(x, y, w, h)`, and only if its own box actually moved.
A UI Size change dispatches nothing: it moves the drawing boundary, not the skin's canvas.

#### A `<layout>` is a window, in four places

Winamp treats a container's layout as the window itself, and a skin says it either way. Each of these
was a separate defect on Big Bento's search popup (BB31), and they only make sense together:

| A script does | Answered by |
|---|---|
| `layout.show()` / `hide()` | its **container's** window (`requestWindow` walks up) |
| `layout.setXmlParam("x"/"y"/"w"/"h")` | the window's frame — `resize()` already did this, one-at-a-time writes now do too |
| `layout.getLeft()` / `getTop()` | the desktop position it was given, not 0 (a layout resolves at its own canvas origin, and skins read these straight back into `resize(getLeft(), getTop(), …)`) |
| `layout.isVisible()` | the **window**, not the graph attribute — the host can close a window (an `autoclose` popup) without the attribute moving |

`autoclose="1"` on a container is a transient popup: it ships no titlebar, no close button and no menu
entry, because being dismissed *is* how it closes. Dismiss it on the next **click elsewhere**, not on
`windowDidResignKey` — an `ontop noactivation` window's key state flickers as it is ordered in, and
closing on resign shuts the popup in the same turn that opened it.

`ontop="1"` on the layout shown puts a skin window one level above Always On Top's, set each time it is
shown (`applyLevel(to:)`). ClassicPro's search results otherwise opened behind an Always On Top player,
and fell behind any player at the next click on it (#1265). A notifier keeps its own floating level.

#### The two host-drawn controls: `<edit>` and `<list>`

Winamp fills both with native child windows, so the skin draws the box and nothing else — the content
is the host's, exactly as the playlist panel is.

- **`<edit>`**: the view owns the focused one (click, or the skin's `setFocus()`), types into it, and
  sends `onEnter` / `onAbort` / `onEditUpdate`. Printable keys are **consumed**, or a letter typed
  into a search box also fires a skin accelerator. An edit that declares no `color=` draws in
  `wasabi.list.text`, not white — Winamp's edit text is the list colour, which the skins say in their
  own comments. Its box is **opaque `wasabi.list.background`** (`contentBackground`), the native
  window's plate — the stock colour template says "lists/trees item background (also bg for edit)".
  Clock V2.76's comment field, left blank in its box art, drew as nothing and could not be found to
  click; BOOM's white `150` readouts, Circlo/Moonkore's and RODE's URL bars were invisible the same
  way (2026-10-26). A `Wasabi:EditBox`, or an edit inside one, is skipped — the form widget paints
  its own `wasabi.edit.background` plate and border (B113).
- **`<list>`**: rows live on the object (`WasabiGuiList`) so the renderer draws what the script just
  wrote. `deleteAllItems` / `addItem` / `getNumItems` / `getItemLabel(item, column)` /
  `getFirstItemSelected` / `getNextItemSelected(after)` / `scrollToItem`, plus wheel scrolling, click
  to select and `onDoubleClick(item)` — one argument, the row. Until a script writes rows, the list
  shows its markup `items=`, `;`-separated and trimmed like a drop-down's; `deleteAllItems` clears
  them. Aria of the Soul's Skin Info tabs are three such lists with no script and drew empty
  (2026-10-26); Vortex and WinampAzenis2 declare them too.
- **`<tree>`**: the runtime keeps the `TreeItem` model and writes its visible rows, indented, onto the
  object, so the same list renderer paints it and a click selects or folds a row (`clickTreeRow`).
  `getByLabel(item, label)` searches depth-first under `item`, or the whole tree from null.
**The accessor set is complete against the corpus (re-measured 2026-08-29).** Every list accessor any
installed skin calls is implemented: `getItemLabel` (7 program symbols) and `setSubItem` (2) across
Big Bento Modern, its Windows 10 edition and Defix Hi-END 200 — which is the whole of [M12]'s "9
symbols". `getItemFocused` and `getAttributeName` are **not** implemented and have **zero** hits in
the 36-skin corpus, so their absence is not a gap; they were carried in the backlog as BB11 until the
re-measurement showed the demand was entirely in the half already built. Only add them behind a real
call site — re-run `rg -a -i -o 'getItemLabel|getItemFocused|setSubItem|getAttributeName' "$corpus"`
before believing any list method is missing.

- **Row height is the em plus 3px of leading, floored** — *not* the `fontsize` cell, which is a GDI
  height with a smaller em inside it. A skin sizes its window from its own expectation of this
  number, so getting it wrong crops the last row of every result.

#### How large NullPlayer draws its own text: Text Size

The embedded playlist and the embedded Media Library are the **host's** surfaces. A
`<windowholder hold="guid:{45F3F7C1-…}">` is filled by the player, so there is no `fontsize` on it to
read, and in Winamp the playlist font is a *Winamp preference* rather than something the skin states.
The size has to be decided by us, and `WinampModernTextScale` is where.

**One control drives both surfaces**, so they cannot drift apart — `UI → Winamp Modern → Text Size`,
stored **per skin** (`WinampModernSkinState`, section `@nullplayer.text`, key `size`, raw percent with
`0` meaning Auto). The library keeps every internal proportion it has: the setting moves the single
`contentScale` that `itemHeight`, the column header height, `bitmapTextScale` and `contentFont` are
all derived from.

```
auto cell (px) = clamp(declaredHeight / 48, 11, 18)
explicit cell  = 11 * percent / 100      // 90…200%, and an explicit choice is NOT capped at 18 (or floored at 11)
content scale  = cell / 11               // what the library multiplies its own scale by
```

**Auto is keyed on the size the layout declares, and the first attempt keyed it on fonts.** That earlier rule
(`b2980d3a`) took the median `fontsize` declared near the holder, and it cannot separate the two skins
it has to: Big Bento Modern's playlist pane declares 22 and wants the large rows, Defix Hi-END 200's
declares 19/20 and does not. Window size separates them cleanly.

| Skin | Window | Auto cell | |
|---|---|---|---|
| Big Bento Modern (all four) | 1536×878 | 878/48 → **18px** (the cap) | large rows, as intended |
| Defix Hi-END 200 `pledit` | 406×355 | 355/48 → clamps to **11px** | the Wasabi default |
| Defix `SUI` (library) | 800×600 | 600/48 → **12.5px** | mild, coherent with its window |

Two details that are load-bearing:

- **It reads the layout, not the holder's frame.** Big Bento's side playlist pane swings between
  202 and 819px as the user collapses or enlarges it; the row size must not move with it. Reading
  the layout also gives each window of a separate-window skin its own correct number.
- **It reads the height the layout *declares*, never the height the window has now**
  (`WasabiSceneRenderer.textScaleReferenceHeight`). Until 2026-09-30 it read the live `canvasSize`,
  so stretching a window resized its playlist rows on every step of the drag, and the library
  beside it caught up on the next scale push. No other UI mode resizes text with the window, and
  the user has the Text Size menu for it. The declared heights are read once, in the renderer's
  `init`: a script's `resize()` writes `h` on the layout, so the attribute as it stands later is
  the window's current height again. What still moves the number is a **layout switch** (`shade`
  declares its own height) — `activateLayout` re-pushes the library's scale, with the UI Size
  observer, the Text Size menu and surface creation; a resize does not. Measured over the corpus
  sweep: every `PLAYLIST holder` line is unchanged, so no skin's opening text size moved.

The divisor 48 keeps anything under a 528px-tall window at the 11px default. The 18px cap belongs to
`auto` alone, which is guessing: judged on screen, a host-drawn *list* has to stay quieter than the
labels around it. A user who picks 200% is not guessing, so their choice beats the cap.

The `<text>`/`<edit>`/`<list>` paths above are untouched by all of this — they read a size the skin
really did declare for its own object.

#### Colours and hosted AppKit content

`WinampModernThemeCoordinator` owns the one `WasabiColorThemeCatalog` per loaded skin; renderers and
views subscribe by identity token and drop their themed bitmaps on a switch. `WasabiPalette` gives
NullPlayer-drawn content (playlist rows, EQ sliders) colours from the skin's own resources, resolved
through the renderer's *own* resolver so gamma matches.

**The surfaces we draw are palette-themed, never classic-skinned.** `WinampModernSurfaceStyle` widens
a `WasabiPalette` into a whole chrome for the AppKit views NullPlayer supplies — the embedded library
(`ClassicLibraryBrowserView` in embedded mode) and the playlist / EQ / library **fallback windows**. Before
Phase 16 all of those painted with `SkinRenderer` sprites, the 5×6 bitmap font, and
`skin.playlistColors` from whatever `.wsz` was selected: a foreign UI coloured by a skin the user is
not looking at.

- **Every palette role is normalised to `deviceRGB` in `WasabiPalette.init`, and no colour path here
  may vend `.white`/`.black`.** Those AppKit singletons are *greyscale* colours, and
  `redComponent`/`greenComponent`/`blueComponent` on a non-RGB colour raises an
  `NSException` — from inside `drawRect`, which means the process aborts with no Swift error to
  catch. Consumers read the channels directly (the library's star rating dims `accentTextColor`,
  `WinampModernSurfaceStyle` blends roles), so the conversion happens once at the palette instead of
  at ~7 call sites. `WasabiRenderer.unparseableColor` is the RGB white a malformed or missing colour
  resource resolves to; that path is exactly how the ART-button crash reached a greyscale colour.
- Chrome roles (`barBackground`, `border`, `divider`, `dimText`, `pressedFill`) are **blends of the
  roles the skin declared**, never fixed greys — real skins declare three of the seven, and the blend
  is what makes the chrome move the right way on a light skin as well as a dark one.
- `font(scale:)` is the **proportional** system font at the classic glyph's cap height
  (`classicCapHeight`, 5px of the 6px cell, times `scale`). `text.count * charWidth * scale`
  (`measuredWidth`) is now a *reservation*, like a Wasabi `forcefixed`: `drawText` draws inside it
  and shrinks the run only if it would overrun. Anything placed by a label's width — a centred tab
  or title, a right-aligned `F5`, the next label in a chain (`Source:` → name → `+ADD`), a cursor —
  measures the drawn run through `ClassicLibraryTab.textWidth` / `SkinnedSurfaceStyle.drawnWidth`,
  which answer the classic `count * charWidth * scale` when there is no style, so Classic is
  untouched. It used to be a monospaced face solved to fill the 5px advance exactly, which drew
  every hosted label a third taller than the bitmap glyph and about twice the skin's own text
  (2026-10-12). `drawText` counter-flips about the cell.
- Embedded surfaces redraw their chrome at the **same metrics** as the classic version — same
  title-bar height, same 12px borders, same button boxes the hit tests already own — so only pixels
  change, never geometry. Standalone fallback windows keep those metrics only until the palette
  loads; after that `SkinnedSurfaceChrome.hidesPaletteTitleBar` gives them the titleless 6pt gloss
  rim (`glossBorder`), and layout, drawing and hit testing all read the same metrics.
- Reaching it: embedded surfaces are pushed a style through the existing
  `WinampModernLibrarySurface.applyPalette` seam; fallback windows read
  `WindowManager.winampModernSurfaceStyle`, which is **nil in every other mode** (and nil until a
  skin loads), so classic mode runs the untouched classic path. A theme switch posts
  `.winampModernThemeDidChange`; the style is re-derived per draw, so a repaint is the whole job.
- **Loading a skin posts it too, and that is not optional (B98).** A fallback window holds no
  reference to the skin controller, so the notification is the *only* thing that can tell it the
  palette moved — and a **skin change** moves the palette exactly as a theme switch does. Posted from
  the end of `WinampModernMainWindowController.loadSkin(at:)`, on the failure path as well: a
  placeholder has no palette, so those windows must fall back to their classic drawing rather than
  keep painting a skin that is gone. Until B98 it was posted by `themeDidChange` and nothing else, so
  switching skins reskinned everything the renderer draws and nothing NullPlayer draws; the Media
  Library, the playlist and the equalizer kept the outgoing skin's chrome until the user closed and
  reopened them, which rebuilt the view. **`ClassicLibraryBrowserView` also caches its resolved style** (it
  asks for one per string, ~77 times a frame) and drops that cache on this notification only, so for
  the library it is a cache invalidation and not merely a repaint. Tests: `WinampModernB98Tests`.

Hosted AppKit surfaces (`WinampModernLibrarySurface`) are **reconciled from `layout()`, never from
`draw`** — creating and adding a subview inside a draw cycle is a re-entrant hierarchy mutation. A
script mutating the graph or switching layout sets `needsLayout`, because a script can create or
reveal a holder. `WinampModernMainView.activateLayout` sets it itself: AppKit runs `layout()` on its
own only when the frame size changed, and AmpTunes_III's four tab layouts share one size, so a switch
mounted nothing and every tab's content area stayed black (2026-11-10).

**Hosted surfaces must clip to their holder frame** (`layer.masksToBounds = true`). Without this,
NSView's default non-clipping layer lets the browser's tab headers ("+ADD", "History", etc.) bleed
through the titlebar on skins like cPro-Bento. The clip is applied once at construction in
`EmbeddedLibraryBrowserSurface`, which `WinampModernLibrarySurfaceView` subclasses.

**Unmounting is not teardown, and confusing the two is a bug the user sees.** The component bridge
owns **one surface of each kind per skin** and re-serves that same instance whenever a holder for it
reappears — that is what lets a browser survive a layout switch with its servers, tabs and history
intact. So a holder leaving the scene is answered with `unmountFromHolder()` (leave the view
hierarchy, stay reusable), and `prepareForUITeardown()` is reserved for the scene's own teardown and
the bridge's `release*Surface()`, where it is **terminal**: it latches `isTornDown`.

Routing holder removal to the terminal path is B24: the second visit to a tab re-added an
already-torn-down surface, and the third hit the latch, returned early, and never removed the view —
cPro-Bento's library browser then sat on top of every other tab (Media Library → Playlist → Media
Library → Playlist). The video surface never had the defect because B20 had already made *its*
teardown non-terminal; the visualization surface did, and is now unmounted by stopping its engine and
keeping it, with `resumeRendering()` starting it again on the way back in.

The video surface later needed the two paths kept apart for a different reason (B63): its teardown
hands the picture back to NullPlayer's own window, and doing that on a *tab switch* pops that window
out over the skin. Unmounting now unparks and stays hidden, and a returning holder re-parks the
picture — [components/video.md](components/video.md) → *A holder leaving is a tab switch*.

#### Repaint routes are per-window, and scripts are not

`didChange`, `repaintRequested` and `objectRepaintRequested` are **single-owner** callbacks on the
script runtime, and the main window owns them — correctly, since the theme, action, mouse and EQ
callbacks beside them do admit only one owner.

Repainting does not. A MAKI `Timer` belongs to the **runtime**, so `onTimer` fires for a script in any
container; the script mutates its own objects; and if that container is an auxiliary window, nothing
used to tell it to redraw. Two Defix symptoms that looked unrelated were this one gap: its playlist box
writes `Items:`/`Time:` from `onTimer`, and its speaker cones step `SpeakerVis` the same way. Both
updated the graph and neither ever reached a screen.

Auxiliary views therefore register a **container-scoped repaint sink**:

```swift
scripts.addAuxiliaryChangeSink(owner: self) { change in … }   // and remove it on teardown
```

The scoping is the view's job, and it matters: a warped layer on the main window fires the
object-scoped path 30 times a second, and every other window must ignore it. `WinampModernMainView`
walks the retained graph's parent chain to decide whether it owns the object — which also keeps
"not laid out in my scene yet" (repaint) distinct from "belongs to another window" (do not).

**When adding a window**: if it renders the shared graph but does not drive it, it needs this sink.
A window with no repaint route shows its first frame and then silently freezes.

### Teardown order

Synchronous and idempotent — every async producer must stop before its resources are released:

1. `WinampModernMainView.teardown()` — interaction state, then scripts + renderer
2. `WinampModernScriptRuntime.teardown()` — graph/popup callbacks, timers, interpreter, vis consumer
3. `WasabiSceneRenderer.teardown()` — decoded resource caches
4. `WinampModernLoadedSkin.teardown()` — retained graph + VFS-owned state

Auxiliary container views tear down **before** the main view; the graph goes last. Hosted surfaces
(the embedded library) are told `prepareForUITeardown()` before step 1 removes their view, and the
component bridge releases its own reference behind them — which is also what destroys a surface the
scene had merely *unmounted*, since the scene no longer holds one of those at all.
`WinampModernMainWindowController.prepareForUITeardown()` drives this before a mode controller is
released.

## `<componentbucket wndtype>` and `<CustomObject>` — the widget mechanism

Two tags that look inert and are not. Together they are how ClassicPro's widgets — and any skin's
pluggable panes — reach the screen.

### A component bucket **collects** groupdefs

`<componentbucket wndtype="X">` is not markup that draws. It is a collection point: the parser
instantiates **every groupdef declaring `windowtype="X"`** as one of its children, and a script then
walks them with `getNumChildren`/`enumChildren`.

```xml
<componentbucket id="widget.loader" x="0" y="0" h="20" w="20"
                 wndtype="centro.widgets.main" visible="0"/>

<groupdef id="centro.widgets.nowplaying.dummy.main" name="Now Playing"
          userdata="centro.widgets.nowplaying;0" windowtype="centro.widgets.main">
```

Unimplemented, every bucket answers **0 children**, and everything downstream reads as "no widgets are
installed" rather than as a missing capability — the Widgets Manager lists nothing however far the
rest of the chain gets.

Buckets are filled **before scripts are bound**, so a groupdef a bucket brings in has its own
`<script>` collected into the same batch as the rest of the skin and comes up at load. A bucket
naming a type nothing declares stays empty, which is correct and common: ClassicPro's drawer bucket is
`wndtype="centro.widgets.drawer"` and the engine ships no widget for that place.

Note this is a *different* `<componentbucket>` role from Winamp's **thinger** — the scrolling strip of
installed-component icons the same tag draws when a skin uses it that way (B34). Both live on the tag;
`wndtype` is what selects this one, and a bucket that has it draws no icons and takes no press of its
own (`WasabiSceneRenderer.isComponentBucket`).

Buckets are filled in **every** subtree, those a script builds after load included: Winamp Modern's
frame script makes its whole config drawer.

### A config menu: a bucket, a `<GroupXFade>` and `configtarget.maki` (#1345)

Bento's and Big Bento's *Skin Settings*, and the *Options* tab of the Winamp Modern family (16 corpus
skins), are one mechanism. The bucket's members are the menu, and the page shows in the target:

```xml
<GroupXFade id="skin.config.target" speed="0.5" …/>
<componentbucket id="my.bucket" vertical="1" wndtype="skin.config" …/>
<togglebutton id="btn" action="switchto;optionsgroup.menus" action_target="skin.config.target"/>
```

The skin's own `configtarget.maki` does the work. The host owes it four things:

- **The members stand in a strip** (`WasabiGroupBucket.layOut`), at the pitch of the **first** member,
  whatever the others declare. Big Bento's are 14 then 18 tall, and seven fit its 100px bucket only at
  14, which is what a Winamp screenshot shows. The bucket clips them.
- **A press reaches the `action_target` as its `onAction`**, with the `action=` string whole
  (`deliverActionToTarget`), from the mouse and from a script's `leftClick()` alike.
- **`setXmlParam("groupid", …)` on a `<GroupXFade>` swaps its page**, by the custom object's path below.
  The old page goes at once and the new one fades in over `speed=` seconds; then the page (not
  the target) hears `onTargetReached`. `colorthemes.maki` shows its (`visible="0"`) theme list only from that event.
- **`ComponentBucket.onStartup`**, sent once the scripts around the bucket are up. The script presses
  the entry last open (`settings_last_pos`) from it; without it the pane opens empty. A `Layout` has
  the event too (B495): scripts look up the song ticker and the equalizer button from it. A window
  position written during either is not taken, since the host places a skin's windows.

`CB_NEXTPAGE`/`CB_PREVPAGE` arrows beside such a bucket turn it (`WasabiGroupBucket.beside`). They
cannot be matched by `cbtarget`: Winamp Modern writes `cbtarget="bucket"` for `id="my.bucket"`.

### A custom object's content is named by an attribute

`<CustomObject>` is a holder that is **empty until a script names a groupdef for it**, and it swaps
that content whenever the name changes. Unlike `<group id="x">`, which instantiates `x` once at parse
time, the choice is deferred and repeatable:

```xml
<CustomObject id="widget.holder" fitparent="1"/>
```
```maki
widgetHolder.setXmlParam("groupid", ids);   // the pane *is* that widget now
```

That one line is the whole of "clicking a widget tab shows the widget". No skin in the corpus declares
`groupid` in markup, so the runtime write is the only path.

Two rules the measured case pinned:

- **The old content is discarded, not hidden.** A custom object holds one thing at a time, and leaving
  the previous widget in the tree keeps its scripts and timers running behind the one on screen.
- **The instantiated child must *fill* the holder.** `instantiateGroup` builds a bare
  `<group id="…">`, which declares no geometry and so resolves to **0×0**: measured,
  `centro.widgets.nowplaying` laid out at `(8, 132, 0, 0)` inside a 280×176 holder, drawing nothing
  at all while its script ran perfectly. `System.newGroup`'s path deliberately keeps the bare node —
  there the script places the group itself with `init(parent)` — so the fill belongs to this path
  only.

## Mode integration

`PlayerUIMode` has four cases across three controller families
(`PlayerUIControllerFamily`): `classic`, `nullPlayerModern` (Modern + Metal), and `winampModern`.

> **Gotcha:** `WindowManager.isModernUIEnabled` means `controllerFamily == .nullPlayerModern`
> **only**. It is a documented shim, and it is `false` in Winamp Modern mode — the ~15 geometry call
> sites behind it deliberately route Winamp Modern down the classic path. Do not "fix" it to include
> the new family.

**UI Size** works in this mode through the shared `UIScaleLevel`: the scene stays on the skin's own
pixel grid and `WinampModernMainView` applies the scale once at the drawing boundary and undoes it
once at the input boundary, so no graph object, renderer path, or script ever sees it.
`applyDoubleSize` takes this mode's window size from the skin's layout rather than
`Skin.mainWindowSize`, and leaves `minSize` alone so a resizable `.wal` stays resizable.

Winamp Modern uses the **classic 10-band EQ** (`usesModernEQLayout == false`) and has no
`modernSkinFamily`. Since Phase 13 the playlist, EQ, and library are **skin-owned surfaces** routed by
`WinampModernSurfaceCoordinator`; the classic controllers are the explicit last resort, not the
default. Mode switching is live, and `AudioEngine` is owned by `WindowManager`, so playback survives a
switch untouched.

A frame restored from saved state is clamped to the active layout's `minimum_*`/`maximum_*` with the
saved top-left preserved (`MainWindowProviding.clampRestoredFrame`, a no-op for the fixed-size
families). Restoring verbatim is what brought a 500×500 cPro-Bento window back as 376×182.

Persistence writes `false` to the legacy `modernUIEnabled` bool so older clients degrade to classic
rather than reading a corrupt value.
