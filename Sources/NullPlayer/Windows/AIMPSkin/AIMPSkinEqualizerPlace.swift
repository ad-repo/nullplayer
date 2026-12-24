/// Where a skin draws an equalizer of its own: wherever it holds the band sliders
/// (`AIMPSkinIndex.equalizerPaths`), whatever the form is called (ZEN's `EquaForm`, Kenwood KX-4520's
/// deck). A form with the curve alone (Prolux's `EqualizerFrame`) is none: its bands cannot be moved,
/// so NullPlayer's window serves.
struct AIMPSkinEqualizerPlace {
    /// The form that holds it; nil for the deck.
    let form: AIMPSkin.Companion?
    /// The named items and controls around its sliders, outermost first.
    let path: [String]
    /// Whether a toggle puts it away: only a window of its own, undocked. One in the deck, or on a page
    /// of the skin's playlist, is only ever opened, as a `.wmz` skin's is.
    let closes: Bool

    /// The skin's equalizer form first, then the deck, then any other form's equalizer page (Pioneer
    /// RT-707's playlist window). In each, the sliders on screen now, else the first written.
    init?(_ flow: AIMPSkinDataflow) {
        let index = flow.skin.index
        let forms: [AIMPSkin.Companion] = flow.skin.companions.filter {
            // The Mini Player's own strip comes and goes with it.
            ($0.ownWindow || flow.isDocked($0.name)) && $0.master != AIMPFormRole.miniPlayerForm && $0.name != AIMPFormRole.miniPlayerForm
        }
        let named: [AIMPSkin.Companion?] = AIMPSkinSurfaceSource.equalizerForms(flow.skin)
            .filter { form in forms.contains { $0.name == form.name } }
        let candidates: [AIMPSkin.Companion?] = named + [nil] + forms
        for form in candidates {
            let route = form.map { Self.siteRoute($0.name, flow) } ?? []
            let places = (index.equalizerPaths[form?.name ?? ""] ?? []).map { Self(form: form, path: route + $0, flow: flow) }.filter { $0.turnable(flow) }
            if let place = places.first(where: { $0.isShown(flow) }) ?? places.first {
                self = place
                return
            }
        }
        return nil
    }

    /// The named items a docked form's dock site sits in, outermost first, the site last: its deck tabs among
    /// them, which turn to it. Off their page the form is not drawn, though its own `Visible` reads on.
    private static func siteRoute(_ form: String, _ flow: AIMPSkinDataflow) -> [String] {
        guard flow.isDocked(form), let site = flow.skin.index.siteOf[form] else { return [] }
        var route = [site]
        // The bound keeps a malformed parent chain from looping.
        while route.count < 64, let parent = flow.parent(of: route[0]) { route.insert(parent, at: 0) }
        return route
    }

    private init(form: AIMPSkin.Companion?, path: [String], flow: AIMPSkinDataflow) {
        (self.form, self.path) = (form, path)
        closes = form.map { $0.role == .other && $0.ownWindow && !flow.isDocked($0.name) } ?? false
    }

    /// Whether its pages can turn on. A page whose gate reads off turns on only by a counter, one the
    /// group's `ActivePage` binds or the gate itself reads (Kubeba's `B_Menu_3`, A186);
    /// with neither it never opens, and NullPlayer's window serves. A window of its own opens whatever
    /// page it is on, and its own keys turn it (Alchemy's `Equalizer`).
    private func turnable(_ flow: AIMPSkinDataflow) -> Bool {
        closes || (path.allSatisfy { name in
            guard let tab = flow.skin.index.tabOf[name], !flow.pageIsOn(tab.group, page: tab.index) else { return true }
            return flow.counterOpensPage(tab.group, page: tab.index)
        } && turnsAgree(flow))
    }

    /// Each page is turned from the state as it stands, so nested pages that need two positions of one counter
    /// would each pass alone; the route opens in one state, which holds one position, or not at all.
    private func turnsAgree(_ flow: AIMPSkinDataflow) -> Bool {
        let turns = path.compactMap { name -> (counter: String, position: Int)? in
            guard let tab = flow.skin.index.tabOf[name], !flow.pageIsOn(tab.group, page: tab.index) else { return nil }
            return flow.counterTurn(tab.group, to: tab.index)
        }
        return turns.allSatisfy { turn in turns.allSatisfy { $0.counter != turn.counter || $0.position == turn.position } }
    }

    func isShown(_ flow: AIMPSkinDataflow) -> Bool {
        guard path.allSatisfy({ flow.isOnActivePage($0) }) else { return false }
        if let form, !flow.isVisible(form.name) { return false }
        // A window that hides its sliders while the equalizer is off (CD-BOX) is open all the same.
        return closes || path.allSatisfy { shows($0, flow) }
    }

    /// Whether a named item or control around the sliders shows. `Visibility` reads items by name only, so a
    /// control is asked for its own `isShown` (its `InitialVisible` and bindings), as the script restyled it:
    /// the copy layout draws, whose `InitialVisible` a script may have set.
    private func shows(_ name: String, _ flow: AIMPSkinDataflow) -> Bool {
        guard case .control(let control)? = flow.skin.index.byName[name] else { return flow.value(name, "Visibility") != 0 }
        return flow.isShown(flow.skin.index.control(control, restyledBy: flow.state.script))
    }

    /// What `AIMPSkinRuntime.setVisible` changes to show it: its form, or the deck's hidden items
    /// around it, and the tabbed pages.
    // ponytail: an item a counter shows is shown over its binding, so the skin's key takes one more
    // press to hide it; turn the counter instead if that is reported.
    func reveal(_ flow: AIMPSkinDataflow) -> (changes: [(name: String, visible: Bool)], decks: [(site: String, pages: [String], visible: Bool)]) {
        let pages = path.filter { flow.skin.index.tabOf[$0] != nil }
        let hiddenAround = closes ? [] : path.filter { !pages.contains($0) && !shows($0, flow) }
        let hidden = (form.map { [$0.name] } ?? []) + hiddenAround
        return (hidden.map { ($0, true) }, pages.last.map { [($0, Array(pages.dropLast()), true)] } ?? [])
    }
}
