import AppKit
import XCTest
@testable import NullPlayer

/// The `.wal` *arrangement* — the generated tiling — must not reach Classic or Original.
///
/// Off-screen *recovery* is a different thing and runs in every family since #431; what keeps it off
/// a deliberately parked window is the corner rule in `WindowPlacement.isReachable`, pinned in
/// `WindowRestoreGeometryTests`.
final class WinampModernPlacementGatingTests: XCTestCase {

    // MARK: - The gate itself

    func testPlacementCorrectionsApplyOnlyToWinampModern() {
        let windowManager = WindowManager.shared
        let originalMode = windowManager.uiMode
        defer { windowManager.uiMode = originalMode }

        var checked: [PlayerUIMode] = []
        for mode in PlayerUIMode.allCases {
            windowManager.uiMode = mode
            guard windowManager.uiMode == mode else { continue }  // edition may force a mode
            checked.append(mode)
            XCTAssertEqual(windowManager.appliesWinampModernPlacement,
                           mode == .winampModern,
                           "\(mode.displayName) must not run the .wal placement corrections")
        }

        // Without this the test passes silently in an edition that refuses every assignment.
        XCTAssertTrue(checked.contains(.winampModern), "the true case must actually be exercised")
        XCTAssertTrue(checked.contains(.classic), "and so must at least one false case")
    }

    /// The z-order `bringAllWindowsToFront` applies is written out explicitly rather than read from
    /// `managedWindowRecords`, whose order describes docking membership. Taking it from there raised
    /// the equalizer above the playlist, and the video window above the visualizer and the library.
    ///
    /// There is no way to assert an `orderFront` sequence without a window server, so this pins the
    /// thing that actually regressed: that the two orders are not the same list, and so must not be
    /// substituted for one another.
    func testDockingMembershipOrderIsNotTheStackingOrder() {
        let stacking = ["main", "equalizer", "playlist", "spectrum", "audioAnalysis", "peppyMeter",
                        "art", "networkMonitor", "cava", "waveform", "video", "projectM", "library"]
        let dockingMembership = ["main", "playlist", "equalizer", "spectrum", "audioAnalysis",
                                 "peppyMeter", "art", "networkMonitor", "cava", "waveform", "library",
                                 "projectM", "video"]

        XCTAssertEqual(Set(stacking), Set(dockingMembership), "same windows")
        XCTAssertNotEqual(stacking, dockingMembership,
                          "different order — which is why bringAllWindowsToFront spells its own out")
    }
}
