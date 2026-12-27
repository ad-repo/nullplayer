---
name: app-control
description: Launch, configure, drive, screenshot and measure the running NullPlayer app. Use when asked to run / launch / start the app, click or drag a control, reproduce a defect on screen, "open skin X", "show me it working", set up a test scenario, capture a window, check that every window opens, stretches and closes, or hand the user a loaded interactive session. Covers every skin family (Classic, Original, Original-Metal, Winamp Modern .wal, Windows Media Player .wmz, Audion faces, Sonique .sgf, AIMP, Plexamp) and names the canonical test-data targets.
---

# Controlling the app

## Rule zero: the app under test is the local debug build, always

**`skills/app-control/scripts/launch.sh <skin>` is the launch command** (Route B); it runs
`./scripts/kill_build_run.sh --debug`, which is the build-and-run command for a launch with no skin
to pin. Not `swift build`, not Xcode, not a release build.

Everything here then operates on the binary it produced:

```bash
BIN=.build/arm64-apple-macosx/debug/NullPlayer     # Intel: .build/x86_64-apple-macosx/debug/…
```

That path belongs to the native build system, which the scripts pin (`scripts/lib/swiftpm.sh`). A
bare `swift build` or `swift test` uses the toolchain's default, which on Swift 6.4+ writes to
`.build/out/Products/Debug/` instead, so `BIN` silently keeps naming the last script-built binary
(2026-10-08: after a bare `swift build`, `BIN` was older than the edit under test). To rebuild `BIN` without
launching the GUI: `source scripts/lib/swiftpm.sh && swift build ${SWIFTPM_ARGS[@]+"${SWIFTPM_ARGS[@]}"}`.

**Never invoke the installed app.** Not `nullplayer`, not `open -a NullPlayer`, not
`/Applications/NullPlayer.app/Contents/MacOS/NullPlayer`, not `activate application "NullPlayer"`.
Its version is unknown, it is not what you changed, and a clean result from it is worthless.

This has teeth:

- `/usr/local/bin/nullplayer` is a shim that `exec`s `/Applications/NullPlayer.app`. Every
  `nullplayer --cli …` line in `cli` therefore runs the installed build. Read that skill's flags;
  ignore its invocations.
- The installed app's defaults domain is `com.nullplayer.app`; the debug binary's is `NullPlayer`.
  Both exist on this machine with divergent contents.
- `NULLPLAYER_SKIN` and `NULLPLAYER_PLAY` are `#if DEBUG` only (`App/AppDelegate.swift:56,66`). A
  release or installed binary ignores them silently.
- The debug build is not the speed users see. To compare how something *feels* (a spectrum's speed,
  animation smoothness), build optimised with the hooks kept: `swift build -c release -Xswiftc -DDEBUG
  --build-path .build-reldbg`; `aimp-skin-guide` harness § *Comparing a spectrum with AIMP's* has the
  launch line and the framework link it needs.

Two consequences, stated as facts:

1. A recipe that builds any other way is a bug in the recipe. Release exists only for a deliberate
   profiling measurement, which is out of scope here.
2. **There is exactly one defaults domain in this skill: `NullPlayer`.** `com.nullplayer.app` is
   never read or written, so nothing here can damage the user's real preferences.

## Routing

| Route | Use when | Cost |
|---|---|---|
| **A — Don't launch the GUI** | The question is about a skin's scene, geometry, hit map, script, or any pure logic | seconds |
| **B — Launch preconfigured, don't click** | You need the running app in a specific mode / skin / playback state | one launch |
| **C — Drive it yourself** | The defect needs a click, drag, hover, or a view switch | one launch + CGEvents |
| **D — Hand the user a loaded session** | Judgment ("does it look right") — never a contextual menu, which is Route C | interactive |
| **E — Measure** | Always. Every route ends here | — |

**Not this skill:** `skin-screenshots` is the gallery GIF sweep and nothing else.
`live-ui-testing` is how not to fool yourself about what you measured. `testing` is `swift test`.
`cli` is the headless command surface — read its flags, ignore its invocations (Rule zero).

## Route A — don't launch the GUI

Applies when the answer is in a skin's scene, geometry, hit map or script rather than on screen.

1. Pick the headless entry point for the family.
2. Set the probe flag for the question you are asking.
3. Read the named line type out of the output.

```bash
WMP_SKIN="$HOME/Library/Application Support/NullPlayer/WMPSkins/corona.wmz" \
  WMP_RENDER_PROBE=all WMP_RENDER_HOST=playing \
  swift test --filter WMPRenderDumpTests/testSweepsSkinOrCorpus 2>&1 | grep '^PROBE'
```

| Family | Entry point | Day-one flags | Full flag table |
|---|---|---|---|
| `.wmz` | `WMP_SKIN=<file or dir> swift test --filter WMPRenderDumpTests/testSweepsSkinOrCorpus` | `WMP_RENDER_PROBE`, `WMP_RENDER_CLICK`, `WMP_RENDER_HOST=playing` | `wmp-skin-guide/reference/harness.md` |
| `.wal` | `WINAMP_MODERN_WAL=<file> swift test --filter WinampModernRenderDumpTests` | `WINAMP_MODERN_RENDER_PROBE` | `winamp-modern-skin-guide/reference/harness.md` |
| anything else | `swift test` | — | `testing` |

`WMP_SKIN` takes a file **or** a directory, so one command sweeps the whole corpus. The probe
flags are not copied here; go to the owning reference.

The CLI is also Route A — servers, radio, casting and library queries need no GUI:

```bash
BIN=.build/arm64-apple-macosx/debug/NullPlayer     # never `nullplayer`
"$BIN" --cli --list-libraries --source plex --json
```

**Confirm it took:** the probe printed the line type you asked for (`PROBE`, `CLICK`, `HOVER`), or
`--json` returned a non-empty array. A probe that prints nothing ran against nothing.

## Route B — launch preconfigured, don't click

**One command launches the debug build on any skin, playing, and verifies it:**

```bash
skills/app-control/scripts/launch.sh corona                 # .wmz   → -uiMode wmp
skills/app-control/scripts/launch.sh aquamp                 # .wsz   → -uiMode classic
skills/app-control/scripts/launch.sh 2222-cPro__Bento       # .wal   → -uiMode winampModern
skills/app-control/scripts/launch.sh modern:NeonWave        # Original submenu
skills/app-control/scripts/launch.sh "metal:Brushed Steel"  # Original-Metal submenu
skills/app-control/scripts/launch.sh "audion:Black Bar"     # Audion face → -uiMode audion
skills/app-control/scripts/launch.sh cube                   # cube mode, its saved faces → -uiMode cube
skills/app-control/scripts/launch.sh plexamp:wheel          # installed Plexamp skin → -uiMode plexamp (DEBUG)
skills/app-control/scripts/launch.sh /abs/x.plexampskin     # a Plexamp skin by path, imported via -plexampSkinPath (DEBUG)
```

