import XCTest
@testable import NullPlayer

/// The user's UI Size stays what it was through a change of skin family, a Media Player skin included.
@MainActor
final class UISizeAcrossFamiliesTests: XCTestCase {
    private var manager: WindowManager { WindowManager.shared }

    override func setUp() async throws {
        let originalMode = manager.uiMode
        manager.teardownModeDependentWindows()
        manager.uiMode = .classic
        manager.uiScaleLevel = .p100
        manager.showMainWindow()
        addTeardownBlock { @MainActor [manager] in
            manager.uiScaleLevel = .p100
            manager.teardownModeDependentWindows()
            manager.uiMode = originalMode
        }
    }

    func testAMediaPlayerSkinKeepsTheUserSize() throws {
        for level in [UIScaleLevel.p150, .p50] {
            manager.uiScaleLevel = level
            manager.reloadUI(to: .wmp)
            XCTAssertEqual(manager.uiScaleLevel, level, "in Media Player")
            let player = try XCTUnwrap(manager.mainWindowController as? WMPMainWindowController)
            XCTAssertEqual(player.uiScale, level.scaleFactor)
            manager.reloadUI(to: .classic)
            XCTAssertEqual(manager.uiScaleLevel, level, "back in Classic")
        }
    }

    func testAStepOnlyAIMPOffersComesInAsTheNearestOne() {
        manager.reloadUI(to: .aimp)
        manager.uiScaleLevel = .p25
        manager.reloadUI(to: .wmp)
        XCTAssertEqual(manager.uiScaleLevel, .p50)
    }

    /// The saved frame has UI Size in it, and the launch applies UI Size again: restored as it was, a
    /// Media Player window grew at every launch above 100%.
    func testAMediaPlayerFrameRestoresAtTheSkinsOwnSize() throws {
        var state = AppStateManager.AppState.fixture()
        state.uiScaleLevel = .p150
        let saved = NSRect(x: 100, y: 200, width: 600, height: 374)
        XCTAssertEqual(state.wmpRestoredFrame(saved), NSRect(x: 100, y: 325, width: 400, height: 249),
                       "a state from before the canvas was recorded")
        // 115 at 90% is 104 on screen, which divides back to 116.
        state.uiScaleLevel = .p90
        state.wmpMainCanvas = NSStringFromSize(NSSize(width: 400, height: 115))
        let decoded = try JSONDecoder().decode(AppStateManager.AppState.self, from: JSONEncoder().encode(state))
        XCTAssertEqual(decoded.wmpRestoredFrame(NSRect(x: 0, y: 0, width: 360, height: 104)).size,
                       NSSize(width: 400, height: 115))
    }
}
