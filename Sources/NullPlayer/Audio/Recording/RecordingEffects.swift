import Foundation

/// What ffmpeg does to a recording as it encodes it, set in the Recording menu before recording.
struct RecordingEffects: Equatable {
    enum Level: Int, CaseIterable {
        case off, light, medium, heavy
        var title: String { ["Off", "Light", "Medium", "Heavy"][rawValue] }

        /// The cassette this level is; nil when off.
        var profile: CassetteProfile? {
            switch self {
            case .off: nil
            case .light: .light
            case .medium: .medium
            case .heavy: .heavy
            }
        }
    }

    /// One cassette level's filter settings: its lowpass, head-bump gain, saturation threshold, the
    /// wobble depths (slow 0.6 Hz, fast 7 Hz) and the pink hiss's amplitude (about 71, 65 and 57 dB down).
    struct CassetteProfile {
        let lowpass: Int
        let bumpGain: Double
        let clipThreshold: Double
        let slowWobble: Double
        let fastWobble: Double
        let hissAmplitude: Double

        static let light = CassetteProfile(lowpass: 15_000, bumpGain: 1.5, clipThreshold: 0.95,
                                           slowWobble: 0.02, fastWobble: 0.008, hissAmplitude: 0.002)
        static let medium = CassetteProfile(lowpass: 12_500, bumpGain: 2.5, clipThreshold: 0.9,
                                            slowWobble: 0.04, fastWobble: 0.015, hissAmplitude: 0.004)
        static let heavy = CassetteProfile(lowpass: 9_000, bumpGain: 4, clipThreshold: 0.75,
                                           slowWobble: 0.08, fastWobble: 0.03, hissAmplitude: 0.01)
    }

    /// A Type I cassette: a head bump, the top end rolled off, soft tape saturation, and unless
    /// turned off, wow (0.6 Hz) and flutter (7 Hz) and pink tape hiss. Heavier is a worn tape.
    var cassette = Level.off
    var tapeHiss = true
    var wowAndFlutter = true
    /// Steady broadband hiss taken out (`afftdn`), before any cassette hiss goes in: for a real
    /// tape being recorded.
    var removeHiss = Level.off

    static var saved: RecordingEffects {
        get {
            let defaults = UserDefaults.standard
            return RecordingEffects(cassette: Level(rawValue: defaults.integer(forKey: "recording.cassette")) ?? .off,
                                    tapeHiss: defaults.object(forKey: "recording.tapeHiss") as? Bool ?? true,
                                    wowAndFlutter: defaults.object(forKey: "recording.wowAndFlutter") as? Bool ?? true,
                                    removeHiss: Level(rawValue: defaults.integer(forKey: "recording.removeHiss")) ?? .off)
        }
        set {
            let defaults = UserDefaults.standard
            defaults.set(newValue.cassette.rawValue, forKey: "recording.cassette")
            defaults.set(newValue.tapeHiss, forKey: "recording.tapeHiss")
            defaults.set(newValue.wowAndFlutter, forKey: "recording.wowAndFlutter")
            defaults.set(newValue.removeHiss.rawValue, forKey: "recording.removeHiss")
        }
    }

    static func update(_ change: (inout RecordingEffects) -> Void) {
        var effects = saved
        change(&effects)
        saved = effects
    }

    /// ffmpeg's arguments between the CAF's `-i` and the codec's: the hiss source as a second
    /// input when the cassette adds hiss, then the graph. Empty with every effect off.
    var ffmpegArgs: [String] {
        var chain: [String] = []
        if removeHiss != .off { chain.append("afftdn=nr=\([0, 6, 12, 24][removeHiss.rawValue]):nf=-60:tn=1") }
        guard let profile = cassette.profile else {
            return chain.isEmpty ? [] : ["-filter_complex", "[0:a]" + chain.joined(separator: ",")]
        }
        chain += ["highpass=f=35", "equalizer=f=90:t=q:w=1.2:g=\(profile.bumpGain)", "lowpass=f=\(profile.lowpass):p=2",
                  "asoftclip=type=tanh:threshold=\(profile.clipThreshold)"]
        if wowAndFlutter {
            chain += ["vibrato=f=0.6:d=\(profile.slowWobble)", "vibrato=f=7:d=\(profile.fastWobble)"]
        }
        let graph = "[0:a]" + chain.joined(separator: ",")
        guard tapeHiss else { return ["-filter_complex", graph] }
        return ["-f", "lavfi", "-i", "anoisesrc=color=pink:amplitude=\(profile.hissAmplitude)",
                "-filter_complex", graph + "[tape];[1:a]lowpass=f=\(profile.lowpass),aformat=channel_layouts=stereo[hiss];"
                    + "[tape][hiss]amix=inputs=2:normalize=0:duration=first"]
    }
}
