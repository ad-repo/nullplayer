import Foundation

/// What a skin's file format decides about reading and laying it out, taken once from its archive
/// (`AIMPSkin.load`) and held on its index, so no reader tests `archive.format` itself.
struct AIMPSkinDialect: Sendable, Equatable {
    /// A flat colour with no alpha is a Delphi colour, opaque (`.acs3`), rather than a clear ARGB one
    /// (`.acs4` on: Arc's playlist `BackgroundColor` `0`): the playlist's and the equalizer lines'.
    /// `delphiFlatColors` covers the rest.
    var delphiColors: Bool
    /// The opening window leaves out what the skin's own state hides (`AIMPSkinLayout`'s
    /// `hiddenBySkinState`). Not for an AIMP 3.0 skin (`AIMPSkinAIMP3`): its bindings are the
    /// reader's, not the skin's. An `.acs3` file holding an AIMP 4 form does.
    var sizesBySkinState: Bool
    /// A list the main form holds itself opens at its `SizeMinimal` (`AIMPSkinRenderer`). Not an
    /// AIMP 3.0 skin's: AIMP 5.40 opens it at what its other parts take (Bloom's list, 0 px under its
    /// tab row). An `.acs3` file holding an AIMP 4 form keeps it (Gilly AIO, Electro, Lotex). Not an
    /// AIMP 2 skin's either: its list takes `playlistMinimum` instead, not room for rows.
    var listKeepsRoom: Bool
    /// An AIMP 2 skin's playlist minimum in skin pixels: AIMP 5.40 opens an AIMP 2 window with one
    /// group and one two-line track showing (`aimp2PlaylistMinimum`, measured in
    /// `skills/aimp-skin-guide/reference/format.md`). nil for AIMP 3.0, 4 and 5 skins.
    var playlistMinimum: CGFloat?
    /// A control belongs to the window, not to its item (`AIMPSkinLayout.controls(of:in:)`): it shows
    /// outside its item, and a cover is not cut at the item's edge. AIMP 3.0's and AIMP 2's, placed by `main.ini`
    /// (Vega AIO's equalizer, right of its panel, shows as the window widens); AIMP 4 and 5's are
    /// windows inside their item's.
    var controlsOutliveItems: Bool
    /// A window keeps the width its skin gives it, sized by height alone. AIMP 2.61 does so: Hameleon
    /// All-In-One's 624-px window and Euphoria Remix (All-In-One)'s 628-px one only grow down, into
    /// their playlist, and their equalizer panels have no stretching columns to widen by.
    var windowWidthFixed: Bool
    /// A window `Schema.xml` opens beside the deck opens as tall as the deck (`AIMPSkinRenderer`'s
    /// `placedSize`). Not an AIMP 3.0 skin's equalizer (`EqFrame.xml`, placed by `[EquaForm] Extends`):
    /// AIMP 5.40 opens Siveria's, Sprout's and slim's at their own height beside taller decks, as it
    /// does Crysis 2 Nanosuite's. An `.acs3` file holding an AIMP 4 form takes it (MMD3 Rainbow).
    var placedFormsTakeDeckHeight: Bool
    /// The player's EQ is AIMP 5's 20 bands, numbered from 0 (`.acs5`), rather than AIMP 4's 18 from
    /// 1 (`AIMPSkinPlayerSnapshot.eqBand`).
    var aimp5Equalizer: Bool
    /// A flat colour in `.acs3`, `.acsp` and `.acs4` is a Delphi one, opaque, the rest of the controls
    /// too (FUi's `RowColorSelected` 52479 is yellow, as AIMP 5.40's converter writes it over as ARGB;
    /// Protoss's spectrum `16695823` is light blue in AIMP 5.40, not orange); ARGB in `.acs5`.
    /// `delphiColors` is the stricter one: it leaves `.acs4` out.
    var delphiFlatColors: Bool
    /// A cover display naming neither its cover nor its mask frame takes AIMP 3's: cover 2, mask 3
    /// shaping the artwork only, as AIMP 5.40's `.acs5` conversion of an `.acs3` skin writes them
    /// (27 of 28 three-frame covers, 2026-12-21; `AIMPSkinPainter.drawCoverArt`).
    var aimp3CoverFrames: Bool

    /// `.acs4` and `.acs5`, and a project folder.
    static let modern = Self(delphiColors: false)

    /// The playlist minimum of an AIMP 2 window, in skin pixels (`playlistMinimum`). Measured on three
    /// skins; other AIMP 2 skins may open at a different height.
    static let aimp2PlaylistMinimum: CGFloat = 54

    init(delphiColors: Bool, sizesBySkinState: Bool = true, listKeepsRoom: Bool = true, playlistMinimum: CGFloat? = nil,
         controlsOutliveItems: Bool = false, windowWidthFixed: Bool = false, aimp5Equalizer: Bool = false,
         placedFormsTakeDeckHeight: Bool = true, delphiFlatColors: Bool = false, aimp3CoverFrames: Bool = false) {
        (self.delphiColors, self.sizesBySkinState) = (delphiColors, sizesBySkinState)
        (self.listKeepsRoom, self.playlistMinimum) = (listKeepsRoom, playlistMinimum)
        (self.controlsOutliveItems, self.windowWidthFixed) = (controlsOutliveItems, windowWidthFixed)
        (self.aimp5Equalizer, self.placedFormsTakeDeckHeight) = (aimp5Equalizer, placedFormsTakeDeckHeight)
        (self.delphiFlatColors, self.aimp3CoverFrames) = (delphiFlatColors, aimp3CoverFrames)
    }

    init(_ archive: AIMPSkinArchive) {
        let format = archive.format, fromINI = archive.mainINI != nil, isAIMP3 = archive.isAIMP3
        // `.acsp` is AIMP 2's package (`AIMPSkin.load` reads it as `.aimp2`).
        let isAIMP2 = format == .acsp
        let isDelphiFlat = format == .acs3 || format == .acs4 || isAIMP2
        self.init(delphiColors: format == .acs3 || isAIMP2, sizesBySkinState: !fromINI,
                  listKeepsRoom: !isAIMP3 && !isAIMP2, playlistMinimum: isAIMP2 ? Self.aimp2PlaylistMinimum : nil,
                  controlsOutliveItems: fromINI, windowWidthFixed: isAIMP2,
                  aimp5Equalizer: format == .acs5, placedFormsTakeDeckHeight: !isAIMP3,
                  delphiFlatColors: isDelphiFlat, aimp3CoverFrames: format == .acs3)
    }
}
