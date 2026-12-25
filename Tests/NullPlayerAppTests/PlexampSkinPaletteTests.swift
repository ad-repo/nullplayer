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

    /// The cover's palette skips its black ground, as Plexamp's does for the oracle's cover (ProbeD: art0
    /// #4b4044 and three dark reds, no black). Against all 47 skins at 960x640 this took the mean from 9.94 to 8.89.
    func testTheArtPaletteSkipsTheCoversBlackGround() throws {
        let cover = try XCTUnwrap(PlexampOracleFixture.cover)
        let p = PlexampArtPalette.compute(cover)
        for c in p.colors {
            let v = PlexampColor.channels(c)
            XCTAssertGreaterThanOrEqual(max(v.x, v.y, v.z), 0.12, String(format: "#%06x is the black ground", c & 0xFFFFFF))
        }
        XCTAssertEqual(PlexampColor.toHSV(PlexampColor.channels(p.accent)).x, 0.99, accuracy: 0.03, "the accent stays the cover's red")
    }
}
