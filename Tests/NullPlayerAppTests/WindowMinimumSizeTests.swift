import XCTest
@testable import NullPlayer

/// Every NullPlayer window beside or under the player keeps a minimum that follows UI Size, and Visualizations
/// follows UI Size as the Library does (`LibraryUISizeTests`). Driven through the real windows.
@MainActor
final class WindowMinimumSizeTests: XCTestCase {
    private var manager: WindowManager { WindowManager.shared }

    private func openPlayer(_ mode: PlayerUIMode) {
        manager.uiScaleLevel = .p100  // in the mode it was changed in, whose sizes it resets
        manager.teardownModeDependentWindows()
        let originalMode = manager.uiMode
        manager.uiMode = mode
        manager.showMainWindow()
        addTeardownBlock { @MainActor [manager] in
            manager.uiScaleLevel = .p100
            manager.teardownModeDependentWindows()
            manager.uiMode = originalMode
        }
    }

    private func openVisualizations(_ mode: PlayerUIMode) throws -> NSWindow {
        openPlayer(mode)
        manager.showProjectM()
        return try visualizations()
    }

    private func visualizations() throws -> NSWindow {
        try XCTUnwrap(NSApp.windows.first {
            $0.isVisible && ["ProjectMWindow", "ModernProjectMWindow"].contains($0.accessibilityIdentifier())
        })
    }

    /// The minimum of each window the app keeps one for (the Library, Visualizations, every center-stack
    /// window), as the windows hold it.
    private func minimums() -> [String: NSSize] {
        let windows = manager.hostedBorderWindows.compactMap(\.window)
            + WindowManager.CenterStackFeature.allCases.compactMap { manager.centerStackFeatureWindow($0).controller?.window }
        return Dictionary(windows.map { ($0.accessibilityIdentifier(), $0.minSize) }, uniquingKeysWith: { first, _ in first })
    }

    /// Read as the change leaves it, and again after a layout change: the border layout used to put back the
    /// minimum each window was first seen with.
    func testEveryHostedWindowKeepsAScaledMinimumAfterALayoutChange() throws {
        for mode in [PlayerUIMode.classic, .modern, .sonique, .wmp] {  // Audion and AIMP size them as Sonique does
            openPlayer(mode)
            manager.showProjectM()
            manager.showPlexBrowser()
            for feature in WindowManager.CenterStackFeature.allCases { manager.centerStackFeatureWindow(feature).show(nil) }
            manager.postLayoutChangeNotification()
            let before = minimums()
            XCTAssertEqual(before.count, 2 + WindowManager.CenterStackFeature.allCases.count, mode.displayName)
            manager.uiScaleLevel = .p200
            for step in ["the change", "a layout change"] {
                if step == "a layout change" { manager.postLayoutChangeNotification() }
                for (id, size) in minimums() {
                    let base = try XCTUnwrap(before[id])
                    XCTAssertEqual(size.width, base.width * 2, accuracy: 1.5, "\(id) after \(step), \(mode.displayName)")
                    XCTAssertEqual(size.height, base.height * 2, accuracy: 1.5, "\(id) after \(step), \(mode.displayName)")
                }
            }
            manager.uiScaleLevel = .p100
            XCTAssertEqual(minimums(), before, mode.displayName)
        }
    }

    func testVisualizationsRoundTripGivesBackTheSize() throws {
        for mode in [PlayerUIMode.classic, .modern, .sonique] {
            let window = try openVisualizations(mode)
            let size = NSSize(width: 460, height: 500)
            window.setFrame(NSRect(x: window.frame.minX, y: window.frame.maxY - size.height, width: size.width, height: size.height),
                            display: false)
            for level in [UIScaleLevel.p200, .p50, .p100] { manager.uiScaleLevel = level }
            XCTAssertEqual(window.frame.size, size, mode.displayName)
        }
    }

