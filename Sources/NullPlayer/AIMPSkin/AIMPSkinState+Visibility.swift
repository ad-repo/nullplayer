import Foundation

extension AIMPSkinDataflow {
    /// What `name`'s `Visibility` bindings say now (1 shown, 0 hidden), its mirror's `Visibility`
    /// link left out as drawing leaves it (`isMirror`), any other link to the mirror kept; nil with
    /// none. An override of its `Visible` holds until this changes (`AIMPSkinState.override(visible:of:gateFrom:)`).
    func visibilityGate(_ name: String) -> Double? {
        gatesOpen(skin.index.byName[name]?.gates ?? [], of: name).map { $0 ? 1 : 0 }
    }
}

extension AIMPSkinState {
    /// Shows or hides `name` over its `Visibility` bindings, as a script, a close or a menu does,
    /// until the bindings next change (`override(_:of:to:gate:reading:)`): Vega MP-120 swaps its
    /// stop key on every stop.
    mutating func override(visible: Bool, of name: String, gateFrom flow: AIMPSkinDataflow) {
        override(\.visible, of: name, to: visible, gate: \.visibleGate, reading: flow.visibilityGate(name))
    }
}
