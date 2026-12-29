import XCTest
@testable import NullPlayer

/// What a classic skin gets where it has no bitmap of its own: system-font text without `numbers.bmp` or
/// `text.bmp`, plain backgrounds without `eqmain.bmp` or `main.bmp`, and plain buttons without `cbuttons.bmp`.
/// All of it is drawn in the top-down context every classic view draws in.
final class ClassicFallbackTests: XCTestCase {
    private typealias Sliders = SkinElements.Equalizer.Sliders

    private static let size = NSSize(width: 275, height: 116)

    private let bounds = NSRect(origin: .zero, size: size)
    private let renderer = SkinRenderer(skin: SkinLoader.shared.loadDefault())

    private struct Picture {
        static let scale = 4
        let pixels: [UInt32], width: Int

        /// The colour at a point, in skin coordinates.
        subscript(x: CGFloat, y: CGFloat) -> UInt32 {
            pixels[Int(y * CGFloat(Self.scale)) * width + Int(x * CGFloat(Self.scale))]
        }

        /// How many pixels of each row of `region` differ from the colour of its top left corner, from the first
        /// such row to the last, and where they are, in skin coordinates. Nil if there are none.
        func ink(in region: NSRect) -> (rows: [Int], frame: NSRect)? {
            let scale = CGFloat(Self.scale), ground = self[region.minX, region.minY]
            let columns = Int(region.minX * scale)..<Int(region.maxX * scale)
            let top = Int(region.minY * scale)
            let inked = (top..<Int(region.maxY * scale)).map { y in columns.filter { pixels[y * width + $0] != ground } }
            guard let first = inked.firstIndex(where: { !$0.isEmpty }), let last = inked.lastIndex(where: { !$0.isEmpty }),
                  let left = inked.compactMap(\.first).min(), let right = inked.compactMap(\.last).max() else { return nil }
            return (inked[first...last].map(\.count),
                    NSRect(x: CGFloat(left) / scale, y: CGFloat(top + first) / scale,
                           width: CGFloat(right + 1 - left) / scale, height: CGFloat(last + 1 - first) / scale))
        }

        /// The letters written in `region`, from left to right: its parts with an empty column between them.
        func letters(in region: NSRect) -> [NSRect] {
            let step = 1 / CGFloat(Self.scale)
            var letters: [NSRect] = [], previousIsInked = false
            for x in stride(from: region.minX, to: region.maxX, by: step) {
                let isInked = stride(from: region.minY, to: region.maxY, by: step).contains { self[x, $0] != self[region.minX, region.minY] }
                if isInked, previousIsInked { letters[letters.count - 1].size.width += step }
                else if isInked { letters.append(NSRect(x: x, y: region.minY, width: step, height: region.height)) }
                previousIsInked = isInked
            }
            return letters
        }

        /// Whether more of the ink in `region` is in its top quarter than in its bottom quarter.
        func isTopHeavy(in region: NSRect) throws -> Bool {
            let rows = try XCTUnwrap(ink(in: region), "nothing drawn").rows
            let quarter = max(rows.count / 4, 1)
            return rows.prefix(quarter).reduce(0, +) > rows.suffix(quarter).reduce(0, +)
        }
    }

    private func picture(_ draw: (CGContext) -> Void) throws -> Picture {
        let scale = Picture.scale, width = Int(Self.size.width) * scale, height = Int(Self.size.height) * scale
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
        return Picture(pixels: Array(UnsafeBufferPointer(start: data, count: width * height)), width: width)
    }

    // MARK: - Numbers and text

    /// `draw` writes sevens, whose bar is on top when they are the right way up. They stay in `area`.
    private func assertUpright(in area: NSRect, line: UInt = #line, _ draw: (CGContext) -> Void) throws {
        let picture = try picture(draw)
        XCTAssertTrue(try picture.isTopHeavy(in: bounds), "upside down", line: line)
        let frame = try XCTUnwrap(picture.ink(in: bounds)).frame
        XCTAssertTrue(area.contains(frame), "\(frame) is outside \(area)", line: line)
    }

