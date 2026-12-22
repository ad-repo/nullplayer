import XCTest
@testable import NullPlayer

/// The free scale of the pixel-art families (classic skins, Audion faces): `FreeScaleDrag`'s
/// target, `WindowManager`'s one applied scale, and the grip's main-window region.
final class FreeScaleTests: XCTestCase {

    // MARK: - FreeScaleDrag

    /// A drag from a 100×50 window at 100%, the mouse starting at its bottom-right.
    private func drag(_ family: PlayerUIControllerFamily) -> FreeScaleDrag {
        FreeScaleDrag(scale: 1, mouse: .zero, frame: NSRect(x: 0, y: 0, width: 100, height: 50), family: family)
    }

    func testADragSnapsOnlyToLevelsTheFamilyOffers() {
        // 70% is an AIMP-only step: classic stays free there.
        let seventy = NSPoint(x: -30, y: 15)
        XCTAssertEqual(drag(.aimp).target(at: seventy), .level(.p70))
        guard case .free(let scale) = drag(.classic).target(at: seventy) else {
            return XCTFail("classic must not snap to 70%")
        }
        XCTAssertEqual(scale, 0.7, accuracy: 0.0001)
    }

    func testADragSnapsWithinTwoPercentOfALevel() {
        XCTAssertEqual(drag(.classic).target(at: NSPoint(x: 101, y: -50)), .level(.p200))
        guard case .free(let scale) = drag(.classic).target(at: NSPoint(x: 90, y: -45)) else {
            return XCTFail("1.9 is not within 2% of a level")
        }
        XCTAssertEqual(scale, 1.9, accuracy: 0.0001)
    }

    func testADragStopsAtTheFamilysSmallestAndLargestLevels() {
        XCTAssertEqual(drag(.classic).target(at: NSPoint(x: -90, y: 45)), .level(.p50))
        XCTAssertEqual(drag(.audion).target(at: NSPoint(x: 1000, y: -500)), .level(.p300))
    }

    func testTheRangeIsTheFamilysMenu() {
        XCTAssertEqual(UIScaleLevel.scaleRange(for: .classic), 0.5...3.0)
        XCTAssertEqual(UIScaleLevel.scaleRange(for: .aimp), 0.25...3.0)
    }

    // MARK: - WindowManager

    private var manager: WindowManager { WindowManager.shared }

    private func useMode(_ mode: PlayerUIMode) {
        let originalMode = manager.uiMode
        manager.uiMode = mode
        manager.uiScaleLevel = .p100
        addTeardownBlock { [manager] in
            manager.uiScaleLevel = .p100
            manager.uiMode = originalMode
        }
    }

    func testAFreeScaleReplacesTheLevelUntilALevelIsSet() {
        useMode(.classic)
        manager.setFreeUIScale(1.37)
        XCTAssertEqual(manager.freeUIScale, 1.37)
        XCTAssertEqual(manager.classicScaleMultiplier, 1.37)
        XCTAssertNil(manager.selectedUIScaleLevel, "no level is in force, so none is checked or latched")

        // The level already selected still replaces the free scale.
        manager.uiScaleLevel = .p100
        XCTAssertNil(manager.freeUIScale)
        XCTAssertEqual(manager.classicScaleMultiplier, 1)
        XCTAssertEqual(manager.selectedUIScaleLevel, .p100)
    }

    func testAFreeScaleIsClampedToTheFamilysRange() {
        useMode(.classic)
        manager.setFreeUIScale(9)
        XCTAssertEqual(manager.freeUIScale, 3)
    }

    /// Nudging the grip at 100% snaps to 100%: nothing resizes, so nothing may be laid out again (that
    /// would dock detached windows). A drag released on the level it snapped to is the same.
    func testAFreeScaleEqualToTheLevelResizesNothing() {
        useMode(.classic)
        var resizes = 0
        let observer = NotificationCenter.default.addObserver(forName: .doubleSizeDidChange, object: nil,
                                                              queue: nil) { _ in resizes += 1 }
        defer { NotificationCenter.default.removeObserver(observer) }
        manager.setFreeUIScale(1)
        manager.uiScaleLevel = .p100
        XCTAssertEqual(resizes, 0)
        manager.setFreeUIScale(2)
        XCTAssertEqual(resizes, 1)
        manager.uiScaleLevel = .p200
        XCTAssertEqual(resizes, 1)
        XCTAssertNil(manager.freeUIScale)
        manager.uiScaleLevel = .p100
        XCTAssertEqual(resizes, 2)
    }

