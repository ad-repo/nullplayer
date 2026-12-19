# AIMP skin family — backlog

The only backlog for the AIMP skin family. Read `skills/aimp-skin-guide/SKILL.md` before picking
anything up; the family pattern is `skills/skin-subsystem-blueprint`.

- **Open rows** keep their number for life (code, tests and docs cite them); the next free one is
  **178**. A row sits in one tier, ranked first by what a user sees, then by corpus reach.
- **Done** rows are numbered `A<n>` in the order they landed and moved, verbatim, to
  [`docs/aimp/backlog-archive.md`](../docs/aimp/backlog-archive.md) in the change that closes them;
  the next free `A` number is kept there.
- **Evidence sources** — *corpus*: the census and the static feature index
  (`reference/harness.md` § *Corpus measurement*); *pairing* or *2026-12-11 pairing*: AIMP 5.40 and
  NullPlayer both playing `tone60.wav` over the 797-skin corpus (`AIMPOracle/pairs/2026-12-11-corpus`,
  `reference/harness.md` § *Pairing AIMP with NullPlayer*); *OCR*: Vision text over those captures, a
  floor; PR #1027's review findings: `docs/aimp/pr-1027-review/findings/`.
- **Wine shot list.** Rows whose next step is only an AIMP 5.40 capture under Wine: 20, 23, 27, 57,
  96, 100, 104, 114, 115, 124, 132, 133, 143, 144, 157, 161, 177. Batch them into one Wine run
  (input reaches Wine only while the Mac is unlocked).
- Rows 8, 12, 16 and 134–139 ride along with whatever change touches their file.

## P1 — users see it: many skins or a flagship skin

