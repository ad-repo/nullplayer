# Plexamp skins harness

The only place a Plexamp probe flag, corpus command or oracle step is documented.

## The corpus

Outside the repo, never committed. `PlexampSkins` holds the skins (bundled demos as `<name>.json`,
gallery downloads as `.plexampskin`); `PlexampSkinGallery` holds the site's preview pictures, the
demo index and copies of the spec.

1. Count what is there; print the count, never assert one.

```bash
find "$HOME/Library/Application Support/NullPlayer/PlexampSkins" -maxdepth 1 -type f \( -iname '*.json' -o -iname '*.plexampskin' \) | wc -l
```

Confirm it took: a number (101 on 2026-12-29: 43 demos and 58 gallery skins).

2. Refresh the bundled demos from the site's index.

```bash
C="$HOME/Library/Application Support/NullPlayer/PlexampSkins"; G="$HOME/Library/Application Support/NullPlayer/PlexampSkinGallery"
curl -sSL -o "$G/index.json" https://caldera.homes/music/skins/docs/demos/index.json
python3 -I -c 'import json,sys; [print(s["source"]) for s in json.load(open(sys.argv[1]))["skins"]]' "$G/index.json" \
  | while read u; do curl -sSL -o "$C/$(basename "$u")" "$u"; done
```

Confirm it took: the count in step 1 again, and no file under 1 KB (`find "$C" -size -1k`).

3. Add the gallery's skins: its list (`/api/skins?sort=new|trending|loved`, 50 each, no paging) needs the user's
API token, `PLEXAMP_TOKEN` in `~/.zshrc` (never print it); a skin's feed at the engine's level gives its bundle.
A skin only on the gallery's front page (Tension) is in none of the lists. Keep `gba-sp` at version 1, the one
Plexamp's oracle captures wore, until it is captured again.

```bash
source ~/.zshrc >/dev/null 2>&1
for s in new trending loved; do curl -sS -H "Authorization: Bearer $PLEXAMP_TOKEN" "https://caldera.homes/music/skins/api/skins?sort=$s"; echo; done \
  | python3 -I -c 'import json,sys; [print(k["slug"]) for l in sys.stdin if l.strip() for k in json.loads(l)["skins"]]' | sort -u \
  | while read s; do [ -e "$C/$s.plexampskin" ] || ls "$C/$s.json" >/dev/null 2>&1 && continue
      u=$(curl -sSL "https://caldera.homes/music/skins/feed/$s.json?level=35" | python3 -I -c 'import json,sys; print(json.load(sys.stdin).get("bundle",""))')
      [ -n "$u" ] && curl -sSL -o "$C/$s.plexampskin" "$u"; done
```

Confirm it took: the count in step 1 again, and every new bundle holds a `skin.json` (`unzip -l`). The skins'
licences differ: three are all rights reserved (`ipod-classic`, `lucid`, `obsidian-kintsugi`), fine to wear here
for testing but never to copy elsewhere (P36).

4. What the skins use: how many hold each node, action, icon, font, top-level key and kind of file.

```bash
python3 -I skills/plexamp-skin-guide/scripts/census.py
```

Confirm it took: `CENSUS skins=<the count in step 1> bundles=…`. When it moves, update `format.md` § *What the corpus uses*.

## The render sweep

Every corpus skin drawn portrait (390×844) and landscape (844×390) at 2x with `PlexampFixture`'s
track, cover and queue, one PNG each. It draws two frames a size: the first publishes the `as`
nodes' geometry the second reads. It raises no event and drives no control: it proves the default state only.

1. Run it, naming where the pictures go.

```bash
PLEXAMP_RENDER_OUT=/tmp/plexamp-sweep swift test --filter PlexampRenderSweepTests 2>&1 | grep PLEXAMP_RENDER
```

Confirm it took: `PLEXAMP_RENDER skins=<n> out=… operations=… failures=0`, and `<n>` × 2 PNGs in the folder.
`operations` is the heaviest frame's; the test fails past half of what a frame may take (`PlexampLimits`). Lucid's,
reading a cover as it arrives, is 13.2 million of the 60: a lower limit cuts it short and changes its colours.

   `PLEXAMP_RENDER_SKINS` (comma-separated names) limits it to those skins; `PLEXAMP_RENDER_FRAMES`
   draws that many frames a size (2 by default), the clock moving a 60th of a second each, so a
   `feedback` trail builds up. The feedback and frosted-glass skins at 30 frames take 150 s:

