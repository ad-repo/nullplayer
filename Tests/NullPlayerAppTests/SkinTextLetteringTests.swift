import XCTest
@testable import NullPlayer

/// TEXT.BMP on a skin's list background: the font's own background goes where it would show as a box,
/// and every other skin's sheet is left alone.
final class SkinTextLetteringTests: XCTestCase {
    private typealias RGB = [UInt8]
    private let olive: RGB = [110, 108, 87], gray: RGB = [42, 42, 42], light: RGB = [181, 181, 181]

    /// A TEXT.BMP-sized sheet filled with `background`: `letter` at (1, 1) of the `A` cell, `extra` elsewhere.
    private func sheet(background: RGB, letter: RGB, alpha: UInt8 = 255, width: Int = 155, height: Int = 18,
                       extra: [(x: Int, y: Int, rgb: RGB)] = []) -> CGImage {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        for i in 0..<width * height { bytes.replaceSubrange(i * 4..<i * 4 + 4, with: alpha == 0 ? [0, 0, 0, 0] : background + [alpha]) }
        for p in [(x: 1, y: 1, rgb: letter)] + extra {
            bytes.replaceSubrange((p.y * width + p.x) * 4..<(p.y * width + p.x) * 4 + 4, with: p.rgb + [255])
        }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: CGDataProvider(data: Data(bytes) as CFData)!, decode: nil, shouldInterpolate: false,
                       intent: .defaultIntent)!
    }

    private func color(_ rgb: RGB) -> NSColor {
        NSColor(deviceRed: CGFloat(rgb[0]) / 255, green: CGFloat(rgb[1]) / 255, blue: CGFloat(rgb[2]) / 255, alpha: 1)
    }

    private func colors(on background: RGB, text: RGB = [255, 0, 0], current: RGB = [255, 0, 0]) -> PlaylistColors {
        PlaylistColors(normalText: color(text), currentText: color(current), normalBackground: color(background),
                       selectedBackground: .blue, font: .systemFont(ofSize: 8))
    }

    private func lettering(_ sheet: CGImage, on background: RGB, text: RGB = [255, 0, 0]) -> CGImage? {
        SkinElements.TextFont.lettering(of: sheet, on: colors(on: background, text: text))?.plain
    }

    private func skin(_ sheet: CGImage, _ colors: PlaylistColors) -> Skin {
        Skin(main: nil, cbuttons: nil, monoster: nil, numbers: nil, numsEx: nil, playpaus: nil, posbar: nil,
             shufrep: nil, text: NSImage(cgImage: sheet, size: .zero), titlebar: nil,
             volume: nil, balance: nil, eqmain: nil, eqEx: nil, pledit: nil, gen: nil, libraryWindow: nil,
             nullPlayerLogo: nil, playlistColors: colors, visColors: [], regions: nil, cursors: [:])
    }

    /// `A` as a new renderer of `skin` draws it, one pixel per point.
    private func drawnA(_ skin: Skin, white: Bool, on ground: SkinElements.TextFont.Ground) throws -> CGImage {
        let context = try XCTUnwrap(CGContext(data: nil, width: 5, height: 6, bitsPerComponent: 8, bytesPerRow: 20,
                                              space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        context.translateBy(x: 0, y: 6)
        context.scaleBy(x: 1, y: -1)
        SkinRenderer(skin: skin, smoothPixelArt: false).drawSkinText("A", at: .zero, white: white, on: ground, in: context)
        return try XCTUnwrap(context.makeImage())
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

    /// Classic Marantz's sheet is 155×74, and a skin's can be any size: only the cells are converted.
    func testOnlyTheCellsOfALargerSheetAreConverted() throws {
        let large = sheet(background: gray, letter: light, width: 400, height: 300)
        let image = lettering(large, on: olive)
        XCTAssertEqual(image?.width, 155)
        XCTAssertEqual(image?.height, 18)
        let drawn = try drawnA(skin(large, colors(on: olive)), white: false, on: .list)
        XCTAssertEqual(try pixel(drawn, 0, 0), [0, 0, 0, 0])
        XCTAssertEqual(try pixel(drawn, 1, 1), light + [255])
    }

    /// A patterned space cell can't be told from the lettering, so nothing is removed.
    func testAPatternedFontBackgroundIsLeftAsAuthored() {
        XCTAssertNil(lettering(sheet(background: gray, letter: light, extra: [(147, 3, [60, 60, 60])]), on: olive))
    }

    /// Yufo06: black lettering on yellow, over a black list, would vanish with its box.
    func testLettersThatNeedTheirBoxTakeTheListsColour() throws {
        let image = lettering(sheet(background: [191, 191, 0], letter: [0, 0, 0]), on: [0, 0, 0], text: [200, 180, 0])
        XCTAssertEqual(try pixel(image, 0, 0), [0, 0, 0, 0])
        XCTAssertEqual(try pixel(image, 1, 1), [200, 180, 0, 255])
    }

    func testTheWhiteSheetIsWhiteOrTheCurrentTextWhereWhiteCannotBeRead() throws {
        let font = sheet(background: gray, letter: light)
        XCTAssertEqual(try pixel(SkinElements.TextFont.lettering(of: font, on: colors(on: olive))?.white, 1, 1),
                       [255, 255, 255, 255])
        let onPale = SkinElements.TextFont.lettering(of: font, on: colors(on: [250, 250, 250], current: [0, 0, 90]))
        XCTAssertEqual(try pixel(onPale?.white, 1, 1), [0, 0, 90, 255])
    }

    /// The renderer draws from the list sheets on the list only, the marquee from the skin's own.
    func testOnlyTextOnTheListLosesTheFontsBackground() throws {
        let skin = skin(sheet(background: gray, letter: light), colors(on: olive))
        for white in [false, true] {
            let list = try drawnA(skin, white: white, on: .list), marquee = try drawnA(skin, white: white, on: .marquee)
            XCTAssertEqual(try pixel(list, 0, 0), [0, 0, 0, 0], "white: \(white)")
            XCTAssertEqual(try pixel(list, 1, 1), white ? [255, 255, 255, 255] : light + [255])
            XCTAssertEqual(try pixel(marquee, 0, 0), gray + [255], "white: \(white)")
            XCTAssertEqual(try pixel(marquee, 1, 1), light + [255])
        }
    }

    /// Every renderer of a skin shares its sheets, and the colour is the one the letters are drawn in.
    func testASkinsSheetsAreMadeOnce() throws {
        let boxed = skin(sheet(background: [191, 191, 0], letter: [0, 0, 0]), colors(on: [0, 0, 0], text: [200, 180, 0]))
        let sheets = try XCTUnwrap(ListTextSheets.sheets(for: boxed))
        XCTAssertTrue(ListTextSheets.sheets(for: boxed) === sheets)
        XCTAssertEqual(sheets.color, color([200, 180, 0]))
        let plain = skin(sheet(background: olive, letter: light), colors(on: olive))
        XCTAssertNil(ListTextSheets.sheets(for: plain))
        XCTAssertNil(ListTextSheets.sheets(for: plain), "and not made again")
    }

    /// A shaded edge halfway to the background becomes half coverage, not a dark fringe.
    func testAShadedEdgeBlendsIntoTheList() throws {
        let image = lettering(sheet(background: [0, 0, 0], letter: [200, 200, 200], extra: [(2, 1, [100, 100, 100])]), on: olive)
        XCTAssertEqual(try pixel(image, 2, 1), [100, 100, 100, 128])
    }
}