    /// AppKit rounds every frame to whole points. A drag out and back in hundreds of steps must not add
    /// that up: the windows beside the player come back to the size they had.
    func testManySmallStepsReturnAWindowToItsSize() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 613, height: 407), styleMask: .borderless,
                              backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let sizes = UnroundedWindowSizes()
        var scale: CGFloat = 1
        func step(to target: CGFloat) {
            let from = sizes.size(of: window), ratio = target / scale
            let size = NSSize(width: from.width * ratio, height: from.height * ratio)
            window.setFrame(NSRect(origin: .zero, size: size), display: false)
            sizes.record(size, for: window)
            scale = target
        }
        for _ in 0..<3 {
            for tick in 1...200 { step(to: 1 + CGFloat(tick) / 100) }
            for tick in 1...200 { step(to: 3 - CGFloat(tick) / 100) }
        }
        XCTAssertEqual(window.frame.width, 613, accuracy: 1)
        XCTAssertEqual(window.frame.height, 407, accuracy: 1)
    }

    func testAWindowResizedSinceScalesFromItsNewSize() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: .borderless,
                              backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let sizes = UnroundedWindowSizes()
        sizes.record(NSSize(width: 299.6, height: 199.7), for: window)
        XCTAssertEqual(sizes.size(of: window), NSSize(width: 299.6, height: 199.7))
        window.setFrame(NSRect(x: 0, y: 0, width: 350, height: 200), display: false)
        XCTAssertEqual(sizes.size(of: window), NSSize(width: 350, height: 200))
    }

    /// The library and Visualizations beside a face open at the dragged scale, not the last level's.
    func testASideWindowOpensAtTheFreeScale() throws {
        useMode(.audion)
        let screen = try XCTUnwrap(NSScreen.main).visibleFrame
        let face = NSRect(x: screen.minX, y: screen.maxY - 50, width: 100, height: 50)
        manager.setFreeUIScale(1.13)
        XCTAssertEqual(manager.defaultSideWindowHeight(mainFrame: face),
                       min(Skin.mainWindowSize.height * 1.13 * 4, screen.height), accuracy: 0.5)
    }

    func testOnlyAPixelArtFamilyScalesFreely() {
        useMode(.wmp)
        manager.setFreeUIScale(1.37)
        XCTAssertNil(manager.freeUIScale)
        XCTAssertEqual(manager.classicScaleMultiplier, 1)
    }

    // MARK: - The classic grip

    /// Points are in macOS coordinates over the 275×116 main window, as `hitTest` takes them.
    func testTheGripIsTheMainWindowsBottomRightCornerWhereNoControlIs() {
        let regions = RegionManager.shared, size = Skin.baseMainSize
        func hit(_ x: CGFloat, _ skinY: CGFloat) -> PlayerAction? {
            regions.hitTest(point: NSPoint(x: x, y: size.height - skinY), in: .main, windowSize: size)
        }
        XCTAssertEqual(hit(272, 113), .resizeGrip)
        XCTAssertEqual(hit(266, 108), .openPlexBrowser, "the logo keeps the corner it overlaps")
        XCTAssertEqual(regions.hitRect(for: .resizeGrip),
                       NSRect(x: 265, y: 106, width: FreeScaleDrag.gripSize, height: FreeScaleDrag.gripSize))
    }

    /// The grip lies in `ResizableWindow`'s bottom-right corner band, which would take a press there
    /// for an edge resize (stretching the window) before the view saw it; the window leaves the grip,
    /// and only the grip, to the view.
    func testTheWindowLeavesTheGripToTheViewAndKeepsItsOtherEdges() throws {
        useMode(.classic)
        let controller = WindowManager.makeMainWindowController(for: .classic)
        defer { controller.prepareForUITeardown(); controller.window?.close() }
        let window = try XCTUnwrap(controller.window as? ResizableWindow)
        let excludes = try XCTUnwrap(window.excludesResize)
        let scale = window.frame.width / Skin.baseMainSize.width
        func windowPoint(_ x: CGFloat, _ skinY: CGFloat) -> NSPoint {
            NSPoint(x: x * scale, y: (Skin.baseMainSize.height - skinY) * scale)
        }
        XCTAssertTrue(excludes(windowPoint(272, 113)), "the grip")
        XCTAssertFalse(excludes(windowPoint(266, 108)), "the logo over the grip keeps its press")
        XCTAssertFalse(excludes(windowPoint(3, 113)), "the bottom-left corner still resizes")
        XCTAssertFalse(excludes(windowPoint(272, 80)), "the right edge above the grip still resizes")
    }

    // MARK: - An Audion face

    /// An Audion face fits its window inside `applyDoubleSize`, before that marks its own moves as
    /// layout. The fit's move must be layout too: a free-scale drag holds the mouse button, so a move
    /// seen as the user's would start a window drag and snap the face to its neighbours.
    @MainActor
    func testAnAudionFaceFitsItsWindowAsLayoutNotAMove() async throws {
        let fixture = try AudionFaceFixture()
        let face = try await fixture.load()
        let controller = AudionFaceMainWindowController()
        defer { controller.prepareForUITeardown(); controller.window?.close() }
        controller.present((face, fixture.folder), error: nil)
        let window = try XCTUnwrap(controller.window)

        var layoutAtEachMove: [Bool] = []
        let observer = NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification,
                                                              object: window, queue: nil) { _ in
            layoutAtEachMove.append(WindowManager.shared.isSnappingWindow)
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        controller.applyUIScale(3)

        XCTAssertFalse(layoutAtEachMove.isEmpty, "growing the face moves the window's origin")
        XCTAssertEqual(Set(layoutAtEachMove), [true])
        XCTAssertFalse(WindowManager.shared.isSnappingWindow, "and the flag is put back")
    }
}
