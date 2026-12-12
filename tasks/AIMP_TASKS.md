# AIMP skin family — backlog

The only backlog for the AIMP skin family. Read `skills/aimp-skin-guide/SKILL.md` before picking
anything up; the family pattern is `skills/skin-subsystem-blueprint`.

- **Done** rows are numbered `A<n>` in the order they landed and moved, verbatim, to
  [`docs/aimp/backlog-archive.md`](../docs/aimp/backlog-archive.md); the next free number is
  kept in the archive (A56 when this was written).
- **Next** is ranked by how many corpus skins a row reaches, measured by the census
  (`reference/harness.md`); a row moves to the archive, numbered, in the change that closes it.

## Open for the maintainer (review round 4)

Behaviour the round-4 rework gave up or changed, listed for the maintainer to accept or reject; none
is decided here.

1. **The skin's library controls with no stand-in** (blocker 1). The library lists are NullPlayer's
   browser, which has its own tabs, search and row menus. These skin controls are left inert:
   - `pmMLGroupingPresets` (AIMP's grouping presets) and `pmMLDelete` (remove from library), and the
     tree's and table's own right-click menus (`pmMLGroupingTree`, `pmMLTable`): a key naming one
     is dimmed, shows the "Not available in NullPlayer" tooltip, and opens nothing. Measured: 266,
     264, 266 and 266 skins (and `pmMLTableViews` 217; `function-map.md`);
   - a skin search box bound to `MLTable` or `MLGroupingTree`: drawn empty, takes no click;
   - read-outs of `MLTable` `Count`/`Duration`/`Size` and of `GroupingPresets`: read nothing, so
     a library window's status line shows `0 / 0:00:00 / 0.00 MB` and its grouping caption is
     empty (every gate skin's `MusicLibraryFrame`). The browser shows its own counts; hiding the
     skin's, or feeding them from the browser's current list, is the maintainer's call;
   - skin keys drawn over a list (Chroma's add/remove/sort buttons on its table) sit under the
     opaque browser and cannot be reached; a glass layer over the list (Alchemy) blurs only the
     fill.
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
**3,044 of 3,250 run (93.7%)**. Its ranked gaps closed as A13–A17.

Re-census after A13–A19 (2026-11-03, all 745 crawled skins incl. AIMP 2): **742 load**, scripts
**3,489 of 3,489 run**. Left: Reloop RP-7000 GLD 4K (one 493-Mpx strip), JD_Vifaru (an 85,536-px
slider frame, AM0006), Dark Lagoon (ACSP version byte 0x20).

## Groupings

Open rows grouped into work blocks: each block shares one owning file or seam, one test pattern, or
one verification run, so its rows close together in one branch. A row sits in one block; "M<n>" is
item n of *Open for the maintainer*. Blocks 1–4 are cheap and independent; 8 and 9 each close on one
corpus render sweep for the whole batch, not one sweep per row.

1. **Tooling** (`scripts/`; no app behaviour): 103 (the map regenerated whole), 105 (a Wine screen
   for the 4K decks). Its first batch (92, 97, 49, 51, 52, 84, 17) closed as A65–A71.
2. **Text the host formats** (`AIMPSkinFormat`, `AIMPSkinTemplate`, `AIMPSkinLanguage`): 77
   (`00:00:01:00`, 394 skins), 85 (`mm:ss`), 74 (empty template fields), 14 (script captions'
   `@Lng:`). One oracle read of AIMP's formats (past 24 h, `%F`/`%D`/`%v`, two-digit minutes)
   settles all four.
3. **Player pins and gates** (`AIMPSkinHostState`, `AIMPSkinSource`, `AIMPSkinDataflow`): 66 (hint
   from `AIMPAction.title`, 777 skins), 68 (sleep timer), 70 (source gate), 71 (visualization on
   state), 96 (`prvPlayerState.Action`). Same pin table, same test shape; 66 is the widest row in
   the file.
4. **The search box** (`SearchEdit` painting): 101 (`clrNone` fill), 46 (placeholder). Both on Soot,
   one capture.
5. **Library host** (`AIMPSkinLibraryHost`, `WindowManager`): M1 (inert library controls), 95
   (script dock/undock), 89 (Find in Library), 61 (FLAT DARK panes), 20 (unfocused selection).
   M1 needs the maintainer's call first; the rest can go ahead.
6. **Skin playlist** (`AIMPSkinState.Lists`, list painting): 80 (playing row highlight), 91 (reveal
   with headers), 79 (AIMP 2 playlists), 53 (hotkey matrix: its keyboard movement is 91's), M7.
7. **Load-time script state** (`AIMPSkinScript.Engine.settle`, start pages): 11 (counters at load),
   45 (start page, counter order), 23 (a counter's first run), 9 (a form's `Visibility`), 82 (Soot's
   scheme). One rule for what runs as a skin loads; gate each variant on the same skin set.
8. **Layout measure and overrun** (`AIMPSkinAlignment`, `AIMPSkinSizing`, `NaturalSize`): 15, 18,
   55, 58, 59, 33, 43, 37, 41, 65, 28. Every row is "no capture-matched window further from AIMP":
   land them together behind one sweep.
9. **Picture and painter rules** (`AIMPSkinCanvas`, `AIMPSkinPainter`, `AIMPSkinImage`): 21, 22, 56,
   29, 34, 35, 60, 13 (tint), 64 (strikeout), 19, 38, 40, 32, 86, 102 (upside-down spectrum, a user
   report: take it first). One synthetic Wine test skin covers 22, 56, 34 and 64.
10. **Docking and snapping** (`WindowManager`, gated on `.aimp`): 10 and 30 (snap by visible edge,
    one seam), 54, 57, M4.
11. **First-run windows and skin-owned frames**: 83, 104, 48, 2, 3 (Soot's modern features).
12. **Script engine semantics** (`AIMPSkinScript+*`): 100, 12, 6, 5, 93, 7, 26.
13. **Maintainer decisions, no code until decided**: 98 (±15 dB), 78 (bitrate rounding), 69 and 67
    and 75 (no engine feature), M3, M5, M6, 42, 24.
14. **Code quality, ridden along with the block that touches the file**: 8, 16.

**One oracle session for the "unverified" half.** Rows whose next step is only an AIMP 5.40 capture
under Wine: 20, 27, 32, 38, 40, 57, 85, 86, 96, 100, 102, 104 and the synthetic-skin rows of block 9.
Batch them into one shot list and one Wine run before starting blocks 2, 3, 5, 6 and 9.

## Next

### Not ranked by reach (93–105)

These rows are not ranked by census reach: 93's, 95's, 100's and 102's reach is not measured; 96 is
what A63 left; 98 is what the tone-control sweep left; 101 was seen on Soot while closing A64; 103
to 105 are what the tooling block (A65–A71) left.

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
102. **ABP Black's bottom-left spectrum is drawn upside down, and maybe mirrored** (the user's
    report on ABP Black AIO v.1.3 (`.acs3`), 2026-12-12; seen on other skins too, not named). The
    bars hang from the top of the display instead of rising from its bottom, and may run high to low
    frequency left to right. Suspected: a coordinate flip (a skin's top-left origin against macOS's
    bottom-left) in the spectrum's drawing for this skin's form. Not yet measured. **Done when** the
    display is checked against AIMP 5.40 under Wine on ABP Black playing music, NullPlayer draws it
    the same way up and the same way round, and the other skins showing it are found and match.
103. **The function map is out of step with the feature index** (seen closing A66, 2026-12-12).
    `aimp_demand.sh --check` over the index taken at `429ff81e`
    (`AIMPCorpus/function-map-429ff81e/features.tsv`) finds 19 problems where the map's own inputs
    (`36b13f29`) find none: 16 `form` rows for library forms the map lacks (`MusicLibraryFrame` 195
    skins, `MusicLibrary` 4, `Library`, `LocalFiles` and twelve skin-prefixed `…_MusicLibraryFrame`),
    and three rows the map calls `mapped` that the index now reads unanswered (`prvBookmarks`,
    `prvBookmarks.ContextMenu`, `prvVisual`). Not from A66, which changes only how a script's
    `FindObject('prvEqualizer')` counts; work merged between the two revisions (the library window,
    A60; the assigned controls) moved them. Regenerating the map as it stands would mark the library
    forms `gap`, though NullPlayer's library window serves them. **Done when** `aimp_function_map.py`'s
    `NOTES` say what answers each, the map is regenerated whole from one index run, and `--check`
    reports 0 problems.
104. **Euphoria_Lux_Compact's main window: AIMP's bar is 1096 pt wide, NullPlayer's 723** (seen
    closing A70, 2026-12-12, its first pairing). Both are 47 pt tall. AIMP's bar holds the deck's
    keys, an AIMP Compact logo and a strip of the playlist (its status line, `1 | 00:00:04:03 |
    9.24 MB`, and the group `test`); NullPlayer's holds the keys and a display panel (bitrate, time,
    spectrum) where AIMP's has neither. Unclassified: which of the skin's pages or docked forms AIMP
    opens in the bar is unread. **Done when** the skin's layout shows which page or form makes AIMP's
    width, and NullPlayer opens the bar as AIMP 5.40 does.
105. **The 4K decks reach past Wine's screen in the pairing** (left from A70): 26 skins were
    `aimp-offscreen` in the 2026-12-11 corpus run (the 4K decks, Denon_Classic_Style, K-2, -Flo-4K's
    screen-wide bar); Wine's screen is the Mac's main display, 1800 × 1169 pt here, and a capture is
    clipped at its edge. **Done when** the pairing runs AIMP on a screen that holds them (a larger
    Wine virtual desktop, or a display that size) and those skins pair `ok` or with a finding.
106. **Kenwood KX-800's seek bar shows no position, though seeking with it works** (reported by the
    maintainer, 2026-12-12; read from the skin, not yet measured against AIMP). Its `SeekBar`
    (`SliderHorizontal`, 245 × 9 at 211,157 in `AIMPMainForm`) binds only `prvPlayerState`'s
    `Action` pin, with no `Position` or `Progress`, and names a `SkinThumb`
    (`SeekBar.SkinThumb`) that the archive does not hold (only `SeekBar.Skin.myimg`, 35 KB, is
    there). `AIMPRenderDumpTests` with `AIMP_RENDER_STATE=playing` draws it as a flat track with no
    progress. Unread: whether AIMP takes a slider's position from its `Action` provider when no
    position pin is bound, and how many frames `SeekBar.Skin` has (a second frame may be the
    played part). **First** dump the image's frames (`AIMP_DUMP_FILES`) and pair Kenwood in AIMP
    5.40 while playing (`reference/harness.md` § *The oracle*). **Done when** the bar shows the
    playing position as AIMP's does, and the same reading is checked on the corpus's other
    `Action`-only sliders (the static index). Sample: 28_Kenwood_KX-800.
### Measured by the static index (66–75)

Rows 66–75 are measured by the static feature index over the 797-skin corpus (`reference/harness.md`
§ *Corpus measurement*); each figure is skins (uses), and every name is a row of
`reference/function-map.md`, which has the rest (the `won't` rows: playlist tabs, AIMP's plugins).

66. **Keys with no `Hint` show no tooltip** (777 skins; 74 actions). AIMP 5.40 titles such a key by
    its action, hotkey included: IZOT's `StopBtn` shows "Stop playback", its `PrevBtn` "Previous
    track (F1)" (`harness.md` § *The oracle*, hover). `AIMPSkinDataflow.hint` returns nil without a
    `Hint` binding, though `AIMPAction.title` exists. Widest: `acSearchQuick` 487, `acSearchAdvanced`
    459, `acOptionShutdown` 453, `acMainShowMusicLibrary` 354, `acOptions` 343. Samples: -Flo-4K,
    220V AIO v1.0.0, 3,5''.
68. **The sleep timer's read-outs read 0:00** (`prvSleepTime.Time`, `.Flashing` 158,
    `prvScheduler.*` 11): `PlayerPin.sleepTimer` reads 0, so a skin's scheduler display never shows
    NullPlayer's timer. The keys are wired (the maintainer's assignment, 2026-12-11,
    `docs/aimp/control-assignments.md`): `acOptionShutdown` and `pmStopOptions` open the Sleep Timer
    menu, `acPlayerStopAtEnd` and `acPlayerPauseOnNextTrack` set or cancel it at the end of the
    track. **Done when** the read-outs show `SleepTimerManager`'s time left. Samples: 220V AIO
    v1.0.0, 4X, 8-bit v21.
