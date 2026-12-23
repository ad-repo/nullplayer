import AppKit
import NullPlayerCore

/// `effects`: the EQ and the four sound effects in one tool, which was `eq` (`MCPProtocol.call` still
/// runs that name). One tool, not two, to stay within the 15 (`MCPServerTests`).
extension MCPTools {
    /// Every setting the tool names; a call may use only the ones its target takes (`stray`).
    private static let settingNames = ["mix", "delay", "feedback", "speed", "depth", "room", "on", "enabled", "preamp"]

    static let effects = MCPTool(
        name: "effects",
        description: "EQ: preset, enabled, preamp. Sound effects: effect (echo/reverb/flanger/chorus) with on, mix, preset… No args lists. Example: effects {effect:\"reverb\", mix:40}",
        params: [
            .init(name: "preset", kind: .string, description: "EQ preset (fuzzy) or ref; with effect, that effect's preset by name"),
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
        // A blank name is supplied, not omitted: it is refused, never dropped (a blank effect would
        // otherwise fall through to the EQ and its preset).
        if let blank = ["effect", "preset", "room"].first(where: { args.raw[$0] != nil && args.string($0) == nil }) {
            throw MCPToolError(blank == "effect"
                ? "effect is blank: name echo, reverb, flanger or chorus, or off."
                : "\(blank) is blank: name one, or leave it out.")
        }
        if let name = args.string("effect") { return try soundEffect(name, args) }
        if let stray = firstStray(args, allowed: ["enabled", "preamp"]) {
            throw MCPToolError("\(stray) belongs to a sound effect: pass effect too (echo, reverb, flanger or chorus).")
        }
        return try equalizer(args)
    }

    /// The first setting the call names that its target does not take: the one rule for both halves.
    private static func firstStray(_ args: MCPArgs, allowed: [String]) -> String? {
        settingNames.first { args.raw[$0] != nil && !allowed.contains($0) }
    }

    /// The tool's old `eq` half; a write now ends with the status line.
    @MainActor
    private static func equalizer(_ args: MCPArgs) throws -> String {
        let e = engine
        let presets = EQPreset.allPresets
        let names = presets.map(\.name)
        // Every argument is read before the first change: a malformed one fails the call with nothing changed.
        var chosen: Int?
        if let name = args.string("preset") {
            guard let index = presetIndex(name, in: names) else {
                let near = MCPMatch.suggestions(name, in: names)
                throw MCPToolError("No EQ preset \"\(name)\"." + (near.isEmpty ? " Call effects {} for the list." : " Did you mean: \(near.joined(separator: ", "))?"))
            }
            chosen = index
        }
        let enabled = try args.bool("enabled")
        let preamp = try args.double("preamp")
        var done: [String] = []
        if let chosen {
            presets[chosen].apply(to: e)
            e.setEQEnabled(true)
            done.append("preset \(presets[chosen].name)")
        }
        if let enabled { e.setEQEnabled(enabled) }
        if let preamp { e.setPreamp(Float(preamp)) }
        let state = String(format: "EQ %@ · preamp %+.1f dB", e.isEQEnabled() ? "on" : "off", e.getPreamp())
        guard args.raw.isEmpty else {
            // A write ends with the player's state, as the sound effects' do.
            return ([state] + done).joined(separator: " · ") + "\n" + statusLine()
        }
        let controller = e.soundEffectsController
        return state + "\n" + presetListing(names) + "\n" + SoundEffect.allCases.map { summary($0, controller) }.joined(separator: "\n")
    }

    /// One sound effect: reads it, or sets what the call names. A change switches it on unless `on`
    /// is false, as an EQ preset switches the EQ on.
    @MainActor
    private static func soundEffect(_ name: String, _ args: MCPArgs) throws -> String {
        let controller = engine.soundEffectsController
        let names = SoundEffect.allCases.map(\.rawValue)
        if ["off", "none", "all off"].contains(name.lowercased()) {
            // Checked before any change: "off" takes no setting, and none is silently dropped.
            if let stray = (settingNames + ["preset"]).first(where: { args.raw[$0] != nil }) {
                throw MCPToolError("\"off\" turns every effect off and takes no \(stray).")
            }
            guard !engine.soundEffectsUnavailable else { throw castingRefusal }
            controller.allOff()
            return "Sound effects off\n" + statusLine()
        }
        guard let index = MCPMatch.best(name, in: names) else {
            throw MCPToolError("No sound effect \"\(name)\". Effects: \(names.joined(separator: ", ")), or \"off\".")
        }
        let effect = SoundEffect.allCases[index]
        // Every check before any change: a call that fails changes nothing.
        let own = effect.parameters.map(\.id) + (effect == .reverb ? ["room"] : [])
        if let stray = firstStray(args, allowed: own + ["on"]) {
            throw MCPToolError("\(effect.title) has no \(stray). Its settings: \(own.joined(separator: ", ")).")
        }
        let presets = controller.presetStore.presets(for: effect)
        var preset: SoundEffectPreset?
        if let presetName = args.string("preset") {
            // By name, never by row: the user's presets come and go, so a row from an earlier list may
            // now be another preset. A name that no longer exists is refused, not matched to a near one.
            guard let found = presetNamed(presetName, in: presets) else {
                throw MCPToolError("No \(effect.rawValue) preset \"\(presetName)\". Presets: \(presets.map(\.name).joined(separator: ", ")).")
            }
            preset = found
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

        let writes = preset != nil || !values.isEmpty || room != nil || on != nil
        guard writes else {
            return summary(effect, controller) + "\nPresets: " + presets.map(\.name).joined(separator: ", ")
        }
        guard !engine.soundEffectsUnavailable else { throw castingRefusal }
        // One change, so the windows and the save see the whole call or none of it.
        controller.update { settings in
            if let preset { settings.take(effect, from: preset.settings) }
            for (parameter, value) in values { parameter.set(value, in: &settings) }
            if let room { settings.reverbRoom = room }
            if on ?? true { settings.on.insert(effect) } else { settings.on.remove(effect) }
        }
        return summary(effect, controller) + "\n" + statusLine()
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

    /// A sound effect's preset by its exact name, case aside: "Warm Hall" is not "Warm Hall 2".
    static func presetNamed(_ name: String, in presets: [SoundEffectPreset]) -> SoundEffectPreset? {
        presets.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    /// "Presets: #1 Default, #2 Slapback, …", the numbers `presetIndex` reads back.
    private static func presetListing(_ names: [String]) -> String {
        "Presets: " + names.enumerated().map { "#\($0.offset + 1) \($0.element)" }.joined(separator: ", ")
    }

    /// A preset by its `#N` or bare N row, or by its name (fuzzy). A number is a row only inside
    /// 1...count; "-9223372036854775808" must not reach `- 1`.
    private static func presetIndex(_ text: String, in names: [String]) -> Int? {
        Int(text.trimmingCharacters(in: CharacterSet(charactersIn: "#"))).flatMap { (1...names.count).contains($0) ? $0 - 1 : nil }
            ?? MCPMatch.best(text, in: names)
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
