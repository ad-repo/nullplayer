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
}
