# AIMP skin family — backlog

The only backlog for the AIMP skin family. Read `skills/aimp-skin-guide/SKILL.md` before picking
anything up; the family pattern is `skills/skin-subsystem-blueprint`.

- **Done** rows are numbered `A<n>` in the order they landed and moved, verbatim, to
  [`docs/aimp/backlog-archive.md`](../docs/aimp/backlog-archive.md); the next free number is
  kept in the archive.
- **Next** is ranked by how many corpus skins a row reaches, measured by the census
  (`reference/harness.md`); a row moves to the archive, numbered, in the change that closes it.

## Corpus survey (2026-11-02)

A locally collected copy of the aimp.ru PC-skins catalog (819 records; the downloader is kept outside the repository): 740 new skins
beside the 46 installed, plus 46 duplicates, 67 non-skin records, 3 RAR, 3 failed downloads.
By format: 175 `.acs4`, 169 `.acs3`, 168 AIMP 3.0 `.acs3` (`ACS3 02`), 67 `.acs5`, **166 `ACSP`**.

Load + script census of the 579 AIMP 3–5 skins (probe, no render): **508 load (88%)**, scripts
**3,044 of 3,250 run (93.7%)**. Its ranked gaps closed as A13–A17.

Re-census after A13–A19 (2026-11-03, all 745 crawled skins incl. AIMP 2): **742 load**, scripts
**3,489 of 3,489 run**. Left: Reloop RP-7000 GLD 4K (one 493-Mpx strip), JD_Vifaru (an 85,536-px
slider frame, AM0006), Dark Lagoon (ACSP version byte 0x20).

## Groupings

Open rows grouped into work blocks: each block shares one owning file or seam, one test pattern, or
one verification run, so its rows close together in one branch. A row sits in one block. Block 4 is cheap and independent; 8 and 9 each close on one
corpus render sweep for the whole batch, not one sweep per row.

3. **Player pins and gates** (`AIMPSkinHostState`, `AIMPSkinSource`, `AIMPSkinDataflow`): 96
   (`prvPlayerState.Action`).
4. **The search box** (`SearchEdit` painting): 101 (`clrNone` fill), 46 (placeholder), 142 (typed
   text over the caption). All on Soot, one capture.
5. **Library host** (`AIMPSkinLibraryHost`, `WindowManager`): 95 (script dock/undock), 89 (Find
   in Library), 61 (FLAT DARK panes), 20 (unfocused selection).
6. **Skin playlist** (`AIMPSkinState.Lists`, list painting): 80 (playing row highlight), 91 (reveal
   with headers), 79 (AIMP 2 playlists).
7. **Load-time script state** (`AIMPSkinScript.Engine.settle`, start pages): 11 (counters at load),
   45 (start page, counter order), 23 (a counter's first run), 9 (a form's `Visibility`), 82 (Soot's
   scheme). One rule for what runs as a skin loads; gate each variant on the same skin set.
8. **Layout measure and overrun** (`AIMPSkinAlignment`, `AIMPSkinSizing`, `NaturalSize`): 18, 43,
   28, 119–124. Every row is "no capture-matched window further from AIMP": land them together
   behind one sweep, run with the maintainer's go-ahead.
9. **Picture and painter rules** (`AIMPSkinCanvas`, `AIMPSkinPainter`, `AIMPSkinImage`): 114, 115,
   143.
10. **Docking and snapping** (`WindowManager`, gated on `.aimp`): 10 and 30 (snap by visible edge,
    one seam), 54, 57.
11. **First-run windows and skin-owned frames**: 83, 104, 48, 2, 3 (Soot's modern features).
12. **Script engine semantics** (`AIMPSkinScript+*`): 100, 12, 6, 5, 93, 7, 26, 144.
13. **Maintainer decisions, no code until decided**: 98 (±15 dB), 78 (bitrate rounding), 75 (no
    engine feature), 42, 24.
14. **Code quality, ridden along with the block that touches the file**: 8, 16.
15. **PR #1027's review, below S2** (S3 and S4, by area): 134 (script engine), 135 (loading),
    136 (layout and state), 137 (painting), 138 (windows and shared seams), 139 (tests). Ride along
    with the block that touches the file, as 14 does; the S1 and S2 findings are in
    `docs/aimp/pr-1027-review/`.

**One oracle session for the "unverified" half.** Rows whose next step is only an AIMP 5.40 capture
under Wine: 20, 27, 57, 96, 100, 104, 114, 115, 143, 144. Input (hover, click) reaches Wine only while
the Mac is unlocked.
Batch them into one shot list and one Wine run before starting blocks 5 and 6.

## Next

### Not ranked by reach (93–144)

These rows are not ranked by census reach: 93's, 95's and 100's reach is not measured; 96 is
what A63 left; 98 is what the tone-control sweep left; 101 was seen on Soot while closing A64; 104
is what the tooling rows (A65–A71) left; 107–110 are what A77 (A4's layouts) left; 114 and 115 are
what block 9 (A82–A96) left; 116–118 are what PR #1011's review left; 119–124 are what block 8
(A97–A104) left; 128 and 129 are what #1025's
CodeRabbit round left; 130 is what the Flo 4K fix left (131, also its, closed as A117); 132 and 133
are what A117 left; 134–139 are what PR #1027's review left below S2 (its S1 and S2 findings are in
`docs/aimp/pr-1027-review/`); 142 is what the pre-merge UI regression of PR #1027 left; 143 and
144 are what PR #1032 (panel `CoverFrame`, `HSVToColor` in 0–1) left.

93. **A sizing drag during a script's refit falls back to the asynchronous draw** (left from PR #985,
    CodeRabbit, 2026-12-11). While a page or visibility refit is being measured (`refits.measuring`),
    `render(inPlace:)` returns early (`renderWaits`), so the window keeps its last size until the
    measure lands and the asynchronous frame follows. The frames are still never shown at a wrong
    size; only the per-event tracking of the drag is lost meanwhile. Closing it needs a choice: a
    synchronous refit measure on the drag path, or drawing mid-refit, which may show new content at
    the old size. Not yet seen on a corpus skin. **Done when** a skin whose scripts refit during a
    drag (a script that shows or hides an item on `OnResize`) tracks the pointer step by step, with
    `AIMP_RESIZE_TRACE` showing a drag step at each pointer size and no mismatch.
