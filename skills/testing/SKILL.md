---
name: testing
description: UI testing mode, accessibility identifiers, and testing workflows. Use when writing tests, adding testable UI elements, or understanding test structure and philosophy.
---

# Testing Guide

This document defines the testing philosophy, standards, and practices for NullPlayer.

## Quick Start

```bash
# Run all unit tests
swift test

# Run a specific test
swift test --filter "testTrackCreation"

# List all available tests
swift test list
```

**x86_64 tests on Apple Silicon.** `swift test --arch x86_64` cannot run here: SwiftPM's arm64
`swiftpm-xctest-helper` fails to `dlopen` the x86_64 bundle before any test runs. Build the bundle, then
run it under Rosetta with the XCTest runner (`arch -x86_64 xcrun xctest`):

```bash
swift build --build-tests --arch x86_64 --build-system native
arch -x86_64 xcrun xctest -XCTest GeissEngineSmokeTests .build/x86_64-apple-macosx/debug/NullPlayerPackageTests.xctest
arch -x86_64 xcrun xctest .build/x86_64-apple-macosx/debug/NullPlayerPackageTests.xctest   # the whole suite
```

These run under either build system: Swift 6.4's default `swiftbuild` (products in `.build/out/`)
or `--build-system native`. `NullPlayerAppTests` gets the vendored frameworks from `Package.swift`
(`-F Frameworks` and an rpath to `Frameworks/`), not from build-directory symlinks. The sweep
scripts pin native through `scripts/lib/swiftpm.sh`; see `docs/development-workflow.md` § *Build
system*.

## Core Principles

### 1. Never Modify Code to Pass Tests

Tests exist to validate code correctness. If a test fails:

- **DO**: Fix the bug in the application code
- **DO**: Report to the user if the fix is beyond scope
- **DO NOT**: Modify application code solely to make a test pass
- **DO NOT**: Add workarounds or special cases just for testing

### 2. Never Dumb Down Tests

Tests must remain rigorous and realistic:

- **DO**: Write tests that reflect real user behavior and edge cases
- **DO**: Maintain strict assertions that catch actual bugs
- **DO NOT**: Weaken assertions to make tests pass
- **DO NOT**: Remove test cases because they're "too hard" to satisfy
- **DO NOT**: Use overly generous timeouts to mask flaky behavior

### 3. Quality Over Quantity

A smaller suite of thorough tests is more valuable than extensive shallow coverage:

- **DO**: Test meaningful behavior and business logic
- **DO**: Cover edge cases, error handling, and boundary conditions
- **DO NOT**: Write tests just to increase coverage numbers
- **DO NOT**: Test trivial getters/setters
- **DO NOT**: Duplicate test logic

### 4. Target 95% Code Coverage

- Focus on critical paths: audio playback, playlist management, UI interactions
- Cover error handling and edge cases
- The remaining 5% should be genuinely untestable code

### 5. End-to-End Tests Must Be Realistic

- **DO**: Use real UI interactions (clicks, keyboard input, drag-drop)
- **DO**: Test complete user workflows from start to finish
- **DO**: Test with actual audio files and real playback
- **DO NOT**: Mock core functionality in E2E tests
- **DO NOT**: Use artificial shortcuts that bypass normal code paths

## Test Structure

```
Tests/
├── NullPlayerCoreTests/       # Unit tests for NullPlayerCore target - run with swift test
│   └── EQConfigurationTests.swift
├── NullPlayerAppTests/        # Unit tests for NullPlayer app target - run with swift test
│   ├── AudioEngineShuffleTests.swift
│   └── RadioRequestConstructionTests.swift
└── NullPlayerUITests/         # UI tests - run with xcodebuild
    ├── NullPlayerUITestCase.swift      # Base test class
    ├── Helpers/
    │   ├── AccessibilityIdentifiers.swift
    │   └── TestHelpers.swift
    └── ... (UI test files)
```

### Unit Test Coverage

| Module | Tests | Coverage |
|--------|-------|----------|
| Track model | 12 | Display title, duration, equality |
| Playlist model | 9 | CRUD, M3U export |
| EQPreset model | 7 | Presets, Codable |
| LibraryTrack model | 6 | Properties, conversion |
| Album/Artist models | 7 | Properties, duration |
| PlexModels | 22 | All Plex data types |
| Casting models | 13 | CastDevice, CastMetadata, errors |
| Skin/SkinElements | 45 | Sprites, dimensions, fonts |
| PlayerAction/Region | 20 | Actions, clickable regions |
| BMPParser | 4 | Parsing, validation |
| NSColor extension | 9 | Hex conversion |
| Audio models | 6 | AudioOutputDevice |
| Other | 17 | Various utility tests |

