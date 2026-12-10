# AIMP skin family — backlog

The only backlog for the AIMP skin family. Read `skills/aimp-skin-guide/SKILL.md` before picking
anything up; the family pattern is `skills/skin-subsystem-blueprint`.

- **Done** rows are numbered `A<n>` in the order they landed and moved, verbatim, to
  [`docs/aimp/backlog-archive.md`](../docs/aimp/backlog-archive.md); the next free number is
  A49 (the archive keeps the count).
- **Next** is ranked by how many corpus skins a row reaches, measured by the census
  (`reference/harness.md`); a row moves to the archive, numbered, in the change that closes it.

## Open for the maintainer (review round 4)

Behaviour the round-4 rework gave up or changed, listed for the maintainer to accept or reject; none
is decided here.

1. **The skin's library controls with no stand-in** (blocker 1). The library lists are NullPlayer's
   browser, which has its own tabs, search and row menus. These skin controls are left inert:
   - `pmMLGroupingPresets` (AIMP's grouping presets) and `pmMLDelete` (remove from library), and the
     tree's and table's own right-click menus (`pmMLGroupingTree`, `pmMLTable`): a key naming one
     is dimmed, shows the "Not available in NullPlayer" tooltip, and opens nothing;
   - a skin search box bound to `MLTable` or `MLGroupingTree`: drawn empty, takes no click;
   - read-outs of `MLTable` `Count`/`Duration`/`Size` and of `GroupingPresets`: read nothing, so
     a library window's status line shows `0 / 0:00:00 / 0.00 MB` and its grouping caption is
     empty (every gate skin's `MusicLibraryFrame`). The browser shows its own counts; hiding the
     skin's, or feeding them from the browser's current list, is the maintainer's call;
   - skin keys drawn over a list (Chroma's add/remove/sort buttons on its table) sit under the
     opaque browser and cannot be reached; a glass layer over the list (Alchemy) blurs only the
     fill.
2. **The library browser's tab is not kept across launches in AIMP mode.**
   `WindowManager.plexBrowserBrowseMode` reads `.wal`'s embedded surface only; the routing series
   skipped S3 (`embeddedLibrary` on `SkinSurfaceRouter`), which would let AIMP's host answer too.
3. **Behaviour changes in the skin playlist's menus** (follow-up 11): `pmSorting` now opens the
   builder's Misc section (Sort ▸, File Info, EQ profile, row fields) instead of AIMP's flat sort
   list (which had By Duration and Shuffle); `pmAdd` uses the builder's URL / folder / files prompts.
4. **The deck growing carries NullPlayer's windows too:** `carryWindowsDockedBelow` moves every snap
   target docked under the deck (NullPlayer's playlist or EQ under it), where AIMP's own
   `followBottomEdge` moved only the skin's forms.
5. **A script's speed snaps to 1× near it** (item 6, one value command): the host's 1× detent
   (±3%) now applies to `prvSpeed`/`prvTempo` set by a script too, as it did to the knob and to
   `prvPitch` scripts. A script's EQ and preamp writes are clamped to ±12 dB at 0–1, as the engine
   clamped them already.
6. **AIMP 3.0 and AIMP 2: read directly** (item 6, decided 2026-11-25). Their forms were built by
   translating `main.ini` into generated AIMP 4 XML, the design the 691 review flagged. They are now
   read straight into `AIMPSkinItem`/`AIMPSkinControl`: AIMP 3.0's `main.ini` and layout documents
   (`AIMPSkinAIMP3`, kinds 1 and 2) and AIMP 2's `ACSP` (`AIMPSkinAIMP2`, through the same `Shape`
   and `Build`). Weight: 356 of the 742 catalogue skins that loaded, and 10 of the 13 tier-A
   matches, are AIMP 3.0.
7. **The skin playlist follows the playing track by the shared rule** (upstream #718,
   `PlayingRowPlacement`): the least scroll that shows the row, or the row centred under shuffle,
   as Classic, Original, `.wal` and `.wmz` do; a skin just loaded follows it too. It used to put the
   playing row two rows from the top on every track change. Not checked against AIMP itself.

## Corpus survey (2026-11-02)

A locally collected copy of the aimp.ru PC-skins catalog (819 records; the downloader is kept outside the repository): 740 new skins
beside the 46 installed, plus 46 duplicates, 67 non-skin records, 3 RAR, 3 failed downloads.
By format: 175 `.acs4`, 169 `.acs3`, 168 AIMP 3.0 `.acs3` (`ACS3 02`), 67 `.acs5`, **166 `ACSP`**.

Load + script census of the 579 AIMP 3–5 skins (probe, no render): **508 load (88%)**, scripts
**3,044 of 3,250 run (93.7%)**. Ranked gaps:

1. ~~**`ACSP` (166, 21% of the catalog): AIMP 2's package.**~~ Done (A17): 165 of 166 render.
2. ~~**`.acs3` keys (50)**~~: done (A15).
3. ~~**Image budget (10 `.acs5`)**~~: 9 done (A16). Left: Reloop RP-7000 GLD 4K,
   whose tone-arm strip alone is 493 Mpx (299,625 × 1,646, frames side by side); it would need
   frames decoded one at a time.
4. ~~**`.acs4` without a zlib stream after the preview (7)**, **`.acs5` entry counts read as garbage
   (4)**~~: done (A15): the metadata length, and UTF-16LE strings.
5. ~~**Scripts (206 failures at the census)**~~: all run (A14; docking verbs with A13). Were: `try` statements 19,
   `StrToInt64` 18, `TASEBindings.Create` 17, `IsLoaded` 17, `Copy` 11, `ColorToARGB` 10, `Now` 8,
   `Self` 6, `ExecuteAction(ActionOnHold)` 6, `PLDock.Parent` 6.

Not yet measured: renders of the crawled corpus (sizes run to 600 MB a skin).

Re-census after A13–A19 (2026-11-03, all 745 crawled skins incl. AIMP 2): **742 load**, scripts
**3,489 of 3,489 run**. Left: Reloop RP-7000 GLD 4K (one 493-Mpx strip), JD_Vifaru (an 85,536-px
slider frame, AM0006), Dark Lagoon (ACSP version byte 0x20).

## Next

1. **Actions with no NullPlayer equivalent:** record (`acPlayerRadioCapture`, 28 skins), A–B repeat
   (8), tag editor, converter, the TrueBass/reverb/echo/chorus/flanger/enhancer knobs. Stay
   no-ops unless NullPlayer gains them.
2. **The skin's own info and lyrics frames**: they open NullPlayer's windows. TC-MR2's skin-drawn
   `Menu` popup likewise. Playlist and library windows are done (A12; the library is NullPlayer's
   browser since review round 4); left there: bookmarks, the playlist manager, several playlists.
3. **Modern skins** (Soot): `AutoHide`, `LayoutSplitView`, `BlurredGlass`, colouration.
4. ~~**Streaming sources in the skin's library window**~~: done by hosting NullPlayer's library
   browser (review round 4).
5. **Scripts moving controls** (`PlaceInfo.Margins.*`: Technics' music-light lamps shuffle,
   speakers' `MagnetRectOffsets`), `RunningLine` scrolling.
6. **Docking at run time:** `Dock`, `Undock` (a form into and out of the site that names it) and
   `Parent :=` (an item or control into another item) are followed (A13). Left: a form docked
   into a site other than its own (`Dock` with a site argument stops the script); not measured
   which of A4 3.2's layouts, Telos, Fantasy, M5 and Red Bias still need it.
7. **Corpus gaps** (`Corpus survey` above): AIMP's own dialogs (`ApplySkin` and
   `ExecuteColorPicker` finish as no-ops: a colour picker and switching to another AIMP skin by name).
 8. **Code-quality follow-ups** (thermo-nuclear review, 2026-11-02; none blocks merge):
    - form names classified once: `AIMPFormRole` is case-sensitive AIMP names, while
      `AIMPSkinLoader.title(ofForm:)` and `Companion.placement` read skin-chosen names (`EQForm`);
    - `AIMPSkinAudioEngineHost.snapshot()` counting track starts by sampling (belongs in
      `updateTrackInfo`);
    - round 2 left: a picture's `stretchColumns` as a type (in `AIMPSkinImage`), a non-optional
      runtime for the skinned view. (The skin playlist's menu through `PlaylistMenuBuilder`, finding
      14, is done: review round 4.)
9. **A form's own `Visibility` binding** (`Schema.xml`, 41 forms): bound to a counter it is read
    (A39); on a tab page (Romantik 304's playlist) or a commutator (Denon Classic Style's units) it is
    not: those windows follow their `Visible` keys only. AIMP's evidence (RealPlayer's EQ key
    opens a form bound to a page index that stays 0) says the binding sets `Visible` when its value
    changes rather than gating it.
10. **`MagnetRectOffsets`** on the main form: Dual C 846 & CV 1460's window is 608 px tall with its
    top half transparent until the amplifier key shows the amplifier there; AIMP snaps windows to the
    deck's edge 304 px down (the amplifier script moves it). NullPlayer snaps to the frame, so docked
    windows stand clear of the empty half; needs `WindowManager` to take a snap inset.
11. **Counter scripts at load:** a `ScriptableOperatorCounter`'s script runs only when its input
    moves, so the state it sets up for position 0 is never set (LX-tix's `DownPanelView` hides its
    second info panel at 0; both now show side by side). AIMP runs it as the skin loads.
12. **Script leftovers from review round 2:** a script's `ExecuteAction` on a link
    (`AIMPSkinScript+Bindings.swift`, `perform`) is a second "what a link press does" beside
    `AIMPSkinControl+Input`'s `press`; a lamp's `Value = N` (`AIMPSkinControl.selectedPosition`)
    still reads the expression's text, where it could match the compiled tree as `AIMPSkinStep` does;
    animators that keep their own frame are stepped by the script engine (`Engine.visualize`)
    although no script owns them.
13. **Texture tint by `ColorID`:** a texture resource can name a theme colour that AIMP tints it with;
    NullPlayer draws it untinted. M5 (1246) shows its light panels behind its dark-theme text, so the
    info window's title and the bottom bar's icons vanish.
14. **Captions a script sets:** Telos's options form shows `@Lng:48;`, `@Lng:49;`, `@Lng:1;`; text a
    script assigns does not go through the `@Lng:` expander. Bliss AIO's status line lacks its
    `%Bitrate` (a template field not resolved).
15. **Sizing left from review round 3 (C1):** `AIMPSkinRenderer`'s natural-size search, the AIMP 3.0
    translator's synthetic `SizeMinimal` and the list-growth loop are still separate from the one
    measure; Arctur (×3) leaves the natural size before a docked form's minimum is applied.
16. **Structural findings from review round 3** (deferred by the owner, listed in the
    AIMP PR's description): the window layer's frame feedback,
    clock and list interaction (A3–A8, A10); the index built from a half-built copy of itself (B1);
    one value command in one unit (B2, B3); typed property accessors and state records (B7, B9,
    B11–B14, B16); the legacy loader's string round trips and the script decoder (C2, C3); the
    layout's `Look`, key-frame rules, settle loops, raw geometry and painter boilerplate (C5–C11,
    C14, C15).

17. **Certification leftovers** (local certification run 2026-11-27, 505 of 722 certified): keys a skin shows
    only behind a delayer or a page the probe's click run does not reach (Lumin's `Button_Size_Inc`,
    Mirillis's `Button16` behind `masa2`), and state frames no host state reaches. Probe reach, not
    rendering; listed so a later run can tell them from new gaps.
18. **`laNone` measure vs layout** (CodeRabbit, fork review #6, C36): the measure stacks `laNone`
    items where the layout overlays them (`AIMPSkinAlignment`). Aligning the measure changes the
    natural and minimum size of every skin using `laNone`, so it needs a corpus render sweep first.
19. **Play-key glow on DS and Zelon:** NullPlayer draws a glowing ring around the play key where
    AIMP 5.40's capture shows it dark (gate m9; predates the nine-frame key fix).
20. **Unfocused list selection in AIMP mode:** the embedded library dims its selection while its
    window is not key, upstream's rule for every family but `.wal` (`UnfocusedSelection`). Whether
    AIMP 5.40 greys an unfocused selection is not yet checked under Wine; if it does not, `.aimp`
    joins `.winampModern` there.
21. **Picture clipping leftovers** (CodeRabbit #6 round 2, D43/D44): clipping nine-slice and fixed
    pieces to their rect brought 21 catalogue renders closer to AIMP 5.40 but 4 farther: Origami
    (a gray strip AIMP draws is gone), Comfortable (a 2-px strip appears), Infinite (toolbar frame
    lines become button frames) and AIMP Modern's playlist corner. Find the rule AIMP uses there.
22. **Centred slider tracks' lit frame** (D41, not applied): drawing frame 1 along the centred
    track fixes J.R Thunder Storm, Unfavourable and M.Jukebox but distorts J.River's cap, FL Skino's
    volume and Unminable's 1-px volume bars; needs a rule that fits both.
23. **Unverified under Wine** (CodeRabbit #6 round 2, not applied): a scripted counter's first run
    reading its default through `Module` (D12, turns Technics' amplifier knobs) and a follower
    animator showing its leader's own frame (D22, Sharp GF-777's antenna).
24. **Window measuring on the main thread** (code quality review E1, rejected for now):
    `AIMPSkinSizing`'s fit/refit build full layouts synchronously; moving them off main makes a
    resize lag a frame.
26. **Video and drag gaps** (K52, K47): a skin's play state does not follow video playback; a
    drag released before its handler answers can be lost. Both real, both small.
27. **To check against AIMP 5.40 under Wine** (CodeRabbit #6 round 6): AIMP 3 title colours (K10),
    legacy layout overflow (K11, K21), selected rows' second-line font (K14), alpha-mask bitmaps
    (K17), `MaskFrame` as the click mask on A4-style skins (K23), caption sections (K33), and
    sizing bands larger than the form (K9); and pin names on a skin's own objects read without regard to case (K40: it
    turns Qodux purple where AIMP draws it green, so some skin relies on case today).
28. **CyberLink PowerPlayer leftovers** (live pass 2026-11-29): its tab row sits between the side
    bars, leaving thin transparent lines at its ends where AIMP runs it the full width (an item with
    no `Alignment` after the side bars); treating such items as top bars changed 11 other skins with
    no capture to judge them. Its playlist thumb draws ~70 px where AIMP keeps its own 31 px.
    Windows Media Player 12 SB's library glow now fades halfway (stretch rows); no capture.
29. **Stretch-row seams and squeezing** (stretch rows, live pass 2026-11-29): a rect of fractional
    height (Windows Media Player 8's thumb, 95.67 px) puts a piece boundary mid-pixel, leaving a 1-px
    seam; round piece positions in `paint(_:stretching:down:in:)` (the column path too). Rects shorter
    than the picture (IpplePlay, Silver grey) and tile-filled pictures are unverified against AIMP.
30. **Snapping and docking by the skin's visible edge** (A4 3.2, live pass 2026-11-29): a form's
    window holds the soft shadow its skin draws round it (A4: 12 px, alpha ≤ 11), so two forms
    snapped frame to frame stand ~24 px apart. AIMP 5.40 under Wine snaps by the visible edge: A4's
    Skin Settings form snapped flush to the main form, their windows overlapping 24 px, and to the
    screen edge at x = -12; AIMP Win7's window at -13 on the left and 17 px past the right edge,
    its frame line (alpha ≥ ~200, not its first pixel ≥ 128). 101 of 366 windows the installed
    corpus renders have ≥ 4 px of such margin on every side. Needs `WindowManager` to snap, dock,
    group and place by a window's visible frame (`AIMPSkinMainView`'s insets, measured as
    `refreshSizingBounds` measures the right and bottom), gated on `.aimp`; row 10 is the same seam.
31. ~~**FLAT DARK track info**~~ fixed (live pass 5, 2026-11-30): `FileInfo` visibility links,
    `ARGBToColor`/`ColorToARGB` four- and five-argument forms, scripts reading `Color`/`Font.Color`,
    `AutoSize` `csWidth`, `TextDisplayEx` fills. Its player bar's title page shows only while the
    pointer is off the bar; the probe reads `IsActive` on, so no render covers it.
32. **Empty keys over other keys** (layout round, 2026-11-29): an empty key now passes a click to a
    key under it and takes it where nothing is under it (FLAT DARK's "Got It!"). RealPlayer 11's
    transport-row gaps now hit its A-B key instead of moving the window; unmeasured in AIMP.
33. **MMD3 Rainbow's ColorThemesFrame is 25 px short** (layout round, 2026-11-29): NullPlayer opens it
    215x169, AIMP 5.40 at 215x194 (as its EqualizerFrame). Its `ColorThemesFrameButoon` (laClient,
    `AlignmentMargins` 14,-169,0,25) then ends at y 144, not 169, so the item's clip cuts its
    SWITCH key (y 142-154) to a black sliver that AIMP draws whole. Likely the negative top margin
    counted in the form's height (169 + 25 = 194 if it is not); unmeasured.
34. **Side-by-side strips with stretch columns** (CodeRabbit #6 round 8, M2): the painter picks the
    stretch axis from the frame size, the image reader from the whole picture; reading them alike
    would turn 5 installed pictures (Windows Media Player 11/12 SB `button53`/`button54`, Kantaris
    `button47`) to rows. Measure in AIMP 5.40 first. An AIMP skin's own EQ sliders also write the
    engine without telling NullPlayer's open Equalizer window (presets and the EQ switch post
    `.eqChangedOutsideEqualizer`; a band write does not).

35. **Picture content margins read unsigned** (live pass 5): `AIMPSkinImage` reads `layt`'s content
    margins as u32, so FLAT DARK's `-1` top margin is 4294967295. Only `csWidth` text displays clamp
    it; keys inset by it as read. Read them signed and triage the renders.
36. ~~**Flat font style bits**~~ (live pass 5; settled 2026-11-30): measured in AIMP 5.40 under
    Wine with a test skin (`Tahoma,…,17,n`, n = 1, 2, 4, 8): 1 italic, 2 bold, 4 underline,
    8 strikeout, for every flat `name,colour,height,style` font (AIMP 3.0 `main.ini` and XML layouts
    alike). NullPlayer now draws italic, bold and underline; strikeout is not drawn yet. Mac OS X
    Style's style-2 rows look plain in AIMP because its bundled Lucida Grande has no bold under
    Wine; NullPlayer draws them bold.
37. **AIMP 3.0 width-only fixed forms** (live pass 5): a root layout that says neither side resizes
    now fixes the window (Glass Elegant, Karo Block, Saturn, Magmatic: 6 catalogue skins, checked
    in AIMP 5.40 for Glass Elegant). One that fixes only its width (Millenium) still sizes both ways.
38. **Unverified lit-tab frame** (live pass 5): AIMP 3.0 tabs now draw `TabCtrlTab`'s second frame
    of two (matched in AIMP 5.40 for Glass Elegant, beats by dr. dre, Crysis 2, GREEX, iTunes 10, AIMP
    Win7). Vega AIO's tab turned from none to a pale pill; it has no capture.
39. ~~**Sony ES-Style Silver 2's VU / PM1 / PM2 keys**~~ (live pass 2026-11-30): done, no bug. They
    turn the `Indicator` group's page and move the green lamp, in NullPlayer and in AIMP 5.40; the
    user confirmed the lamp moves. The meter pages look nearly alike, so the switch is easy to miss.
40. **K-2's knob dots** (live pass 2026-11-30): AIMP 5.40 turns the ПОИСК knob's dot toward the
    pointer as it hovers (its `SearchSlider1`); NullPlayer keeps it still. Unmeasured beyond one
    capture.
41. **Height of width-fixed decks** (live pass 5): a top item spanning the window with
    `AllowResizeByWidth` False now fixes the window's width (113 catalogue skins newly fixed; checked
    in AIMP 5.40 for Euphoria Lux, X-Metal, Dark v1.7, Qodux, Pandemic and Koyna). AIMP also kept
    Euphoria Lux's height when its bottom edge was dragged; NullPlayer still sizes it by height.
42. **CodeRabbit round 9 advisories** (2026-11-30, no code change yet): (a) a skin script can open
    the native file/URL dialogs or reveal the playing track in Finder without a fresh user action,
    where quit and clipboard writes need one; (b) installing AIMP skins publishes the validated
    copies one file at a time, so an interruption can leave a partial batch ((c), a superseded load's
    error, closed as A48). Each needs a
    decision on how far to go; none seen in use. CodeRabbit round 12 adds: removal takes a separate
    path and can overlap a replacement of the same catalogue name.
43. **Fixed page under a shared row client** (CodeRabbit round 9): `AIMPSkinWindowMeasure.fixedStartWidth`
    returns a fixed tab page's width (Bento's basic view) without checking for a shared row client
    above the page; a row form with two clients, one holding such a page, would be held to the
    page's width. No catalogue skin shows it (gate m31: no width change); fix with a regression test
    when a case can be checked against AIMP 5.40.
44. ~~**Unsquareable's small view**~~ (live pass 2026-11-30): done. Checked in AIMP 5.40 under
    Wine (light and dark, after its caption's back arrow). (a) A centre-drawn slider track sits
    across the slider where its slice margins put it: equal (or none) centre it, Unsquareable's
    10×3 text-strip line sliced 0 above and 1 below sits at the strip's top edge, its red progress
    with it; the lit frame of a centred track now runs its lane as the track does
    (`AIMPSkinPainter.drawSlider`). (b) A key's picture bigger than the key every way, with no slice
    margins, draws at its own size, the key grown from its anchored sides (from the middle on a side
    anchored both ways or neither): Unsquareable's 31×31 repeat/shuffle frames on floating 13×13
    keys; Sharp GF-777's edit key, Groover's menu glyph, Terran's library key, RealPlayer 10's logo
    match AIMP the same way (`AIMPSkinPainter.drawKey`). Left open: AIMP places Unsquareable's
    floating repeat/shuffle keys about 17 px further in than NullPlayer (anchors 0,0,0,0).
45. **Unsquareable opens light, in its small view, on its playlist page** (live pass 2026-11-30;
    AIMP 5.40 under Wine, fresh skin state): AIMP opens it on `ChangeViewGroup`'s page 0 (the
    "playing now" page, `LayoutContainer54`, saved hidden, `AlignmentLevel` 0), dark, and its page 1
    (playlist) in the full view with a black playlist. NullPlayer opens page 1 (`initialPages`: first
    page not saved hidden), light and in the small view: as it loads it runs every unbound scripted
    counter A to Z (`AIMPSkinScript.Engine.settle`), so `Light_Theme` overrides `Dark_Theme`,
    `Small_Visible` overrides `Full_Visible`, and `NewScriptableOperatorCounter` (linked to nothing)
    sets the playlist white. Black-box evidence: with `Dark_Theme` removed from the skin's
    `Schema.xml`, AIMP still opens dark (so `Light_Theme` does not run as it loads); with
    `DownPanelView` removed from LX-tix v4.2's, AIMP's render is unchanged (so it does not run either).
    Variants gated (runs n4–n8 vs m30), none committed:
    (a) counters only fired (`Action`, any `Expression`) or linked to nothing do not run as the skin
        loads: Unsquareable matches AIMP; LX-tix then shows its `LayoutContainer10` beside the cover
        (a second laClient at level 1 that AIMP lays out out of sight; NullPlayer's
        `AIMPSkinAlignment.share` splits the row), Koyna's decks change page (farther), M5 and
        Acubens differ slightly.
    (b) counters Z to A: Unsquareable matches, Groover loses its sidebar (`Minimize_Dark` after
        `Minimize_white`).
    (c) every tabbed group starts on page 0: Unsquareable, GrooveM2 closer; Eclipse's title bar turns
        white (AIMP: black; its `T_white` page 0 is saved hidden at level 1, `T_black` level 0).
    (d) start on the lowest `AlignmentLevel` page (fits Unsquareable and Eclipse): 156 catalogue and
        11 gate renders change (Mayak, Pioneer, TASCAM, Aiwa decks); untriaged.
    Next: measure how AIMP lays out two laClient siblings of different levels (LX-tix), then (a);
    and settle the start-page rule on more skins with a saved-hidden page 0.
46. **`.acs4`/`.acs5` search box placeholder** (MediaTower round, 2026-11-30): AIMP 5.40 shows "Quick
    search" in an empty `SearchEdit` too (Euphoria Lux, Bliss, Soot, MMD3, Urania…), lighter and in
    its own weight and alignment, and not where the box is hidden (Liada, Dark v1.7: a list row
    shows there). Drawn in the box's font it moved 58 catalogue renders farther, so only an XML
    `.acs3`'s `<control link="PlaylistSearch">` (MediaTower) and AIMP 3.0's `[QuickSearch]` show it.
47. ~~**Bold where AIMP draws regular**~~ (review of the style-bit round, 2026-11-30; settled the same
    day). (a) Not a rule: a controlled test in AIMP 5.40 under Wine (Koyna v4.1's row font swapped
    between `Arial,…,13,2`, `Tahoma,…,13,2`, `Verdana,…,13,2` and `Arial,…,13,0`; style 5 too) draws
    style 2 bold every time, style 5 italic and underlined. Wine has none of Arial, Verdana or
    Segoe UI and draws their bold in a narrow fallback face, which read as "regular" beside our Mac
    bold in the captures of Light WMP12 Aero, Waingro, OREN, Dreaminess, Origami, Vkmini, MI-SK and
    Experience; on Windows those are bold, as we draw them. (b) Done: a bold ask on a face the skin
    ships only in regular, not one Windows has a bold of, draws that face emboldened (stroked in
    its own colour, a pixel apart) where it fell to the Mac's bold system face: Karo Block's Segoe
    Print labels, iMac Dark Mod's Droid Serif header, Arctur's, 8-bit's, GT's and Koyna's digital
    faces, Cute's and Radiance Z's pixel fonts now match their AIMP 5.40 captures. (c) Kept: Mac OS X
    Style's Lucida Grande and A4 Negative's "Segoe UI Semibold" are missing under Wine, so the
    captures' regular weight is Wine's; Windows draws them bold. Strikeout (bit 8) is still not drawn.
48. **AIMP 3.0 deck surfaces, leftovers** (ad-repo/nullplayer#851, 2026-11-30). The deck's `MainDock`
    now follows its playlist site, its playlist key hides and shows that site (the deck shrinks to
    it, 415x288 for Crysis 2 Nanosuite), and an `EqFrame.xml` no dock site names is a window of its
    own that stands for the equalizer (130 of the 136 catalogue skins so made open it at AIMP 5.40's
    size). Left: (a) Crysis's deck is 415x547 where AIMP 5.40's is 415x558, its playlist frame 11 px
    shorter; unmeasured which part. (b) The floating equalizer's preset name ("General" in AIMP's
    captures of Crysis, Eske, Metalik Glass) is not drawn. (c) Alice / Alice Clean, Amazonite (and
    its run-string variant) and ALFA Evolution: AIMP 5.40 opens their equalizer window as a 10-19 px
    strip, NullPlayer at its full layout (54-138 px); something in their `EqFrame.xml` starts hidden.
    (d) An AIMP 3.0 skin's equalizer docked in an `EqualizerFrame` site (35 catalogue skins) is
    unchanged: its key still opens NullPlayer's equalizer.
49. **The load gate's baseline covers no corpus on this machine** (tooling review, 2026-12-01).
    `corpus-baseline.tsv` records 45 skins, and the 745-skin crawl the survey above quotes no longer
    exists. The new crawl (797 skins, rev `c20baa3c`) now sits in `AIMPSkins`, the folder the gate
    runs over by default (moved there from `AIMPCorpus/skins`, 2026-12-01): `793/797 loaded, 4
    rejected, 751 unranked`, every script running (4,022 of 4,022). Census kept at
    `AIMPCorpus/census-c20baa3c.tsv` (`scripts/aimp_skin_census.sh <out> --corpus <folder>`). The 4 rejections are deliberate limits: `AM0002` ASC AS6002S
    (3.1 GB), `AM0006` JD_Vifaru, `AM0007` Reloop RP-7000 GLD 4K, `AM0011` Dark Lagoon. **Done when**
    the baseline is re-recorded from that corpus and `reference/harness.md` names the folder and how
    to rebuild it (follow `.wmz`: `wmp_corpus.CORPUS` names a fixed folder).
50. **The AIMP 5.40 oracle can't be rebuilt** (tooling review, 2026-12-01). The skill and rows 20,
    23, 27, 44–47 cite measurements made in AIMP 5.40 under Wine. No install exists on this machine,
    and nothing documents one. Wine itself is here (`~/Applications/Wine Devel.app`, the Sonique
    oracle's). **Done when** `reference/harness.md` has a § *Rebuilding the oracle install* like
    `sonique-skin-guide/reference/harness.md`'s (its own prefix under
    `Application Support/NullPlayer/AIMPOracle`, the AIMP 5.40 installer, the skins folder) and one
    earlier measurement is reproduced from it.
51. **The AIMP corpus crawler is standalone** (2026-12-01). The script that produced the 797-skin
    corpus (`scripts/aimp_corpus_crawl.py`, kept out of the repo until this row lands) carries its own
    download, unpack and manifest code, where `wmp_corpus_crawl.py` supplies
    only sources and a skin test on top of `wal_corpus_crawl.crawl`. Two faults it hit, and the shared
    code may already handle: aimp.ru serves the last page again for any page past the end, and its
    zips name members in cp866. **Done when** it is rebuilt on `wal_corpus_crawl` with the same
    output, and `reference/harness.md` stops saying "No downloader ships in the repository".
52. **The catalog's AIMP 2 skins don't import** (crawl, 2026-12-01). aimp.ru ships AIMP 2 skins as
    `.acs2`: 131 of its 752 zips. They are `ACSP` packages (magic `ACSP 03`), which the engine reads,
    but `AIMPSkinImporter.fileExtensions` lists only `acs5 acs4 acs3 acs`:
    `AIMPSkinImporter.unzipSkins` on the catalog's `Minimal.zip` (one member, `Minimal.acs2`) returns
    no skins, so importing it from the menu installs nothing. **Done when**
    importing `Minimal.zip` (catalog id 504) installs and shows the skin.
53. **Hotkeys across every window, sampled across versions** (2026-12-01). Compare AIMP's keys with
    `.wal`'s and `.wmz`'s; add `AIMP_KEY_TRACE` as WMP's `offer keydown` trace; build a per-window key
    matrix over about 20 skins; and check them against AIMP 5.40 (needs row 50). Playlist navigation
    already landed in #853 (`AIMPSkinMainView.playlistMove`: ↑/↓ while a row is selected, Page Up/Down,
    Home/End, Shift extends), so the matrix checks it rather than building it. **Done when** each
    confirmed defect is a row of its own.
54. **Translucent frame bands dock overlapped** (#854; a fix tried and dropped, 2026-12-01). A visible
    edge is the first pixel of alpha ≥ 200 (`AIMPSkinFrame.visibleEdgeInsets`), so Crysis 2
    Nanosuite's grey glass band (alpha 65–238 over 8 px) is read as shadow and its equalizer snaps
    over the deck's band. Tried: a margin is shadow only while its alpha never falls by more than 8
    and its pixels of alpha 32–159 stay within 64 of one colour; otherwise the edge is its first
    drawn pixel. It matched all eight skins #854 measured in AIMP 5.40, and moved 110 of 1,962
    windows (76 skins) when the corpus in `AIMPSkins` was rendered (`AIMP_RENDER_OUT`) and each
    render's insets compared old against new. Dropped because the moves could not be judged
    improvements. Two kinds looked wrong: a shadow that dips read as frame (TASCAM CD-RW750's bottom,
    a detached shadow strip its catalog screenshot shows; Legenda-404's right; Dual C828's bottom:
    17–35 px out), and a shadow, then a rim (~190), then translucent frame (~130–170) snapped at the
    shadow's outside where the rim looks like the edge (Gravity – New Year AIO, Vega AIO,
    WMP12Basit/BS, Rubin, MG_1.1; today's rule snaps past the rim). **Done when** Crysis docks band
    to band and every other moved window is checked against its catalog screenshot or AIMP 5.40
    (row 50).
55. **A texture-less panel beside a picture is not measured** (#857, 2026-12-02). A form sized by a
    picture in a `laClient` item counts the tile strips docked around it (`NaturalSize.searched`),
    but not a docked panel that has only a `SizeMinimal` and no texture: once a picture sizes the
    form, `largest` is not read. Counting such panels by `AIMPSkinLayout.size` was tried and dropped:
    it double-counted Tunes' library tree pane (606 → 640, AIMP 607) and both of W8 Dark's alternate
    80-px title bars (510 → 590, AIMP 510), and shrank Siren's playlist window (530 → 385). Reach:
    2 of 703 forms in 323 skins (AIMP 5.40's `.acs5` conversions of the captured `.acs3` skins, plus
    the crawl's `.acs4`/`.acs5`): Bento v2.1's and MMD3 Rainbow v2's main forms, a docked panel with
    no texture of its own, sized by a `SizeMinimal` in it, beside a client holding a picture. **Done
    when** such a panel counts once, checked against the AIMP 5.40 captures (`vcap`), with no window
    further from AIMP.
56. **Centred slider tracks and rows against margins** (#874 review, 2026-12-03). A centred slider
    track is drawn by its own lane (`AIMPSkinPainter+Controls`, the track's line stretched whole along
    the slider), not by its stretch columns or the margins-stretch rule `AIMPSkinCanvas.paint` now
    follows for other pictures; and stretch rows still give way to nine-slice margins while columns
    no longer do. Both were tested in AIMP 5.40 only on keys and textures. **Done when** a synthetic
    slider track (columns; margins along its length) and a tall scroll-bar picture with rows and
    margins are drawn in AIMP 5.40 under Wine and NullPlayer matches.
57. **Windows docked to the right of a main form that changes width** (#879 review, 2026-12-03). A
    fixed main form now narrows and widens with its docked forms (Himera: 1261 ↔ 907 as its playlist
    key closes and opens the docked playlist), and a sizable one with its pages (Bento's views), but
    `WindowManager` carries only the windows docked below a form that resizes in place
    (`carryWindowsDockedBelow`): a window snapped to the right edge keeps its place, leaving a gap
    or being overlapped. Not yet seen in AIMP 5.40. **Done when** Himera with a window snapped to its
    right edge is checked in AIMP 5.40 under Wine, and NullPlayer moves that window as AIMP does.
58. **A run that goes past its holder's bottom is flipped** (#882, 2026-12-03). AIMP 3.0 items with no
    `Align` run down their holder; AIMP keeps the run going past the holder's bottom, NullPlayer's
    run cursor is a `CGRect` whose height goes negative there and is standardised (`minY`). hm Touch:
    `Texture1` (display backdrop, 103 px down) holds `Texture3` (118 px down) and then `Texture2`
    (margins 74,-227,14,0, 30 px tall); AIMP 5.40 fills the title-bar gap with `Texture2` at
    174,24 324×30 (103 + 148 − 227), NullPlayer places it at 174,-54, above the window, so the gap
    stays dark. Reading the cursor raw (`origin`/`size`) gives hm Touch's 174,24 and moves PipBoy F4
    v1.11's height 591 → 569 (AIMP 555), but collapses Gilly AIO and Gilly AIO M&G Dark 632 → 66
    (AIMP 588): their layout at a small measuring rect then runs items upward. **Done when** hm
    Touch's title bar is filled as in AIMP 5.40 (`vcap/782-hm_Touch.acs3`) with no capture-matched
    window further from AIMP in a corpus sweep.
59. **A client in what an overrun leaves** (#882 review, 2026-12-03). Once docked or run items overrun
    their holder, what is left has a negative height; NullPlayer standardises it before taking a
    client's margins off it. Nesu Mulih v2.69's `PlaylistFrame` (`laClient`, margins 0,-468,0,0,
    under its 500-px deck) is drawn at y 22; AIMP 5.40 draws it at 46, which reading that leftover
    raw gives. The #882 review held the raw read as risky (a client there grows by its margins), so
    it was not kept. **Done when** a client's place in an overrun leftover matches AIMP 5.40 for Nesu
    Mulih (`vcap/372-Nesu_Mulih_v2.69.acs3`) with no capture-matched window further from AIMP.
60. **Other controls whose picture is bigger than they are every way** (#892, 2026-12-04). Keys
    (`AIMPSkinPainter.ownSizeRect`) and, since #892, animators draw such a picture at its own size,
    as AIMP 5.40 does. A census of the 745 crawl skins finds the same shape on other classes, still
    squeezed into their declared rect: `DigitsDisplay` 29 controls, `StateDisplay` 11, `Gauge` 9
    (Antares v1.7's VU needles, 222x220 frames on 184x190 gauges), `Panel` 9, `Switch` 5 and a few
    more. Animators with a `Size` of 0 are left as they are (Telefunken Magnetophon 77's 1x1
    `AnimatorLeft`). The two classes grow by different routes (#892 review): a key keeps its
    declared rect and the painter and its hit target grow it, an animator is placed grown by the
    layout; one predicate deciding it in the layout, its geometry moved out of the painter, would let
    `drawKey`, the hit rect and the mask all read the placed rect. **Done when** each class is checked
    against AIMP 5.40, those AIMP draws whole are drawn so through one layout rule, and no
    capture-matched window is further from AIMP.
61. **A library window's group pane and search box show the window's border texture** (Sento EQ
    fix, 2026-12-07). In the probe's render of FLAT DARK v2.1.2's `LibraryFrame`, nothing fills the
    group-tree pane or its search box, so the window texture shows through: black before, accent
    blue since an item's `State` picks its texture's frame (the border's active frame is solid
    blue, centre included). AIMP 5.40 fills both grey (51,51,51) and shows the blue only as a 1-px
    border (`out/review-896/fam/act3` captures, active and inactive). The live app hosts
    NullPlayer's browser there (round-4 item 1), which may cover it. **Done when** the live
    FLAT DARK library shows no texture through the pane, as AIMP's capture does.
62. **AIMP draws an equalizer display's curve dotted while the equalizer is off** (Sento EQ fix,
    2026-12-07). The captures of PipBoy F4, Mere v1.3 and Sento Dark Elegance (EQ off, flat) show
    the curve as a dotted line; NullPlayer draws it solid. **Done when** an `EqualizerDisplay`
    draws as AIMP 5.40 does in both states, checked on a skin captured with the equalizer on.
63. **A script cannot read or set a form window's place and size** (ad-repo/nullplayer#957,
    2026-12-10). `FindObject('<form>').Get/Set('Left'|'Top'|'Width'|'Height')` reads 0 and moves
    nothing, so -Flo- 4K v2.13, a bar its `OnLoaded` script widens to the screen (AIMP 5.40: 3840×21
    on a 3840-px display), stays at its 24×22 minimum: the render sweep prints `RENDER 24x22` for
    `-Flo-4K-acs5.png`. 23 catalogue skins script these properties (the issue lists them). How AIMP
    counts them (screen pixels, which display, the frame or the drawn part) is unmeasured. **Done
    when** `Get` and `Set` follow AIMP 5.40 for Flo 4K and one playlist-placing skin (Pioneer
    RT-707), held to the form's `SizeMinimal`/`SizeMaximal`.
