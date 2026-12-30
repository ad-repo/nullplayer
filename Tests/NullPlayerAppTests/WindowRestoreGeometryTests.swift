import AppKit
import XCTest
@testable import NullPlayer

final class WindowRestoreGeometryTests: XCTestCase {
    func testSkinSwitchPreservesVisibleDetachedWindowFrame() {
        let floatingFrame = NSRect(x: 1420, y: 630, width: 420, height: 180)

        let preserved = WindowManager.detachedFrameForSkinSwitch(
            floatingFrame,
            isVisible: true,
            isDetached: true
        )

        XCTAssertEqual(preserved, floatingFrame)
    }

    func testSkinSwitchLetsDockedOrHiddenWindowsUseTargetLayout() {
        let frame = NSRect(x: 100, y: 300, width: 275, height: 116)

        XCTAssertNil(
            WindowManager.detachedFrameForSkinSwitch(
                frame,
                isVisible: true,
                isDetached: false
            )
        )
        XCTAssertNil(
            WindowManager.detachedFrameForSkinSwitch(
                frame,
                isVisible: false,
                isDetached: true
            )
        )
    }

    func testSkinSwitchTreatsEveryAuxiliaryAsDetachedWhileCompactWindowHidesMain() {
        XCTAssertTrue(
            WindowManager.isDetachedForSkinSwitch(
                isMainWindowVisible: false,
                isConnectedToMainWindow: false
            )
        )
        XCTAssertTrue(
            WindowManager.isDetachedForSkinSwitch(
                isMainWindowVisible: true,
                isConnectedToMainWindow: false
            )
        )
        XCTAssertFalse(
            WindowManager.isDetachedForSkinSwitch(
                isMainWindowVisible: true,
                isConnectedToMainWindow: true
            )
        )
    }

    func testGeometryRestoreRequiresExactUIModeMatch() {
        XCTAssertTrue(
            AppStateManager.shouldRestoreGeometry(savedMode: .classic, runningMode: .classic)
        )
        XCTAssertTrue(
            AppStateManager.shouldRestoreGeometry(savedMode: .modern, runningMode: .modern)
        )
        XCTAssertTrue(
            AppStateManager.shouldRestoreGeometry(savedMode: .metal, runningMode: .metal)
        )
        XCTAssertFalse(
            AppStateManager.shouldRestoreGeometry(savedMode: .classic, runningMode: .modern)
        )
        XCTAssertFalse(
            AppStateManager.shouldRestoreGeometry(savedMode: .modern, runningMode: .metal)
        )
        XCTAssertFalse(
            AppStateManager.shouldRestoreGeometry(savedMode: .metal, runningMode: .modern)
        )
    }

    func testUnknownSavedModeFallsBackToLegacyModernAndDoesNotMatchMetal() {
        let restoredMode = AppStateManager.restoredUIMode(
            rawValue: "studio",
            savedInModernMode: true
        )

        XCTAssertEqual(restoredMode, .modern)
        XCTAssertFalse(
            AppStateManager.shouldRestoreGeometry(
                savedMode: restoredMode,
                runningMode: .metal
            )
        )
    }

    func testModernRestorePreservesSideDockedEqualizerPosition() {
        let savedEQFrame = NSRect(x: 375, y: 500, width: 275, height: 116)

        let restored = WindowManager.normalizedModernCenterStackRestoredFrame(
            savedEQFrame,
            kind: .equalizer,
            mainWidth: 275,
            minimumWidth: 275,
            targetHeight: 116,
            peppyMeterFloor: 203,
            peppyMeterLegacyDoubleHeight: 232
        )

        XCTAssertEqual(restored.minX, savedEQFrame.minX, accuracy: 0.001)
        XCTAssertEqual(restored.width, 275, accuracy: 0.001)
        XCTAssertEqual(restored.maxY, savedEQFrame.maxY, accuracy: 0.001)
    }

