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
    /// The skin's own band sliders, in a form or the deck.
    case equalizer(AIMPSkinEqualizerPlace)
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
            self = Self.deckPlaylist(flow).map { .deck(site: $0.site, pages: []) } ?? .none
        // A library form is the skin's only while it is docked in the deck now (it never opens a window
        // of its own, `AIMPSkin`): undocked, by its site or a script's `Undock`, NullPlayer's window serves.
        // With none, the deck's own library lists, on the tabbed page that holds them (FUi's `Library`).
        case .library:
            let own = skin.companions(.library).filter { flow.isDocked($0.name) }
            if !own.isEmpty { self = .forms(own); return }
            self = Self.deckLibrary(flow).map { .deck(site: $0.site, pages: $0.pages) } ?? .none
        // The band sliders wherever the skin has them, else the form AIMP's equalizer action shows.
        case .equalizer:
            if let place = AIMPSkinEqualizerPlace(flow) { self = .equalizer(place); return }
            let own = skin.companions.filter(\.standsForEqualizer)
            self = own.isEmpty ? .none : .forms(own)
        case .video:
            self = .none
        }
    }

    /// The skin's forms for it; none for one in the deck, or an equalizer on another list's form.
    var forms: [AIMPSkin.Companion] {
        switch self {
        case .forms(let forms): return forms
        case .equalizer(let place): return place.closes ? [place.form].compactMap { $0 } : []
        case .deck, .none: return []
        }
    }

    /// Whether a toggle of it, shown, puts it away.
    var toggleCloses: Bool {
        if case .equalizer(let place) = self { return place.closes }
        return true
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
        case .equalizer(let place): return place.isShown(flow)
        case .none: return false
        }
    }

    /// Whether the skin shows it only in its deck: the deck's own list, or forms of its own for it, every
    /// visible one docked (none in a window of its own).
    func isDeckOnly(_ flow: AIMPSkinDataflow) -> Bool {
        switch self {
        // The deck's own list (CyberLink PowerPlayer's, Crysis 2 Nanosuite's dock site) lives in it.
        case .deck: return true
        case .forms(let forms):
            let shown = forms.filter { flow.isVisible($0.name) }
            return !shown.isEmpty && shown.allSatisfy { flow.isDocked($0.name) }
        // Never a list's source.
        case .equalizer, .none: return false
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
    private static func deckPlaylist(_ flow: AIMPSkinDataflow) -> DeckSite? {
        deckSite(flow, sitedFirst: false, isSite: { $0.caseInsensitiveCompare("PlaylistFrame") == .orderedSame }) {
            if case .playlist = $0 { true } else { false }
        }
    }

    /// Where the main form draws library lists: its own, or its library form's while a script has them in
    /// the deck (Soot's `AIOMode`, in a wide window). `.some(site)`, what the skin's library key shows
    /// them by: the page the user turns to (FUi's `Library`, beside its `Playlists`), or an item that
    /// starts hidden (Office2016's `Library_TAB`); `.some(nil)` where they are always there; nil where
    /// the deck draws none.
    private static func deckLibrary(_ flow: AIMPSkinDataflow) -> DeckSite? {
        deckSite(flow, sitedFirst: true, isSite: { isTurnedPage($0, flow) || startsHidden($0, flow) }) {
            switch $0 {
            case .libraryTree, .libraryTable: true
            default: false
            }
        }
    }

    /// Whether `name` is a tabbed group's page the user turns to, not one the group follows something else to.
    private static func isTurnedPage(_ name: String, _ flow: AIMPSkinDataflow) -> Bool {
        flow.skin.index.tabOf[name].map { flow.isTurnedByUser($0.group) } ?? false
    }

    /// Whether item `name` starts hidden with no binding to show it: only a key or a script does.
    private static func startsHidden(_ name: String, _ flow: AIMPSkinDataflow) -> Bool {
        flow.skin.index.hiddenItems.contains(name) && flow.skin.index.byName[name]?.gates.isEmpty == true
    }

    /// Where the deck draws a surface: the innermost item around its first control that passes `isSite`
    /// (nil where none does), and the pages the user turns on the way down to it.
    private struct DeckSite {
        let site: String?
        let pages: [String]
    }

    /// The first control the main form holds now (`AIMPSkinDataflow.items(in:)`) that `holds` passes, with its
    /// site (`DeckSite`), or nil where the deck has none. With `sitedFirst` (the library), a control with no site
    /// around it is kept only as a fallback: a site-bearing one further on wins (Luminescence AIO's library tree,
    /// in a side panel that follows the page its table is on, gives way to a table with a site). Without it (the
    /// playlist), the first holder wins, sited or not, as it always has.
    private static func deckSite(_ flow: AIMPSkinDataflow, sitedFirst: Bool, isSite: (String) -> Bool,
                                 holds: (AIMPControlClass) -> Bool) -> DeckSite? {
        // `route`: the turned pages above `item`, outermost first. `ancestors`: the items above it, by identity:
        // a script's `Parent :=` onto a same-named holder can put an item under its own descendant, which a
        // name-based walk would follow round and round (layout guards the same way, `MeasureCache.laying`).
        func find(_ item: AIMPSkinItem, route: [String], site: DeckSite?, ancestors: Set<ObjectIdentifier>) -> DeckSite? {
            guard !ancestors.contains(ObjectIdentifier(item)) else { return nil }
            let ancestors = ancestors.union([ObjectIdentifier(item)])
            let site = item.name.flatMap { isSite($0) ? DeckSite(site: $0, pages: route) : nil } ?? site
            if flow.controls(in: item, own: item.controls).contains(where: { holds($0.kind) }) {
                return site ?? DeckSite(site: nil, pages: [])
            }
            let below = item.name.flatMap { isTurnedPage($0, flow) ? route + [$0] : nil } ?? route
            var siteless: DeckSite?
            for child in flow.items(in: item) {
                guard let found = find(child, route: below, site: site, ancestors: ancestors) else { continue }
                if found.site != nil || !sitedFirst { return found }
                siteless = siteless ?? found
            }
            return siteless
        }
        return flow.skin.index.form(nil).flatMap { find($0, route: [], site: nil, ancestors: []) }
    }
}