150. **A spectrum's peak lines do not hold before they fall** (ad-repo/nullplayer#1047, #1049; 2026-12-18;
    narrowed 2026-12-19). Drawn now: one skin pixel over each bar, in `PeakColor`, none where
    `DisablePeaks=1` (`AIMPSkinPainter.drawSpectrum`; the fall is `AIMPSkinPainter.peakFall`, eased by
    the gauge seam). AIMP 5.40 playing `01-hackbeat.mp3` (`AIMPOracle/pairs/2026-12-19-spectrum-peaks`,
    captures at about 7 a second): on 50daysS v2.11 a detached peak falls 32 px a second (336 steps),
    on 220V AIO v1.0.0 24 (13 steps), and it stays still about 0.15 to 0.3 s after its bar drops
    before it falls. NullPlayer falls at 28 px a second with no hold, so the
    hold is the open part. **Done when** a peak holds for AIMP's time before it falls, measured on
    50daysS v2.11 and 220V AIO v1.0.0 with a capture at 20 fps or more, and 7themes' `.acs4` peaks are
    checked on screen (the offscreen render draws no peak: its gauges are the window's).
    **Status (aimp-150-spectrum-peaks, 2026-12-19; still open):** measured at 60 fps (screen capture of the
    spectrum, `reference/harness.md` § *Fast capture*; the old 7-fps captures aliased the hold to 0.15 s).
    AIMP 5.40 under Wine, `01-hackbeat.mp3`: 50daysS v2.11 and 220V AIO v1.0.0 both fall 33 px a second
    (clean falls, 32 and 99 runs) and a peak line is 1 px thick; the hold, from the last frame a peak was
    reached to its first fall, is 0.05 s median on 50daysS (220V's is biased low by the cap approximation).
    Set: `peakFall` 33 px/s, `peakHold` 0.02 s (NullPlayer's capture of 50daysS then gives a 0.050 s median
    hold against AIMP's 0.050; its fall is 30 px/s, a whole-pixel step per 1/30 s tick). **New in this
    change:** `DisablePeaks=True` (the XML layouts' spelling, e.g. Albedo, AimpPotPlayer v3.00, 124 values in
    the corpus's `.acs3`) drew peaks in NullPlayer; the readers now treat it as 1 (`Spectrum.peaksDisabled`),
    and AIMP 5.40's Albedo still capture has none (one frame). **Open:** the 7themes check. Its `SpectrumDisplay`
    draws segmented bars and NullPlayer draws no peak line there (its `PeakColor` reads as 0, nothing at the
    bar tops); whether AIMP 5.40 draws one (its `PeakColumns` picture, `SpectrumDisplay.PeakColumns.img`) is
    not captured. `PeakLimits` is an ACLIMG32 picture of 3 x 5 bound to each `SpectrumDisplay` beside
    `PeakColumns`, not read by NullPlayer; what it does is not measured. The row is not closed.
80. **The playing track's row and its group header are not highlighted.** AIMP 5.40 fills them in
    the skin's colours (CYBERWAVE's pink row, 4X's orange header, for granny V22's light-green row
    and red group title); NullPlayer draws both plain. Samples: CYBERWAVE, CYBERWAVE (Calibri Font),
    4X, for granny V22. Reported again for 4X (All-In-One) in ad-repo/nullplayer#1042.
79. **AIMP 2 (`.acs`) skins: the window opens taller than AIMP 5.40's, and T-Black's list is a shade light.**
    Narrowed by A130 (the group headers, the two-line entries and the list body's colour are done). What
    is left: the window opens taller than AIMP 5.40 does (2× px: Yellow v1.1 640 against 872, T-Black
    NRJ SeReG@ v1.0.1 594 against 830, EuphoriaLux v1.0 620 against 926; the harness's 1× Yellow opens at
    349×436, not re-measured against AIMP's). The cause is not traced: its height is unchanged by A130.
    T-Black's list paints `#7c7c7c`, its `PlaylistWallpaper.bmp`'s own pixel, where AIMP 5.40 paints
    `#696969` over the same wallpaper; the cause is not traced either. Samples: Yellow v1.1, T-Black NRJ
    SeReG@ v1.0.1, EuphoriaLux v1.0. Reach not re-measured in this change.
101. **Soot's quick-search box is a solid black block** (seen closing A64, 2026-12-12). Its
    `cafSearchEdit` (a `SearchEdit`, 250x50, bottom bar) names its `Color` by the resource ID
    `clrNone`. AIMP 5.40 under Wine (`AIMPOracle/pairs/2026-12-12-glass/Soot_0.png`, playing) draws
    the bar's grey through it with "Quick search" in it; NullPlayer fills the box black, (0,0,0)
    where AIMP has (125,125,125) and (235,235,235), in the 2026-12-11 pairing's capture and live
    alike. Reach not measured. **Done when** a `SearchEdit` whose `Color` is `clrNone` draws no fill,
    checked on Soot against that capture (the placeholder text is A132).
142. **Soot's typed quick search is drawn over its "Quick search" caption** (PR #1027 UI regression,
    2026-12-16, `b3067cb9`). Click the box (`cpfSearchEdit`, 10,650 165x40), type "funk": the list
    narrows to one row as it should, but the box reads "funk" over the caption's "…ick search" (the
    window's field over the deck's painted caption, a capture 1.5 s after typing). The layout gives
    the box no text while `searchEditing` is the playlist (`AIMPSkinLayout+Controls`, `.search`), so
    either the flag is not set while the field types or the painted frame is not redrawn; not traced.
    Escape clears it and the caption is right again. Not S2-9's (that change touches only
    `setSearch`'s selection). **Done when** the box shows only the typed text while typing, captured
    on Soot.
82. **Soot opens in its light scheme in AIMP, dark in NullPlayer.** The whole window: AIMP's is
    light grey and white, NullPlayer's near black. Soot is one of the 18 skins with a settings page;
    which setting picks the scheme, and its default, is unread.
    M5 does the same: AIMP 5.40 opens it light ("Use app settings"), NullPlayer dark (A89).
132. **Soot's settings window is shorter than AIMP's, its side pane's foot side by side** (left by
    A117, 2026-12-14). AIMP 5.40 (CT 107) shows it 727x648; what sets 648 is not measured. NullPlayer
    opens it 731x535, a scroll view counting at most 480 px (`AIMPSkinPolicy.scrollViewRoom`). And AIMP stacks the
    side pane's version line over its credits at the pane's foot (`liStVersion`, `liStAbout`, both
    `laClient` after an empty `laClient` filler); NullPlayer lays the three side by side (92 and 107 px
    wide), the credits cut to "Icons by ico…". **Done when** both are measured in AIMP 5.40 and
    NullPlayer draws them the same.
128. **A stopped deck's clock stands still** (CodeRabbit on #1025, 2026-12-15). Nothing refreshes the
    player snapshot while playback is stopped (the deck redraws on the engine's events), so a clock
    (`prvSystemTime.Time`) keeps the time it had when playback stopped, and its colons
    (`prvSystemTime.Flashing`, which blinks twice a second while playing, A114) stop blinking. A
    sleep timer's countdown does tick while stopped, since `SleepTimerManager` posts a change every
    second. Running the 30 fps clock for it was tried and dropped: it runs every skin script and
    meter while idle. 32 time displays in about 20 skins blink by the clock (TDA Sound System,
    AimpModern, Antares). **Done when** a stopped deck's clock advances each second and blinks
    twice a second, on a wake no costlier than `wakeForTimers`, checked on Glass_AIMP stopped.
130. **`CurrentValue` in a link's `Expression` reads as nothing** (left by the Flo 4K Mode 2 and slip
    fix, 2026-12-14). 28 expressions in 17 installed skins read it (Flo 4K's `currentvalue+1`, Pioneer
    RT-707's and RT-909's `currentvalue+value`, Telos, Dark v1.7, A4, Soot…); `AIMPSkinExpression`
    has no such variable, so the expression gives nil and the link passes its source's value
    unshaped. Flo 4K's slip retract pushes 0 instead of 31: the bar comes back at once (its script
    steps it back from 31, a tick at a time, as its timer steps it out) and the counter rests at −2. **Done when** `CurrentValue` reads
    the target's own value where AIMP 5.40 is seen to, checked on Flo 4K's retract and one tape counter.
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
    `Segoe UI Semibold`, none of them shipping it. Row 156 is the same seam. **Done when** an
    unshipped Semibold face draws the system face at semibold weight, checked on FUi against the
    pairing, and a shipped Semibold file draws as before.

## P2 — users see it: a few skins, or a less common action

2. **The skin's own info and lyrics frames**: they open NullPlayer's windows. Measured (forms never
   opened): `QFI` and `DropWheel` 434 skins each,
   `LyricsFrame` 114, `VisualizationFrame` 47, `InfoFrame` 25 (`function-map.md`, `form` rows). TC-MR2's skin-drawn
   `Menu` popup likewise. Playlist and library windows are done (A12; the library is NullPlayer's
   browser since review round 4); left there: bookmarks, the playlist manager, several playlists.
   `TrayControl`, the Mini Player, and its children (`TrayControlFlow` 212) open (A124).
152. **The playlist runs past the window's sides** (ad-repo/nullplayer#1048, #1051; 2026-12-18). In
    the 2026-12-11 pairing A simple series' group header row starts left of the window's frame and
    runs past its right edge over the scroll bar's place, where AIMP 5.40 keeps it inside the frame;
    NullPlayer's window is also shorter there (AIMP shows the entry under the header, NullPlayer
    only the header). aero_style's list runs to the right frame, where AIMP's stops at its scroll bar
    (row 153). **Done when** both lists sit inside the bounds AIMP 5.40 gives them in the pairing.