## Window geometry: measure it, never reason about it

**A claim about where a window ends up is only ever worth what the measurement behind it is worth.**
Placement, docking, stacking and overlap have no useful armchair form: they depend on frames that move
during launch, sizes that settle a layout pass later, and an ordering between skin load, state
restoration and window reveal that is nowhere near obvious in the source. Reading the code and
reasoning it through produces answers that are plausible, specific, and wrong.

This is not hypothetical. B56 (`.wal` windows opening on top of each other) took four confident
statically-reasoned fixes — each shipped, each wrong, two of them regressions — before anyone launched
the app. The first measurement identified the real cause in one run.

### The loop

```bash
# add --restore when the defect is in *restored* placement; the default launch skips restoration
WINAMP_MODERN_PLACE_TRACE=1 skills/app-control/scripts/launch.sh /abs/Skin.wal --no-play --log /tmp/run.log
sleep 12                       # let the layout pass settle
PID=$(pgrep -x NullPlayer); WH=skills/app-control/scripts/winhelper

# Drive the UI: menu items by name, addressing the debug build by pid — never by app
# name, which launches the *installed* copy instead.
osascript -e "tell application \"System Events\" to tell (first process whose unix id is $PID) \
  to click menu item \"Equalizer\" of menu 1 of menu bar item \"Windows\" of menu bar 1"

# Read the finished layout back, rather than judging it by eye or by screenshot.
"$WH" windows --pid "$PID"            # id layer x y w h alpha title, one window per line
```

`winhelper windows` lists on-screen windows only, one row each, with a **top-left** origin, unlike
AppKit's. Convert once, then check every pair for intersection arithmetically. "It looks fine" is
not a result; a table of frames is. For "did this click change the layout", `winhelper clickdiff
<x> <y> --pid "$PID"` prints the table before and after and names what moved; `winhelper raise`,
`park` and `capture` replace hand-written `AXRaise`/`set position`/`screencapture` snippets and
check what those leave to the reader (`skills/app-control` § *Route C*).

### What to instrument

Trace the *decision* and the *outcome* separately, behind an env var, and make the pair distinguish
causes that look identical from outside — the value a placement chose, and the frame the window
actually has once it is on screen. A good origin followed by a bad frame means something moved it
afterwards, which is a different bug from choosing badly. `WINAMP_MODERN_PLACE_TRACE` is the worked
example (see `winamp-modern-skin-guide/reference/harness.md`); document any new probe in its owning
skill in the same change.

### Unit-test the pure part

Whatever geometry can be lifted out of AppKit should be, and then tested as a property rather than by
example: *no two slots may overlap, whatever the inputs*. `WinampModernWindowTilingTests` is the model,
and it caught a real overlap bug in the tiler that the manual pass had missed.

## Profiling: measure the build the user runs

The geometry rule above has a performance counterpart, and it fails the same way — plausibly.

**Fix what is algorithmic from any profile; measure release before going further.** A table rebuilt
per call, a `CharacterSet` constructed per character, a CoreText pass re-answering a constant — the
optimizer fixes none of those, so a debug profile is enough to justify the work. Ordinary code
executed often is the opposite case: that is where debug-vs-release decides whether there is a
problem at all. Once the named defects are gone and what is left is drawing and interpretation doing
genuine work, **stop and profile release**, because the remaining "problem" may not exist there.

Worked example (2026-09-01, `winamp-modern-skin-guide/reference/performance.md`): a "cPro skins feel
slow" report was chased through five rounds on a debug build. The first four found real defects. The
fifth chased an artifact — the release build of the same tree ran at **60.7%** main-thread busy
against debug's **96.2%**, and the measurement that said so cost ten minutes and was run last.

### The metric that works across builds

Not a frame counter, and not a `#if DEBUG` probe. **Busy fraction** from `sample`: leaf frames
sitting in `mach_msg2_trap` / `semaphore_wait` / `__psynch_cvwait` / `kevent` are idle, everything
else is busy. It answers "is this thread the constraint?" in one number, in either configuration.

