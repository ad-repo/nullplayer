# AIMP skin family — backlog

The only backlog for the AIMP skin family. Read `skills/aimp-skin-guide/SKILL.md` before picking
anything up; the family pattern is `skills/skin-subsystem-blueprint`.

- **Open rows** keep their number for life (code, tests and docs cite them); the next free one is
  **210**. A row sits in one tier, ranked first by what a user sees, then by corpus reach.
- **Done** rows are numbered `A<n>` in the order they landed and moved, verbatim, to
  [`docs/aimp/backlog-archive.md`](../docs/aimp/backlog-archive.md) in the change that closes them;
  the next free `A` number is kept there.
- **Evidence sources** — *corpus*: the census and the static feature index
  (`reference/harness.md` § *Corpus measurement*); *pairing* or *2026-12-11 pairing*: AIMP 5.40 and
  NullPlayer both playing `tone60.wav` over the 797-skin corpus (`AIMPOracle/pairs/2026-12-11-corpus`,
  `reference/harness.md` § *Pairing AIMP with NullPlayer*); *OCR*: Vision text over those captures, a
  floor; PR #1027's review findings: `docs/aimp/pr-1027-review/findings/`.
- **Wine shot list.** Rows whose next step is only an AIMP 5.40 capture under Wine: 190, 203, 209. Batch them into one Wine run
  (input reaches Wine only while the Mac is unlocked).
- Rows 8, 12, 16 and 134–139 ride along with whatever change touches their file.

## P1 — users see it: many skins or a flagship skin

195. **Opening Soot's Skin settings plays the previous track** (seen landing #1187, 2026-12-23). Six of six
    traced runs of the debug build: play the first track, choose "Skin settings" from the gear's menu,
    and the trace shows `acPlayerPrevTrack` with no transport key pressed (`Hackbeat` 1/6 -> `Sneaky
    Snitch` 6/6). When the deck stops being the active window, Soot's `ActiveHandlerMain` runs `SbtnOnUp`,
    the release handler its transport keys share, only to reset them. The handler does `case Sender.Get('Tag')`:
    0 is Previous, and `null` (`tagOther`) only resets. Run that way, it has no key as its `Sender`
    (`AIMPSkinScript+HostBridge`'s `execute` passes the script's own name) and no `Arguments`, and
    NullPlayer reads the missing tag, `X`, `Y` and `Button` all as 0: a left click inside Previous.
    `ActiveHandlerTC` (the Mini Player) calls it the same way. The script code is the same at
    `e3e9abb5`, so #1182-#1195 did not bring it in. Not checked: AIMP 5.40, and which other skins
    test a sender's `Tag` against `null`. **Done when** a `Tag` nobody set reads as `null` there, a
    test runs `SbtnOnUp` through `ActiveHandlerMain` with no action asked, Soot's transport keys still
    work, and the settings window opens with the track unchanged.
201. **The level meters' extremes are wider than AIMP's** (left by #1238, 2026-12-24). The meters read AIMP's level,
    200 × the RMS of ~13 ms blocks (`AIMPSkinFrameFeedback.level(rms:)`, `BlockLevelMeter`). Measured on 220V AIO's
    bars, 240 readings a track in each player: on `01-hackbeat.mp3` the median matches (NullPlayer 38%, AIMP 43%),
    but NullPlayer is full 8% of the time where AIMP is full 2%, and its p90 is 91–95% against 78%. On
    `04-local-forecast-elevator.mp3` the meters are dark 42% of the time against 24%, with a mean of 5% against 10%.
    Offline, the same model on the full-rate track fits AIMP on both (p90 82% and 16% against 78% and 19%). The
    likely cause: the tap thins each buffer to 512 samples, so a block's RMS rests on about 64 of them. Not tried:
    `.audioStereoPCMFullDataUpdated` as the meter's source (shared with the `.wal` meter: needs the maintainer's
    yes). **Done when** 220V AIO's bars on both tracks fall within 5 points of AIMP's median, p90 and dark/full
    shares, by the same capture method (`scripts/aimp_oracle.sh` plus 120 window captures at 0.25 s).
205. **The Spectrum Analyzer lands on Soot's deck after a switch from Classic** (merge qualification of
    `feat/tamagotchi-mode`, 2026-12-28; debug build). `ui-flow.sh aquamp <out> --switch-to aimp:soot` fails step 6b:
    the deck holds 745x1130, the screen's full usable height, and the analyzer (344x145) sits over it at 788,1024.
    The same at `origin/main` `d8ffdbea5`, so not from that branch. Same symptom as the closed A118, whose deck was
    410x700 with room under it; here there is none, which is the likely cause but was not traced. **Done when** a
    window docked under the outgoing player is clear of a deck that fills the screen's height, and step 6b passes.
130. **`CurrentValue` in a link's `Expression` reads as nothing, the tape counter still open** (left by the Flo 4K
    Mode 2 and slip fix, 2026-12-14). Flo 4K's retract is fixed (A138, in `docs/aimp/backlog-archive.md`): `CurrentValue`
    reads the target's own value. **Still open:** Pioneer RT-707's `AutomataReverse` (`currentvalue+value`) did not move
    under a live reverse click on 2026-12-20, so the tape counter's reading is unmeasured under a real auto-reverse, and its
    rest value in AIMP 5.40 under Wine is not known. **Done when** one tape counter's reading is captured before and after
    an auto-reverse, checked against AIMP 5.40 under Wine or on NullPlayer.
109. **A4's title line shows "Kevin MacLeod - Funkorama", AIMP's "Funkorama"** (seen pairing A4
    for A77, 2026-12-12, playing `03-funkorama.mp3`). In the compact player it fits; in the full
    player and the fourth layout it is cut to "Kevin MacLeod" or "Kevin MacLeod - F". AIMP's row
    under it shows the artist, so the line should be the title alone. Its template is not read yet.
    **Done when** A4's title line reads the track's title, as AIMP's does.
107. **A script's `SizeMinimal` on an item is not taken** (left from A77, 2026-12-12). A4's
    `Theme_Style` script sets `PlaylistLibraryDockSplitView`'s `SizeMinimal.Height` to 485 for its
    fourth layout (`Split Set 'SizeMinimal.Height' Split_MinHeight`); AIMP 5.40 then sizes the deck
    928x619, NullPlayer 928x444 (the library shorter, nothing cut off). Its `AlignmentMargins.Left`
    set on `PLS_LIB_DockSite` is not taken either. The bridge reads such a property as `.other` and
    the layout reads every item's sizes as written (`AIMPSkinItem.layout`). **Done when** A4's
    fourth layout sizes 928x619, as AIMP's does, from a hidden playlist through layouts 2, 3, 4.
