import XCTest
@testable import NullPlayer

/// A title in TEXT.BMP's letters stays whole inside its 20 pt title bar at every UI Size.
final class ClassicTitleScaleTests: XCTestCase {
    /// How many of the title's pixel rows are red (the letters' top line) and green (their bottom line), and the
    /// rows they are in.
    private func edges(controlScale: CGFloat) throws -> (top: [Int], bottom: [Int]) {
        func image(_ size: NSSize, _ draw: @escaping () -> Void) -> NSImage {
            let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
                                       bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                       colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            draw()
            NSGraphicsContext.restoreGraphicsState()
            return NSImage(cgImage: rep.cgImage!, size: size)
        }
        // Every cell is blue, with a red top line and a green bottom line. A patterned sheet is used as authored.
        let text = image(NSSize(width: 155, height: 18)) {
            NSColor(deviceRed: 0, green: 0, blue: 1, alpha: 1).setFill()
            NSRect(x: 0, y: 0, width: 155, height: 18).fill()
            for row in 0..<3 {
                NSColor(deviceRed: 1, green: 0, blue: 0, alpha: 1).setFill()
                NSRect(x: 0, y: row * 6 + 5, width: 155, height: 1).fill()
                NSColor(deviceRed: 0, green: 1, blue: 0, alpha: 1).setFill()
                NSRect(x: 0, y: row * 6, width: 155, height: 1).fill()
            }
        }
        let pledit = image(NSSize(width: 280, height: 186)) {
            NSColor.black.setFill()
            NSRect(x: 0, y: 0, width: 280, height: 186).fill()
        }
        let colors = PlaylistColors(normalText: .white, currentText: .white, normalBackground: .black,
                                    selectedBackground: .black, font: .systemFont(ofSize: 8))
        let skin = Skin(main: nil, cbuttons: nil, monoster: nil, numbers: nil, numsEx: nil, playpaus: nil, posbar: nil,
                        shufrep: nil, text: text, titlebar: nil, volume: nil, balance: nil, eqmain: nil, eqEx: nil,
                        pledit: pledit, gen: nil, genFont: nil, libraryWindow: nil, nullPlayerLogo: nil,
                        playlistColors: colors, visColors: [], regions: nil, cursors: [:])

        // Three pixels per point: the title bar is the first 60 rows.
        let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1200, pixelsHigh: 180, bitsPerSample: 8,
                                                 samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                 colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let graphics = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: rep))
        NSGraphicsContext.current = graphics
        graphics.cgContext.translateBy(x: 0, y: 180)
        graphics.cgContext.scaleBy(x: 3, y: -3)
        SkinRenderer(skin: skin, smoothPixelArt: false)
            .drawProjectMWindow(in: graphics.cgContext, bounds: NSRect(x: 0, y: 0, width: 400, height: 60),
                                isActive: true, pressedButton: nil, controlScale: controlScale, title: "A")
        func rows(_ matches: (NSColor) -> Bool) -> [Int] {
            (0..<180).filter { y in rep.colorAt(x: 600, y: y).map(matches) ?? false }
        }
        return (rows { $0.redComponent > 0.9 && $0.blueComponent < 0.1 }, rows { $0.greenComponent > 0.9 && $0.blueComponent < 0.1 })
    }

    func testTheLettersStopGrowingAtTheTitleBarsHeight() throws {
        // 300 % UI Size, where 6 px letters would be 22.5 pt tall.
        let (top, bottom) = try edges(controlScale: 3.75)
        XCTAssertEqual(top.first, 0)
        XCTAssertEqual(bottom.last, 59)
        XCTAssertEqual(top.count, bottom.count, "neither edge is cut")
    }

    func testTheLettersFollowUISizeBelowThat() throws {
        // 100 %: 7.5 pt, 22.5 pixels.
        let (top, bottom) = try edges(controlScale: 1.25)
        XCTAssertEqual(Double(try XCTUnwrap(bottom.last) - XCTUnwrap(top.first) + 1), 22.5, accuracy: 1)
    }
}
