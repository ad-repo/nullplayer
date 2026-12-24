import XCTest
@testable import NullPlayer

/// The titles' letters are cut where each skin's GEN.BMP has them, not where the default skin does (#1226).
final class ClassicGenFontTests: XCTestCase {
    private typealias RGB = [UInt8]
    private let separator: RGB = [0, 198, 255], box: RGB = [20, 30, 60], ink: RGB = [255, 255, 255], dim: RGB = [120, 120, 120]

    /// A GEN.BMP whose letter `i` is `widths[i]` wide. Each letter fills its left column over all 7 rows.
    private func sheet(widths: [Int], inactiveWidths: [Int]? = nil, width: Int = 194, height: Int = 109,
                       lettering: Bool = true, separated: Bool = true, ink: RGB = [255, 255, 255],
                       extra: [(x: Int, y: Int, rgb: RGB)] = []) -> CGImage {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        func set(_ x: Int, _ y: Int, _ rgb: RGB) {
            bytes.replaceSubrange((y * width + x) * 4..<(y * width + x) * 4 + 4, with: rgb.count == 4 ? rgb : rgb + [255])
        }
        for y in 0..<height { for x in 0..<width { set(x, y, separator) } }
        for (top, widths, ink) in [(88, widths, ink), (96, inactiveWidths ?? widths, dim)] {
            var left = 1
            for letter in widths {
                for y in top..<top + 7 where y < height {
                    for x in left..<left + letter + (separated ? 0 : 1) where x < width {
                        set(x, y, x == left && lettering ? ink : box)
                    }
                }
                left += letter + 1
            }
        }
        for pixel in extra { set(pixel.x, pixel.y, pixel.rgb) }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: CGDataProvider(data: Data(bytes) as CFData)!, decode: nil, shouldInterpolate: false,
                       intent: .defaultIntent)!
    }

    private func pixels(_ image: CGImage) throws -> [[RGB]] {
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = try XCTUnwrap(CGContext(data: &bytes, width: image.width, height: image.height, bitsPerComponent: 8,
                                              bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return (0..<image.height).map { y in (0..<image.width).map { x in
            Array(bytes[(y * image.width + x) * 4..<(y * image.width + x) * 4 + 3])
        } }
    }

    private let alphabet = (65...90).map { Character(UnicodeScalar($0)) }

    func testLettersAreCutAtTheSkinsOwnWidths() throws {
        let widths = (0..<26).map { 3 + $0 % 5 }, inactive = (0..<26).map { 3 + ($0 + 2) % 5 }
        let font = try XCTUnwrap(SkinElements.GenFont(sheet: sheet(widths: widths, inactiveWidths: inactive)))
        for (active, widths, ink) in [(true, widths, ink), (false, inactive, dim)] {
            for (character, width) in zip(alphabet, widths) {
                let row = [ink] + Array(repeating: box, count: width - 1)
                // All seven rows, the top one included.
                XCTAssertEqual(try pixels(XCTUnwrap(font.letter(character, active: active))),
                               Array(repeating: row, count: 7), "\(character) active \(active)")
            }
        }
    }

    /// The skin the app starts with keeps its own letters.
    func testTheBundledSilverSkinHasItsLetters() throws {
        let url = try XCTUnwrap(BundleHelper.url(forResource: "NullPlayer-Silver", withExtension: "wsz",
                                                 subdirectory: "Resources/Skins"))
        let font = try XCTUnwrap(try SkinLoader.shared.load(from: url).genFont)
        let widths = [6, 7, 7, 6, 6, 6, 7, 6, 4, 6, 7, 5, 8, 6, 6, 6, 7, 7, 6, 5, 6, 6, 8, 7, 6, 5]
        for active in [true, false] {
            XCTAssertEqual(alphabet.map { font.letter($0, active: active)?.width }, widths, "active \(active)")
        }
    }

    func testOnlyLettersAreInTheFont() throws {
        let font = try XCTUnwrap(SkinElements.GenFont(sheet: sheet(widths: Array(repeating: 5, count: 26))))
        XCTAssertNotNil(font.letter("a", active: true))
        for character in " 1é[@" as String { XCTAssertNil(font.letter(character, active: true), "\(character)") }
    }

    /// The shape of Technics SL1200 Turntables' sheet: it ends with the Z, with no separator after it. (That skin's
    /// letters are too faint to be used.)
    func testTheLastLetterMayEndAtTheSheetsEdge() throws {
        let font = try XCTUnwrap(SkinElements.GenFont(sheet: sheet(widths: Array(repeating: 5, count: 26), width: 156, height: 103)))
        XCTAssertEqual(font.letter("Z", active: true)?.width, 5)
        XCTAssertEqual(font.letter("Z", active: false)?.width, 5)
    }

    /// Winamp's own skin: the lines are compressed, and end after the Z.
    func testTheLastLetterMayEndWhereTheSheetIsTransparent() throws {
        let skipped = (88..<103).flatMap { y in (156..<194).map { (x: $0, y: y, rgb: [0, 0, 0, 0] as RGB) } }
        let font = try XCTUnwrap(SkinElements.GenFont(sheet: sheet(widths: Array(repeating: 5, count: 26), extra: skipped)))
        XCTAssertEqual(font.letter("Z", active: true)?.width, 5)
    }

    /// Dizzyamp V3.5 and Adriana Sklenarikova: two separator columns between some letters.
    func testAGapMayBeTwoColumnsWide() throws {
        // The B, from x 7, starts a column later.
        var changed: [(x: Int, y: Int, rgb: RGB)] = []
        for y in 88..<95 { changed += [(7, y, separator), (8, y, ink)] }
        for y in 96..<103 { changed += [(7, y, separator), (8, y, dim)] }
        let font = try XCTUnwrap(SkinElements.GenFont(sheet: sheet(widths: Array(repeating: 5, count: 26), extra: changed)))
        XCTAssertEqual(font.letter("A", active: true)?.width, 5)
        XCTAssertEqual(font.letter("B", active: true)?.width, 4)
        XCTAssertEqual(font.letter("Z", active: false)?.width, 5)
    }

    func testAnEmptyICellIsNotALetter() {
        // The I, from x 49, has only its background.
        for (top, active) in [(88, true), (96, false)] {
            let empty = (top..<top + 7).map { (x: 49, y: $0, rgb: box) }
            XCTAssertNil(SkinElements.GenFont(sheet: sheet(widths: Array(repeating: 5, count: 26), extra: empty)), "active \(active)")
        }
    }

    /// Winamp's own skin: a separator is told by its top pixel, whatever is below it.
    func testASeparatorMayHaveAnotherShadeBelowItsTop() throws {
        let sheet = sheet(widths: Array(repeating: 5, count: 26), extra: [(6, 89, [51, 209, 255]), (6, 97, [26, 204, 255])])
        let font = try XCTUnwrap(SkinElements.GenFont(sheet: sheet))
        XCTAssertEqual(font.letter("A", active: true)?.width, 5)
        XCTAssertEqual(try pixels(XCTUnwrap(font.letter("B", active: false))).first?.first, dim)
    }

    /// Pioneer HiFi 1.1: TEXT.BMP's letters can be read, these can't.
    func testLettersThatCannotBeReadAreNotUsed() {
        let five = Array(repeating: 5, count: 26)
        XCTAssertNil(SkinElements.GenFont(sheet: sheet(widths: five, ink: [50, 60, 90])))
        XCTAssertNotNil(SkinElements.GenFont(sheet: sheet(widths: five, ink: [120, 120, 120])))
    }

    func testASheetWithoutEveryLetterHasNoFont() {
        let five = Array(repeating: 5, count: 26)
        // Bento Classified: boxes with nothing in them.
        XCTAssertNil(SkinElements.GenFont(sheet: sheet(widths: five, lettering: false)))
        // Philips Micro Hi-Fi: one block.
        XCTAssertNil(SkinElements.GenFont(sheet: sheet(widths: five, lettering: false, separated: false)))
        // My Sony Tape Deck: nothing.
        XCTAssertNil(SkinElements.GenFont(sheet: sheet(widths: [])))
        XCTAssertNil(SkinElements.GenFont(sheet: sheet(widths: Array(repeating: 5, count: 25))))
        XCTAssertNil(SkinElements.GenFont(sheet: sheet(widths: five, inactiveWidths: [])))
        XCTAssertNil(SkinElements.GenFont(sheet: sheet(widths: five, height: 102)))
        XCTAssertNil(SkinElements.GenFont(sheet: sheet(widths: five, height: 50)))
    }
}