    func testModernRestorePreservesStretchablePlaylistWidthAndPosition() {
        let savedPlaylistFrame = NSRect(x: 100, y: 384, width: 550, height: 116)

        let restored = WindowManager.normalizedModernCenterStackRestoredFrame(
            savedPlaylistFrame,
            kind: .playlist,
            mainWidth: 275,
            minimumWidth: 275,
            targetHeight: 116,
            peppyMeterFloor: 203,
            peppyMeterLegacyDoubleHeight: 232
        )

        XCTAssertEqual(restored.minX, savedPlaylistFrame.minX, accuracy: 0.001)
        XCTAssertEqual(restored.width, savedPlaylistFrame.width, accuracy: 0.001)
        XCTAssertEqual(restored.maxY, savedPlaylistFrame.maxY, accuracy: 0.001)
    }

    func testModernRestorePreservesStretchableSpectrumWidth() {
        let savedSpectrumFrame = NSRect(x: 100, y: 268, width: 550, height: 140)

        let restored = WindowManager.normalizedModernCenterStackRestoredFrame(
            savedSpectrumFrame,
            kind: .spectrum,
            mainWidth: 275,
            minimumWidth: 275,
            targetHeight: 116,
            peppyMeterFloor: 203,
            peppyMeterLegacyDoubleHeight: 232
        )

        XCTAssertEqual(restored.width, savedSpectrumFrame.width, accuracy: 0.001)
        XCTAssertEqual(restored.height, savedSpectrumFrame.height, accuracy: 0.001)
        XCTAssertEqual(restored.maxY, savedSpectrumFrame.maxY, accuracy: 0.001)
    }

    func testModernRestorePreservesStretchableNetworkMonitorHeight() {
        let savedNetworkMonitorFrame = NSRect(x: 100, y: 252, width: 275, height: 132)

        let restored = WindowManager.normalizedModernCenterStackRestoredFrame(
            savedNetworkMonitorFrame,
            kind: .networkMonitor,
            mainWidth: 275,
            minimumWidth: 275,
            targetHeight: 116,
            peppyMeterFloor: 203,
            peppyMeterLegacyDoubleHeight: 232
        )

        XCTAssertEqual(restored.height, savedNetworkMonitorFrame.height, accuracy: 0.001)
        XCTAssertEqual(restored.maxY, savedNetworkMonitorFrame.maxY, accuracy: 0.001)
    }

    func testModernRestoreClampsShortNetworkMonitorHeightToBaseline() {
        let savedNetworkMonitorFrame = NSRect(x: 100, y: 280, width: 275, height: 90)

        let restored = WindowManager.normalizedModernCenterStackRestoredFrame(
            savedNetworkMonitorFrame,
            kind: .networkMonitor,
            mainWidth: 275,
            minimumWidth: 275,
            targetHeight: 116,
            peppyMeterFloor: 203,
            peppyMeterLegacyDoubleHeight: 232
        )

        XCTAssertEqual(restored.height, 116, accuracy: 0.001)
        XCTAssertEqual(restored.maxY, savedNetworkMonitorFrame.maxY, accuracy: 0.001)
    }

    func testClassicRestorePreservesStretchableNetworkMonitorHeight() {
        let savedNetworkMonitorFrame = NSRect(x: 650, y: 420, width: 275, height: 132)

        let restored = WindowManager.normalizedClassicNetworkMonitorRestoredFrame(
            savedNetworkMonitorFrame,
            minimumHeight: 116
        )

        XCTAssertEqual(restored.height, savedNetworkMonitorFrame.height, accuracy: 0.001)
        XCTAssertEqual(restored.maxY, savedNetworkMonitorFrame.maxY, accuracy: 0.001)
    }

    func testClassicRestoreClampsShortNetworkMonitorHeightToMinimum() {
        let savedNetworkMonitorFrame = NSRect(x: 650, y: 440, width: 275, height: 90)

        let restored = WindowManager.normalizedClassicNetworkMonitorRestoredFrame(
            savedNetworkMonitorFrame,
            minimumHeight: 116
        )

        XCTAssertEqual(restored.height, 116, accuracy: 0.001)
        XCTAssertEqual(restored.maxY, savedNetworkMonitorFrame.maxY, accuracy: 0.001)
    }

