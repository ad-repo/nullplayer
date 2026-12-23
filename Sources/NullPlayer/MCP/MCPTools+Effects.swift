import AppKit
import NullPlayerCore

/// `effects`: the EQ and the four sound effects in one tool, which was `eq` (`MCPProtocol.call` still
/// runs that name). One tool, not two, to stay within the 15 (`MCPServerTests`).
extension MCPTools {
    /// The sound effects' settings a call can name; which effect has which is its `parameters` table.
    private static let effectSettings = ["mix", "delay", "feedback", "speed", "depth", "room"]

    static let effects = MCPTool(
        name: "effects",
        description: "EQ: preset, enabled, preamp. Sound effects: effect (echo/reverb/flanger/chorus) with on, mix, preset… No args lists. Example: effects {effect:\"reverb\", mix:40}",
        params: [
            .init(name: "preset", kind: .string, description: "EQ preset (fuzzy) or ref; with effect, that effect's preset"),
            .init(name: "enabled", kind: .boolean, description: "EQ on or off"),
            .init(name: "preamp", kind: .number, description: "EQ preamp dB, -12 to 12"),
            .init(name: "effect", kind: .string, description: "echo, reverb, flanger or chorus; \"off\" turns all four off"),
            .init(name: "on", kind: .boolean, description: "The effect on or off; a change turns it on unless false"),
            .init(name: "mix", kind: .number, description: rangeDoc("mix")),
            .init(name: "delay", kind: .number, description: rangeDoc("delay")),
            .init(name: "feedback", kind: .number, description: rangeDoc("feedback")),
            .init(name: "speed", kind: .number, description: rangeDoc("speed")),
            .init(name: "depth", kind: .number, description: rangeDoc("depth")),
            .init(name: "room", kind: .string, description: "Reverb room: " + ReverbRoom.allCases.map(\.title).joined(separator: ", ")),
        ]
    ) { args in
        if let name = args.string("effect") { return try soundEffect(name, args) }
        if let stray = effectSettings.first(where: { args.raw[$0] != nil }) ?? (args.raw["on"] != nil ? "on" : nil) {
            throw MCPToolError("\(stray) belongs to a sound effect: pass effect too (echo, reverb, flanger or chorus).")
        }
        return try equalizer(args)
    }

    /// The tool's old `eq` half, unchanged.
    @MainActor
    private static func equalizer(_ args: MCPArgs) throws -> String {
        let e = engine
        let presets = EQPreset.allPresets
        var done: [String] = []
        if let name = args.string("preset") {
            let index = row(name, count: presets.count) ?? MCPMatch.best(name, in: presets.map(\.name))
            guard let index else {
                let near = MCPMatch.suggestions(name, in: presets.map(\.name))
                throw MCPToolError("No EQ preset \"\(name)\"." + (near.isEmpty ? " Call effects {} for the list." : " Did you mean: \(near.joined(separator: ", "))?"))
            }
            presets[index].apply(to: e)
            e.setEQEnabled(true)
            done.append("preset \(presets[index].name)")
        }
        if let enabled = try args.bool("enabled") { e.setEQEnabled(enabled) }
        if let preamp = try args.double("preamp") { e.setPreamp(Float(preamp)) }
        let state = String(format: "EQ %@ · preamp %+.1f dB", e.isEQEnabled() ? "on" : "off", e.getPreamp())
        guard args.raw.isEmpty else {
            return ([state] + done).joined(separator: " · ")
        }
        let effects = engine.soundEffectsController
        return state + "\nPresets: " + presets.enumerated().map { "#\($0.offset + 1) \($0.element.name)" }.joined(separator: ", ")
            + "\n" + SoundEffect.allCases.map { summary($0, effects) }.joined(separator: "\n")
    }

