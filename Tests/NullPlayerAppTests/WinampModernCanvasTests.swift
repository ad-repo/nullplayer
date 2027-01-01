import CoreGraphics
import XCTest
@testable import NullPlayer

/// The `.wal` window's canvas: a partial frame lands exactly where a whole one would, and a frame
/// reports an outline only when it changed the canvas's alpha.
final class WinampModernCanvasTests: XCTestCase {
    private let width = 40, height = 30
    private let space = CGColorSpace(name: CGColorSpace.sRGB)!

    /// A scene of solid rects, recorded in pixels.
    private func scene(_ rects: [(CGRect, CGColor)]) -> WasabiDrawList {
        let list = WasabiDrawList(ctm: .identity, clip: CGRect(x: 0, y: 0, width: width, height: height))
        for (rect, color) in rects {
            list.setFillColor(color)
            list.fill(rect)
        }
        return list
    }

    private func job(_ scene: WasabiDrawList, rects: [CGRect]? = nil, width: Int? = nil) -> WinampModernCanvas.Job {
        let width = width ?? self.width
        return WinampModernCanvas.Job(
            pixelWidth: width, pixelHeight: height, colorSpace: space, scale: 1,
            rects: rects ?? [CGRect(x: 0, y: 0, width: width, height: height)],
            scene: scene, chrome: nil, promotesAlpha: false)
    }

    private func bytes(_ image: CGImage) -> [UInt8] {
        let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                                bytesPerRow: image.width * 4, space: space,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let data = context.data!.assumingMemoryBound(to: UInt8.self)
        return Array(UnsafeBufferPointer(start: data, count: image.width * image.height * 4))
    }

    private let red = CGColor(red: 1, green: 0, blue: 0, alpha: 1)
    private let blue = CGColor(red: 0, green: 0, blue: 1, alpha: 1)

    func testAPartialFrameMatchesAWholeOne() throws {
        let before = scene([(CGRect(x: 0, y: 0, width: 40, height: 30), red)])
        let after = scene([(CGRect(x: 0, y: 0, width: 40, height: 30), red),
                           (CGRect(x: 10, y: 10, width: 8, height: 6), blue)])
        let partial = WinampModernCanvas()
        _ = partial.render(job(before))
        let patched = try XCTUnwrap(partial.render(job(after, rects: [CGRect(x: 8, y: 8, width: 12, height: 10)])))
        let whole = try XCTUnwrap(WinampModernCanvas().render(job(after)))
        XCTAssertEqual(bytes(patched.picture), bytes(whole.picture))
    }

    func testAFrameThatKeepsTheAlphaReportsNoOutline() throws {
        let canvas = WinampModernCanvas()
        let first = try XCTUnwrap(canvas.render(job(scene([(CGRect(x: 5, y: 5, width: 20, height: 10), red)]))))
        XCTAssertNotNil(first.outline, "a new canvas's first frame changes its alpha")
        // A recolour inside the same shape: a readout tick.
        let recolour = try XCTUnwrap(canvas.render(job(scene([(CGRect(x: 5, y: 5, width: 20, height: 10), blue)]),
                                                       rects: [CGRect(x: 5, y: 5, width: 20, height: 10)])))
        XCTAssertNil(recolour.outline)
    }

    func testAFrameThatMovesTheShapeReportsTheOutline() throws {
        let canvas = WinampModernCanvas()
        _ = canvas.render(job(scene([(CGRect(x: 5, y: 5, width: 20, height: 10), red)])))
        let grown = try XCTUnwrap(canvas.render(job(scene([(CGRect(x: 5, y: 5, width: 30, height: 10), red)]),
                                                    rects: [CGRect(x: 25, y: 5, width: 10, height: 10)])))
        let outline = try XCTUnwrap(grown.outline)
        XCTAssertEqual(outline.width, width)
        XCTAssertEqual(outline.height, height)
    }