    // MARK: - A restored `.wmz` PeppyMeter / Flow keeps the size the session saved (W214)

    /// The reported case, with its measured numbers. In a `.wmz` session every hosted window
    /// restores at its saved size plus the borrowed ring (+36 x +34): Cava and Flow 368x145 -> 404x179,
    /// Waveform 418x262 -> 454x296. PeppyMeter alone did not — saved 380x290, it came back 416x288,
    /// because 290 is exactly Classic's legacy double height (145x2) and the rule snapped it to
    /// Classic's 254 floor before the ring was added.
    func testWMPRestoreKeepsALegacyDoubleHeightPeppyMeter() {
        let saved = NSRect(x: 1048, y: 840, width: 380, height: 290)

        let restored = WindowManager.normalizedClassicCenterStackRestoredFrame(
            saved,
            kind: .peppyMeter,
            peppyMeterFloor: 254,
            peppyMeterLegacyDoubleHeight: 290,
            networkMonitorMinimumHeight: 145,
            preservingSavedFrame: true
        )

        XCTAssertEqual(restored, saved, "a .wmz PeppyMeter keeps the height the session left it at")
    }

    /// The floor is Classic's too, and it has no claim on a `.wmz` window either: the rule is
    /// "the size the skin's session saved", not "never shrink".
    func testWMPRestoreKeepsAPeppyMeterShorterThanTheClassicFloor() {
        let saved = NSRect(x: 1048, y: 900, width: 380, height: 180)

        let restored = WindowManager.normalizedClassicCenterStackRestoredFrame(
            saved,
            kind: .peppyMeter,
            peppyMeterFloor: 254,
            peppyMeterLegacyDoubleHeight: 290,
            networkMonitorMinimumHeight: 145,
            preservingSavedFrame: true
        )

        XCTAssertEqual(restored, saved)
    }

    /// Flow is the other window the Classic branch rewrites, and it is gated by the same flag.
    func testWMPRestoreKeepsANetworkMonitorShorterThanTheClassicMinimum() {
        let saved = NSRect(x: 680, y: 739, width: 368, height: 96)

        let restored = WindowManager.normalizedClassicCenterStackRestoredFrame(
            saved,
            kind: .networkMonitor,
            peppyMeterFloor: 254,
            peppyMeterLegacyDoubleHeight: 290,
            networkMonitorMinimumHeight: 145,
            preservingSavedFrame: true
        )

        XCTAssertEqual(restored, saved)
    }

    /// Classic and Original are unchanged: the legacy double height still snaps to the floor,
    /// top-anchored, exactly as it did before the gate.
    func testClassicRestoreStillSnapsALegacyDoublePeppyMeterToTheFloor() {
        let saved = NSRect(x: 728, y: 431, width: 380, height: 290)

        let restored = WindowManager.normalizedClassicCenterStackRestoredFrame(
            saved,
            kind: .peppyMeter,
            peppyMeterFloor: 254,
            peppyMeterLegacyDoubleHeight: 290,
            networkMonitorMinimumHeight: 145,
            preservingSavedFrame: false
        )

        XCTAssertEqual(restored.height, 254, accuracy: 0.001)
        XCTAssertEqual(restored.maxY, saved.maxY, accuracy: 0.001)
        XCTAssertEqual(restored.width, saved.width, accuracy: 0.001)
    }

    /// And Classic still floors a short one, and still leaves a deliberately tall one alone.
    func testClassicRestoreStillFloorsAndPreservesOtherPeppyMeterHeights() {
        let short = NSRect(x: 728, y: 500, width: 380, height: 180)
        let tall = NSRect(x: 728, y: 380, width: 380, height: 420)

        let floored = WindowManager.normalizedClassicCenterStackRestoredFrame(
            short,
            kind: .peppyMeter,
            peppyMeterFloor: 254,
            peppyMeterLegacyDoubleHeight: 290,
            networkMonitorMinimumHeight: 145,
            preservingSavedFrame: false
        )
        let kept = WindowManager.normalizedClassicCenterStackRestoredFrame(
            tall,
            kind: .peppyMeter,
            peppyMeterFloor: 254,
            peppyMeterLegacyDoubleHeight: 290,
            networkMonitorMinimumHeight: 145,
            preservingSavedFrame: false
        )

        XCTAssertEqual(floored.height, 254, accuracy: 0.001)
        XCTAssertEqual(floored.maxY, short.maxY, accuracy: 0.001)
        XCTAssertEqual(kept.height, 420, accuracy: 0.001)
    }

