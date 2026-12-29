import XCTest
@testable import NullPlayer

/// Without `numbers.bmp` or `text.bmp` a classic skin's numbers and text are written in a system font, in the
/// top-down context every classic view draws in.
final class ClassicFallbackTextTests: XCTestCase {
    private static let size = NSSize(width: 275, height: 116)
    private static let scale = 4

    private let renderer = SkinRenderer(skin: Skin(
        main: nil, cbuttons: nil, monoster: nil, numbers: nil, numsEx: nil, playpaus: nil, posbar: nil,
        shufrep: nil, text: nil, titlebar: nil, volume: nil, balance: nil, eqmain: nil, eqEx: nil, pledit: nil,
        gen: nil, genFont: nil, libraryWindow: nil, nullPlayerLogo: nil, playlistColors: .default, visColors: [],
        regions: nil, cursors: [:]))

    /// How many pixels are inked in each row `draw` inks, from the top, and where it inks, in skin points.
    private func ink(_ draw: (CGContext) -> Void) throws -> (rows: [Int], frame: NSRect) {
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

        let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        let inked = (0..<height).map { y in (0..<width).filter { bytes[(y * width + $0) * 4 + 3] > 127 } }
        let top = try XCTUnwrap(inked.firstIndex { !$0.isEmpty }, "nothing drawn")
        let bottom = try XCTUnwrap(inked.lastIndex { !$0.isEmpty })
        let left = inked.compactMap(\.first).min()!, right = inked.compactMap(\.last).max()!
        let points = { (pixels: Int) in CGFloat(pixels) / CGFloat(scale) }
        return (inked[top...bottom].map(\.count),
                NSRect(x: points(left), y: points(top), width: points(right + 1 - left), height: points(bottom + 1 - top)))
    }

    /// `draw` writes sevens: the right way up, their bar is in the top quarter of what is inked. They stay in `area`.
    private func assertUpright(in area: NSRect, line: UInt = #line, _ draw: (CGContext) -> Void) throws {
        let (rows, frame) = try ink(draw)
        let quarter = max(rows.count / 4, 1)
        XCTAssertGreaterThan(rows.prefix(quarter).reduce(0, +), rows.suffix(quarter).reduce(0, +), "upside down", line: line)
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
}
