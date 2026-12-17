You are doing an in-depth readiness analysis of the AIMP skin family on branch `feature/aimp-skins` (in the NullPlayer repo). The question to answer: **what has to be brought in line with the other skin families (`.wal` Winamp Modern, `.wmz` WMP, and where relevant Classic, Audion and Sonique) before this branch can merge to `main`?** This is analysis only. Change no production code, and give the user the report before logging anything.

## Ground rules (read these first)

- **Repo rules:** read `CLAUDE.md` in full. Three rules matter most here:
  - Family isolation: a fix for one family must not change another, and shared `App/` code is gated on `controllerFamily`.
  - Clean-room: never open Winamp, Wasabi, WMP or AIMP source code, nor anything decompiled.
  - Never diff against local `main`.
- **Diff:** run `git fetch origin`, then `git diff origin/main...origin/feature/aimp-skins`. Confirm the file list before trusting it. PR #849 (the playlist-scroll fix, base `feature/aimp-skins`, not merged) is not part of the branch yet; treat it as pending.
- **Skills to read before judging anything:**
  - `skills/skin-subsystem-blueprint` (the contract every family meets: shared seams, isolation, harness, docs layout). This is your checklist.
  - `skills/aimp-skin-guide` (and its `reference/`).
  - `skills/winamp-modern-skin-guide` (especially `reference/harness.md`) and `skills/wmp-skin-guide`: how the mature families did it.
  - `skills/thermo-nuclear-code-quality-review`: the lens for code quality.
  - `skills/live-ui-testing` and `skills/app-control`: driving the app.
  - `skills/app-state`, `skills/ui-guide`, `skills/window-census`, `skills/skin-screenshots`: the cross-family features a family must plug into.

## What has already been found (start here; don't re-derive it)

These came from live work on two skins. Each one points to a **structural** gap, not a one-off bug. Your job is to find out how far each pattern reaches across the AIMP engine, and what else shares its root cause.