    func testVisualizationsClosedDuringTheChangeReopenAtTheNewSizeOnThePlayersLeft() throws {
        for mode in [PlayerUIMode.classic, .modern] {
            let window = try openVisualizations(mode)
            let player = try XCTUnwrap(manager.mainWindowController?.window)
            window.setFrame(NSRect(x: player.frame.minX - 400, y: window.frame.minY, width: 400, height: window.frame.height), display: false)
            manager.toggleProjectM()
            manager.uiScaleLevel = .p200
            manager.toggleProjectM()
            XCTAssertEqual(window.frame.width, 800, accuracy: 1, mode.displayName)
            XCTAssertEqual(window.frame.maxX, player.frame.minX, accuracy: 1, mode.displayName)
        }
    }

    /// Beside a skin's player, Visualizations keeps the height it was scaled to when the docked windows are
    /// fitted again (opening the Library runs that fit too).
    func testVisualizationsBesideASkinKeepsItsHeightWhenDockedWindowsAreFitted() throws {
        openPlayer(.sonique)
        manager.showProjectM()
        let window = try visualizations()
        let player = try XCTUnwrap(manager.mainWindowController?.window)
        let size = NSSize(width: 460, height: 500)
        window.setFrame(NSRect(x: player.frame.minX - size.width, y: player.frame.maxY - size.height,
                               width: size.width, height: size.height), display: false)
        XCTAssertTrue(manager.sideFrameIsLeftDockedToCurrentStack(window.frame), "docked to the player's left")
        manager.updateDockedChildWindows()
        XCTAssertEqual(window.frame.size, size, "fitted again beside a skin")
    }

    /// Closed and reopened while docked, it comes back at the height it had, as the Library does.
    func testVisualizationsDockedBesideASkinReopenAtTheirHeight() throws {
        let window = try openVisualizations(.sonique)
        let player = try XCTUnwrap(manager.mainWindowController?.window)
        let size = NSSize(width: 460, height: 500)
        window.setFrame(NSRect(x: player.frame.minX - size.width, y: player.frame.maxY - size.height, width: size.width, height: size.height),
                        display: false)
        XCTAssertTrue(manager.sideFrameIsLeftDockedToCurrentStack(window.frame))
        manager.toggleProjectM()
        manager.toggleProjectM()
        XCTAssertEqual(window.frame.size, size)
    }

    /// Never opened before: the default width is the one for the UI Size it opens at.
    func testAFirstOpenOfVisualizationsTakesTheDefaultWidthOfTheUISize() throws {
        for mode in [PlayerUIMode.classic, .modern, .sonique] {
            openPlayer(mode)
            manager.uiScaleLevel = .p200
            manager.showProjectM()
            XCTAssertEqual(try visualizations().frame.width, 1100, accuracy: 1, mode.displayName)
        }
    }

    /// At 300% the least height is 900 points, more than a small display has.
    func testAMinimumStopsAtTheScreensHeight() throws {
        openPlayer(.classic)
        let screen = try XCTUnwrap(manager.mainWindowController?.window?.screen ?? NSScreen.main).visibleFrame
        let tall = NSSize(width: 1031, height: screen.height + 100)
        XCTAssertEqual(manager.minimumFittingScreen(tall, addedHeight: 0), NSSize(width: 1031, height: screen.height))
        XCTAssertEqual(manager.minimumFittingScreen(tall, addedHeight: 60).height, screen.height - 60, "room for a lent border")
        XCTAssertEqual(manager.minimumFittingScreen(NSSize(width: 344, height: 300), addedHeight: 60), NSSize(width: 344, height: 300))
    }

    /// Saved on a taller display, a window can be taller than this one: its title bar has to stay in reach.
    func testAWindowTallerThanTheScreenKeepsItsTopEdgeOnIt() {
        let visible = NSRect(x: 0, y: 0, width: 1000, height: 800)
        let tall = HostedWindowBorderLayout.frame(NSRect(x: 100, y: 200, width: 400, height: 400),
                                                  resizedTo: CGSize(width: 400, height: 1000), on: visible)
        XCTAssertEqual(tall, NSRect(x: 100, y: -200, width: 400, height: 1000))
        let low = HostedWindowBorderLayout.frame(NSRect(x: 100, y: 100, width: 400, height: 200),
                                                 resizedTo: CGSize(width: 400, height: 500), on: visible)
        XCTAssertEqual(low, NSRect(x: 100, y: 0, width: 400, height: 500), "one that fits is still moved onto the screen")
    }
}
