---
name: merge-qualification
description: The qualification pass a branch goes through before it merges into main. It covers the build and full suite, the headless sweeps the diff reaches, a live UI flow on one skin per family the branch touches, the less often run checks (casting, Finder open, release bundle, 1x displays), and the window open, stretch and close matrix. A preflight records what this machine lacks (cast devices, servers, a 1x screen) as gaps rather than passes. Every defect it finds is checked against the open and archived rows in `tasks/` before anything is filed. Use before merging or "landing" a branch, when asked for a pre-merge regression, a qualification run, a release-candidate check or a "UI regression" of a PR.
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
   question for the user. See § *Missing targets*.
2. Get the changed files:
   `git fetch origin && git diff --name-only origin/main...HEAD`.
3. Use the table below to map each touched path to the checks it needs. Anything under `App/`,
   `Audio/` or `Data/` touches every family.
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

   Add every skin the branch's own rows or commits name.
5. Show the user the plan. It lists every check, how long it takes, and which ones need a yes.
   Wait for the answer. Write down the base, `git rev-parse origin/main HEAD`, so you can tell later
   whether a finding came from the branch.

| Touched | Required checks |
|---|---|
| anything | § 2 in full, and § 3's flow on the Classic skin |
| `App/`, `Windows/` shared, `Data/`, `Audio/` | § 3 on every family, plus the skin-switching checks |
| a skin engine (`Skin/`, `ModernSkin/`, `WinampModern/`, `WMPSkin/`, `AudionFace/`, `SoniqueSkin/`, `AIMPSkin/`) | that family's sweep (§ 2) and its § 3 flow; if it is shared, every family |
| `Casting/`, cast menus | § 4's cast checks (ask first) |
| `application(_:openFiles:)`, launch order, `Info.plist` document types | § 4's Finder open matrix (ask first) |
| `Plex/`, `Jellyfin/`, `Emby/`, `Subsonic/`, `StreamingAudioPlayer` | § 2's stream test, and the CONTRIBUTING backend checklist |
| `CLI/` | `cli-end-test.sh` |
| `MCP*` | `MCPServerTests`, `mcp-smoke.sh` |
| `Frameworks/`, `Package.resolved`, packaging scripts | § 4's release bundle |

## 2. Build, suite and headless checks (Route A, no GUI)

Run these first. A failure here stops the pass, because nothing live can be trusted on a build
that does not pass them.

```bash
source scripts/lib/swiftpm.sh && swift build ${SWIFTPM_ARGS[@]+"${SWIFTPM_ARGS[@]}"}   # rebuilds BIN
swift test                                        # full suite; record the pass/fail/skip counts
scripts/validate_winamp_modern_backlog.sh         # if tasks/ changed
scripts/aimp_corpus_check.sh                      # if AIMP is touched: the local corpus matches the manifest
skills/cli/scripts/cli-end-test.sh                # if CLI/ or Audio/ is touched; needs no devices
```

- **Golden images.** `WinampModernGoldenImageTests` and `WMPOutlineGoldenImageTests` run inside
  `swift test`. If one fails, it is a finding. Never regenerate one to make it pass (`testing`).
- **Family render sweeps** (only for a touched engine; **ask before any whole-corpus run**). Build a
  baseline with `scripts/baseline_worktree.sh <dir> origin/main`, capture both sides, then compare:
  - `.wal`: `scripts/wal_fix_check.sh origin/main <out>` picks the sweeps the diff needs.
  - `.wmz`: `scripts/wmp_render_sweep.sh capture|compare`.
  - Audion: `scripts/audion_render_sweep.sh capture|compare`.
  - AIMP: `AIMP_SKIN=<file or small folder> swift test --filter AIMPRenderDumpTests`, run on the
    named skins and never the whole corpus.

  A diff in `.wal` or `.wmz` is unclassified until someone classifies it. In Classic, Original,
  Audion and Sonique a diff is a defect (`skin-subsystem-blueprint`).
- **Server streaming** (only if a server is configured):
  `skills/app-control/scripts/stream-pause-seek-test.py`, with the album taken from
  `scripts/testdata.sh servers`. `ABORT` means the run proved nothing. It is not a pass.

## 3. The UI flow (live, one launch per family)

Run this once per representative skin. Before each launch:

```bash
scripts/testdata.sh ensure
skills/app-control/scripts/launch.sh <skin> --log /tmp/np-qual-<family>.log
```

After each launch, use the MCP server for setup (`C=skills/mcp-server/scripts/mcp-call.sh`) and
`winhelper` to measure (`app-control` § Routes B, C and E). Mark the log before each step and read
from the mark.