1. **Surface routing has no single classification** (issue #851, skin *Crysis 2 Nanosuite v.2.0*, AIMP 3.0 format).
   - `AIMPSkinMainWindowController.ownForms(_:)` counts only companion forms. So a playlist the deck draws itself isn't "skin-drawn", and the PL key opens NullPlayer's playlist as a second copy.
   - `deckDrawsPlaylist` answers the same question correctly, but only `carry(_:)` uses it, on skin switch.
   - `ownForms(.equalizer)` is always `[]`, so a skin's equalizer is never counted.
   - AIMP 3.0 `EqFrame.xml` is read only through an `EqualizerFrame` dock site, so a floating EQ layout is dropped and NullPlayer's fallback EQ opens.
   - The model to compare against:
     - `.wal`: `WinampModernSurfaceTarget` (`Windows/WinampModern/WinampModernSurfaceCoordinator.swift`), with the cases embedded, declared container, synthesized container and classic fallback with a reason.
     - `.wmz`: `WMPSkinSurfaces.provides` and `view(_:provides:)`.
     - Shared: `WindowManager.dismissFallbackSurfacesTheSkinProvides`.
2. **Window resizability is decided by role, not by the skin** (issue #850, skin *Gilly Matt&Glossy*).
   - `AIMPSkinMarkup+Index.swift` `sizing(main:companions:schema:)` skips every `.other` companion, so the skin's VIS window (which declares `SizeMaximal=600,500`) can't resize.
   - Sizable forms are capped at 4× their natural size (`AIMPSkinSizing.clamped` / `dragged`), not at the skin's maximum.
   - Compare: `.wal` `WasabiRenderer.layoutIsUserResizable` / `userResizeLimits`, and `.wmz` `WMPScene.isResizable` / `resizeLimits`. Both are per window, declaration-driven, and fixed by default.
3. **State-driven picture frames are missing in the AIMP 3.0 path** (issue #851).
   - The deck's `MainDock` has a "docked" frame 1. NullPlayer always paints frame 0, which leaves a seam under the deck.
   - Frame selection exists only for AIMP 4 `LayoutTexture` items with a `State` binding (X-Metal's `MainDock`, `Sources/NullPlayer/AIMPSkin/AIMPSkinPainter.swift:50`), and AIMP 3.0 items carry no bindings.
   - Ask what else in the AIMP 3.0 path depends on dock or visibility state it can't express.
4. **Main-thread cost and over-invalidation** (issue #848, fixed by PR #849).
   - Every playlist scroll step re-measured the window. A measured frame runs `AIMPSkinMainView.updateGlass()`, which calls `AIMPSkinGlassView.mask(for:)`: a full-frame per-pixel scan **on the main thread**. Main thread ran at 95% → 7% after the fix.
   - The scan itself is still on main, and still runs on every resize, measured frame and outline change.
   - Audit what else invalidates more than it needs to, and what other per-pixel or measuring work runs on main.
   - Compare where `.wal` and `.wmz` do outline, shadow and mask work, and on which thread.
   - Measure in a release build before calling anything slow; debug builds inflate this work several-fold.
5. **Test hygiene.** `AIMPSkinDrawsWaveformTests.testDEFIXHiEnd` wraps a corpus load in `XCTAssertTrue(try AIMPCorpusSkin.load(…))`. `AIMPCorpusSkin.load` throws `XCTSkip` when the skin isn't installed, but thrown inside the assertion's expression it is recorded as a failure: the test failed in a full `swift test` run with `DEFIX Hi-End.acs4` absent. Check every corpus-dependent AIMP test for this.

## Axes to analyse

For each axis, compare AIMP with the mature families, and give file:line on both sides.

- **Surface routing and fallback windows:** playlist, library, equalizer, video and visualization; menus (`App/ContextMenuBuilder.swift`, `App/AppDelegate.swift`); skin switch; the launch hold.
- **Window model:** sizing, limits and opening size; docking and snapping (`dockingInsets`, docked groups); companion windows; shadows and outlines; multi-monitor; non-retina (`skills/non-retina-fixes`).
- **State and persistence:** what is saved and restored per skin and per window (`skills/app-state`), and whether it follows the same seams as `.wal` and `.wmz`.
- **Threading and performance:**
  - the render queue (`AIMPSkinWorker`, `AIMPSkinFrameScheduler`) against main;
  - what blocks main;
  - how the family behaves beside the spectrum analyzer and other main-thread visualizers.
- **Isolation:** every change on the branch outside `AIMPSkin/` and `Windows/AIMPSkin/`. Is it gated on `controllerFamily`? Could it change another family? List each one.
- **Harness parity with the blueprint:**
  - census (`scripts/aimp_skin_census.sh`), the corpus load gate (`AIMPCorpusLoadTests`), render and interaction sweeps;
  - `window-census` and `skin-screenshots` support;
  - `app-control` launch support;
  - a *Debugging a live defect* section in the skill.
  - Identify what `.wal` and `.wmz` have that AIMP lacks.
- **Docs and backlog layout:** does `skills/aimp-skin-guide` follow the blueprint's layout? Does `tasks/AIMP_TASKS.md` follow the backlog conventions the other families use?
- **Code quality:**
  - files over ~1,000 lines;
  - duplicated logic between the AIMP 2, AIMP 3.0 and AIMP 4/5 readers that should be one path (for example, emitting the same bindings rather than adding branches downstream);
  - special cases scattered through shared paths.
- **Release gating:** is the family debug-only today? What exactly would shipping it in release builds turn on?

## How to work

- **Evidence over inference.** A claim about behaviour needs the code path *and*, where it shows on screen, the running app.
  - Launch with `skills/app-control/scripts/launch.sh aimp:"<skin name>"`. Launching kills the running debug instance, and only one build can run at a time.
  - Installed skins are in `~/Library/Application Support/NullPlayer/AIMPSkins/`. The local corpus is small (Gilly Matt&Glossy and Crysis 2 Nanosuite v.2.0 are the only examples of their kinds). Wherever a rule needs breadth, say what to census in the AIMP catalog rather than guessing.
- **The oracle** for an AIMP behaviour is real AIMP 5.40 under Wine, measured black-box. Mark every proposed rule as either *measured* or *needs oracle check*.
- **`winhelper` refuses clicks** on a covered window. Run `winhelper raise <pid>` first; a floating Screenshot window can sit on top. For scrolling tests, load a long playlist (`NULLPLAYER_PLAY`), not the default six tracks.
- **Throwaway probe tests** go in `Tests/NullPlayerAppTests/` as a uniquely named throwaway test file. Check that the name is free first, and delete the file when you're done.
- **Don't duplicate** #848, #850 or #851. Reference them, and extend them if you find more of the same root cause.

## Deliverable

A report for the user, ordered by what blocks merging to `main`:

1. **Blockers:** must change before `main`.
2. **Should fix before release.**
3. **Can follow later.**

For each item give:
- what AIMP does now (file:line, and evidence);
- what the mature families do (file:line);
- the gap and its root cause;
- the smallest structural change at the seam that owns it;
- whether it needs a rule developed against the corpus or the oracle, and how;
- which families any shared change would touch (each one needs the user's explicit permission).

End with a short list of proposed `tasks/AIMP_TASKS.md` rows, in that file's header format. Add them only after the user approves.
