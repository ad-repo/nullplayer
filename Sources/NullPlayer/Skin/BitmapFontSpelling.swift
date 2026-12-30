import Foundation

/// How a character is spelled in a skin's bitmap font, which has cells for a few dozen characters.
/// Classic's TEXT.BMP and a `.wal` skin's `<bitmapfont>` share the rule; each has its own cells.
enum BitmapFontSpelling {
    /// Uppercase characters with no compatibility decomposition onto the usual cells.
    private static let standIns: [Character: String] = [
        "‘": "'", "’": "'", "‚": "'", "‛": "'", "′": "'", "`": "'", "´": "'",
        "“": "\"", "”": "\"", "„": "\"", "‟": "\"", "″": "\"", "«": "\"", "»": "\"",
        "‐": "-", "‑": "-", "‒": "-", "–": "-", "—": "-", "―": "-", "−": "-",
        "Ø": "O", "Æ": "AE", "Œ": "OE", "Ł": "L", "Đ": "D", "Ð": "D", "Þ": "TH",
    ]

    /// The characters to draw for the uppercase `character`: itself, else its stand-in, else its letters
    /// without their accents. Nil when none of them has a cell.
    static func spelling(of character: Character, hasCell: (Character) -> Bool) -> String? {
        if hasCell(character) { return String(character) }
        if let standIn = standIns[character] { return standIn.allSatisfy(hasCell) ? standIn : nil }
        // NFKD splits `É` into `E` + accent and `Ⅱ` into `II`; drop the accents, keep the letters.
        let scalars = String(character).decomposedStringWithCompatibilityMapping.unicodeScalars
            .filter { $0.properties.generalCategory != .nonspacingMark }
        let base = String(String.UnicodeScalarView(scalars)).uppercased()
        return !base.isEmpty && base.allSatisfy(hasCell) ? base : nil
    }
}