    /// Classic still floors Flow, in `.wmz` and Classic alike the other kinds pass straight through.
    func testClassicRestoreStillFloorsNetworkMonitorAndIgnoresOtherKinds() {
        let shortFlow = NSRect(x: 728, y: 721, width: 368, height: 96)
        let cava = NSRect(x: 728, y: 866, width: 368, height: 96)

        let floored = WindowManager.normalizedClassicCenterStackRestoredFrame(
            shortFlow,
            kind: .networkMonitor,
            peppyMeterFloor: 254,
            peppyMeterLegacyDoubleHeight: 290,
            networkMonitorMinimumHeight: 145,
            preservingSavedFrame: false
        )

        XCTAssertEqual(floored.height, 145, accuracy: 0.001)
        XCTAssertEqual(floored.maxY, shortFlow.maxY, accuracy: 0.001)

        for preserving in [true, false] {
            XCTAssertEqual(
                WindowManager.normalizedClassicCenterStackRestoredFrame(
                    cava,
                    kind: .cava,
                    peppyMeterFloor: 254,
                    peppyMeterLegacyDoubleHeight: 290,
                    networkMonitorMinimumHeight: 145,
                    preservingSavedFrame: preserving
                ),
                cava,
                "only PeppyMeter and NetworkMonitor are rewritten here"
            )
        }
    }

    // MARK: - A `.wal` main frame belongs to the skin that saved it

    /// The reported case, with its real numbers: Big Bento Modern's main layout is 1536×878 and
    /// winampmodern566's is 354×280. `mainWindowFrame` is one global key, so Bento's size was
    /// restored onto 566 — and 566 declares `max=16384x16384`, so the restore clamp had nothing to
    /// catch. Its top-anchored titlebar and bottom-anchored player bar ended up at opposite ends of a
    /// near-fullscreen window, which reads on screen as the skin having split into two windows.
    func testAWalFrameSavedUnderAnotherSkinKeepsTheLoadedSkinsSize() {
        let bentoFrame = NSRect(x: 97, y: 99, width: 1536, height: 878)

        let restored = AppStateManager.mainFrameForRestore(
            saved: bentoFrame,
            ownSize: NSSize(width: 354, height: 280),
            savedUnderSkin: "Big Bento Modern",
            loadedSkin: "winampmodern566",
            isWinampModern: true,
            savedCanvas: bentoFrame.size, currentScale: 1
        )

        XCTAssertEqual(restored.size, NSSize(width: 354, height: 280))
        // The position is the user's, not the skin's, so it survives — anchored at the same top-left,
        // the corner Winamp resizes a window around.
        XCTAssertEqual(restored.minX, bentoFrame.minX, accuracy: 0.001)
        XCTAssertEqual(restored.maxY, bentoFrame.maxY, accuracy: 0.001)
    }

    /// The same skin coming back is the ordinary case, and a size the user dragged must survive it.
    func testAWalFrameSavedUnderTheSameSkinRestoresVerbatim() {
        let dragged = NSRect(x: 200, y: 300, width: 900, height: 500)

        XCTAssertEqual(
            AppStateManager.mainFrameForRestore(
                saved: dragged,
                ownSize: NSSize(width: 354, height: 280),
                savedUnderSkin: "winampmodern566",
                loadedSkin: "winampmodern566",
                isWinampModern: true,
                savedCanvas: dragged.size, currentScale: 1
            ),
            dragged
        )
    }