69. **The sound-effect knobs: Echo, Reverb, Flanger, Chorus** (gap; **assigned** by the maintainer
    2026-12-12, after being deferred 2026-12-11). Reach, from the 797-skin feature index
    (`function-map-429ff81e`): `prvEcho` 215 skins, `prvReverb` 212, `prvFlanger` 189, `prvChorus` 142;
    230 skins have at least one, 137 all four. NullPlayer draws them locked
    (`AIMPSkinLayout+Controls.swift`). True Bass and Enhancer (160, 149; seen in AIMP 5.40 on IZOT and
    Kenwood KX-800) are already the WOW effect's TruBass and WOW levels (2026-12-11,
    `docs/aimp/control-assignments.md`): the wheel over Kenwood's BASS and ENHANCER sets
    `srsTruBassLevel` and `srsWOWLevel` to 25 in five notches, measured live.
    - **Engine (decided):** no new package.
      - **Echo:** `AVAudioUnitDelay` (delay time, feedback, wet/dry, low-pass on the repeats).
      - **Reverb:** `AVAudioUnitReverb` (a factory preset and wet/dry). Port Freeverb (public
        domain) as a kernel only if the presets sound too canned.
      - **Flanger and chorus:** one modulated-delay kernel of NullPlayer's own (a delay line swept by
        a slow LFO): a flanger is 1–10 ms with feedback, a chorus 15–30 ms, slower and deeper, with
        none. Same shape as `WMPWOWKernel`/`WMPWOWAudioUnit`.
      - All four reach the local engine and every streaming player through `AudioUnitFanout`, as
        WOW and EQ Profiles do. VLC's video audio bypasses both engines, as for the EQ.
      - Rejected: AudioKit's SoundpipeAudioKit (a large dependency for two small effects) and
        ffmpeg's `aecho`/`flanger`/`chorus` (offline only).
    - **The skin's knobs:** each knob is its effect's **Mix**, 0 = off, so turning one up from 0
      switches the effect on. A key bound to an effect's `Action` toggles it.
    - **Menu (decided: one Effects menu, every setting of each effect, compact):** every playback
      signal-processing option moves into one **Effects ▸** submenu of the Playback menu
      (`ContextMenuBuilder.buildOptionsMenu`), with submenus from there (the maintainer, 2026-12-12).
      The four new effects each get one submenu, their settings inline as labelled groups (section
      headers), so nothing is deeper than two levels below Effects:
      ```
      Effects ▸   EQ Profiles ▸            (moved from the Playback menu)
                  SRS ▸                    (moved: WOW, TruBass)
                  Reference Tuning ▸       (moved)
                  Playback Speed ▸         (moved)
                  Balance ▸                (moved)
                  Volume Normalization     (moved)
                  ───
                  Echo ▸      ✓ On
                              Mix       25% · 50% · 75%
                              Delay     50 · 125 · 250 · 500 ms
                              Feedback  Low · Medium · High
                  Reverb ▸    ✓ On
                              Mix       25% · 50% · 75%
                              Room      Small Room · Medium Hall · Large Hall · Cathedral
                  Flanger ▸   ✓ On
                              Mix · Speed (Slow · Medium · Fast) · Depth (Low · High) · Feedback (Low · High)
                  Chorus ▸    ✓ On
                              Mix · Speed (Slow · Medium · Fast) · Depth (Low · High)
                  ───
                  Sound Effects Off        (the four above)
      ```
      Rooms are Apple's presets only; none is made up (no Bathroom: Apple has no such preset).
      A knob's Mix and the menu's Mix are the same setting. Each effect's submenu title carries a
      check while it is on.
      - **Stays out of Effects:** Gapless Playback, Sweet Fades and Fade on Pause/Resume shape track
        changes, not the signal; Repeat, Shuffle, Radio, Timer and Sleep Timer are not processing.
        Recording keeps its own menu (its Cassette Effect and Remove Hiss act on the file, not on
        playback).
      - **Follows from the move:** the MCP server's `option` tool lists these items from
        `buildOptionsMenu` (`MCPTools+Menus.swift`), so their paths gain `Effects ›`: update
        `skills/mcp-server` and its tests. AIMP's `acMainDSPManagerSoundEffects` (`.soundEffectsMenu`,
        `AIMPSkinMainView+Mouse.swift`) opens the Effects menu instead of SRS alone.
    - **In every family (the maintainer's decision and cross-family permission, 2026-12-12):** the
      Effects menu is not gated. It shows in the menu bar's Playback menu and the player's
      right-click menu (`ContextMenuBuilder`) for Classic, Original, `.wal`, `.wmz`, Audion, Sonique
      and AIMP alike, and the effects play in all of them. AIMP's knobs are one more way to set
      them. An effect stays as it was left across skin and family switches; nothing turns it off
      but its own setting. Every effect is off (Mix 0) until the user turns one on, so no family
      sounds different by default.
    - **Done when** the four knobs turn their effects on and set their Mix, live (Kenwood KX-800 and
      one skin with all four), the Effects menu above holds every option it lists and sets every parameter in every family (checked in
      Classic, `.wal` and AIMP at least), and a tone recorded through each effect (`AudioRecorder`)
      shows it applied.
70. **The track's source as a gate** (`prvPlayingFileInfo.Source`, 99 skins (349), mappable): keys
    and displays whose `Visibility` follows it (file or stream) read 0. Samples: -Flo-4K, A4
    Negative, A4.
71. **The visualization's on state as a gate**: `prvVisual.DisplayValue` gating a key's or display's
    `Visibility` reads 0 (78 skins), which matches AIMP 5.40's default, its visualization off (A58);
    a mode chosen from the display's menu does not raise it yet.
    Its menu is wired (the maintainer's assignment, 2026-12-11, `docs/aimp/control-assignments.md`):
    a right-click on a skin's visualization (`prvVisual.ContextMenu`, 243) opens NullPlayer's
    Visualizations menu, measured live on 4X. Samples: -Flo-4K, A4, Ace of Hz.
74. **Template fields that read empty**: `%F` 42 skins, `%D` 27, `%v` 23, `%Publisher` 8, `%BPM` 5,
    `%Comment` 5, `%Composer` 5 (`AIMPSkinTemplate.knows`). What AIMP puts in `%F`, `%D` and `%v` is
    unverified. Samples: AIMPshield, BLACK-ONIX, ClassicStyle v 3.5.16.
75. **No NullPlayer feature to answer with** (no-ops, listed by reach for the day one lands): the
    library's sources and scan task (`prvMusicLibraryManager.*` 264; the browser shows its own),
    Last.fm (`prvScrobbler.*` 19), recording (row 67), four sound effects (row 69). Bookmarks, A–B
    repeat and the audio converter have stand-ins now (the maintainer's assignment, 2026-12-11,
    `docs/aimp/control-assignments.md`): the playlist menu and Add to Queue, Repeat, Show in Finder.
### Measured against AIMP 5.40 (77–86)

Rows 77–86 come from pairing real AIMP 5.40 with NullPlayer, both playing `tone60.wav` for 10 s:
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

77. **The playlist's total length is `h:mm:ss`; AIMP writes `00:00:01:00`.** For a one-minute
    playlist AIMP 5.40's status line reads `00:00:01:00`, NullPlayer's `0:01:00`
    (`AIMPSkinFormat.hours`, reached from `.player(.playlistDuration)` and `.table(.duration)`).
    Samples: EuphoriaLux2, Yellow v1.1, 4X, Dark night v1.0.1, WMP8. Corpus (*OCR*): AIMP writes
    `00:00:01:00` in 394 skins (169 `.acs3`, 125 `.acs`, 93 `.acs4`, 7 `.acs5`), NullPlayer's main
    window `0:01:00` in 349 of them. What AIMP writes past 24 hours (a day field?) is unverified.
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
83. **The first-run windows differ.** Xion Default Skin v0.8.7: AIMP docks the Equalizer under the
    main window, NullPlayer the playlist. Akai GX-R60 & Akai AM-U11 & Speakers: AIMP shows the
    playlist inside the deck's frame (2428 × 952 at 2×), NullPlayer the deck alone (2428 × 540).
    Unclassified until the skin's own state for each is read. Corpus: AIMP's main window is 170 px
    or more taller than NullPlayer's, the width within 28 px, in 11 `.acs4` skins (Onkyo TA-2250 &
    Onkyo M-5030 & Speakers: the deck at the foot of a taller, see-through window; Kantaris: a
    visualization panel above the cover; also Sony TC-RX80 & …, Nakamichi BX Black, Teac V-3RX,
    Fisher Studio Standard, Dual C 846 & …, Onkyo TA-2066 & …, Akai GX-F90 & …, Vkontakte).
85. **Some skins' times are `mm:ss` in AIMP, `m:ss` in NullPlayer.** Lumin's deck reads `00:10` and
    `01:00` in AIMP 5.40, `0:10` and `1:00` in NullPlayer (`AIMPSkinFormat.minutes`); GrooveM
    (Black)'s `01:00` likewise. Corpus (*OCR*): 44 skins (22 `.acs4`, 22 `.acs3`) show one time with
    two-digit minutes in AIMP and one-digit in NullPlayer's main window (the same time, a second
    either way), among them CYBERWAVE (Calibri Font), GrooveM (Black), Lumin, Nexus, Singularity,
    Urania, Yandex.Music; 199 others show the time with two-digit minutes in both. Unclassified:
    which read-out or skin key picks two-digit minutes is unread.
