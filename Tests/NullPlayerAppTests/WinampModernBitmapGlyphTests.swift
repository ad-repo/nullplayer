import XCTest
@testable import NullPlayer

/// #983: a bitmap font draws an accented letter as its plain letter, not as a space.
final class WinampModernBitmapGlyphTests: XCTestCase {
    func testAnAccentedLetterDrawsAsItsPlainLetter() {
        XCTAssertEqual(cell("é"), cell("e"))
        XCTAssertEqual(cell("ñ"), cell("n"))
        XCTAssertEqual(cell("ü"), cell("u"))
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

    private func cell(_ character: Character) -> [Int]? {
        WasabiSceneRenderer.bitmapGlyphCell(character).map { [$0.0, $0.1] }
    }
}
