import Foundation

/// Where a bitmap font's glyphs sit on its sheet. Its own file: `WasabiTextMetrics.swift` is near 1k
/// lines.
extension WasabiTextMetrics {
    /// Where each character sits in a bitmap-font sheet, as `(column, row)`.
    ///
    /// Winamp's sheet is three rows of glyphs. The accented row used to be appended to the second
    /// one, which put it past column 32 — outside every real sheet, so those glyphs cropped out of
    /// bounds and drew nothing.
    ///
    /// The space is not here: `spaceCell` finds the sheet's blank cell.
    ///
    /// Built once. It was built per call — a three-row `[Character]` array and the derived
    /// dictionary, per string per frame — in the path a bitmap-font skin takes for every playlist
    /// row.
    private static let glyphPositions: [Character: (Int, Int)] = {
        let rows = [Array("abcdefghijklmnopqrstuvwxyz\"@"),
                    Array("0123456789….:()-'!_+\\/[]^&%,=$#"),
                    Array("åöä?*")]
        var positions: [Character: (Int, Int)] = [:]
        for (row, characters) in rows.enumerated() {
            for (column, character) in characters.enumerated() { positions[character] = (column, row) }
        }
        return positions
    }()

    /// The cell the lowercase `character` draws from, by the rule Classic's TEXT.BMP has too
    /// (`BitmapFontSpelling`): its own, or else its stand-in's (`’` is `'`), or its letter's without the
    /// accent (`é` is `e`). Nil when none has a cell, or it takes two (`æ`): drawn as a space.
    static func glyphCell(_ character: Character) -> (Int, Int)? {
        if let cell = glyphPositions[character] { return cell }
        let uppercase = character.uppercased()
        guard uppercase.count == 1,
              let spelling = BitmapFontSpelling.spelling(of: Character(uppercase), hasCell: { position(of: $0) != nil }),
              spelling.count == 1, let letter = spelling.first else { return nil }
        return position(of: letter)
    }

    private static func position(of uppercase: Character) -> (Int, Int)? {
        uppercase.lowercased().first.flatMap { glyphPositions[$0] }
    }
}