95. **A script docking the library leaves NullPlayer's library window open beside it** (left from
    PR #990's CodeRabbit round, 2026-12-11). The library surface follows the form's live dock state
    (A60), but nothing acts on the change: a script that docks the skin's library while NullPlayer's
    library window is open shows both, and one that undocks it hides the skin's without opening
    NullPlayer's. `dismissFallbackSurfacesTheSkinProvides` runs only on a skin switch. Seen by
    reading the code, not yet on a corpus skin. **Done when** a script's `Dock` of the library closes
    NullPlayer's library window, and its `Undock` of a shown library opens it, checked with a test
    skin whose script docks and undocks its library.
96. **`prvPlayerState.Action` as a `Visibility` reads 0** (20 skins (53), left from A63). Golden Lady
    v1.0 shows its cover art and visualization displays while it is non-zero, AimpModern its tray
    seek bar; Akai GX-635D pins it to 0 by `Expression`. The 797-skin pairing (playing, no cover
    art, visualization off) shows no difference on Golden Lady, so what AIMP 5.40 reads there is
    unmeasured. **Done when** a skin gated by it is captured in AIMP 5.40 stopped and playing a
    track with cover art, and NullPlayer reads the pin as AIMP does.
98. **A tone knob's last 3 dB are clipped: AIMP's equalizer runs ±15 dB, NullPlayer's ±12** (the
    tone-control sweep, 2026-12-11, `AIMPToneControlTests`). The corpus's tone scripts write up to
    ±15 dB at a full turn (IZOT's `(Position − 60) · 2 / 8`), Fantasy's band keys clamp at ±15, and
    Himera's scale is marked ±15; NullPlayer's engine holds every band to ±12, so a knob's last
    fifth of travel changes nothing. The engine's range is shared by every family, so changing it is
    the maintainer's call. Related, unmeasured in sound: AIMP 5's even bands sit on NullPlayer's ten
    frequencies (Fantasy labels 31, 43, 63, 87… Hz), yet a script writing both bands of a pair
    averages the in-between one in. **Done when** the maintainer decides the range, and a full turn
    of IZOT's bass reaches what AIMP 5.40 saves for it.
100. **`Length` of a sparse array reads short** (the tone-control sweep, 2026-12-12). The script
    engine counts an array's set elements (`AIMPSkinScript+Builtins.swift`, `.length`), so an array
    declared `array[0..9]` with only some slots written reads its written count, where AIMP 5.40
    reads the declared bounds (unverified). Sirius-REM-228S fills every slot before it reads, so
    the sweep's 53 skins are unaffected; no corpus script is known to read a sparse array.
    **Done when** AIMP 5.40's `Length` of a part-filled array is measured under Wine and the engine
    keeps the declared bounds if AIMP reads them, or the row closes if a grep of the dumped
    corpus scripts finds no `Length` read of an array before every slot is set.
101. **Soot's quick-search box is a solid black block** (seen closing A64, 2026-12-12). Its
    `cafSearchEdit` (a `SearchEdit`, 250x50, bottom bar) names its `Color` by the resource ID
    `clrNone`. AIMP 5.40 under Wine (`AIMPOracle/pairs/2026-12-12-glass/Soot_0.png`, playing) draws
    the bar's grey through it with "Quick search" in it; NullPlayer fills the box black, (0,0,0)
    where AIMP has (125,125,125) and (235,235,235), in the 2026-12-11 pairing's capture and live
    alike. Reach not measured. **Done when** a `SearchEdit` whose `Color` is `clrNone` draws no fill,
    checked on Soot against that capture (the placeholder text is row 46).
104. **Euphoria_Lux_Compact's main window: AIMP's bar is 1096 pt wide, NullPlayer's 723** (seen
    closing A70, 2026-12-12, its first pairing). Both are 47 pt tall. AIMP's bar holds the deck's
    keys, an AIMP Compact logo and a strip of the playlist (its status line, `1 | 00:00:04:03 |
    9.24 MB`, and the group `test`); NullPlayer's holds the keys and a display panel (bitrate, time,
    spectrum) where AIMP's has neither. Unclassified: which of the skin's pages or docked forms AIMP
    opens in the bar is unread. **Done when** the skin's layout shows which page or form makes AIMP's
    width, and NullPlayer opens the bar as AIMP 5.40 does.