83. **The first-run windows differ.** Xion Default Skin v0.8.7: AIMP docks the Equalizer under the
    main window, NullPlayer the playlist. Akai GX-R60 & Akai AM-U11 & Speakers: AIMP shows the
    playlist inside the deck's frame (2428 × 952 at 2×), NullPlayer the deck alone (2428 × 540).
    Unclassified until the skin's own state for each is read. Corpus: AIMP's main window is 170 px
    or more taller than NullPlayer's, the width within 28 px, in 11 `.acs4` skins (Onkyo TA-2250 &
    Onkyo M-5030 & Speakers: the deck at the foot of a taller, see-through window; Kantaris: a
    visualization panel above the cover; also Sony TC-RX80 & …, Nakamichi BX Black, Teac V-3RX,
    Fisher Studio Standard, Dual C 846 & …, Onkyo TA-2066 & …, Akai GX-F90 & …, Vkontakte).
123. **A main form's list grown past AIMP's** (found closing A104, 2026-12-13): AIMP Bento opens
    346x317 in AIMP 5.40, its list two rows deep, and 346x423 in NullPlayer, whose `NaturalSize`
    grows a list the main form holds by some rows (the rule cites Bento's all-in-one view); Big
    Bento v1.4 261 vs 430 in the pairing. EuphoriaLux v1.0 (310 vs 463) and Millenium v1.0 (353 vs
    423), AIMP 2 skins showing one row in AIMP, may be the same. Changing the growth moves every
    skin whose main form holds a list: **Done when** a corpus sweep, run with the maintainer's
    go-ahead, finds a rule that brings these to AIMP with no capture-matched window further off.
89. **Find in Music Library opens the library but does not select the playing track** (CodeRabbit
    on #979; `acPlayableFileFindInML` 13 skins, `acPlaylistFindInML` 1). The key opens the library
    (`WindowManager.showMediaLibrary`, `AIMPSkinAudioEngineHost+Assigned`) and stops there, so the
    playing track is not shown in it. The assignment is partly met (`docs/aimp/control-assignments.md`).
    **Done when** the library browser can be pointed at one track and the key does so, checked
    against AIMP 5.40 under Wine.
167. **A skin's unshipped Segoe UI Semibold is drawn bold** (2026-12-19, seen on FUi).
    `AIMPSkinFonts` reads a `Semibold` face as bold (its `(" Semibold", true)` suffix) and the Mac,
    with no Segoe UI, draws the system face bold, where Windows draws Segoe UI Semibold at weight
    600. FUi's lit "Default" tab is visibly heavier than in the 2026-12-11 pairing (Wine draws its
    own stand-in there, so the pairing shows the weight only roughly). Corpus: 97 skins ask for
    `Segoe UI Semibold`, none of them shipping it. **Done when** an
    unshipped Semibold face draws the system face at semibold weight, checked on FUi against the
    pairing, and a shipped Semibold file draws as before.

207. **Remaining time has no minus sign** (seen fixing #1383, 2026-12-31). AIMP 5.40 writes a `TimeDisplay` bound to
    `prvPlayerState.TrackPositionRemaining` as `-00:50`, with the strip's minus frame (11); NullPlayer writes ` 00:50`.
    Seen in the 2026-12-11 pairing on Andro_AIO, Luminescence and Magmatic 2 (`AIMPOracle/pairs/2026-12-11-corpus`).
    `AIMPSkinPainter.drawTime` already picks frame 11 for a `-` but never writes one. Not checked: a display with no
    place to spare for it (`Digits` 5), and the same pin in a text. **Done when** the three clocks match their captures.
208. **Fixed words bound to the playing track are blank while nothing plays** (seen fixing #1379, 2026-12-31). J.R Black
    on Black's side list ("OPTIONS", "Main Menu", "Settings") is `TextDisplay`s with a `Template` of `@Lng:75;` and the
    like and a `FileInfo` binding. Idle, NullPlayer leaves only their icons; AIMP 5.40 shows the words, playing or not.
    J.R ThunderStorm's list is made the same way. Not checked: what AIMP shows idle for a template that mixes words
    and `%` fields. **Done when** the list reads the same idle and playing on the live app.

## P2 — users see it: a few skins, or a less common action

159. **The Effects mode covers the artwork a skin draws over its visualization display** (CodeRabbit on
    #1056, 2026-12-18; read from code). The painter draws the display's `CoverFrame` (RealPlayer 11's
    gloss) and the controls after it into the skin's frame, and `AIMPVisualMode.effects` puts a
    `SkinEffectsSurfaceView` subview over the whole frame (`AIMPSkinMainView+Effects`), so a running
    effect hides them; Spectrum, Oscilloscope and VU Meters, drawn by the painter, keep them on top.
    Reach not measured. **Done when** an effect sits under the display's `CoverFrame` and later
    controls, as the painter's modes do, checked on RealPlayer 11 with Geiss running.

193. **A playlist row's height is up to 2 px off AIMP's in some skins** (found closing A173, 2026-12-22). Lit row, AIMP
    5.40 against NullPlayer (`Flags` 2047, then 983): Analogue 42 against 40 with two
    lines, 25 against 25 with one; 4X 30 against 32, and 17 against 19; Soot's one line 33 against 33. So the
    difference is in the lines' own heights (`AIMPSkinPlaylistMetrics` takes the font's declared height), not in
    whether the second one shows. A state font taller than the normal one also counts, for every row: with
    Analogue's playing and selected titles at 34 px instead of 17 (a test copy), all of AIMP's rows are 41 px
    with one line, which NullPlayer follows, and 74 with two, where NullPlayer keeps the normal font's height
    and a tall title runs into the second line. **Done when** the rule AIMP sizes a line by is measured on a few fonts and
    the three skins' rows match in both looks.
189. **Windows Media Player 12's three skins open at other heights than in AIMP** (left by A170,
    2026-12-22). AIMP 5.40 opens WMP12BS 515 tall, WMP12BetaX 517 and WMP12Basit 533 (652 wide);
    NullPlayer 535, 537 and 475 (658 wide), nearer than before A170 (714, 716, 690) but by a rule not
    found: Basit's scroll view declares no `SizeMinimal`, and its playlist item's 242 decides its
    height. **Done when** what sets each height is measured in AIMP 5.40 and NullPlayer opens the
    three as tall as AIMP.
2. **The skin's own info and lyrics frames**: they open NullPlayer's windows. Measured (forms never
   opened): `QFI` and `DropWheel` 434 skins each,
   `VisualizationFrame` 47, `InfoFrame` 25 (`function-map.md`, `form` rows). TC-MR2's skin-drawn
   `Menu` popup likewise. Playlist and library windows are done (A12; the library is NullPlayer's
   browser since review round 4); left there: bookmarks, the playlist manager. The library source's
   playlists are in the skin's playlist tabs (#1240).
   `TrayControl`, the Mini Player, and its children (`TrayControlFlow` 212) open (A124).
147. **An AIMP 3.0 skin's equalizer docked in an `EqualizerFrame` site is not drawn** (split from
    row 48 (d), 2026-12-18; ad-repo/nullplayer#851): 35 catalogue skins dock their equalizer in such a
    site; their key still opens NullPlayer's equalizer. **Done when** the key shows the skin's docked
    equalizer, as AIMP 5.40 does.
11. **Counter scripts at load:** a `ScriptableOperatorCounter`'s script runs only when its input
    moves, so the state it sets up for position 0 is never set (LX-tix's `DownPanelView` hides its
    second info panel at 0; both now show side by side). AIMP runs it as the skin loads. One rule
    for what runs as a skin loads covers this, 45 and 9; gate each variant on the same skin set.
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
    Their order is settled (#1168, 2026-12-22): clients go by level in a container (Soot's
    transport row and title bar) and as written in a `LayoutSplitView` (AndroEvolution's panes), and
    one showing no control takes no room (M5's fallback title). Next: measure why AIMP gives LX-tix's
    level-1 `LayoutContainer10` no room beside the cover, then (a); and settle the start-page rule on
    more skins with a saved-hidden page 0.
9. **A form's own `Visibility` binding** (`Schema.xml`, 41 forms): bound to a counter it is read
   (A39); on a tab page (Romantik 304's playlist) or a commutator (Denon Classic Style's units) it is
   not: those windows follow their `Visible` keys only. AIMP's evidence (RealPlayer's EQ key
   opens a form bound to a page index that stays 0) says the binding sets `Visible` when its value
   changes rather than gating it.
146. **Some AIMP 3.0 equalizer windows open full where AIMP opens a strip** (split from row 48 (c),
    2026-12-18; ad-repo/nullplayer#851): Alice / Alice Clean, Amazonite (and its run-string variant)
    and ALFA Evolution: AIMP 5.40 opens their equalizer window as a 10-19 px strip, NullPlayer at its
    full layout (54-138 px); something in their `EqFrame.xml` starts hidden. **Done when** the part
    that starts hidden is found and NullPlayer opens each at AIMP's height.
26. **A skin's play state does not follow video playback** (K52). Real, small. **Done when** a
    skin's play/pause state and time follow a video playing in NullPlayer's video window.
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
    (`reference/harness.md` § *The oracle*).
10. **`MagnetRectOffsets`** on the main form: Dual C 846 & CV 1460's window is 608 px tall with its
    top half transparent until the amplifier key shows the amplifier there; AIMP snaps windows to the
    deck's edge 304 px down (the amplifier script moves it). NullPlayer snaps to the frame, so docked
    windows stand clear of the empty half; needs `WindowManager` to take a snap inset (row 30's seam).
91. **Show Playing's scroll ignores group headers** (CodeRabbit on #979; 2026-12-11).
    `Lists.reveal` (`AIMPSkinState.swift`) places the playing row with the viewport's visible row
    count, so a group header above it can leave the row mostly hidden (32-px rows, a 26-px header,
    a 128-px viewport: 6 px of the row shows). Keyboard movement uses the same approximation.
    **Done when** placement uses the destination's row and header heights, for both.
129. **The ↑/↓ volume tooltips name keys the playlist takes** (CodeRabbit on #1025, 2026-12-15). A
    key running `acPlayerVolumeUp`/`Down` says "Volume + (↑)", but in a window that draws the skin
    playlist with a row selected, ↑ and ↓ move the selection (`AIMPSkinMainView.performKey`). A
    tooltip is made once per frame from the layout (`flow.hint`), which knows nothing of the
    selection. **Done when** those tooltips name the arrows only where they change the volume.
120. **Nesu Mulih's playlist under its display** (left by A98, 2026-12-13): AIMP 5.40 draws the
    `PlaylistFrame` over the deck's `Main` item (14,14 980x500); NullPlayer draws `Main` over the
    playlist. **Done when** the order matches the capture (`vcap/372-Nesu_Mulih_v2.69.acs3`).
108. **W8 Dark's least height is 605 px, AIMP's 650** (left from A77, 2026-12-12). AIMP 5.40 drags
    W8 Dark's deck no smaller than 1010x650 (and opens it there); NullPlayer's least, since A77,
    is 1010x605 (906 before, which held it far taller than AIMP). It opens at 1010x650 since A161
    (its parts' opening size); its least, which a drag stops at, is still 605. Why the 45 px is not found.
    **Done when** NullPlayer's least size for W8 Dark is 1010x650.
119. **PipBoy F4 and Gilly AIO heights** (left by A97, 2026-12-13): NullPlayer opens PipBoy F4
    v1.11 569 px tall (AIMP 5.40: 555) and Gilly AIO 632 (588), in the 2026-12-11 pairing. Cause
    unread. **Done when** both match their captures with no capture-matched window further off.
122. **Unsquareable opens 10 px narrow** (left by A100, 2026-12-13): NullPlayer opens its main window
    667 wide, AIMP 5.40 677. **Done when** the width matches.
48. **Crysis 2 Nanosuite's deck is 11 px short** (ad-repo/nullplayer#851, 2026-11-30; (b), the
    preset name, closed as A61; (c) is row 146, (d) row 147). The deck's `MainDock` now follows its
    playlist site, its playlist key hides and shows that site (the deck shrinks to it, 415x288 for
    Crysis 2 Nanosuite), and an `EqFrame.xml` no dock site names is a window of its own that stands
    for the equalizer (130 of the 136 catalogue skins so made open it at AIMP 5.40's size). Left:
    Crysis's deck is 415x547 where AIMP 5.40's is 415x558, its playlist frame 11 px shorter;
    unmeasured which part.
28. **CyberLink PowerPlayer opens 6 px short** (live pass 2026-11-29; its tab row and playlist thumb
    have matched AIMP 5.40 since, the thumb on 2026-12-13): NullPlayer opens it 467 px tall, AIMP 5.40
    473, the 6 px short in its playlist area. **Done when** it matches an AIMP 5.40 capture.
149. **Windows Media Player 12 SB's library glow fades halfway** (split from row 28, 2026-12-18);
    no capture. **Done when** it matches an AIMP 5.40 capture.
110. **A4 opens 2 px shorter than AIMP's** (found by the A77 review, 2026-12-12). AIMP 5.40 opens A4
    at 428x516; NullPlayer's `naturalSize` gives 428x514 (the window 424x504). Why is not found.
    (Bliss Dark SMod's and Green meadow's 1 px was their split view's splitter, settled
    2026-12-16.) **Done when** A4's least is 428x516 and `testAnAutoHidePartAndASplitterSetTheLeastSize`
    updated.
61. **A library window's group pane and search box show the window's border texture** (Sento EQ
    fix, 2026-12-07). In the probe's render of FLAT DARK v2.1.2's `LibraryFrame`, nothing fills the
    group-tree pane or its search box, so the window texture shows through: black before, accent
    blue since an item's `State` picks its texture's frame (the border's active frame is solid
    blue, centre included). AIMP 5.40 fills both grey (51,51,51) and shows the blue only as a 1-px
    border (`out/review-896/fam/act3` captures, active and inactive). The live app hosts
    NullPlayer's browser there (A115, item 1), which may cover it. **Done when** the live
    FLAT DARK library shows no texture through the pane, as AIMP's capture does.
6. **Docking at run time:** `Dock`, `Undock` (a form into and out of the site that names it) and
   `Parent :=` (an item or control into another item) are followed (A13). Left: a form docked
   into a site other than its own (`Dock` with a site argument stops the script); not measured
   which of A4 3.2's layouts, Telos, Fantasy, M5 and Red Bias still need it.
7. **AIMP's own dialogs from a script** (the 2026-11-02 corpus survey): `ApplySkin` and
   `ExecuteColorPicker` finish as no-ops (a colour picker and switching to another AIMP skin by
   name). Measured: one skin uses each, Red Bias.

164. **While the Mini Player holds a playing video window, its Stop stops the audio engine, not the film**
    (PR #1061 CodeRabbit, 2026-12-18; traced in code, not captured). `hideDeck` orders the standalone
    Video Player out with the other windows (the maintainer's call: every window goes as for a minimize),
    and `WindowManager` treats a film whose window is hidden as inactive, so a skin's Stop (or any
    transport key) falls through to the audio engine while the film plays on. **Done when** with a local
    film playing in the Video Player, Minimize then the Mini Player's Stop stops the film, as the deck's
    Stop does with the window shown.
165. **A video window closed while the Mini Player holds it comes back empty with the deck** (PR #1061
    CodeRabbit, 2026-12-18; traced in code, not captured). The hold is released when a held window is
    shown again (`watchHeldWindows`), not when it closes: a video cast superseded by an audio cast
    unloads the film and closes the held window without showing it, and the deck's return (or a family
    switch's `releaseHeldWindows`) orders that empty player front. **Done when** a held window closed
    natively leaves the hold, and the deck's return after that sequence leaves the Video Player closed.
160. **A form placed above its master with margins stands 2 px off AIMP's** (2026-12-18, A124). AIMP
    5.40 puts Red House's `TrayControlFlow` (`Placement` 1, margins `0,1,0,1`) over the Mini
    Player's top edge by 1 px (bar 1069–1094, Mini Player from 1093, Wine points); NullPlayer leaves
    a 1-px gap (`AIMPSkin.Companion.origin`, `.above`: the bottom margin read as a gap), as it does
    for every form declared above the deck. Seen on Red House only; reach not measured. **Done
    when** the above rule is measured on a deck companion too and both stand as AIMP 5.40 puts them.
175. **AIMP 2 `.acs` Euphoria Lux's "Quick search" hint is in another face and inset** (2026-12-19,
    split from row 46). AIMP 5.40 draws the hint in Euphoria Lux v1.0 (`2026-12-11-corpus/EuphoriaLux v1.0.png`)
    as a non-antialiased 1 px-stroke face, colour 238 flat, its "Q" 3 px inside the box border. NullPlayer's
    (the Button-class `QuickSearch` caption, `drawKey`, `rect.minX + indent + 4`) is antialiased, colour 239,
    its "Q" 7 px in: about 4 px too far right. AIMP 2 `.acs` skins only; reach not re-measured. **Done when**
    the hint matches AIMP's antialiasing, colour and inset on Euphoria Lux v1.0 against that capture, and no
    other `drawKey` caption moves.

171. **The queue's name does not follow a server playlist, an `.m3u` opened by Finder or dropped on a window, a relaunch or an MCP save** (2026-12-19, found while closing row 166). (a) A server playlist played from the library (Plex, Subsonic, Jellyfin, Emby) shows "Default": the "Play and Replace Queue" verb replaces the queue with `loadTracks` in `TrackVerb.perform`, which clears the name, and the playable is not carried to it (`LibraryBrowserActions.resolver(for:)`, `LibraryPlayable.tracks()`). (b) An `.m3u` opened by Finder (`AppDelegate.application(_:openFiles:)`, and its pending-files path) replaces the queue with `loadTracks` and is not named. (c) An `.m3u` dropped on a window is appended (`PlaylistDrop.gather`, four drop handlers) and keeps the queue's name, or none; the maintainer has not said whether a drop names an empty queue. (d) The name is not kept across a relaunch (state restore uses `setPlaylistFiles`/`setPlaylistTracks`), and `MCPTools` saves (`PlaylistSaver.save`) do not name the queue. Measured on FUi (2026-12-19): an `.m3u` opened from the playlist menu shows its name, a Finder-style single-file open shows "Default", a save names the queue; not measured on screen: (a) to (d). **Done when** each path that replaces or saves the queue names it as the maintainer's 2026-12-18 decision says (a server playlist shows its title), with (c) decided by the maintainer, and a test that each path sets the name. Reach: every skin family's shared queue; only AIMP labels read it, and not the playlist tabs, where the queue's own says "Now Playing" since #1240.
172. **A spectrum draws as many columns as its `Peaks` says; AIMP draws as many as its width allows**
    (2026-12-19, seen closing 150). 50daysS v2.11's `[Spectrum]` says `Peaks=20`, but AIMP 5.40 draws 28
    columns across its 83 px: a 2-px bar and a 1-px gap each (pitch 3). NullPlayer draws 20
    (`AIMPSkinAIMP3.classSpectrum` reads `Peaks` as the count), so its bars are 3.2 px apart each way.
    220V AIO v1.0.0 (`Peaks=35`, 140 px, pitch 4) matches AIMP's count of 35 there, so the count looks
    like the width over the pitch, not `Peaks`: confirm on a third skin before changing the reader.
    Samples: 50daysS v2.11, 220V AIO v1.0.0 (both `pairs/2026-12-19-spectrum-peaks`). Corpus: not
    counted (no sweep).
198. **A segmented spectrum's solid peak picture draws a one-pixel line, unmeasured in AIMP** (left by the ZiX v3.6
    peak-line fix, 2026-12-23). With no `PeakColumnsSegmentation`, AIMP 5.40 draws a solid `PeakLimits` as a
    1-px line (ZiX v3.6, playing `03-funkorama.mp3`), and NullPlayer now does. Eight installed skins pair such
    a picture with a segmentation of 2 to 10 px (G.O.A.T. 3, Antares 10, kriterya b v3 for v410 2, Arctur b v5
    10, Fisher Studio Standard 5, koyna b23 10 among them), where AIMP may light a whole segment. Their opening
    pages in AIMP show no spectrum, so it was not seen. **Done when** one of them is captured in AIMP 5.40 with
    its spectrum showing and NullPlayer's peak is as thick.
79. **AIMP 2 (`.acs`) skins: EuphoriaLux opens taller than AIMP 5.40, and T-Black's list is a shade light**
    (ad-repo/nullplayer#1042; left open by A134, restored 2026-12-19). EuphoriaLux v1.0 opens 347 tall at
    1x, AIMP 5.40 310: 37 px too tall, not traced. T-Black NRJ SeReG@ v1.0.1's list paints `#7c7c7c`, its
    `PlaylistWallpaper.bmp`'s own pixel, where AIMP 5.40 paints `#696969` over the same wallpaper; not
    traced. **Done when** EuphoriaLux v1.0 opens at AIMP's 310 and T-Black's list reads `#696969`, both
    on the live app.

209. **Decks whose filling part locks its height still grow taller** (read from the skins' files landing #1382,
    2026-12-31; not checked in AIMP). In CYBERWAVE, Nexus and AIMP-Cassette an item that fills the main window
    (`laClient`: `liMain`'s `liMainContent`, `CommonContainer`'s `MainContainer`) says `AllowResizeByHeight` False.
    NullPlayer locks a main window only by an AIMP 3.0 root or, as LP needed, by a side panel in a deck of nothing
    else. Reading every lock at any depth is wrong: it would hold Arc, G.O.A.T. and Black Glass by one small part.
    **Done when** the three are dragged by the bottom edge in AIMP 5.40 and NullPlayer sizes them the same way.

191. **The Mini Player sizes from its right edge only, and by its start page's locks** (left by
    ad-repo/nullplayer#1161, 2026-12-22). AIMP 5.40 drags Analogue's and AimpModern's by the left edge
    (239 to 539, 596 to 746 wide); NullPlayer's forms size from the right and bottom edges
    (`AIMPSkinSizing.edges`). Its sides are locked as its start page says, whatever page shows:
    Analogue's `tcCoverArt` page locks neither side and still sizes only across. The least and most
    width AIMP allows are unmeasured. M5's did not widen for a drag at either edge in AIMP 5.40 (2026-12-31),
    though it opens at a saved width; NullPlayer's does. **Done when** the left edge sizes it, the page shown decides the
    locks, and both limits are measured in AIMP 5.40.

204. **A playlist saved to a server gets no tab until the source reloads** (review of #1240, 2026-12-25; read from
    code). `createPlaylist` in `SubsonicManager`, `JellyfinManager` and `EmbyManager`, `SubsonicManager.deletePlaylist`
    and `PlexManager.fetchPlaylists` set `cachedPlaylists` and post nothing, so `LibrarySourceObserver` never hears
    and the skin's playlist tabs keep the old list. A WMP skin's playlist chooser has the same gap and shares the
    observer, so a fix there changes both families and needs the maintainer's say. **Done when** each manager says
    its playlists changed, the tabs list a playlist just saved, and what WMP skins do about it is decided.

## P3 — not seen on a corpus skin, or unknown until AIMP 5.40 is captured

203. **Hit masks a skin names that NullPlayer does not read** (left by ad-repo/nullplayer#1242, 2026-12-24).
    A key or switch is hit on the frame its `.acs3` picture or AIMP 3.0 bitmap names
    (`AIMPSkinImage.namedHitFrame`). Three cases are left: (a) an `ASEIMG32`'s byte
    22 may be 2, not 0 or 1, and is read as naming none: 875 pictures, 140 of them buttons' or switches' by
    entry name, in the 134 `.acs3` skins of the lab's crawl its reader opens (Element 3.0 has 78 of the 140,
    Revoluted 19). It looks like "never hit": in AIMP 5.40 MMD3 Black Version v2.0's Shuffle and Repeat lamps
    (`Switch`, `Switch1`) neither light under the pointer nor switch when clicked, where NullPlayer's do.
    Buttons not tried, and Siren's `TextDisplay19` (a 0×0 picture, 2) did open its About page; (b) a slider's
    or knob's picture that names a frame is not hit by it (`selector()` reads only the markup's
    `HitTestMask`); (c) a key's markup `HitTestMask` (`AIMPSkinControl.hitTestMask`) is not read. (b) and (c)
    are not checked in AIMP.
    **Done when** a click is tried in AIMP 5.40 on one skin of each case, a button with 2 included, and
    NullPlayer's keys and sliders take it where AIMP's do.
190. **AndroEvolution's Mini Player restore key is titled "Main menu"** (ad-repo/nullplayer#1168,
    2026-12-22). Its `cmpButtonRestore` runs `TrayControl.MinimizedToTray` (the deck comes back) and has
    a `PopupMenu` of `pmMainMenu`, so its tooltip falls through to the menu's (`menuHints`, AIMP's
    `pmMainMenu.h`). AIMP 5.40's `english.lng` has no hint string for a `TrayControl` restore pin (it
    has `TCFixFloat` for `PinChildren` and `Form.*` for the main form's pins), so AIMP likely shows
    "Main menu" too; not hovered under Wine (the screen was in use). **Done when** the key is hovered
    in AIMP 5.40's Mini Player and NullPlayer's tooltip matches what it shows.
199. **Tabbed windows AIMP may size on one page stay fixed** (2026-12-23, seen fixing ZiX v3.6). A window sizes by
    its band on a page that locks neither side only where that page holds a `VisualDisplay`
    (`AIMPSkinIndex.Sizing.pagesLock`). Other windows with one page locking both sides and one locking neither,
    in a scan of the installed skins: Alchemy `About`, `TrayControlAlbumCover`; Analogue `InfoCard`, `VisualPlayer`;
    Element 3.0 v2.1 `Main_Cover`; CyberLink PowerPlayer `TOOLS`; Fraus `Splash`; metro_color_desktop `SettingsFrame`; MMD3_Rainbow `EqualizerFrame`, `ColorThemesFrame`. **Done when** two of
    them are dragged by their edges on each page in AIMP 5.40 and NullPlayer does the same.

18. **`laNone` measure vs layout** (CodeRabbit, fork review #6, C36): the measure stacks `laNone`
    items where the layout overlays them (`AIMPSkinAlignment`). Aligning the measure changes the
    natural and minimum size of every skin using `laNone`, so it needs a corpus render sweep first.
95. **A script docking the library leaves NullPlayer's library window open beside it** (left from
    PR #990's CodeRabbit round, 2026-12-11). The library surface follows the form's live dock state
    (A60), but nothing acts on the change: a script that docks the skin's library while NullPlayer's
    library window is open shows both, and one that undocks it hides the skin's without opening
    NullPlayer's. `dismissFallbackSurfacesTheSkinProvides` runs only on a skin switch. Seen by
    reading the code, not yet on a corpus skin. **Done when** a script's `Dock` of the library closes
    NullPlayer's library window, and its `Undock` of a shown library opens it, checked with a test
    skin whose script docks and undocks its library.
93. **A sizing drag during a script's refit falls back to the asynchronous draw** (left from PR #985,
    CodeRabbit, 2026-12-11). While a page or visibility refit is being measured (`refits.measuring`),
    `render(inPlace:)` returns early (`renderWaits`), so the window keeps its last size until the
    measure lands and the asynchronous frame follows. The frames are still never shown at a wrong
    size; only the per-event tracking of the drag is lost meanwhile. Closing it needs a choice: a
    synchronous refit measure on the drag path, or drawing mid-refit, which may show new content at
    the old size. Not yet seen on a corpus skin. **Done when** a skin whose scripts refit during a
    drag (a script that shows or hides an item on `OnResize`) tracks the pointer step by step, with
    `AIMP_RESIZE_TRACE` showing a drag step at each pointer size and no mismatch.
145. **A drag released before its handler answers can be lost** (K47; split from row 26,
    2026-12-18). Real, small; no corpus skin seen to lose one. **Done when** a release that lands
    before the handler answers is still delivered, checked with a test.
117. **Strikeout ignores a repointed font resource** (PR #1011 review, 2026-12-13). A control that
    inherits a font keeps that font's strikeout when a script repoints the resource to one with or
    without `fsStrikeOut` (`AIMPSkinFont.resolved(in:links:)`). No corpus skin is known to do it.
    **Done when** strikeout follows the resolved resource, a locally declared `Style` still winning.
121. **A form above or below the deck takes the deck's width** (left by A99, 2026-12-13): a synthetic
    form with `Placement` 3 under Arctur's 874-px deck opens 846x169 in AIMP 5.40 (the deck's width
    less the placement's side margins); NullPlayer opens it at its own width. A corpus case, not yet
    measured in AIMP (2026-12-22, #1157): AimpModern's Mini Player bar `TrayControlFlow` (`Placement` 1,
    margins `0,-2,0,-2`) opens 401x25, its texture's size, over its 596x25 Mini Player, where the skin's
    catalog screenshot shows it as wide as the Mini Player. Of the 209 skins with both forms sized, 201
    bars differ from their Mini Player's width (Ora Mulih v2.5's 413 under 860, Elabore's 150 under 310),
    so whether a Mini Player's child takes its width waits on AIMP 5.40 under Wine. **Done when** a
    corpus case is found and matched.
43. **Fixed page under a shared row client** (CodeRabbit round 9): `AIMPSkinWindowMeasure.fixedWidth(of:)`
    returns a fixed tab page's width (Bento's basic view) without checking for a shared row client
    above the page; a row form with two clients, one holding such a page, would be held to the
    page's width. No catalogue skin shows it (gate m31: no width change); fix with a regression test
    when a case can be checked against AIMP 5.40.
42. **A skin script can open the native file/URL dialogs or reveal the playing track in Finder
    without a fresh user action** (CodeRabbit round 9 advisory (a), 2026-11-30), where quit and
    clipboard writes need one ((c), a superseded load's error, closed as A48; (b) is row 148). Not
    seen in use. **Done when** the maintainer decides how far to go and those actions follow it.
148. **Installing AIMP skins is not atomic** (split from row 42 (b), 2026-12-18; CodeRabbit rounds 9
    and 12): installing publishes the validated copies one file at a time, so an interruption can
    leave a partial batch; removal takes a separate path and can overlap a replacement of the same
    catalogue name. Not seen in use. **Done when** a batch installs whole or not at all, and removal
    and replacement of one name cannot overlap.
169. **The #1065–#1067 render sweep left windows unchecked** (2026-12-18). Rendering the corpus on
    main before #1067 (`d761410a`) and on the three PRs' branches together changed 304 of 2,240 images in 241
    skins; every changed main window with a same-size AIMP 5.40 capture was judged by eye, and each
    moved toward AIMP. Not judged: 72 changed main windows with no same-size capture, every changed
    companion window, and 4 skins whose capture showed another page or a dialog. **Done when** those
    are judged against AIMP 5.40 (a capture of the same window), each difference logged as a row.

## P4 — users never see it: code quality, tests, tooling

202. **`AIMPSkinMainWindowController.swift` is 977 lines** (seen by #1238's review, 2026-12-24), so the next AIMP
    change that adds a concern there crosses CLAUDE.md's ~1,000-line limit. The candidate to move out first is
    `makeRuntime`, which wires the runtime's callbacks (`onStateChange`, `refreshPlayer`, `levels`,
    `onClockChange`, `onAction`). **Done when** the file is well under 1,000 lines with no change in behaviour.

180. **The playlist painter branches on whether a skin wrote its indents** (pre-PR review of the Soot
    fix, ad-repo/nullplayer#1040, 2026-12-20). `AIMPSkinPainter+Lists.drawGroupedRows` keys `headerTextX`,
    `headerSwitchX`, the lit row's start (`litFrom`), the right edge and the expand button's side on
    `ItemIndents`/`HeaderIndents` being nil and on `expandOnRight`. With no `HeaderIndents` the header's
    switch falls back to the row's switch column, so plain non-optional defaults would move headers.
    **Done when** `AIMPSkinControl.Playlist` resolves the columns once at markup time (the lit row's
    start a small enum) and the painter reads them with no nil checks, Soot, 4X and AIMPify drawing as
    they do now.
181. **A scripted item layout is rebuilt on every read** (same review). `AIMPSkinLayout.layout(of:)`
    runs `AIMPSkinItem.Layout.scripted` each time an item with script-set properties is asked about,
    per item per frame from the docking, measuring and `AutoHide` paths. Not measured as a cost. **Done
    when** a frame resolves each item's scripted layout once and passes it down, with a frame-cost
    measure on Soot's wide deck before and after.
182. **The probe measures its load and frame passes at the opening size** (CodeRabbit on #1102,
    2026-12-20). `AIMPRenderDumpTests` gives the main form a place at `AIMP_RENDER_SIZE` only for the
    `OnResize` pass; the load scripts, settles and `AIMP_RENDER_VISUALIZE` frames run with none, so a
    script's `ActualWidth`/`ActualHeight` there read the size the form opens at (Soot's large-cover
    room negative at 817x700). **Done when** every probe pass reads the rendered size, as the window's do.
183. **Scripted `Alignment` has no regression test of its own** (same review). The client share, the
    `AutoHide` exemption, the content measure and the window measure all read an item's scripted dock
    and room (`AIMPSkinLayout.layout(of:)`), checked only through Soot's wide-deck test. **Done when** a
    made-up skin pins each: a scripted `laClient` sharing the row, a bound client scripted `laLeft`
    hidden by its threshold, two bars scripted `laLeft` measured side by side.
179. **The skin's lyrics observer outlives UI teardown** (CodeRabbit's second pass on #1089,
    2026-12-19, not acted on in that PR's one review round). `AIMPSkinMainWindowController` removes its
    `LyricsProvider.answersForgotten` observer only in `deinit`; `ModeDependentWindow`'s contract asks
    observers to go in `prepareForUITeardown()`, as deinit can be delayed. Between the two, Search
    Online toggled in the Lyrics window runs `loadLyrics` on the torn-down controller and starts a
    lookup after teardown cancelled the last one. Not seen to misbehave. **Done when** teardown removes
    the observer and clears it, `deinit` keeping the removal as a fallback.
16. **Structural findings from review round 3** (deferred by the owner, listed in the
    AIMP PR's description): the window layer's frame feedback,
    clock and list interaction (A3–A8, A10); the index built from a half-built copy of itself (B1);
    one value command in one unit (B2, B3); typed property accessors and state records (B7, B9,
    B11–B14, B16); the legacy loader's string round trips and the script decoder (C2, C3); the
    layout's `Look`, key-frame rules, settle loops, raw geometry and painter boilerplate (C5–C11,
    C14, C15); and, from A103, the natural-size search, the AIMP 3.0
    translator's synthetic `SizeMinimal` and the list-growth loop still apart from the one measure.
    PR #1027's review (2026-12-16, verified) found four of these again: `load#3` (B1: controls built
    before `hold()` fills `byName`, so a control's name is never a declared one; a restyle now reads
    it as the load does), `layout#1` (the key-frame rules, 140 lines in `key()`; split out in A178), `layout#3` (the `opening` flag
    still threaded through `framedSize` after the `measure` split), `layout#12` (the
    natural-size ladder) and `paint#9` (the painter's 20-case dispatcher, done in A175); text in
    `docs/aimp/pr-1027-review/findings/`.
12. **Script leftovers from review round 2:** a script's `ExecuteAction` on a link
    (`AIMPSkinScript+Bindings.swift`, `perform`) is a second "what a link press does" beside
    `AIMPSkinControl+Input`'s `press`; a lamp's `Value = N` (`AIMPSkinControl.selectedPosition`)
    still reads the expression's text, where it could match the compiled tree as `AIMPSkinStep` does;
    animators that keep their own frame are stepped by the script engine (`Engine.visualize`)
    although no script owns them. (PR #1027's review's `win#20`, AIMP actions dispatched in four places, is still
    open: `AIMPSkinRuntime.perform` sends a window's action to the deck, and the deck's switch,
    `AIMPSkinAudioEngineHost.perform(_:window:)` and the menu closure in the window controller
    each still dispatch. A179 only cut the re-entry loop.)
8. **Code-quality follow-ups** (thermo-nuclear review, 2026-11-02; none blocks merge):
   - form names classified once: `AIMPFormRole` is case-sensitive AIMP names, while
     `AIMPSkinLoader.title(ofForm:)` and `Companion.placement` read skin-chosen names (`EQForm`);
   - round 2 left: a non-optional runtime for the skinned view.
138. **AIMP windows and the shared seams they use, follow-ups from PR #1027's review: the shared half** (2026-12-16,
    verified; `docs/aimp/pr-1027-review/findings/` `5-windows.md`, `0-pr-wide.md`; re-verified 2026-12-23, the AIMP-only
    findings closed as A179). Each fix left here changes code other skin families run, so it waits on the maintainer:
    `win#5` (`dismissFallbackSurfacesTheSkinProvides`' special cases), `win#6` (`SkinLibraryBrowseProviding` casts in
    `WindowManager`), `win#7` (defer-or-run repeated in `WindowManager` and `AppStateManager`), `win#8` (two overhangs,
    WMP's by a cast), `win#9` (AIMP docking reaches `WindowManager` members directly), `win#10` (`.aimp` arms across the
    family switches), `win#12` (`reloadSelectedSkin(switching:)`'s flag), `win#18` (the app menus built in the AIMP window
    controller, not `ContextMenuBuilder`), `win#23` (the Effects menu's pass-through and three SRS posts); `pr#7` (tags
    re-parsed per track start; `LibraryTrack.publisher` read only by AIMP), `pr#10` (`dockingFrame(of:)` through
    `WindowManager`), `pr#11` (AIMP's row padding and fill in the shared library browser), `pr#12` (allocation in
    `ModulationAudioUnit`'s render block), `pr#14` (`WaveformCacheService.cacheDescriptor` not reusable), `pr#16`
    (`MCPSkinLoad.isSkinRow` in the shared MCP menu scanner), `pr#17` (the recording types read `UserDefaults.standard`),
    `pr#20` (a third `submenuItem` in `LibraryBrowserActions`). **Done when** each is fixed or closed with a reason, with
    the maintainer's go-ahead for the families it touches. From row 139 (A174), needing shared code: `testA#1` (`PlaylistMenuBuilder`'s removal helpers read `WindowManager.shared.audioEngine`, so the AIMP playlist-menu tests share the process engine; the fix is an engine parameter there) and part of `testA#2` (`MenuActions.setSRSTruBassLevel` and `EQView` read that engine, so two host tests stay on it).
116. **`scripts/aimp_test_skin.py` robustness** (PR #1011 review, 2026-12-13). The test-skin tool
    writes a payload shared by several entries once per entry (an archive can pass the 1 GiB limit), unpacks
    into a folder that isn't empty (a stale `<entry>.png` then wins at `pack`), converts a `.png`
    stored in the skin to `ACLIMG32` on repack, drops text from a node with children or of
    whitespace only (`element_to_bxml`, the undocumented `__text` marker), and leaks file handles
    and names no Pillow requirement. **Done when** each is fixed or refused with a clear error, and
    a `--selftest` round-trips a corpus `.acs4`.
168. **PR #1064's tab row: one nil means two things** (review of #1064, 2026-12-19; read from code).
    `Tabs.rowOffsets` is nil both for a tab control with no `TabsOffset` and for an AIMP 3.0 tab,
    which `AIMPSkinAIMP3+Shape` has already placed by its `TabsOffset`; only a comment ties the two,
    so a later change passing that offset for an AIMP 3.0 tab would apply it twice. `row(in:)`'s doc
    says it is nil only when the offsets leave no room, but a row can be non-nil and lie wholly
    outside the control (`0,30,0,-40` on a 20-px control), where `drawTabs` draws nothing. And a
    `PlaylistTabs` tab with no picture now takes its fallback height (`min(height, 20)`) from the
    offset row, not the control (`AIMPSkinLayout.playlistTabs`; a `TabControl`'s `controlTabSize` uses a fixed 20).
    **Done when** the AIMP 3.0 case is its own value (not nil), the doc names the outside case, and
    the fallback height's source is chosen and tested.

185. **Delete leaves no row selected; AIMP 5.40 selects the row in its place** (review of #1062,
    2026-12-19). After Delete (or Remove Selected) AIMP 5.40 selects and focuses the row that moved
    into the removed one's place (4X All-in-One); NullPlayer's rebuild of the playlist chooses no
    row (`AIMPSkinRuntime.update`), and the menu's removals clear the selection first. **Done when**
    a removal leaves the row in the first removed one's place selected and focused, checked against
    AIMP on CT 107 for one row, several rows, and the last row.

206. **`AIMPSkinPlaylistTabsTests.testOpeningReplacesTheQueueWhichIsThatPlaylist` can abort its whole test process**
    (seen landing #1329 and #1330, 2026-12-29). XCTest stops with "multiple calls made to -[XCTestExpectation fulfill]
    for opening, then ended", and every class after it in that process goes unrun. Two of two runs with the suite's
    classes, sorted by name, dealt over six processes, where this class comes near the start of its own; it passes
    alone, and with the classes dealt over three. The second call comes from `SourcePlaylists.refresh`, through the
    `LibrarySourceObserver` that `follow()` starts. Which notification brings it isn't traced; `EmbyManager`
    loads its servers just before. Next: find it, then have the test wait for the state it wants, not one notification.

## Waiting on the maintainer (no code until decided)

98. **A tone knob's last 3 dB are clipped: AIMP's equalizer runs ±15 dB, NullPlayer's ±12** (the
    tone-control sweep, 2026-12-11, `AIMPToneControlTests`). The corpus's tone scripts write up to
    ±15 dB at a full turn (IZOT's `(Position − 60) · 2 / 8`), Fantasy's band keys clamp at ±15, and
    Himera's scale is marked ±15; NullPlayer's engine holds every band to ±12, so a knob's last
    fifth of travel changes nothing. The engine's range is shared by every family, so changing it is
    the maintainer's call. Related, unmeasured in sound: AIMP 5's even bands sit on NullPlayer's ten
    frequencies (Fantasy labels 31, 43, 63, 87… Hz), yet a script writing both bands of a pair
    averages the in-between one in. **Done when** the maintainer decides the range, and a full turn
    of IZOT's bass reaches what AIMP 5.40 saves for it.
78. **Bitrate is cut, not rounded: 352 kbps where AIMP shows 353.** `tone60.wav` is 22,050 Hz mono
    16-bit, 352.8 kbps; AIMP 5.40 writes `353 kbps` in every sample skin that shows it (the deck and
    the playlist's second line), NullPlayer `352`. NullPlayer's figure is `Track.bitrate`
    (`estimatedBitrateKbps`), which every skin family reads, so rounding there changes the other
    families too and needs the maintainer's say; rounding in the AIMP host alone does not.
    Corpus (*OCR*): `353` in 646 skins' AIMP captures. **Deferred** by the maintainer, 2026-12-11.
