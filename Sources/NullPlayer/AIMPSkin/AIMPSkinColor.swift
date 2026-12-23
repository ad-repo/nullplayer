import Foundation

/// A colour property, read one way wherever a skin gives one: an ARGB number of its own, as its
/// `value` (LX-tix's `-16777216`, black) or a nested `Value` (Unsquareable's items, the list styles),
/// else the resource its `ID` names, which a script may repoint (`AIMPSkin.color(_:links:)`).
/// `.acs3` and `.acs4` write some colours as Delphi colours instead (`delphi`).
enum AIMPSkinColor: Sendable, Equatable {
    case argb(UInt32)
    case resource(String)

    init?(_ property: AIMPNode?) {
        guard let property else { return nil }
        if let argb = Self.number(property) {
            // Delphi's `clNone` ($1FFFFFFF) and `clDefault` are no colour in an ARGB skin too, not a 12% white: AIMP 5.40
            // draws Bliss Dark SMod's library rows in `clNone` (`RowColor2`) as the pane behind.
            let raw = UInt32(truncatingIfNeeded: argb)
            self = .argb(AIMPSkinColor.isNoColour(raw) ? 0 : raw)
        } else if let name = property.reference {
            self = .resource(name)
        } else {
            return nil
        }
    }

    /// `property` read as its format writes it: with `delphi`, a flat `value` is a Delphi colour
    /// (`delphi(_:)`, opaque); anything else as `init?(_:)` reads it (ARGB, nested or flat, or a
    /// resource). The one rule the playlist's, the equalizer lines', the library lists' and the
    /// spectra's colours share; each passes its own dialect flag.
    init?(_ property: AIMPNode?, delphi: Bool) {
        if delphi, let value = Self.delphi(property) {
            self = .argb(value)
        } else {
            self.init(property)
        }
    }

    /// The property's own ARGB, nil for none or a clear one: what a list's rows and an equalizer
    /// display's lines are drawn in, where a clear colour draws nothing.
    static func visible(_ property: AIMPNode?) -> UInt32? {
        guard case .argb(let argb)? = AIMPSkinColor(property) else { return nil }
        return visible(argb: argb)
    }

    /// `argb`, nil for none or a clear one.
    static func visible(argb: UInt32?) -> UInt32? { argb.flatMap { $0 >> 24 != 0 ? $0 : nil } }

    /// `.acs3`'s colour, a Delphi number as the property's `value` (`ColorContent`, the playlist's
    /// `ItemHighlightColorPlaying`), as ARGB.
    static func delphi(_ property: AIMPNode?) -> UInt32? {
        // A value a script set (`AIMPNode.overriding`) is ARGB already: nil, so it reads as ARGB.
        guard property?["argb"] == nil else { return nil }
        return property?["value"].flatMap { Int64($0) }.map(argb(delphi:))
    }

    /// The number a property holds: its `value`, else a nested `Value`'s.
    static func number(_ property: AIMPNode) -> Int64? {
        (property["value"] ?? property.named["Value"]?["value"]).flatMap { Int64($0) }
    }
}