107. **A script's `SizeMinimal` on an item is not taken** (left from A77, 2026-12-12). A4's
    `Theme_Style` script sets `PlaylistLibraryDockSplitView`'s `SizeMinimal.Height` to 485 for its
    fourth layout (`Split Set 'SizeMinimal.Height' Split_MinHeight`); AIMP 5.40 then sizes the deck
    928x619, NullPlayer 928x444 (the library shorter, nothing cut off). Its `AlignmentMargins.Left`
    set on `PLS_LIB_DockSite` is not taken either. The bridge reads such a property as `.other` and
    the layout reads every item's sizes as written (`AIMPSkinItem.layout`). **Done when** A4's
    fourth layout sizes 928x619, as AIMP's does, from a hidden playlist through layouts 2, 3, 4.
108. **W8 Dark's least height is 605 px, AIMP's 650** (left from A77, 2026-12-12). AIMP 5.40 drags
    W8 Dark's deck no smaller than 1010x650 (and opens it there); NullPlayer's least, since A77,
    is 1010x605 (906 before, which held it far taller than AIMP). Why the 45 px is not found.
    **Done when** NullPlayer's least size for W8 Dark is 1010x650.
109. **A4's title line shows "Kevin MacLeod - Funkorama", AIMP's "Funkorama"** (seen pairing A4
    for A77, 2026-12-12, playing `03-funkorama.mp3`). In the compact player it fits; in the full
    player and the fourth layout it is cut to "Kevin MacLeod" or "Kevin MacLeod - F". AIMP's row
    under it shows the artist, so the line should be the title alone. Its template is not read yet.
    **Done when** A4's title line reads the track's title, as AIMP's does.
110. **A4 opens 2 px shorter than AIMP's** (found by the A77 review, 2026-12-12). AIMP 5.40 opens A4
    at 428x516; NullPlayer's `naturalSize` gives 428x514 (the window 424x504). Why is not found.
    (Bliss Dark SMod's and Green meadow's 1 px was their split view's splitter, settled
    2026-12-16.) **Done when** A4's least is 428x516 and `testAnAutoHidePartAndASplitterSetTheLeastSize`
    updated.
114. **Empty cover slots A86's rule leaves wrong** (2026-12-13). With no artwork:
    AIMPshield's slot shows, in AIMP 5.40, an olive plate with a small logo and no PRESS arrow,
    neither its frame 0 (a black plate with PRESS) nor the silver plate drawn before. Traced
    2026-12-13 to the skin's own keys over the slot, not the cover: `colormain`, `decalm`, `glassm`
    and `sharpm`, each four frames a position of its counter (28, 64, 48, 24 frames; modules 7, 16,
    12, 6). AIMP draws each at frame 4 × its `PositionDefault` (colormain 12, a white shield; decalm
    20, the olive camouflage and logo), the layers making its plate; NullPlayer reads them as a frame
    a position (`AIMPSkinLayout+Controls`, "AIMPshield's material overlays") and draws none. AyonPlayerBlack's
    "Album Art" card carries a gloss arc in AIMP that NullPlayer's opaque frame 0 now covers (at most
    23 levels); Comfortable New AIO frames its triangle in a dark vignette box NullPlayer does not
    draw. **Done when** each is traced to the skin's own pictures or to AIMP's.
115. **Span pictures in shorter rects, and tiled ones** (left by A83, 2026-12-13). On a synthetic skin
    (`scripts/aimp_test_skin.py`, `draw` flags 0) AIMP 5.40 tiles a tile-filled picture with spans at
    its own size, spans unused, and draws a span picture in a rect shorter than it at its own size
    from the near edge, past the far one. NullPlayer matched it after a change, but the corpus sweep
    went 36 renders farther from AIMP, 2 closer (CLN White, GPjuicysiyah and LUMINESCENCE from exact
    matches; RealPlayer 15, pulsar), so it was not kept. Corpus pictures mostly carry `draw` flags 1:
    the next step is the same synthetic pictures with flags 1.