    /// Big Bento at 150%: the frame goes back on before UI Size does, which then multiplies it. Taken
    /// verbatim, 862×592 reopened at 1940×1332. The canvas comes back whole at every UI Size: worked out
    /// from the rounded frame, a fixed 115 high came back from 90% as 116, which the skin rejects.
    func testAWalFrameRestoresTheSkinsCanvasAtTheScaleInForce() {
        func restore(_ saved: NSRect, canvas: NSSize, currentScale: CGFloat) -> NSRect {
            AppStateManager.mainFrameForRestore(
                saved: saved, ownSize: NSSize(width: 800, height: 600), savedUnderSkin: "Big Bento",
                loadedSkin: "Big Bento", isWinampModern: true, savedCanvas: canvas, currentScale: currentScale)
        }
        let open = NSRect(x: 100, y: 200, width: 1293, height: 888)
        XCTAssertEqual(restore(open, canvas: NSSize(width: 862, height: 592), currentScale: 1),
                       NSRect(x: 100, y: 496, width: 862, height: 592), "the top-left stays")
        let canvas = NSSize(width: 633, height: 115)
        for level in UIScaleLevel.levels(for: .winampModern) {
            let scale = level.scaleFactor
            let saved = NSRect(x: 0, y: 0, width: (canvas.width * scale).rounded(), height: (canvas.height * scale).rounded())
            XCTAssertEqual(restore(saved, canvas: canvas, currentScale: 1).size, canvas, level.menuTitle)
            XCTAssertEqual(restore(saved, canvas: canvas, currentScale: scale), saved, "already at \(level.menuTitle)")
        }
    }

    /// A state from before the canvas was recorded has only the frame, at the user's UI Size.
    func testAStateWithoutACanvasWorksItOutFromTheUISize() {
        var state = AppStateManager.AppState.fixture()
        state.uiScaleLevel = .p150
        let frameSize = NSSize(width: 1293, height: 249)
        XCTAssertEqual(state.winampModernCanvas(frameSize: frameSize), NSSize(width: 862, height: 166))
        state.winampModernMainCanvas = NSStringFromSize(NSSize(width: 861, height: 165))
        XCTAssertEqual(state.winampModernCanvas(frameSize: frameSize), NSSize(width: 861, height: 165))
    }

    /// A skin that failed to load last time and fails again: no name on either side is not "the same
    /// skin". Scaled as a canvas, the 275×116 error placeholder shrank at every launch at 150%.
    func testTheErrorPlaceholderKeepsItsOwnSize() {
        let placeholder = NSRect(x: 100, y: 200, width: 275, height: 116)
        XCTAssertEqual(
            AppStateManager.mainFrameForRestore(
                saved: placeholder, ownSize: placeholder.size, savedUnderSkin: nil, loadedSkin: nil,
                isWinampModern: true, savedCanvas: NSSize(width: 183, height: 77), currentScale: 1),
            placeholder
        )
    }

    /// Every state written before the skin name was recorded decodes as `nil`. That never matches a
    /// loaded skin, so an old state falls back to the skin's own size — which is how the stale Bento
    /// frame already sitting in a user's preferences gets corrected on the next launch.
    func testAStateFromBeforeTheSkinNameWasRecordedFallsBackToTheSkinsSize() {
        let restored = AppStateManager.mainFrameForRestore(
            saved: NSRect(x: 97, y: 99, width: 1536, height: 878),
            ownSize: NSSize(width: 354, height: 280),
            savedUnderSkin: nil,
            loadedSkin: "winampmodern566",
            isWinampModern: true,
            savedCanvas: NSSize(width: 1536, height: 878), currentScale: 1
        )

        XCTAssertEqual(restored.size, NSSize(width: 354, height: 280))
    }

    // MARK: - A live UI-mode switch gives the main window the incoming mode's size (B49)

    /// The reported case, with its real numbers: `.wal` (Ebonite, 197×297) → Classic left the
    /// classic player drawing its 275×116 skin scaled down inside a 197×297 window, because the
    /// rebuild stamped the *outgoing* frame onto the freshly created target-mode window.
    func testModeSwitchGivesTheMainWindowTheIncomingModesOwnSize() {
        let ebonite = NSRect(x: 420, y: 300, width: 197, height: 297)

        let switched = WindowManager.mainFrameForModeSwitch(
            outgoing: ebonite,
            ownSize: NSSize(width: 275, height: 116)
        )

        XCTAssertEqual(switched.size, NSSize(width: 275, height: 116))
    }