153. **An AIMP 3.0 playlist's scroll bar is missing, and its arrow keys are never drawn**
    (ad-repo/nullplayer#1051, 2026-12-18). aero_style ships `PlaylistScroll_up` and
    `PlaylistScroll_down` (four frames each) beside `PlaylistScroll` and its thumb; with one entry
    AIMP 5.40 draws the bar with both arrows (2026-12-11 pairing), NullPlayer no bar at all. The
    reader takes only `PlaylistScroll` and `PlaylistScroll_thumb` (`AIMPSkinAIMP3+Objects`). Reach not
    measured. **Done when** aero_style's bar and arrows match the pairing and the arrows scroll.
154. **220V AIO's running line shows past its left end, beside the green lamp**
    (ad-repo/nullplayer#1049, 2026-12-18). Its `[Infobar]` starts 90 px in (`PlaceMargins=90,13,89,11`),
    right of the lamp; in the 2026-12-11 pairing AIMP 5.40 shows the text only there, NullPlayer also
    shows the scrolled text's tail left of the lamp ("ɔs, ●"). The reporter's fade before the lamp
    may be row 143's `CoverFrame`; not read. **Done when** the line stays inside its box as AIMP's does.
155. **7themes draws a small "AIMP" over its logo** (ad-repo/nullplayer#1043, 2026-12-18). In the
    2026-12-11 pairing NullPlayer draws a few-pixel "AIMP" just left of the logo's A; AIMP 5.40 draws
    nothing there. The control is not traced. **Done when** it is traced and drawn as AIMP's.
156. **A face neither the Mac nor the skin has falls back larger than AIMP's**
    (ad-repo/nullplayer#1051, 2026-12-18). aero_style sets its playlist in Calibri 13 and 15
    (`[Playlist]`), which is not on this Mac, so `AIMPSkinFonts` draws the Mac's system face; its
    entries are visibly larger than AIMP 5.40's in the 2026-12-11 pairing. Wine has no Calibri either,
    so which face AIMP drew there is not read. Corpus: 25 skins ask for Calibri;
    other unshipped faces not counted. **Done when** the fallback's size
    matches AIMP 5.40's on aero_style. (4CarPC's `Molot`, ad-repo/nullplayer#1041, is a face the skin
    does not ship; AIMP falls back too.)
170. **A named Windows monospace face the Mac lacks falls back to a Mac monospace face** (ad-repo/nullplayer#1054,
    2026-12-18). CMD v1.2 (`cmd.acs3`) sets its playlist (`[Playlist]`), its tabs (`[TabCtrl]`), the
    info bar, the quick search, the playlist's size, length and count labels, the quick file info and
    the equalizer's preset name (`[DSPBox]`) in Lucida Console, which every Windows has and macOS does
    not. `AIMPSkinFonts.face` then draws the Mac's proportional system face (its fallback has no
    monospace branch). The sections are read from the skin's `main.ini`, dumped with `AIMP_DUMP_FILES`
    (UTF-16). The 2026-12-11 pairing (`cmd.png`) shows AIMP 5.40's playlist in a sans under
    Wine, which has no Lucida Console either, so it does not show what Windows draws. Scope against
    **B131** (`WasabiTextMetrics.swift`, `substituteFont`): B131 removed a monospaced fallback for
    *unresolved* names, because GDI does not substitute a monospaced face and 25 of the 73 `.wal` corpus skins
    drew in one by accident. This row does not revive that. It maps only a *named* Windows monospace
    family (Lucida Console, Consolas; both already listed in `AIMPSkinFonts.windowsBold`) to a Mac
    monospace face, a family the skin asked for by name. An unresolved name keeps B131's proportional
    fallback. Same seam as row 156; this row is about the face's kind, that one about its size. Land
    after row 156 (both edit `AIMPSkinFonts.face`). Tier is provisional: only CMD is seen, and reach is
    not measured (count corpus skins naming Lucida Console or Consolas before tiering). The Mac has
    Courier New. **Done when** a named Lucida Console or Consolas draws a Mac monospace face, an
    unresolved name still draws the proportional one, and CMD's playlist and preset name are
    fixed-width as in the skin's catalogue preview (attached to #1054).
151. **The focused playlist entry's dotted outline is not drawn** (ad-repo/nullplayer#1042,
    2026-12-18). In the 2026-12-11 pairing AIMP 5.40 draws a dotted rectangle round the focused entry,
    both its lines, in 4X (All-In-One) (orange), 220V AIO v1.0.0 and aero_style; NullPlayer draws
    none. Where its colour comes from is not read. **Done when** NullPlayer draws it round the focused
    entry in AIMP's colour, checked on those three against the pairing.
143. **`CoverFrame` on classes other than cover art, visualizations and panels is not drawn** (left
    by PR #1032, 2026-12-17). 727 controls in 154 of the 788 installed skins name one ≥ 1: 522 text
    displays, 147 running lines, 41 buttons, and a few spectrograms, waveform displays, gauges,
    digit displays and sliders. NullPlayer draws only the frame the control shows, so a gloss or
    frame meant over its text or value is missing. What AIMP 5.40 draws for each class (over the
    text? over a button's pressed frame?) is not measured. **Done when** AIMP 5.40 is captured for a
    text display, a running line and a button with a `CoverFrame`, and NullPlayer draws each the same.
147. **An AIMP 3.0 skin's equalizer docked in an `EqualizerFrame` site is not drawn** (split from
    row 48 (d), 2026-12-18; ad-repo/nullplayer#851): 35 catalogue skins dock their equalizer in such a
    site; their key still opens NullPlayer's equalizer. **Done when** the key shows the skin's docked
    equalizer, as AIMP 5.40 does.
96. **`prvPlayerState.Action` as a `Visibility` reads 0** (20 skins (53), left from A63). Golden Lady
    v1.0 shows its cover art and visualization displays while it is non-zero, AimpModern its tray
    seek bar; Akai GX-635D pins it to 0 by `Expression`. The 797-skin pairing (playing, no cover
    art, visualization off) shows no difference on Golden Lady, so what AIMP 5.40 reads there is
    unmeasured. **Done when** a skin gated by it is captured in AIMP 5.40 stopped and playing a
    track with cover art, and NullPlayer reads the pin as AIMP does.
11. **Counter scripts at load:** a `ScriptableOperatorCounter`'s script runs only when its input
    moves, so the state it sets up for position 0 is never set (LX-tix's `DownPanelView` hides its
    second info panel at 0; both now show side by side). AIMP runs it as the skin loads. One rule
    for what runs as a skin loads covers this, 45, 23 and 9; gate each variant on the same skin set.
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
26. **A skin's play state does not follow video playback** (K52). Real, small. **Done when** a
    skin's play/pause state and time follow a video playing in NullPlayer's video window.
57. **Windows docked to the right of a main form that changes width** (#879 review, 2026-12-03). A
    fixed main form now narrows and widens with its docked forms (Himera: 1261 ↔ 907 as its playlist
    key closes and opens the docked playlist), and a sizable one with its pages (Bento's views), but
    `WindowManager` carries only the windows docked below a form that resizes in place
    (`carryWindowsDockedBelow`): a window snapped to the right edge keeps its place, leaving a gap
    or being overlapped. Not yet seen in AIMP 5.40. **Done when** Himera with a window snapped to its
    right edge is checked in AIMP 5.40 under Wine, and NullPlayer moves that window as AIMP does.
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
104. **Euphoria_Lux_Compact's main window: AIMP's bar is 1096 pt wide, NullPlayer's 723** (seen
    closing A70, 2026-12-12, its first pairing). Both are 47 pt tall. AIMP's bar holds the deck's
    keys, an AIMP Compact logo and a strip of the playlist (its status line, `1 | 00:00:04:03 |
    9.24 MB`, and the group `test`); NullPlayer's holds the keys and a display panel (bitrate, time,
    spectrum) where AIMP's has neither. Unclassified: which of the skin's pages or docked forms AIMP
    opens in the bar is unread. **Done when** the skin's layout shows which page or form makes AIMP's
    width, and NullPlayer opens the bar as AIMP 5.40 does.
120. **Nesu Mulih's playlist under its display** (left by A98, 2026-12-13): AIMP 5.40 draws the
    `PlaylistFrame` over the deck's `Main` item (14,14 980x500); NullPlayer draws `Main` over the
    playlist. **Done when** the order matches the capture (`vcap/372-Nesu_Mulih_v2.69.acs3`).
124. **AIMP's own `.acs5` conversions of older skins** (seen 2026-12-13): NullPlayer opens
    EuphoriaLux v1.0.acs5 at 370x177, Millenium v1.0.acs5 at 328x140 and Nesu Mulih's at 1008x1504,
    far from the originals; MMD3_Rainbow.acs5 shows no VisualizationFrame and a 381-px playlist
    (AIMP 383). AIMP 5.40's own rendering of the `.acs5` files is not captured. **Done when** each is
    captured in AIMP 5.40 and matched.
108. **W8 Dark's least height is 605 px, AIMP's 650** (left from A77, 2026-12-12). AIMP 5.40 drags
    W8 Dark's deck no smaller than 1010x650 (and opens it there); NullPlayer's least, since A77,
    is 1010x605 (906 before, which held it far taller than AIMP). Why the 45 px is not found.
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
144. **DEFIX Hi-End's colour picker passes `HSLToColor` a hue of 0–1** (left by PR #1032, 2026-12-17).
    `ElCOLORPICKER` calls the built-in `HSLToColor(X / (ActualWidth - 1), 1, …)`; NullPlayer maps
    `HSLToColor` onto `HSVToColorA` (`AIMPSkinScript+Builtins`), which reads hue as 0–360 and the
    third argument as a value, not a lightness: the picker's colours likely differ from AIMP's (not
    captured). Himera, Retrix and
    Retrix2 define their own `HSLToColor` in-script and are not affected. **Done when** AIMP 5.40's
    built-in `HSLToColor` is measured (hue range, lightness) on DEFIX's picker and NullPlayer matches it.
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
158. **aero_style's foot: a mark left of the elapsed time** (ad-repo/nullplayer#1051, 2026-12-18). In
    the 2026-12-11 pairing AIMP 5.40 draws a small vertical mark there (perhaps a level meter);
    NullPlayer draws nothing. The time itself sits within a few pixels of AIMP's. **Done when** the
    control is read from the skin and drawn as AIMP's.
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

171. **The queue's name does not follow a server playlist, an `.m3u` opened by Finder or dropped on a window, a relaunch or an MCP save** (2026-12-19, found while closing row 166). (a) A server playlist played from the library (Plex, Subsonic, Jellyfin, Emby) shows "Default": the "Play and Replace Queue" verb replaces the queue with `loadTracks` in `TrackVerb.perform`, which clears the name, and the playable is not carried to it (`LibraryBrowserActions.resolver(for:)`, `LibraryPlayable.tracks()`). (b) An `.m3u` opened by Finder (`AppDelegate.application(_:openFiles:)`, and its pending-files path) replaces the queue with `loadTracks` and is not named. (c) An `.m3u` dropped on a window is appended (`PlaylistDrop.gather`, four drop handlers) and keeps the queue's name, or none; the maintainer has not said whether a drop names an empty queue. (d) The name is not kept across a relaunch (state restore uses `setPlaylistFiles`/`setPlaylistTracks`), and `MCPTools` saves (`PlaylistSaver.save`) do not name the queue. Measured on FUi (2026-12-19): an `.m3u` opened from the playlist menu shows its name, a Finder-style single-file open shows "Default", a save names the queue; not measured on screen: (a) to (d). **Done when** each path that replaces or saves the queue names it as the maintainer's 2026-12-18 decision says (a server playlist shows its title), with (c) decided by the maintainer, and a test that each path sets the name. Reach: every skin family's shared queue; only AIMP labels read it.
172. **A spectrum draws as many columns as its `Peaks` says; AIMP draws as many as its width allows**
    (2026-12-19, seen closing 150). 50daysS v2.11's `[Spectrum]` says `Peaks=20`, but AIMP 5.40 draws 28
    columns across its 83 px: a 2-px bar and a 1-px gap each (pitch 3). NullPlayer draws 20
    (`AIMPSkinAIMP3.classSpectrum` reads `Peaks` as the count), so its bars are 3.2 px apart each way.
    220V AIO v1.0.0 (`Peaks=35`, 140 px, pitch 4) matches AIMP's count of 35 there, so the count looks
    like the width over the pitch, not `Peaks`: confirm on a third skin before changing the reader.
    Samples: 50daysS v2.11, 220V AIO v1.0.0 (both `pairs/2026-12-19-spectrum-peaks`). Corpus: not
    counted (no sweep).

## P3 — not seen on a corpus skin, or unknown until AIMP 5.40 is captured

177. **Bliss_AIO's search hint: unknown whether AIMP draws a resource-valued `HintTextColor`**
    (found closing row 46 as A132, #1073; 2026-12-19). Its `pfeSearch` `SearchEdit` takes `HintTextColor` from
    `Skin.pfeSearch.HintTextColor`, a `TACLResourceColor` whose Light and Dark values are opaque
    (`Schema.xml`). `AIMPSkinSearchHint` reads only an ARGB value, so NullPlayer draws no hint there. The
    2026-12-11 pairing's Bliss_AIO capture shows the Now Playing tab, with no search box. **Next:** capture
    AIMP 5.40 on Bliss_AIO with the playlist's empty search box showing (Wine shot list). **Done when**
    NullPlayer matches that capture: either it resolves the resource before the transparency check and
    draws the hint, or it keeps drawing none.
159. **The Effects mode covers the artwork a skin draws over its visualization display** (CodeRabbit on
    #1056, 2026-12-18; read from code). The painter draws the display's `CoverFrame` (RealPlayer 11's
    gloss) and the controls after it into the skin's frame, and `AIMPVisualMode.effects` puts a
    `SkinEffectsSurfaceView` subview over the whole frame (`AIMPSkinMainView+Effects`), so a running
    effect hides them; Spectrum, Oscilloscope and VU Meters, drawn by the painter, keep them on top.
    Reach not measured. **Done when** an effect sits under the display's `CoverFrame` and later
    controls, as the painter's modes do, checked on RealPlayer 11 with Geiss running.
161. **The Mini Player's Minimize sends nothing to the Dock, and its deck comes back only through Windows ▸ Main Window** (PR #1061 CodeRabbit architecture finding, 2026-12-18; traced in code, not captured). With the Mini Player shown, its `MinimizedToTray` maps to `acMainMinimize` (`AIMPSkinControl+Input`); `showMiniPlayer` then returns false, so the closure hands it to `engineHost.perform(.mainMinimize)`, which minimizes only NullPlayer's visible windows. The deck and its `hiddenWithDeck` set are already ordered out, so they never reach the Dock, and the controller's restore set is not coordinated with that minimize. **Done when** AIMP 5.40 is captured minimizing its Mini Player to the tray under Wine (a skin with a `TrayControl` Mini Player, Red House among them) and the Mini Player's minimize matches it: the deck and its windows go to the Dock and come back from it, or the skin's key restores them. Reach not measured.
163. **A Mini Player docked in the deck hides the deck when the context menu shows it** (PR #1061
    CodeRabbit, 2026-12-18; traced in code, not seen on a corpus skin). Minimize refuses a docked
    `TrayControl` (`showMiniPlayer`), but the context menu's "Mini Player" sets it visible directly;
    `syncDeckWithMiniPlayer` then hides the deck, and the materializer makes no window for a docked form,
    so nothing shows until the deck is restored. **Done when** a skin that docks `TrayControl` is found
    and its menu item shows the Mini Player docked with the deck up (or the item is not offered), or
    `showsMiniPlayer` requires an undocked form and the menu leaves a docked one out.

157. **7themes' spectrum looks slow** (ad-repo/nullplayer#1043, 2026-12-18): reported from the screen,
    not measured. **Done when** the frame rate of 7themes' two `SpectrumDisplay`s is measured in AIMP
    5.40 and NullPlayer playing music, and NullPlayer's is no lower.
27. **To check against AIMP 5.40 under Wine** (CodeRabbit #6 round 6): AIMP 3 title colours (K10),
    legacy layout overflow (K11, K21), selected rows' second-line font (K14), alpha-mask bitmaps
    (K17), `MaskFrame` as the click mask on A4-style skins (K23), caption sections (K33), and
    sizing bands larger than the form (K9); and pin names on a skin's own objects read without regard to case (K40: it
    turns Qodux purple where AIMP draws it green, so some skin relies on case today).
20. **Unfocused list selection in AIMP mode:** the embedded library dims its selection while its
    window is not key, upstream's rule for every family but `.wal` (`UnfocusedSelection`). Whether
    AIMP 5.40 greys an unfocused selection is not yet checked under Wine; if it does not, `.aimp`
    joins `.winampModern` there.
23. **Unverified under Wine** (CodeRabbit #6 round 2, not applied): a scripted counter's first run
    reading its default through `Module` (D12, turns Technics' amplifier knobs) and a follower
    animator showing its leader's own frame (D22, Sharp GF-777's antenna).
115. **Span pictures in shorter rects, and tiled ones** (left by A83, 2026-12-13). On a synthetic skin
    (`scripts/aimp_test_skin.py`, `draw` flags 0) AIMP 5.40 tiles a tile-filled picture with spans at
    its own size, spans unused, and draws a span picture in a rect shorter than it at its own size
    from the near edge, past the far one. NullPlayer matched it after a change, but the corpus sweep
    went 36 renders farther from AIMP, 2 closer (CLN White, GPjuicysiyah and LUMINESCENCE from exact
    matches; RealPlayer 15, pulsar), so it was not kept. Corpus pictures mostly carry `draw` flags 1:
    the next step is the same synthetic pictures with flags 1.
118. **A centred picture whose spans and margins both go unused** (PR #1011 review, 2026-12-13). A
    12×60 picture, fill centred, 5-px margins top and bottom, spans at rows 20 and 40, in a 30×150
    panel (a synthetic skin, `scripts/aimp_test_skin.py`): AIMP 5.40 draws it 12×150 at the panel's
    left edge, stretched whole down it (every band about 2.5×) and its own width across. NullPlayer
    centres it 12×60; stretching it whole (30×150) or keeping the nine-slice (bands of 5 rows) would
    be wrong too. **Done when** more shapes (fill stretch and tile, wider rects, columns twins) fix
    the rule, and NullPlayer draws it.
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
100. **`Length` of a sparse array reads short** (the tone-control sweep, 2026-12-12). The script
    engine counts an array's set elements (`AIMPSkinScript+Builtins.swift`, `.length`), so an array
    declared `array[0..9]` with only some slots written reads its written count, where AIMP 5.40
    reads the declared bounds (unverified). Sirius-REM-228S fills every slot before it reads, so
    the sweep's 53 skins are unaffected; no corpus script is known to read a sparse array.
    **Done when** AIMP 5.40's `Length` of a part-filled array is measured under Wine and the engine
    keeps the declared bounds if AIMP reads them, or the row closes if a grep of the dumped
    corpus scripts finds no `Length` read of an array before every slot is set.
117. **Strikeout ignores a repointed font resource** (PR #1011 review, 2026-12-13). A control that
    inherits a font keeps that font's strikeout when a script repoints the resource to one with or
    without `fsStrikeOut` (`AIMPSkinFont.resolved(in:links:)`). No corpus skin is known to do it.
    **Done when** strikeout follows the resolved resource, a locally declared `Style` still winning.
121. **A form above or below the deck takes the deck's width** (left by A99, 2026-12-13): a synthetic
    form with `Placement` 3 under Arctur's 874-px deck opens 846x169 in AIMP 5.40 (the deck's width
    less the placement's side margins); NullPlayer opens it at its own width. No corpus skin seen to
    need it. **Done when** a corpus case is found and matched.
43. **Fixed page under a shared row client** (CodeRabbit round 9): `AIMPSkinWindowMeasure.fixedWidth(of:)`
    returns a fixed tab page's width (Bento's basic view) without checking for a shared row client
    above the page; a row form with two clients, one holding such a page, would be held to the
    page's width. No catalogue skin shows it (gate m31: no width change); fix with a regression test
    when a case can be checked against AIMP 5.40.
133. **A display sized to its lines draws a text of several as one** (left by the Soot settings fix,
    2026-12-16). A display that sizes its height to its text and does not wrap is measured by its
    text's lines (`AIMPSkinLayout+Controls`: the widest line, one line's height each), as Soot's hidden
    caption templates need; the painter draws its text on one line (`AIMPSkinPainter+Controls`), so a
    tag that holds a line break (a comment, lyrics) gets a box taller and narrower than what is drawn.
    Reach not measured; no gate skin shows one. **Done when** AIMP 5.40 is seen drawing such a tag in
    such a display, and NullPlayer measures and paints it the same, through one inset rule.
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

176. **220V AIO's spectrum bars may be a shade off AIMP's** (ad-repo/nullplayer#1049, 2026-12-19). The
    skin's `[Spectrum]` has `Color=2388632`, RGB (152, 114, 36). NullPlayer's single-skin render draws the
    bars' brightest pixels in exactly that colour. AIMP 5.40 playing music (`AIMPOracle/pairs/2026-12-19-spectrum-peaks/220v-aimp`)
    draws them in (146, 116, 51): duller, with more blue. Both draw 35 bars. Not ruled out: the capture
    went through macOS colour management, which would shift every colour, so the difference may be the
    capture's. **Next:** compare a flat colour from the skin's own bitmaps with the same pixels in that
    capture. **Done when** that shows whether AIMP draws `Color` as is, and if it doesn't, the bars match
    AIMP's colour on 220V AIO.

## P4 — users never see it: code quality, tests, tooling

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
12. **Script leftovers from review round 2:** a script's `ExecuteAction` on a link
    (`AIMPSkinScript+Bindings.swift`, `perform`) is a second "what a link press does" beside
    `AIMPSkinControl+Input`'s `press`; a lamp's `Value = N` (`AIMPSkinControl.selectedPosition`)
    still reads the expression's text, where it could match the compiled tree as `AIMPSkinStep` does;
    animators that keep their own frame are stepped by the script engine (`Engine.visualize`)
    although no script owns them. PR #1027's review (verified, `win#20`): AIMP actions are dispatched
    in four places (`AIMPSkinAudioEngineHost.perform`, `+Assigned`, `AIMPSkinMainView+Mouse`,
    `AIMPSkinRuntime`); one dispatch keyed by performer would hold them.
8. **Code-quality follow-ups** (thermo-nuclear review, 2026-11-02; none blocks merge):
   - form names classified once: `AIMPFormRole` is case-sensitive AIMP names, while
     `AIMPSkinLoader.title(ofForm:)` and `Companion.placement` read skin-chosen names (`EQForm`);
   - round 2 left: a non-optional runtime for the skinned view.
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
    outside the control (`0,30,0,-40` on a 20-px control), where `inTabRow` draws nothing. And a
    `PlaylistTabs` tab with no picture now takes its fallback height (`min(height, 20)`) from the
    offset row, not the control (`drawPlaylistTabs`; a `TabControl`'s `drawTab` uses a fixed 20).
    **Done when** the AIMP 3.0 case is its own value (not nil), the doc names the outside case, and
    the fallback height's source is chosen and tested.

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