```bash
PLEXAMP_RENDER_OUT=/tmp/plexamp-sweep-feedback PLEXAMP_RENDER_FRAMES=30 PLEXAMP_RENDER_SKINS=amp,apollonian,bloom,canon,datamosh,delay,dusk,hud,kaleido,liquid,marble,morphogen,phonautograph,phosphor,rose,scope,trinitron,washi,glass,rain swift test --filter PlexampRenderSweepTests 2>&1 | grep PLEXAMP_RENDER
```

   Confirm it took: `PLEXAMP_RENDER skins=20 … failures=0`. Marble's marbling moves only for 2 s
   after a track change, and the fixture's track changed 12 s before, so it stays blank here.

2. Pair each render with the site's preview picture, eight pairs a sheet (ImageMagick's `montage`).

```bash
R=/tmp/plexamp-sweep; G="$HOME/Library/Application Support/NullPlayer/PlexampSkinGallery"; S=/tmp/plexamp-sheets; mkdir -p $S
files=(); for f in "$G"/*.jpg; do n=$(basename "$f" .jpg); [ -f "$R/$n-portrait.png" ] && files+=("$f" "$R/$n-portrait.png"); done
k=0; while [ $k -lt ${#files[@]} ]; do montage "${files[@]:$k:16}" -tile 8x -geometry 180x390+4+4 -background '#444' $S/sheet$((k/16)).png; k=$((k+16)); done
```

Confirm it took: `sheet0.png`… in `$S`, each a row of gallery/render pairs. The gallery pictures
show other tracks than the fixture's: compare structure and colour, not words.

## Frame cost

What a frame costs, headless and in the window. A skin under 16 ms draws at 60 fps; the window draws
each frame on its own thread (`PlexampSkinMainView`) and shows it at the next display tick.

1. Headless: six skins (`PLEXAMP_FRAME_SKINS` for others) at 390×760 points, 2x, the clock moving a 30th
   of a second a frame. `PLEXAMP_FRAME_SIZE=960x640` measures the desktop window's size instead, and
   `PLEXAMP_FRAME_COUNT=300` draws that many frames a round, long enough to `sample` (step 3).
   `PLEXAMP_FRAME_PLANES=1` draws each frame in planes, as a shape has it (`shapes.md`).
   `PLEXAMP_FRAME_SCROLL=1` measures a swipe into the queue and back (with the queue below: `beside` is off, as a column takes the scroll away). A swipe should cost what a still page does:
   Bleeding Edge took 247 ms a frame against 24 until layers were bounded on a scrolled page too (`layerArea`).
   `PLEXAMP_RENDER_SCROLL=400` has the render sweep's queue picture stop partway, where that bound can go wrong.
   `PLEXAMP_FRAME_RESIZE=1` measures a live resize: a size of its own every frame, at a resize's density.
   A window at least as wide as tall has the queue beside the player, as live. Measure with nothing else running.

```bash
PLEXAMP_FRAME_SIZE=960x640 PLEXAMP_FRAME_SKINS=glass,flow swift test --scratch-path <folder> --skip-build --filter PlexampFrameCostTests 2>&1 | grep PLEXAMP_FRAME
```

Use the same `<folder>` as the optimised build above, with `--skip-build` so it runs those artifacts. Without
`--scratch-path` it runs the unoptimised debug build in `.build`, which is slower.

Confirm it took: a `PLEXAMP_FRAME <skin> ms=… draw=… sh.gpu=…` line a skin.

2. Live, which the headless test can't stand in for: the music moves things there (a cover's `pulse` scale,
   the seek bar). Launch with the frame log on and play, then read the log, nothing attached (`sample`
   slows what it measures).

```bash
PLEXAMP_FRAME_LOG=1 skills/app-control/scripts/launch.sh plexamp:glass --no-play
skills/mcp-server/scripts/mcp-call.sh play '{"query":"The Cult Love"}'
grep PLEXAMP_LIVE /tmp/np.log | tail -3
```

