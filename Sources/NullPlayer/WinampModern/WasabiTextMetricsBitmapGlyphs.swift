import Foundation

/// Where a bitmap font's glyphs sit on its sheet. Kept apart from `WasabiTextMetrics.swift`, which is
/// past 1k lines; `BitmapRun` there reads these cells for its advances.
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

    /// The cell `character` draws from: its own, or else its letter without the accent — `é` is
    /// `e`, as in Winamp's classic text font. Nil when neither has a cell (drawn as a space).
    static func glyphCell(_ character: Character) -> (Int, Int)? {
        if let cell = glyphPositions[character] { return cell }
        let base = String(character).decomposedStringWithCompatibilityMapping.unicodeScalars
            .filter { $0.properties.generalCategory != .nonspacingMark }
        guard base.count == 1, let scalar = base.first else { return nil }
        return glyphPositions[Character(scalar)]
    }
}