It prints one line — `LAUNCH PASS: wmp skin 'corona'  pid … log /tmp/np.log` — or `LAUNCH FAIL: …`
and exits 1. **Trust that line and nothing else; do not hand-roll a skin launch.** Every other
way of doing it (`defaults write` recipes, `NULLPLAYER_SKIN` for a `.wmz`, a bare
`./.build/debug/NullPlayer`, `kill_build_run.sh` without `--debug`) has launched the wrong skin in
a past session, silently.

- `<skin>` is a bare installed name (searched across `Skins/`, `WinampModernSkins/`, `WMPSkins/`, then
  the `.wal` corpus's `WinampModernCorpus/{gold,silver}/`),
  `name.ext` to pin a family, or an absolute path. A name found in two families **fails and lists
  both** rather than guessing. A `.wmz` path outside `WMPSkins/` is imported via `-wmpSkinPath`.
  `audion:<name>` names a folder under `AudionFaces/` holding `index.json`, passed as
  `-audionFacePath`; it is confirmed by the log line `AudionFace: loaded '<name>'`.
- `--no-play` skips `NULLPLAYER_PLAY` (default: the `music` playlist playing; an exported
  `NULLPLAYER_PLAY` — a file, a `.cue`, or a `:`-separated list — replaces it). `--log <path>` (default
  `/tmp/np.log`). App arguments go after `--`; trace env vars are simply exported in front:
  `WMP_SEEK_TRACE=1 skills/app-control/scripts/launch.sh corona -- -winampModernShowVisualization 1`.
- It quits any running NullPlayer first — including another session's. Say so before using it
  while someone else's run is up.
- **Nothing to restore afterwards.** Session restoration is disabled with the *launch argument*
  `-rememberStateEnabled NO`, never a `defaults write`, so the saved Save State on Quit choice is untouched
  and there is no restore trap to race. (The old recipes' trap ran the instant a non-interactive
  `read </dev/tty` failed — restoring the previous skin and `rememberStateEnabled=1` while the app
  was still starting. That was the wrong-skin bug.)

Why each family is selected the way it is — only needed when changing `launch.sh`:

| Family | Mechanism | PASS means |
|---|---|---|
| `.wsz`/`.whsz` | `NULLPLAYER_SKIN=<path>` (DEBUG only) | `lastClassicSkinPath` rewritten to that path (deleted first) |
| `.wal` | `-winampModernSkinPath <path>` (DEBUG only) | log `WinampModern surfaces [<file>.wal]:` |
| `.wmz` installed | `defaults write wmpSkinName`, `wmpSkinViewID` deleted | `wmpSkinName` is the name **and** the app re-wrote `wmpSkinViewID` (it only does once a scene renders) |
| `.wmz` elsewhere | `-wmpSkinPath <path>` (imports it) | same |
| modern / metal | `defaults write modernSkinName\|metalSkinName` | a `ModernSkinLoader: Loaded skin` log line whose path ends in the `<name>` folder (the quoted name is `skin.json`'s `meta.name`, which differs for `Bubblegum Retro`, `EmeraldForge`, `Sakura Minimal`) / `Loaded built-in metal skin '<name>'` |

`NULLPLAYER_SKIN` is the classic loader: a `.wmz` there loads nothing and comes up unskinned
(440x170). `launch.sh` exists so it does not have to be remembered.

**Deleting `wmpSkinViewID` makes every `.wmz` launch a first launch.** The user's second launch
onward starts the view walk at the persisted player and skips the views ahead of it, so a defect
that only shows "after a relaunch" never reproduces through `launch.sh` — W299 measured fine on nine
launches that way. Reproduce it by killing the app and relaunching the debug binary with
`wmpSkinViewID` left in place (`./scripts/kill_build_run.sh --debug -- -uiMode wmp
-rememberStateEnabled NO`, with `NULLPLAYER_PLAY` set if the skin needs playback).

**The mode names do not match the menu.** `-uiMode modern` is the **Original** submenu;
`-uiMode winampModern` is the **Modern** submenu (`App/PlayerUIMode.swift:33-39`).

**`NULLPLAYER_PLAY` takes whatever a Finder open takes**, because it is the same call
(`application(_:openFiles:)` → `PlaylistDrop.openedTracks`): audio, `.cue`, video, and `.m3u`/`.m3u8`/`.pls`
(their entries). A folder or any other file is dropped with no log line and reads exactly like a
playback bug. A video there opens the video window, as a double-clicked one does; Windows → Video
Player stays inert until a video has been opened (`video-playback` § *Routing rules*). Media
recipes (audio/video × local/streaming) are in `reference/launch-recipes.md`.

Launch rules that still apply to anything `launch.sh` does not cover:

- **Redirect, never pipe.** `kill_build_run.sh --log <path>` writes the log; a pipe keeps the
  script attached. Live traces write to stderr, and a redirected `print` is block-buffered.
- **The front door un-throttles for you** (`taskpolicy -B`). A hand-rolled `nohup` does not: the
  app inherits background QoS, timers defer and animation stalls. Confirm with `ps -o nice= -p <pid>`.
- **Don't launch the app under `sandbox-exec`.** It aborts at startup creating the WOW audio unit
  (MISC M177), which says nothing about the build. To check that nothing loads from Homebrew, launch
  normally and run `vmmap <pid> | grep -E '/opt/homebrew|/usr/local'`: it should print nothing.
- **The domain is `NullPlayer`.** Never `com.nullplayer.app`.
- **A launch argument can stick.** `launch.sh <skin> -- -<key> <value>` overrides a default for the
  run, but a setting the app writes back when it loads it keeps the value: `-isWindowLayoutLocked NO`
  (Window Layout Lock forces every drag to move the group, so detaching a window needs it off) left the
  user's lock off after the run (2026-12-23). Read the key before the launch and write it back after
  quitting.
- Servers / radio / casting: don't launch the GUI — `"$BIN" --cli …` (Route A).

### Change state in a running session: the MCP server

To change what a launched session shows or plays without relaunching and without clicking — another
skin or family, a window opened or closed, a visualization, an option, a queue, a cast target —
call the MCP server's tools (`mcp-server`). A debug build serves it by default:

```bash
skills/app-control/scripts/launch.sh aquamp
C=skills/mcp-server/scripts/mcp-call.sh
$C skin '{"name":"corona"}'                    # any family; the reply names what is ticked
$C window '{"name":"equalizer","show":true}'   # show is a target state, not a toggle
$C play '{"query":"kid a"}'; $C now_playing
```

- It fires the app's own menu items (`ContextMenuBuilder` → `NSApp.sendAction`), so the action is
  the one a pick runs, with no Accessibility, no frontmost app and no keystroke that can land in
  the user's browser. Prefer it to `menu.applescript` for setup.
- **Scripts source `scripts/lib/mcp.sh`** with `PID` set to the build they launched: `mcp <tool>
  '<json>'` (fails on an error reply, and refuses unless that pid is the one listening on the MCP
  port, so the installed app is never driven), `mcp_pick_row <family> <skin>` (an exact row, by ref),
  `mcp_family`, `mcp_current`, `mcp_skin_rows`, `mcp_window_show`, `mcp_windows_off`. `capture.sh`, `enumerate_skins.sh`,
  `groupshot.py`, `size-isolation-test.sh` and `skin-mode-switch-test.sh` drive the app through it;
  the window census and interaction matrix use it to clear windows, and keep the menu toggles they test.
- **A skin pick waits for the load.** For a skin file that loads after the click (`.wal`, `.wmz`,
  Audion, Sonique, AIMP, Plexamp), `skin` returns once no load holds the loader and the skin on screen is
  the one picked, replying `Done: … ✓ (loaded)`, or fails after 60 s naming what is on screen
  (`MCPSkinLoad`). A family switch ("Switch to …") does not wait for the family's own skin.
- **`window {name:"all", show:false}`** hides every window but the main one: the rows the Windows
  menu tags as windows (`ContextMenuBuilder.windowToggleTag`), never Window Shadows, UI Size or
  another setting, and never a checked-but-disabled window a skin pins open.
- It does **not** test the menu or the click. A defect in opening, drawing or hit-testing a menu,
  or anything a gesture causes, is still Route C; and items that open a dialog (titles ending in
  "…": *Load … Skin...*) are not exposed, so `menu.applescript load` stays the way to answer one.
- Replies are the player's own state, not a measurement: confirm what is drawn with Route E.
- It listens on 127.0.0.1:8766. If the user switched it off in the debug build (`mcpServerEnabled`
  false), pass `-- --mcp-server` to serve that launch only; never write the default back.

## Route C — drive it yourself

Applies when the defect needs a click, drag, hover or a view switch. Build the tools once:
`skills/app-control/scripts/build.sh`.

1. Launch via Route B.
2. Get the window id and origin from `winhelper windows`.
3. Get the control's coordinates **from the subsystem's probe** (Route A), never from a screenshot.
4. Raise the app and drive one throwaway gesture — the first click on an inactive window is
   consumed activating it.
5. Mark the log, act, read from the mark.

```bash
WH=skills/app-control/scripts/winhelper
PID=$(pgrep -x NullPlayer | head -1)
read -r WID _ X Y W H _ < <("$WH" windows --pid "$PID" --size 289x283)   # the skin's own canvas
"$WH" raise "$PID"                                        # exits non-zero unless it is frontmost
"$WH" click  $((X+320)) $((Y+291))                       # throwaway: activates the window
"$WH" drag   $((X+320)) $((Y+291)) $((X+400)) $((Y+291)) $((X+500)) $((Y+291))
```

- **Match the window by its size, never by `head -1`.** A `.wmz` window list can carry a second,
  transient row for the same app — a different id at a different origin — and a click computed from
  it lands on the desktop: the gesture posts, the log shows the hover/down repaints of *nothing*,
  and it reads exactly like a dead control. Two measurement runs on 2026-09-17 were thrown away to
  it, one of them a "0 redraws" rate that was really a pane that never opened. Pick the row whose
  `w`/`h` are the skin's own canvas (`$WH windows --size 289x283`, and `--pid` so the installed
  app's rows never match), and **confirm the state you think you set** from the subsystem's own
  trace before measuring anything against it.

| Verb | What it posts |
|---|---|
| `winhelper windows [--pid <n>] [--size <w>x<h>]` | `id layer x y w h alpha title`, on-screen windows owned by NullPlayer, front to back |
| `winhelper raise <pid>` | frontmost via System Events **by unix id**; exits non-zero unless that pid is frontmost afterwards |
| `winhelper park <pid> <title> <x> <y>` | moves the window with that title to a top-left screen point and raises it, then reads the position back; non-zero if no window has that title or it landed elsewhere — use it before `capture` on a window that runs off the screen |
| `winhelper capture <id> <out.png> [--pid <n>]` | the window's own content (`screencapture -l`), size-checked — see below |
| `winhelper capture-all <outdir> [--pid <n>] [--size <w>x<h>]` | `capture` for every matching window, one PNG each; non-zero if any is refused |
| `winhelper capture-region <x> <y> <w> <h> <out.png>` | the **screen** over a rect (`screencapture -R`), top-left points as `windows` — everything on top of it included, so raise the build first. The only way to see a `.wmz`/`.wal` window's drop shadow, which is a separate window; capture the window plus ~40 pt each side |
| `winhelper click <x> <y> [shift\|option\|command\|control …]` | `mouseMoved`, then down/up **with `mouseEventClickState = 1`**, holding the named modifiers (⌘-click and ⇧-click to multi-select rows) |
| `winhelper dblclick <x> <y>` | two clicks, the second at `clickState = 2` |
| `winhelper rclick <x> <y>` | a right-button click: opens the view's contextual menu, which stays up for Accessibility to read and pick from (below) |
| `winhelper clickdiff <x> <y> [--pid <n>] [--size <w>x<h>] [--settle <s>]` | the window-frame check: `before` rows, a `click`, a wait (1 s default), `after` rows, then one `changed`/`gone`/`new` line per window; **exits 2 when nothing changed**. `dblclickdiff` is the same with `dblclick`. `--size` filters only the *before* listing |
| `winhelper scroll <x> <y> <count> <delta> [line\|precise] [h]` | `count` wheel events at one point; `precise` is a trackpad (points), `line` (the default) a mouse wheel (lines); `h` posts the delta on the horizontal axis (negative scrolls content left) |
| `winhelper key <pid> <keycode> [shift\|option\|command\|control …]` | a key down/up posted to that process (`CGEvent.postToPid`), delivered to its key window. System Events `key code` from an agent shell was dropped with no error (2026-10-08). Check which window is key first: a keystroke to the wrong one reads like a dead shortcut |
| `winhelper move <x> <y> …` | `mouseMoved` through the path, 250 ms apart |
| `winhelper drag <x> <y> …` | press, `leftMouseDragged` through the path, release at the last point |
| `osascript menu.applescript mode\|skin\|load\|list\|current\|family\|closeaux <pid> …` | the Skins / Windows menu verbs, for when the menu itself is under test; for setup use the MCP tools (Route B). `skin` picks a skin (switching family if needed), `mode` presses "Switch to …", `load <sub> <path>` answers "Load … Skin..."'s open panel (types into it, so the build is raised first), `family` names the ticked family |
| `bento_tabs.sh [--skin <name\|path>] [--no-launch] [--keep] [click:<tab> \| rclick:<tab> \| menu:<item> \| reset \| relaunch …]` | any ClassicPro skin's SUI tabs, either engine (cPro-Bento by default) — driven from the strip and the Windows menu, one row per step and a `VIOLATION` line per rule still broken after five reads a second apart (tick = tab in the strip, clicks change nothing but the selection, the tab menu offers no Auto Close Tab, a relaunch keeps the strip). The tabs come from the app's `TABS` trace, never a per-skin table, and no steps runs a sequence built from them; exits 1 on a violation, 3 (SKIP) on a skin with no strip (B350) |
| `bento_tabs.sh --no-launch <step …>` in cube mode | drives the front face: launch with `WINAMP_MODERN_TAB_TRACE=1 skills/app-control/scripts/launch.sh cube --log <log>`, then pass `BENTO_TABS_LOG=<log>` and explicit steps (`click:<tab>` …) — the default suite relaunches, which needs the script to own the launch. Only the face on screen prints `TABS` lines, and the tabs are placed from the window's centre (the face sits centred at scale 1). Turn with `winhelper key <pid> 123–126 command` (⌘-arrows) between runs |
| `bento_tabs.sh --all [--from <n>] [--count <n>]` / `--list` | the same over every corpus (gold, silver, bronze) and installed skin that loads the ClassicPro engine — about 100, ~2 min each, a skin's own MAKI timers can make it far slower on a debug build — one `PASS`/`FAIL`/`SKIP` line each, the distinct violations under a `FAIL`; `BENTO_TABS_SKIN_LIMIT` (default 600 s) stops one that hangs. `--list` prints the skins |
| `osascript menu.applescript windowitems <pid>` | one `index\|name\|enabled\|checked` line per Windows-menu window toggle — block 1 minus Main Window, Debug Console and Recreate Windows (Debug), plus a `.wal` skin's own windows |
| `osascript menu.applescript toggle <pid> <index> <name>` | presses (`AXPress`, menu unopened) Windows item `index`, erroring (exit non-zero, nothing clicked) if its name is no longer `name` |
| `winhelper stopped <x> <y>` | the user's stop for a script that drives the mouse: exits 0 and says why when Escape is held or the pointer is more than 3 pt from where the script last left it; exits 1 otherwise. Posts nothing |
| `winhelper screens` | each display's `visibleFrame` as `x y w h scale`, in the same top-left points as `windows` |

- **A skin window's drop shadow is never a row.** Each `.wmz`/`.wal` window carries a click-through
  child titled `NullPlayer.SkinShadow`, 30 pt larger on every side. `windows`, `capture-all` and every
  script built on them leave it out; `requireNullPlayer` skips it too, so a press in that 30 pt ring
  is judged by the window really under it and refused. `capture` is the one verb that needs it: `-l`
  returns a window **with its children**, so every skinned window comes back as a group, and the
  window's own rect is cropped out of it against its shadow row (`cropped-from-group`).
- **A press lands only on NullPlayer.** `click`, `dblclick`, `clickdiff`, `scroll` and the first
  point of `drag` exit 1 and post nothing unless the frontmost window under that point belongs to
  NullPlayer. A point off every screen is refused too, even under a NullPlayer window parked
  there: the window server clamps it to the screen's edge, where it lands on something else
  (Audion's Library Browser tabs at x=2499 on an 1800-pt screen, 2026-12-17). An empty lookup reads as 0 in shell arithmetic: on 2026-09-27 an unchecked
  `read … < <(winhelper windows | grep …)` clicked the menu bar and dragged from the screen's
  top-left corner, and hung Finder and the Dock. Check the lookup anyway (`[ -n "$X" ] || exit 1`).
  The Dock can hold a transparent full-screen window above every app (seen 2026-10-08, macOS 27),
  which refused every press as `on Dock`; a Dock window over a point inside a screen's
  `visibleFrame` is passed over, and the window under it must still be NullPlayer's.
- **`clickState` is why clicks used to do nothing.** An event posted without it arrives
  `clickCount == 0`: any handler gating on `clickCount == 1` ignores it while the window still
  highlights. Both `click` and `drag` set it. Measured A/B on the same browser row: the pre-fix
  tool's two rapid clicks opened **0** windows and logged nothing; `dblclick` at the identical
  point opened the video window and logged `VideoPlayerView: Playing`.
- **A hover is not a click with the buttons left out.** `onMouseOver`/`onMouseOut` fire on the
  *edges* between controls, so the path is the test — and the app must be frontmost, or a
  borderless window gets no `mouseMoved` at all.
- **`menu.applescript` closes menus through Accessibility (`AXCancel`), never with Escape.**
  `key code 53` goes to the *frontmost* app, so a menu opened on the background debug build stayed
  up, held it in menu tracking, and every later toggle silently did nothing; a verb that errors
  half-way closes its menus too. A NullPlayer row at a layer other than 0 in `winhelper windows`
  is an open menu — nothing driven while one is up can be trusted.
- **A System Events `keystroke` goes to the frontmost app, never to a pid.** Answering an
  `NSOpenPanel` means typing (⌘⇧G, the path, Return to go there, Return to open), and on 2026-12-05
  the user had switched to their browser between steps: every click was refused (`on Zen`) but the
  keystrokes landed in the browser and in the agent's own terminal prompt, which sent the typed path
  as a message. Run `winhelper raise <pid>` in the same command right before typing and stop on
  its non-zero exit — and don't drive the GUI at all while the user is using the machine.
- **`menu.applescript` requires a pid** and resolves `first process whose unix id is <pid>`. There
  is no name fallback: `process "NullPlayer"` is ambiguous whenever the installed build is also
  running, which is how it gets driven by accident.
- **A menu toggle is a user decision, and it outlives the process.** `toggle` and `closeaux`
  (which `window-census.sh` runs first) write a `.wal` skin's remembered window visibility, and
  `launch.sh` turns off session restore but not that. So a window the last run closed stays closed
  on the next launch, and one it left open comes back. B154 was filed as "the equalizer is shown
  during load and then hidden". The hiding was the harness's own `closeaux`. Before blaming the
  app for a window that appears or vanishes, check what the previous run's toggles left behind.
  `closeaux` unticks **every** checked Windows-menu item past Main Window, so it also turns off
  **Save State on Quit**: a run that relies on quit-and-restore must close windows by toggling only
  the `windowitems` rows whose checked column is `1` (2026-10-08, M20: the saved state silently
  stopped updating).
- **A contextual menu is drivable: `rclick`, then Accessibility.** The open menu is an `AXMenu`
  child of the window it was opened on (it shows in `windows` as a layer-101 row). Address every
  element by its full path, never a stored reference (`set m to UI element 1 …` resolves to a dead
  `menu "<title>"`); a submenu is `click` on its item, then `UI element 1 of` that item:
  ```applescript
  tell application "System Events" to tell (first process whose unix id is <pid>)
    title of every UI element of UI element 1 of window "Playlist"      -- the items
    click UI element 11 of UI element 1 of window "Playlist"            -- open a submenu
    click UI element 1 of UI element 1 of UI element 11 of UI element 1 of window "Playlist"
  end tell
  ```
  **An item's `enabled` is not state:** a menu that autoenables reports its own validation, not
  the `isEnabled` the code set — read the effect from the log. Measured 2026-10-15 on the Classic
  and Original queues' Assign EQ Profile menu, through the `[eqprofile] assign` line.
- **`capture` refuses a picture that is not the window.** `screencapture -l` returns a
  **full-screen** image for an off-screen or stale id, and the **whole docked group** for a window
  with attached windows (a 197x194 pt `.wmz` pane came back 950x890 pt, it plus two docked
  neighbours, 2026-09-24). `capture` checks the pixel size against the window's points × scale;
  a group-sized image is cropped to the window and marked `cropped-from-group`; anything else exits
  non-zero. It retries three times, 400 ms apart, because a pane that is fading in or resizing
  changes size between the listing and the shot. `-l` sees the window regardless of occlusion,
  unlike `-R`, which photographs the screen.
- **A see-through window captures white.** A `.wal` frame laid over a separate content window
  (Ebonite's, Itemskin's `desktopalpha` glued frames) comes back from `capture` with its hollow
  middle filled white, which reads exactly like a frame painting over its content. Three launches
  were spent on that on 2026-10-20 while Ebonite's Album Art was drawing the cover correctly.
  Photograph the screen with `capture-region` before believing a white interior.
- **A wheel gesture has two devices and a surface may read only one (W246).** `.line` events carry
  a line count and `.pixel` events a precise, continuous delta in points — the trackpad's, and the
  only one `hasPreciseScrollingDeltas` is true for. A list that advances one row per event however
  hard you flick is reading the delta's *sign*; one that ignores a flick entirely may be reading
  the other unit. Post both before concluding anything, and remember a scroll is **state the
  screen holds, not a log line** — capture the window, do not grep for it.
- **A scroll position can be undone faster than you can capture it.** WMP's playlist was pulled
  back onto the playing track by every host refresh, ~12 a second, so the gesture *did* land and
  the picture 80 ms later showed it had not. If a gesture seems not to take, capture immediately
  after it **and** again a second later: two different pictures mean something is fighting you,
  not that the event missed.

**Confirm it took:** the subsystem's live trace shows the gesture. A `WMP_SEEK_TRACE=1` drag prints
one `performSlider` per point and **exactly one** commit; a commit per move is the W156 regression.

## Route D — hand the user a loaded session

Applies to judgment ("does it look right") and anything a synthetic gesture cannot do. A
contextual menu is not that: `rclick` plus Accessibility drives it (Route C). **The agent owns the process and the log; the user owns the mouse.**

1. Launch it yourself with `launch.sh` (Route B) and wait for `LAUNCH PASS`. The user runs nothing.
2. Tell the user it is up, on which skin, and what to look at.
3. **End your turn.** Do not block, do not sleep, do not background a watcher.
4. Mark the log's line count. On the user's next message, read from that mark, answer, re-mark,
   end the turn.

**Confirm it took:** the `LAUNCH PASS` line.

## Route E — measure

Every route ends here.

1. `winhelper windows` for the window id and geometry.
2. Capture **the window**, not the screen.
3. Two captures separated in time, compared, for anything that should be changing.

```bash
WID=$("$WH" windows | awk -F'\t' '$2==0{print $1; exit}')
screencapture -o -x -l "$WID" /tmp/t1.png; sleep 6
screencapture -o -x -l "$WID" /tmp/t2.png
cmp -s /tmp/t1.png /tmp/t2.png && echo "IDENTICAL" || echo "DIFFER"
```

- **`-l <windowid>` captures the window's own content. `-R <rect>` captures whatever is on top**,
  which is routinely your terminal. A conclusion drawn from a `-R` capture is worthless.
- **On a docked window, `-l` returns the whole docked group**, not the window you named. The
  image spans the union of every docked member, and its origin is the group's, not the window's
  — so a coordinate read off that capture is wrong by however far the window sits into the
  group. **Check both dimensions**: a stack docked vertically has the group's height and the
  window's width, so a width-only check passes while the capture is still the group and every
  `y` you read is wrong. Divide each capture dimension by 2 (retina) and compare with the row
  `winhelper windows` gives for that id; if **either** disagrees, map back through the group
  origin — the smallest `x` and `y` among the docked rows, which is not necessarily one
  window's corner:

  ```bash
  "$WH" windows | awk -F'\t' '$2==0 {if(gx==""||$3<gx)gx=$3; if(gy==""||$4<gy)gy=$4} END{print gx,gy}'
  # screen point for a capture pixel (px,py):  x = gx + px/2 ,  y = gy + py/2
  ```

  Measured: main + Playlist docked, `winhelper` reports the Playlist as `344x145`, the capture
  comes back `688x580` — 344 wide (agrees) and 290 tall (the group).
- **Mark the log before acting and read from the mark.** The startup log is thousands of lines of
  server chatter; `grep -o "^[^{]*"` strips the JSON bodies.
- **Take a control.** One capture of a thing that should change proves nothing.

**Confirm it took:** you can name the two artefacts your conclusion rests on.

### Playback snapshot — read audio and cast state from the running app

`skills/app-control/scripts/playback-snapshot.sh [<pid>]` makes the running **debug** build write
one snapshot and prints it. It is the instrument for "it says playing but nothing is heard",
"why didn't Play do anything after the cast", and any question about what the engine, the audio
graph or the cast session thinks right now — without an instrumented rebuild. lldb does not attach
to the ad-hoc-signed debug build, so this is the only way to read that state live.

```
snapshot at=2026-09-29T23:51:42Z pid=55912
engine state=stopped track='nil' index=-1/13 time=0.0
engine pipeline=local audioFile=false running=false player.playing=false player.sampleTime=nil crossfadeActive=false
engine volume=0.57 mainMixerOut=0.57 player.volume=1.00 eqBypass=false pitchRate=1.00
graph recovery=ready pendingIntent=nil needsReplacement=false retryScheduled=false
output engineDevice='MacBook Pro Speakers' systemDefault='MacBook Pro Speakers' selected=default format=48000Hz/2ch
level mainMixerPeak=n/a (engine not running)
cast session=nil state=nil currentCast=none isCasting=false routingActive=false anyActive=false
cast position=nil sessionPlaying=nil sonosRooms=0 localFileCastInProgress=false
```

- **`level mainMixerPeak` is measured**, by a 0.3 s tap on the main mixer — never inferred. It is
  the one field that tells silence from sound: an empty player node reports `player.playing=true`
  with an advancing `player.sampleTime` while it renders nothing. It is taken after the volume
  control, so read it beside `engine volume`; `n/a` for the streaming pipeline (AudioStreaming has
  its own engine) or a stopped engine.
- **`output engineDevice`** is the device the engine's output unit is really bound to, read from
  the unit; `systemDefault` is macOS's. With `selected=default` they must match — a mismatch is a
  routing defect. With a device chosen in the output menu, `selected` is its id and a mismatch is
  expected.
- **`graph recovery` / `pendingIntent`** show a held post-cast rebuild and the request waiting on
  it (`audio-system`, graph recovery).
- The trigger is `SIGINFO` (`kill -INFO <pid>`, or Ctrl-T in the terminal running the app); its
  default action is ignore, so a release or pre-snapshot build is never killed — the script just
  times out. The app also logs every line with a `SNAPSHOT` prefix, so a `--log` capture carries
  it in sequence with everything else.
- **Run it unsandboxed.** From a sandboxed agent shell `kill` returns success and the signal never
  arrives; the script times out and says so.
- It changes nothing: the tap is removed after 0.3 s, and reading is on the main thread. A
  second trigger while one is measuring is dropped (logged `SNAPSHOT skipped`), since the mixer
  bus takes one tap.

**Confirm it took:** the first line's `pid` is the process you meant and `at` is now.

### Stream pause–seek–resume (server playback regression test)

`skills/app-control/scripts/stream-pause-seek-test.py --library <L> --artist <A> --album <B> [--track <substr>] [--fades] [--no-pause]`
builds the debug binary (via `scripts/lib/swiftpm.sh`), plays a Plex stream in the headless CLI
through a pty, pauses it `--pause-at` seconds (default 2.5)
before the end, seeks back 20 s while paused, resumes, and times how long the track keeps playing
against what the clock promised. Prints one line, `STREAM-PAUSE-SEEK PASS|FAIL|ABORT: …`, exit 0 / 1 / 2;
the log (`--log`, default `/tmp/np-stream-pause-seek.log`) carries the `--verbose` NSLog lines with
`DRIVER` marks. It never touches a running GUI. Pick the album from `scripts/testdata.sh servers`;
the track played (the album's first, or the `--track` match) must run well past `--lead` seconds.
`--fades` turns Sweet Fades on, so the pause lands mid-crossfade into the next track. Verified on
`--library AD-FLAC --artist "Dead Meadow" --album "Dead Meadow" --track Lady` (`--track la` with
`--fades`). Run it after any change to `StreamingAudioPlayer` pause/resume/seek or the streaming
branch of `AudioEngine.seek`/`play`.

- **ABORT is "proved nothing", not a pass.** It fires when the build fails, the stream never reached EOF before the
  pause (the defect needs the download finished — raise `--lead`), or the track changed before the
  pause: rapid +10 s seeks on these FLAC streams intermittently raise `codecError` /
  `streamParseBytesFailure` and auto-advance, independent of the pause path. `--seek-gap 2`
  (default) keeps that rare; rerun on ABORT.
- `--no-pause` is the control: the same seeks while playing, which always worked.

**Confirm it took:** the log shows `Finished buffering entry` before `DRIVER PAUSE`, and
`StreamingAudioPlayer: Applying seek held while paused` at `DRIVER RESUME`.

### Skin window-size isolation (user-level regression test)

`skills/app-control/scripts/size-isolation-test.sh [<wmz A> <wmz B>]` (default `Ice anemone`) checks
that no skin inherits another's window sizes, through the menus and real resizes. Steps: resize the
analyser under A, switch to B in place, back to A, then switch mode to Classic and back. One
PASS/FAIL line per check, then `SIZE-ISOLATION PASS|FAIL`, with a matching exit status. It takes the
machine for about two minutes and saves and restores the debug defaults domain. Run it after any
change to `HostedWindowBorderLayout`, the mode-switch rebuild, or a native window's default size.

`skills/app-control/scripts/skin-mode-switch-test.sh "<window>" [--expected <census windows.tsv>…]`
is the cross-mode form. The window stays **open** through a chain that enters every mode from
another (Classic, Original, Metal, `.wal`, `.wmz`, Audion, AIMP) and switches skin within each. It is resized
before every switch, and after each one:
- the window must still be open;
- it must not keep the previous size (a leak);
- back in a `.wmz` skin, it must have that skin's own size;
- in Classic, it must be at the classic default;
- with `--expected`, a switch into a new mode must land on that skin's fresh-launch census size.

Within Classic, and within Original/Metal (one family in the code), an open window keeps the user's
stretch across a skin change, as it always has. Pick windows by how their size is decided:
`Spectrum Analyzer` (stack), `Visualizations` (side window), `Sonos Rooms` (own show path). About
3–4 minutes each.

### Skin family switching matrix

`skills/app-control/scripts/skin-pick-matrix.py` checks the Skins menu's family switching through the
real menus: a skin picked in every family from every other family, every "Switch to …" item, and
"Load … Skin..." through the open panel. Each cell must tick the target family and skin, log a
`reloadUI` switch exactly when the family changed, and show the family's own load evidence. Six
families (Classic, Original, Modern, Media Player, Audion Faces, AIMP; Metal's skins sit in
Original's submenu), 74 cells, about ten minutes, ending `SKIN-PICK MATRIX PASS|FAIL`. It saves and
restores the debug defaults domain and deletes the `Matrix*` skins it imports. The load pass types
into the open panel, so keep the keyboard free, or pass `--no-load` to skip it (66 cells). Run it
after any change to a Skins-menu action or to `reloadUI`.

### Finder open matrix

What a Finder open (double-click, Open With, or a drop on the Dock icon) does in each skin family. Run
it after any change to `application(_:openFiles:)`, the launch order in `applicationDidFinishLaunching`,
`CFBundleDocumentTypes`, or how the app activates:

```bash
skills/app-control/scripts/finder-open-matrix.sh                        # every family, ~17 min (Classic ~3)
skills/app-control/scripts/finder-open-matrix.sh --family wal --scenario 3
```

It is the one recipe that runs the debug build **as an app bundle**, because only a bundle receives
the `odoc` Apple Event Finder sends. `NULLPLAYER_PLAY` and `launch.sh` call `openFiles` directly and
skip the event. The script builds, assembles `<out>/NullPlayer.app` with `scripts/lib/assemble_app.sh`,
signs it ad hoc and registers it with LaunchServices. Then each row sends `open -a <bundle> <files>`.
The trap unregisters and deletes the bundle.

- **Rule zero still holds.** The bundle's `CFBundleIdentifier` is rewritten to `NullPlayer`, so it reads
  and writes the debug domain and never `com.nullplayer.app`. A DEBUG build keeps credentials in
  that domain rather than the Keychain (`KeychainHelper.useKeychain`). Without that, the fresh ad-hoc
  signature blocks launch on a Keychain prompt for the release app's items. The domain is saved
  first, then put back before every cold launch and on exit.
- **Flags:** `--family classic,modern,metal,wal,wmz,audion,sonique` (default: all);
  `--scenario 0..7`. The default is 0–7 for Classic, 1 3 6 7 for Original/Metal and 1 3 6 for the
  rest; an explicit list applies to every family. Also `--out <dir>` (default
  `/tmp/np-finder-open/<timestamp>`), `--no-build`, and `--keep`, which leaves the bundle on disk,
  unregistered.
- **Scenarios:**
  - 0: which registered `com.nullplayer.app` copy LaunchServices would launch. It is read through
    NSWorkspace; nothing is launched.
  - 1: cold open with Remember State on and a different session saved. The seed is a real AppleScript
    quit.
  - 2: cold open with Remember State off.
  - 3: warm open while playing. In 3a another app is frontmost; in 3b the main window is closed through
    Windows > Main Window.
  - 4: warm open of mp3 + flac + m4a.
  - 5: m4a, flac, ogg, opus, wav, cue, m3u and pls, one at a time.
  - 6: mp4, mov and mkv, cold and warm, then mp3 + mp4 together.
  - 7: cold into Compact Mode, then a warm open there, then cold into Compact Window.
- **A PASS is what a Mac user expects of a default app.** That means the file plays (from the snapshot's
  title and queue size), NullPlayer is frontmost (`lsappinfo`), a window is on screen (`winhelper`), and
  the type is declared in the bundle's own `CFBundleDocumentTypes`. Compact Mode is menu-bar only by
  design, so there the file plays and no window may open. Row 1 also needs the saved settings to
  have been restored. An unknown `--scenario` number exits 2. All 72 family rows passed on
  2026-11-24, so a FAIL is a regression.
- **What it reads, and why:**
  - Each cold launch's NSLog goes to `<out>/logs/` through `open --stderr`. The unified log shows a
    bundled build's NSLog as `<private>`.
  - Frontmost is read with `lsappinfo`. System Events' `first process whose frontmost is true` errors
    on macOS 27.
  - "Declared" is computed from the Info.plist. LaunchServices' Open With list leaves out a bundle in
    a temp directory.
  - Test media is cut from a 3-minute track and titled after its file name. A short clip ended during a
    later row once and read as that row stopping playback.
- `<out>/rows.tsv` has columns `result family row evidence`. `<out>/shots/` holds window captures.
  `swift test --filter FinderOpenRoutingTests` is the unit-level counterpart.

### Window open / stretch / close matrix

```bash
skills/app-control/scripts/window-interaction-matrix.sh <skin> <out.tsv> [app args…]
WINDOWS="Playlist Editor,Equalizer" skills/app-control/scripts/window-interaction-matrix.sh <skin> <out.tsv>   # only those
```

**Ask before running it, and tell the user how to stop it: move the mouse, or hold Escape.** A run
that went wrong is not re-run until its cause is fixed (CLAUDE.md § *Rules*: never re-run a long operation to get around a bad first run; fix the cause first). Before
every step it checks that the pointer is where it last left it (`winhelper stopped`). On the first
move it logs `STOPPED`, prints `MATRIX <skin>: STOPPED (…)` and exits 3, so a loop over skins
must stop on exit 3. A quit app ends the run. Every press is logged to `<out.tsv>.presses.tsv`
(`posted`, or `refused` with winhelper's reason).

It once clicked what looked like the desktop for minutes, skin after skin, with no way to stop it
(2026-12-16). Its opacity check never ran: it captured to `.drawn.png`, `screencapture`
refuses to write a file whose name starts with a dot, and a failed capture let every point through.
So the close search clicked all 42 corner points per close, including a skin's shadow margin and
anti-aliased rim. Those are drawn at alpha 4 to 75 (Kenwood KX-800's corner, measured 2026-12-17),
look like the desktop, and pass the window-rectangle guard. Now a failed capture presses nothing
and logs `capture-failed`, and it presses only **opaque** art (alpha ≥ 250 in the
window's capture), tries the likeliest close point first (12 pt in, 10 pt down), and stops after
`CLOSE_CLICKS` presses (default 12). Every wait polls for its change and then for a still frame, because a
closing window shrinks before it goes, and a frame read mid-animation reads as a click that resized
it. Measured 2026-12-17 on Kenwood KX-800, Playlist Editor and Equalizer: 22 s for both, every close
`CLOSED` at the first press, 7 presses, all posted on the windows. A mouse move during a full run
stopped it at the next step (11 s in, exit 3). An Accessibility hit test was tried as the guard and rejected:
it answers from the app's own Accessibility tree, reporting NullPlayer at alpha 4 and nothing on
opaque art.

For each Windows-menu window it opens the window, closes it, reopens it, drags five edges (bottom-right,
bottom, right, left, top) by 40 pt and closes it again; the main window is stretched and closed last.
It prints one line per skin: `MATRIX <skin>: N closed, N not-closed,
N hidden-but-checked`. Rows (`skin window step result detail`) are appended to the TSV, so a set of
skins can share one file.

- **A close is verified, not inferred.** `CLOSED` means the window is off screen, its Windows-menu
  item is unchecked, and Accessibility does not report it minimized. Leaving the on-screen list
  alone proves nothing, because a minimize or `orderOut` looks the same.
- **The close target is searched for.** The search clicks opaque points of the top-right corner,
  down to 40 pt, likeliest first: up to `CLOSE_CLICKS` (12) per close, and a window with no close
  target takes all of them, at both sizes. A window whose edges are not opaque (a shadow margin) is
  not dragged; its rows read `transparent`. That is why it is a chrome regression check and not a per-skin test. Never run
  it during a skin intake or triage. The target moves by mode: Classic's 9×9 box, a gloss frame's corner hit area,
  a `.wal` skin's art. Sonos Rooms and Waveform sit 10 pt down, and a stretched Classic EQ
  letterboxes its art, pushing the close about 20 pt down. A miss that shades, resizes or minimizes
  the window is logged as `<step>-miss` and undone.
- **`NOT-CLOSED` is something to classify, not a failure.** Original/Metal with Hide Title Bars on
  (`hideTitleBars`, which only those modes read) and some gloss-framed `.wmz`/`.wal` windows have no
  close target. The row names a `noclose-*.png` capture saved beside the TSV. Pass
  `-hideTitleBars NO` to show title bars for one run without writing the setting.
- **Stretch results are recorded, not judged.** Not every window stretches in every mode, so
  `resize`, `move` and `none` are all results. Synthetic drags are timing-sensitive: one run's left
  drag can travel 30 pt instead of 40 and change the rows after it. Repeat a run before treating a
  one-row difference as a regression.
- **A/B against another build:** the script measures the checkout it lives in. To compare against
  another commit, add a worktree there (`git worktree add --detach <dir> <sha>`), symlink
  `Frameworks/` and `skills/app-control/scripts/winhelper` into it from this checkout, run the
  worktree's copy of the script, then diff the first four columns of the two TSVs.

### Window census

Where each Windows-menu window opens and how big it is, per skin, in one command. **To run one for
a user, go through the `window-census` skill**, which covers what to confirm first, the worker
hand-off and what to report. This section is the instrument.

```bash
skills/app-control/scripts/window-census.sh aquamp corona 2222-cPro__Bento modern:NeonWave "metal:Brushed Steel" [--shots] [--out <dir>] [--no-play]
skills/app-control/scripts/window-census.sh --all wal,wmz          # every installed skin of those families (also classic, original, metal, audion, aimp)
skills/app-control/scripts/window-census.sh --list all             # print the skin list, launch nothing
```

Families are `classic`, `original`, `metal`, `wal`, `wmz` and `all`. Classic, `.wal` and `.wmz`
skins come from the `Application Support/NullPlayer` skin folders as `name.ext`, so the extension
pins the family. Original skins are the bundled `Resources/Skins/*` plus user `ModernSkins/`
folders, and Metal skins are `builtInMetalSkinNames` plus user `MetalSkins/`.

It launches each skin with `launch.sh` (playing, so the vis windows have signal), closes every
auxiliary window, records that **baseline**, then for each `windowitems` line toggles the item
on, waits for a stable listing, records the diff, and toggles it off again. **Every item is
measured on its own from the same baseline**, so a row does not depend on the order and two runs
give the same rows apart from window ids. A stable listing is two identical `winhelper windows`
reads 250 ms apart, **alpha excluded** (a `.wmz` pane fades in), capped at 4 s. Stdout is one
`CENSUS <skin>: main WxH, N opened, N no-window, N unreachable, N residue` line per skin. A corpus
run takes about a minute per skin, so hand it to a worker and run it in the foreground. With
`--shots` it waits 10 s after launch before the baseline, so timer-filled texts and cross-fades
have settled, and captures the baseline windows (main first) as `shots/<skin>/<role>-<id>.png`
beside the item windows.

**Skins are isolated from each other.** The app saves window sizes in its defaults, and some of
those keys are shared by every skin (`hostedInteriorSize2.*`; see
`~/.claude/plans/skin-window-size-isolation.md`), so without protection a skin opens at sizes the
previous one left. The census saves the debug `NullPlayer` domain once to
`<out>/defaults-baseline.plist`. Before every skin it quits the debug build (never the installed
app) and puts that copy back, and it does the same on exit. The restore is `defaults delete` and
then `defaults import`, because `defaults import` alone *merges*. Rows are therefore comparable
within a census. They are not factory sizes while the baseline still holds shared size keys.

Output (default `/tmp/np-window-census/<timestamp>/`). Every TSV has one header row, no comment
lines and one value per column:

| File | One row per | Columns |
|---|---|---|
| `windows.tsv` | window: the baseline windows (`role` `main`/`baseline`), then each item's (`role=item`); an item that opens several windows gets several rows, largest first, and a window-less item one row with empty geometry | `run skin family role item status enabled win_id x y w h title reachable overlap_main residue shot notes` |
| `skins.tsv` | skin, including launch failures (`launch_ok=0`, `error`) | `run skin family launch_ok main_w main_h max_w max_h max_item items opened no_window other unreachable residue error` |
| `meta.tsv` | setting | `key value`: screens' visible frames and scale, UI size, the defaults baseline |

`report.md` is rebuilt from the three files on every run. `--shots` adds `shots/<skin>/<item>.png`
(one `winhelper capture` per opened window, `unavailable` when capture refuses) and `shots.zip`.
**Resume:** pointing `--out` at an existing census appends to it, skips skins already in
`skins.tsv` (including failed ones) and reuses the same defaults baseline. If the app exits
mid-skin, the remaining items read `app-exited`.

- Coordinates and sizes are **top-left global points**, the same as `winhelper windows`.
- The Windows-menu items read exclude Main Window, Debug Console and Recreate Windows (Debug).
- `status` is what the click did, from the id diff:
  - `opened`: new visible rows. The largest one fills the row, and any others go in `side_effects`.
  - `open-at-baseline`: the only effect was a `gone` row, so the item was already open.
  - `skin-view`: the item replaced or changed an existing window without opening one, which is how
    a `.wmz` skin shows its own panel. A view that doesn't switch back is noted, not counted as
    residue.
  - `no-window`: no window changed. This includes a panel drawn inside the skin's own window
    without changing its frame. `2222-cPro__Bento`'s Equalizer, Playlist Editor and Library
    Browser read this way.
  - `transient`: a window flashed up at alpha 0 or vanished before the listing settled.
  - `menu-changed`: the item's name no longer matched its index.
- `residue` is `1` on an item whose second toggle didn't bring back the baseline's geometry.
- `reachable` is `WindowPlacement.isReachable` recomputed over `winhelper screens`: `1` when the
  top-left corner is inside some `visibleFrame`, with the left and top edges inclusive. A window
  parked past the bottom or right edge is placed, not stranded. `overlap_main` (pt²) is for
  information only, because the app deliberately prefers overlapping a window to hiding it.
- **The enabled flag is trustworthy.** `buildMenuBarWindowsMenu` sets `autoenablesItems = false`,
  so a disabled item (Video Player with no video, EQ and Playlist under `.wmz`) really is disabled.
  The census records it as `no-window` without clicking it.

## Test data

`scripts/testdata.sh ensure | path <name> | list | servers`. Per-row route validity is in
`reference/test-data.md`. **`music` is the default for anything timed or visual** — six real tracks, ~20 min: a 5-second
file ends mid-diagnosis and the `stop()` reads as the bug, and a sine sweep is one steady bar that
no spectrum, VU or peak cap can be judged on.

## Debugging a live defect

Read `live-ui-testing` for the epistemics — instrument first, what a green sweep cannot see — then
come back here for the mechanics. The reference implementation of the whole workflow is
`winamp-modern-skin-guide/reference/harness.md` § *Debugging a live defect*.
