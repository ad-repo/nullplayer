import AppKit
import XCTest
@testable import NullPlayer

final class BMPParserTests: XCTestCase {
    func testFourBitBMPUsesPackedAlignedRowStride() throws {
        let image = try XCTUnwrap(BMPParser.parse(data: makeFourBitBMP()))

        XCTAssertEqual(image.size.width, 5)
        XCTAssertEqual(image.size.height, 2)
        XCTAssertEqual(pixel(atX: 0, y: 0, in: image), RGBA(255, 0, 0, 255))
        XCTAssertEqual(pixel(atX: 4, y: 0, in: image), RGBA(0, 255, 255, 255))
        XCTAssertEqual(pixel(atX: 0, y: 1, in: image), RGBA(64, 64, 64, 255))
    }

    func testThirtyTwoBitBMPIgnoresReservedByte() throws {
        // BI_RGB 32-bit pixels carry a reserved 4th byte, usually 0. Read as alpha it
        // made the whole window transparent, so clicks fell through to the desktop.
        let bmpData = makeBMP(width: 2, height: 1, bitsPerPixel: 32, palette: [],
                              rows: [[0x00, 0x00, 0xFF, 0x00, 0xFF, 0x00, 0x00, 0x00]])

        let image = try XCTUnwrap(BMPParser.parse(data: bmpData))
        XCTAssertEqual(pixel(atX: 0, y: 0, in: image), RGBA(255, 0, 0, 255))
        XCTAssertEqual(pixel(atX: 1, y: 0, in: image), RGBA(0, 0, 255, 255))
    }

    /// Uncompressed 16-bit pixels are 5-5-5, blue in the low bits: x rrrrr ggggg bbbbb. Dirtbike and
    /// Matrix_Neo lost their main window background to these.
    func testSixteenBitBMPScalesFiveBitChannelsToTheFullRange() throws {
        let words: [UInt16] = [0x7C00, 0x03E0, 0x001F, 0x7FFF, 0x0000, 0x0421, 0x4210]
        let image = try XCTUnwrap(BMPParser.parse(data: makeSixteenBitBMP(width: words.count, rows: [words])))

        XCTAssertEqual((0..<words.count).map { pixel(atX: $0, y: 0, in: image) }, [
            RGBA(255, 0, 0, 255), RGBA(0, 255, 0, 255), RGBA(0, 0, 255, 255), RGBA(255, 255, 255, 255),
            RGBA(0, 0, 0, 255), RGBA(8, 8, 8, 255), RGBA(132, 132, 132, 255),
        ])
    }

    /// Three 16-bit pixels take 6 bytes and the row 8, so a row read without its padding shifts the next.
    func testSixteenBitBMPReadsPaddedRowsInBothDirections() throws {
        let red: UInt16 = 0x7C00, green: UInt16 = 0x03E0, blue: UInt16 = 0x001F
        let rows = [[red, green, blue], [blue, red, green]]
        let first = [RGBA(255, 0, 0, 255), RGBA(0, 255, 0, 255), RGBA(0, 0, 255, 255)]
        let second = [RGBA(0, 0, 255, 255), RGBA(255, 0, 0, 255), RGBA(0, 255, 0, 255)]

        for (topDown, expected) in [(false, [second, first]), (true, [first, second])] {
            let data = makeSixteenBitBMP(width: 3, rows: rows, topDown: topDown)
            let image = try XCTUnwrap(BMPParser.parse(data: data))
            XCTAssertEqual(image.size, NSSize(width: 3, height: 2))
            for y in 0..<2 {
                XCTAssertEqual((0..<3).map { pixel(atX: $0, y: y, in: image) }, expected[y], "row \(y), top-down \(topDown)")
            }
        }
    }

    /// The top bit is unused. Some of Dirtbike's sheets set it, and it must not change the colour.
    func testSixteenBitBMPIgnoresTheTopBitAndKeepsMagentaTransparent() throws {
        let magenta: UInt16 = 0x7C1F, nearMagenta: UInt16 = 0x7C1E, unused: UInt16 = 0x8000
        let words = [magenta, magenta | unused, nearMagenta, unused]
        let image = try XCTUnwrap(BMPParser.parse(data: makeSixteenBitBMP(width: words.count, rows: [words])))

        XCTAssertEqual(pixel(atX: 0, y: 0, in: image)?.a, 0)
        XCTAssertEqual(pixel(atX: 1, y: 0, in: image)?.a, 0)
        XCTAssertEqual(pixel(atX: 2, y: 0, in: image), RGBA(255, 0, 247, 255))
        XCTAssertEqual(pixel(atX: 3, y: 0, in: image), RGBA(0, 0, 0, 255))
    }

    /// A file cut off in the middle of a pixel must keep what is there, not trap.
    func testTruncatedSixteenBitBMPKeepsThePixelsItHas() throws {
        let data = makeSixteenBitBMP(width: 2, rows: [[0x7C00, 0x7C00]]).dropLast()
        let image = try XCTUnwrap(BMPParser.parse(data: data))
        XCTAssertEqual(pixel(atX: 0, y: 0, in: image), RGBA(255, 0, 0, 255))
        XCTAssertEqual(pixel(atX: 1, y: 0, in: image)?.a, 0)
    }

