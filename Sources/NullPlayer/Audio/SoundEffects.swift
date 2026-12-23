import AVFoundation

extension Notification.Name {
    /// A sound effect turned on, off or reshaped, or a preset saved or deleted: from the Effects menu,
    /// an effect's window, a skin's knob or MCP.
    static let soundEffectsDidChange = Notification.Name("soundEffectsDidChange")
}

/// The four sound effects of Playback ▸ Effects, which AIMP skins' knobs also turn.
enum SoundEffect: String, CaseIterable, Codable, Sendable {
    case echo, reverb, flanger, chorus

    var title: String { rawValue.capitalized }
}

/// A reverb room: Apple's factory presets only.
enum ReverbRoom: String, CaseIterable, Codable {
    case smallRoom, mediumHall, largeHall, cathedral

    var title: String {
        switch self {
        case .smallRoom: "Small Room"
        case .mediumHall: "Medium Hall"
        case .largeHall: "Large Hall"
        case .cathedral: "Cathedral"
        }
    }

    var preset: AVAudioUnitReverbPreset {
        switch self {
        case .smallRoom: .smallRoom
        case .mediumHall: .mediumHall
        case .largeHall: .largeHall
        case .cathedral: .cathedral
        }
    }
}

/// Every effect's setting. An effect is heard while it is on, at its mix; its other settings are
/// kept while it is off.
struct SoundEffectSettings: Codable, Equatable {
    /// A flanger's or chorus's sweep: how fast (Hz), how far past its shortest delay (seconds), and
    /// how much of its output it feeds back.
    struct Sweep: Codable, Equatable {
        var rate: Double
        var depth: Double
        var feedback: Double
    }

    var on: Set<SoundEffect> = []
    /// 0–1, a mix turned up from 0 being the effect switched on (`SoundEffectsController.setMix`).
    var mix: [SoundEffect: Double] = [:]
    var echoDelay = 0.25
    var echoFeedback = 0.4
    var reverbRoom = ReverbRoom.mediumHall
    var flanger = Sweep(rate: 0.4, depth: 0.009, feedback: 0.7)
    var chorus = Sweep(rate: 0.25, depth: 0.015, feedback: 0)

    init() {}

    /// A setting missing from a saved file keeps its default. One that does not decode fails the whole
    /// load, which `SoundEffectsController` logs before it keeps the defaults.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        on = try c.decodeIfPresent(Set<SoundEffect>.self, forKey: .on) ?? on
        mix = try c.decodeIfPresent([SoundEffect: Double].self, forKey: .mix) ?? mix
        echoDelay = try c.decodeIfPresent(Double.self, forKey: .echoDelay) ?? echoDelay
        echoFeedback = try c.decodeIfPresent(Double.self, forKey: .echoFeedback) ?? echoFeedback
        reverbRoom = try c.decodeIfPresent(ReverbRoom.self, forKey: .reverbRoom) ?? reverbRoom
        flanger = try c.decodeIfPresent(Sweep.self, forKey: .flanger) ?? flanger
        chorus = try c.decodeIfPresent(Sweep.self, forKey: .chorus) ?? chorus
    }

    static let defaultMix = 0.5
    /// A flanger sweeps from 1 ms, a chorus from 15 ms.
    static let flangerBase = 0.001
    static let chorusBase = 0.015

    func mix(of effect: SoundEffect) -> Double { mix[effect] ?? Self.defaultMix }

    /// An effect's mix as a key path (`SoundEffectParameter`): setting it never switches the effect on.
    subscript(mixOf effect: SoundEffect) -> Double {
        get { mix(of: effect) }
        set { mix[effect] = newValue }
    }

    /// What is heard of it: its mix while on, otherwise 0. A skin's knob shows this.
    func level(of effect: SoundEffect) -> Double { on.contains(effect) ? mix(of: effect) : 0 }
}

/// Drives the effects' nodes — the local graph's and one set per AudioStreaming player, as
/// `WMPWOWController` drives WOW's — from one setting, kept in `defaults` when given. Every effect is
/// off until the user turns one on, and only its own setting turns it off again.
final class SoundEffectsController {
    private static let key = "soundEffects"
    private static let presetsKey = "soundEffectPresets"

