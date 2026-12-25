import XCTest
@testable import NullPlayer

/// P11: NullPlayer's windows wear colours read from the Plexamp skin on screen.
final class PlexampSkinPaletteTests: XCTestCase {
    func testTwoSkinsGiveDifferentLegibleStyles() throws {
        let folder = PlexampCorpus.folder
        guard FileManager.default.fileExists(atPath: folder.appendingPathComponent("wheel.json").path),
              FileManager.default.fileExists(atPath: folder.appendingPathComponent("amp.json").path) else {
            throw XCTSkip("no Plexamp corpus")
        }
        let wheel = PlexampSkinPalette.windowStyle(for: try PlexampSkin(url: folder.appendingPathComponent("wheel.json")))
        let amp = PlexampSkinPalette.windowStyle(for: try PlexampSkin(url: folder.appendingPathComponent("amp.json")))
        XCTAssertNotEqual(wheel, PlexampSkinPalette.neutral)
        XCTAssertNotEqual(amp, PlexampSkinPalette.neutral)
        XCTAssertNotEqual(wheel, amp)
        // Wheel is a white iPod, Amp a dark deck.
        func lightness(_ c: NSColor) -> CGFloat { c.usingColorSpace(.sRGB)!.brightnessComponent }
        XCTAssertGreaterThan(lightness(wheel.background), 0.7)
        XCTAssertLessThan(lightness(amp.background), 0.3)
        for style in [wheel, amp] {
            XCTAssertGreaterThanOrEqual(SkinnedSurfaceStyle.contrastRatio(style.text, style.background), SkinnedSurfaceStyle.minimumContrast)
            XCTAssertGreaterThanOrEqual(SkinnedSurfaceStyle.contrastRatio(style.currentText, style.background), SkinnedSurfaceStyle.minimumContrast)
        }
    }
}
