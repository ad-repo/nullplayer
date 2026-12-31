---
name: merge-qualification
description: The qualification pass a branch goes through before it merges into main. UI testing is its core and runs first after the build and suite: scripts/ui-flow.sh drives a measured live flow on one skin per family the branch touches (playback, docking, library, visualization, EQ, video, radio, a family switch, quit and restore), then the window open, stretch and close matrix and the window census. After that come the headless render sweeps against origin/main and the less often run checks (casting, Finder open, release bundle, 1x displays). A preflight records what this machine lacks as gaps, not passes, and every defect found is checked against the open and closed rows in `tasks/` before anything is filed. Use before merging or "landing" a branch, or when asked for a pre-merge regression, a qualification run, a release-candidate check or a "UI regression" of a PR.
---

# Merge qualification

What a branch must pass before it merges into main, and what to do with what it finds. It runs
**after** `pre-pr-review` (which judges the code). This skill judges the behaviour. It only uses the
instruments that already exist, and each one's own skill keeps its flags. This file chooses which
instruments to run, in what order, and how to read the results.

PR #1027's pre-merge UI regression (2026-12-16) is the worked example. One flow found two real
defects (A118, A119) and one open row (AIMP 142). It also exposed the window matrix's runaway
clicking, which was fixed on 2026-12-17 (§ *Window chrome check*).

## Ground rules

- **The debug build only** (`app-control` § *Rule zero*). Launch with
  `skills/app-control/scripts/launch.sh`, and trust its `LAUNCH PASS` line and nothing else.
- **UI testing is the core of this pass, and it comes first.** The order is the plan (§ 1), the
  build and suite (§ 2, minutes), then the UI flow (§ 3) at once. The headless sweeps (§ 4) run
  after the UI flow, never ahead of it: on a 10-core machine they take every core, and live checks
  under that load misread.
- **Keep driving until the pass is done.** A background job is not progress. Never end a turn with
  a status line while checks are still to run: end it only for a question the user must answer, or
  with the finished record.
- **Diff against `origin/main`**: `git fetch origin` first, then `git diff --stat origin/main...HEAD`.
  Never diff against local `main`.
- **Mouse-driving scripts can be stopped.** Tell the user before each one starts: moving the mouse
  or holding Escape stops `window-interaction-matrix.sh` (exit 3). The other scripts have no stop
  check, so get a yes for them and keep them short.
- **Ask before you start anything the user would see, hear or wait on.** List these in the plan
  (§ 1) with their running times, and start none of them without a yes:
  - casting to a TV or a speaker;
  - any script that drives the mouse for more than about two minutes, including
    `window-interaction-matrix.sh`;
  - the Finder open matrix;
  - a window census over more than a handful of skins;
  - a corpus-wide sweep.
- **A limit the user sets holds for the whole session.** If they say "cast once", that still holds
  after "finish the testing". Report what the one run showed, even if it settled nothing.
- **Never re-run a long operation to get around a bad first run.** If a sweep, a baseline capture,
  the matrix or a census turns out unusable, first find why and fix that cause in this skill or the
  script, and only then run it once more. If you can't fix it, record the check as INCONCLUSIVE
  with the reason and tell the user; don't re-run it.
- **Don't drive the GUI while the user is using the machine.** A keystroke that goes to the wrong
  app goes into their browser or terminal.
- **Measure, don't eyeball** (`live-ui-testing`). Each result rests on something you can name: a
  PASS/FAIL line, a `winhelper windows` table, a `playback-snapshot.sh` line, or two captures.
- **Never fix anything mid-pass without the user's go-ahead.** The pass records findings. Fixing them
  goes through `skin-triage` or the owning skill, and then the affected checks run again.

## 1. Scope and plan

1. See what this machine can test: `skills/merge-qualification/scripts/preflight.sh` (~10 s,
   read-only). It prints `HAVE` or `MISSING` for the debug build, 1x and 2x displays,
   Accessibility, each kind of cast device, each media server, the Wine reference players and
   ffmpeg. A check whose target is `MISSING` goes in the plan as SKIPPED (no target), not as a
   question for the user. See § *Missing targets*. `HAVE` means the device answered discovery,
   not that a cast to it works: the Samsung TV is listed as `dlnaTV` and still took no cast on
   2026-12-17. Only the cast test decides.