    /// The position is the user's, not the mode's, so it survives the switch — anchored at the same
    /// top-left, the corner `applyDoubleSize` resizes around.
    func testModeSwitchKeepsTheOutgoingWindowsTopLeft() {
        let ebonite = NSRect(x: 420, y: 300, width: 197, height: 297)

        let switched = WindowManager.mainFrameForModeSwitch(
            outgoing: ebonite,
            ownSize: NSSize(width: 275, height: 116)
        )

        XCTAssertEqual(switched.minX, ebonite.minX, accuracy: 0.001)
        XCTAssertEqual(switched.maxY, ebonite.maxY, accuracy: 0.001)
    }

    /// The rule is unconditional, so it has to hold in the growing direction too — the pair the
    /// bug report did not cover. Classic (275×116) → Ebonite must not leave the `.wal` skin's
    /// 197×297 layout inside a 275×116 box.
    func testModeSwitchAppliesInTheGrowingDirectionToo() {
        let classic = NSRect(x: 120, y: 640, width: 275, height: 116)

        let switched = WindowManager.mainFrameForModeSwitch(
            outgoing: classic,
            ownSize: NSSize(width: 197, height: 297)
        )

        XCTAssertEqual(switched.size, NSSize(width: 197, height: 297))
        XCTAssertEqual(switched.minX, classic.minX, accuracy: 0.001)
        XCTAssertEqual(switched.maxY, classic.maxY, accuracy: 0.001)
    }

    /// Modern → Classic differ in height alone (145 vs 116). A same-width pair is exactly where a
    /// width-only or "resize when it looks wrong" guard would quietly do nothing.
    func testModeSwitchCorrectsAHeightOnlyDifference() {
        let modern = NSRect(x: 300, y: 500, width: 275, height: 145)

        let switched = WindowManager.mainFrameForModeSwitch(
            outgoing: modern,
            ownSize: NSSize(width: 275, height: 116)
        )

        XCTAssertEqual(switched.height, 116, accuracy: 0.001)
        XCTAssertEqual(switched.maxY, modern.maxY, accuracy: 0.001)
    }

    /// Two modes that happen to agree on a size must come out of the switch unmoved and unresized.
    func testModeSwitchIsAnIdentityWhenBothModesShareASize() {
        let frame = NSRect(x: 250, y: 410, width: 275, height: 116)

        XCTAssertEqual(
            WindowManager.mainFrameForModeSwitch(
                outgoing: frame,
                ownSize: NSSize(width: 275, height: 116)
            ),
            frame
        )
    }

    /// The switch rule and the launch-restore rule are the same rule, so a `.wal` frame put through
    /// either path has to land in the same place. If they ever diverge, a switch and a relaunch
    /// would leave the window somewhere different.
    func testModeSwitchAgreesWithTheLaunchRestoreRule() {
        let bentoFrame = NSRect(x: 97, y: 99, width: 1536, height: 878)
        let ownSize = NSSize(width: 354, height: 280)

        XCTAssertEqual(
            WindowManager.mainFrameForModeSwitch(outgoing: bentoFrame, ownSize: ownSize),
            AppStateManager.mainFrameForRestore(
                saved: bentoFrame,
                ownSize: ownSize,
                savedUnderSkin: "Big Bento Modern",
                loadedSkin: "winampmodern566",
                isWinampModern: true,
                savedCanvas: bentoFrame.size, currentScale: 1
            )
        )
    }

    /// Classic and modern windows are the app's own, not a skin's, so the rule must not touch them —
    /// their saved size is the only size they have.
    func testANonWalModeRestoresItsSavedFrameUntouched() {
        let saved = NSRect(x: 625, y: 768, width: 344, height: 145)

        XCTAssertEqual(
            AppStateManager.mainFrameForRestore(
                saved: saved,
                ownSize: NSSize(width: 275, height: 116),
                savedUnderSkin: nil,
                loadedSkin: "winampmodern566",
                isWinampModern: false,
                savedCanvas: saved.size, currentScale: 1
            ),
            saved
        )
    }

