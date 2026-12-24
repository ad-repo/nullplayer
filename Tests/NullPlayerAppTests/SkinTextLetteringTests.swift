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
        SkinElements.TextFont.lettering(of: sheet, on: color(background), colors: colors(on: background, text: text))?.plain
    }

    /// Counts how often its pixels are asked for, which is once per conversion.
    private final class CountingImage: NSImage, @unchecked Sendable {
        var reads = 0
        override func cgImage(forProposedRect rect: UnsafeMutablePointer<NSRect>?, context: NSGraphicsContext?,
                              hints: [NSImageRep.HintKey: Any]?) -> CGImage? {
            reads += 1
            return super.cgImage(forProposedRect: rect, context: context, hints: hints)
        }
    }

    private func skin(_ sheet: CGImage, _ colors: PlaylistColors, pledit: NSImage? = nil) -> Skin {
        skin(NSImage(cgImage: sheet, size: .zero), colors, pledit: pledit)
    }

    private func skin(_ text: NSImage, _ colors: PlaylistColors, pledit: NSImage? = nil) -> Skin {
        Skin(main: nil, cbuttons: nil, monoster: nil, numbers: nil, numsEx: nil, playpaus: nil, posbar: nil,
             shufrep: nil, text: text, titlebar: nil,
             volume: nil, balance: nil, eqmain: nil, eqEx: nil, pledit: pledit, gen: nil, genFont: nil,
             libraryWindow: nil, nullPlayerLogo: nil, playlistColors: colors, visColors: [], regions: nil, cursors: [:])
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

    /// B&O Beocenter's red lettering on black, over a black list: no box to remove, but the authored sheet's green
    /// channel, which used to stand for its white, is black, so a selected label could not be seen.
    func testAFontWithNoBoxStillHasReadableWhite() throws {
        let red = sheet(background: [0, 0, 0], letter: [255, 0, 0]), skin = skin(red, colors(on: [0, 0, 0]))
        let sheets = try XCTUnwrap(UnboxedTextSheets.sheets(for: skin, on: .list))
        XCTAssertNil(sheets.plain)
        XCTAssertNil(sheets.color)
        XCTAssertEqual(try pixel(try drawnA(skin, white: false, on: .list), 1, 1), [255, 0, 0, 255], "as authored")
        let white = try drawnA(skin, white: true, on: .list)
        XCTAssertEqual(try pixel(white, 1, 1), [255, 255, 255, 255])
        XCTAssertEqual(try pixel(white, 0, 0), [0, 0, 0, 0])
    }

    /// Philips Micro Hi-Fi: no white can be made of a patterned font, so a highlighted label is as authored.
    func testWhiteFromAPatternedFontIsAsAuthored() throws {
        let skin = skin(sheet(background: gray, letter: light, extra: [(147, 3, [60, 60, 60])]), colors(on: olive))
        let white = try drawnA(skin, white: true, on: .list)
        XCTAssertEqual(try pixel(white, 0, 0), gray + [255])
        XCTAssertEqual(try pixel(white, 1, 1), light + [255])
    }

    /// The Equalizer Studio takes its accent from the label's colour: it must be the one drawn.
    func testTheLabelColourIsTheOneDrawn() throws {
        let pale: RGB = [250, 250, 250]
        for ground in [olive, pale] {
            let skin = skin(sheet(background: gray, letter: light), colors(on: ground, text: [20, 60, 20]))
            let renderer = SkinRenderer(skin: skin, smoothPixelArt: false)
            for white in [false, true] {
                let label = ClassicLibraryTab.labelColor(isSelected: white, renderer: renderer, style: nil)
                let rgb = try XCTUnwrap(label.usingColorSpace(.deviceRGB))
                let expected = [rgb.redComponent, rgb.greenComponent, rgb.blueComponent].map { Int(($0 * 255).rounded()) }
                XCTAssertEqual(try pixel(try drawnA(skin, white: white, on: .list), 1, 1).prefix(3).map { Int($0) }, expected,
                               "white \(white) on \(ground)")
            }
        }
    }

    /// A display of the app's own: the letters are checked against its colour, not the list's.
    func testADisplayIsItsOwnGround() throws {
        let skin = skin(sheet(background: gray, letter: light), colors(on: gray, text: [20, 60, 20]))
        XCTAssertNil(UnboxedTextSheets.sheets(for: skin, on: .list)?.plain, "the list has the font's background")
        let onPale = try drawnA(skin, white: false, on: .display(color([200, 200, 200])))
        XCTAssertEqual(try pixel(onPale, 0, 0), [0, 0, 0, 0])
        XCTAssertEqual(try pixel(onPale, 1, 1), [20, 60, 20, 255])
        let onDark = try drawnA(skin, white: false, on: .display(color([0, 0, 0])))
        XCTAssertEqual(try pixel(onDark, 1, 1), light + [255])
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

    /// Some skins' sheets stop before the last row of cells.
    func testAShortSheetIsConverted() throws {
        for height in [6, 9, 12] {
            let image = lettering(sheet(background: gray, letter: light, height: height), on: olive)
            XCTAssertEqual(try pixel(image, 0, 0), [0, 0, 0, 0], "height \(height)")
            XCTAssertEqual(try pixel(image, 1, 1), light + [255], "height \(height)")
        }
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
        XCTAssertEqual(try pixel(SkinElements.TextFont.lettering(of: font, on: color(olive), colors: colors(on: olive))?.white, 1, 1),
                       [255, 255, 255, 255])
        let pale: RGB = [250, 250, 250]
        let onPale = SkinElements.TextFont.lettering(of: font, on: color(pale), colors: colors(on: pale, current: [0, 0, 90]))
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
        let sheets = try XCTUnwrap(UnboxedTextSheets.sheets(for: boxed, on: .list))
        XCTAssertTrue(UnboxedTextSheets.sheets(for: boxed, on: .list) === sheets)
        XCTAssertEqual(sheets.color, color([200, 180, 0]))
        let image = CountingImage(size: NSSize(width: 155, height: 18))
        image.addRepresentation(NSBitmapImageRep(cgImage: sheet(background: gray, letter: light, extra: [(147, 3, [60, 60, 60])])))
        let patterned = skin(image, colors(on: olive))
        XCTAssertNil(UnboxedTextSheets.sheets(for: patterned, on: .list))
        XCTAssertEqual(image.reads, 1)
        XCTAssertNil(UnboxedTextSheets.sheets(for: patterned, on: .list))
        XCTAssertEqual(image.reads, 1, "a sheet with nothing to remove is not looked at again")
    }

    /// Santamp's font: white letters, salmon ones, and green ones with white on top, on red.
    private var santamp: CGImage {
        let salmon: RGB = [249, 110, 91], green: RGB = [51, 215, 1]
        let letters = (1...4).flatMap { y in [(x: 6, y: y, rgb: salmon), (x: 11, y: y, rgb: green)] }
        return sheet(background: [178, 16, 4], letter: [255, 255, 255],
                     extra: letters + [(11, 0, [255, 255, 255]), (1, 2, [216, 135, 129])])
    }

    /// Over a white list white has to be recoloured, and every letter colour takes the new one solid.
    func testEveryLetterColourIsSolidWhereTheLettersAreRecoloured() throws {
        let white: RGB = [255, 255, 255]
        let playlist = colors(on: white, text: [255, 0, 0], current: [0, 119, 0])
        let made = SkinElements.TextFont.lettering(of: santamp, on: color(white), colors: playlist)
        for x in [1, 6, 11] {
            XCTAssertEqual(try pixel(made?.plain, x, 1), [255, 0, 0, 255], "x \(x)")
            XCTAssertEqual(try pixel(made?.white, x, 1), [0, 119, 0, 255], "x \(x)")
        }
        XCTAssertEqual(Double(try pixel(made?.plain, 1, 2)[3]), 128, accuracy: 3, "white's soft edge stays soft")
    }

    /// Where white can stay, so do the others, in their own colours and solid.
    func testEveryLetterColourIsKeptWhereItCanBeRead() throws {
        let image = lettering(santamp, on: [0, 0, 0])
        XCTAssertEqual(try pixel(image, 1, 1), [255, 255, 255, 255])
        XCTAssertEqual(try pixel(image, 6, 1), [249, 110, 91, 255])
        XCTAssertEqual(try pixel(image, 11, 1), [51, 215, 1, 255])
    }

    /// In the Equalizer Studio's gray display white can be read, salmon can't: all take one colour that can.
    func testOneUnreadableLetterColourRecoloursThemAll() throws {
        let gray: RGB = [133, 133, 133]
        let made = SkinElements.TextFont.lettering(of: santamp, on: color(gray), colors: colors(on: gray))
        for x in [1, 6, 11] { XCTAssertEqual(try pixel(made?.plain, x, 1), [0, 0, 0, 255], "x \(x)") }
    }

    /// Zelda Amp 3: a symbol in a colour of its own says nothing about the letters.
    func testASymbolsColourDoesNotRecolourTheLetters() throws {
        let cell = SkinElements.TextFont.character("@"), grass: RGB = [120, 176, 80]
        let symbol = (0..<4).map { (x: Int(cell.minX) + $0, y: Int(cell.minY), rgb: grass) }
        let image = lettering(sheet(background: [0, 24, 40], letter: [255, 255, 255], extra: symbol), on: [64, 100, 176])
        XCTAssertEqual(try pixel(image, 1, 1), [255, 255, 255, 255])
    }

    /// Modern Stereo Amplifier: the soft corners of navy letters are a blue no mix gives, but never a letter's main
    /// colour. Solid, they turned "LIBRARY" into "LIBAAAY".
    func testASoftCornerInAnotherHueStaysSoft() throws {
        let navy: RGB = [0, 0, 128], corner: RGB = [0, 96, 192]
        let strokes = (0..<5).map { (x: $0, y: 3, rgb: navy) }
        let corners = [(x: 0, y: 0, rgb: corner), (x: 4, y: 0, rgb: corner), (x: 0, y: 5, rgb: corner), (x: 4, y: 5, rgb: corner)]
        let image = lettering(sheet(background: [96, 128, 192], letter: navy, extra: strokes + corners), on: [250, 250, 250])
        XCTAssertEqual(try pixel(image, 1, 3), navy + [255])
        XCTAssertLessThan(try pixel(image, 0, 0)[3], 140)
    }

    /// Letters nobody can see on their own background are left as they are, not removed with it.
    func testAFontThatCannotBeSeenIsLeftAsAuthored() {
        XCTAssertNil(lettering(sheet(background: gray, letter: [50, 50, 50]), on: olive))
    }

    /// Pip Boy 2000 shades its light green letters in a dark green, Sony Esprit puts a navy glow round its own.
    func testAShadeOfTheLettersAndAGlowStaySoft() throws {
        let shaded = lettering(sheet(background: [25, 25, 25], letter: [60, 248, 0], extra: [(2, 1, [0, 108, 0])]), on: olive)
        XCTAssertLessThan(try pixel(shaded, 2, 1)[3], 140)
        let glowing = lettering(sheet(background: [30, 0, 0], letter: [172, 182, 218], extra: [(2, 1, [0, 30, 79])]), on: olive)
        XCTAssertLessThan(try pixel(glowing, 2, 1)[3], 80)
    }

    /// Onkyo's black background has pixels of (1, 1, 1): no pattern anyone can see, and none is left behind.
    func testABackgroundThatVariesInvisiblyIsFlat() throws {
        let image = lettering(sheet(background: [0, 0, 0], letter: light, extra: [(147, 3, [1, 1, 1]), (3, 3, [4, 0, 5])]), on: olive)
        XCTAssertEqual(try pixel(image, 1, 1), light + [255])
        XCTAssertEqual(try pixel(image, 3, 3), [0, 0, 0, 0])
    }

    /// Kenwood Silver's letters are soft all over: at half strength the playlist's gray can't be read, white can.
    func testASoftFontIsJudgedByWhatItsStrokesShow() throws {
        let strokes = (0..<5).flatMap { x in (6..<12).map { (x: x, y: $0, rgb: [128, 102, 0] as RGB) } }
        let font = sheet(background: [255, 204, 0], letter: [0, 0, 0], extra: strokes)
        let gray = colors(on: [255, 204, 0], text: [99, 99, 99], current: [36, 36, 36])
        let made = SkinElements.TextFont.lettering(of: font, on: SkinElements.TextFont.Ground.titlePlateColor, colors: gray)
        XCTAssertEqual(try pixel(made?.plain, 1, 1), [255, 255, 255, 255])
    }

    /// SatanasSkin666's dark red is 2.44:1 on Compact Mode's bar. `NSColor.blended` changes colour space, which made it
    /// 2.54:1 and let it through.
    func testTheContrastIsThatOfTheColourDrawn() throws {
        let red: RGB = [176, 0, 0], current: RGB = [223, 0, 0]
        let made = SkinElements.TextFont.lettering(of: sheet(background: [0, 0, 0], letter: red),
                                                   on: NSColor(calibratedWhite: 0.07, alpha: 1),
                                                   colors: colors(on: [0, 0, 0], text: red, current: current))
        XCTAssertEqual(try pixel(made?.plain, 1, 1), current + [255])
    }

    /// The title's plate and the list each have their own sheets; the marquee has none.
    func testTheTitlePlateHasItsOwnSheets() throws {
        let boxed = skin(sheet(background: olive, letter: light), colors(on: olive))
        XCTAssertNil(UnboxedTextSheets.sheets(for: boxed, on: .list)?.plain, "the font's background is the list's")
        let plate = try XCTUnwrap(UnboxedTextSheets.sheets(for: boxed, on: .titlePlate))
        XCTAssertTrue(UnboxedTextSheets.sheets(for: boxed, on: .titlePlate) === plate)
        XCTAssertNil(UnboxedTextSheets.sheets(for: boxed, on: .marquee))
        XCTAssertEqual(try pixel(try drawnA(boxed, white: false, on: .titlePlate), 0, 0), [0, 0, 0, 0])
    }

    /// At 300% a visualizer's title is taller than the plate used to be, and its colour is chosen for the plate.
    func testTheTitlePlateIsAsTallAsItsLetters() throws {
        let clear = NSImage(cgImage: sheet(background: gray, letter: light, alpha: 0, width: 280, height: 186), size: .zero)
        let skin = skin(sheet(background: gray, letter: light), colors(on: olive), pledit: clear)
        let context = try XCTUnwrap(CGContext(data: nil, width: 400, height: 60, bitsPerComponent: 8, bytesPerRow: 1600,
                                              space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        context.translateBy(x: 0, y: 60)
        context.scaleBy(x: 1, y: -1)
        SkinRenderer(skin: skin, smoothPixelArt: false).drawSpectrumAnalyzerWindowChromeOverlay(
            in: context, bounds: NSRect(x: 0, y: 0, width: 400, height: 60), isActive: true, pressedButton: nil,
            controlScale: 3.75, title: "A")
        XCTAssertEqual(try pixel(context.makeImage(), 185, 1)[3], 255, "the plate is behind the letter's top row")
    }

    /// A shaded edge halfway to the background becomes half coverage, not a dark fringe.
    func testAShadedEdgeBlendsIntoTheList() throws {
        let image = lettering(sheet(background: [0, 0, 0], letter: [200, 200, 200], extra: [(2, 1, [100, 100, 100])]), on: olive)
        XCTAssertEqual(try pixel(image, 2, 1), [100, 100, 100, 128])
    }
}
