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

    /// The edge decisions read the real colours: a red-on-black staircase is smoothed exactly as a
    /// white-on-black one is (any two colours this far apart are "different" to xBR alike), so the
    /// red channel blends in the same places by the same amounts. Read with the wrong byte order, red
    /// and black come out the same colour and the staircase is blended differently.
    func testTheEdgeDecisionsReadRedGreenAndBlue() throws {
        func staircase(_ ink: (UInt8, UInt8, UInt8)) throws -> [UInt32] {
            let source = image(8, 8) { x, y in x > y / 2 ? ink : (0, 0, 0) }
            return pixels(try XCTUnwrap(PixelArtUpscaler.upscale(source, passes: 1)))
        }
        // `pixels` reads 0xRRGGBBAA; the red channel is the top byte.
        let red = try staircase((255, 0, 0)).map { $0 >> 24 }
        let white = try staircase((255, 255, 255)).map { $0 >> 24 }
        XCTAssertEqual(red, white)
        XCTAssertGreaterThan(Set(white).count, 2, "the staircase is blended, not only repeated")
    }

    /// The output matches FFmpeg's `xbr=2` (the reference below, generated with
    /// `ffmpeg -i in.png -vf xbr=2 out.png`) in every channel, on a staircase whose colours sit near
    /// xBR's "same colour" threshold: with red and blue, or green and blue, swapped in the colour
    /// distance, the blends at the bottom come out different.
    func testAStaircaseMatchesFFmpegXBR() throws {
        let black: (UInt8, UInt8, UInt8) = (0, 0, 0), blue: (UInt8, UInt8, UInt8) = (0, 0, 190)
        let green: (UInt8, UInt8, UInt8) = (0, 120, 0)
        let source = image(8, 8) { x, y in x > y / 2 ? blue : (x + y > 9 ? green : black) }
        let palette: [Character: (UInt8, UInt8, UInt8)] = [
            ".": black, "B": blue, "b": (0, 0, 142), "d": (0, 0, 47), "g": (0, 60, 0), "G": green,
        ]
        let reference = [
            "..BBBBBBBBBBBBBB",
            "..BBBBBBBBBBBBBB",
            "..bBBBBBBBBBBBBB",
            "..dBBBBBBBBBBBBB",
            "...bBBBBBBBBBBBB",
            "...dBBBBBBBBBBBB",
            "....bBBBBBBBBBBB",
            "....dBBBBBBBBBBB",
            ".....bBBBBBBBBBB",
            ".....dBBBBBBBBBB",
            "......bBBBBBBBBB",
            "......dBBBBBBBBB",
            ".......bBBBBBBBB",
            ".......dBBBBBBBB",
            "......ggBBBBBBBB",
            "......GGBBBBBBBB",
        ]
        // `pixels` reads 0xRRGGBBAA.
        let expected = reference.joined().map { key -> UInt32 in
            let (r, g, b) = palette[key]!
            return UInt32(r) << 24 | UInt32(g) << 16 | UInt32(b) << 8 | 0xFF
        }
        XCTAssertEqual(pixels(try XCTUnwrap(PixelArtUpscaler.upscale(source, passes: 1))), expected)
    }

    // MARK: - PixelArtSmoothing

    func testPassesAreTheLeastThatCoverTheDrawnSize() {
        XCTAssertEqual([1, 2, 2.5, 4, 5, 10].map { PixelArtSmoothing.passes(for: $0) }, [1, 1, 2, 2, 3, 3])
    }

    func testASpriteIsCutMagnifiedAndCached() throws {
        let sheet = image(10, 6) { x, _ in x < 5 ? (255, 0, 0) : (0, 0, 255) }
        let rect = CGRect(x: 5, y: 0, width: 5, height: 3)
        let sprite = try XCTUnwrap(PixelArtSmoothing.magnifiedNow(sheet, rect: rect, devicePixelsPerPixel: 3))
        XCTAssertEqual(sprite.width, 20)
        XCTAssertEqual(sprite.height, 12)
        XCTAssertEqual(Set(pixels(sprite)).count, 1, "only the cut sprite's pixels, no neighbour bleed")
        XCTAssertTrue(PixelArtSmoothing.magnified(sheet, rect: rect, devicePixelsPerPixel: 3) === sprite,
                      "a draw finds it")
        XCTAssertFalse(PixelArtSmoothing.magnifiedNow(sheet, rect: rect, devicePixelsPerPixel: 6) === sprite,
                       "another pass count is another entry")
    }

    /// Runs `ask`, which must ask for a copy not cached yet, and waits until every copy has landed.
    private func landing(_ ask: () throws -> Void) rethrows {
        let landed = expectation(forNotification: PixelArtSmoothing.didMagnifyNotification, object: nil)
        try ask()
        wait(for: [landed], timeout: 10)
    }

    /// A draw never waits for xBR: it gets nothing (and draws as authored), and is told when to draw again.
    func testADrawIsAnsweredBeforeTheCopyIsMade() throws {
        let sheet = image(40, 40) { x, y in x > y ? (255, 0, 0) : (0, 0, 255) }
        landing {
            XCTAssertNil(PixelArtSmoothing.magnified(sheet, devicePixelsPerPixel: 2))
            // Asked for once more: still nothing, or the copy if it has landed already.
            _ = PixelArtSmoothing.magnified(sheet, devicePixelsPerPixel: 2)
        }
        let small = try XCTUnwrap(PixelArtSmoothing.magnified(sheet, devicePixelsPerPixel: 2))
        XCTAssertEqual(small.width, 80)
        XCTAssertEqual(pixels(small), pixels(try XCTUnwrap(PixelArtUpscaler.upscale(sheet, passes: 1))))

        landing {
            XCTAssertTrue(PixelArtSmoothing.magnified(sheet, devicePixelsPerPixel: 6) === small,
                          "a resize into the next pass count keeps the copy it has meanwhile")
        }
        XCTAssertEqual(PixelArtSmoothing.magnified(sheet, devicePixelsPerPixel: 6)?.width, 320)
    }

    /// The copies go when the option is turned off or a family it does not serve takes over.
    func testReleasedCopiesAreMadeAgain() throws {
        let sheet = image(20, 20) { x, y in x > y ? (255, 0, 0) : (0, 0, 255) }
        landing { _ = PixelArtSmoothing.magnified(sheet, devicePixelsPerPixel: 2) }
        XCTAssertNotNil(PixelArtSmoothing.magnified(sheet, devicePixelsPerPixel: 2))
        PixelArtSmoothing.releaseCopies()
        landing { XCTAssertNil(PixelArtSmoothing.magnified(sheet, devicePixelsPerPixel: 2)) }
        XCTAssertNotNil(PixelArtSmoothing.magnified(sheet, devicePixelsPerPixel: 2))
    }

    /// A view that drew without its copy draws again once the copy is there; no other does.
    func testOnlyTheViewThatDrewWithoutACopyDrawsAgain() throws {
        final class View: NSView {
            var sheet: CGImage?
            var drawn = 0
            override func draw(_ dirtyRect: NSRect) {
                drawn += 1
                if let sheet { _ = PixelArtSmoothing.magnified(sheet, devicePixelsPerPixel: 2) }
            }
        }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 20, height: 10), styleMask: .borderless,
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let asking = View(frame: NSRect(x: 0, y: 0, width: 10, height: 10))
        let other = View(frame: NSRect(x: 10, y: 0, width: 10, height: 10))
        asking.sheet = image(30, 30) { x, y in x > y ? (0, 255, 0) : (0, 0, 0) }
        [asking, other].forEach { window.contentView?.addSubview($0) }
        landing { [asking, other].forEach { $0.display() } }
        window.displayIfNeeded()
        XCTAssertEqual([asking.drawn, other.drawn], [2, 1])
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
        window.displayIfNeeded()
        XCTAssertEqual([asking.drawn, other.drawn], [2, 1], "it found the copy, and asked for nothing more")
    }

    /// What is drawn together fits the cache at every pass count at once; otherwise each redraw would
    /// evict, and so magnify again, what the last one drew. The face with the most artwork in Panic's
    /// archive (Escher∆) has about 5.2 million pixels, 1.3 GB at 8x.
    func testArtworkDrawnTogetherFitsTheCache() {
        for setPixels in [250_000, 700_000, 2_000_000, 5_200_000, 40_000_000] {
            let used = Set([2, 4, 6].map {
                PixelArtSmoothing.passes(for: $0, width: 345, height: 423, setPixels: setPixels)
            }).subtracting([0])
            XCTAssertLessThanOrEqual(used.reduce(0) { $0 + (setPixels * 4) << (2 * $1) }, 256 << 20, "\(setPixels)")
        }
        XCTAssertEqual(PixelArtSmoothing.passes(for: 6, width: 345, height: 423, setPixels: 700_000), 3)
        XCTAssertEqual(PixelArtSmoothing.passes(for: 6, width: 345, height: 423, setPixels: 5_200_000), 1)
    }

    /// `SkinRenderer` keys a sheet's sprites by the bitmap its `NSImage` hands back, so that must be
    /// the same instance every draw: a loaded sheet is an `NSImage(cgImage:)` (`BMPParser`).
    func testASheetHandsBackTheSameBitmapEveryTime() {
        let bitmap = image(4, 4) { _, _ in (0, 0, 0) }
        let sheet = NSImage(cgImage: bitmap, size: NSSize(width: 4, height: 4))
        XCTAssertTrue(sheet.cgImage(forProposedRect: nil, context: nil, hints: nil)
                      === sheet.cgImage(forProposedRect: nil, context: nil, hints: nil))
    }

    /// A large image gets fewer passes, down to none: a 1100×1100 Audion face at 300% on a Retina
    /// display would otherwise ask for an 8800×8800 copy (310 MB) plus the upscaler's working memory.
    func testALargeImageIsMagnifiedLessOrNotAtAll() throws {
        XCTAssertEqual(PixelArtSmoothing.passes(for: 6, width: 275, height: 116), 3, "a classic sheet")
        XCTAssertEqual(PixelArtSmoothing.passes(for: 6, width: 1100, height: 1100), 1)
        XCTAssertEqual(PixelArtSmoothing.passes(for: 2, width: 4096, height: 4096), 0)

        let context = try XCTUnwrap(CGContext(data: nil, width: 4096, height: 4096, bitsPerComponent: 8,
                                              bytesPerRow: 4096 * 4, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let huge = try XCTUnwrap(context.makeImage())
        XCTAssertNil(PixelArtSmoothing.magnified(huge, devicePixelsPerPixel: 6),
                     "drawn as authored instead")
    }

    /// The white text sheet (selected Library tabs, the compact footer's active label) and the list
    /// background's sheets are smoothed as the green one is, not left as nearest-neighbour pixels beside it.
    func testEverySkinTextSheetIsSmoothed() throws {
        // A TEXT.BMP whose every cell but the space holds a green staircase, the edge xBR smooths.
        let sheet = image(155, 18) { x, y in x % 5 > y % 6 && !(x / 5 == 29 && y < 6) ? (0, 255, 0) : (0, 0, 0) }
        let base = SkinLoader.shared.loadDefault()
        let skin = Skin(main: nil, cbuttons: nil, monoster: nil, numbers: nil, numsEx: nil, playpaus: nil,
                        posbar: nil, shufrep: nil, text: NSImage(cgImage: sheet, size: NSSize(width: 155, height: 18)),
                        titlebar: nil, volume: nil, balance: nil, eqmain: nil, eqEx: nil, pledit: nil, gen: nil, genFont: nil,
                        libraryWindow: nil, nullPlayerLogo: nil, playlistColors: PlaylistColors(
                            normalText: .green, currentText: .white, normalBackground: .darkGray,
                            selectedBackground: .blue, font: .systemFont(ofSize: 8)),
                        visColors: base.visColors, regions: nil, cursors: [:])
        func drawn(white: Bool, on ground: SkinElements.TextFont.Ground, smooth: Bool) throws -> [UInt32] {
            let renderer = SkinRenderer(skin: skin, smoothPixelArt: smooth)
            let size = 3 * 5 * 4
            var out = [UInt32](repeating: 0, count: size * size)
            try out.withUnsafeMutableBytes { buffer in
                let context = try XCTUnwrap(CGContext(data: buffer.baseAddress, width: size, height: size,
                                                      bitsPerComponent: 8, bytesPerRow: size * 4,
                                                      space: CGColorSpaceCreateDeviceRGB(),
                                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                NSGraphicsContext.saveGraphicsState()
                defer { NSGraphicsContext.restoreGraphicsState() }
                NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
                context.scaleBy(x: 3, y: 3)
                renderer.drawSkinText("A", at: .zero, white: white, on: ground, in: context)
            }
            return out
        }
        func changed(white: Bool, on ground: SkinElements.TextFont.Ground) throws -> Int {
            let plain = try drawn(white: white, on: ground, smooth: false)
            XCTAssertTrue(plain.contains { $0 != 0 }, "the text drew")
            try landing { XCTAssertEqual(try drawn(white: white, on: ground, smooth: true), plain, "as authored until it is ready") }
            // One glyph, so that none lands before the next is drawn. Another renderer, as a view that makes one per draw has: it must find the same copies, or
            // every redraw would ask for new ones and be told to redraw again.
            return zip(plain, try drawn(white: white, on: ground, smooth: true)).filter { $0 != $1 }.count
        }
        for ground in [SkinElements.TextFont.Ground.marquee, .list] {
            XCTAssertGreaterThan(try changed(white: false, on: ground), 0, "green text is smoothed on the \(ground)")
        }
        XCTAssertGreaterThan(try changed(white: true, on: .list), 0, "and so is white, which the marquee has none of")
        XCTAssertNotNil(UnboxedTextSheets.sheets(for: skin, on: .list), "the list's sheets were the ones drawn")
    }

    func testARectPastTheImageIsNotMagnified() {
        let sheet = image(4, 4) { _, _ in (0, 0, 0) }
        XCTAssertNil(PixelArtSmoothing.magnified(sheet, rect: CGRect(x: 2, y: 2, width: 4, height: 4),
                                                 devicePixelsPerPixel: 2))
    }
}