116. **`scripts/aimp_test_skin.py` robustness** (PR #1011 review, 2026-12-13). The test-skin tool
    writes a payload shared by several entries once per entry (an archive can pass the 1 GiB limit), unpacks
    into a folder that isn't empty (a stale `<entry>.png` then wins at `pack`), converts a `.png`
    stored in the skin to `ACLIMG32` on repack, drops text from a node with children or of
    whitespace only (`element_to_bxml`, the undocumented `__text` marker), and leaks file handles
    and names no Pillow requirement. **Done when** each is fixed or refused with a clear error, and
    a `--selftest` round-trips a corpus `.acs4`.
117. **Strikeout ignores a repointed font resource** (PR #1011 review, 2026-12-13). A control that
    inherits a font keeps that font's strikeout when a script repoints the resource to one with or
    without `fsStrikeOut` (`AIMPSkinFont.resolved(in:links:)`). No corpus skin is known to do it.
    **Done when** strikeout follows the resolved resource, a locally declared `Style` still winning.
118. **A centred picture whose spans and margins both go unused** (PR #1011 review, 2026-12-13). A
    12×60 picture, fill centred, 5-px margins top and bottom, spans at rows 20 and 40, in a 30×150
    panel (a synthetic skin, `scripts/aimp_test_skin.py`): AIMP 5.40 draws it 12×150 at the panel's
    left edge, stretched whole down it (every band about 2.5×) and its own width across. NullPlayer
    centres it 12×60; stretching it whole (30×150) or keeping the nine-slice (bands of 5 rows) would
    be wrong too. **Done when** more shapes (fill stretch and tile, wider rects, columns twins) fix
    the rule, and NullPlayer draws it.
119. **PipBoy F4 and Gilly AIO heights** (left by A97, 2026-12-13): NullPlayer opens PipBoy F4
    v1.11 569 px tall (AIMP 5.40: 555) and Gilly AIO 632 (588), in the 2026-12-11 pairing. Cause
    unread. **Done when** both match their captures with no capture-matched window further off.
120. **Nesu Mulih's playlist under its display** (left by A98, 2026-12-13): AIMP 5.40 draws the
    `PlaylistFrame` over the deck's `Main` item (14,14 980x500); NullPlayer draws `Main` over the
    playlist. **Done when** the order matches the capture (`vcap/372-Nesu_Mulih_v2.69.acs3`).
121. **A form above or below the deck takes the deck's width** (left by A99, 2026-12-13): a synthetic
    form with `Placement` 3 under Arctur's 874-px deck opens 846x169 in AIMP 5.40 (the deck's width
    less the placement's side margins); NullPlayer opens it at its own width. No corpus skin seen to
    need it. **Done when** a corpus case is found and matched.
122. **Unsquareable opens 10 px narrow** (left by A100, 2026-12-13): NullPlayer opens its main window
    667 wide, AIMP 5.40 677. **Done when** the width matches.
123. **A main form's list grown past AIMP's** (found closing A104, 2026-12-13): AIMP Bento opens
    346x317 in AIMP 5.40, its list two rows deep, and 346x423 in NullPlayer, whose `NaturalSize`
    grows a list the main form holds by some rows (the rule cites Bento's all-in-one view); Big
    Bento v1.4 261 vs 430 in the pairing. EuphoriaLux v1.0 (310 vs 463) and Millenium v1.0 (353 vs
    423), AIMP 2 skins showing one row in AIMP, may be the same. Changing the growth moves every
    skin whose main form holds a list: **Done when** a corpus sweep, run with the maintainer's
    go-ahead, finds a rule that brings these to AIMP with no capture-matched window further off.
124. **AIMP's own `.acs5` conversions of older skins** (seen 2026-12-13): NullPlayer opens
    EuphoriaLux v1.0.acs5 at 370x177, Millenium v1.0.acs5 at 328x140 and Nesu Mulih's at 1008x1504,
    far from the originals; MMD3_Rainbow.acs5 shows no VisualizationFrame and a 381-px playlist
    (AIMP 383). AIMP 5.40's own rendering of the `.acs5` files is not captured. **Done when** each is
    captured in AIMP 5.40 and matched.
128. **A stopped deck's clock stands still** (CodeRabbit on #1025, 2026-12-15). Nothing refreshes the
    player snapshot while playback is stopped (the deck redraws on the engine's events), so a clock
    (`prvSystemTime.Time`) keeps the time it had when playback stopped, and its colons
    (`prvSystemTime.Flashing`, which blinks twice a second while playing, A114) stop blinking. A
    sleep timer's countdown does tick while stopped, since `SleepTimerManager` posts a change every
    second. Running the 30 fps clock for it was tried and dropped: it runs every skin script and
    meter while idle. 32 time displays in about 20 skins blink by the clock (TDA Sound System,
    AimpModern, Antares). **Done when** a stopped deck's clock advances each second and blinks
    twice a second, on a wake no costlier than `wakeForTimers`, checked on Glass_AIMP stopped.
129. **The ↑/↓ volume tooltips name keys the playlist takes** (CodeRabbit on #1025, 2026-12-15). A
    key running `acPlayerVolumeUp`/`Down` says "Volume + (↑)", but in a window that draws the skin
    playlist with a row selected, ↑ and ↓ move the selection (`AIMPSkinMainView.performKey`). A
    tooltip is made once per frame from the layout (`flow.hint`), which knows nothing of the
    selection. **Done when** those tooltips name the arrows only where they change the volume.
130. **`CurrentValue` in a link's `Expression` reads as nothing** (left by the Flo 4K Mode 2 and slip
    fix, 2026-12-14). 28 expressions in 17 installed skins read it (Flo 4K's `currentvalue+1`, Pioneer
    RT-707's and RT-909's `currentvalue+value`, Telos, Dark v1.7, A4, Soot…); `AIMPSkinExpression`
    has no such variable, so the expression gives nil and the link passes its source's value
    unshaped. Flo 4K's slip retract pushes 0 instead of 31: the bar comes back at once (its script
    steps it back from 31, a tick at a time, as its timer steps it out) and the counter rests at −2. **Done when** `CurrentValue` reads
    the target's own value where AIMP 5.40 is seen to, checked on Flo 4K's retract and one tape counter.
132. **Soot's settings window is shorter than AIMP's, its side pane's foot side by side** (left by
    A117, 2026-12-14). AIMP 5.40 (CT 107) shows it 727x648; what sets 648 is not measured. NullPlayer
    opens it 731x535, a scroll view counting at most 480 px (`AIMPSkinPolicy.scrollViewRoom`). And AIMP stacks the
    side pane's version line over its credits at the pane's foot (`liStVersion`, `liStAbout`, both
    `laClient` after an empty `laClient` filler); NullPlayer lays the three side by side (92 and 107 px
    wide), the credits cut to "Icons by ico…". **Done when** both are measured in AIMP 5.40 and
    NullPlayer draws them the same.
133. **A display sized to its lines draws a text of several as one** (left by the Soot settings fix,
    2026-12-16). A display that sizes its height to its text and does not wrap is measured by its
    text's lines (`AIMPSkinLayout+Controls`: the widest line, one line's height each), as Soot's hidden
    caption templates need; the painter draws its text on one line (`AIMPSkinPainter+Controls`), so a
    tag that holds a line break (a comment, lyrics) gets a box taller and narrower than what is drawn.
    Reach not measured; no gate skin shows one. **Done when** AIMP 5.40 is seen drawing such a tag in
    such a display, and NullPlayer measures and paints it the same, through one inset rule.

134. **Script engine follow-ups from PR #1027's review** (2026-12-16, each verified against the
    code at `71256c64`; the reviewers' text and file:line evidence are in `docs/aimp/pr-1027-review/findings/`, `1-script.md`,
    verdicts in `verified-ranked.tsv`). S3: `script#4` (a host `ask()` appended per call, then
    scanned: quadratic in one tick, about 1e8 comparisons). S4: `script#8`
    to `#12`. **Done when** each is fixed or closed with a reason.
135. **Loading and format-reader follow-ups from PR #1027's review** (2026-12-16, verified; `docs/aimp/pr-1027-review/findings/`
    `4-loading.md`). S3: `load#2` (a 64-frame AIMP 3.0 dock chain nests about 16K `item()` calls
    on the worker stack), `load#4` (`AIMPNode.descendants` copies at every level, called about six
    times a load), `load#6` (the reader chosen by a missing `AIMPMainForm.xml`, the decision
    repeated). S4: `load#5`, `#7`, `#9` to `#14`, `#16` to `#18`, and `load#15`'s smaller points
    (the non-zip import skips the extension check; `.inflatesPastDeclaredSize` maps to AM0002).
    `load#3` is row 16's B1. **Done when** each is fixed or closed with a reason.
