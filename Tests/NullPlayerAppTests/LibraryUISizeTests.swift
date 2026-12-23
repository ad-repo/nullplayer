import XCTest
@testable import NullPlayer

/// The Library follows UI Size (#1200): its minimum scales, no change leaves it below that, and going back
/// gives it the size it had. Driven through the real player and Library windows, Classic's and Original's.
@MainActor
final class LibraryUISizeTests: XCTestCase {
    private var manager: WindowManager { WindowManager.shared }

    private func openLibrary(_ mode: PlayerUIMode) throws -> NSWindow {
        manager.teardownModeDependentWindows()
        let originalMode = manager.uiMode
        manager.uiMode = mode
        manager.uiScaleLevel = .p100
        manager.showMainWindow()
        manager.showPlexBrowser()
        addTeardownBlock { @MainActor [manager] in
            manager.uiScaleLevel = .p100
            manager.teardownModeDependentWindows()
            manager.uiMode = originalMode
        }
        return try XCTUnwrap(NSApp.windows.first {
            $0.isVisible && ["PlexBrowserWindow", "ModernLibraryBrowserWindow"].contains($0.accessibilityIdentifier())
        })
    }

    private func setSize(_ size: NSSize, of window: NSWindow) {
        window.setFrame(NSRect(x: window.frame.minX, y: window.frame.maxY - size.height, width: size.width, height: size.height),
                        display: false)
    }

    func testTheMinimumFollowsUISize() throws {
        for mode in [PlayerUIMode.classic, .modern] {
            let library = try openLibrary(mode)
            let minimum = library.minSize
            manager.uiScaleLevel = .p200
            manager.postLayoutChangeNotification()
            XCTAssertEqual(library.minSize.width, minimum.width * 2, accuracy: 1, mode.displayName)
            XCTAssertEqual(library.minSize.height, minimum.height * 2, accuracy: 1, mode.displayName)
            manager.uiScaleLevel = .p100
            XCTAssertEqual(library.minSize, minimum, mode.displayName)
        }
    }

    func testARoundTripGivesBackTheSize() throws {
        for mode in [PlayerUIMode.classic, .modern] {
            let library = try openLibrary(mode)
            for size in [NSSize(width: 460, height: 500), library.minSize] {
                setSize(size, of: library)
                let before = library.frame.size
                for level in [UIScaleLevel.p200, .p300, .p50, .p100] { manager.uiScaleLevel = level }
                XCTAssertEqual(library.frame.size, before, mode.displayName)
            }
        }
    }

    func testTheNarrowestAtALargeSizeIsNotTooNarrowBackAt100() throws {
        let library = try openLibrary(.classic)
        let minimum = library.minSize
        manager.uiScaleLevel = .p200
        setSize(NSSize(width: library.minSize.width, height: library.frame.height), of: library)
        manager.uiScaleLevel = .p100
        XCTAssertGreaterThanOrEqual(library.frame.width, minimum.width.rounded(.down))
    }

    func testALibraryClosedDuringTheChangeReopensAtTheNewSize() throws {
        for mode in [PlayerUIMode.classic, .modern] {
            let library = try openLibrary(mode)
            setSize(NSSize(width: 400, height: library.frame.height), of: library)
            manager.togglePlexBrowser()
            manager.uiScaleLevel = .p200
            manager.togglePlexBrowser()
            XCTAssertEqual(library.frame.width, 800, accuracy: 1, mode.displayName)
            manager.togglePlexBrowser()
            manager.uiScaleLevel = .p100
            manager.togglePlexBrowser()
            XCTAssertEqual(library.frame.width, 400, accuracy: 1, mode.displayName)
        }
    }

    /// Not opened since the launch: there is only the saved frame to rescale.
    func testALibraryClosedSinceTheLaunchOpensAtTheNewSize() throws {
        let shown = try openLibrary(.classic)
        let frame = NSRect(x: shown.frame.minX, y: shown.frame.minY, width: 400, height: 500)
        manager.teardownModeDependentWindows()
        manager.showMainWindow()
        manager.seedPlexBrowserFrame(frame)
        manager.uiScaleLevel = .p200
        manager.showPlexBrowser()
        XCTAssertEqual(try XCTUnwrap(manager.plexBrowserWindowFrame).width, 800, accuracy: 1)
    }

    /// A session saved by a version that let it get this narrow.
    func testASavedFrameNarrowerThanTheMinimumOpensAtTheMinimum() throws {
        let library = try openLibrary(.classic)
        manager.togglePlexBrowser()
        manager.showPlexBrowser(at: NSRect(x: library.frame.minX, y: library.frame.minY, width: 172, height: 400))
        XCTAssertEqual(library.frame.width, library.minSize.width, accuracy: 1)
    }

    func testTheClassicMinimumBelow100PercentKeepsRoomForTheTabNames() {
        let controller = ClassicLibraryBrowserWindowController()
        XCTAssertEqual(controller.minimumSize(atScale: 1).width, 344, accuracy: 0.5)
        XCTAssertEqual(controller.minimumSize(atScale: 0.5), NSSize(width: 207.875, height: 150))
    }
}
