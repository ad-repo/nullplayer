import XCTest
@testable import NullPlayer

/// UI Size below 100% shrinks a hosted skin alone; NullPlayer's own windows beside it stay at 100%.
/// Above 100% everything scales, and Classic, Original and the cube scale everything at every size.
final class ShrinksSkinOnlyTests: XCTestCase {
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

    func testTheFamiliesThatShrinkTheSkinOnly() {
        XCTAssertEqual(PlayerUIControllerFamily.allCases.filter(\.shrinksSkinOnly),
                       PlayerUIControllerFamily.allCases.filter { $0.hostsForeignSkin && $0 != .cube })
    }

    func testBelow100PercentOnlyTheSkinShrinks() {
        for mode in [PlayerUIMode.winampModern, .wmp, .audion, .sonique, .aimp] {
            useMode(mode)
            manager.uiScaleLevel = .p50
            XCTAssertEqual(manager.playerScale, 0.5, mode.displayName)
            XCTAssertEqual(manager.classicScaleMultiplier, 1, mode.displayName)
            XCTAssertEqual(manager.playlistChromeScale, Skin.scaleFactor, mode.displayName)
        }
    }

    func testAbove100PercentEverythingScales() {
        for mode in [PlayerUIMode.winampModern, .wmp, .audion, .sonique, .aimp] {
            useMode(mode)
            manager.uiScaleLevel = .p150
            XCTAssertEqual(manager.playerScale, 1.5, mode.displayName)
            XCTAssertEqual(manager.classicScaleMultiplier, 1.5, mode.displayName)
        }
    }

    func testClassicOriginalAndTheCubeScaleEverythingBelow100Percent() {
        for mode in [PlayerUIMode.classic, .modern, .metal, .cube] {
            useMode(mode)
            manager.uiScaleLevel = .p50
            XCTAssertEqual(manager.classicScaleMultiplier, 0.5, mode.displayName)
        }
    }

    /// A drag starts from the player's scale, not the other windows': from 60%, not from 100%.
    func testAFreeScaleBelow100PercentIsThePlayersAlone() {
        useMode(.audion)
        manager.setFreeUIScale(0.6)
        XCTAssertEqual(manager.playerScale, 0.6)
        XCTAssertEqual(manager.classicScaleMultiplier, 1)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 60, height: 60), styleMask: .borderless,
                              backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        XCTAssertEqual(FreeScaleDrag(window: window).scale, 0.6)
    }
}
