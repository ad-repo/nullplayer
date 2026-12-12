import AVFoundation

extension Notification.Name {
    /// A sound effect turned on, off or reshaped, from the Effects menu or a skin's knob.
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

    static let defaultMix = 0.5
    /// A flanger sweeps from 1 ms, a chorus from 15 ms.
    static let flangerBase = 0.001
    static let chorusBase = 0.015

    func mix(of effect: SoundEffect) -> Double { mix[effect] ?? Self.defaultMix }

    /// What is heard of it: its mix while on, otherwise 0. A skin's knob shows this.
    func level(of effect: SoundEffect) -> Double { on.contains(effect) ? mix(of: effect) : 0 }
}

/// Drives the effects' nodes — the local graph's and one set per AudioStreaming player, as
/// `WMPWOWController` drives WOW's — from one setting, kept in `defaults` when given. Every effect is
/// off until the user turns one on, and only its own setting turns it off again.
final class SoundEffectsController {
    private static let key = "soundEffects"

    private(set) var settings = SoundEffectSettings()
    private let defaults: UserDefaults?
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
        if let data = defaults?.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode(SoundEffectSettings.self, from: data) {
            settings = saved
        }
    }

    /// Fresh local nodes, for a replacement graph that reuses none of the failed one's units.
    func replaceLocalNodes() {
        modulation.replaceLocalNode()
        echo.replaceLocalNode()
        reverb.replaceLocalNode()
    }

    func makeStreamingNodes() -> [AVAudioUnitEffect] {
        [modulation.makeStreamingNode(), echo.makeStreamingNode(), reverb.makeStreamingNode()]
    }

    // MARK: - Settings

    /// A knob's or the menu's mix, 0–1: above 0 the effect is on at that mix, 0 turns it off and
    /// keeps the mix it had.
    func setMix(_ effect: SoundEffect, _ value: Double) {
        guard value.isFinite else { return }
        let value = min(1, max(0, value))
        update {
            if value > 0 { $0.mix[effect] = value; $0.on.insert(effect) } else { $0.on.remove(effect) }
        }
    }

    func setOn(_ effect: SoundEffect, _ on: Bool) {
        update { if on { $0.on.insert(effect) } else { $0.on.remove(effect) } }
    }

    func allOff() { update { $0.on.removeAll() } }

    /// Any other setting, by the menu: it does not switch the effect on or off.
    func update(_ change: (inout SoundEffectSettings) -> Void) {
        var next = settings
        change(&next)
        guard next != settings else { return }
        settings = next
        modulation.configureAll()
        echo.configureAll()
        reverb.configureAll()
        if let data = try? JSONEncoder().encode(settings) { defaults?.set(data, forKey: Self.key) }
        NotificationCenter.default.post(name: .soundEffectsDidChange, object: self)
    }

    private func shape(_ effect: SoundEffect, _ sweep: SoundEffectSettings.Sweep, base: Double,
                       spread: Float) -> ModulatedDelayKernel.Shape {
        ModulatedDelayKernel.Shape(mix: Float(settings.level(of: effect)), base: Float(base), depth: Float(sweep.depth),
                                   rate: Float(sweep.rate), feedback: Float(sweep.feedback), spread: spread)
    }
}