    func testTheClockIsUpright() throws {
        let area = NSRect(x: 48, y: 26, width: 63, height: 13)
        try assertUpright(in: area) { renderer.drawTimeDisplay(minutes: 77, seconds: 77, in: $0) }
        try assertUpright(in: area) { renderer.drawTimeDisplay(minutes: 177, seconds: 77, isNegative: true, in: $0) }
    }

    func testTheSmallNumbersAreUpright() throws {
        typealias Positions = SkinElements.InfoDisplay.Positions
        try assertUpright(in: Positions.bitrate) { renderer.drawBitrate(777, in: $0) }
        try assertUpright(in: Positions.bitrate) { renderer.drawBitrate(7777, scrollOffset: 3, in: $0) }
        try assertUpright(in: Positions.sampleRate) { renderer.drawSampleRate(77_000, in: $0) }
        try assertUpright(in: Positions.bpm) { renderer.drawBPM(77, in: $0) }
    }

    func testTextAndDigitsPlacedByTheirCallerAreUpright() throws {
        let origin = NSPoint(x: 100, y: 50)
        let area = NSRect(origin: origin, size: NSSize(width: 40, height: 13))
        try assertUpright(in: area) { renderer.drawSkinText("777", at: origin, in: $0) }
        try assertUpright(in: area) { renderer.drawSkinDigits(777, at: origin, in: $0) }
        try assertUpright(in: area) { renderer.drawSkinTime(minutes: 77, seconds: 77, at: origin, in: $0) }
    }

    // MARK: - Buttons

    func testTheEjectSymbolStandsOnItsBar() throws {
        let button = SkinElements.Transport.Positions.eject
        let picture = try picture { renderer.drawButton(.eject, state: .normal, at: button, in: $0) }
        XCTAssertFalse(try picture.isTopHeavy(in: button.insetBy(dx: 2, dy: 2)))
    }

    // MARK: - Backgrounds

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

    func testTheMainWindowsTitleStripIsAtTheTop() throws {
        assertTitleStripIsAtTheTop(of: try picture {
            renderer.drawMainWindowBackground(in: $0, bounds: bounds, isActive: true)
        })
    }

    func testTheEqualizersTitleIsUprightInItsStripAtTheTop() throws {
        let picture = try equalizer()
        assertTitleStripIsAtTheTop(of: picture)
        let strip = NSRect(x: 0, y: 0, width: Self.size.width, height: SkinElements.titleBarHeight)
        let title = try XCTUnwrap(picture.ink(in: strip)).frame
        XCTAssertGreaterThan(title.width, 40)
        XCTAssertGreaterThan(title.minY, 0)
        XCTAssertLessThan(title.maxY, SkinElements.titleBarHeight)
        let letters = picture.letters(in: strip)
        XCTAssertEqual(letters.count, "EQUALIZER".count, "the letters cannot be told apart")
        // The L stands on its bar
        XCTAssertFalse(try picture.isTopHeavy(in: XCTUnwrap(letters.dropFirst(4).first)), "upside down")
    }

    func testEachFrequencyIsUprightAndCentredUnderItsSlider() throws {
        let picture = try equalizer()
        for band in 0..<10 {
            let column = Sliders.column(atX: Sliders.bandX(band))
            let below = NSRect(x: column.midX - Sliders.bandSpacing / 2, y: column.maxY,
                               width: Sliders.bandSpacing, height: Self.size.height - column.maxY)
            let label = try XCTUnwrap(picture.ink(in: below), "band \(band) has no label").frame
            XCTAssertEqual(label.midX, column.midX, accuracy: 1, "band \(band)")
            XCTAssertGreaterThan(label.minX, below.minX, "band \(band) runs into its neighbour")
            XCTAssertLessThan(label.maxX, below.maxX, "band \(band) runs into its neighbour")
            XCTAssertLessThan(label.maxY, Self.size.height - 1, "band \(band) is cut off")
            // "170", whose 7 has its bar on top
            if band == 1 { XCTAssertTrue(try picture.isTopHeavy(in: below), "upside down") }
        }
    }

    func testNothingIsWrittenWhereTheControlsAreDrawn() throws {
        let controls = NSRect(x: 0, y: SkinElements.titleBarHeight, width: Self.size.width,
                              height: Sliders.sliderY + Sliders.sliderHeight - SkinElements.titleBarHeight)
        XCTAssertNil(try equalizer().ink(in: controls))
    }
}
