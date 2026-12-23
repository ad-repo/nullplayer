import CoreText
import XCTest
@testable import NullPlayer

/// The scale bounds a painted skin is held to: a spectrogram's pixels (`AIMPSkinSpectrogram.widest`),
/// a deflated stream's reservation (`AIMPSkinBytes.inflate`) and a font's size (`AIMPSkinFont.largestSize`).
final class AIMPSkinPaintBoundsTests: XCTestCase {
    /// A spectrogram at its widest and tallest draws whole: the largest one the painter asks for is
    /// within the one-image pixel limit, and one pixel wider is refused before anything is allocated.
    func testSpectrogramIsBoundedByWidest() throws {
        var history = AIMPSkinSpectrumHistory()
        history.record([1, 0, 0, 0], at: 1)
        let widest = AIMPSkinSpectrogram.widest
        let image = try XCTUnwrap(AIMPSkinSpectrogram.image(history, clock: 1, width: widest, height: widest, content: 0xFFFF_FFFF))
        XCTAssertEqual(image.width * image.height, widest * widest)
        XCTAssertLessThanOrEqual(image.width * image.height, AIMPSkinPolicy.decodedPixels)
        XCTAssertNil(AIMPSkinSpectrogram.image(history, clock: 1, width: widest + 1, height: widest, content: 0xFFFF_FFFF))
        XCTAssertNil(AIMPSkinSpectrogram.image(history, clock: 1, width: widest, height: widest + 1, content: 0xFFFF_FFFF))
    }

    /// A stream that declares a gigabyte and inflates to a few bytes is refused at its real size, and
    /// is not held to the declared one before it inflates (`inflate` reserves one chunk, not `expected`).
    func testAStreamDeclaringAGigabyteInflatesWithoutReservingIt() throws {
        let body = Data("bitz".utf8)
        let deflated = (try XCTUnwrap((body as NSData).compressed(using: .zlib) as Data?))
        let zlib = Data([0x78, 0x9C]) + deflated
        XCTAssertThrowsError(try AIMPSkinZlib.inflate(zlib, expected: 1_024 * 1_024 * 1_024, name: "bomb")) { error in
            XCTAssertEqual((error as? AIMPSkinFinding)?.code, .entryUnreadable)
        }
        XCTAssertEqual(try AIMPSkinZlib.inflate(zlib, expected: body.count, name: "small"), body)
    }

    /// A font whose line metrics make its size huge is made at `largestSize`, not at that size.
    func testAFontIsMadeNoLargerThanLargestSize() {
        let font = AIMPSkinFont(name: "Tahoma", height: 1_000_000, bold: false, color: 0xFF00_0000)
        XCTAssertEqual(CTFontGetSize(font.ctFont(on: nil)), AIMPSkinFont.largestSize)
        let normal = AIMPSkinFont(name: "Tahoma", height: 12, bold: false, color: 0xFF00_0000)
        XCTAssertLessThan(CTFontGetSize(normal.ctFont(on: nil)), AIMPSkinFont.largestSize)
    }
}
