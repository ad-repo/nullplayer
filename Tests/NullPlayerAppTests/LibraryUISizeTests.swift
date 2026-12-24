import XCTest
@testable import NullPlayer

/// The Library follows UI Size (#1200): its minimum scales, no change leaves it narrower than that, and going
/// back gives it the size it had. Driven through the real player and Library windows.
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

    /// Never opened before: the default width is the one for the UI Size it opens at, and goes back with it.
    func testAFirstOpenTakesTheDefaultWidthOfTheUISize() throws {
        for mode in [PlayerUIMode.classic, .modern, .sonique] {
            _ = try openLibrary(mode)
            manager.teardownModeDependentWindows()
            manager.showMainWindow()
            manager.uiScaleLevel = .p200
            manager.showPlexBrowser()
            let library = try XCTUnwrap(manager.nativeWindow(for: .library))
            XCTAssertEqual(library.frame.width, 1100, accuracy: 1, mode.displayName)
            manager.uiScaleLevel = .p100
            XCTAssertEqual(library.frame.width, 550, accuracy: 1, mode.displayName)
        }
    }

    /// A session saved by a version that let it get this narrow.
    func testASavedFrameNarrowerThanTheMinimumOpensAtTheMinimum() throws {
        let library = try openLibrary(.classic)
        manager.togglePlexBrowser()
        manager.showPlexBrowser(at: NSRect(x: library.frame.minX, y: library.frame.minY, width: 172, height: 400))
        XCTAssertEqual(library.frame.width, library.minSize.width, accuracy: 1)
    }

    /// Undocked, a saved frame can still have the height of the two short windows it once stood beside.
    func testAnUndockedSavedFrameShorterThanTheMinimumOpensAtTheMinimum() throws {
        for mode in [PlayerUIMode.classic, .modern, .sonique] {
            for restored in [true, false] {
                let shown = try openLibrary(mode)
                let frame = NSRect(x: shown.frame.minX + 60, y: shown.frame.maxY - 232, width: 500, height: 232)
                manager.teardownModeDependentWindows()
                manager.showMainWindow()
                manager.seedPlexBrowserFrame(frame)
                manager.showPlexBrowser(at: restored ? frame : nil)
                let library = try XCTUnwrap(manager.nativeWindow(for: .library))
                XCTAssertEqual(library.frame.height, library.minSize.height, accuracy: 1, mode.displayName)
                XCTAssertEqual(library.frame.maxY, frame.maxY, accuracy: 1, mode.displayName)
            }
        }
    }

    /// Beside the player and one more window the stack is shorter than the minimum, and the height is the stack's.
    func testALibraryDockedToAShortStackOpensAtItsHeight() throws {
        for mode in [PlayerUIMode.classic, .modern] {
            _ = try openLibrary(mode)
            manager.teardownModeDependentWindows()
            manager.showMainWindow()
            manager.showEqualizer()
            let stack = manager.verticalStackBounds()
            manager.showPlexBrowser()
            let library = try XCTUnwrap(manager.nativeWindow(for: .library))
            XCTAssertLessThan(stack.height, library.minSize.height, mode.displayName)
            XCTAssertEqual(library.frame.height, stack.height, accuracy: 1, "first open, \(mode.displayName)")
            let docked = library.frame
            library.orderOut(nil)
            manager.showPlexBrowser(at: docked)
            XCTAssertEqual(library.frame, docked, "restored, \(mode.displayName)")
            manager.togglePlexBrowser()
            manager.showPlexBrowser()
            XCTAssertEqual(library.frame, docked, "remembered, \(mode.displayName)")
        }
    }

    /// Beside the player alone there is no stack, only the room below a player low on the screen: the Library
    /// takes its minimum however it opens, and keeps it when the docked windows are fitted again.
    func testALibraryBesideALowPlayerOpensAtItsMinimum() throws {
        for mode in [PlayerUIMode.classic, .modern] {
            for level in [UIScaleLevel.p100, .p200] {
                _ = try openLibrary(mode)
                manager.teardownModeDependentWindows()
                manager.showMainWindow()
                manager.uiScaleLevel = level
                let player = try XCTUnwrap(manager.mainWindowController?.window)
                let screen = try XCTUnwrap(player.screen ?? NSScreen.main).visibleFrame
                player.setFrameTopLeftPoint(NSPoint(x: screen.minX + 20, y: screen.minY + 200))
                let top = player.frame.maxY

                func check(_ opened: String) throws {
                    let library = try XCTUnwrap(manager.nativeWindow(for: .library))
                    let message = "\(opened), \(mode.displayName) at \(level.rawValue)"
                    XCTAssertEqual(library.frame.height, library.minSize.height, accuracy: 1, message)
                    XCTAssertEqual(library.frame.maxY, top, accuracy: 1, message)
                }
                manager.showPlexBrowser()
                try check("first open")
                manager.updateDockedChildWindows()
                try check("fitted again")
                manager.togglePlexBrowser()
                manager.togglePlexBrowser()
                try check("remembered")
                let library = try XCTUnwrap(manager.nativeWindow(for: .library))
                let short = NSRect(x: library.frame.minX, y: top - 200, width: library.frame.width, height: 200)
                library.orderOut(nil)
                manager.showPlexBrowser(at: short)
                try check("restored")
            }
        }
    }

    /// At 50% the default height beside the player is below the minimum at 100%, and is kept.
    func testTheDefaultHeightAt50PercentIsNotHeldAtTheMinimumFor100() throws {
        _ = try openLibrary(.classic)
        manager.teardownModeDependentWindows()
        manager.showMainWindow()
        manager.uiScaleLevel = .p50
        manager.showPlexBrowser()
        let player = try XCTUnwrap(manager.mainWindowController?.window)
        let library = try XCTUnwrap(manager.nativeWindow(for: .library))
        XCTAssertEqual(library.frame.height, manager.defaultSideWindowHeight(mainFrame: player.frame), accuracy: 1)
        XCTAssertLessThan(library.frame.height, 300)
    }

    func testTheClassicMinimumBelow100PercentKeepsRoomForTheTabNames() throws {
        let library = try openLibrary(.classic)
        XCTAssertEqual(library.minSize.width, 344, accuracy: 0.5)
        manager.uiScaleLevel = .p50
        XCTAssertEqual(library.minSize.width, 208, accuracy: 0.5)
        XCTAssertEqual(library.minSize.height, 150)
    }

    /// Only an open Library spans the windows under the player; a closed, undocked one has its own height.
    func testAnUndockedLibraryClosedBesideAStackKeepsItsHeight() throws {
        for mode in [PlayerUIMode.classic, .modern] {
            let library = try openLibrary(mode)
            manager.showPlaylist()
            let size = NSSize(width: 500, height: 560)
            library.setFrame(NSRect(origin: NSPoint(x: library.frame.minX + 60, y: library.frame.minY), size: size), display: false)
            manager.togglePlexBrowser()
            for level in [UIScaleLevel.p200, .p100] { manager.uiScaleLevel = level }
            manager.togglePlexBrowser()
            XCTAssertEqual(library.frame.size, size, mode.displayName)
        }
    }

    /// Beside a skin's player taller than the Library, a round trip does not grow it to the player's height.
    func testATallPlayerDoesNotSetTheLibraryHeight() throws {
        let library = try openLibrary(.sonique)  // with no skin loaded its player keeps the size set here
        let player = try XCTUnwrap(manager.mainWindowController?.window)
        setSize(NSSize(width: 440, height: 500), of: player)
        setSize(NSSize(width: 500, height: 400), of: library)
        for level in [UIScaleLevel.p150, .p100] { manager.uiScaleLevel = level }
        XCTAssertGreaterThan(player.frame.height, 400, "the player has to stay the taller of the two")
        XCTAssertEqual(library.frame.height, 400, accuracy: 1)
    }

    // MARK: - A `.wmz` skin that lends the Library its frame

    private func lendFrame() async throws {
        let player = try XCTUnwrap(manager.mainWindowController as? WMPMainWindowController)
        let corners = [("left", "top", 0, 0), ("right", "top", 360, 0), ("left", "bottom", 0, 260), ("right", "bottom", 360, 260)]
            .map { """
                <SUBVIEW horizontalAlignment="\($0.0)" verticalAlignment="\($0.1)" left="\($0.2)" top="\($0.3)"
                         width="40" height="40" backgroundImage="corner.png"/>
                """ }.joined()
        let markup = """
            <THEME><VIEW id="plview" width="400" height="300">\(corners)
            <SUBVIEW horizontalAlignment="stretch" verticalAlignment="stretch" left="40" top="40" width="320" height="220"/>
            </VIEW></THEME>
            """
        let corner = try WMPSkinTestSupport.encodedImage(width: 40, height: 40, rgba: Array(repeating: 255, count: 40 * 40 * 4))
        let skin = try await WMPSkinLoader().load(from: try WMPSkinTestSupport.makeArchive([
            WMPTestArchiveEntry("skin.wms", data: Data(markup.utf8)), WMPTestArchiveEntry("corner.png", data: corner)
        ]))
        try await waitUntil { !player.isResolvingHostedFrames }
        XCTAssertTrue(player.hostedFrames.configure(skin: skin, playerViewID: nil))
        try await waitUntil { player.hostedFrames.donorInsets != nil }
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<500 where !condition() { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(condition(), "timed out")
    }

    /// Nothing is stored for a Library never resized in the skin: it reopens at its default, which has to
    /// be the one for the new size.
    func testUnderALentFrameAClosedLibraryReopensAtTheNewSize() async throws {
        let library = try openLibrary(.wmp)
        manager.togglePlexBrowser()
        try await lendFrame()
        manager.togglePlexBrowser()
        let width = library.frame.width, minimum = library.minSize
        manager.togglePlexBrowser()
        manager.uiScaleLevel = .p200
        manager.togglePlexBrowser()
        let borders: CGFloat = 80 - 2 * SkinnedSurfaceChrome.glossBorder  // lent, less its own: not scaled
        XCTAssertEqual(library.frame.width, (width - borders) * 2 + borders, accuracy: 2)
        XCTAssertEqual(library.minSize.width, (minimum.width - borders) * 2 + borders, accuracy: 2)
        XCTAssertGreaterThanOrEqual(library.frame.height, library.minSize.height)
    }

    /// The lent border is part of the height the screen has room for, which the default at 200% fills.
    func testUnderALentFrameAReopenedLibraryIsNoTallerThanTheScreen() async throws {
        let library = try openLibrary(.wmp)
        let player = try XCTUnwrap(manager.mainWindowController?.window)
        let screen = try XCTUnwrap(player.screen ?? NSScreen.main).visibleFrame
        player.setFrameTopLeftPoint(NSPoint(x: screen.minX + 20, y: screen.maxY))
        manager.togglePlexBrowser()
        try await lendFrame()
        manager.uiScaleLevel = .p300
        manager.togglePlexBrowser()
        // The default with the lent border, where the screen has room for it.
        let own = SkinnedSurfaceChrome.paletteMetrics(.plexBrowser)
        let lentTitleAndBottom: CGFloat = 2 * 40  // the lent corners' title and bottom edges, 40 points each (lendFrame)
        let addedHeight = lentTitleAndBottom - own.titleHeight - own.bottomBorder  // what the lent border adds over the window's own
        let wanted = ClassicLibraryBrowserWindowController.defaultSize.height * 3 + addedHeight
        XCTAssertEqual(library.frame.height, min(wanted, screen.height), accuracy: 2)
    }

    /// The stored size carries the UI Size it was read at, whether or not there was a window to resize.
    func testAStoredInteriorFollowsUISize() {
        let border = SkinnedSurfaceChrome.Metrics(titleHeight: 40, leftBorder: 40, rightBorder: 40, bottomBorder: 40)
        func interior(_ stored: [String: Any], _ scale: CGFloat) -> CGSize? {
            HostedWindowBorderLayout.interior(stored: stored, border: border, scale: scale, heightLimit: 1000)
        }
        let stored: [String: Any] = ["w": 820.0, "h": 420.0, "scale": 1.0]
        XCTAssertEqual(interior(stored, 1), CGSize(width: 820, height: 420))
        XCTAssertEqual(interior(stored, 2), CGSize(width: 1720, height: 920), "900x500 with its border, doubled")
        XCTAssertEqual(interior(stored, 3), CGSize(width: 2620, height: 920), "1500 high, held at the limit")
        XCTAssertEqual(interior(["w": 820.0, "h": 1420.0, "scale": 1.0], 1), CGSize(width: 820, height: 1420),
                       "the size the user gave it at this UI Size")
        XCTAssertEqual(interior(["w": 820.0, "h": 420.0], 2), CGSize(width: 820, height: 420), "another window's, or an older version's")
    }
}
