import XCTest
@testable import NullPlayer

/// TEXT.BMP on a skin's list background: the font's own background goes where it would show as a box,
/// and every other skin's sheet is left alone.
final class SkinTextLetteringTests: XCTestCase {
    private typealias RGB = [UInt8]
    private let olive: RGB = [110, 108, 87], gray: RGB = [42, 42, 42], light: RGB = [181, 181, 181]

    /// A TEXT.BMP-sized sheet filled with `background`: `letter` at (1, 1) of the `A` cell, `extra` elsewhere.
    private func sheet(background: RGB, letter: RGB, alpha: UInt8 = 255, extra: [(x: Int, y: Int, rgb: RGB)] = []) -> CGImage {
        var bytes = [UInt8](repeating: 0, count: 155 * 18 * 4)
        for i in 0..<155 * 18 { bytes.replaceSubrange(i * 4..<i * 4 + 4, with: alpha == 0 ? [0, 0, 0, 0] : background + [alpha]) }
        for p in [(x: 1, y: 1, rgb: letter)] + extra {
            bytes.replaceSubrange((p.y * 155 + p.x) * 4..<(p.y * 155 + p.x) * 4 + 4, with: p.rgb + [255])
        }
        return CGImage(width: 155, height: 18, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 155 * 4,
                       space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: CGDataProvider(data: Data(bytes) as CFData)!, decode: nil, shouldInterpolate: false,
                       intent: .defaultIntent)!
    }

    private func color(_ rgb: RGB) -> NSColor {
        NSColor(deviceRed: CGFloat(rgb[0]) / 255, green: CGFloat(rgb[1]) / 255, blue: CGFloat(rgb[2]) / 255, alpha: 1)
    }

    private func lettering(_ sheet: CGImage, on background: RGB, tint: NSColor? = nil, fallback: RGB = [255, 0, 0]) -> CGImage? {
        SkinElements.TextFont.lettering(of: sheet, on: color(background), tint: tint, fallbacks: [color(fallback)])
    }

    /// The premultiplied RGBA of the pixel at (x, y), from the top left.
    private func pixel(_ image: CGImage?, _ x: Int, _ y: Int) throws -> [UInt8] {
        let image = try XCTUnwrap(image)
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = try XCTUnwrap(CGContext(data: &bytes, width: image.width, height: image.height, bitsPerComponent: 8,
                                              bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return Array(bytes[(y * image.width + x) * 4..<(y * image.width + x) * 4 + 4])
    }

    /// Militarized: light gray lettering on dark gray, over an olive list.
    func testAVisibleFontBackgroundGoesAndTheLettersKeepTheirColour() throws {
        let image = lettering(sheet(background: gray, letter: light), on: olive)
        XCTAssertEqual(try pixel(image, 0, 0), [0, 0, 0, 0])
        XCTAssertEqual(try pixel(image, 1, 1), light + [255])
    }

    func testAFontWithNoVisibleBoxIsLeftAsAuthored() {
        XCTAssertNil(lettering(sheet(background: olive, letter: light), on: olive))
        XCTAssertNil(lettering(sheet(background: [100, 100, 80], letter: light), on: olive), "too close to see")
        XCTAssertNil(lettering(sheet(background: gray, letter: light, alpha: 0), on: olive), "already transparent")
    }

    /// A patterned space cell can't be told from the lettering, so nothing is removed.
    func testAPatternedFontBackgroundIsLeftAsAuthored() {
        XCTAssertNil(lettering(sheet(background: gray, letter: light, extra: [(147, 3, [60, 60, 60])]), on: olive))
    }

    /// Yufo06: black lettering on yellow, over a black list, would vanish with its box.
    func testLettersThatNeedTheirBoxTakeTheListsColour() throws {
        let image = lettering(sheet(background: [191, 191, 0], letter: [0, 0, 0]), on: [0, 0, 0], fallback: [200, 180, 0])
        XCTAssertEqual(try pixel(image, 0, 0), [0, 0, 0, 0])
        XCTAssertEqual(try pixel(image, 1, 1), [200, 180, 0, 255])
    }

    func testATintColoursTheLetters() throws {
        let image = lettering(sheet(background: gray, letter: light), on: olive, tint: .white)
        XCTAssertEqual(try pixel(image, 1, 1), [255, 255, 255, 255])
    }

    /// A shaded edge halfway to the background becomes half coverage, not a dark fringe.
    func testAShadedEdgeBlendsIntoTheList() throws {
        let image = lettering(sheet(background: [0, 0, 0], letter: [200, 200, 200], extra: [(2, 1, [100, 100, 100])]), on: olive)
        XCTAssertEqual(try pixel(image, 2, 1), [100, 100, 100, 128])
    }
}