    // MARK: - Restoring onto a screen that is not the one it was saved on

    private let screen = NSRect(x: 0, y: 0, width: 1440, height: 850)

    /// The whole session comes back as a unit. Clamping each window on its own is what would destroy
    /// the docking: two windows flush against each other, clamped independently against the same
    /// edge, come back overlapping instead of touching.
    func testAClusterSavedOffTheScreenComesBackWithDockingIntact() {
        let saved: [String: NSRect] = [
            "main": NSRect(x: 2200, y: 900, width: 275, height: 116),
            "equalizer": NSRect(x: 2200, y: 784, width: 275, height: 116),
            "playlist": NSRect(x: 2200, y: 552, width: 275, height: 232)
        ]

        let corrected = AppStateManager.correctedRestoredFrames(saved, screens: [screen])

        for (key, frame) in corrected {
            XCTAssertTrue(WindowPlacement.isReachable(frame, screens: [screen]),
                          "\(key) came back unreachable at \(NSStringFromRect(frame))")
            XCTAssertEqual(frame.size, saved[key]!.size, "restore never resizes")
        }
        XCTAssertEqual(corrected["main"]!.minY, corrected["equalizer"]!.maxY, "still docked")
        XCTAssertEqual(corrected["equalizer"]!.minY, corrected["playlist"]!.maxY, "still docked")
        XCTAssertEqual(corrected["main"]!.minX, corrected["playlist"]!.minX, "still left-aligned")
    }

    /// A window deliberately parked mostly past the bottom edge is a *placement*, not a strand. Its
    /// top-left corner is on screen, so it is left exactly where the user put it.
    func testAPartlyParkedWindowIsLeftAlone() {
        let saved: [String: NSRect] = [
            "main": NSRect(x: 100, y: 400, width: 275, height: 116),
            "playlist": NSRect(x: 100, y: -180, width: 275, height: 232)
        ]
        XCTAssertEqual(AppStateManager.correctedRestoredFrames(saved, screens: [screen]),
                       saved)
    }

    /// A window parked mostly past the *right* edge is a placement too.
    func testARightParkedWindowIsLeftAlone() {
        let saved = ["main": NSRect(x: 1300, y: 700, width: 275, height: 116)]
        XCTAssertEqual(AppStateManager.correctedRestoredFrames(saved, screens: [screen]), saved)
    }

    /// A closed window's remembered frame is not part of the open session: stranded, it is rescued
    /// on its own, and the reachable main window it was never docked to stays where it was.
    func testAClosedStrandedWindowDoesNotMoveTheOpenSession() {
        let saved: [String: NSRect] = [
            "main": NSRect(x: 1300, y: 650, width: 343.75, height: 145),
            "browser": NSRect(x: 2000, y: 400, width: 600, height: 400)
        ]
        let corrected = AppStateManager.correctedRestoredFrames(saved, screens: [screen],
                                                                closed: ["browser"])
        XCTAssertEqual(corrected["main"], saved["main"])
        XCTAssertTrue(WindowPlacement.isReachable(corrected["browser"]!, screens: [screen]))
    }

    /// A cluster taller than the display cannot be saved by one offset. It anchors to the visible
    /// top — where the title bars are — and whatever is still outside is moved on its own, accepting
    /// overlap, because overlapping windows are preferable to hidden ones.
    func testAClusterTallerThanTheScreenStillEndsUpAllReachable() {
        let saved: [String: NSRect] = [
            "main": NSRect(x: 3000, y: 800, width: 275, height: 232),
            "playlist": NSRect(x: 3000, y: 200, width: 275, height: 600),
            "equalizer": NSRect(x: 3000, y: -200, width: 275, height: 400)
        ]
        let corrected = AppStateManager.correctedRestoredFrames(saved, screens: [screen])
        for (key, frame) in corrected {
            XCTAssertTrue(WindowPlacement.isReachable(frame, screens: [screen]),
                          "\(key) is still unreachable at \(NSStringFromRect(frame))")
        }
    }
}