```sh
sample $(pgrep -f 'arm64-apple-macosx/release/NullPlayer') 10 -file /tmp/np.txt
```

### Five ways a profile lies

- **A `#if DEBUG` instrument reports nothing in release, and nothing looks like success.**
  `WINAMP_MODERN_VIS_STALL` cannot fire in a release build, so a release run shows zero dropped
  frames whether or not any occurred. Read a silent instrument as *not running* until proven
  otherwise: prove the probe fires at all before believing a run that found nothing.
- **Summing a recursive symbol multiplies it.** `sample` prints one frame per level, so aggregating
  by "every frame carrying this name" counts a tree walk once per depth: `append` read as **73%** of
  the main thread against a true **12.2%**. Inclusive share counts only the **outermost** occurrence
  on each stack.
- **Substring matching catches a symbol's own closures.** `refreshWaveformDemand` also appears as
  `closure #4 in …` and `partial apply for closure #4 in …` on the same stack — three frames, one
  call. Match whole symbol names.
- **The app was not in the state you believe, and the profile still looks fine.** A 10-second sample
  of NullPlayer showing a comfortable 10.3% busy was taken while playback had silently stopped —
  a valid-looking number for a question nobody asked. The same window, actually playing, measured
  23.7%. Worse, a window that is **occluded does not repaint at all** (B51), so a sample taken while
  the app sits behind a terminal reports the draw path as free. Before trusting a sample, prove the
  state: screenshot the window by its **window id** (`screencapture -o -x -l <id>`, never `-R <rect>`,
  which photographs whatever is frontmost at those coordinates), confirm a clock or meter is
  *advancing* between two shots, and confirm the app is frontmost.
- **A repaint benchmark is not a frame rate.** `WINAMP_MODERN_RENDER_TIME` redraws the entire scene
  each iteration; the app repaints only what was invalidated. Big Bento Modern measures 30 ms/frame
  in the harness and leaves the main thread 23.7% busy in the app — the first is the cost of a
  resize, the second is what a user feels. Sample the app before optimizing against the harness. See
  `winamp-modern-skin-guide/reference/performance.md` → *Big Bento Modern's 30 ms frame is a repaint*.

### Compare identical state, or do not compare

A profile taken while idle and one taken while playing are not a before and after, however tempting
the arrangement. The same session produced `evaluateLayerFXMesh 63.1% → 28.3%` from two runs in
different playback states, which is not a result. Capture the *same* state — same skin, same windows
open, same audio playing — or report the two runs separately and say why.

Finally: a share going **up** after a fix usually means the total went down, not that something
regressed. Check the absolute sample counts and the busy fraction before reading a rising percentage
as a problem.

## UI Tests

Location: `Tests/NullPlayerUITests/`

UI tests use Apple's XCUITest framework. Tests are consolidated to minimize app launches (the main bottleneck) - each test class has only 2-3 test methods covering multiple related features.

**Test Classes:**

| Class | Tests | Coverage |
|-------|-------|----------|
| `MainWindowTests` | 2 | Transport controls, sliders, toggles, keyboard shortcuts, drag, context menu |
| `PlaylistTests` | 2 | Window, buttons, keyboard shortcuts, scrolling, drag, context menu |
| `EqualizerTests` | 2 | On/off toggle, presets, sliders, drag, context menu |
| `PlexBrowserTests` | 2 | Tabs, content, scrolling, drag, resize, context menu |
| `VisualizationTests` | 2 | Preset navigation, fullscreen, hard cuts, drag, resize, context menu |
| `IntegrationTests` | 3 | Multi-window workflows, docking, keyboard shortcuts, toggle persistence |

**Example Test:**

```swift
func testPlayPauseToggle() {
    let playButton = app.buttons["mainWindow.playButton"]
    playButton.tap()
    XCTAssertTrue(app.buttons["mainWindow.pauseButton"].waitForExistence(timeout: 2))
}
```

**Accessibility Identifiers:**

UI tests locate elements using accessibility identifiers defined in:
- `Tests/NullPlayerUITests/Helpers/AccessibilityIdentifiers.swift`

And set in source views:
- `Sources/NullPlayer/Windows/MainWindow/MainWindowView.swift`
- `Sources/NullPlayer/Windows/Playlist/PlaylistView.swift`
- `Sources/NullPlayer/Windows/Equalizer/EQView.swift`
- `Sources/NullPlayer/Windows/ClassicLibraryBrowser/ClassicLibraryBrowserView.swift`
- `Sources/NullPlayer/Windows/ProjectM/ProjectMView.swift`

