import XCTest
@testable import NullPlayer

/// A bitmap font draws an accented letter as its plain letter, not as a space (#983); the same for curly
/// quotes (#1333).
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

    /// A tag's typographic punctuation: "Don’t" lost its apostrophe.
    func testCurlyQuotesAndDashesDrawAsTheSheetsPlainOnes() {
        for character in "‘’`´′" { XCTAssertEqual(cell(character), cell("'"), "\(character)") }
        for character in "“”„«»" { XCTAssertEqual(cell(character), cell("\""), "\(character)") }
        for character in "‐–—−" { XCTAssertEqual(cell(character), cell("-"), "\(character)") }
        XCTAssertEqual(cell("'"), [16, 1])
        XCTAssertEqual(cell("…"), [10, 1], "the sheet has an ellipsis of its own")
    }

    func testALetterThatDoesNotDecomposeDrawsAsItsStandIn() {
        XCTAssertEqual(cell("ø"), cell("o"))
        XCTAssertEqual(cell("Ł"), cell("l"))
        XCTAssertNil(cell("æ"), "a stand-in of two letters has no one cell")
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
