import XCTest
@testable import NullPlayer

/// Without `eqmain.bmp` or `main.bmp` a classic skin's equalizer and main window get a plain background, in the
/// top-down context both views draw in. The controls are drawn over it at their usual places.
final class ClassicFallbackBackgroundTests: XCTestCase {
    private typealias Sliders = SkinElements.Equalizer.Sliders

    private static let size = NSSize(width: 275, height: 116)
    private static let scale = 4

    private let bounds = NSRect(origin: .zero, size: size)
    private let renderer = SkinRenderer(skin: SkinLoader.shared.loadDefault())

    private struct Picture {
        let pixels: [UInt32], width: Int, scale: Int

        /// The colour at a point, in skin coordinates.
        subscript(x: CGFloat, y: CGFloat) -> UInt32 { pixels[Int(y * CGFloat(scale)) * width + Int(x * CGFloat(scale))] }

        /// Where `region` differs from the colour of its top left corner, in skin coordinates. Nil if nowhere.
        func ink(in region: NSRect) -> NSRect? {
            let step = 1 / CGFloat(scale), ground = self[region.minX, region.minY]
            var ink: NSRect?
            for y in stride(from: region.minY, to: region.maxY, by: step) {
                for x in stride(from: region.minX, to: region.maxX, by: step) where self[x, y] != ground {
                    let pixel = NSRect(x: x, y: y, width: step, height: step)
                    ink = ink?.union(pixel) ?? pixel
                }
            }
            return ink
        }

        /// Whether more of the ink in `region` is in its top quarter than in its bottom quarter.
        func isTopHeavy(in region: NSRect) throws -> Bool {
            let ink = try XCTUnwrap(ink(in: region), "nothing drawn"), ground = self[region.minX, region.minY]
            let step = 1 / CGFloat(scale), quarter = (ink.height * CGFloat(scale) / 4).rounded(.down) * step
            func count(from top: CGFloat) -> Int {
                stride(from: top, to: top + quarter, by: step).reduce(0) { sum, y in
                    sum + stride(from: ink.minX, to: ink.maxX, by: step).filter { self[$0, y] != ground }.count
                }
            }
            return count(from: ink.minY) > count(from: ink.maxY - quarter)
        }
    }

    private func picture(_ draw: (CGContext) -> Void) throws -> Picture {
        let scale = Self.scale, width = Int(Self.size.width) * scale, height = Int(Self.size.height) * scale
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                              bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: CGFloat(scale), y: -CGFloat(scale))
        draw(context)
        let data = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt32.self)
        return Picture(pixels: Array(UnsafeBufferPointer(start: data, count: width * height)), width: width, scale: scale)
    }

    private func equalizer() throws -> Picture {
        try picture { renderer.drawEqualizerBackground(in: $0, bounds: bounds, isActive: true) }
    }

    /// The strip fills the top 14 points at `x`, and the plain ground starts right below it.
    private func assertTitleStripIsAtTheTop(of picture: Picture, line: UInt = #line) {
        let x: CGFloat = 200, ground = picture[x, 60]
        XCTAssertNotEqual(picture[x, 2], ground, "no strip at the top", line: line)
        XCTAssertNotEqual(picture[x, SkinElements.titleBarHeight - 1], ground, "the strip is too short", line: line)
        XCTAssertEqual(picture[x, SkinElements.titleBarHeight + 1], ground, "the strip is too tall", line: line)
        XCTAssertEqual(picture[x, Self.size.height - 4], ground, "a strip at the bottom", line: line)
    }

    func testTheEqualizersTitleStripIsAtTheTopWithItsTitleInIt() throws {
        let picture = try equalizer()
        assertTitleStripIsAtTheTop(of: picture)
        let title = try XCTUnwrap(picture.ink(in: NSRect(x: 0, y: 0, width: 100, height: SkinElements.titleBarHeight)))
        XCTAssertGreaterThan(title.width, 40)
        XCTAssertGreaterThan(title.minY, 0)
        XCTAssertLessThan(title.maxY, SkinElements.titleBarHeight)
    }

    func testTheMainWindowsTitleStripIsAtTheTop() throws {
        assertTitleStripIsAtTheTop(of: try picture {
            renderer.drawMainWindowBackground(in: $0, bounds: bounds, isActive: true)
        })
    }

    func testEachFrequencyIsCentredUnderItsSlider() throws {
        let picture = try equalizer()
        for band in 0..<10 {
            let column = Sliders.column(atX: Sliders.bandX(band))
            let below = NSRect(x: column.midX - Sliders.bandSpacing / 2, y: column.maxY,
                               width: Sliders.bandSpacing, height: Self.size.height - column.maxY)
            let label = try XCTUnwrap(picture.ink(in: below), "band \(band) has no label")
            XCTAssertEqual(label.midX, column.midX, accuracy: 1, "band \(band)")
            XCTAssertGreaterThan(label.minX, below.minX, "band \(band) runs into its neighbour")
            XCTAssertLessThan(label.maxX, below.maxX, "band \(band) runs into its neighbour")
            XCTAssertLessThan(label.maxY, Self.size.height - 1, "band \(band) is cut off")
        }
    }

    func testTheEqualizersTextIsUpright() throws {
        let picture = try equalizer()
        // The L of "EQUALIZER", which stands on its bar, and "170", whose 7 has its bar on top.
        let before = "EQUA".size(withAttributes: [.font: NSFont.boldSystemFont(ofSize: 9)]).width
        XCTAssertFalse(try picture.isTopHeavy(in: NSRect(x: 6 + before.rounded(), y: 0, width: 5, height: SkinElements.titleBarHeight)))
        let column = Sliders.column(atX: Sliders.bandX(1))
        XCTAssertTrue(try picture.isTopHeavy(in: NSRect(x: column.minX, y: column.maxY, width: column.width,
                                                        height: Self.size.height - column.maxY)))
    }

    func testNothingIsWrittenWhereTheControlsAreDrawn() throws {
        let controls = NSRect(x: 0, y: SkinElements.titleBarHeight, width: Self.size.width,
                              height: Sliders.sliderY + Sliders.sliderHeight - SkinElements.titleBarHeight)
        XCTAssertNil(try equalizer().ink(in: controls))
    }
}
