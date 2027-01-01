import CoreText
import XCTest
@testable import NullPlayer

@MainActor
final class PlexampTextFontTests: XCTestCase {
    /// The variation axes a font of `name` at `weight` is set with: only Inter and system take a weight (skins.md § `text`).
    private func axes(_ name: String, weight: Int) -> NSDictionary? {
        var style = PlexampTextStyle()
        style.font = name
        style.weight = weight
        return CTFontCopyVariation(PlexampFonts.font(style)) as NSDictionary?
    }

    func testOnlyInterAndSystemTakeAWeight() {
        for name in ["inter", "system"] {
            XCTAssertNotEqual(axes(name, weight: 100), axes(name, weight: 900), "\(name) takes its weight")
        }
        for name in ["display", "mono"] {
            XCTAssertEqual(axes(name, weight: 100), axes(name, weight: 900), "\(name) keeps its own cut, whatever the weight")
        }
    }
}