136. **Layout, dataflow and state follow-ups from PR #1027's review** (2026-12-16, verified; `docs/aimp/pr-1027-review/findings/`
    `2-layout.md`). S3: `layout#3` (`opening` shared by two measure cases), `#5` (scattered depth
    guards, a literal `depth < 8` three times), `#7`, `#8` (the page-gate rule in three places, with
    different empty-gate answers), `#9`, `#10` (control ids made from `Int.min` and negatives),
    `#13` (`fittedSize` reads the current state, then lays out the start state, unexplained). S4:
    `layout#2`, `#4`, `#11`, `#14` to `#27`. `layout#1` and `#12` are row 16's key-frame rules and
    natural-size search. **Done when** each is fixed or closed with a reason.
137. **Painting follow-ups from PR #1027's review** (2026-12-16, verified; `docs/aimp/pr-1027-review/findings/` `3-painting.md`).
    S3: `paint#3` (a 4096-px spectrogram allocates 64 MB twice per frame), `paint#6` (a `bitz`
    stream reserves its declared 1 GB before inflating), `paint#12` (a font's size scales up to
    65535× from its tables, with only a floor). S4: `paint#8`, `#10`, `#11`, `#13` to `#21`.
    `paint#9` is row 16's painter boilerplate. **Done when** each is fixed or closed with a reason.
138. **AIMP windows and the shared seams they use, follow-ups from PR #1027's review** (2026-12-16,
    verified; `docs/aimp/pr-1027-review/findings/` `5-windows.md`, `0-pr-wide.md`). S3: `win#3` (a 30-line state `didSet`), `win#4`
    (action dispatch's `default` re-enters `perform`; no live loop today), `win#6`, `win#7`,
    `win#10`, `win#14` (refit state across two files), `win#15`, `win#17` (getters that refresh rows),
    `win#28` (`AIMPSkinSizing` loads `fixedWidth` from an empty state; intent unknown), `pr#7` (the
    playing file's tags re-parsed per track start; `LibraryTrack.publisher` read only by AIMP),
    `pr#10` (`dockingFrame(of:)` threaded through `WindowManager`), `pr#13` (waveform columns
    computed on main). S4: `win#5`, `#8`, `#9`, `#12`, `#13`, `#16`, `#18`, `#19`, `#21` to `#23`,
    `#25` to `#27`; `pr#8`, `#9`, `#11`, `#12`, `#14` to `#20`.
    `win#20` is row 12. `win#30` was wrong (the library lookup is synchronised). **Done when** each
    is fixed or closed with a reason.
139. **AIMP test-suite follow-ups from PR #1027's review** (2026-12-16, verified; `docs/aimp/pr-1027-review/findings/` `6-tests-a.md`,
    `7-tests-b-scripts.md`). S3: `testA#1`, `#2` (tests use the process's shared `AudioEngine`;
    verified **not** the running app's, so no user queue or audio is touched, but state couples
    tests), `testA#3` (a visible form window is minimized to the Dock on every run), `#5`, `#10`
    to `#17`, `#22`, `#28`, `#29`; `testB#6` to `#10`, `#12`, `#31`. S4: `testA#9`, `#18` to `#21`,
    `#23` to `#27`, `#30` to `#37`; `testB#13`, `#29`, `#30`, `#32`, `#36` to `#38`. The four tests
    that can pass when they should not are S2 (`docs/aimp/pr-1027-review/S2-high.md`). **Done when**
    each is fixed or closed with a reason.
142. **Soot's typed quick search is drawn over its "Quick search" caption** (PR #1027 UI regression,
    2026-12-16, `b3067cb9`). Click the box (`cpfSearchEdit`, 10,650 165x40), type "funk": the list
    narrows to one row as it should, but the box reads "funk" over the caption's "…ick search" (the
    window's field over the deck's painted caption, a capture 1.5 s after typing). The layout gives
    the box no text while `searchEditing` is the playlist (`AIMPSkinLayout+Controls`, `.search`), so
    either the flag is not set while the field types or the painted frame is not redrawn; not traced.
    Escape clears it and the caption is right again. Not S2-9's (that change touches only
    `setSearch`'s selection). **Done when** the box shows only the typed text while typing, captured
    on Soot.
