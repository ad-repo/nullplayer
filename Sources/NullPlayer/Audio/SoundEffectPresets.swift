import Foundation

/// A named set of one effect's values: its mix, its parameters and, for the reverb, its room. Never
/// whether it is on: a preset reshapes the effect, the effect's own switch turns it on.
struct SoundEffectPreset: Codable, Equatable {
    var name: String
    /// Only the effect's own fields are read (`SoundEffectSettings.take`); the rest are defaults.
    var settings: SoundEffectSettings
}

extension SoundEffectSettings {
    /// `effect`'s own fields from `other`; `on` and every other effect's fields stay.
    mutating func take(_ effect: SoundEffect, from other: SoundEffectSettings) {
        for parameter in effect.parameters { self[keyPath: parameter.keyPath] = other[keyPath: parameter.keyPath] }
        if effect == .reverb { reverbRoom = other.reverbRoom }
    }

    /// Whether `effect` is set as it is in `other`.
    func matches(_ effect: SoundEffect, _ other: SoundEffectSettings) -> Bool {
        effect.parameters.allSatisfy { abs(self[keyPath: $0.keyPath] - other[keyPath: $0.keyPath]) < 1e-9 }
            && (effect != .reverb || reverbRoom == other.reverbRoom)
    }
}

extension SoundEffect {
    /// The built-in presets, Default first: the values a fresh install starts with.
    var factoryPresets: [SoundEffectPreset] {
        let effect = self
        func preset(_ name: String, _ change: (inout SoundEffectSettings) -> Void = { _ in }) -> SoundEffectPreset {
            var settings = SoundEffectSettings()
            change(&settings)
            return SoundEffectPreset(name: name, settings: settings)
        }
        func sweep(_ name: String, rate: Double, depth: Double, feedback: Double, mix: Double) -> SoundEffectPreset {
            preset(name) {
                $0[mixOf: effect] = mix
                let sweep = SoundEffectSettings.Sweep(rate: rate, depth: depth, feedback: feedback)
                if effect == .flanger { $0.flanger = sweep } else { $0.chorus = sweep }
            }
        }
        switch self {
        case .echo:
            return [preset("Default"),
                    preset("Slapback") { $0[mixOf: .echo] = 0.35; $0.echoDelay = 0.09; $0.echoFeedback = 0.1 },
                    preset("Long") { $0[mixOf: .echo] = 0.4; $0.echoDelay = 0.5; $0.echoFeedback = 0.55 }]
        case .reverb:
            func room(_ name: String, _ room: ReverbRoom, _ mix: Double) -> SoundEffectPreset {
                preset(name) { $0[mixOf: .reverb] = mix; $0.reverbRoom = room }
            }
            return [preset("Default"), room("Small Room", .smallRoom, 0.25), room("Large Hall", .largeHall, 0.4),
                    room("Cathedral", .cathedral, 0.6)]
        case .flanger:
            return [preset("Default"),
                    sweep("Subtle", rate: 0.15, depth: 0.003, feedback: 0.3, mix: 0.5),
                    sweep("Jet", rate: 0.1, depth: 0.009, feedback: 0.85, mix: 0.5),
                    sweep("Fast", rate: 1, depth: 0.003, feedback: 0.5, mix: 0.5)]
        case .chorus:
            return [preset("Default"),
                    sweep("Subtle", rate: 0.1, depth: 0.005, feedback: 0, mix: 0.5),
                    sweep("Wide", rate: 0.6, depth: 0.015, feedback: 0, mix: 0.5)]
        }
    }
}

/// The user's saved presets, per effect, in the order saved, kept in `defaults` when given. Naming,
/// dedupe and persistence live here, apart from the controller that drives the audio.
final class SoundEffectPresetStore {
    private static let key = "soundEffectPresets"

    private(set) var userPresets: [SoundEffect: [SoundEffectPreset]] = [:]
    private let defaults: UserDefaults?

    init(defaults: UserDefaults?) {
        self.defaults = defaults
        guard let data = defaults?.data(forKey: Self.key) else { return }
        do {
            userPresets = try JSONDecoder().decode([SoundEffect: [SoundEffectPreset]].self, from: data)
        } catch {
            NSLog("SoundEffects: saved presets not read: %@", String(describing: error))
        }
    }

    /// The built-in presets, then the user's own.
    func presets(for effect: SoundEffect) -> [SoundEffectPreset] {
        effect.factoryPresets + userPresets[effect, default: []]
    }

    func isUserPreset(_ name: String, of effect: SoundEffect) -> Bool {
        userPresets[effect, default: []].contains { $0.name == name }
    }

    /// Saves `effect`'s fields of `values` as the user's preset `name`, replacing one of the same name.
    /// False for an empty name or a built-in one's, which the user cannot overwrite.
    @discardableResult
    func savePreset(named name: String, for effect: SoundEffect, values: SoundEffectSettings) -> Bool {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !effect.factoryPresets.contains(where: { Self.sameName($0.name, name) }) else { return false }
        var snapshot = SoundEffectSettings()
        snapshot.take(effect, from: values)
        userPresets[effect, default: []].removeAll { Self.sameName($0.name, name) }
        userPresets[effect, default: []].append(SoundEffectPreset(name: name, settings: snapshot))
        save()
        return true
    }

    func deletePreset(named name: String, for effect: SoundEffect) {
        guard isUserPreset(name, of: effect) else { return }
        userPresets[effect]?.removeAll { $0.name == name }
        if userPresets[effect]?.isEmpty == true { userPresets[effect] = nil }
        save()
    }

    private static func sameName(_ a: String, _ b: String) -> Bool { a.caseInsensitiveCompare(b) == .orderedSame }

    /// Saves the user's presets and tells the windows that list them.
    private func save() {
        if let data = try? JSONEncoder().encode(userPresets) { defaults?.set(data, forKey: Self.key) }
        NotificationCenter.default.post(name: .soundEffectsDidChange, object: self)
    }
}