    func testOversizedDimensionsAreRejectedBeforeAllocation() {
        // A 54-byte header claiming 2^31 - 1 by 2^31 - 1 pixels: the product overflows Int.
        var header = Data(count: 54)
        header[0] = 0x42
        header[1] = 0x4D
        header[10] = 54
        header[14] = 40
        for offset in [18, 22] {
            header[offset] = 0xFF
            header[offset + 1] = 0xFF
            header[offset + 2] = 0xFF
            header[offset + 3] = 0x7F
        }
        header[26] = 1
        header[28] = 24
        XCTAssertNil(BMPParser.parse(data: header))
    }

    /// An RLE4 absolute run whose nibbles run past the end of the file must end the decode, not trap.
    func testTruncatedRLE4AbsoluteRunDoesNotTrap() {
        var data = makeBMP(width: 8, height: 1, bitsPerPixel: 4, palette: [],
                           rows: [[0x00, 0x08, 0x00, 0x00]])
        data[30] = 2  // BI_RGB -> BI_RLE4; the run claims 8 nibbles but only 2 bytes remain
        _ = BMPParser.parse(data: data)
    }

    private func makeFourBitBMP() -> Data {
        let palette: [(r: UInt8, g: UInt8, b: UInt8)] = [
            (0, 0, 0),
            (255, 0, 0),
            (0, 255, 0),
            (0, 0, 255),
            (255, 255, 0),
            (0, 255, 255),
            (255, 0, 255),
            (64, 64, 64),
            (128, 128, 128),
            (255, 128, 0),
            (128, 0, 255),
            (0, 128, 255),
            (128, 255, 0),
            (255, 0, 128),
            (0, 255, 128),
            (255, 255, 255),
        ]

        // BMP rows are bottom-up. Five 4-bit pixels require three packed bytes
        // plus one pad byte, not five bytes rounded to an eight-byte stride.
        return makeBMP(width: 5, height: 2, bitsPerPixel: 4, palette: palette,
                       rows: [[0x78, 0x9A, 0xB0, 0x00], [0x12, 0x34, 0x50, 0x00]])
    }

    /// `rows` in file order: bottom-up, or top-down with the negative height that says so.
    private func makeSixteenBitBMP(width: Int, rows: [[UInt16]], topDown: Bool = false) -> Data {
        let padding = [UInt8](repeating: 0, count: width % 2 * 2)
        return makeBMP(width: width, height: rows.count, bitsPerPixel: 16, palette: [],
                       rows: rows.map { $0.flatMap { [UInt8($0 & 0xFF), UInt8($0 >> 8)] } + padding }, topDown: topDown)
    }

    /// A BITMAPINFOHEADER BI_RGB file; `rows` are already padded and in file order.
    private func makeBMP(width: Int, height: Int, bitsPerPixel: UInt16,
                         palette: [(r: UInt8, g: UInt8, b: UInt8)], rows: [[UInt8]],
                         topDown: Bool = false) -> Data {
        let pixelDataOffset = 14 + 40 + palette.count * 4
        let rowSize = ((width * Int(bitsPerPixel) + 31) / 32) * 4
        let fileSize = pixelDataOffset + rowSize * height

        var data = Data()
        data.append(0x42)
        data.append(0x4D)
        appendUInt32(UInt32(fileSize), to: &data)
        appendUInt16(0, to: &data)
        appendUInt16(0, to: &data)
        appendUInt32(UInt32(pixelDataOffset), to: &data)

        appendUInt32(40, to: &data)
        appendInt32(Int32(width), to: &data)
        appendInt32(Int32(topDown ? -height : height), to: &data)
        appendUInt16(1, to: &data)
        appendUInt16(bitsPerPixel, to: &data)
        appendUInt32(0, to: &data)
        appendUInt32(UInt32(rowSize * height), to: &data)
        appendInt32(2_835, to: &data)
        appendInt32(2_835, to: &data)
        appendUInt32(UInt32(palette.count), to: &data)
        appendUInt32(0, to: &data)

        for color in palette {
            data.append(color.b)
            data.append(color.g)
            data.append(color.r)
            data.append(0)
        }

        rows.forEach { data.append(contentsOf: $0) }
        return data
    }

    private func pixel(atX x: Int, y: Int, in image: NSImage) -> RGBA? {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return nil
        }

        let width = cgImage.width
        let height = cgImage.height
        let bytesPerRow = width * 4
        var data = [UInt8](repeating: 0, count: bytesPerRow * height)

        guard let context = CGContext(data: &data,
                                      width: width,
                                      height: height,
                                      bitsPerComponent: 8,
                                      bytesPerRow: bytesPerRow,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return nil
        }

        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        let index = y * bytesPerRow + x * 4
        return RGBA(data[index], data[index + 1], data[index + 2], data[index + 3])
    }

    private func appendUInt16(_ value: UInt16, to data: inout Data) {
        var littleEndian = value.littleEndian
        withUnsafeBytes(of: &littleEndian) { data.append(contentsOf: $0) }
    }

    private func appendUInt32(_ value: UInt32, to data: inout Data) {
        var littleEndian = value.littleEndian
        withUnsafeBytes(of: &littleEndian) { data.append(contentsOf: $0) }
    }

    private func appendInt32(_ value: Int32, to data: inout Data) {
        var littleEndian = value.littleEndian
        withUnsafeBytes(of: &littleEndian) { data.append(contentsOf: $0) }
    }

    private struct RGBA: Equatable {
        let r: UInt8
        let g: UInt8
        let b: UInt8
        let a: UInt8

        init(_ r: UInt8, _ g: UInt8, _ b: UInt8, _ a: UInt8) {
            self.r = r
            self.g = g
            self.b = b
            self.a = a
        }
    }
}