86. **An empty cover art slot: AIMP draws its default picture, NullPlayer nothing.** With no
    album art AIMP 5.40 fills the slot with an AIMP triangle (GrooveM (Black), FUi_Dark, 7themes);
    NullPlayer leaves the skin's background. Whether that picture is the skin's own or AIMP's is
    unread; if AIMP's, NullPlayer has no picture to take. Corpus reach unmeasured.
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
    although no script owns them.
13. **Texture tint by `ColorID`:** a texture resource can name a theme colour that AIMP tints it with;
    NullPlayer draws it untinted. M5 (1246) shows its light panels behind its dark-theme text, so the
    info window's title and the bottom bar's icons vanish.
14. **Captions a script sets:** Telos's options form shows `@Lng:48;`, `@Lng:49;`, `@Lng:1;`; text a
    script assigns does not go through the `@Lng:` expander (5 skins set an `'@Lng:` string). Bliss
    AIO's status line lacks its `%Bitrate` (a template field not resolved): the feature index now
    finds `%Bitrate` known (`AIMPSkinTemplate.knows`), so recheck that half on screen.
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
    `button47`) to rows. Measure in AIMP 5.40 first.

35. **Picture content margins read unsigned** (live pass 5): `AIMPSkinImage` reads `layt`'s content
    margins as u32, so FLAT DARK's `-1` top margin is 4294967295. Only `csWidth` text displays clamp
    it; keys inset by it as read. Read them signed and triage the renders.
