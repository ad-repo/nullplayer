/// Where a skin draws an equalizer of its own: wherever it holds the band sliders
/// (`AIMPSkinIndex.equalizerPaths`), whatever the form is called (ZEN's `EquaForm`, Kenwood KX-4520's
/// deck). A form with the curve alone (Prolux's `EqualizerFrame`) is none: its bands cannot be moved,
/// so NullPlayer's window serves.
struct AIMPSkinEqualizerPlace {
    /// The form that holds it; nil for the deck.
    let form: AIMPSkin.Companion?
    /// The named items around its sliders, outermost first.
    let path: [String]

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
            let places = (index.equalizerPaths[form?.name ?? ""] ?? []).map { Self(form: form, path: $0) }.filter { $0.turnable(flow) }
            if let place = places.first(where: { $0.isShown(flow) }) ?? places.first {
                self = place
                return
            }
        }
        return nil
    }

    private init(form: AIMPSkin.Companion?, path: [String]) {
        (self.form, self.path) = (form, path)
    }

    /// Whether a toggle puts it away: only a window of its own. One in the deck, or on a page of the
    /// skin's playlist, is only ever opened, as a `.wmz` skin's is.
    var closes: Bool { form?.role == .other }

    /// Whether its pages can turn on. A page whose gate reads off turns on only by a counter that the
    /// group's `ActivePage` binds; Kubeba's `B_Menu_3` page is gated by a counter that binds nothing, so
    /// it never opens and NullPlayer's window serves (AIMP_TASKS row 200). A window of its own opens
    /// whatever page it is on, and its own keys turn it (Alchemy's `Equalizer`).
    private func turnable(_ flow: AIMPSkinDataflow) -> Bool {
        closes || path.allSatisfy { name in
            guard let tab = flow.skin.index.tabOf[name], !flow.pageIsOn(tab.group, page: tab.index) else { return true }
            return flow.pageCounter(tab.group) != nil
        }
    }

    func isShown(_ flow: AIMPSkinDataflow) -> Bool {
        guard path.allSatisfy({ flow.isOnActivePage($0) }) else { return false }
        // A window that hides its sliders while the equalizer is off (CD-BOX) is open all the same.
        if let form { return flow.isVisible(form.name) }
        return path.allSatisfy { flow.value($0, "Visibility") != 0 }
    }

    /// What `AIMPSkinRuntime.setVisible` changes to show it: its form, or the deck's hidden items
    /// around it, and the tabbed pages.
    // ponytail: an item a counter shows is shown over its binding, so the skin's key takes one more
    // press to hide it; turn the counter instead if that is reported.
    func reveal(_ flow: AIMPSkinDataflow) -> (changes: [(name: String, visible: Bool)], decks: [(site: String, pages: [String], visible: Bool)]) {
        let pages = path.filter { flow.skin.index.tabOf[$0] != nil }
        let hidden = form.map { [$0.name] } ?? path.filter { !pages.contains($0) && flow.value($0, "Visibility") == 0 }
        return (hidden.map { ($0, true) }, pages.last.map { [($0, Array(pages.dropLast()), true)] } ?? [])
    }
}
