# AIMP harness

The only place AIMP probe flags are documented. The harness is the test target's, as `.wmz`'s and
`.wal`'s are: `AIMPRenderDumpTests` (the probe, opt-in through `AIMP_SKIN`) and `AIMPCorpusLoadTests`
(the load gate, on by default). Trace switches the app itself reads (`AIMPSkinTrace`) exist in debug
builds only.

Every instrument here is used under the measuring budget (`SKILL.md` § *Do not over-measure*,
`skin-triage` § *Measuring has a budget; fixing starts early*): a reported defect is checked by
looking at the fix on its skin before any sweep, and a measurement is run only when its answer
would change the next step.

## Corpus

Skins are never committed. Keep them in `~/Library/Application Support/NullPlayer/AIMPSkins` or any
directory; the probe takes every `.acs5`, `.acs4`, `.acs3`, `.acs` (AIMP 2) and `.acs4proj` in it and prints the count it found.
The catalog is <https://www.aimp.ru/?do=catalog>; each skin page links a `*_full.jpg` screenshot.

## Flags

| Variable | Meaning |
|---|---|
| `AIMP_SKIN` | A skin file or a directory of them. Required. |
| `AIMP_RENDER_OUT` | Write `<out>/<skin>-<ext>.png`. Without it, census only. |
| `AIMP_DUMP_FILES` | A directory: write every archive entry to `<dir>/<skin file>/<entry>` (`/`, `\` and `%` in an entry's name percent-encoded), decoded by the app's own readers (any of the five containers). Forms (`.xml`, binary SXML/BXML) and scripts (`.fsxml`, FastScript syntax trees) come out as indented XML text, scripts without their `pos`/`pos1` source positions; images, fonts and `.lng` as stored. Prints `DUMPED <n> of <m> <dir>`, and `DUMP_FAIL <entry>` for one it could not read. The way to read what a skin's scripts actually do. |
| `AIMP_DUMP_MATCH` | A regular expression (any case) over entry names: `AIMP_DUMP_FILES` writes only those that match. `\.fsxml$` dumps the scripts alone, small enough to grep across the whole corpus (which, images and all, is gigabytes). |
| `AIMP_RENDER_SIZE` | `WxH`. Default: the size the window opens at (`AIMPSkinRenderer.naturalSize`, or a sizable form's `initialSize`). |
| `AIMP_RENDER_ITEM` | Draw only this layout item (`AioBody` for Soot's all-in-one mode). |
| `AIMP_RENDER_PAGES` | `group=page,…`: tabbed groups on other pages (`Cassette=1`). |
| `AIMP_RENDER_COUNTERS` | `name=n,…`: skin counters at these positions (`EQ_Visible_Counter=1` opens Kenwood's EQ unit). |
| `AIMP_RENDER_TARGETS` | `1`: print every click target as `TARGET <name> <kind> x,y wxh [right=<kind>]`, topmost last; `right=` is what a right-click does. |
| `AIMP_RENDER_CLICK` | A control name: print what a click on it does: `CLICK <name> handler=<h> actions=[…]` for script handlers, `down=[…] held=[…] up=[…]` for press-and-hold handlers, and for counters the actions of the scripts that react. |
| `AIMP_RENDER_WHEEL` | `<control>:<notches>;…` (an empty control: the form's bare face): turn the wheel through a real `AIMPSkinMainView` and print `WHEEL <name> <n>: <kind> asked=[provider=value…, actions] counters=[name old->new] pages=[group->page]`. |
| `AIMP_RENDER_LIVE` | `1`: run a real main view (and the skin's other windows, wired as the window controller wires them) against a fake player that answers at once, as `AudioEngine` does: press every safe control, play 2 s, stop, play, next track, pause, press them all again. Runs only with `AIMP_RENDER_OUT` set. "Safe" is a click target of kind action (less `acMainExit`, `acMainOpenFiles`, `acMainOpenFolder`, `acOptions`, `acOptionSkins`, `acMainAbout`, `acMLAddFiles`, `acMainMinimize`), page, handler, counter, toggle, set-value or pick: knobs, sliders, seek bars, lists, menus and search boxes are never pressed. Prints `LIVE frames= avg= p95= max= actions= deepest= floods= [LOOP] clicked= top=[…]` (every action, by name, with its count); `clicked` counts presses, every safe target once per pass, so twice the safe targets, unless a loop stops the run (`pressAll` then skips the rest, and `clicked` is less): `deepest` is how far actions nested inside redraws, `LOOP` a runaway, `floods` frames with more than ten actions. Covers the live-only loops renders cannot show; it did not recreate the GX-77 Grey launch hang (its trigger needs launch state the probe lacks). |
| `AIMP_RENDER_MAIN` | `1`: two seconds of a playing deck run as the app runs it, in real time: scripts and frames on the AIMP queue, a tick every thirtieth of a second. Prints `MAIN frames= cpu=<ms>/frame`, the main thread's CPU time per frame: what the skin costs the app's main thread. (`LIVE`'s `avg` runs scripts and frames inline, so it measures their work, not main's.) |
| `AIMP_ACTION_TRACE` | `1`, on the running app (not the probe): log every action a skin asks of the player as `[aimp/action] <action> at <seconds> s` — the quickest way to see whether a key, timer or script reached the engine at all. |
| `AIMP_RESIZE_TRACE` | `1`, on the running app (debug builds): log each frame a window takes as `[aimp/resize] adopted\|dropped frame= settled= window= shown= canvas= drag= draw= measure=` (`AIMPSkinMainView.show`). A frame shown at another size than its window's is an `ERROR mismatch` line; a resize check passes with none. |
| `AIMP_RESIZE_BENCH` | `1`, with `swift test --filter AIMPSkinResizeCostTests` (skin `AIMP_RESIZE_BENCH_SKIN`, default A4 Negative): the deck drawn at 2× along a drag's sizes, then held at one size, each frame measured from its own drawing as a drag step is; prints `RESIZE-COST drag\|drag-out\|drag-back\|same-size frames= median= p90= max=`. `same-size` is the nearest to a frame at rest, which measures nothing. `AIMP_RESIZE_BENCH_LOOPS=n` repeats the drag for a profiler. |
| `AIMP_RENDER_HIT` | `x,y;x,y…` in skin pixels: print `HIT x,y <target>` for each, through the window's own hit test. |
| `AIMP_RENDER_SCRIPTS` | `1`: run every compiled script once from a fresh state, on an engine of its own (`AIMPCorpusLoadTests.dryRun`, which the load gate counts too); print `SCRIPTS <ran> of <n>` and `SCRIPT_FAIL <name> <why>` for each that stopped, a script that did not compile as the skin loaded among them. A skin's `except` does not hide an unsupported call. |
| `AIMP_RENDER_ITEMS` | `1`: print each layout item as `ITEM <name> x,y wxh` while drawing, once per layer (parents first; a window's natural size is measured without drawing and prints nothing), and each shown control as `CONTROL <name> <class> x,y wxh <TargetPin><-<Source>.<SourcePin>[<Expression>]…`. |
| `AIMP_RENDER_STATE` | `playing`: playing, 108 s in, 30 % through, sample title, an EQ smile, a four-colour test card as cover art. Default: stopped. |
| `AIMP_RENDER_HOVER` | `x,y` in skin pixels: the pointer rests there (`OnMouseEnter`/`OnMouseMove` run, `IsActive` reads it) before drawing. Without it every `IsActive` reads on. |
| `AIMP_RENDER_VISUALIZE` | `n`: run n window frames (timers, visualization handlers over a pulsing spectrum, then the scripts that moved), a thirtieth of a second apart, before drawing; print `VISUAL frames=<animators> lamps=<faded>` and `VISUAL_FAIL <script> <why>`. |

## Run it

```bash
AIMP_SKIN=~/Library/Application\ Support/NullPlayer/AIMPSkins \
AIMP_RENDER_OUT=/tmp/aimp-render AIMP_RENDER_STATE=playing \
  swift test --filter AIMPRenderDumpTests/testSweepsSkinOrCorpus > /tmp/aimp-render.txt 2>&1
```

Confirm it took: `grep '^RENDERED' /tmp/aimp-render.txt` prints `RENDERED <n> of <m>`. Redirect, do not
pipe: a long `swift test` piped into a filter drops blocks.

The cross-family instruments in `app-control` take AIMP too: `window-census.sh` takes `aimp`
(`--all aimp`: every installed name); `skin-mode-switch-test.sh` runs `Audion → AIMP → AIMP' →
Classic`; `skin-pick-matrix.py` picks A simple series and 28_Kenwood_KX-800; `finder-open-matrix.sh
--family aimp` opens files into Kenwood; `skin-screenshots` sweeps the AIMP submenu.

## The load gate and the census

`swift test --filter AIMPCorpusLoadTests` loads every installed skin (or `AIMP_CORPUS_PATH`) against
`Tests/NullPlayerAppTests/Fixtures/AIMPSkin/corpus-baseline.tsv`, keyed by sha256: a skin recorded `ok`
that fails, or runs fewer of its scripts, fails the suite; an untyped rejection always does; a skin
absent from the baseline never does. The baseline records the maintainer's local corpus: against
another corpus, most skins are unranked and only the untyped-rejection check bites. It prints `AIMP corpus: <loaded>/<n> loaded, <r> rejected, <u>
unranked`. Re-record after improving the engine, never to turn red green:

```bash
scripts/aimp_skin_census.sh /tmp/aimp-census        # one row per skin -> census.tsv
scripts/aimp_corpus_baseline.py /tmp/aimp-census    # census.tsv -> corpus-baseline.tsv
```

Confirm it took: the census prints `census: <n> skin(s), <k> loaded`; the recorder prints `recorded <n>
skin(s), <k> ok`. `AIMP_CENSUS_OUT=<file>` is the flag the census sets on the gate.

A larger corpus you collect yourself (for example skins downloaded by hand from the aimp.ru catalog)
is measured the same way with `--corpus <dir>`. No downloader ships in the repository.

## Output grammar

```
HARNESS <count> skin(s) from <path>
SKIN <file>
  FORMAT <acs5|acs4|project> NAME <name> AUTHOR <author>
  ENTRIES <n> IMAGES <n> WITH_PIXELS <n> RESOURCES <n> LOAD_MS <ms>
  FORM items=<n> controls=<n>
  WARN [AM####] <message>
  FATAL [AM####] <message>
  DOCKED <form>                                                     (held by a dock site in the main form)
  COMPANION <form> "<title>" visible=<initial> <w>x<h>|NO_SIZE   (each also renders to <skin>-<ext>-<form>.png)
  RENDER <w>x<h> <png path> | RENDER NO_SIZE | RENDER EMPTY
RENDERED <n> of <m>
```

Without the last two flags the probe draws the default state: its sample player
(`AIMPSkinPlayerSnapshot.probe`: a sample title, volume 0.7, dark) stopped, the first tab of every
tabbed group. Either way it first runs the skin's load scripts (`AIMPSkinScript.Engine.loaded`), as the
window does when the skin is shown.

## The oracle

Real AIMP 5.40 under Wine, in `~/Library/Application Support/NullPlayer/AIMPOracle`. Observe it
black-box only: no AIMP code is read or decompiled. Capture its windows, never the full screen.

| Path | What |
|---|---|
| `downloads/aimp_5.40.2731_w64_no-installer.zip` | the build: v5.40.2731 (12.11.2026), 64-bit, no installer. sha256 `46eefcf1aaf62b50aecc9fc31552775897f2b952918d2c13d677ca2d1cd7b681`. aimp.ru publishes hashes for its installers only, so this one was taken at download (2026-12-10) |
| `aimp-pristine/` | the unpacked zip, untouched |
| `prefix/` | the Wine prefix; AIMP in `drive_c/AIMP`, test skins in `drive_c/AIMP/Skins` |
| `winewins` | `scripts/sonique_winewins.swift` compiled: it lists every window owned by Wine (`id x y w h title`), or with process ids as arguments only those processes' windows (`aimp_oracle.sh` passes AIMP.exe's) |

**Applying a skin.** AIMP has no command line for it. The portable build (`AIMP.ini`'s `UserMode=0`)
keeps its profile in `drive_c/AIMP/Profile/`. Before launch, write `Skin=<file name>` (for example
`Skin=28_Kenwood_KX-800.acs3`) in the `[Skins]` section of `Profile/AIMP.ini`, and AIMP opens on that
skin. The file is UTF-16LE with a BOM and CRLF line ends. Each skin's own state (window positions,
script state such as IZOT's `[ToneControlScript] Position`) is in `Profile/Skins/<skin name>.ini`:
delete it for a first-run state. AIMP writes `Profile/AIMP.ini` and the skin's file only on a clean
exit: its own close button, or `WINEPREFIX=<AIMPOracle>/prefix <wine> taskkill /im AIMP.exe` (no
`/f`: Wine sends the close message). `wineserver -k`, and so `aimp_oracle.sh --quit`, saves nothing.

**Reading state back.** What a control set is in the saved profile, which makes it a check
independent of the screen: the sound effects are `[AIMPSoundOut.DSP]` (`TrueBass`, `Enhancer`,
`Reverb`, `EchoDelay`, `Chorus`, `Flanger`; 0 is off), each window's bounds are `[<form>] Position`
in the skin's file. Copy the section, act, close cleanly, diff.

**Older skins are converted.** The first time AIMP opens an `.acs3` skin it writes its own `.acs5`
conversion, and moves that and the original (renamed `<skin>.acs3.bak`) out of `Skins/` into
`Profile/Skins/`. Open it again by its new name (`Skin=Tunes.acs5`). The conversion is AIMP's own
reading of the old format, a reference for the `.acs3` importer.

**`scripts/aimp_oracle.sh <outdir> <skin file>…`** opens each skin afresh in its first-run state and
writes `<outdir>/<skin>_<n>.png`, one per AIMP window, with a line `<skin> <n> <w> x <h> at <x>,<y> <title>`
for each (points, top-left origin, as `winewins` lists them). `AIMP_PLAY=<file>` plays that file in
every skin and `AIMP_SETTLE=<s>` is the wait before the capture (default 3). It leaves AIMP running on the last skin; `--quit` stops it. It looks for the skin in
`Skins/` and then in `Profile/Skins/`. It captures only AIMP.exe's windows (Sonique's, if it is up too,
are left out), and only windows at least 100 × 60 pixels: a smaller one, such as a 69 × 23 tooltip, is
not captured, so capture it by hand with `screencapture -l`. The exit status is 1 when a skin is not
found, a capture fails, or a skin shows no window.

**Captures.** `screencapture -x -o -l <id>` on one of AIMP's windows returns the bounding box of
that window and every AIMP window touching it, the others drawn in (the Kenwood deck's capture shows
its playlist on top; EuphoriaLux's 370 × 310 main window captures as 656 × 310, its Equalizer
docked beside it). `winewins` lists windows front to back. Crop by the listed geometry, as
`aimp_visual_diff.py` does, or move the other windows away first.

**Pairing AIMP with NullPlayer.** `scripts/aimp_visual_pair.sh <outdir> <skin file>…` (file names
as in NullPlayer's `AIMPSkins`) plays the same track (`AIMP_PLAY`, default the music test file
`01-hackbeat.mp3`, see below) for the same time (`SETTLE`, default 10 s) in both players: AIMP
through `aimp_oracle.sh`, NullPlayer through `launch.sh aimp:<skin>`, its main window captured
alone and nothing hidden: hiding Playlist Editor blanks a playlist the skin draws inside its main
window (Soot, WMP8, EuphoriaLux2), which a first 50-skin run mistook for see-through bodies.
`scripts/aimp_visual_diff.py` takes AIMP's main window as the one captioned with the track
("artist - title" from its tags, by `ffprobe`, else the file name), crops it from its capture,
masks AIMP windows lying over it, and writes an AIMP | NullPlayer | difference sheet.
`<outdir>/results.tsv` has a row per skin: `ok` with the size match and the share of pixels
differing by more than 48 on a channel, `aimp-covered` when another AIMP window hides most of the
main one (Redly's Skin options, Terran's library frame), `aimp-no-main` when no AIMP window carries
the caption (-Flo-4K's Quick Guide, Euphoria_Lux_Compact's Skin options; the largest window is not
guessed), `aimp-unaligned` when the capture's size fits no one set of nearby windows, or
`aimp-offscreen` when AIMP's main window reaches past Wine's screen (the main display) and its
capture is clipped (4K skins). About 45 s a skin. The share ranks nothing by itself: animation and
player state (reels caught at another angle, the clock a second apart, the volume) differ in every
pair, so read the sheets. The 797-skin run of 2026-12-11 is kept in
`AIMPOracle/pairs/2026-12-11-corpus/` (`results.tsv`, the sheets, `aimp/` and `np/` captures,
`ocr.tsv`); `AIMP_TASKS.md` rows 77–86 come from it. Text in the captures is counted with
`scripts/capture_ocr.swift` (Vision; a floor, as small or stylised text is missed; a file it
cannot read is named on stderr and fails the run).

**Play music, not a tone.** A pairing or any visual check plays one of the established music
test files (`scripts/testdata.sh path music`: six real tracks), never `tone60.wav`. A steady sine
does not drive the visualizations the way music does: a spectrum shows one bar, a scope one flat
wave, level meters sit still, so what a skin's visualization display draws is not exercised. The
2026-12-11 corpus run still used the tone; its visualization findings (`AIMP_TASKS.md` row 81) are
to be re-measured with music. Accepted by the maintainer, not to be logged (2026-12-11): NullPlayer's
playlist entry adds the album (`Kevin MacLeod - Hackbeat - Royalty Free`, the app-wide row setting),
and a track's length may read a second apart (`4:02` against AIMP's `4:03`).

**Hover and click.** Raise AIMP first (`skills/app-control/scripts/winhelper raise <pid of
AIMP.exe>`), then post `CGEvent`s at screen points with `scripts/oracle_poke.swift` (`poke
move|click|rclick|scroll|drag <x> <y>`; build it into `AIMPOracle/poke`, as its header says): Wine
takes input only while frontmost, and `winhelper click` refuses any window but NullPlayer's. A
tooltip is a window of its own, titled with its text: hovering Aurorae v1.6's `MenuBtn` makes
`winewins` list `… 69 23 Main menu`. Move the pointer twice (a step off, then on) and wait 2.5 s; a
single move can miss. The wheel turns a knob (`poke scroll`); a drag on IZOT's knobs did nothing.
Wine's screen is 1800 × 1169 here: window points are Wine's, so a window taller than the Mac's
screen still takes input along its bottom. AIMP's visualization is **(disabled)** on the oracle's
profile, so a skin's visualization display shows its picture; right-click the display for the menu
(Album Art, Analog Meter - Classic or Night) and set it back to (disabled) before quitting, or every
later capture differs (row 81).

### Rebuilding the oracle install

1. Download `https://aimp.ru/files/desktop/builds/aimp_5.40.2731_w64_no-installer.zip` (the "build
   without the installer" link on aimp.ru's download page; older builds are under Old Versions) into
   `downloads/` and check the sha256 above.
2. `WINEPREFIX=<AIMPOracle>/prefix "$HOME/Applications/Wine Devel.app/Contents/Resources/wine/bin/wineboot" -i`
3. Unzip into `aimp-pristine/` and copy its `AIMP/` folder to `prefix/drive_c/AIMP`. No installer and
   no wizard: the zip is the program.
4. Copy test skins into `drive_c/AIMP/Skins/`.
5. Start it: `cd prefix/drive_c/AIMP; WINEPREFIX=<AIMPOracle>/prefix WINEDEBUG=-all <wine> 'C:\AIMP\AIMP.exe'`.
   On first run AIMP shows its "Skin Settings" dialog (the built-in skin's Classic / Standard /
   Modern layout); close it. Quit it from its own close button once, so `Profile/AIMP.ini` exists.

**Use the 64-bit build.** The 32-bit one (`_w32_no-installer.zip`) starts under Wine 11.18 but never
shows a window, logging `err:virtual:virtual_setup_exception nested exception on signal stack`.

## Corpus measurement

What every skin asks of the player, and what NullPlayer answers, without opening a window:

```bash
scripts/aimp_feature_index.sh <out> [--corpus <dir>] [--allow-dirty]   # <out>/features.tsv, ~2 min
scripts/aimp_demand.sh <out>/features.tsv > demand.tsv                  # ranked by reach
scripts/aimp_demand.sh <out>/features.tsv --check skills/aimp-skin-guide/reference/function-map.md
```

The index writes only under `<out>`; nothing keeps the inputs. To retain them under the measured
revision (the map's inputs, below), copy them after the run:

```bash
rev=$(git rev-parse --short HEAD)   # as the index prints it
kept="$HOME/Library/Application Support/NullPlayer/AIMPCorpus/function-map-$rev"
mkdir -p "$kept" && cp <out>/features.tsv <out>/test.log "$kept"/ && cp demand.tsv "$kept"/demand.tsv
```

- **`AIMPStaticDemandTests`** (opt-in, `AIMP_FEATURES_OUT`) loads each skin, walks its controls,
  links, gates, skin-built menus and compiled scripts, and writes one row per use: `skin`,
  `sha256`, `load_ms`, `kind`, `feature`, `implemented`, `count`. Kinds: `action`, `provider`
  (`prv….Pin`), `menu`, `field` (a template's `%field`), `hint` (an action key with no `Hint`:
  AIMP titles it by the action, NullPlayer shows nothing), `host-call` and `script-member` (both
  all answered today), `form` (a window, opened or not) and `load`. AIMP 2 and AIMP 3.0 skins get no
  `form` rows: their readers build the windows from `mainlayout`/`MainFrame`.
- **`implemented`** is the engine's own predicate: `AIMPAction.isHandled`; a provider whose link
  resolves to something other than `AIMPSkinSource.value`, that a control moves, or that a display
  drawing itself takes (spectrum, EQ curve, cover, waveform), never a sound effect;
  `AIMPSkinPopup` (`player-menu` where NullPlayer's own menu opens instead; `no` for a dimmed
  popup that opens nothing); a named `PopupMenu` the control's input never opens is a `no` menu row;
  `AIMPSkinTemplate.knows`, per form (`%Time` a field, `%time(` a call: two rows). A provider whose
  source is the sleep timer reads 0 and is `no`; `CopyToClipboard` is a `script-member` `no`, since the
  bridge drops it (batching calls are answered: they change nothing NullPlayer draws). An action's `isHandled` is an upper bound: the map's `mapped` rows are
  each traced to their case in `AIMPSkinAudioEngineHost.perform` or `AIMPSkinMainView.perform`.
- **`aimp_feature_index.sh`** refuses a dirty tree unless `--allow-dirty`, and checks every archive
  has a `load` row. **`aimp_demand.sh --check`** fails on an unanswered feature with no map row, or a
  `mapped` row the index finds unanswered; run it after answering a feature or adding skins, and
  regenerate the map's rows from `demand.tsv` with **`scripts/aimp_function_map.py <demand.tsv>
  <rows.md> docs/aimp/control-assignments.md`** and paste them over the map's table (the third
  argument refreshes that doc's *Skins* column in place). A decision about a feature (wired, seen in
  AIMP 5.40, its counterpart) goes in that script's `NOTES` table first, so the map is always its
  output. A note applies whether or not the index finds the feature answered, except that a `mapped`
  note never marks an unanswered feature mapped.
- **The map's inputs are kept** in
  `~/Library/Application Support/NullPlayer/AIMPCorpus/function-map-<rev>/`
  (`features.tsv`, `test.log`, `demand.tsv`; rev `849f97d1` today): regenerating from them reproduces
  the map's 422 rows exactly. Nothing writes that directory: a new run's inputs are copied in by the
  commands above, under the rev it was measured at.
- **The controls with no NullPlayer function**, with the maintainer's assignments, are
  `docs/aimp/control-assignments.md`: the map's unmapped `action`, `menu` and control `provider`
  rows. A control is wired only to the function assigned there.

## Resizing live

`skills/app-control/scripts/winhelper resizedrag <windowid> <x> <y> <dx> <dy> [--steps n]
[--interval ms] [--captures dir] [--every k]` presses at a window's sizing corner, drags out by
`dx,dy` and back, and reads the window's frame after every step, from outside the app, so a `.wal`
skin is measured by the same driver: `SUMMARY lag_pt lag_ms sizes_shown`. Its captures race the
window and can show it clipped while it grows; judge the picture by the trace's mismatch lines, or
by a full-screen capture taken right after a step. Run each skin twice: one run can differ by 2×.

## Harness checks

Each instrument checked once against an independent route (2026-12-10, `feature/aimp-function-map`).
Re-check one after changing it.

| Instrument | Independent route | Result |
|---|---|---|
| Load census (`aimp_skin_census.sh`, `AIMPCorpusLoadTests`) | re-run over `AIMPSkins`, diffed with `AIMPCorpus/census-c20baa3c.tsv` | identical: 797 skins, 793 loaded, 4,022 of 4,022 scripts; 178 s wall time |
| The four rejections | the files, read by a reader written from `format.md` alone | agree. `ASC_AS6002S` 3.25 GB (AM0002, 1 GiB); `JD_Vifaru`'s `SliderMasked.Skin.myimg` 1 × 85,536 px, its pixel bytes 342,144 = 1 × 85,536 × 4 (AM0006, 16,384 a side); `Reloop-RP-7000-GLD-4K`'s `Tonarm.Skin` 299,625 × 1,646 px, 235 frames (AM0007, 268,435,456 px); `Dark Lagoon v2.3.acs3` is `ACSP` version 0x20 (AM0011) |
| `AIMP_DUMP_FILES` `DUMPED n of m` | `m` against the entry count of the same reader | agree on all 272 `.acs5` and `.acs4` loaded; 0 `DUMP_FAIL` over the corpus. A rejected skin is not dumped |
| Pictures decode only when drawn (`loading.md`, AM0007) | peak memory of a static load | holds: the 10 largest skins (2.73 GB) load in 23 s at 1.55 GB peak, where Mayak-203 alone holds about 1.1 Gpx (4.4 GB decoded) |
| `AIMP_RENDER_LIVE` "presses every safe control" | `AIMP_RENDER_TARGETS` on Kenwood KX-800 and IZOT | overstated, now corrected above: knobs, sliders and seek bars are never pressed, and the flag needs `AIMP_RENDER_OUT` |
| Static feature index (`AIMPStaticDemandTests`) | every `ac…`/`prv…`/`pm…` name in the corpus's dumped forms and scripts (`AIMP_DUMP_FILES`), grepped, against the index's names per skin, forms the index lists as never opened left out | first run: 415 skins with names the index lacked. Fixed: form rows read archive names lower-cased, a binding's `pm…` source, skin-built menus' items, AIMP's default running line (`%Chapter`) and the loose `ac` prefix (`Action`) no longer counted, script variables not counted as host calls. Left: 50 skins. 43 only in `Schema.xml` (shared resources); 3 not references (SLIDER's control named `acEQ`, a language key in A4's `Hint`, Soot's routine `acSetState`); and two small misses, not fixed: a `PopupMenu` property on something not walked as a menu key (Eclipse, Trident 3, Revoluted, UrbanStyle, Soot's playlist), and a menu or action name passed as a string to a script call other than `ExecuteAction` (Kenwood KX-4520, Technicss, Astra-205-4K, Denon Classic Style) |
| The index's `prvVisual.DisplayValue` | the controls behind the links, from the dump | 1,601 `SpectrumDisplay`, 386 `VisualDisplay` and 405 waveform and spectrogram links: drawn by the control kind from NullPlayer's analyzer, so answered; the index counted them unanswered in 358 skins until displays that draw themselves were counted |
| `hint` rows (AIMP titles an untitled key) | hover in AIMP 5.40, positive control first | IZOT's `ChangeReelL` (a `Hint`) shows "Choosing a tape brand"; `StopBtn` and `PrevBtn` (none) show "Stop playback" and "Previous track (F1)" |
| IZOT's True Bass knob against the oracle | the wheel over `TrueBassSlider…`, then `[AIMPSoundOut.DSP]` after a clean close | `TrueBass` 0 → 0.100000001490116; `Enhancer=1` left from the Kenwood click |
| Kenwood KX-800's keys against the oracle | clicks in AIMP 5.40, window captures before and after | play and stop agree (`acPlayerPlay`, `acPlayerStop`); the EQ switch latches its own picture and opens no window, as `acEqualizerSwitch`; `Btn_Menu` opens AIMP's main menu (About, Help, Open files, Open folder, Scheduler, Sound Effects, Lyrics Box, Music Library, Playlist, Utilities ▸ Tag Editor / Audio Converter, Preferences, Plugins, Skins, Hotkeys, Exit); the `Enhancer` knob (`prvEnhancer`) turns on a click in AIMP and is inert in NullPlayer (`AIMPSkinLayout+Controls.swift`, sound effects drawn but locked) |

## Render diffs from review round 4

Hosting NullPlayer's library browser changed what the probe draws for a skin's library lists: a
`MLGroupingTree` or `MLTable` renders as its list's fill (`Look.libraryArea`), where it used to render
AIMP-style rows from a sample library. The window puts the real browser over that area. A render diff
confined to a library list area is therefore expected against a baseline taken before; anything else
is a regression. The playlist's selection is a set since then, so a baseline with a selected row
would also differ in its highlight.
