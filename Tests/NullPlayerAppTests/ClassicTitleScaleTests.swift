import XCTest
@testable import NullPlayer

/// A title in TEXT.BMP's letters stays whole inside its 20 pt title bar at every UI Size.
final class ClassicTitleScaleTests: XCTestCase {
    /// The test bitmap is the 400 x 60 pt window drawn at 3 pixels a point, so its 20 pt title bar is the top 60 rows.
    private static let pixelsPerPoint: CGFloat = 3
    private static let windowSize = NSSize(width: 400, height: 60)
    private static let titleBarRows = 60
    /// A column inside the title, clear of its ends.
    private static let sampleColumn = 600
    /// TEXT.BMP's sheet is 155 x 18 pixels: rows of 6-pixel cells, each with a red top line and a green bottom line.
    private static let sheetSize = NSSize(width: 155, height: 18)
    private static let cellHeight: CGFloat = 6
    private static let cellRows = 3
    private static let pleditSize = NSSize(width: 280, height: 186)
    /// 300 % UI Size scales the 6 px letters to 22.5 pt, which is taller than the title bar.
    private static let uiSize300 = CGFloat(3.75)
    private static let uiSize100 = CGFloat(1.25)
    private static let letterHeight100 = 22.5

    /// How many of the title's pixel rows are red (the letters' top line) and green (their bottom line), and the
    /// rows they are in.
    private func edges(controlScale: CGFloat) throws -> (top: [Int], bottom: [Int]) {
        func image(_ size: NSSize, _ draw: () -> Void) -> NSImage {
            let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
                                       bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                       colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            draw()
            return NSImage(cgImage: rep.cgImage!, size: size)
        }
        // Every cell is blue, with a red top line and a green bottom line. A patterned sheet is used as authored.
        let text = image(Self.sheetSize) {
            NSColor(deviceRed: 0, green: 0, blue: 1, alpha: 1).setFill()
            NSRect(origin: .zero, size: Self.sheetSize).fill()
            for row in 0..<Self.cellRows {
                NSColor(deviceRed: 1, green: 0, blue: 0, alpha: 1).setFill()
                NSRect(x: 0, y: CGFloat(row + 1) * Self.cellHeight - 1, width: Self.sheetSize.width, height: 1).fill()
                NSColor(deviceRed: 0, green: 1, blue: 0, alpha: 1).setFill()
                NSRect(x: 0, y: CGFloat(row) * Self.cellHeight, width: Self.sheetSize.width, height: 1).fill()
            }
        }
        let pledit = image(Self.pleditSize) {
            NSColor.black.setFill()
            NSRect(origin: .zero, size: Self.pleditSize).fill()
        }
        let skin = Self.skin(text: text, pledit: pledit)

        let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil,
                                                 pixelsWide: Int(Self.windowSize.width * Self.pixelsPerPoint),
                                                 pixelsHigh: Int(Self.windowSize.height * Self.pixelsPerPoint),
                                                 bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                 colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let graphics = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: rep))
        NSGraphicsContext.current = graphics
        // Flip to the window's top-left origin and scale points to pixels
        graphics.cgContext.translateBy(x: 0, y: Self.windowSize.height * Self.pixelsPerPoint)
        graphics.cgContext.scaleBy(x: Self.pixelsPerPoint, y: -Self.pixelsPerPoint)
        SkinRenderer(skin: skin, smoothPixelArt: false)
            .drawProjectMWindow(in: graphics.cgContext, bounds: NSRect(origin: .zero, size: Self.windowSize),
                                isActive: true, pressedButton: nil, controlScale: controlScale, title: "A")
        func rows(_ matches: (NSColor) -> Bool) -> [Int] {
            (0..<rep.pixelsHigh).filter { y in rep.colorAt(x: Self.sampleColumn, y: y).map(matches) ?? false }
        }
        return (rows { $0.redComponent > 0.9 && $0.blueComponent < 0.1 },
                rows { $0.greenComponent > 0.9 && $0.blueComponent < 0.1 })
    }

    /// A skin with only the sheets the title draws from. Everything else is absent.
    private static func skin(text: NSImage, pledit: NSImage) -> Skin {
        let colors = PlaylistColors(normalText: .white, currentText: .white, normalBackground: .black,
                                    selectedBackground: .black, font: .systemFont(ofSize: 8))
        return Skin(main: nil, cbuttons: nil, monoster: nil, numbers: nil, numsEx: nil, playpaus: nil, posbar: nil,
                    shufrep: nil, text: text, titlebar: nil, volume: nil, balance: nil, eqmain: nil, eqEx: nil,
                    pledit: pledit, gen: nil, genFont: nil, libraryWindow: nil, nullPlayerLogo: nil,
                    playlistColors: colors, visColors: [], regions: nil, cursors: [:])
    }

    func testTheLettersStopGrowingAtTheTitleBarsHeight() throws {
        // 300 % UI Size, where 6 px letters would be 22.5 pt tall.
        let (top, bottom) = try edges(controlScale: Self.uiSize300)
        XCTAssertEqual(top.first, 0)
        XCTAssertEqual(bottom.last, Self.titleBarRows - 1)
        XCTAssertEqual(top.count, bottom.count, "neither edge is cut")
    }

    func testTheLettersFollowUISizeBelowThat() throws {
        // 100 %: 7.5 pt, 22.5 pixels.
        let (top, bottom) = try edges(controlScale: Self.uiSize100)
        XCTAssertEqual(Double(try XCTUnwrap(bottom.last) - XCTUnwrap(top.first) + 1), Self.letterHeight100, accuracy: 1)
    }
}
