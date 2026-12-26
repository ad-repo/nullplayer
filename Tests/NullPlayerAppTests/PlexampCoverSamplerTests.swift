import CoreGraphics
import XCTest
@testable import NullPlayer

/// `skin.art` and `skin.artArea` read the cover (skins.md): a 64 by 64 grid of its averages, and a rectangle's exact mean.
final class PlexampCoverSamplerTests: XCTestCase {
    /// 400 by 200: the left half red, the right half blue, and a white strip 4 pixels wide down the right edge.
    private let cover: CGImage = {
        let c = CGContext.premultipliedSRGB(width: 400, height: 200)!
        for (x, w, r, g, b) in [(0, 200, 1.0, 0.0, 0.0), (200, 200, 0, 0, 1), (396, 4, 1, 1, 1)] as [(Int, Int, Double, Double, Double)] {
            c.setFillColor(CGColor(srgbRed: r, green: g, blue: b, alpha: 1))
            c.fill(CGRect(x: x, y: 0, width: w, height: 200))
        }
        return c.makeImage()!
    }()

    func testArtReadsTheGridAndItsNearestEdgeOutside() {
        let s = PlexampCoverSampler(cover)
        XCTAssertEqual(s.color(0.25, 0.5), 0xFFFF_0000)
        XCTAssertEqual(s.color(0.75, 0.5), 0xFF00_00FF)
        XCTAssertEqual(s.color(-3, 9), 0xFFFF_0000)
        // The last cell is 6.25 pixels wide, 4 of them the strip's: 64% white over blue.
        XCTAssertEqual(PlexampColor.channels(s.color(0.999, 0.5)).x, 0.64, accuracy: 0.01)
        XCTAssertEqual(s.color(7, 0.5), s.color(0.999, 0.5))
        XCTAssertEqual(PlexampCoverSampler(nil).color(0.5, 0.5), 0xFF00_0000)
    }

    func testArtAreaAveragesExactlyItsRectangle() {
        let s = PlexampCoverSampler(cover)
        XCTAssertEqual(s.area(0.998, 0.5, 0.004, 0.02), 0xFFFF_FFFF, "the strip alone")
        let half = PlexampColor.channels(s.area(0.5, 0.5, 0.5, 1))
        XCTAssertEqual(half.x, 0.5, accuracy: 0.01); XCTAssertEqual(half.z, 0.5, accuracy: 0.01)
        // 10 pixels wide and a quarter of a pixel into the blue: a pixel partly covered counts by its share.
        let partly = PlexampColor.channels(s.area(195.25 / 400, 0.5, 0.025, 0.1))
        XCTAssertEqual(partly.z, 0.025, accuracy: 0.005)
        XCTAssertEqual(s.area(0, 0.5, 0.5, 1), 0xFFFF_0000, "clipped to the cover, taking nothing from outside it")
        XCTAssertEqual(s.area(3, 0.5, 0.2, 0.2), 0xFFFF_FFFF, "wholly outside: the nearest edge")
        XCTAssertEqual(PlexampColor.channels(s.area(0.5, 0.5, 0, 0)).x, 0.5, accuracy: 0.01, "a point, between its nearest pixels")
        XCTAssertEqual(s.area(.nan, .infinity, .nan, 1e300) >> 24, 0xFF)
    }

    /// The two in a skin's program, from the cover the stage shows.
    func testAProgramReadsTheCover() throws {
        let json: [String: Any] = ["format": 0, "name": "Art", "root": ["type": "box", "style": ["flex": 1]],
                                   "program": "out color a, b;\nvoid main() { a = skin.art(0.1, 0.5); b = skin.artArea(0.998, 0.5, 0.004, 0.02); }"]
        let skin = try PlexampSkin(package: PlexampSkinPackage(url: URL(fileURLWithPath: "/art.json"), name: "Art", json: json, root: nil))
        let stage = PlexampSkinStage(skin: skin, shaders: nil)
        stage.content.cover = cover
        _ = stage.frame(window: CGSize(width: 100, height: 100), pixelRatio: 1)
        XCTAssertEqual(stage.machine["a"], .color(0xFFFF_0000))
        XCTAssertEqual(stage.machine["b"], .color(0xFFFF_FFFF))
    }
}