    func testANewSizeIsAFreshCanvas() {
        let canvas = WinampModernCanvas()
        XCTAssertTrue(canvas.isFresh(pixelWidth: width, pixelHeight: height, colorSpace: space))
        _ = canvas.render(job(scene([])))
        XCTAssertFalse(canvas.isFresh(pixelWidth: width, pixelHeight: height, colorSpace: space))
        XCTAssertTrue(canvas.isFresh(pixelWidth: width + 1, pixelHeight: height, colorSpace: space))
        XCTAssertTrue(canvas.isFresh(pixelWidth: width, pixelHeight: height,
                                     colorSpace: CGColorSpace(name: CGColorSpace.displayP3)!))
    }

    /// A bitmap matched once into the canvas's space draws the pixels CoreGraphics' own per-draw
    /// matching does: stretched, tiled, translucent, and on the frame that reuses it.
    func testAMatchedBitmapDrawsAsCoreGraphicsMatchesIt() throws {
        let display = CGColorSpace(name: CGColorSpace.displayP3)!
        var pixels = [UInt8](repeating: 0, count: 7 * 5 * 4)
        for i in 0..<(7 * 5) {
            let a = UInt8(i * 7 % 256)
            pixels[i * 4 + 3] = a
            for c in 0..<3 { pixels[i * 4 + c] = UInt8((i * (37 + c * 29)) % (Int(a) + 1)) }
        }
        let sprite = try XCTUnwrap(CGContext(data: &pixels, width: 7, height: 5, bitsPerComponent: 8,
                                             bytesPerRow: 28, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage())
        let list = scene([(CGRect(x: 0, y: 0, width: 40, height: 30), CGColor(red: 0.2, green: 0.6, blue: 0.4, alpha: 1))])
        list.draw(sprite, in: CGRect(x: 2, y: 2, width: 7, height: 5))
        list.draw(sprite, in: CGRect(x: 12, y: 3, width: 19, height: 11))
        list.saveGState()
        list.clip(to: CGRect(x: 0, y: 18, width: 40, height: 12))
        list.draw(sprite, in: CGRect(x: 0, y: 18, width: 7, height: 5), byTiling: true)
        list.restoreGState()

        let reference = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                                bytesPerRow: 0, space: display,
                                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        list.replay(into: reference)
        let expected = bytes(try XCTUnwrap(reference.makeImage()))

        let canvas = WinampModernCanvas()
        let job = WinampModernCanvas.Job(pixelWidth: width, pixelHeight: height, colorSpace: display, scale: 1,
                                         rects: [CGRect(x: 0, y: 0, width: width, height: height)],
                                         scene: list, chrome: nil, promotesAlpha: false)
        XCTAssertEqual(bytes(try XCTUnwrap(canvas.render(job)).picture), expected)
        XCTAssertEqual(bytes(try XCTUnwrap(canvas.render(job)).picture), expected, "the kept copy")
    }

    /// A positive gamma amount leaves a soft edge brighter than its alpha, as Winamp 5.9.2 draws it. The
    /// window's canvas is in the display's space, and converting the bitmap into it clipped the edge to
    /// its alpha: 64,34,7 on Display P3. Drawn 1:1 and stretched.
    func testASoftEdgeBrighterThanItsAlphaSurvivesAWideGamutCanvas() throws {
        var pixels: [UInt8] = [50, 30, 10, 64, 50, 30, 10, 64]
        let source = try XCTUnwrap(CGContext(data: &pixels, width: 2, height: 1, bitsPerComponent: 8, bytesPerRow: 8,
                                             space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?
            .makeImage())
        let themed = WasabiGammaTransform(value: "4000,510,-4000", gray: nil, boost: nil).apply(to: source)
        let list = scene([(CGRect(x: 0, y: 0, width: 40, height: 30), CGColor(red: 0, green: 0, blue: 0, alpha: 1))])
        list.draw(themed, in: CGRect(x: 0, y: 29, width: 2, height: 1))
        list.draw(themed, in: CGRect(x: 10, y: 0, width: 20, height: 20))
        let job = WinampModernCanvas.Job(pixelWidth: width, pixelHeight: height,
                                         colorSpace: try XCTUnwrap(CGColorSpace(name: CGColorSpace.displayP3)), scale: 1,
                                         rects: [CGRect(x: 0, y: 0, width: width, height: height)],
                                         scene: list, chrome: nil, promotesAlpha: false)
        let drawn = bytes(try XCTUnwrap(WinampModernCanvas().render(job)).picture)
        for (x, y) in [(0, 0), (20, 20)] {
            let offset = (y * width + x) * 4
            for (channel, expected) in [98, 33, 0].enumerated() {
                XCTAssertEqual(Int(drawn[offset + channel]), expected, accuracy: 1, "channel \(channel) at \(x),\(y)")
            }
        }
    }

    /// A soft edge that stays under its alpha converts the same beside one that does not.
    func testAnOvershootingPixelDoesNotChangeItsNeighboursColour() throws {
        let wide = try XCTUnwrap(CGColorSpace(name: CGColorSpace.displayP3))
        func image(_ first: [UInt8]) throws -> CGImage {
            let provider = try XCTUnwrap(CGDataProvider(data: Data(first + [0, 64, 0, 64]) as CFData))
            return try XCTUnwrap(CGImage(width: 2, height: 1, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 8,
                                         space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                         provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
        }
        func stored(_ picture: CGImage) throws -> [UInt8] {
            let context = try XCTUnwrap(CGContext(data: nil, width: 2, height: 1, bitsPerComponent: 8, bytesPerRow: 8,
                                                  space: wide, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.setBlendMode(.copy)
            context.draw(picture, in: CGRect(x: 0, y: 0, width: 2, height: 1))
            return Array(UnsafeBufferPointer(start: try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self), count: 8))
        }
        let plain = try image([39, 33, 0, 64])
        XCTAssertNil(plain.overshootMatched(into: wide))
        let matched = try XCTUnwrap(image([98, 33, 0, 64]).overshootMatched(into: wide))
        let bytes = try XCTUnwrap(matched.dataProvider?.data as Data?)
        XCTAssertGreaterThan(bytes[0], 64, "the bright edge is kept")
        XCTAssertEqual(Array(bytes[4..<8]), Array(try stored(plain)[4..<8]))
    }

    /// B323, Bubble_Tea_-_Updated: a `<vis>` wider than the art under it drew its bars outside the
    /// cup, because on a region window every painted pixel is window. It keeps only the pixels that
    /// land inside the region the rest of the scene forms.
    func testARegionExcludedStepNeverExtendsTheRegion() throws {
        let list = scene([(CGRect(x: 0, y: 0, width: 20, height: 30), red)])
        list.recordingRegionExcluded {
            list.setFillColor(blue)
            list.fill(CGRect(x: 10, y: 0, width: 20, height: 30))
        }
        let canvas = WinampModernCanvas()
        let job = WinampModernCanvas.Job(pixelWidth: width, pixelHeight: height, colorSpace: space, scale: 1,
                                         rects: [CGRect(x: 0, y: 0, width: width, height: height)],
                                         scene: list, chrome: nil, promotesAlpha: true)
        let pixels = bytes(try XCTUnwrap(canvas.render(job)).picture)
        func pixel(_ x: Int, _ y: Int) -> [UInt8] { Array(pixels[(y * width + x) * 4..<(y * width + x) * 4 + 4]) }
        XCTAssertEqual(pixel(15, 10)[3], 255, "over the art: drawn")
        XCTAssertGreaterThan(pixel(15, 10)[2], 200)
        XCTAssertEqual(pixel(25, 10), [0, 0, 0, 0], "past the art: not window")
    }

    /// LiquidStar, 2026-11-10: a click in the see-through star at the centre of its body went to the
    /// app behind. A transparent pixel the window's edge cannot reach is a hole and catches the press;
    /// one the edge reaches is outside the window and does not.
    func testOnlyEnclosedTransparencyIsAHole() {
        // 5x5, top row first: an opaque ring around one transparent pixel, transparent border column.
        let rows: [[UInt8]] = [
            [0, 255, 255, 255, 0],
            [0, 255, 0, 255, 0],
            [0, 255, 255, 255, 0],
            [0, 0, 0, 0, 0],
            [0, 0, 0, 0, 0],
        ]
        let holes = WinampModernHoles(alpha: rows.flatMap { $0 }, width: 5, height: 5)
        XCTAssertFalse(holes.isEmpty)
        XCTAssertNotNil(holes.backing)
        XCTAssertTrue(holes.contains(x: 2, y: 3), "the enclosed pixel (bottom-left origin)")
        XCTAssertFalse(holes.contains(x: 0, y: 3), "transparent but reached from the edge")
        XCTAssertFalse(holes.contains(x: 1, y: 3), "opaque")

        let open = WinampModernHoles(alpha: [0, 255, 0, 0, 255, 0], width: 3, height: 2)
        XCTAssertTrue(open.isEmpty)
        XCTAssertNil(open.backing)
    }

    /// ipamp14, 2026-11-10: its script-made `cont.clear.ml` frame lies over the Media Library window,
    /// and its see-through client is how the library shows and takes clicks. Such a window backs no hole.
    func testAWindowThatBacksNoHolesReportsNone() throws {
        // A red ring around a transparent 4x4 centre.
        let red = CGColor(red: 1, green: 0, blue: 0, alpha: 1)
        let scene = scene([(CGRect(x: 0, y: 0, width: width, height: 5), red),
                           (CGRect(x: 0, y: 9, width: width, height: height - 9), red),
                           (CGRect(x: 0, y: 5, width: 5, height: 4), red),
                           (CGRect(x: 9, y: 5, width: width - 9, height: 4), red)])
        var overlay = job(scene)
        overlay.backsHoles = false
        let frame = try XCTUnwrap(WinampModernCanvas().render(overlay))
        XCTAssertNotNil(frame.outline)
        XCTAssertNil(frame.holes)
        XCTAssertEqual(try XCTUnwrap(WinampModernCanvas().render(job(scene))).holes?.isEmpty, false)
    }

    /// B456's hole cache reuses the last holes for an outline that changes again within the interval;
    /// the reused frame says so, and the view's trailing frame re-finds them once the outline settles.
    func testReusedHolesAreSettledByTheNextFrameAfterTheInterval() throws {
        let ring = [(CGRect(x: 0, y: 0, width: width, height: 5), red),
                    (CGRect(x: 0, y: 9, width: width, height: height - 9), red),
                    (CGRect(x: 0, y: 5, width: 5, height: 4), red),
                    (CGRect(x: 9, y: 5, width: width - 9, height: 4), red)]
        let canvas = WinampModernCanvas()
        let first = try XCTUnwrap(canvas.render(job(scene(ring))))
        XCTAssertEqual(first.holes?.isEmpty, false)
        XCTAssertFalse(first.holesOwed)
        // The hole fills in at once: inside the interval, so the old holes are reused and owed.
        let hole = CGRect(x: 5, y: 5, width: 4, height: 4)
        let filled = try XCTUnwrap(canvas.render(job(scene(ring + [(hole, red)]), rects: [hole])))
        XCTAssertNotNil(filled.outline)
        XCTAssertEqual(filled.holes?.isEmpty, false, "reused from the frame before")
        XCTAssertTrue(filled.holesOwed)
        // An unchanged frame still inside the interval (a settle timer that fired early) stays owed,
        // so the view asks again.
        let corner = CGRect(x: 0, y: 0, width: 1, height: 1)
        let early = try XCTUnwrap(canvas.render(job(scene(ring + [(hole, red)]), rects: [corner])))
        XCTAssertNil(early.outline)
        XCTAssertTrue(early.holesOwed)
        // Nothing changes after that; the trailing frame past the interval settles them.
        Thread.sleep(forTimeInterval: WinampModernCanvas.holesInterval + 0.05)
        let settled = try XCTUnwrap(canvas.render(job(scene(ring + [(hole, red)]), rects: [corner])))
        XCTAssertEqual(settled.holes?.isEmpty, true)
        XCTAssertFalse(settled.holesOwed)
    }
}