    /// One sound effect: reads it, or sets what the call names. A change switches it on unless `on`
    /// is false, as an EQ preset switches the EQ on.
    @MainActor
    private static func soundEffect(_ name: String, _ args: MCPArgs) throws -> String {
        let controller = engine.soundEffectsController
        let names = SoundEffect.allCases.map(\.rawValue)
        let writes = args.raw.keys.contains { effectSettings.contains($0) || $0 == "preset" || $0 == "on" }
        if ["off", "none", "all off"].contains(name.lowercased()) {
            guard !engine.isAnyCastingActive else { throw castingRefusal }
            controller.allOff()
            return "Sound effects off"
        }
        guard let index = MCPMatch.best(name, in: names) else {
            throw MCPToolError("No sound effect \"\(name)\". Effects: \(names.joined(separator: ", ")), or \"off\".")
        }
        let effect = SoundEffect.allCases[index]
        // Every check before any change: a call that fails changes nothing.
        let own = effect.parameters.map(\.id) + (effect == .reverb ? ["room"] : [])
        if let stray = effectSettings.first(where: { args.raw[$0] != nil && !own.contains($0) }) {
            throw MCPToolError("\(effect.title) has no \(stray). Its settings: \(own.joined(separator: ", ")).")
        }
        if writes, engine.isAnyCastingActive { throw castingRefusal }
        let presets = controller.presets(for: effect)
        var preset: SoundEffectPreset?
        if let presetName = args.string("preset") {
            guard let index = row(presetName, count: presets.count) ?? MCPMatch.best(presetName, in: presets.map(\.name)) else {
                throw MCPToolError("No \(effect.rawValue) preset \"\(presetName)\". Presets: \(presets.map(\.name).joined(separator: ", ")).")
            }
            preset = presets[index]
        }
        var values: [(SoundEffectParameter, Double)] = []
        for parameter in effect.parameters {
            if let value = try args.double(parameter.id) { values.append((parameter, value)) }
        }
        var room: ReverbRoom?
        if let roomName = args.string("room") {
            let titles = ReverbRoom.allCases.map(\.title)
            guard let index = MCPMatch.best(roomName, in: titles) else {
                throw MCPToolError("No room \"\(roomName)\". Rooms: \(titles.joined(separator: ", ")).")
            }
            room = ReverbRoom.allCases[index]
        }
        let on = try args.bool("on")

        if let preset { controller.applyPreset(preset, to: effect) }
        if !values.isEmpty || room != nil {
            controller.update { settings in
                for (parameter, value) in values { parameter.set(value, in: &settings) }
                if let room { settings.reverbRoom = room }
            }
        }
        if writes { controller.setOn(effect, on ?? true) }
        let list = writes ? "" : "\nPresets: " + presets.enumerated().map { "#\($0.offset + 1) \($0.element.name)" }.joined(separator: ", ")
        return summary(effect, controller) + list
    }

    /// "Flanger on · Mix 50% · Speed 0.40 Hz · … · preset Default".
    @MainActor
    private static func summary(_ effect: SoundEffect, _ controller: SoundEffectsController) -> String {
        let settings = controller.settings
        var parts = ["\(effect.title) \(settings.on.contains(effect) ? "on" : "off")"]
        parts += effect.parameters.map { "\($0.title) \($0.format($0.value(in: settings)))" }
        if effect == .reverb { parts.append("Room \(settings.reverbRoom.title)") }
        parts.append("preset \(controller.currentPreset(of: effect)?.name ?? "custom")")
        return parts.joined(separator: " · ")
    }

    private static let castingRefusal = MCPToolError("Sound effects are not available while casting: they process local audio only.")

    /// A `#N` or bare N row inside 1...count; "-9223372036854775808" must not reach `- 1`.
    private static func row(_ text: String, count: Int) -> Int? {
        Int(text.trimmingCharacters(in: CharacterSet(charactersIn: "#"))).flatMap { (1...count).contains($0) ? $0 - 1 : nil }
    }

    /// A setting's range for its parameter description, from the effects' table: "Echo 10-1000 ms".
    private static func rangeDoc(_ id: String) -> String {
        var ranges: [(effects: [String], text: String)] = []
        for effect in SoundEffect.allCases {
            guard let parameter = effect.parameters.first(where: { $0.id == id }) else { continue }
            let text = String(format: "%g-%g %@", parameter.range.lowerBound, parameter.range.upperBound, parameter.unit)
            if let index = ranges.firstIndex(where: { $0.text == text }) {
                ranges[index].effects.append(effect.rawValue)
            } else {
                ranges.append(([effect.rawValue], text))
            }
        }
        let title = SoundEffect.allCases.lazy.compactMap { $0.parameters.first { $0.id == id }?.title }.first ?? id
        if ranges.count == 1, ranges[0].effects.count == SoundEffect.allCases.count { return "\(title), \(ranges[0].text)" }
        return "\(title): " + ranges.map { "\($0.effects.joined(separator: "/")) \($0.text)" }.joined(separator: ", ")
    }
}
