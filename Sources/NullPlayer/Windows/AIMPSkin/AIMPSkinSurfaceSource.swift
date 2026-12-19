import Foundation

/// Where an AIMP skin draws one of NullPlayer's surfaces (playlist, library, equalizer), worked
/// out once per surface for every question the window controller answers about it
/// (`drawsSurface`, `isShowingSurface`, `revealSurface`, a skin switch's carry): the AIMP
/// counterpart of `.wal`'s `WinampModernSurfaceTarget` and `.wmz`'s `WMPSkinSurfaces`.
enum AIMPSkinSurfaceSource {
    /// Forms of the skin's own, in windows or docked in its deck (Bliss's playlist, Kenwood's EQ
    /// unit, an AIMP 3.0 skin's floating `EqualizerFrame`); a library only docked.
    case forms([AIMPSkin.Companion])
    /// The main form draws it itself. `site` is the item that holds it and the skin's key shows
    /// and hides (an AIMP 3.0 deck's `PlaylistFrame` dock site: Crysis 2 Nanosuite; FUi's `Library`
    /// page); nil where it is always there (CyberLink PowerPlayer's list). `pages` are the tabbed
    /// pages around `site`, outermost first, that must be on for it to show (empty for a site on the
    /// main form's own pages).
    case deck(site: String?, pages: [String])
    /// The skin draws none: NullPlayer's window serves.
    case none

    /// `flow` is the skin's live state, so a library form a script docks or undocks changes the answer.
    init(_ surface: SkinSurface, flow: AIMPSkinDataflow?) {
        guard let flow else { self = .none; return }
        let skin = flow.skin
        switch surface {
        // A dock-only playlist form undocked is NullPlayer's window's, as a library form's is below.
        case .playlist:
            let own = skin.companions(.playlist).filter { $0.ownWindow || flow.isDocked($0.name) }
            if !own.isEmpty { self = .forms(own); return }
            // Not its tabbed pages: AIMP 5.40 opens Hitachi DA-1000 on its CD page and Easiness_2 on its
            // library with a playlist playing, so a playlist shown does not turn the pages around it.
            self = Self.deckPlaylist(skin).map { .deck(site: $0.site, pages: []) } ?? .none
        // A library form is the skin's only while it is docked in the deck now (it never opens a window
        // of its own, `AIMPSkin`): undocked, by its site or a script's `Undock`, NullPlayer's window serves.
        // With none, the deck's own library lists, on the tabbed page that holds them (FUi's `Library`).
        case .library:
            let own = skin.companions(.library).filter { flow.isDocked($0.name) }
            if !own.isEmpty { self = .forms(own); return }
            self = Self.deckLibrary(skin).map { .deck(site: $0.site, pages: $0.pages) } ?? .none
        // Only the form AIMP's equalizer action shows: other skins' equalizer forms are their own keys'
        // to show, NullPlayer's window beside them.
        case .equalizer:
            let own = skin.companions.filter(\.standsForEqualizer)
            self = own.isEmpty ? .none : .forms(own)
        case .video:
            self = .none
        }
    }

    /// The skin's forms for it; none for one in the deck.
    var forms: [AIMPSkin.Companion] {
        if case .forms(let forms) = self { return forms }
        return []
    }

    var drawsSurface: Bool {
        if case .none = self { return false }
        return true
    }

    /// Whether the skin's state in `flow` shows the surface: one of its forms, in its window or in its dock
    /// site on the deck; the deck's own, while the item holding it shows and every tabbed page around it is
    /// the active one.
    func isShown(_ flow: AIMPSkinDataflow) -> Bool {
        switch self {
        case .forms(let forms): return forms.contains { flow.isVisible($0.name) }
        case .deck(let site, let pages):
            guard let site else { return true }
            return (pages + [site]).allSatisfy { flow.isOnActivePage($0) } && flow.value(site, "Visibility") != 0
        case .none: return false
        }
    }

    /// The skin's equalizer forms (`AIMPFormRole.equalizer`, or named for one: AIMP 2's `EquaForm`,
    /// AIMP 3.0's `EqualizerFrame`), which a skin switch opens or closes as the equalizer was.
    static func equalizerForms(_ skin: AIMPSkin) -> [AIMPSkin.Companion] {
        skin.companions.filter { form in
            let name = form.name.lowercased()
            return AIMPFormRole(form.name) == .equalizer || name.contains("equalizer") || name.contains("equaform")
        }
    }

    /// Where the main form draws a playlist of its own (a `PlaylistBox` in the deck): `.some(site)`,
    /// the item named `PlaylistFrame` that holds it where there is one, `.some(nil)` where the list
    /// has no such item around it; nil where the deck draws none.
    private static func deckPlaylist(_ skin: AIMPSkin) -> DeckSite? {
        deckSite(skin, isSite: { $0.caseInsensitiveCompare("PlaylistFrame") == .orderedSame }) {
            if case .playlist = $0 { true } else { false }
        }
    }

    /// Where the main form draws library lists of its own: `.some(page)`, the tabbed group's page that
    /// holds them, whose `Visibility` the skin's library key turns (FUi's `Library`, beside its
    /// `Playlists`); `.some(nil)` where they are always there; nil where the deck draws none.
    private static func deckLibrary(_ skin: AIMPSkin) -> DeckSite? {
        deckSite(skin, isSite: { skin.index.tabOf[$0] != nil }) {
            switch $0 {
            case .libraryTree, .libraryTable: true
            default: false
            }
        }
    }

    /// Where the deck draws a surface: the innermost item around its first control that passes `isSite`
    /// (nil where none does), and the tabbed pages on the way down to it.
    private struct DeckSite {
        let site: String?
        let pages: [String]
    }

    /// The first control in the main form `holds` passes, with its site (`DeckSite`), or nil where the
    /// deck has none.
    private static func deckSite(_ skin: AIMPSkin, isSite: (String) -> Bool, holds: (AIMPControlClass) -> Bool) -> DeckSite? {
        // `route`: the tabbed pages above `item`, outermost first.
        func find(_ item: AIMPSkinItem, route: [String], site: DeckSite?) -> DeckSite? {
            let site = item.name.flatMap { isSite($0) ? DeckSite(site: $0, pages: route) : nil } ?? site
            if item.controls.contains(where: { holds($0.kind) }) { return site ?? DeckSite(site: nil, pages: []) }
            let below = item.name.flatMap { skin.index.tabOf[$0] != nil ? route + [$0] : nil } ?? route
            for child in item.items { if let found = find(child, route: below, site: site) { return found } }
            return nil
        }
        return skin.index.form(nil).flatMap { find($0, route: [], site: nil) }
    }
}