    private(set) var settings = SoundEffectSettings()
    /// The presets the user saved, per effect, in the order saved.
    private(set) var userPresets: [SoundEffect: [SoundEffectPreset]] = [:]
    private let defaults: UserDefaults?
    /// A knob's drag is saved and announced once it settles, not on every tick.
    private var pendingAnnounce: DispatchWorkItem?
    /// The room each reverb node was given: a preset reloads only when the room changes, not on
    /// every turn of the mix knob.
    private let loadedRooms = NSMapTable<AVAudioUnitReverb, NSString>.weakToStrongObjects()

    private lazy var modulation: AudioUnitFanout<AVAudioUnitEffect> = AudioUnitFanout(unitNode: ModulationAudioUnit.makeNode) {
        [unowned self] (unit: ModulationAudioUnit) in
        unit.setShapes(flanger: shape(.flanger, settings.flanger, base: SoundEffectSettings.flangerBase, spread: 0),
                       chorus: shape(.chorus, settings.chorus, base: SoundEffectSettings.chorusBase, spread: 0.25))
    }
    private lazy var echo = AudioUnitFanout(makeNode: AVAudioUnitDelay.init) { [unowned self] (node: AVAudioUnitDelay) in
        node.bypass = settings.level(of: .echo) == 0
        node.wetDryMix = Float(settings.mix(of: .echo) * 100)
        node.delayTime = settings.echoDelay
        node.feedback = Float(settings.echoFeedback * 100)
        node.lowPassCutoff = 6000 // each repeat duller than the last, as a tape echo
    }
    private lazy var reverb = AudioUnitFanout(makeNode: AVAudioUnitReverb.init) { [unowned self] (node: AVAudioUnitReverb) in
        let room = settings.reverbRoom
        if loadedRooms.object(forKey: node) as String? != room.rawValue {
            node.loadFactoryPreset(room.preset)
            loadedRooms.setObject(room.rawValue as NSString, forKey: node)
        }
        node.bypass = settings.level(of: .reverb) == 0
        node.wetDryMix = Float(settings.mix(of: .reverb) * 100)
    }

    /// In signal order: sweeps, then the echo, then the room the echoes ring in.
    var localNodes: [AVAudioUnitEffect] { [modulation.localNode, echo.localNode, reverb.localNode] }

    init(defaults: UserDefaults? = nil) {
        self.defaults = defaults
        if let data = defaults?.data(forKey: Self.key) {
            do {
                settings = try JSONDecoder().decode(SoundEffectSettings.self, from: data)
            } catch {
                NSLog("SoundEffects: saved settings not read, using defaults: %@", String(describing: error))
            }
        }
        if let data = defaults?.data(forKey: Self.presetsKey) {
            do {
                userPresets = try JSONDecoder().decode([SoundEffect: [SoundEffectPreset]].self, from: data)
            } catch {
                NSLog("SoundEffects: saved presets not read: %@", String(describing: error))
            }
        }
    }

    /// Fresh local nodes, for a replacement graph that reuses none of the failed one's units.
    func replaceLocalNodes() {
        modulation.replaceLocalNode()
        echo.replaceLocalNode()
        reverb.replaceLocalNode()
    }

    /// Empties every effect's tail, local and streaming: a stop silences the echo and room that are
    /// still ringing, not only the players feeding them.
    func resetTails() {
        modulation.resetAll()
        echo.resetAll()
        reverb.resetAll()
    }

    func makeStreamingNodes() -> [AVAudioUnitEffect] {
        [modulation.makeStreamingNode(), echo.makeStreamingNode(), reverb.makeStreamingNode()]
    }

    // MARK: - Settings

    /// A knob's or the menu's mix, 0–1: above 0 the effect is on at that mix, 0 turns it off and
    /// keeps the mix it had.
    func setMix(_ effect: SoundEffect, _ value: Double) {
        guard value.isFinite else { return }
        let mix = min(1, max(0, value))
        adjust { if mix > 0 { $0.mix[effect] = mix; $0.on.insert(effect) } else { $0.on.remove(effect) } }
    }

