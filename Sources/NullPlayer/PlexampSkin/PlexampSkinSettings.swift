import Foundation

/// A skin's `settings` (skins.md § `settings`): the listener's choices, each a variable the skin reads,
/// kept per skin by its name through restarts and other skins worn in between.
struct PlexampSkinSetting: Equatable {
    /// How a setting is chosen: a checkmark, a list of options, or a number over a range. An unknown `type`
    /// is read as a number.
    enum Kind: Equatable {
        case bool, enumeration, int, number

        init(_ raw: String) {
            switch raw {
            case "bool": self = .bool
            case "enum": self = .enumeration
            case "int": self = .int
            default: self = .number
            }
        }
    }

    /// The comparison a `dependsOn` makes; an unknown one is `eq`.
    enum Op: Equatable {
        case eq, ne, gt, gte, lt, lte

        init(_ raw: String?) {
            switch raw {
            case "ne", "neq": self = .ne
            case "gt": self = .gt
            case "gte", "ge": self = .gte
            case "lt": self = .lt
            case "lte", "le": self = .lte
            default: self = .eq
            }
        }

        func holds(_ v: Double, _ w: Double) -> Bool {
            switch self {
            case .eq: return v == w
            case .ne: return v != w
            case .gt: return v > w
            case .gte: return v >= w
            case .lt: return v < w
            case .lte: return v <= w
            }
        }
    }

    struct Option: Equatable {
        var value: Double
        var label: String
    }

    struct Condition: Equatable {
        var key: String
        var op: Op
        var value: Double
        /// `"hide"` hides the row while it doesn't hold; otherwise it is greyed out.
        var hides: Bool
    }

    var key: String
    var type: Kind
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
                return Condition(key: k, op: Op(d["op"] as? String), value: number(d["value"]) ?? 1,
                                 hides: d["unmet"] as? String == "hide")
            }
            return PlexampSkinSetting(key: key, type: Kind((e["type"] as? String) ?? "bool"), label: (e["label"] as? String) ?? key,
                                      initial: number(e["default"]) ?? 0, group: e["group"] as? String,
                                      description: e["description"] as? String, min: number(e["min"]), max: number(e["max"]),
                                      step: number(e["step"]), options: options, dependsOn: dep)
        }
    }

    /// Whether `dependsOn` holds for the current values.
    func isMet(_ values: [String: Double]) -> Bool {
        guard let d = dependsOn else { return true }
        return d.op.holds(values[d.key] ?? 0, d.value)
    }

    /// The values a number setting steps through in a menu: `min` to `max` by `step` (or tenths),
    /// at most 21 of them.
    var steps: [Double] {
        guard let lo = min, let hi = max, hi > lo else { return [] }
        let step = Swift.max(self.step ?? (type == .int ? 1 : (hi - lo) / 10), (hi - lo) / 20)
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
