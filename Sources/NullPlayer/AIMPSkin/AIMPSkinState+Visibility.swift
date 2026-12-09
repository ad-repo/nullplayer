import Foundation

extension AIMPSkinDataflow {
    /// What `name`'s `Visibility` bindings say now (1 shown, 0 hidden), its mirror's `Visibility`
    /// link left out as drawing leaves it (`isMirror`), any other link to the mirror kept; nil with
    /// none. An override of its `Visible` holds until this changes (`AIMPSkinState.handBack`).
    /// An item in a loop of such bindings (`AIMPSkinIndex.loopItems`) is read as if not overridden:
    /// its own override reaches it back round the loop (Loreen's equalizer key shows `_equalizer`,
    /// `_playlist` reads that and hides, and `_equalizer`'s binding, reading the hidden playlist,
    /// moves to shown), which would hand the key's override straight back.
    func visibilityGate(_ name: String) -> Double? {
        let gates = skin.index.byName[name]?.gates ?? []
        guard skin.index.loopItems.contains(name), state.script[name].visible != nil else {
            return gatesOpen(gates, of: name).map { $0 ? 1 : 0 }
        }
        var bare = state
        bare.script[name].visible = nil
        return AIMPSkinDataflow(skin: skin, host: host, state: bare).gatesOpen(gates, of: name).map { $0 ? 1 : 0 }
    }
}

extension AIMPSkinState.Held where Value == Bool, Gate == Double {
    /// Shown or hidden over `Visibility` bindings (`visibilityGate`), as a script, a close or a menu
    /// sets it.
    /// Setting one item of a loop of `Visibility` bindings (`AIMPSkinIndex.loopPartners`) hands
    /// the others back to their bindings, which then read it: AIMP pushes the change on. Left set,
    /// Loreen's equalizer key, then its playlist key, left both panels shown, the playlist drawn
    /// over the equalizer and the equalizer key toggling it unseen.
    static var visible: Self {
        var held = Self(field: \.visible, gate: \.visibleGate) { $0.visibilityGate($1) }
        held.releases = { flow, name in flow.skin.index.loopPartners[name] ?? [] }
        return held
    }
}
