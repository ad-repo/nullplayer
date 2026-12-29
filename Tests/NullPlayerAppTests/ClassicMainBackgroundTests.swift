import AppKit
import XCTest
@testable import NullPlayer

/// Winamp shows only the top-left 275x116 of `main.bmp`. Pioneer Wood's is 275x148, with a signature below
/// the window's art; the whole sheet was squeezed into the window, out of line with the controls.
final class ClassicMainBackgroundTests: XCTestCase {
    private static let window = Skin.baseMainSize
    private static let width = Int(window.width), height = Int(window.height)

    private struct Pixel: Equatable {
        let red, green, blue: UInt8
        static let art = Pixel(red: 255, green: 0, blue: 0)
        static let corner = Pixel(red: 0, green: 255, blue: 0)
        static let extra = Pixel(red: 0, green: 0, blue: 255)
    }

    /// A different colour for each pixel, so one drawn a row or a column off shows.
    private static func numbered(_ x: Int, _ y: Int) -> Pixel {
        Pixel(red: UInt8(x % 256), green: UInt8(y % 256), blue: UInt8(x / 256 * 16 + y / 256))
    }

    /// Row by row from the top left, the window's background drawn from a `main.bmp` of `size`.
    private func background(sheet size: (width: Int, height: Int), smooth: Bool = false,
                            _ color: (Int, Int) -> Pixel) throws -> [Pixel] {
        var bytes = [UInt8]()
        bytes.reserveCapacity(size.width * size.height * 4)
        for y in 0..<size.height {
            for x in 0..<size.width {
                let pixel = color(x, y)
                bytes += [pixel.red, pixel.green, pixel.blue, 255]
            }
        }
        let provider = try XCTUnwrap(CGDataProvider(data: Data(bytes) as CFData))
        let sheet = try XCTUnwrap(CGImage(width: size.width, height: size.height, bitsPerComponent: 8, bitsPerPixel: 32,
                                          bytesPerRow: size.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                          provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
        let renderer = SkinRenderer(skin: Self.skin(main: NSImage(cgImage: sheet, size: NSSize(width: size.width, height: size.height))),
                                    smoothPixelArt: smooth)
        guard smooth else { return try draw(renderer) }
        // The first draw asks for the magnified copy and the next one uses it.
        let landed = expectation(forNotification: PixelArtSmoothing.didMagnifyNotification, object: nil)
        _ = try draw(renderer)
        wait(for: [landed], timeout: 10)
        return try draw(renderer)
    }

    private func draw(_ renderer: SkinRenderer) throws -> [Pixel] {
        let context = try XCTUnwrap(CGContext(data: nil, width: Self.width, height: Self.height, bitsPerComponent: 8,
                                              bytesPerRow: Self.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        // The window's top-left origin.
        context.translateBy(x: 0, y: Self.window.height)
        context.scaleBy(x: 1, y: -1)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        renderer.drawMainWindowBackground(in: context, bounds: NSRect(origin: .zero, size: Self.window), isActive: true)
        let data = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        return (0..<Self.width * Self.height).map {
            Pixel(red: data[$0 * 4], green: data[$0 * 4 + 1], blue: data[$0 * 4 + 2])
        }
    }

    /// A skin with only a main window sheet: no title bar or clutterbar is drawn over it.
    private static func skin(main: NSImage) -> Skin {
        Skin(main: main, cbuttons: nil, monoster: nil, numbers: nil, numsEx: nil, playpaus: nil, posbar: nil,
             shufrep: nil, text: nil, titlebar: nil, volume: nil, balance: nil, eqmain: nil, eqEx: nil,
             pledit: nil, gen: nil, genFont: nil, libraryWindow: nil, nullPlayerLogo: nil,
             playlistColors: .default, visColors: [], regions: nil, cursors: [:])
    }

    func testTheWindowShowsTheSheetsTopLeftPixelForPixel() throws {
        let expected = (0..<Self.height).flatMap { y in (0..<Self.width).map { x in Self.numbered(x, y) } }
        // The right size, then taller (Pioneer Wood), wider, and both (Teletubbies).
        for size in [(275, 116), (275, 148), (307, 116), (499, 377)] {
            let drawn = try background(sheet: size, Self.numbered)
            XCTAssertEqual(zip(drawn, expected).filter { $0 != $1 }.count, 0, "pixels off for a \(size) sheet")
        }
    }

    /// Smooth Pixel Art draws a magnified copy, by another path. Only its flat areas can be compared.
    func testAnOversizedSheetIsCutUnderSmoothPixelArtToo() throws {
        let drawn = try background(sheet: (338, 142), smooth: true) { x, y in
            guard x < Self.width, y < Self.height else { return .extra }
            return x >= Self.width - 20 && y >= Self.height - 20 ? .corner : .art
        }
        XCTAssertEqual(drawn[(Self.height - 10) * Self.width + Self.width - 10], .corner)
        XCTAssertEqual(drawn[(Self.height - 40) * Self.width + Self.width - 40], .art)
        XCTAssertFalse(drawn.contains(.extra), "art from outside the window's part of the sheet")
    }

    /// A side that is too short is stretched to cover the window, whatever the other side is.
    func testAShortSideStillFillsTheWindow() throws {
        for size in [(200, 100), (300, 100), (200, 148)] {
            let shown = (width: min(size.0, Self.width), height: min(size.1, Self.height))
            let drawn = try background(sheet: size) { x, y in
                guard x < shown.width, y < shown.height else { return .extra }
                return x >= shown.width - 20 && y >= shown.height - 20 ? .corner : .art
            }
            XCTAssertEqual(drawn.last, .corner, "\(size)")
            XCTAssertTrue(drawn.allSatisfy { $0 == .art || $0 == .corner }, "\(size)")
        }
    }
}
