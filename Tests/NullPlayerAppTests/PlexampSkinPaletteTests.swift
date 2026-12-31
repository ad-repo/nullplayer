import XCTest
@testable import NullPlayer

/// P11: NullPlayer's windows wear colours read from the Plexamp skin on screen.
final class PlexampSkinPaletteTests: XCTestCase {
    /// The style a skin file's window wears with its settings at their defaults.
    private func windowStyle(ofSkinAt url: URL, cover: CGImage? = nil) throws -> SkinnedSurfaceStyle {
        let suite = "PlexampPaletteTest"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        return PlexampSkinPalette.windowStyle(for: try PlexampSkin(url: url).package, settings: PlexampSkinSettingsStore(defaults: defaults), cover: cover)
    }

    func testTwoSkinsGiveDifferentLegibleStyles() throws {
        let folder = PlexampCorpus.folder
        guard FileManager.default.fileExists(atPath: folder.appendingPathComponent("wheel.json").path),
              FileManager.default.fileExists(atPath: folder.appendingPathComponent("amp.json").path) else {
            throw XCTSkip("no Plexamp corpus")
        }
        let wheel = try windowStyle(ofSkinAt: folder.appendingPathComponent("wheel.json"))
        let amp = try windowStyle(ofSkinAt: folder.appendingPathComponent("amp.json"))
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

    /// The ground is the player's body: the nano's blue case, not the white screen inside it, which covers more of
    /// the frame; GBA SP's blue device, not the dark backdrop at its sides.
    func testTheGroundIsThePlayersBody() throws {
        let folder = PlexampCorpus.folder
        let nano = folder.appendingPathComponent("ipod-nano-4th-generation.plexampskin")
        let gba = folder.appendingPathComponent("gba-sp.plexampskin")
        guard FileManager.default.fileExists(atPath: nano.path), FileManager.default.fileExists(atPath: gba.path) else {
            throw XCTSkip("no Plexamp corpus")
        }
        for url in [nano, gba] {
            let ground = try windowStyle(ofSkinAt: url).background.usingColorSpace(.sRGB)!
            XCTAssertGreaterThan(ground.blueComponent - ground.redComponent, 0.3, "\(url.lastPathComponent) wears its blue")
        }
    }

    /// The windows take the colours a skin takes from the cover, and not those of a cover it only shows.
    func testTheWindowsFollowTheCoverAsTheSkinDoes() throws {
        func package(_ background: String, _ children: [[String: Any]]) -> PlexampSkinPackage {
            let root: [String: Any] = ["type": "box", "fill": background, "style": ["width": "100%", "height": "100%", "alignItems": "center"], "children": children]
            return PlexampSkinPackage(url: URL(fileURLWithPath: "/none/skin.json"), name: "PlexampTintTest", json: ["name": "PlexampTintTest", "root": root])
        }
        let canvas = try XCTUnwrap(CGContext.premultipliedSRGB(width: 60, height: 60))
        canvas.setFillColor(CGColor(srgbRed: 0.1, green: 0.6, blue: 0.2, alpha: 1))
        canvas.fill(CGRect(x: 0, y: 0, width: 60, height: 60))
        let cover = canvas.makeImage()
        let suite = "PlexampTintTest"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let settings = PlexampSkinSettingsStore(defaults: defaults)
        func style(_ package: PlexampSkinPackage, _ cover: CGImage?) -> SkinnedSurfaceStyle {
            PlexampSkinPalette.windowStyle(for: package, settings: settings, cover: cover)
        }
        let tinted = package("=art0", []), plain = package("#802020", [["type": "art", "style": ["width": 200, "height": 200]]])
        let ground = try XCTUnwrap(style(tinted, cover).background.usingColorSpace(.sRGB))
        XCTAssertGreaterThan(ground.greenComponent - ground.redComponent, 0.3, "the skin's ground is the cover's green")
        XCTAssertNotEqual(style(tinted, nil).background, ground)
        XCTAssertEqual(style(plain, cover), style(plain, nil), "a cover shown as a picture colours no window")
        // Artwork in front of a fixed ground covers its sides, and still colours no window.
        let fixed = package("#802020", [["type": "art", "style": ["width": "100%", "height": "80%"]]])
        XCTAssertEqual(style(fixed, cover), style(fixed, nil), "artwork in front of a fixed ground colours no window")
        // A colour the listener chose in the skin's settings.
        var chosen = package("=red > 0.5 ? #802020 : #204080", [])
        chosen.json["settings"] = [["key": "red", "type": "bool", "label": "Red", "default": 0]]
        let before = style(chosen, nil).background
        settings.set(["red": 1], skin: chosen.name)
        XCTAssertNotEqual(style(chosen, nil).background, before)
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