Confirm it took: `PLEXAMP_LIVE fps=… ms=…` every two seconds. A resting skin logs about 4 fps; skip a
track to make one move. `dropped=` counts frames the pool had no free surface for; it should stay 0.
`same=` counts frames that came out like the one before, and `gap=` is the longest wait between two, in ms: about 17 while anything moves.
A gap near 300 in a song is the skin put to rest in the middle of it (#1386).
Measured 2026-12-31, debug build on an M5, as a share of one core: Starline Terminal 113% playing (60 fps) and 34% paused (3.5 fps), iPod nano 85%
and 27%. Resting after two identical frames instead of a second of them, they took about 77% and 50% playing, at 23–32 and 9–11 fps.
Measured 2026-12-26 at 960×640 on a Retina screen: Glass 60 fps at 11.8 ms, Flow 12.8 ms, Lava 14.1 ms,
Canon 13.4 ms (it was 37 ms before its backdrop was kept, below).

What keeps a frame cheap, in `PlexampRenderer+BackdropCache.swift` and `+Effects.swift`: the root's leading
backdrop layers (box, art or shader, no transition or backdrop blur) are drawn once off-screen and copied in
while their signature (frames, the state their keys read, the cover, shader uniforms) holds, from the second
frame it does, so one that never stands still (Lava's) is drawn straight; a wide blur
reuses its output while the small layer under it is byte-identical; and beside its queue the backdrop is
drawn once, the window's size (`paintWindowBackdrop`), not again the player's. The headless fixture has no cover, so it
misses a blurred-cover backdrop's cost: Canon measures 20 ms there and 13 ms live.

What a large window costs is compositing pixels on the CPU (issue 1342). Crossbar full screen, 1800×1130 points at 2x
with its queue beside it, draws in 15.8 ms and holds 57–60 fps live on an M5, optimised; it took 30.7 ms before the last
three rules below. **Judge speed on optimised code**, which the debug build isn't (Crossbar adds 4 ms there). The tests
don't compile in release, so build the debug configuration optimised, in a folder of its own:
`swift build --build-tests --scratch-path <folder> -Xswiftc -O`. The rules:

- **Bound every layer.** An unbounded transparency layer is the window's size, and a shadow on it blurs the whole window
  on the CPU. `layerArea` returns nil only where the tree can't tell (`spread`); a new node property that moves paint
  goes in `movers` and is bounded there.
- **Never draw a picture under a context's alpha**: that path is some eight times slower (6.4 ms against 0.8 for
  1300×1300). `draw(flipped:in:opacity:)` fades the pixels first, and `drawLayered` ends a layer that way.
- **One drawing needs no layer** (`paintsOnce`): it takes the opacity and blend itself. Particles are layered only where
  they overlap.
- **Bound by the clip (`shownPixels`), never by the bitmap's edges.** Inside a transparency layer the device's origin is
  the layer's, so the bitmap's edges cut off what is drawn there (queue covers and glows went missing that way).
- **Take a picture's memory from `PlexampBufferPool`** (`premultipliedSRGB`, `makeOutput`). Fresh memory is mapped page by
  page as it is touched: 1.3 ms a full window, twice the blend. `picture()` hands a context's pixels over with no copy,
  so draw into it no more. Keep the `CGImage`, never its bytes as `Data`: bridging copies them, or outlives them.
- **Blend a large picture through the draw context** (`PlexampDrawContext.draw`): it goes straight onto the bitmap over
  every core, 0.7 ms against 2.2. Whatever sets a clip that isn't a rectangle, a blend or a shadow
  passes on `covered`, as Core Graphics can't be asked, and a transparency layer round nodes is opened only with
  `PlexampDrawContext.transparencyLayer`: inside one, the context's `data` is still the bitmap under it.
- **Keep what looks the same**: a shadow is cast again only round what changed in its layer, a node standing at an angle
  keeps its turned picture, and the queue's foot fade is drawn once.

A live resize (a dragged edge, the green button) is drawn at half a Retina screen's density, and a step waits for its frame
only when the picture on screen is more than a sixth off its size (`PlexampSkinMainView.passes`). A frame that overruns
its tick is shown, and the next started, as it comes in (`showLateFrame`).

When comparing two sweeps with Pillow, convert to RGB first: `getbbox()` on an RGBA difference looks only at alpha, and
calls any two opaque pictures identical.

Telling a frame at rest, by comparing its bytes with the last one's, costs 0.03 to 0.27 ms of a 15 to 29 ms frame
(debug build), so it needs no cleverer test.

`CGImage.dataProvider.data` does not copy a picture's bytes on this macOS: a 3600×2260 picture from a raw-buffer provider
returns in 0.0003 ms and points at the same memory (measured 2026-12-29), so reading a picture's pixels that way is free.

3. Where the time goes: `sample <pid> 4 -file out.txt` while it plays, and total the samples under the
   `NullPlayer.PlexampFrames` thread (the frame) and `com.apple.main-thread` (inputs and showing it) by
   the `NullPlayer` caller and the library call beneath it.

## The other gates

| Test | What it proves |
|---|---|
| `PlexampCorpusParseTests` | every program, shader, item program and node expression parses |
| `PlexampSkinLanguageTests` | the language's semantics, and every corpus program compiles |
| `PlexampCorpusLoadTests` | every skin loads and expands both orientations; every node expression compiles |
| `PlexampLimitsTests` | a malformed skin (recursion, endless loops, deep nesting, a style naming itself) is refused or cut short, on a 512 KB stack |
| `PlexampShaderTests` | every corpus shader translates to Metal and compiles; a shader draws its pixels |
| `PlexampPlanesTests` | every corpus skin draws in planes, and how near they come to Boxed's frame put back together (`PLEXAMP_PLANES <skin> off=… clear=<backdrop>/<player>/<queue>`; `PLEXAMP_RENDER_SKINS` and `PLEXAMP_RENDER_OUT` as the sweep) |
| `PlexampShapeTests` | a shape's way through its meshes and back, its picture, its window, each skin's choice |
| `PlexampShadowTests` | a shadowed group drawn with its shadow kept looks as Core Graphics' shadowed transparency layer does |

## The oracle

Plexamp desktop (the one copy `plexamp_app.sh` finds; 5.1.0-beta.6 on 2026-12-31) wears each corpus skin
through its Skins Folder: `oracle_capture.sh` rewrites the worn skin, `~/PlexampOracle/oracle/skin.json`
(named Oracle), and Plexamp re-applies it within a second. Plexamp's Debug File Server (Settings ›
Debugging, there since 5.0.2 at the latest) is off, and nothing here uses port 32500's `/debug/…` routes; its companion routes (`/player/timeline/poll`, `/player/playback/pause|seekTo`) answer.

