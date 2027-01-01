---
name: aimp-skin-guide
description: AIMP skin family (.acs5, .acs4, .acs3 — AIMP 4 forms and AIMP 3.0's main.ini skins —, .acs4proj, AIMP 2's .acs) — the decoded containers, ACLIMG32/ASEIMG32 images, SXML/BXML documents, layout and binding rules, FastScript scripts, the test-target harness and load gate, and the backlog. Use before AIMP skin work, when an AIMP skin looks or behaves wrong, or when reading an AIMP skin.
---

# AIMP skins

Read this before AIMP skin work. The family pattern is `skin-subsystem-blueprint`; the phase order
for testing and fixing one skin is `skin-triage`; the backlog is `tasks/AIMP_TASKS.md`.
`skin-triage`'s per-family tables have no AIMP row (shared docs stay as upstream has them); for
AIMP read them as: evidence is the skin's own artwork, markup and scripts and its catalog
screenshot, so a diff is unclassified; the sweeps are `AIMPRenderDumpTests` and
`AIMPCorpusLoadTests`; the inventory dump is `AIMP_RENDER_ITEMS=1` and `AIMP_RENDER_TARGETS=1`;
controls are driven by `AIMP_RENDER_LIVE=1`, then `AIMP_RENDER_CLICK`, `AIMP_RENDER_WHEEL`,
`AIMP_RENDER_HOVER` and `AIMP_RENDER_PAGES`/`COUNTERS` per state (`reference/harness.md`). Its
measuring budget applies unchanged: § *Do not over-measure*.

- **Engine:** loader, model, scripts and renderer in `Sources/NullPlayer/AIMPSkin/`. Forms are read
  once into typed items and controls (`AIMPSkinIndex`); each frame is laid out (`AIMPSkinLayout`),
  then painted (`AIMPSkinPainter`), and its click targets are read from the layout
  (`reference/layout.md` § *How a frame is made*).