37. **AIMP 3.0 width-only fixed forms** (live pass 5): a root layout that says neither side resizes
    now fixes the window (Glass Elegant, Karo Block, Saturn, Magmatic: 6 catalogue skins, checked
    in AIMP 5.40 for Glass Elegant). One that fixes only its width (Millenium) still sizes both ways.
38. **Unverified lit-tab frame** (live pass 5): AIMP 3.0 tabs now draw `TabCtrlTab`'s second frame
    of two (matched in AIMP 5.40 for Glass Elegant, beats by dr. dre, Crysis 2, GREEX, iTunes 10, AIMP
    Win7). Vega AIO's tab turned from none to a pale pill; it has no capture.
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
53. **Hotkeys across every window, sampled across versions** (2026-12-01). Compare AIMP's keys with
    `.wal`'s and `.wmz`'s; add `AIMP_KEY_TRACE` as WMP's `offer keydown` trace; build a per-window key
    matrix over about 20 skins; and check them against AIMP 5.40 (the oracle: `reference/harness.md` § *The oracle*). Playlist navigation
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
    (`reference/harness.md` § *The oracle*).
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
64. **Strikeout is not drawn** (left from A51 and A54, 2026-11-30): AIMP 5.40 under Wine draws font
    style bit 8 as strikeout (a test skin, `Tahoma,…,17,8`); NullPlayer draws italic, bold and
    underline only. **Done when** a flat font with bit 8 draws struck through, checked against that
    test skin.
65. **Unsquareable's floating repeat/shuffle keys** (left from A53, 2026-11-30): AIMP 5.40 places
    them about 17 px further in than NullPlayer (anchors 0,0,0,0). **Done when** their place
    matches an AIMP 5.40 capture of the small view.
