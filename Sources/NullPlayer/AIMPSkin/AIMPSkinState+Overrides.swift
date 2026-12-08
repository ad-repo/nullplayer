import Foundation

/// What a key, a click or a script sets over an object's bindings (a `Visible`, a group's
/// `ActivePage`) holds until the bindings' reading changes, as AIMP's bindings push theirs only
/// when it does. The reading is recorded as the override is taken afresh, so it holds from there:
/// not from a value seen under an earlier override, nor from one missed while none stood. A nil
/// reading (no bindings, or one no value holds) is no reading: it neither hands the object back
/// nor is recorded, and an override with none recorded records the first it sees. A timer's
/// `Accessibility` gate is its own, read every tick whether or not a script switched it
/// (`Engine.fireTimers`).
extension AIMPSkinState {
    /// Sets `field` of `name` to `value` over its bindings; taken afresh, `reading` is recorded in `gate`.
    mutating func override<Value, Gate>(_ field: WritableKeyPath<Object, Value?>, of name: String, to value: Value,
                                        gate: WritableKeyPath<Object, Gate?>, reading: @autoclosure () -> Gate?) {
        if script[name][keyPath: field] == nil { script[name][keyPath: gate] = reading() }
        script[name][keyPath: field] = value
    }

    /// Hands every object whose `field` is set back to its bindings, field and gate cleared, once
    /// `reading` differs from the reading recorded in `gate` (`AIMPSkinScript.Engine.settle`).
    mutating func handBack<Value, Gate: Equatable>(_ field: WritableKeyPath<Object, Value?>, gate: WritableKeyPath<Object, Gate?>,
                                                   reading: (String) -> Gate?) {
        for name in script.objects.values({ $0[keyPath: field] }).keys {
            guard let now = reading(name) else { continue }
            if let last = script[name][keyPath: gate], last != now {
                script[name][keyPath: field] = nil
                script[name][keyPath: gate] = nil
            } else {
                script[name][keyPath: gate] = now
            }
        }
    }
}
