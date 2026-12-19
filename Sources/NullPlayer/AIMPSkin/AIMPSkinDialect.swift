import Foundation

/// What a skin's file format decides about reading and laying it out, taken once from its archive
/// (`AIMPSkin.load`) and held on its index, so no reader tests `archive.format` itself.
struct AIMPSkinDialect: Sendable, Equatable {
    /// A flat colour with no alpha is a Delphi colour, opaque (`.acs3`), rather than a clear ARGB one
    /// (`.acs4` on: Arc's playlist `BackgroundColor` `0`): the playlist's and the equalizer lines'.
    /// A library list's and a spectrum's go by `delphiControlColors`.
    var delphiColors: Bool
    /// The playlist is AIMP 2's, one line a track and no group headers: AIMP 5.40 does not open an
    /// AIMP 2 skin, so NullPlayer keeps the list it has drawn them with.
    var classicPlaylist: Bool
    /// The opening window leaves out what the skin's own state hides (`AIMPSkinLayout`'s
    /// `hiddenBySkinState`). Not for an AIMP 3.0 skin (`AIMPSkinAIMP3`): its bindings are the
    /// reader's, not the skin's. An `.acs3` file holding an AIMP 4 form does.
    var sizesBySkinState: Bool
    /// A list the main form holds itself opens at its `SizeMinimal` (`AIMPSkinRenderer`). Not an
    /// AIMP 3.0 skin's: AIMP 5.40 opens it at what its other parts take (Bloom's list, 0 px under its
    /// tab row). An `.acs3` file holding an AIMP 4 form keeps it (Gilly AIO, Electro, Lotex), as does
    /// an AIMP 2 skin, which AIMP 5.40 does not open.
    var listKeepsRoom: Bool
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
    /// A library list's flat `Style` colours (`MLTable`'s, `MLGroupingTree`'s) and a spectrum's `Color`
    /// are Delphi ones, opaque, wherever `delphiColors` says so and in `.acs4` too (FUi's
    /// `RowColorSelected` 52479 is yellow, as AIMP 5.40's converter writes it over as ARGB; Protoss's
    /// spectrum `16695823` is light blue in AIMP 5.40, not orange); ARGB in `.acs5`. No `.acs3` or AIMP 2
    /// skin in the corpus has a library list.
    var delphiControlColors: Bool

    /// `.acs4` and `.acs5`, and a project folder.
    static let modern = Self(delphiColors: false)

    init(delphiColors: Bool, classicPlaylist: Bool = false, sizesBySkinState: Bool = true, listKeepsRoom: Bool = true,
         controlsOutliveItems: Bool = false, windowWidthFixed: Bool = false, aimp5Equalizer: Bool = false,
         placedFormsTakeDeckHeight: Bool = true, delphiControlColors: Bool = false) {
        (self.delphiColors, self.classicPlaylist, self.sizesBySkinState) = (delphiColors, classicPlaylist, sizesBySkinState)
        (self.listKeepsRoom, self.controlsOutliveItems, self.windowWidthFixed)
            = (listKeepsRoom, controlsOutliveItems, windowWidthFixed)
        (self.aimp5Equalizer, self.placedFormsTakeDeckHeight) = (aimp5Equalizer, placedFormsTakeDeckHeight)
        self.delphiControlColors = delphiControlColors
    }

    init(_ archive: AIMPSkinArchive) {
        let format = archive.format, fromINI = archive.mainINI != nil, isAIMP3 = archive.isAIMP3
        self.init(delphiColors: format == .acs3 || format == .acsp, classicPlaylist: format == .acsp, sizesBySkinState: !fromINI,
                  listKeepsRoom: !isAIMP3, controlsOutliveItems: fromINI, windowWidthFixed: format == .acsp,
                  aimp5Equalizer: format == .acs5, placedFormsTakeDeckHeight: !isAIMP3,
                  delphiControlColors: format == .acs3 || format == .acsp || format == .acs4)
    }
}