2. Get the changed files:
   `git fetch origin && git diff --name-only origin/main...HEAD`.
3. Use the table below to map each touched path to the checks it needs. Anything under `App/`,
   `Audio/` or `Data/` touches every family.

   **A release candidate** (smoke testing `main` before a release) has no branch. Test
   `origin/main` in a fresh `scripts/baseline_worktree.sh <dir> origin/main`; the main checkout is
   often stale or holds a dead agent's edits. The scope is `git diff --name-only <last release
   tag> origin/main`, and the base for § 6 step 5 is that tag. Its `Frameworks/` links must become
   real copies before the Finder open matrix or `build_dmg.sh` (codesign rejects links out of the
   bundle). Don't `git worktree move` it after a build: SwiftPM's `.build` keeps the old absolute
   path.
4. Pick one **representative skin per touched family**. Use the defaults unless the branch names
   other skins:

   | Family | Representative skin |
   |---|---|
   | Classic | `aquamp` |
   | Original | `modern:NeonWave` |
   | Metal | `"metal:Brushed Steel"` |
   | `.wal` | `2222-cPro__Bento` |
   | `.wmz` | `corona` |
   | Audion | `"audion:Black Bar"` |
   | Sonique | `sonique:BlueEyes` |
   | AIMP | `aimp:soot` |
   | Plexamp | `plexamp:ipod-nano-4th-generation` |

   Add every skin the branch's own rows or commits name.
5. Show the user the plan. It lists every check, how long it takes, and which ones need a yes.
   Wait for the answer. Write down the base, `git rev-parse origin/main HEAD`, so you can tell later
   whether a finding came from the branch.

| Touched | Required checks |
|---|---|
| anything | § 2 in full, and § 3's flow on the Classic skin |
| `App/`, `Windows/` shared, `Data/`, `Audio/` | § 3 on every family, with `--switch-to`, plus the skin-switching scripts |
| a skin engine (`Skin/`, `ModernSkin/`, `WinampModern/`, `WMPSkin/`, `AudionFace/`, `SoniqueSkin/`, `AIMPSkin/`, `PlexampSkin/`) | its § 3 flow and that family's sweep (§ 4); if it is shared, every family |
| `Casting/`, cast menus | § 5's cast checks (ask first) |
| `application(_:openFiles:)`, launch order, `Info.plist` document types | § 5's Finder open matrix (ask first) |
| `Plex/`, `Jellyfin/`, `Emby/`, `Subsonic/`, `StreamingAudioPlayer` | § 4's stream test, and the CONTRIBUTING backend checklist |
| `CLI/` | `cli-end-test.sh` |
| `MCP*` | `MCPServerTests`, `mcp-smoke.sh` |
| `PhoneRemote/`, `Resources/PhoneRemote/` | `PhoneRemoteTests`, then the page in a browser (`phone-remote` skill) |
| `Frameworks/`, `Package.resolved`, packaging scripts | § 5's release bundle |

## 2. Build and suite (minutes, no GUI)

A failure here stops the pass: nothing live can be trusted on a build that does not pass it.

```bash
source scripts/lib/swiftpm.sh && swift build ${SWIFTPM_ARGS[@]+"${SWIFTPM_ARGS[@]}"}   # rebuilds BIN
swift test                                        # full suite, ~6 min; record the pass/fail/skip counts
scripts/validate_winamp_modern_backlog.sh         # if tasks/ changed
scripts/aimp_corpus_check.sh                      # if AIMP is touched: the local corpus matches the manifest
skills/cli/scripts/cli-end-test.sh                # if CLI/ or Audio/ is touched; needs no devices
```

`swift test` may run in the background while § 3 starts: it uses a few cores, not all of them.
**Golden images** (`WinampModernGoldenImageTests`, `WMPOutlineGoldenImageTests`) run inside it. If
one fails, it is a finding. Never regenerate one to make it pass (`testing`).

## 3. The UI flow (live, one run per family)

Run `skills/merge-qualification/scripts/ui-flow.sh` once per representative skin, then the window
chrome check and the census for the same skins, then the restore check once:

```bash
scripts/testdata.sh ensure
Q=skills/merge-qualification/scripts/ui-flow.sh; O=/tmp/np-qual/ui
$Q aquamp $O/classic --switch-to aimp:soot            # --switch-to: a skin in another family
$Q aimp:soot $O/aimp --switch-to aquamp               # …one per representative skin (§ 1)
$Q --restore $O/restore                               # once: ⌘Q with Save State on, relaunch, compare
```

Run it under bash, not zsh, from the repo root: `lib/mcp.sh` finds itself through `BASH_SOURCE`.
`--switch-to` takes the name the Skins menu shows, so Metal is `"Original › Brushed Steel"`, not
the `metal:` form `launch.sh` takes. A name the menu doesn't hold fails step 6 instead of passing
6a and 6b on the old skin. A short name can land on the wrong family (for example, `Bento` once
picked Classic's `Bento_Classified`). Prefer the full path the step's `Done:` line prints, e.g.
`Media Player › C › corona` or `AIMP › S › Soot`.

Each run takes about 1.5 minutes. It plays music aloud and posts real clicks: a library tab click,
a library row double-click, and a drag of the main window. Each step prints one row,
`STEP <id> <name> PASS|FAIL|INFO <evidence>`, and the rows are kept in `<outdir>/steps.tsv`. State is
read from the app (`playback-snapshot.sh`, the MCP server, `winhelper windows`, captures, the
`LIBRARY ROWS` trace), never judged by eye.

The script waits up to 2 minutes for the Mac to be idle, and stops with exit 3 when the user moves
the mouse or holds Escape before one of its mouse actions. `--restore` has none: once started, it quits
and relaunches the app regardless. An exit 3 is neither a pass nor a fail: ask before running it again.

| Row | Step | Pass means |
|---|---|---|
| 1 | launch | `LAUNCH PASS` for that family and skin |
| 2a–2f | playback | playing; pause; seek +30 s moves at least 25 s; next and previous move the queue index; volume 30 reads 0.30; `mainMixerPeak` is above 0.001 (sound, measured) |
| 5 | docking | a drag of the main window by its top centre moves every window touching it by the same amount. `INFO` when nothing is docked, or when there is no drag area at the top centre |
| 7a, 7b | library | a clicked tab shows as selected in the trace; a double-clicked list row plays. `INFO` in artwork view, which has no rows, or for a browser with no trace |
| 9a, 9b | visualization, EQ | two captures of the Spectrum Analyzer 3 s apart differ; an EQ preset applies |
| 10 | video | a video opens a new window, and `VideoPlayerView: Playing` is logged |
| 11 | radio | a SomaFM station plays with metadata |
| 6a, 6b | family switch (`--switch-to`, with the Spectrum Analyzer and Library Browser shown) | the new main window holds one size over 5 s of 100 ms samples (A119), and no window overlaps it by more than 20 pt (A118; a deck's shadow margin is up to 16 pt) |
| 12 | restore (`--restore`) | the same skin, and identical window frames, after ⌘Q and a relaunch |

An `INFO` row is not a pass. In the record it reads `NOT COVERED`, with its reason. Then two checks
the driver can't make, because it drives transport through the MCP server:

- **The skin's own transport buttons:** `skills/merge-qualification/scripts/transport-check.sh
  [skin …]` (~30 s a skin, real clicks, so ask first). It presses each representative skin's own
  Prev, Pause, Play and Next and reads the player after each press. The button points were measured
  from each family's probe and are listed in the script with their sources. A window that isn't
  the measured size fails, and the script clicks nothing for that skin. Re-measure that row from
  its probe; never estimate a point from a screenshot.
- **Text entry, by hand:** click a search or edit field, type, and capture it 1.5 s later. The
  typed text must replace the caption, not be drawn over it (the AIMP 142 pattern). On Soot's
  all-in-one view the box is `cafSearchEdit` at 50,5 190x40 window points
  (`AIMP_RENDER_TARGETS` with `AIMP_RENDER_ITEM=AioBody`). The box's black fill is AIMP 101 and
  its missing caption is AIMP 46, both known.

Then, for the same skins: the window chrome check (§ *Window chrome check* below, ~30 s a skin
with `WINDOWS=`) and `window-census.sh <the representative skins> --shots`, which opens every
Windows-menu window and records where it lands (~1 minute a skin). After that, run these once if
the branch touches skin switching or window sizing (each is 3 to 10 minutes of mouse use, so get
a yes first):

- `skills/app-control/scripts/skin-pick-matrix.py`, or with `--no-load` if the keyboard is not free.
  It ends with `SKIN-PICK MATRIX PASS`.
- `skills/app-control/scripts/skin-mode-switch-test.sh "Spectrum Analyzer"`.
- `skills/app-control/scripts/size-isolation-test.sh`.
- `.wal` skins with tabs: `skills/app-control/scripts/bento_tabs.sh --skin <name>`.
- Any touched `.wal` skin: `scripts/wal_live_smoke.sh <skin>`.

### Window chrome check

`skills/app-control/scripts/window-interaction-matrix.sh <skin> <out.tsv>` runs on every
Windows-menu window of one skin. For each window it:

1. opens it through the menu;
2. closes it at its opened size;
3. reopens it and drags five edges (bottom-right, bottom, right, left, top) by 40 pt;
4. closes it again at the stretched size.

The main window goes last. In Classic, closing the main window quits the app, which is expected.

Run it on the representative skin of each family the branch touches, with `WINDOWS=` set to the
windows the branch touches plus `Playlist Editor,Equalizer` unless the branch changes chrome for
every window. **Ask first**, and tell the user that moving the mouse or holding Escape stops it (exit 3,
`STOPPED`). Stop your loop over skins on exit 3. Every row of `<out.tsv>.presses.tsv` should be `posted`,
and a `refused` or `capture-failed` row is worth reading before you trust the rest.

How to read the rows (`app-control` § *Window open / stretch / close matrix*):

- `CLOSED` needs all three: the window is off screen, its menu item is unchecked, and it is not
  minimized.
- `HIDDEN-BUT-CHECKED` is a finding.
- `NOT-CLOSED` is a finding to classify, not a failure in itself. Original and Metal with Hide Title
  Bars on have no close target.
- A stretch result of `resize`, `move` or `none` is recorded, not judged.
- A `transparent` edge was not dragged, because that edge is a shadow margin.
- `NO-WINDOW` is expected where a family shows that window as a tab of its main window: the `.wal`
  Playlist and Equalizer, the AIMP Playlist and the Sonique Equalizer. It reads `NOT COVERED (a
  tab)`, and is not a failure. In `.wmz` (corona) the Playlist and Equalizer are drawn inside the
  skin, so `WINDOWS="Playlist Editor,Equalizer"` gives no rows at all: `NOT COVERED (skin-drawn)`.

For a regression, compare against the same run on `origin/main`, through the worktree A/B that
section describes. For a release candidate, `origin/main` is the candidate itself, so the baseline
is the last release tag (§ 1 step 3), as § 4's sweeps use. Against `origin/main` it would miss a
regression introduced since the last release.

If the user declines the matrix, check one window by hand. Use `winhelper drag` on an opaque edge
point, then one `winhelper click` on the close button, at a point taken from a probe or a capture.
Read the result back with `winhelper windows` and `menu.applescript windowitems`.

## 4. Headless sweeps (after the UI flow)

These take every core, so they run once § 3 is done. **Ask before any whole-corpus run.**

- **Family render sweeps** (only for a touched engine). The "before" side comes from a worktree
  at the base; capture it there, then run the "after" side in the branch. The base is `origin/main`,
  or for a release candidate the last release tag (§ 1 step 3): a candidate *is* `origin/main`, so
  against it `wal_fix_check.sh` finds no changed `Sources/` files and skips every `.wal` sweep.

  ```bash
  BASE=origin/main    # release candidate: the last release tag instead
  B=<a sibling dir>; scripts/baseline_worktree.sh "$B" "$BASE"      # ~1 min, links Frameworks
  # before, in the worktree (each prints a "stored as" key; --allow-dirty is for the framework links)
  (cd "$B" && scripts/wal_render_sweep.sh capture <o>/wal-render --allow-dirty --shards 10)       # ~2 min
  (cd "$B" && scripts/wal_interaction_sweep.sh <o>/wal-interaction --allow-dirty --shards 30)    # ~17 min
  (cd "$B" && scripts/wal_motion_sweep.sh <o>/wal-motion --allow-dirty --shards 10)              # ~2 min
  (cd "$B" && scripts/wmp_render_sweep.sh capture <o>/wmp-base --allow-dirty)
  (cd "$B" && scripts/audion_render_sweep.sh capture <o>/audion-base --allow-dirty)
  # after, in the branch
  scripts/wal_fix_check.sh "$BASE" <o>/wal-check      # serves the stored base, runs the branch
  scripts/wmp_render_sweep.sh capture <o>/wmp-head --allow-dirty && scripts/wmp_render_sweep.sh compare <o>/wmp-base <o>/wmp-head --summary
  scripts/audion_render_sweep.sh capture <o>/audion-head --allow-dirty && scripts/audion_render_sweep.sh compare <o>/audion-base <o>/audion-head
  ```

  **Check the noise files before you capture anything.** `wal_fix_check.sh` sets run-to-run noise
  apart only for the keys recorded in `$WAL_RUNS_ROOT/{render,interaction,motion}/noise.txt`
  (`winamp-modern-skin-guide/reference/harness.md` § *The noise file*). If one is missing or empty,
  put a second baseline capture into the plan (§ 1) for that sweep, with its time. It needs
  `--fresh`: without it the store just serves the first run again, and the log says so
  (`from the run store`).
  That run fills the file. Hundreds of changed rows that turn out to be noise are the sign this
  step was skipped. Fix the plan for next time and classify what you have; don't re-run the sweep.

  For Plexamp, capture `PlexampRenderSweepTests` on both sides (`plexamp-skin-guide/reference/harness.md` § *The render
  sweep*) and compare the two folders with `scripts/png_diff.py --summary`. Add `compat.py drift` and `gaps`
  (`plexamp-compatibility`) to the record: what the spec changed is reported, and never blocks the merge.

  For AIMP, `scripts/aimp_render_check.sh` runs the full suite and the corpus render together from
  one build, then compares every image (~5 min). § 2's suite still runs first, before anything live;
  this repeats it alongside the renders. It tests the checkout it is run from, so the branch's copy
  also captures a base too old to have the script:

  ```bash
  C=$PWD/scripts/aimp_render_check.sh
  (cd "$B" && "$C" <o>/aimp-base)                                  # before: renders only
  "$C" <o>/aimp-head <o>/aimp-base                                 # after: suite, renders, comparison
  ```

  Renders repeat byte for byte, so every listed image is a real change: explain it by the skins it
  is in, or it is a defect. Exit 2 means the run proves nothing.

  A diff in `.wal` or `.wmz` is unclassified until someone classifies it. In Classic, Original,
  Audion and Sonique a diff is a defect (`skin-subsystem-blueprint`).
- **Server streaming** (only if a server is configured):
  `skills/app-control/scripts/stream-pause-seek-test.py`, with the album taken from
  `scripts/testdata.sh servers`. `ABORT` means the run proved nothing. It is not a pass.

## 5. Less often run checks

Pick these by what the branch touches. Each one has its own skill, which says what it needs and
what it proves. Record every one you leave out, with the reason.

| Check | Command | Cost and conditions |
|---|---|---|
| CLI casting (Chromecast, DLNA, Sonos, Plex player) | `skills/cast-testing/scripts/cast-test.sh`, with `--sonos <room>` and `--plex <player>` for those two | ~3 min, ~1.5 more with `--plex`. It puts video on the TVs and music on the speakers named, so **ask first, and run it once** |
| Visualization cast | `skills/cast-testing/scripts/viscast-test.sh` | ~6 min. Relaunches the app and uses the TVs, so **ask first** |
| Sonos grouping | `scripts/test_sonos_grouping.sh` | plays in a room, so **ask first** |
| Plex API scripts | `scripts/test_plex_rate.swift`, `test_plex_rating.swift`, `test_plex_track_metadata.swift` | need a Plex server; `test_plex_rate` **writes a rating** |
| Finder open | `skills/app-control/scripts/finder-open-matrix.sh` (`--family`, `--scenario`) | ~17 min for every family (~3 for Classic). It takes over the machine, so **ask first**. The last full run (83 rows, 2026-12-17) passed, so any FAIL is a regression |
| MCP live | with the app running (`launch.sh`): `skills/mcp-server/scripts/mcp-smoke.sh`, then the cheap-model `claude -p … --model haiku` check | read-only |
| Release bundle | `./scripts/build_dmg.sh`, then `scripts/validate_notices.sh` | slow. Only for `Frameworks/`, packaging or dependency changes |
| 1x display | the `non-retina-fixes` skill on a 1x screen | only when the preflight shows `display-1x`; otherwise see § *Missing targets* |
| Oracle compares | `scripts/sonique_oracle_compare.py`, `audion_oracle_compare.py`, `aimp_visual_diff.py` | only for a touched family, on the named skins |
| XCUITests | `Tests/NullPlayerUITests/` | **can't be run.** It is not a target in `Package.swift` and has not been touched since 2026-07-04. Record it as NOT RUNNABLE, not as a pass |

### Missing targets

People qualify branches on different machines. A check whose target the preflight reports `MISSING`
is not attempted. Its record row reads `SKIPPED (no target: <what>)`, and it is **never** `PASS`.
Each SKIPPED row is one of the record's *gaps* (§ 7). The verdict names them, so someone who has
the target can run that row before the merge, or the user can accept the gap.

- **Cast devices** (Chromecast, DLNA TV, Sonos, Plex player): their scripts already need a named device. With
  none on the LAN, the unit tests `swift test --filter CastingTests` still run, and the gap is the
  live protocol.
- **Media servers**: `server-<name> MISSING` skips that backend's row in the CONTRIBUTING backend
  checklist, and `stream-pause-seek-test.py` if it is Plex.
- **1x display**: no Mac makes one in software. The headless renders cover part of it:
  - `.wal` at scale 1.0: `WINAMP_MODERN_RENDER_SCALE=1 WINAMP_MODERN_RENDER_SEAMS=1`;
  - `.wmz` at scale 1.0: `WMP_RENDER_SCALE=1`;
  - the `.wmz` outline golden images, which include a 1x render.

  Record the live check as a gap: Classic sprite seams and the blue lines `non-retina-fixes`
  describes are only seen on a real 1x screen. If Displays settings offers a non-HiDPI mode, the
  preflight sees it as `display-1x` and the check runs.
- **Wine reference players** (Sonique, AIMP): without them, the reference comparisons are gaps. The
  family's headless sweeps still run.
- **Accessibility**: without it, no live UI check runs. Fix that before anything else. It is not a gap
  to accept.

## 6. Triage every finding against `tasks/`

A finding is anything that failed, any diff, and anything that looked wrong. Before you file
anything, go through these steps in order:

1. **Reproduce it once**, and record the evidence (the command, the numbers, the capture path). If it
   doesn't reproduce, it isn't a row. Write the one-off in the owning skill.
2. **Find the owning backlog** (`CLAUDE.md` § *Logging Issues*):
   - `WMP_TASKS.md` for `.wmz`;
   - `WINAMP5_TASKS.md` for `.wal`;
   - `AUDION_TASKS.md`, `SONIQUE_TASKS.md` or `AIMP_TASKS.md` for those families;
   - `MISC_TASKS.md` for everything else, including Classic, Original and the library.
3. **Search the open rows.** Search the owning file, then `MISC_TASKS.md`, then
   `LOW_QUALITY_TASKS.md`. Search by the skin, the window, the control, the symptom word and the
   source symbol:
   `grep -n -i -e '<skin>' -e '<window>' -e '<symbol>' tasks/*.md`.
4. **Search what is closed.** Search the family archives (`docs/aimp/backlog-archive.md`,
   `docs/winamp-modern/backlog-archive.md`, `docs/wmp-skin/wmp-backlog-archive.md`,
   `docs/audion-face/backlog-archive.md`, `docs/sonique/backlog-archive.md`). For MISC, which has no
   archive, search the history: `git log --oneline -S '<symptom or symbol>' -- tasks/MISC_TASKS.md`.
5. **Decide whether the branch caused it.** Run the same step on `origin/main`, through
   `scripts/baseline_worktree.sh <dir> origin/main` and that worktree's debug build. If it also
   reproduces there, it was already there before the branch. To replay a `ui-flow.sh` step there,
   run the branch's copy of `ui-flow.sh` with `QUAL_APP_TREE=<the worktree>` set, so it launches the
   base build while keeping this branch's driver, `lib/mcp.sh` and winhelper. Don't use the worktree's own scripts:
   `origin/main` may not have them. `ui-flow.sh` drives most of its steps through the MCP server:
   every step that calls `mcp`, `mcp_current`, `mcp_windows_off` or `show` (2a–2f, 5, 6, 6a, 6b,
   7a, 7b, 9a, 9b, 10, 10c, 11, and 12 under `--restore`). Do not replay those steps on a base
   without a server (an old enough base, such as 0.36.0). Classify each one another way, or leave
   the finding unclassified and say why. Never read an `mcp:` error line as PASS: `mcp eq` and
   `mcp play` print one to stderr and return 2 when no server listens, and `show` hides its errors.
6. **Give it one class:**

| Class | Meaning | Action | Blocks the merge? |
|---|---|---|---|
| **KNOWN** | an open row already describes it | cite the row id; add the new measurement to the row only if it changes the row's evidence | no |
| **KNOWN-LQ** | it matches a `LOW_QUALITY_TASKS.md` row | report it; reviving that row needs a new measurement first (that file's header) | no |
| **REGRESSION** | it matches a **closed** row | new row in the owning backlog, citing the closed id and its "Done when" | **yes** |
| **NEW (branch)** | it is new and does not reproduce on `origin/main` | new row following the file header's numbering | **yes**, unless the user accepts it |
| **PRE-EXISTING** | it is new and reproduces on `origin/main` | new row, with the `origin/main` sha in its evidence | no |

Number a new row the way its file's header says. For example, the archive's *Issuing a number*
section holds the next free id. Write a **Done when** for it. Never reuse a number.

## 7. The qualification record

Put this in the PR description under a **Qualification** section, after *Code quality review*:

```markdown
## Qualification — <branch> at <sha>, base origin/main <sha>, <date>

| Check | Skin / scope | Result | Evidence |
|---|---|---|---|
| swift test | full | PASS 2,431 / 0 fail / 3 skip | — |
| UI flow #6 family switch | aquamp → aimp:soot | FAIL | analyzer at 728,608, deck bottom 1212 |
| cast-test.sh | — | NOT RUN | user declined |
| 1x display | — | SKIPPED (no target: no 1x screen) | preflight `MISSING display-1x`; `WINAMP_MODERN_RENDER_SCALE=1` seams 0 |
| XCUITests | — | NOT RUNNABLE | no Package.swift target |

### Findings
| # | Finding | Class | Row | Blocks |
|---|---|---|---|---|
| 1 | analyzer left on the deck after a family switch | NEW (branch) | AIMP 140 | yes |
```

Every result needs evidence. Never write `PASS` on a run that proved nothing (an `ABORT`, a silent
probe, the installed app). Write it as `NOT RUN` or `INCONCLUSIVE`, with the reason.

**The verdict** is one line:

- `QUALIFIED`: no blocking findings, and no gaps.
- `QUALIFIED WITH GAPS`: no blocking findings. List each SKIPPED (no target) row, which someone with
  that target can still run.
- `BLOCKED`: list each blocking row.

The user decides whether to merge, and a merge happens only through `pre-pr-review` § 6.