**Custom Drawn UI:**

Since NullPlayer uses Winamp skins with custom drawing, accessibility elements are exposed via `accessibilityChildren()` override rather than standard AppKit controls.

## UI Testing Mode

When running UI tests, the app launches with `--ui-testing` argument which:
- Skips Plex server auto-connection
- Skips intro sound playback
- Uses default skin for consistent test results
- Disables network-dependent features

This is handled in `AppDelegate.swift`:

```swift
if CommandLine.arguments.contains("--ui-testing") {
    setupUITestingMode()
    return
}
```

### Launching into a given skin or state — see `app-control`

`skills/app-control/scripts/launch.sh <skin>` launches the debug build on any skin family, playing,
and prints a verified `LAUNCH PASS`/`LAUNCH FAIL`. Use it instead of `NULLPLAYER_SKIN` or
`defaults write` — every one of those fails silently. Details: **`app-control` § Route B**.

## Running Tests

### Local Development

```bash
# Run all tests
xcodebuild test -scheme NullPlayer -destination 'platform=macOS'

# Run unit tests only (core and app targets)
xcodebuild test -scheme NullPlayer -destination 'platform=macOS' -only-testing:NullPlayerCoreTests
xcodebuild test -scheme NullPlayer -destination 'platform=macOS' -only-testing:NullPlayerAppTests

# Run UI tests only
xcodebuild test -scheme NullPlayer -destination 'platform=macOS' -only-testing:NullPlayerUITests

# Run with coverage
xcodebuild test -scheme NullPlayer -enableCodeCoverage YES

# View coverage report
xcrun xccov view --report ~/Library/Developer/Xcode/DerivedData/nullplayer-*/Logs/Test/*.xcresult
```

## Local Library Regression Checklist

See `skills/local-library/SKILL.md` — Testing section.

## Video and Casting Regression Checklist

For video playback changes, run `swift test --filter CastingTests` and verify all of the following:

- A persisted `preferredVideoCastDeviceID` with no active video session still opens the local player window.
- An already-active video cast routes the next video to that session's device.
- Local files, HTTP streams, Plex, Jellyfin, Emby, and mixed playlists follow the same routing rule.
- Explicit cast-menu selection still starts casting and updates the global cast controls.
- Stopping a cast remains possible when no local video player window exists.
- Restarting the app with a remembered cast device does not silently resume casting.

The routing assertion belongs in `Tests/NullPlayerAppTests/CastingTests.swift`; manual QA should
exercise at least one local file and one streaming/server-backed video on a clean 0.29 build.

## Writing Good Tests

### Test Structure

Follow the Arrange-Act-Assert pattern:

```swift
func testSeekUpdatesPosition() {
    // Arrange
    loadTestTrack()
    app.buttons["mainWindow.playButton"].tap()
    
    // Act
    let seekSlider = app.sliders["mainWindow.seekSlider"]
    seekSlider.adjust(toNormalizedSliderPosition: 0.5)
    
    // Assert
    let timeLabel = app.staticTexts["mainWindow.currentTime"]
    XCTAssertTrue(timeLabel.label.contains("1:30"))  // Half of 3:00 track
}
```

### Naming Conventions

Test names should describe the scenario and expected outcome:

```swift
// Good
func testPlaylistRemoveTrack_updatesCount()
func testSeekBeyondDuration_clampsToEnd()
func testPlexConnection_withInvalidToken_showsError()

// Bad
func testRemove()
func testSeek()
func test1()
```

### Assertions

Use specific assertions with clear failure messages:

```swift
// Good
XCTAssertEqual(playlist.tracks.count, 5, "Playlist should have 5 tracks after adding")
XCTAssertTrue(playButton.isEnabled, "Play button should be enabled when tracks are loaded")

// Bad
XCTAssert(playlist.tracks.count == 5)
XCTAssertTrue(playButton.isEnabled)
```

### Handling Async Operations

Use explicit waits, not arbitrary delays:

```swift
// Good
let playingIndicator = app.images["mainWindow.playingIndicator"]
XCTAssertTrue(playingIndicator.waitForExistence(timeout: 5))

// Bad
sleep(5)
XCTAssertTrue(playingIndicator.exists)
```