    func setOn(_ effect: SoundEffect, _ on: Bool) {
        update { if on { $0.on.insert(effect) } else { $0.on.remove(effect) } }
    }

    func allOff() { update { $0.on.removeAll() } }

    /// Any other setting, by a click: it does not switch the effect on or off.
    func update(_ change: (inout SoundEffectSettings) -> Void) {
        if apply(change) { announce() }
    }

    /// A slider's or knob's setting. A drag sets many values: the audio follows each one, the save
    /// and announcement wait for the last.
    func adjust(_ change: (inout SoundEffectSettings) -> Void) {
        if apply(change) { announceSoon() }
    }

    /// Changes the settings and the audio that plays them. False when nothing changed.
    private func apply(_ change: (inout SoundEffectSettings) -> Void) -> Bool {
        var next = settings
        change(&next)
        guard next != settings else { return false }
        settings = next
        modulation.configureAll()
        echo.configureAll()
        reverb.configureAll()
        return true
    }

    /// Saves a knob's change still waiting to be saved, as the app quits.
    func savePending() {
        if pendingAnnounce != nil { announce() }
    }

    private func announceSoon() {
        pendingAnnounce?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.announce() }
        pendingAnnounce = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    /// Saves the settings and tells the windows that show them.
    private func announce() {
        pendingAnnounce?.cancel()
        pendingAnnounce = nil
        if let data = try? JSONEncoder().encode(settings) { defaults?.set(data, forKey: Self.key) }
        NotificationCenter.default.post(name: .soundEffectsDidChange, object: self)
    }

    // MARK: - Presets

    /// The built-in presets, then the user's own.
    func presets(for effect: SoundEffect) -> [SoundEffectPreset] {
        effect.factoryPresets + userPresets[effect, default: []]
    }

    /// The preset `effect` is set to now, a built-in one first; nil when its values are the user's own.
    func currentPreset(of effect: SoundEffect) -> SoundEffectPreset? {
        presets(for: effect).first { settings.matches(effect, $0.settings) }
    }

    func isUserPreset(_ name: String, of effect: SoundEffect) -> Bool {
        userPresets[effect, default: []].contains { $0.name == name }
    }

    /// Reshapes `effect` to the preset; it stays on or off as it was.
    func applyPreset(_ preset: SoundEffectPreset, to effect: SoundEffect) {
        update { $0.take(effect, from: preset.settings) }
    }

    /// Saves `effect`'s values now as the user's preset `name`, replacing one of the same name. False
    /// for an empty name or a built-in one's, which the user cannot overwrite.
    @discardableResult
    func savePreset(named name: String, for effect: SoundEffect) -> Bool {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !effect.factoryPresets.contains(where: { Self.sameName($0.name, name) }) else { return false }
        var snapshot = SoundEffectSettings()
        snapshot.take(effect, from: settings)
        userPresets[effect, default: []].removeAll { Self.sameName($0.name, name) }
        userPresets[effect, default: []].append(SoundEffectPreset(name: name, settings: snapshot))
        savePresets()
        return true
    }

    func deletePreset(named name: String, for effect: SoundEffect) {
        guard isUserPreset(name, of: effect) else { return }
        userPresets[effect]?.removeAll { $0.name == name }
        if userPresets[effect]?.isEmpty == true { userPresets[effect] = nil }
        savePresets()
    }

    private static func sameName(_ a: String, _ b: String) -> Bool { a.caseInsensitiveCompare(b) == .orderedSame }

    /// Saves the user's presets and tells the windows that list them.
    private func savePresets() {
        if let data = try? JSONEncoder().encode(userPresets) { defaults?.set(data, forKey: Self.presetsKey) }
        NotificationCenter.default.post(name: .soundEffectsDidChange, object: self)
    }

    private func shape(_ effect: SoundEffect, _ sweep: SoundEffectSettings.Sweep, base: Double,
                       spread: Float) -> ModulatedDelayKernel.Shape {
        ModulatedDelayKernel.Shape(mix: Float(settings.level(of: effect)), base: Float(base), depth: Float(sweep.depth),
                                   rate: Float(sweep.rate), feedback: Float(sweep.feedback), spread: spread)
    }
}
