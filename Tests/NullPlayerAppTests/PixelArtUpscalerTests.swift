import XCTest
import CoreGraphics
import AppKit
@testable import NullPlayer

final class PixelArtUpscalerTests: XCTestCase {

    /// A width×height opaque image whose pixel (x, y) is `color(x, y)` (RGB, top row first).
    private func image(_ width: Int, _ height: Int, _ color: (Int, Int) -> (UInt8, UInt8, UInt8)) -> CGImage {
        var bytes = [UInt8]()
        for y in 0..<height {
            for x in 0..<width {
                let (r, g, b) = color(x, y)
                bytes += [r, g, b, 255]
            }
        }
        let provider = CGDataProvider(data: Data(bytes) as CFData)!
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    }

    private func pixels(_ image: CGImage) -> [UInt32] {
        var out = [UInt32](repeating: 0, count: image.width * image.height)
        out.withUnsafeMutableBytes { buffer in
            let context = CGContext(data: buffer.baseAddress, width: image.width, height: image.height,
                                    bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                    space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                                        | CGBitmapInfo.byteOrder32Little.rawValue)!
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        return out
    }

    func testEachPassDoublesTheSize() throws {
        let source = image(5, 3) { _, _ in (10, 20, 30) }
        let twice = try XCTUnwrap(PixelArtUpscaler.upscale(source, passes: 2))
        XCTAssertEqual(twice.width, 20)
        XCTAssertEqual(twice.height, 12)
    }

    func testAFlatImageStaysFlat() throws {
        let source = image(4, 4) { _, _ in (200, 100, 50) }
        let out = try XCTUnwrap(PixelArtUpscaler.upscale(source, passes: 1))
        XCTAssertEqual(Set(pixels(out)).count, 1)
    }

    /// A staircase diagonal gets in-between colours (that is the smoothing); nearest-neighbour
    /// magnification would only ever repeat the two source colours.
    func testADiagonalEdgeIsBlended() throws {
        let source = image(8, 8) { x, y in x > y ? (255, 255, 255) : (0, 0, 0) }
        let out = try XCTUnwrap(PixelArtUpscaler.upscale(source, passes: 1))
        XCTAssertGreaterThan(Set(pixels(out)).count, 2)
    }

    // MARK: - PixelArtSmoothing

    func testPassesAreTheLeastThatCoverTheDrawnSize() {
        XCTAssertEqual([1, 2, 2.5, 4, 5, 10].map { PixelArtSmoothing.passes(for: $0) }, [1, 1, 2, 2, 3, 3])
    }

    func testASpriteIsCutMagnifiedAndCached() throws {
        let sheet = image(10, 6) { x, _ in x < 5 ? (255, 0, 0) : (0, 0, 255) }
        let rect = CGRect(x: 5, y: 0, width: 5, height: 3)
        let sprite = try XCTUnwrap(PixelArtSmoothing.magnified(sheet, rect: rect, devicePixelsPerPixel: 3))
        XCTAssertEqual(sprite.width, 20)
        XCTAssertEqual(sprite.height, 12)
        XCTAssertEqual(Set(pixels(sprite)).count, 1, "only the cut sprite's pixels, no neighbour bleed")
        XCTAssertTrue(PixelArtSmoothing.magnified(sheet, rect: rect, devicePixelsPerPixel: 3) === sprite)
        XCTAssertFalse(PixelArtSmoothing.magnified(sheet, rect: rect, devicePixelsPerPixel: 6) === sprite,
                       "another pass count is another entry")
    }

    /// `SkinRenderer` keys a sheet's sprites by the bitmap its `NSImage` hands back, so that must be
    /// the same instance every draw: a loaded sheet is an `NSImage(cgImage:)` (`BMPParser`).
    func testASheetHandsBackTheSameBitmapEveryTime() {
        let bitmap = image(4, 4) { _, _ in (0, 0, 0) }
        let sheet = NSImage(cgImage: bitmap, size: NSSize(width: 4, height: 4))
        XCTAssertTrue(sheet.cgImage(forProposedRect: nil, context: nil, hints: nil)
                      === sheet.cgImage(forProposedRect: nil, context: nil, hints: nil))
    }

    func testARectPastTheImageIsNotMagnified() {
        let sheet = image(4, 4) { _, _ in (0, 0, 0) }
        XCTAssertNil(PixelArtSmoothing.magnified(sheet, rect: CGRect(x: 2, y: 2, width: 4, height: 4),
                                                 devicePixelsPerPixel: 2))
    }
}
