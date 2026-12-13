import XCTest
@testable import NullPlayer

/// #983: a bitmap font draws an accented letter as its plain letter, not as a space.
final class WinampModernBitmapGlyphTests: XCTestCase {
    func testAnAccentedLetterDrawsAsItsPlainLetter() {
        XCTAssertEqual(cell("é"), cell("e"))
        XCTAssertEqual(cell("ñ"), cell("n"))
        XCTAssertEqual(cell("ü"), cell("u"))
    }

    func testAnUppercaseAccentedLetterDrawsAsItsPlainLetter() {
        XCTAssertEqual(cell("É"), cell("e"))
    }

    func testTheSheetsOwnAccentedRowKeepsItsCells() {
        XCTAssertEqual(cell("å"), [0, 2])
        XCTAssertEqual(cell("ö"), [1, 2])
        XCTAssertEqual(cell("ä"), [2, 2])
        XCTAssertEqual(cell("â"), cell("a"))
    }

    func testACharacterWithNoLetterHasNoCell() {
        XCTAssertNil(cell("♥"))
        XCTAssertNil(cell("日"))
    }

    /// Lowercases first, as `drawBitmapText` does before it looks a glyph up.
    private func cell(_ character: Character) -> [Int]? {
        WasabiTextMetrics.glyphCell(Character(character.lowercased())).map { [$0.0, $0.1] }
    }
}
