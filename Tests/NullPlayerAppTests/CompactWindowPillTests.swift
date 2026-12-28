import XCTest
@testable import NullPlayer

final class CompactWindowPillTests: XCTestCase {
    func testOnlyThePillLookChangesTheSkinsCornerRadius() {
        let skin = ModernSkinLoader.shared.loadDefault()
        let own = skin.config.window.cornerRadius ?? 0
        XCTAssertEqual(PillLook.windowCornerRadius(for: skin, pill: false), own)
        XCTAssertGreaterThan(PillLook.windowCornerRadius(for: skin, pill: true), own)
    }

    /// Menu-bar Compact Mode and the floating Compact Window share one controller class.
    func testBrowserPillCornerRadiusOnlyInAFloatingCompactWindow() {
        let view = ModernLibraryBrowserView(frame: NSRect(x: 0, y: 0, width: 480, height: 300))
        defer { view.prepareForUITeardown() }
        view.compactMode = true
        let compactModeRadius = view.layer?.cornerRadius ?? 0
        view.isFloatingCompactWindow = true
        XCTAssertGreaterThan(view.layer?.cornerRadius ?? 0, compactModeRadius)
        view.isFloatingCompactWindow = false
        XCTAssertEqual(view.layer?.cornerRadius ?? 0, compactModeRadius)
    }

    /// The close button's hit area must cover the drawn button at a non-default skin scale.
    func testCloseButtonHitAreaFollowsTheSkinScale() {
        let previousScale = ModernSkinElements.baseScaleFactor
        defer { ModernSkinElements.applyBaseScaleFactor(previousScale) }
        ModernSkinElements.applyBaseScaleFactor(2.0)

        let view = ModernLibraryBrowserView(frame: NSRect(x: 0, y: 0, width: 480, height: 300))
        defer { view.prepareForUITeardown() }
        view.isFloatingCompactWindow = true
        // The drawn button's centre, in base space, sits this far in from the right edge.
        let drawnCenterFromRight = (PillLook.closeButtonInset(pill: true) - 5) * ModernSkinElements.scaleFactor
        let point = NSPoint(x: view.bounds.width - drawnCenterFromRight, y: view.bounds.height - 2)
        XCTAssertTrue(view.hitTestCloseButton(at: point))
    }
}