- **Window:** `Sources/NullPlayer/Windows/AIMPSkin/`; `PlayerUIMode.aimp` routes it.
  - One `AIMPSkinRuntime` per skin owns its state, its one clock (30 fps while playing and seen)
    and each window's eased gauges (`AIMPSkinGauges`). Stopped, no clock runs: a skin's timers wake
    it (`wakeForTimers`), and one that shows the system clock (`showsClock`: bound to it, or a
    template reading `%TC`) also wakes on each half second, refreshing the player's snapshot
    (`refreshPlayer`) so its time and colons move (row 128, A137).
    Skin scripts are untrusted input and never run on main: a tick, the load, a click's or pointer's handlers and a counter key are each an
    `AIMPSkinScript.Job`, run by `AIMPSkinScriptScheduler` on the AIMP queue
    (`AIMPSkinFrameScheduler.queue`, the one the frames draw on) over a copy of the state and the
    player's snapshot, both as they stand when the request goes out, and a script's `Set` of the
    volume or balance reads back at once for the rest of the batch (`readBack`; without both, K-2's
    volume pair flipped, A152), on one `AIMPSkinScript.Budget` per request (a tick; the load; one event,
    `asOneEvent`). What lands on main is an `AIMPSkinScript.Outcome` per job: its
    `AIMPSkinState.Changes` (part by part of each object's record, applied over the state as it
    stands then, so a list scrolled meanwhile stays) and its `AIMPSkinCommand`s. Main never waits
    on that queue. One request is out at a time, so each starts from what the last left; requests
    made meanwhile wait in order and go out together, a waiting tick giving way to a later one. A
    held key's handler answers whether it did anything when it lands (nothing: the press becomes a
    window drag). When a tick's outcome lands, each form's view draws its frame on the same queue
    (`AIMPSkinFrameScheduler`: one frame at a time; requests made meanwhile wait as one, the
    latest, measuring if any asked to) and shows it when ready. A frame is taken by the view's
    `Generation` (its skin, and which change of what shows), not the skin's name; the content stays
    to be measured until a measured frame of the latest change shows. The level meter runs with the
    clock; while the clock runs, a change waits for its next tick. A skin switch stops the outgoing
    runtime and closes its windows before the incoming one is installed and its load scripts run;
    the deck is then fitted to it, its top-left corner kept, and once `present` returns (its carried
    windows open) `SkinFileMainWindow.presentOnScreen` runs `WindowManager.ensureAllWindowsOnScreen`,
    for Audion and Sonique too, as after a `.wal` or `.wmz` load (a smaller skin after one wider than
    the screen opened wholly off it).
    The probe sets the frame scheduler's timing to
    `.probe(clock:)`: it draws synchronously, at its own clock; and the script scheduler's to
    `.inline`: each job runs before the call that asked for it returns. Everything a frame reaches is
    declared `Sendable`, so the compiler checks that boundary; the skin's caches keep their state
    behind an `OSAllocatedUnfairLock` (the pixel budget, whose one lock spans every picture, says
    why it cannot), and make a value outside it (`AIMPSkinCache`).
  - Each form's `AIMPSkinMainView` draws and takes the pointer; its state is in collaborators: the
    press under way (`AIMPSkinPress`: held target, drag hand-over, hold timer), the form's size and
    the user's sizing (`AIMPSkinSizing`, refitted to a page turned or an item shown by a measure
    made on the AIMP queue, the form's next frame waiting for it), and the quick search's text field
    (`AIMPSkinSearchField`).
    What it hovers and holds, and each gauge it eases, is keyed by the control's identity
    (`AIMPSkinControl.ID`, numbered by the index), never its name. The skin's other windows are
    `AIMPSkinFormWindowMaterializer`'s, on `WMPViewWindowMaterializer`'s pattern: a view per form
    made with the skin (so `hasContent` is known), a window only once the form is visible, undocked
    and drawing while the deck shows and has measured what it shows; placed once, where the user
    last left it (`AIMPSkinStore`, by the skin's installed name: its canvas from the deck's canvas, in
    skin pixels), else where the skin declares: beside the deck with `margins`, canvas on canvas
    (`Companion.canvasTopLeft`), otherwise by visible edges (`Companion.origin`); kept wholly on the
    deck's screen unless `PreventExceedScreenEdges="0"`, and beside, not over, the skin's other
    windows (`clearOf`), then
    `WindowManager.rescuedOrigin` (`AIMP_PLACE_TRACE=1` logs it); a docked form has no window. A
    form window the user cannot size is its whole canvas, as AIMP's is (`AIMPSkinSizing.shownRect`:
    Sharp GF-777's antenna folds inside a window that holds still); the deck's and sizable forms'
    show the part drawn. The
    store also keeps, per skin, whether each form other than the playlist and library was last
    shown, seeded before the load scripts run, a sizable form's size (and the size a script gave a
    fixed one), the visualization mode, what the scripts keep with `ConfigSet` (AIMP's config store,
    restored before they run: Flo 4K works the screen's width out once, under `Display_Ok`), where
    its counters were left (those away from their `PositionDefault`, as AIMP 5.40 keeps them:
    restored before the load scripts run, wrapped by the skin's `Module`; saved as the skin goes, at a
    skin switch and at quit, never as they move: Denon Classic Style's progress bar and running line;
    a bound counter, which takes its binding's value as the skin loads, and a name the skin no longer
    declares a counter are neither), the page each layout group nothing but a key or script turns
    was left on (by the page's name, those off the page the group opens on, restored and saved as
    the counters are; AIMP 5.40 restores every group's `ActivePage`, so Analogue's About, closed
    with its ✕, stays closed, #1130; a group its `ActivePage` binding or its pages' own bindings
    turn follows them, as AIMP's does, and a page the skin no longer has is dropped), and whether
    the skin has been shown: its first show
    opens the deck centred on its screen, as AIMP opens a skin, before the load scripts read where
    it is (inferred from Flo 4K's script, not yet measured against AIMP under Wine); after that
    the deck stays where it was left. When the deck grows, shrinks, widens or narrows in place,
    `WindowManager.carryWindowsDocked` moves what hangs under it and what is docked to its right. The controller presents skins
    and wires them. Popup menus are `AIMPSkinPopup`.
  - **The Mini Player** is the skin's `TrayControl` form (`AIMPFormRole.miniPlayerForm`), listed in
    `Schema.xml` with no `master` and loaded as a companion that starts hidden. It stands in the
    deck's place: the controller hides the deck while it shows (`syncDeckWithMiniPlayer`), the deck's forms going
    with it and NullPlayer's own windows hidden until the deck comes back (`hideDeck`, `restoreDeck`),
    and the materializer shows it only while the deck is hidden, each time where the deck stood, its
    visible top-left corner on the deck's (`placeMiniPlayer`; the maintainer's call, #1163: AIMP 5.40
    opens it in the screen's bottom-right corner), its place never kept. A docked one shows with the
    deck and is not in the context menu (row 163). Minimize (`acMainMinimize`, the tray toggle) shows it where the skin has one
    drawing and not docked in the deck (`showMiniPlayer`), else minimizes all; its `RestoreFromTray` key, the context menu's "Mini
    Player", or the deck shown another way hides it. Its children (`master="TrayControl"`:
    `TrayControlFlow`, `Companion.master`) show beside it while the pointer is over it or them, or
    while `PinChildren` pins them (shared by every skin). Never kept per skin (A124).
  - One `AIMPSkinAudioEngineHost` per window controller maps AIMP actions and providers to the
    player and is stopped with the mode. Its `snapshot` reads (`AIMPSkinPlayerSnapshot`), changing only the mute's end; track
    starts and finishes are counted, and background fetches begun, on the engine's events. The
    skin's library lists keep no library model: they are NullPlayer's library browser, one per skin
    (`AIMPSkinLibraryHost` over `EmbeddedLibraryBrowserSurface`), mounted over the lists' area in
    whichever view reports one (`AIMPSkinMainViewDelegate`, the window controller every view answers to), the view's `hitTest` giving it its
    clicks (`reference/layout.md` § *Playlist and library windows*).
  - A frame reads `AIMPSkinHostState`: the player's snapshot (the runtime's latest), the drawing
    window's feedback (`AIMPSkinFrameFeedback`: clock, meters, pointer, last frame's rows and
    gauges), the quick search's matches (the runtime's cache), and each form window's place
    (`places`: its canvas's corner on its screen's visible area and its size, in skin pixels, for a
    script's `Get('Left'|'Top'|'Width'|'Height')`). A script run outside a frame (a click's handler)
    reads no window's feedback, but does read the places. The runtime compares snapshots by value, the
    playlist by its build (`Playlist.generation`).
  - What a press, drag or wheel notch does is the target's (`AIMPSkinTarget`): `Kind.isDraggable`,
    `Kind.passesDragsThrough`, `Kind.movesWindow` (a display's or panel's `PopupMenu` is its
    right-click menu, a left press there moving the form: AIMP 5.40 opens one on the left button
    only on a `Button` or `Switch`; a text's lets the press through to a key under it,
    `AIMPSkinTarget.pressed`, as 21 skins label a menu key, #1379), and `AIMPSkinStep`, a counter key's or tab selector's `Expression`
    compiled once and sorted by what the wheel does with it (`ScrollDelta` is the notches, a click one). The
    view's mouse code (`AIMPSkinMainView+Mouse.swift`) dispatches on them; it reads no expression text.
  - The skin's own playlist forms, in a window or docked in the deck, and library forms docked in
    the deck (never one in a window of its own: NullPlayer's library window serves), or the deck's
    own lists (`AIMPSkinSurfaceSource.deck`: a library on a tabbed page, FUi's `Library`, shows and
    hides by turning its group, hidden to the group's next page; lists a script moved in, Soot's,
    are the deck's while they are there: `reference/layout.md` § *Playlist and library windows*), answer the app's
    through the shared surface route: the controller is a `SkinSurfaceRouter`, as Sonique's is
    (`drawsSurface` where the skin has a form of that role; the equalizer is the skin's wherever it
    has band sliders: `reference/layout.md` § *Playlist and library windows*). On a skin switch the carry
    reads the routed answer before the outgoing skin stops, sets the incoming skin's forms to it, opens
    NullPlayer's window for a surface it has none of, and
    closes NullPlayer's beside the skin's own (`dismissFallbackSurfacesTheSkinProvides`). Its other
    windows join docking, snapping, the raise order and Snap To Default through `WindowManager`'s
    AIMP branches (`materializedAuxiliaryWindows`): AIMP is a multi-window family, not a single
    canvas, so its deck is a centre-stack member as a `.wmz` player is. Every one of them docks and
    snaps by its visible edges (`WindowManager.dockingFrame(of:)`, from the view's `dockingInsets`:
    the first pixel of alpha 200 or more in from each side, `AIMPSkinFrame.visibleEdgeInsets`), as
    AIMP 5.40 does: two windows' frame lines meet, their soft-shadow margins overlapping, and a
    window snaps to a screen edge with its margin past it. Whether they are open is the
    session's; a launch's restore of the playlist or library waits for the first skin
    and its load scripts (`deferUntilSkinLoads`, `AIMPSkinRuntime.afterLoadScripts`).
- **Skins:** Skins › AIMP lists `Application Support/NullPlayer/AIMPSkins` (`AIMPSkinImporter`,
  selection key `aimpSkinName`). A `.zip` is bounded before it is written (`SkinZipLimits.aimpSkins`,
  `AM0012`). A name is one skin: installing `X.acs4` replaces `X.acs5`, of two left from before
  `.acs5` lists, and removing the name removes every file of it.

## Shared code

AIMP calls the helpers the other families share instead of keeping its own copies (review round 4:
isolation means leaving the other families' behaviour as it is, not forking their helpers). Each was
made shareable in its own change, naming the families it touches:
- `TrackArtworkLoader` (`Utilities/`, WMP's loader moved there) for the cover-art displays;
- `EQPreset.apply(to:)` (WMP's `eq.currentPreset`) for the EQ popup's presets;
- `ClosureMenuItem` (`Utilities/`, as `TrackVerb`'s menu) for the popups and context menu;
- `BlockLevelMeter` (`Visualization/`, the `.wal` family's meter moved there, #1238) for the meters'
  level: RMS over ~13 ms blocks, where a `.wal` skin reads their peak, and AIMP's level is 200 × it
  (`AIMPSkinFrameFeedback.level(rms:)`);
- `PlaylistDrop` (`Utilities/`, the classic and Modern windows') for dropped files, cue sheets read
  off the main thread;
- `INIFile` (`Utilities/`, Sonique's reader) with `repeatedSections: .continued` for `.lng` files
  (`INIFile+AIMP`);
- `SkinFileCatalogue` (Sonique's catalogue) and `SkinZipExtraction` (Audion's zip reader) under
  `AIMPSkinImporter`;
- `SkinFileMainWindow+SkinsMenu` (Sonique's and Audion's) for the Skins menu's AIMP entries.

Outside AIMP's folders the branch adds only what the family cannot run without: its
`PlayerUIMode`/`PlayerUIControllerFamily` case in the exhaustive switches, its menu entries, and
`WindowManager`'s branches gated on `controllerFamily == .aimp` (docking, raise order, Snap To
Default). The playlist and library route through the shared `SkinSurfaceRouter`, with no AIMP hook.

NullPlayer's own windows (EQ, Lyrics, the analyzers, a playlist or library the skin does not draw)
wear the skin's colours through the shared seam, as Sonique's and Audion's do: `AIMPSkinPalette`
reads the skin's list colours and the commonest colour the frame on screen shows over its playlist
(`SkinnedSurfaceStyle.dominantColor`: Glass_AIMP's blue panel behind a clear list), and the controller
posts `.hostedSurfaceStyleDidChange` when the style changes: at a skin's first frame, and at the frame
after a script repoints its theme's colour links (Soot's light and dark). A skin with no lists keeps
`AIMPSkinPalette.neutral`, AIMP's grey with its orange accent.
The style is read only from a frame drawn under the current colour links (`RenderOutput.links`, held
as `drawnFrameLinks`), or with no frame when the form draws none (`onFrameAbsent`). The controller
posts when the style or the skin it was read for (`surfaceStyleIdentity`) changes, and in AIMP mode the
Spectrum default is keyed on that identity (`WindowManager.hostedStyleSkinIdentity`), so it never pairs
a skin with the previous skin's colours.

A metal deck's windows wear that metal (`AIMPSkinPalette.metalFinish`, `App/Skinning/MetalFinish.swift`):
the Original-Metal finish nearest the face, painted by `SkinnedSurfaceChrome.drawGlossFrame`, rows in
black or white. Metal is read from the frame's pixels: grey or warm, and shaded. The deck must show no
playlist: glossy grey player skins shade the same but hold their list, and stereo components keep it in a
window of its own (163 of 797 installed skins at their natural size, 2026-12-23, most of them
components). Known misses: a few plain dark or grey skins with no playlist on the deck (VOLET, Infinite,
iEMS) read as metal, and a deck read while a playlist is docked in it reads flat until the skin is read
again. The other families' rule: `skin-subsystem-blueprint` § the style seam.

What an AIMP palette change writes, per `.hostedSurfaceStyleDidChange` consumer (audited, not gated):
- `AuxiliarySurfaceView`: relayout and repaint, AIMP is in its family list;
- `WindowManager.handleHostedSurfaceStyleDidChange`: the Spectrum window's vis_classic default, once per
  skin identity (`VisClassicProfileMatcher`), so a theme switch in one skin writes nothing new;
- `SkinEffectsSurfaceView`: `CavaSettings.setSkinDefaultColors`, in memory only; a user's chosen Cava
  scheme still wins (`hasCustomColors`), and the vis_classic profile reloads only if it differs from the last pick;
- `HostedWindowBorderLayout`: re-runs its idempotent frame pass over the hosted windows (no donor border for AIMP);
- Peppy Meter, Art, Audio Analysis, Playlist, EQ, Library browser: relayout or repaint only.

Shared behaviours AIMP does not run, on purpose:
- `prepareForTermination` stays the no-op default: `AIMPSkinStore` writes each form's place,
  visibility, size and the visual mode as they change, so nothing is left to flush on quit;
- no `setUIScaleLevelForSkin`/`endSkinUIScaleLevel`: no AIMP skin sets the UI Size;
- the video and ProjectM calls `.wal`/`.wmz` skin buttons make: AIMP has no video surface. Its library
  key is an indirect `togglePlexBrowser` call: it opens `toggleMediaLibrary`, which calls
  `togglePlexBrowser` (`WindowManager.swift`);
- the drag hooks are reached through `SkinnedWindowDrag`. Minimize All is AIMP's own hook:
  `AIMPSkinMainWindowController.windowDidDeminiaturize` calls `detachDockedWindowsAfterDeminiaturize`
  directly.

## The rule that outranks everything

**AIMP work must never change Classic, Original, `.wal`, `.wmz`, Audion or Sonique behaviour.**
Shared code gates on `controllerFamily == .aimp`. `skin-subsystem-blueprint` § *The rule that
outranks everything*.

## What kind of engine this is

- **Markup plus script, reverse-engineered.** Forms are trees of layout items and controls; behaviour
  is bindings with expressions, providers, and FastScript (Pascal) scripts.
- **Bitmap skins** (tape decks) are layout and state; **modern skins** (Soot) depend on scripts,
  `AutoHide` and cover art.
- **The oracle is real AIMP 5.40 under Wine** (`reference/harness.md` § *The oracle*: the install,
  how a skin is applied, how to rebuild it). A diff against a skin's catalog screenshot is evidence,
  not ground truth (blueprint § *A sweep diff is unclassified*); AIMP's own rendering is. A rule a doc
  comment credits to "AIMP 5.40" was measured black-box there: a test skin made from a corpus skin
  with the one control swapped in, driven with test tones and clicks (no AIMP code read or
  decompiled).

## How AIMP work is done

1. **Measure the corpus first**, when choosing or scoping work. How many skins ask for the feature,
   and whether NullPlayer answers it: `reference/function-map.md`, re-measured with
   `scripts/aimp_feature_index.sh` and `scripts/aimp_demand.sh` (`reference/harness.md` § *Corpus
   measurement*). A count in a row or a doc is a measurement with its date, not a guess. A reported
   defect is not measured this way: § *Do not over-measure*.
2. **Check AIMP 5.40 under Wine** before deciding what the skin means (`harness.md` § *The oracle*):
   a capture, a hover, a click, or the profile it saves.
3. **Log a row** in `tasks/AIMP_TASKS.md` with that evidence, then **triage and fix** it
   (`skin-triage`).
4. **Correct the skill** in the same change when the work shows a claim in it is wrong.
5. **A control with no NullPlayer function** gets the one the maintainer assigned in
   `docs/aimp/control-assignments.md`; record the decision in `scripts/aimp_function_map.py`'s
   `NOTES` and regenerate the map. Visual checks play a music test file, never a tone.

Trust no instrument unchecked: before a number from a harness piece drives a decision, check that
piece once against an independent route (the files read another way, the oracle, a grep), and record
the check in `harness.md` § *Harness checks*. The index's first run was off by 415 skins against a
grep, and an "inert" read-out turned out to be a display that draws itself.

**What the work is for.** The aim is the function map (`reference/function-map.md`): every function
the corpus's skins ask for, mapped to what NullPlayer does, checked against AIMP 5.40, then wired row
by row. The oracle, the pairing and the MCP server are tools for it, not the goal; a corpus-wide
visual survey that maps no function has drifted from it.

**The bar for how something looks or behaves is parity with the families that already do it
well, measured side by side** (cPro `.wal` for a resizable deck), never a number chosen in advance;
do not ask the maintainer for ms or Hz targets.

## Assigned controls

The controls NullPlayer had no function for do what the maintainer assigned them
(`docs/aimp/control-assignments.md`, 2026-12-11); a key's behaviour is the action's table entry or
alias in `AIMPAction`, done where `AIMPAction.performer` says (the player, or the deck's window),
and gated by `needsUserInput` when it opens a dialog, a panel or Finder, quits, or changes the
playlist or clipboard. **Four of the assignments were questioned in the pre-PR review and kept by
the maintainer; they may need to change**, and only the maintainer changes them:

- `acOptionHotkeys`, `acOptionLangs` and the `pmQuickOptions` key open NullPlayer's whole player
  menu, where AIMP opens its hotkey and language settings and a quick-options menu. Opening the
  player menu in place of a menu NullPlayer lacks is what `AIMPSkinPopup.unavailable` was made to
  avoid.
- `acMLReloadTagsForAllFiles` and `acPlaylistReloadFromPreimage` rescan the library
  (`MediaLibrary.rescanWatchFolders`) rather than reading the tags of the files again.
- `acPlayerRepeatPartAB` toggles NullPlayer's repeat, which is the whole playlist: it has no A–B
  repeat and no repeat-one. The map calls it mapped.
- Show in Finder for the selection is the action `acSendToAudioConverter` (AIMP's Send to ▸ Audio
  Converter, which NullPlayer lacks), so the action trace and the harness print that name for it.

No control waits on the maintainer: the tray toggle is Minimize All (2026-12-11, A63), or the skin's Mini Player where it has one, as the deck's Minimize is (2026-12-18, A124). A key whose `Hint` names an action and that has a `PopupMenu` opens the menu on a left click (AIMP 5.40, A63).

## Keys

AIMP's hotkeys are the application's, not the skin's: no skin script or binding names a key (A79).
Every skin window takes the same keys (`AIMPSkinMainView.performKey`, traced by `AIMP_KEY_TRACE`):
the skin playlist's (↑/↓ with a row selected, the pages, Home/End, in the view that draws it;
Return and Delete on its selection from any window, as AIMP 5.40's), then the AIMP hotkeys the
maintainer took where NullPlayer's keys leave them free (`AIMPSkinMainView.hotkey`: F1/F2, F3 and
⌘F, ⌘↓/⌘↑), then NullPlayer's main-window keys (`MainWindowKeys`), which win wherever the two
disagree (`v` stops, the plain arrows seek and step the volume; decided 2026-12-12, A81). A key's
tooltip names the key that does its action here, as AIMP's names its own hotkey ("Previous track
(F1)", A113): `AIMPAction.keys` lists them, and changes with either table.

## What lives outside the repo

The repo holds the code, the skills, the scripts and what was found. The skin corpus, the oracle and
the pairing runs are local, under `~/Library/Application Support/NullPlayer/`, and a contributor on
another machine has none of them until they rebuild them. `docs/aimp/corpus-manifest.tsv` is the
committed list of the 797 skins, and `scripts/aimp_corpus_check.sh` checks a local set against it.
Per-asset locations, counts (dated) and how to rebuild each are in `reference/harness.md` § *Local
assets*. Kept evidence (the pairs, the map inputs, the oracle's profile) is not regenerated cheaply:
a new run goes in a new folder beside the old, and nothing there is deleted recursively.

## Do not over-measure

The measuring budget in `skin-triage` § *Measuring has a budget; fixing starts early* applies to AIMP
work as it does to `.wal`. What AIMP adds:

- **Step 1's corpus measuring is for choosing and scoping work**, not for fixing a defect someone
  reported. A reported defect goes: reproduce it on the reported skin in the debug build
  (`app-control`), fix it, **look at the fix working** on that skin doing what showed the defect
  (a defect seen while something moves, a drag or a page turn, is checked with captures taken
  mid-gesture, not after it settles), then one targeted check that nothing else moved (a test that
  fails without the fix; for a change that must not alter drawing, one skin's frames diffed with
  and without it) and the suite.
- **No corpus sweep, render-dump comparison, benchmark series or oracle pass before the fix has been
  seen working**, and none whose answer would not change what you do next. The oracle is for
  deciding what the skin means when the files cannot (A4 Negative's player under 800 px took three
  AIMP captures, not a survey).
- **A sweep or oracle pass that comes back unusable is not re-run until its cause is fixed** (CLAUDE.md § *Rules*: never re-run a long operation to get around a bad first run; fix the cause first).

## Symptom → file

| Symptom | Read |
|---|---|
| A skin fails to load, or an `AM####` code | `reference/loading.md` |
| A container, image or document decodes wrong | `reference/format.md` |
| Something drawn in the wrong place or not at all | `reference/layout.md` |
| Any measurement: a probe flag, the load gate, the census, the feature index | `reference/harness.md` |
| A skin's key or read-out does nothing: does NullPlayer answer it, and how many skins ask | `reference/function-map.md` |
| Which NullPlayer function a control with none should get | `docs/aimp/control-assignments.md`: the maintainer assigns, never the agent |
| How a skin looks in AIMP 5.40 against NullPlayer, corpus-wide | `reference/harness.md` § *Pairing AIMP with NullPlayer* (797-skin run kept in `AIMPOracle/pairs/2026-12-11-corpus`) |
| An engine-wide change, or a named skin | `reference/skins/README.md` |
| What to build next | `tasks/AIMP_TASKS.md` |

## Debugging a live defect

Applies to anything that only reproduces on screen. Route to `skills/live-ui-testing` for the
method and `skills/app-control` for the mechanics; this is the AIMP half.

1. Reproduce it headless first: the window draws exactly what the probe renders
   (`AIMPSkinRenderer.frame`). A defect that shows in the probe's PNG is a renderer defect.
2. A key, timer or script that seems to do nothing: run the app with `AIMP_ACTION_TRACE=1` and read
   whether the action reached the player. An unmapped one logs
   `AIMPSkin: no NullPlayer action for '<action>'` once. A key that seems to do nothing:
   `AIMP_KEY_TRACE=1` logs which window took it and what answered (`reference/harness.md`).
3. A loop or flood only the window shows: `AIMP_RENDER_LIVE=1` (`reference/harness.md`).
4. Launch the debug build on the skin, and check a fix the same way (§ *Do not over-measure*):
   To open one of the skin's own windows without a click, set its entry in the saved
   `aimpWindowVisibility` record first (`defaults`), and put it back after. Never pass that record as
   a launch argument: it hides the saved one, and the app then saves it over every other skin's.

```bash
skills/app-control/scripts/launch.sh aimp:28_Kenwood_KX-800 --no-play
```

**Confirm it took:** `LAUNCH PASS: aimp skin '<name>'`. The launcher writes `aimpSkinName` in the
debug domain (`NullPlayer`); it quits any running `NullPlayer` first, the installed app included.
