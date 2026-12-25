import Foundation

/// A skin's `settings` (skins.md § `settings`): the listener's choices, each a variable the skin reads,
/// kept per skin by its name through restarts and other skins worn in between.
struct PlexampSkinSetting: Equatable {
    struct Option: Equatable {
        var value: Double
        var label: String
    }

    struct Condition: Equatable {
        var key: String
        var op: String
        var value: Double
        /// `"hide"` hides the row while it doesn't hold; otherwise it is greyed out.
        var hides: Bool
    }

    var key: String
    var type: String
    var label: String
    var initial: Double
    var group: String?
    var description: String?
    var min: Double?
    var max: Double?
    var step: Double?
    var options: [Option]
    var dependsOn: Condition?

    static func number(_ v: Any?) -> Double? {
        switch v {
        case let b as Bool: return b ? 1 : 0
        case let n as NSNumber: return n.doubleValue
        default: return nil
        }
    }

    static func parse(_ json: Any?) -> [PlexampSkinSetting] {
        ((json as? [[String: Any]]) ?? []).compactMap { e in
            guard let key = e["key"] as? String else { return nil }
            let options = ((e["options"] as? [[String: Any]]) ?? []).compactMap { o in
                number(o["value"]).map { Option(value: $0, label: (o["label"] as? String) ?? PlexampValue.format($0)) }
            }
            let dep = (e["dependsOn"] as? [String: Any]).flatMap { d -> Condition? in
                guard let k = d["key"] as? String else { return nil }
                return Condition(key: k, op: (d["op"] as? String) ?? "eq", value: number(d["value"]) ?? 1,
                                 hides: d["unmet"] as? String == "hide")
            }
            return PlexampSkinSetting(key: key, type: (e["type"] as? String) ?? "bool", label: (e["label"] as? String) ?? key,
                                      initial: number(e["default"]) ?? 0, group: e["group"] as? String,
                                      description: e["description"] as? String, min: number(e["min"]), max: number(e["max"]),
                                      step: number(e["step"]), options: options, dependsOn: dep)
        }
    }

    /// Whether `dependsOn` holds for the current values.
    func isMet(_ values: [String: Double]) -> Bool {
        guard let d = dependsOn else { return true }
        let v = values[d.key] ?? 0
        switch d.op {
        case "ne", "neq": return v != d.value
        case "gt": return v > d.value
        case "gte", "ge": return v >= d.value
        case "lt": return v < d.value
        case "lte", "le": return v <= d.value
        default: return v == d.value
        }
    }

    /// The values a number setting steps through in a menu: `min` to `max` by `step` (or tenths),
    /// at most 21 of them.
    var steps: [Double] {
        guard let lo = min, let hi = max, hi > lo else { return [] }
        let step = Swift.max(self.step ?? (type == "int" ? 1 : (hi - lo) / 10), (hi - lo) / 20)
        return stride(from: lo, through: hi + step / 1000, by: step).map { Swift.min($0, hi) }
    }
}

/// Where a skin's chosen settings are kept: one dictionary per skin name.
struct PlexampSkinSettingsStore {
    var defaults: UserDefaults = .standard

    static func key(_ skin: String) -> String { "plexampSkinSettings." + skin }

    func values(for skin: String) -> [String: Double] {
        (defaults.dictionary(forKey: Self.key(skin)) as? [String: Double]) ?? [:]
    }

    func set(_ value: Double, for key: String, skin: String) {
        var all = values(for: skin)
        all[key] = value
        defaults.set(all, forKey: Self.key(skin))
    }

    func reset(skin: String) { defaults.removeObject(forKey: Self.key(skin)) }

    /// Puts the kept choices into a machine just loaded (each a `state float` the skin needn't declare).
    func apply(to machine: PlexampMachine, skin: String, settings: [PlexampSkinSetting]) {
        let kept = values(for: skin)
        for s in settings { machine[s.key] = .float(kept[s.key] ?? s.initial) }
    }
}