143. **`CoverFrame` on classes other than cover art, visualizations and panels is not drawn** (left
    by PR #1032, 2026-12-17). 727 controls in 154 of the 788 installed skins name one ≥ 1: 522 text
    displays, 147 running lines, 41 buttons, and a few spectrograms, waveform displays, gauges,
    digit displays and sliders. NullPlayer draws only the frame the control shows, so a gloss or
    frame meant over its text or value is missing. What AIMP 5.40 draws for each class (over the
    text? over a button's pressed frame?) is not measured. **Done when** AIMP 5.40 is captured for a
    text display, a running line and a button with a `CoverFrame`, and NullPlayer draws each the same.
144. **DEFIX Hi-End's colour picker passes `HSLToColor` a hue of 0–1** (left by PR #1032, 2026-12-17).
    `ElCOLORPICKER` calls the built-in `HSLToColor(X / (ActualWidth - 1), 1, …)`; NullPlayer maps
    `HSLToColor` onto `HSVToColorA` (`AIMPSkinScript+Builtins`), which reads hue as 0–360 and the
    third argument as a value, not a lightness: the picker's colours likely differ from AIMP's (not
    captured). Himera, Retrix and
    Retrix2 define their own `HSLToColor` in-script and are not affected. **Done when** AIMP 5.40's
    built-in `HSLToColor` is measured (hue range, lightness) on DEFIX's picker and NullPlayer matches it.

### Measured by the static index (75)

Rows 75 onward are measured by the static feature index over the 797-skin corpus (`reference/harness.md`
§ *Corpus measurement*); each figure is skins (uses), and every name is a row of
`reference/function-map.md`, which has the rest (the `won't` rows: playlist tabs, AIMP's plugins).

75. **No NullPlayer feature to answer with** (no-ops, listed by reach for the day one lands): the
    library's sources and scan task (`prvMusicLibraryManager.*` 264; the browser shows its own),
    Last.fm (`prvScrobbler.*` 19). Bookmarks, A–B
    repeat and the audio converter have stand-ins now (the maintainer's assignment, 2026-12-11,
    `docs/aimp/control-assignments.md`): the playlist menu and Add to Queue, Repeat, Show in Finder.

### Measured against AIMP 5.40 (78–83, 89, 91)

Rows 77–85 come from pairing real AIMP 5.40 with NullPlayer, both playing `tone60.wav` for 10 s:
`scripts/aimp_visual_pair.sh` (`reference/harness.md` § *Pairing AIMP with NullPlayer*), first on a
50-skin sample, then on the whole 797-skin corpus (2026-12-11, `feature/aimp-corpus-pairing`;
sheets and `results.tsv` in `AIMPOracle/pairs/2026-12-11-corpus`; the statuses are the current
`aimp_visual_diff.py`'s on the saved listings and captures, as `results.tsv` predates its `no-main`
rule; Pure Black (пульсирующий TC) is scored against the music run its listing comes from).
Corpus: 706 paired, 46 `aimp-covered`, 26 `aimp-offscreen`, 11 `aimp-unaligned` and 2
`aimp-no-main` (A70), 6 not launched by NullPlayer (the
four deliberate limits, which AIMP opens, A69; Kibtech and Tunes `.acs3`, whose `.acs4` namesake
loads instead). Counts marked *OCR* are from Vision text recognition over every AIMP and NullPlayer
capture (`ocr-v2.tsv`, run one file per batch, counted by `ocr_counts.py`, both beside the run): a
floor, since small or stylised text is missed. The first `ocr.tsv`, kept beside them, has 286 lines
split by parallel workers sharing one file.

78. **Bitrate is cut, not rounded: 352 kbps where AIMP shows 353.** `tone60.wav` is 22,050 Hz mono
    16-bit, 352.8 kbps; AIMP 5.40 writes `353 kbps` in every sample skin that shows it (the deck and
    the playlist's second line), NullPlayer `352`. NullPlayer's figure is `Track.bitrate`
    (`estimatedBitrateKbps`), which every skin family reads, so rounding there changes the other
    families too and needs the maintainer's say; rounding in the AIMP host alone does not.
    Corpus (*OCR*): `353` in 646 skins' AIMP captures. **Deferred** by the maintainer, 2026-12-11.
79. **AIMP 2 (`.acs`) skins: AIMP 5.40 opens them, with group headers and two-line entries.**
    `AIMPSkinDialect.classicPlaylist` says AIMP 5.40 does not open an AIMP 2 skin and keeps one line
    a track; the oracle opened all 12 `.acs` skins of the sample (converting each to `.acs5` in
    `Profile/Skins`) and drew the group header (`test 1 / 1:00`) and the `WAV :: 22 kHz, …` second
    line. NullPlayer also paints the list body white (Dark night v1.0.1, Yellow v1.1) or grey
    (T-Black NRJ SeReG@ v1.0.1) where AIMP shows the skin's own dark list, and opens the window
    taller (2× px: Yellow 640 against 872, T-Black 594 against 830, EuphoriaLux v1.0 620 against
    926). Samples: those four. Corpus: AIMP 5.40 opened all 165 `.acs` skins; *OCR* reads the group
    header (`1 / 1:00`) in 107 and the `WAV ::` second line in 60; NullPlayer's main window is taller
    than AIMP's (by more than 8 px) in 117 of the 161 paired.
80. **The playing track's row and its group header are not highlighted.** AIMP 5.40 fills them in
    the skin's colours (CYBERWAVE's pink row, 4X's orange header, for granny V22's light-green row
    and red group title); NullPlayer draws both plain. Samples: CYBERWAVE, CYBERWAVE (Calibri Font),
    4X, for granny V22.
82. **Soot opens in its light scheme in AIMP, dark in NullPlayer.** The whole window: AIMP's is
    light grey and white, NullPlayer's near black. Soot is one of the 18 skins with a settings page;
    which setting picks the scheme, and its default, is unread. See also Earlier items 3.
    M5 does the same: AIMP 5.40 opens it light ("Use app settings"), NullPlayer dark (A89).
83. **The first-run windows differ.** Xion Default Skin v0.8.7: AIMP docks the Equalizer under the
    main window, NullPlayer the playlist. Akai GX-R60 & Akai AM-U11 & Speakers: AIMP shows the
    playlist inside the deck's frame (2428 × 952 at 2×), NullPlayer the deck alone (2428 × 540).
    Unclassified until the skin's own state for each is read. Corpus: AIMP's main window is 170 px
    or more taller than NullPlayer's, the width within 28 px, in 11 `.acs4` skins (Onkyo TA-2250 &
    Onkyo M-5030 & Speakers: the deck at the foot of a taller, see-through window; Kantaris: a
    visualization panel above the cover; also Sony TC-RX80 & …, Nakamichi BX Black, Teac V-3RX,
    Fisher Studio Standard, Dual C 846 & …, Onkyo TA-2066 & …, Akai GX-F90 & …, Vkontakte).
89. **Find in Music Library opens the library but does not select the playing track** (CodeRabbit
    on #979; `acPlayableFileFindInML` 13 skins, `acPlaylistFindInML` 1). The key opens the library
    (`WindowManager.showMediaLibrary`, `AIMPSkinAudioEngineHost+Assigned`) and stops there, so the
    playing track is not shown in it. The assignment is partly met (`docs/aimp/control-assignments.md`).
    **Done when** the library browser can be pointed at one track and the key does so, checked
    against AIMP 5.40 under Wine.
91. **Show Playing's scroll ignores group headers** (CodeRabbit on #979; 2026-12-11).
    `Lists.reveal` (`AIMPSkinState.swift`) places the playing row with the viewport's visible row
    count, so a group header above it can leave the row mostly hidden (32-px rows, a 26-px header,
    a 128-px viewport: 6 px of the row shows). Keyboard movement uses the same approximation.
    **Done when** placement uses the destination's row and header heights, for both.

### Earlier items

2. **The skin's own info and lyrics frames**: they open NullPlayer's windows. Measured (forms never
   opened): `QFI`, `TrayControl` and `DropWheel` 434 skins each, `TrayControlFlow` 212,
   `LyricsFrame` 114, `VisualizationFrame` 47, `InfoFrame` 25 (`function-map.md`, `form` rows). TC-MR2's skin-drawn
   `Menu` popup likewise. Playlist and library windows are done (A12; the library is NullPlayer's
   browser since review round 4); left there: bookmarks, the playlist manager, several playlists.
3. **Modern skins** (Soot): `AutoHide`, `LayoutSplitView`, `BlurredGlass`, colouration.
5. **Scripts moving controls** (`PlaceInfo.Margins.*`: Technics' music-light lamps shuffle,
   speakers' `MagnetRectOffsets`), `RunningLine` scrolling.
6. **Docking at run time:** `Dock`, `Undock` (a form into and out of the site that names it) and
   `Parent :=` (an item or control into another item) are followed (A13). Left: a form docked
   into a site other than its own (`Dock` with a site argument stops the script); not measured
   which of A4 3.2's layouts, Telos, Fantasy, M5 and Red Bias still need it.
7. **Corpus gaps** (`Corpus survey` above): AIMP's own dialogs (`ApplySkin` and
   `ExecuteColorPicker` finish as no-ops: a colour picker and switching to another AIMP skin by name).
   Measured: one skin uses each, Red Bias.
 8. **Code-quality follow-ups** (thermo-nuclear review, 2026-11-02; none blocks merge):
    - form names classified once: `AIMPFormRole` is case-sensitive AIMP names, while
      `AIMPSkinLoader.title(ofForm:)` and `Companion.placement` read skin-chosen names (`EQForm`);
    - round 2 left: a non-optional runtime for the skinned view.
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
    although no script owns them. PR #1027's review (verified, `win#20`): AIMP actions are dispatched
    in four places (`AIMPSkinAudioEngineHost.perform`, `+Assigned`, `AIMPSkinMainView+Mouse`,
    `AIMPSkinRuntime`); one dispatch keyed by performer would hold them.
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
    it as the load does), `layout#1` (the key-frame rules, 140 lines in `key()`), `layout#12` (the
    natural-size ladder) and `paint#9` (the painter's 20-case dispatcher); text in
    `docs/aimp/pr-1027-review/findings/`.

18. **`laNone` measure vs layout** (CodeRabbit, fork review #6, C36): the measure stacks `laNone`
    items where the layout overlays them (`AIMPSkinAlignment`). Aligning the measure changes the
    natural and minimum size of every skin using `laNone`, so it needs a corpus render sweep first.
20. **Unfocused list selection in AIMP mode:** the embedded library dims its selection while its
    window is not key, upstream's rule for every family but `.wal` (`UnfocusedSelection`). Whether
    AIMP 5.40 greys an unfocused selection is not yet checked under Wine; if it does not, `.aimp`
    joins `.winampModern` there.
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
28. **CyberLink PowerPlayer leftovers** (live pass 2026-11-29; its tab row and playlist thumb have
    matched AIMP 5.40 since, the thumb on 2026-12-13): NullPlayer opens it 467 px tall, AIMP 5.40 473,
    the 6 px short in its playlist area. Windows Media Player 12 SB's library glow fades halfway
    (stretch rows); no capture. **Done when** both match an AIMP 5.40 capture.
30. **Snapping and docking by the skin's visible edge** (A4 3.2, live pass 2026-11-29): a form's
    window holds the soft shadow its skin draws round it (A4: 12 px, alpha ≤ 11), so two forms
    snapped frame to frame stand ~24 px apart. AIMP 5.40 under Wine snaps by the visible edge: A4's
    Skin Settings form snapped flush to the main form, their windows overlapping 24 px, and to the
    screen edge at x = -12; AIMP Win7's window at -13 on the left and 17 px past the right edge,
    its frame line (alpha ≥ ~200, not its first pixel ≥ 128). 101 of 366 windows the installed
    corpus renders have ≥ 4 px of such margin on every side. Needs `WindowManager` to snap, dock,
    group and place by a window's visible frame (`AIMPSkinMainView`'s insets, measured as
    `refreshSizingBounds` measures the right and bottom), gated on `.aimp`; row 10 is the same seam.
42. **CodeRabbit round 9 advisories** (2026-11-30, no code change yet): (a) a skin script can open
    the native file/URL dialogs or reveal the playing track in Finder without a fresh user action,
    where quit and clipboard writes need one; (b) installing AIMP skins publishes the validated
    copies one file at a time, so an interruption can leave a partial batch ((c), a superseded load's
    error, closed as A48). Each needs a
    decision on how far to go; none seen in use. CodeRabbit round 12 adds: removal takes a separate
    path and can overlap a replacement of the same catalogue name.
43. **Fixed page under a shared row client** (CodeRabbit round 9): `AIMPSkinWindowMeasure.fixedWidth(of:)`
    returns a fixed tab page's width (Bento's basic view) without checking for a shared row client
    above the page; a row form with two clients, one holding such a page, would be held to the
    page's width. No catalogue skin shows it (gate m31: no width change); fix with a regression test
    when a case can be checked against AIMP 5.40.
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
48. **AIMP 3.0 deck surfaces, leftovers** (ad-repo/nullplayer#851, 2026-11-30). The deck's `MainDock`
    now follows its playlist site, its playlist key hides and shows that site (the deck shrinks to
    it, 415x288 for Crysis 2 Nanosuite), and an `EqFrame.xml` no dock site names is a window of its
    own that stands for the equalizer (130 of the 136 catalogue skins so made open it at AIMP 5.40's
    size). Left: (a) Crysis's deck is 415x547 where AIMP 5.40's is 415x558, its playlist frame 11 px
    shorter; unmeasured which part. ((b), the preset name, closed as A61.) (c) Alice / Alice Clean, Amazonite (and
    its run-string variant) and ALFA Evolution: AIMP 5.40 opens their equalizer window as a 10-19 px
    strip, NullPlayer at its full layout (54-138 px); something in their `EqFrame.xml` starts hidden.
    (d) An AIMP 3.0 skin's equalizer docked in an `EqualizerFrame` site (35 catalogue skins) is
    unchanged: its key still opens NullPlayer's equalizer.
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
57. **Windows docked to the right of a main form that changes width** (#879 review, 2026-12-03). A
    fixed main form now narrows and widens with its docked forms (Himera: 1261 ↔ 907 as its playlist
    key closes and opens the docked playlist), and a sizable one with its pages (Bento's views), but
    `WindowManager` carries only the windows docked below a form that resizes in place
    (`carryWindowsDockedBelow`): a window snapped to the right edge keeps its place, leaving a gap
    or being overlapped. Not yet seen in AIMP 5.40. **Done when** Himera with a window snapped to its
    right edge is checked in AIMP 5.40 under Wine, and NullPlayer moves that window as AIMP does.
61. **A library window's group pane and search box show the window's border texture** (Sento EQ
    fix, 2026-12-07). In the probe's render of FLAT DARK v2.1.2's `LibraryFrame`, nothing fills the
    group-tree pane or its search box, so the window texture shows through: black before, accent
    blue since an item's `State` picks its texture's frame (the border's active frame is solid
    blue, centre included). AIMP 5.40 fills both grey (51,51,51) and shows the blue only as a 1-px
    border (`out/review-896/fam/act3` captures, active and inactive). The live app hosts
    NullPlayer's browser there (A115, item 1), which may cover it. **Done when** the live
    FLAT DARK library shows no texture through the pane, as AIMP's capture does.
