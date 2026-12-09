import Foundation

extension AIMPSkinDataflow {
    /// What `name`'s `Visibility` bindings say now (1 shown, 0 hidden), its mirror's `Visibility`
    /// link left out as drawing leaves it (`isMirror`), any other link to the mirror kept; nil with
    /// none. An override of its `Visible` holds until this changes (`AIMPSkinState.handBack`).
    func visibilityGate(_ name: String) -> Double? {
        gatesOpen(skin.index.byName[name]?.gates ?? [], of: name).map { $0 ? 1 : 0 }
    }
}

extension AIMPSkinState.Held where Value == Bool, Gate == Double {
    /// Shown or hidden over `Visibility` bindings (`visibilityGate`), as a script, a close or a menu
    /// sets it.
    static var visible: Self { .init(field: \.visible, gate: \.visibleGate) { $0.visibilityGate($1) } }
}