One-time setup in Plexamp, by hand or by clicks (or a `drag`) posted with `plexamp_click.swift` (it refuses any point
not on Plexamp's window): open the full-screen player, its ⋯ › Skin… › the picker's ⋯ › Skins Folder… →
`~/PlexampOracle`, then wear **Oracle**. Never type into Plexamp without a text field or panel focused:
its keys are shortcuts. The script wears a plain colour first and stops if it doesn't show, and a reference capture without
its skin's background is `AWAY`, which `qualify` refuses; look at one capture all the same.

1. Put both players in one state: the same album, paused at the same place, the same volume.

```bash
H='X-Plex-Client-Identifier: oracle'
curl -s -H "$H" "http://127.0.0.1:32500/player/playback/seekTo?offset=90000&commandID=1" >/dev/null
curl -s -H "$H" "http://127.0.0.1:32500/player/playback/pause?commandID=2" >/dev/null
C=skills/mcp-server/scripts/mcp-call.sh; $C set_playback '{"position":"1:30"}'; $C transport '{"action":"pause"}'; $C set_playback '{"volume":100}'
```

Confirm it took: the timeline poll shows `state="paused" time="90000"`, and `now_playing` `⏸ … 1:30`.

2. Capture Plexamp (Desktop window, 960x640 1280x800 640x900 by default; `PLEXAMP_ORACLE_SIZES` for others).

```bash
skills/plexamp-skin-guide/scripts/oracle_capture.sh "$HOME/Library/Application Support/NullPlayer/PlexampOracle/run1"
```

Confirm it took: `ORACLE skins=<n> sizes=3 …` (`run1` holds the 47 of 2026-12-25), and `state.txt` holds the paused timeline.

3. Capture the debug build in the same state (`launch.sh plexamp:<skin> --no-play`, then step 1), or
render it headless in the oracle's state (`PlexampOracleFixture`, the cover cropped from a capture as
`PlexampOracle/cover-oracle.png`, never `cover.png`, which a `PLEXAMP_DUMP_COVER` run overwrites, and the track's
`seekprint` as Plexamp draws it, 64 heights read off Flurry's seek bar into `PlexampOracle/seekprint-nirvana.json`), and compare.

```bash
P="$HOME/Library/Application Support/NullPlayer/PlexampOracle"
skills/plexamp-skin-guide/scripts/nullplayer_capture.sh "$P/np-run1"
PLEXAMP_ORACLE_RENDER_OUT=/tmp/plexamp-oracle PLEXAMP_ORACLE_SKINS=wheel swift test --filter PlexampOracleRenderTests
python3 -I skills/plexamp-skin-guide/scripts/oracle_compare.py "$P/run1" "$P/np-run1" "$P/cmp-live1" > "$P/cmp-live1.tsv"
```

Confirm it took: `CAPTURE skins=<n> …` (name skins after the folder to capture only those), `PLEXAMP_ORACLE_RENDER skins=1 …`, and the TSV ranks every pair
(mean difference 0–255, share of pixels off by more than 24), a sheet per pair beside it.

`PLEXAMP_ORACLE_PALETTE=4b4044,670c17,760416,761320,880b1e` draws with the colours Plexamp picked from the oracle's cover, so what still
differs isn't the palette's (P30).

### Measured from the oracle

| Fact | Evidence |
|---|---|
| Plexamp opens in its Desktop window, 960x640; Compact is 336x608 (the phone layout, no full-screen player kept); Classic is its own mini player | Window menu, `winid` sizes |
| The queue is beside the player wherever that leaves the player 320 points, at the whole window's scale; a tall window too, since 5.1 (5.0.1 kept it below there) | `PlexampQueueTests.testTheColumnIsAsWideAsPlexampsInAnyWindow`: ten probes at six sizes in 5.1.0-beta.6. The window is never under 552 points wide |
| Plexamp's theme is Dark whatever the Mac's appearance (`dark` true) | Delay and Rose dark on a Light Mac |
| `{end}` shows the whole length until tapped | Wheel 5:27 at 1:31 |
| Above the 600-point reference the desktop zoom cancels out; it shows below it | Delay at 640x900 identical at zoom 1 and 0.8 |
| A skin that sets `belowLong` grows no further than its longer side over `belowLong`, whatever its shorter side allows | `scripts/probes/probeb.json` worn at 960x640, 1280x800, 700x600 and 640x900 (`probe-scale/`): 0.97, 1.21, 0.91, 1.36 |
| A column given as a share is that share, with no least; one given in points is at the whole window's scale; with neither it is 38%, and at least 320 points at that scale | the same probes |
| A skin with a `below` and no `queueAt` follows Side by side, unless it is stamped for a level below 18 (`published.requires`) | the same probes, stamped 17, 18 and not at all |
| A skin with no `landscape` tree leaves a landscape window (from 1.3 wide) to Plexamp's own player | the probes, before `"landscape": "root"` |
| The desktop window's top inset is 28 window points, under the traffic lights: a `safe` node is padded clear of it, and the column pads its top by it; the side and bottom insets are 0. The window gives the skin these 28 whatever height the system's title bar is (`PlexampSkinStage.desktopTopInset`; 32 on current macOS) | `scripts/probes/probec.json` at 960x640 and 640x900 |
| A skin worn while paused: `time` and `dt` stay 0, `realTime` and `changed` count from 0 as it goes on | `scripts/probes/probeg.json` at 5.4 s: 0, 0, 5.4, 5.4. A probe's layout style may not read an input (Plexamp shows the error over the window and keeps the last skin), and its expressions can't call `float()`: move a box by `translateX` instead |
| A `seek` and a `volume` carry a knob centred on the value, past the track's end at either limit: 14 points across, or the node's height if that is less, on a 4-point track | Canon's 14 and 10 at 960x640; the volumes of Swiss (16 high), Glass 24, Datamosh 20, Ferro, Haight and Crossbar 28, Discovery 44 all 14; Lava (10 high) 10 |
| A `text` is one line unless `lines` says more (`"lines": "2"` and 0 are one too), cut with "…"; a line feed is a space. With more, it breaks at spaces and between Chinese or Japanese characters only, never at a hyphen or slash, and a word wider than the box is cut on a line of its own | `scripts/probes/probew.json` at 960x640; Discovery's "COMM SPEC…", Instrument's "LO…" |
| A tap follows `scale` and `translate`, its parents' too, and no `rotate`; a drag follows all three, 8 points round the node unless `dragMargin` says; `t.pos` is the key's middle; a click on a `drag` node runs `onRelease` once and `onDrag` never; a key under a `drag` node, or that is one, is a key | `scripts/probes/press.json`, `drag.json` and `drag2.json` at 960x640, clicked and dragged with `plexamp_click.swift` |
| A key whose fill falls with its shadow is pressed where layout put it, not where it is drawn | `scripts/probes/shadow-press.json`, two keys that `flip` a colour, pressed with `plexamp_click.swift` at each place |
| The chip, the colours and the numbers of `links`, and a sliding text that holds still under the pointer | `scripts/probes/links.json`, the pointer over each row. The pointer's own picture (`cursors.json`) can't be read: Plexamp doesn't change it for a synthetic move |
| The pill behind a swiped row, and `"swiped": "none"` | `scripts/probes/swiped.json`, rows dragged 12 to 150 window points and back |
| When each entry of a staggered list appears | `scripts/probes/stagger.json`, captured every 0.15 s from the moment it is worn |
| A text's spaces at both ends are dropped, an empty field's too; those inside stay | `scripts/probes/spaces.json` |
| `step` with and without a `lineHeight` and a `baselineGrid` | `scripts/probes/steps.json` |
| A number a part's `with` gives as words (`"o2": "0.0"`) is the number, as an `opacity` | a red box at `"opacity": "0.0"` isn't drawn; Vice Neon's keys |
| Plexamp paints nothing while its window is covered | a blank dark capture behind another app; `oracle_capture.sh` brings it to the front |

### The reference skins

`scripts/probes/l<level>-<area>.json`, written from the spec, one per area and engine level: Plexamp refuses a whole
skin for one mistake. `PlexampReferenceSkinTests` draws them with no corpus; Plexamp has the last word on each.

1. Add a cell, one line of the root's `children`, named by its `as`. A checking cell has an `out bool t_<name>` set in
   `main()` and `"fill": "=t_<name> ? #00ff00 : #ff0000"`; any other is judged by picture. Take the expected value from
   the spec, never from our output, and copy no skin's or document's content.
   Two scripts write the cells that are many and alike; edit the script and run it again, not the JSON:
   `reference_proofs.py` makes `l35-inputs`, `l35-keys`, `l35-props` and `l35-prose` (a cell for each name) and `l38-proofs`; `reference_cells.py <file>` makes `l35-fixes`.
2. Draw it here, then wear it in Plexamp.

```bash
swift test --filter PlexampReferenceSkinTests
P="$PWD/skills/plexamp-skin-guide/scripts/probes"; O=/tmp/plexamp-ref; mkdir -p "$O"
PLEXAMP_ORACLE_CORPUS="$P" PLEXAMP_ORACLE_SIZES=960x640 skills/plexamp-skin-guide/scripts/oracle_capture.sh "$O/plexamp" l35-fixes l35-inputs l35-keys l35-language l35-layout l35-nodes l35-props l35-prose l36-lyrics l37-lyrics-key l38-lists l38-places l38-moves l38-proofs l39-names l41-inputs
PLEXAMP_ORACLE_CORPUS="$P" PLEXAMP_ORACLE_SIZES=960x640 PLEXAMP_ORACLE_RENDER_OUT="$O/ours" swift test --skip-build --filter PlexampOracleRenderTests
python3 -I skills/plexamp-skin-guide/scripts/oracle_compare.py "$O/plexamp" "$O/ours" "$O/cmp"
```

Confirm it took: `ORACLE skins=16 … bad=0`, and a sheet per skin in `cmp` (open the ones judged by picture). `REFUSED` prints
Plexamp's own error: our engine takes some of what Plexamp refuses (`v.yx.x`, `landscape` read in a program), so a
skin green here can still be wrong. `RED` is a check that failed there: the cell misreads the spec.

The two lyrics skins need Plexamp on a track with timed lyrics, with its lyrics put up by `l37-lyrics-key`'s key, or most of their cells are
empty. Put the track, its place and the key back after. `PlexampOracleRenderTests` supplies no lyrics (`PlexampOracleFixture.apply`), so its
`ours` cells for those two skins are empty too: the headless comparison does not check lyric rendering; only a live capture of both players in
the same state does.
Nor does it supply library lists, so `l38-lists`'s `ours` cells for the albums are empty where Plexamp's are populated: compare them only on a live
capture of the same library and track, or give the fixture matching list data.

Where each `l35-nodes` and `l35-fixes` cell is drawn is checked against `plexampInk` in the test, measured from Plexamp's own captures. The
first line prints them afresh; the second keeps our drawings of the same skins, to open beside Plexamp's:

```bash
PLEXAMP_ORACLE_INK="$O/plexamp" swift test --skip-build --filter PlexampReferenceSkinTests | grep '^INK'
PLEXAMP_RENDER_OUT="$O/ours" swift test --skip-build --filter PlexampReferenceSkinTests
```

A cell the engine draws elsewhere goes in `known` with its row; the test fails once it is right, so the row is closed.

### Updating Plexamp

A skin of a newer engine level needs a Plexamp that has it: `changes.md` heads each entry with its Plexamp version.
Plexamp looks for updates on its channel (stable or beta) as it starts, and logs what it finds. Starting it again does not
install one. The channel is Settings › Software Update › Beta Updates in 5.1; 5.0.2 has no such page.

1. Start Plexamp, wait 10 s, and read what it found.

```bash
open "$(skills/plexamp-skin-guide/scripts/plexamp_app.sh)"; sleep 10; grep -h "Autoupdate:" "$HOME/Library/Logs/Plexamp/Plexamp.log" | tail -2
```

2. If it says `<a> -> <b> available`, install it from Plexamp's own window: capture the window, find the update button,
   click it with `plexamp_click.swift`. Never replace the app by hand or from another source.
3. A version only the beta channel has needs the user's word first, as it is their own player: then Beta Updates on, or from
   5.0.2 the user installs the beta. The first start of a downloaded copy asks "Are you sure you want to open it?";
   that click is the user's. Keep one copy, so nothing opens the other; what is left over is the user's to remove.
4. If the Oracle skin isn't worn, do the one-time setup above again. It was kept from 5.0.2 to 5.1.0-beta.6.

Confirm it took: `skills/merge-qualification/scripts/preflight.sh | grep oracle-plexamp` shows the new version. Capture the reference skins again.

### The probe skins

**Plexamp is the user's own player.** In it never press a key with `play`, `playNext`, `addToQueue` or `rate`, and bring a swiped row back before letting go: they change
the user's queue or ratings, and a replaced queue can't be put back (it happened on 2027-01-01). Escape closes its full-screen player.

The probe skins are in `scripts/probes/`: fixed 100-point boxes on flat colours, worn with
`PLEXAMP_ORACLE_CORPUS=<that folder> oracle_capture.sh <outdir> probea probeb`, and rendered headless the same
way (`PLEXAMP_ORACLE_CORPUS=… swift test --filter PlexampOracleRenderTests`) for a box-by-box comparison.
What the later ones measured: `text-width` (tracking, `scroll`, `glyphs`), `shadow` and `knobs` (which nodes fall with their shadow, and a dial's wheel),
`knob-sizes` (a knob's drag), `axis` (a swipe over a list), `scroll-bars` (Plexamp's own bars) `list-sorts` (twelve lists and what order each comes in) `related` (the Related tab's lists and their lengths; play a Plex song in both)
and `artists` (the pictures of the playing artist, of a list's artists and of related songs' artists).
`ax_buttons.swift` lists the buttons VoiceOver sees in NullPlayer's own window and presses one by its label.
`plexamp_click.swift` presses, drags and scrolls (`<x> <y> scroll <dy> [dx]`; a drag in 20 moves, or `PACLICK_STEPS`, which repeats a scroll too) in them, and
`oracle_ink.py <skin.json> <capture>` gives where each cell of `l35-nodes` or `l35-fixes` is drawn in a capture.