| # | Step | How | Pass means |
|---|---|---|---|
| 1 | Launch | `launch.sh` | `LAUNCH PASS` with the right family and skin |
| 2 | Playback | play, pause, seek, next, previous, volume, through the skin's own controls (Route C, coordinates from a probe) | `playback-snapshot.sh` shows the state changed, and `level mainMixerPeak` is not silent while playing |
| 3 | Every window | `$C window '{"name":"<w>","show":true}'` for each `windowitems` row, then off | a new `winhelper windows` row that is on screen (`reachable`) and does not cover the main window, and no row left over after it is hidden |
| 4 | Window chrome | § *Window chrome check*, on the windows the branch touches plus Playlist and Equalizer | see that section |
| 5 | Docking | Snap To Default, then drag the main window | docked windows move with it (measure their frames before and after) |
| 6 | Family switch with a docked window and the library open | pick a skin in another family through the Skins menu | the windows docked below are under the new deck's **visible** bottom, and the deck's size stays the same over 5 s of 100 ms samples (A118, A119) |
| 7 | Library browser | `LIBRARY_ROW_TRACE=1`, then click a row, double-click it, and run a search | the `LIBRARY ROWS` lines follow, and the double-clicked row plays |
| 8 | Text entry | type into any search or edit field the skin has | the typed text replaces the caption and is not drawn over it (the AIMP 142 pattern) |
| 9 | Visualizations, EQ, Playlist | open each one with music playing | two captures 6 s apart differ (the vis moves), an EQ slider changes the snapshot's EQ, and a playlist double-click plays |
| 10 | Video | `NULLPLAYER_PLAY=$(scripts/testdata.sh path video-short)` | the video window opens and plays (`video-playback`) |
| 11 | Radio | play one station | metadata arrives, and stop/start reconnects (`radio-streaming`) |
| 12 | Quit and restore | quit with Save State on, then relaunch **without** `launch.sh` (`kill_build_run.sh --debug`) | the same skin, windows and frames (`app-state`) |

On top of the per-family flow, run these once if the branch touches skin switching or window sizing
(each is about 3 to 10 minutes of mouse use, so get a yes first):

- `skills/app-control/scripts/skin-pick-matrix.py`, or with `--no-load` if the keyboard is not free.
  It ends with `SKIN-PICK MATRIX PASS`.
- `skills/app-control/scripts/skin-mode-switch-test.sh "Spectrum Analyzer"`.
- `skills/app-control/scripts/size-isolation-test.sh`.
- `.wal` skins with tabs: `skills/app-control/scripts/bento_tabs.sh --skin <name>`.
- Any touched `.wal` skin: `scripts/wal_live_smoke.sh <skin>`.
- `window-census.sh <the representative skins> --shots` (through the `window-census` skill). Its
  rows can be compared with a census taken on `origin/main`.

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

For a regression, compare against the same run on `origin/main`, through the worktree A/B that
section describes.

If the user declines the matrix, check one window by hand. Use `winhelper drag` on an opaque edge
point, then one `winhelper click` on the close button, at a point taken from a probe or a capture.
Read the result back with `winhelper windows` and `menu.applescript windowitems`.

## 4. Less often run checks

Pick these by what the branch touches. Each one has its own skill, which says what it needs and
what it proves. Record every one you leave out, with the reason.

| Check | Command | Cost and conditions |
|---|---|---|
| CLI casting (Chromecast, DLNA, Sonos) | `skills/cast-testing/scripts/cast-test.sh` | ~3 min. It puts video on the TVs, so **ask first, and run it once** |
| Visualization cast | `skills/cast-testing/scripts/viscast-test.sh` | ~6 min. Relaunches the app and uses the TVs, so **ask first** |
| Sonos grouping | `scripts/test_sonos_grouping.sh` | plays in a room, so **ask first** |
| Plex API scripts | `scripts/test_plex_rate.swift`, `test_plex_rating.swift`, `test_plex_track_metadata.swift` | need a Plex server; `test_plex_rate` **writes a rating** |
| Finder open | `skills/app-control/scripts/finder-open-matrix.sh` (`--family`, `--scenario`) | ~17 min for every family (~3 for Classic). It takes over the machine, so **ask first**. The last full run (72 rows, 2026-11-24) passed, so any FAIL is a regression |
| MCP live | `skills/mcp-server/scripts/mcp-smoke.sh`, then the cheap-model `claude -p … --model haiku` check | read-only |
| Release bundle | `./scripts/build_dmg.sh`, then `scripts/validate_notices.sh` | slow. Only for `Frameworks/`, packaging or dependency changes |
| 1x display | the `non-retina-fixes` skill on a 1x screen | only when the preflight shows `display-1x`; otherwise see § *Missing targets* |
| Oracle compares | `scripts/sonique_oracle_compare.py`, `audion_oracle_compare.py`, `aimp_visual_diff.py` | only for a touched family, on the named skins |
| XCUITests | `Tests/NullPlayerUITests/` | **can't be run.** It is not a target in `Package.swift` and has not been touched since 2026-07-04. Record it as NOT RUNNABLE, not as a pass |

### Missing targets

People qualify branches on different machines. A check whose target the preflight reports `MISSING`
is not attempted. Its record row reads `SKIPPED (no target: <what>)`, and it is **never** `PASS`.
Each SKIPPED row is one of the record's *gaps* (§ 6). The verdict names them, so someone who has
the target can run that row before the merge, or the user can accept the gap.

- **Cast devices** (Chromecast, DLNA TV, Sonos): their scripts already need a named device. With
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

## 5. Triage every finding against `tasks/`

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
   reproduces there, it was already there before the branch.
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

## 6. The qualification record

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
