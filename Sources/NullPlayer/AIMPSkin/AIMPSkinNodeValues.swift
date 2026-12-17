import Foundation

extension AIMPNode {
    /// A property's value, else its link, else its nested `ID`: the picture, script or handler a
    /// control or item names through it (`Skin`, `OnClick`, `Texture`).
    var reference: String? {
        if let value = self["value"], !value.isEmpty { return value }
        if let link = self["link"], !link.isEmpty { return link }
        return named["ID"]?["value"]
    }

    /// A list of integers as AIMP writes one, comma-separated (`Size` "300,120", `AlignmentMargins`
    /// "0,4,0,4"); what does not read as a number is left out, and one past a million either way is
    /// held there, keeping its place: no skin's geometry comes near, and the layout adds and negates
    /// these (`ContentExtends`), which would trap on `Int.max` or `Int.min`.
    static func numbers(_ text: String?) -> [Int] {
        (text ?? "").split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }.map(held)
    }

    /// A geometry number held to a million either way, as `numbers` holds each.
    static func held(_ number: Int) -> Int { min(max(number, -1_000_000), 1_000_000) }

    /// "w,h": a size, else nil where the text is not two numbers (`numbers`' reading).
    static func size(_ text: String?) -> CGSize? {
        let numbers = numbers(text)
        return numbers.count == 2 ? CGSize(width: numbers[0], height: numbers[1]) : nil
    }

    /// A list of numbers as the skin wrote it, fractions and all, unheld: what a script reads back
    /// (`PlaceInfo` margins), where `numbers` is what the layout lays out by.
    static func writtenNumbers(_ text: String?) -> [Double] {
        (text ?? "").split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
    }
}

extension AIMPSkinColor {
    /// Delphi's `clNone` and `clDefault`: no colour.
    static let delphiNone: UInt32 = 0x1FFF_FFFF
    static let delphiDefault: UInt32 = 0x2000_0000

    /// Whether a colour value is Delphi's `clNone` or `clDefault`: no colour, on the Delphi path and
    /// as an ARGB property alike (`AIMPSkinColor.init?`).
    static func isNoColour(_ raw: UInt32) -> Bool { raw == delphiNone || raw == delphiDefault }

    /// A Delphi `TColor` ($00BBGGRR) as ARGB; one with the top byte set is ARGB already, except the
    /// system colours ($FF0000xx: the window text's, 8, is black) and `clNone`/`clDefault`, which are
    /// clear (an `.acs3` equalizer display's `ColorPreamp` `clNone` draws no line).
    static func argb(delphi value: Int64) -> UInt32 {
        let raw = UInt32(truncatingIfNeeded: value)
        if isNoColour(raw) { return 0 }
        if raw & 0xFF00_0000 != 0 {
            // A system colour is `0xFF0000NN`; any other alpha byte keeps the value (`0x01000020` is a
            // nearly clear colour, not black).
            guard raw >> 24 == 0xFF, raw & 0x00FF_FFFF < 0x40 else { return raw }
            return [5: 0xFFFF_FFFF, 15: 0xFFF0_F0F0, 13: 0xFF33_99FF][Int(raw & 0xFF)] ?? 0xFF00_0000
        }
        return 0xFF00_0000 | (raw & 0xFF) << 16 | (raw & 0xFF00) | (raw >> 16) & 0xFF
    }
}