### Dynamic AppKit Menus

Test dynamic `NSMenu` builders through the real builder whenever the behavior depends on mode. Save
and restore `WindowManager.shared.uiMode` with `defer`, then assert the resulting flat item titles,
relative placement, separators, submenu ownership, represented object, action, and check state. If a
menu section normally depends on a loaded skin or live controller, keep the production section
appender internal and feed it synthetic rows; this tests the real `NSMenuItem` construction without
loading an archive or inventing a test-only runtime path. Always cover the empty input so a missing
section cannot leave a stray separator.

## Test Data and Fixtures

Test audio files are located in `Tests/Fixtures/`:
- `test-short.mp3` - 5 second silence for quick tests
- `test-3min.mp3` - 3 minute track for seek tests
- `test-metadata.mp3` - File with full ID3 tags

### Golden images (`.wmz` window outline)

`Tests/NullPlayerAppTests/Goldens/WMPOutline/` holds a **hard and a feathered** golden for each of
four synthetic keyed windows (`shallow-flank`, `round-body`, `diagonal`, `small-artwork`) at 1x and
2x, rendered through the real loader, scene builder and `WMPRenderer` by
`WMPOutlineGoldenImageTests` — the hard one pins the key and the 2x resample, the feathered one pins
`WMPOutlineFeather`. Beside them, `<scene>-compare@<n>x.png` is the hard | feathered sheet over a dark
and a light ground: read it, not the goldens, to judge a change. A failure writes
`<golden>.actual.png` and `<golden>.compare.png` (golden | actual | diff in red) to
`WMP_OUTLINE_GOLDEN_DUMP` or the temporary directory. An improvement fails exactly like a regression.

```sh
WMP_OUTLINE_GOLDEN_UPDATE=1 swift test --filter WMPOutlineGoldenImageTests
```

### Golden images (Winamp Modern `.wal` renderer)

`Tests/NullPlayerAppTests/Goldens/WinampModern/` holds five committed PNGs that
`WinampModernGoldenImageTests` renders synthetic skins against — the CI cover for group clipping,
`<Wasabi:Frame>` slicing, animated-layer framing, bitmap-font text placement and per-object `alpha`.
The fixtures are generated in code (no third-party artwork is committed), the comparison is the whole
canvas, and a failure writes `<scene>.actual.png` / `<scene>.diff.png` to `WINAMP_MODERN_GOLDEN_DUMP`
or the temporary directory.

```sh
WINAMP_MODERN_GOLDEN_UPDATE=1 swift test --filter WinampModernGoldenImageTests
```

Regenerate **only** for an intended rendering change, and read the diff before committing it. A new
scene is only worth adding once you have watched it fail with the behaviour it guards deliberately
broken — see `skills/winamp-modern-skin-guide/reference/harness.md` §*The golden images*.

## Reporting Test Issues

When a test fails and cannot be fixed:

1. **Document the issue**: Add a comment explaining what's broken
2. **Skip with reason**: Use `XCTSkip("Reason")` with clear explanation
3. **Create an issue**: Link to a GitHub issue tracking the bug
4. **Inform the user**: If discovered during development, report the limitation

```swift
func testFeatureThatIsBroken() throws {
    throw XCTSkip("Skipped: Issue #123 - Audio seeking fails near track end")
}
```

## Coverage Requirements

| Category | Target | Current | Notes |
|----------|--------|---------|-------|
| Models | 95%+ | ~80% | Core data structures |
| Utilities | 90%+ | ~60% | Parsers, helpers |
| Skin elements | 80%+ | ~70% | Sprite coordinates, layouts |
| Audio Engine | 90%+ | N/A | Requires hardware/runtime |
| UI Views | 85%+ | N/A | Requires running app |
| Plex Integration | 80%+ | N/A | Network-dependent code |

### Coverage Notes

**Testable with unit tests:**
- Models (Track, Playlist, EQPreset, PlexModels, etc.)
- Pure utility functions (BMPParser, color conversion)
- Static data structures (SkinElements, regions)
- Data transformations

**Requires integration/UI tests:**
- Audio playback (AudioEngine, StreamingAudioPlayer)
- UI rendering (NSView subclasses, window controllers)
- Network operations (PlexServerClient, PlexAuthClient)
- System integration (AudioOutputManager, CoreAudio)
