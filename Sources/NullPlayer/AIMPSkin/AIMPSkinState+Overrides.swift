import Foundation

/// What a key, a click or a script sets over an object's bindings (a `Visible`, a group's
/// `ActivePage`) holds until the bindings' reading changes, as AIMP's bindings push theirs only
/// when it does: Vega MP-120's script swaps its stop key for an inert one when it stops, and
/// playback started another way (its next key) hands the key back; Sharp GF-777's function switch
/// turns `Function`, whose page follows `FunctionStateCounter`, and `FunctionScript`, bound to the
/// page, raises or folds the antenna and moves the counter after it (ad-repo/nullplayer#939).
/// The reading is recorded as the override is taken afresh, so it holds from there: not from a
/// value seen under an earlier override (Vega MP-120 swaps its stop key on every stop), nor from
/// one missed while none stood. A nil reading (no bindings, or one no value holds) is no reading:
/// it neither hands the object back nor is recorded, and an override with none recorded records
/// the first it sees. A timer's `Accessibility` gate is its own, read every tick whether or not a
/// script switched it (`Engine.fireTimers`).
extension AIMPSkinState {
    /// A field set over bindings (`.visible`, `.page`): the field, where the bindings' reading is
    /// recorded while it is set, that reading, and whether a reading moved from the one recorded
    /// hands the object back (by default, any move).
    struct Held<Value, Gate: Equatable> {
        let field: WritableKeyPath<Object, Value?>
        let gate: WritableKeyPath<Object, Gate?>
        let reading: (AIMPSkinDataflow, String) -> Gate?
        var handsBack: (_ flow: AIMPSkinDataflow, _ name: String, _ last: Gate, _ now: Gate) -> Bool = { _, _, last, now in last != now }
        /// The objects whose own setting of the field `name`'s override hands back to their
        /// bindings, as it is set.
        var releases: (_ flow: AIMPSkinDataflow, _ name: String) -> Set<String> = { _, _ in [] }
    }

    /// Sets `held`'s field of `name` to `value` over its bindings; taken afresh, the reading in
    /// `flow` is recorded.
    mutating func override<Value, Gate>(_ held: Held<Value, Gate>, of name: String, to value: Value, flow: AIMPSkinDataflow) {
        // Others it hands back first, and the reading recorded as they then stand: recorded under
        // their sets, it would move as they go back and hand this set back too.
        let released = held.releases(flow, name).filter { $0 != name && script[$0][keyPath: held.field] != nil }
        for other in released { release(held, of: other) }
        if script[name][keyPath: held.field] == nil || !released.isEmpty {
            let now = released.isEmpty ? flow : AIMPSkinDataflow(skin: flow.skin, host: flow.host, state: self)
            script[name][keyPath: held.gate] = held.reading(now, name)
        }
        script[name][keyPath: held.field] = value
    }

    /// Clears what was set of `held` on `name`, and the reading kept with it.
    mutating func release<Value, Gate>(_ held: Held<Value, Gate>, of name: String) {
        script[name][keyPath: held.field] = nil
        script[name][keyPath: held.gate] = nil
    }

    /// Hands every object whose `held` field is set back to its bindings, field and gate cleared,
    /// once the reading in `flow` has moved from the one recorded as `held.handsBack` says
    /// (`AIMPSkinScript.Engine.settle`); a move that does not is recorded.
    mutating func handBack<Value, Gate>(_ held: Held<Value, Gate>, flow: AIMPSkinDataflow) {
        for name in script.objects.values({ $0[keyPath: held.field] }).keys {
            guard let now = held.reading(flow, name) else { continue }
            if let last = script[name][keyPath: held.gate], held.handsBack(flow, name, last, now) {
                script[name][keyPath: held.field] = nil
                script[name][keyPath: held.gate] = nil
            } else {
                script[name][keyPath: held.gate] = now
            }
        }
    }
}
