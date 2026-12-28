import XCTest
@testable import NullPlayer

final class CompactWindowPillTests: XCTestCase {
    func testOnlyThePillLookChangesTheSkinsCornerRadius() {
        let skin = ModernSkinLoader.shared.loadDefault()
        let own = skin.config.window.cornerRadius ?? 0
        XCTAssertEqual(ModernSkinRenderer.windowCornerRadius(for: skin, pill: false), own)
        XCTAssertGreaterThan(ModernSkinRenderer.windowCornerRadius(for: skin, pill: true), own)
    }

    /// Menu-bar Compact Mode and the floating Compact Window share one controller class.
    func testBrowserIsPillOnlyInAFloatingCompactWindow() {
        let view = ModernLibraryBrowserView(frame: NSRect(x: 0, y: 0, width: 480, height: 300))
        defer { view.prepareForUITeardown() }
        view.compactMode = true
        let compactModeRadius = view.layer?.cornerRadius ?? 0
        view.isFloatingCompactWindow = true
        XCTAssertGreaterThan(view.layer?.cornerRadius ?? 0, compactModeRadius)
        view.isFloatingCompactWindow = false
        XCTAssertEqual(view.layer?.cornerRadius ?? 0, compactModeRadius)
    }
}
