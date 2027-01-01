import AppKit

/// `AudioEngine` to `SoniqueSkinHostState`. A press goes the other way through
/// `SoniqueSkinMainWindowController.perform`.
@MainActor
enum SoniqueSkinAudioEngineHost {
    static func snapshot(_ engine: AudioEngine, blinkersLit: Bool) -> SoniqueSkinHostState {
        var state = SoniqueSkinHostState()
        switch engine.state {
        case .stopped: state.playState = .stopped
        case .playing: state.playState = .playing
        case .paused: state.playState = .paused
        }
        state.shuffle = engine.shuffleEnabled
        state.repeatAll = engine.repeatEnabled
        state.volume = Double(engine.volume)
        let elapsed = finite(engine.currentTime), duration = finite(seekableDuration(engine))
        state.elapsedSeconds = Int(elapsed)
        state.elapsedHundredths = Int(elapsed * 100) % 100
        state.duration = duration
        state.songProgress = duration > 0 ? elapsed / duration : 0
        // ponytail: by track count, not playlist time as Sonique's ring is; sum durations if it matters.
        let count = engine.playlist.count
        state.trackNumber = engine.currentIndex >= 0 ? engine.currentIndex + 1 : 0
        state.trackID = engine.currentTrack?.id
        state.listProgress = count > 0 && engine.currentIndex >= 0 ? (Double(engine.currentIndex) + state.songProgress) / Double(count) : 0
        state.title = engine.playingTrack.map { track in
            [track.artist, track.title].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " - ")
        } ?? ""
        state.fileName = engine.currentTrack?.url.lastPathComponent ?? ""
        state.blinkersLit = blinkersLit
        state.version = BundleHelper.appVersion
        state.amp = Double(engine.getPreamp() / 24 + 0.5)
        state.balance = Double(engine.balance / 2 + 0.5)
        state.pitch = log2(Double(engine.playbackSpeed)) / speedOctaves + 0.5
        state.eq = (0..<SoniqueSkinScene.eqSliders).map { Double(engine.getEQBand(band(forSlider: $0, engine)) / 24 + 0.5) }
        state.eqEnabled = engine.isEQEnabled()
        state.eqPreset = presetName(engine)
        return state
    }

    /// The preset the equaliser is set to. Matching one remaps every built-in preset, and a snapshot is taken
    /// at each time update, so the last answer is kept until the equaliser changes (as AIMP's host does).
    private static func presetName(_ engine: AudioEngine) -> String {
        let curve = [engine.getPreamp()] + (0..<engine.eqConfiguration.bandCount).map(engine.getEQBand)
        if let last = presetMemo, last.curve == curve { return last.name }
        let name = engine.matchingEQPreset()?.name ?? "Custom"
        presetMemo = (curve, name)
        return name
    }

    private static var presetMemo: (curve: [Float], name: String)?

    /// Sets the equaliser to the built-in preset `step` places along from the one it is set to, round the
    /// ends; from a curve no preset makes, to the first or the last.
    static func stepEQPreset(by step: Int, _ engine: AudioEngine) {
        let presets = EQPreset.allPresets, current = engine.matchingEQPreset()
        let index = current.flatMap { preset in presets.firstIndex { $0.id == preset.id } } ?? (step > 0 ? -1 : 0)
        choose(presets[(index + step + presets.count) % presets.count], engine)
    }

    /// A preset picked is a preset heard: it turns the equaliser on, as in the other skin families.
    static func choose(_ preset: EQPreset, _ engine: AudioEngine) {
        preset.apply(to: engine)
        engine.setEQEnabled(true)
    }

    /// A dial turned to `value` (0–1), as NullPlayer's control (decision record § *Control mapping*):
    /// volume, each EQ band across ±12 dB, and the shuttle's seek to its share of the track (on
    /// release). The drawer's amp, balance and pitch knobs only show the engine's values (Amendment 4).
    static func setDial(_ control: SoniqueSkinControl, to value: Double, _ engine: AudioEngine) {
        let v = min(1, max(0, value))
        switch control {
        case .volume: engine.volume = Float(v)
        case .shuttle:
            if let time = seekTime(for: v, duration: seekableDuration(engine)) { engine.seek(to: time) }
        case .eqSlider(let slider), .eqPoint(let slider): engine.setEQBand(band(forSlider: slider, engine), gain: Float((v - 0.5) * 24))
        default: break
        }
    }

    /// The length the shuttle seeks through: none with no track loaded. A stream that failed mid-way
    /// clears `currentTrack` but keeps its library entry, so `engine.duration` stays positive.
    private static func seekableDuration(_ engine: AudioEngine) -> TimeInterval {
        engine.currentTrack == nil ? 0 : engine.duration
    }

    /// The time a shuttle turned to `value` (0–1) seeks to, or nil with no length to seek through.
    static func seekTime(for value: Double, duration: TimeInterval) -> TimeInterval? {
        duration > 0 ? value * duration : nil
    }

    /// Octaves of playback speed across the pitch knob's drawing: 0.25× to 4×.
    private static let speedOctaves = Double(log2(PitchTuningController.maxRate / PitchTuningController.minRate))

    /// Sonique's 20 sliders over the active layout, each driving the band at its share. Sonique runs
    /// the 21-band layout (`PlayerUIMode.usesModernEQLayout`), where slider n drives band n and the
    /// 20 kHz shelf has no slider.
    private static func band(forSlider slider: Int, _ engine: AudioEngine) -> Int {
        slider * engine.eqConfiguration.bandCount / SoniqueSkinScene.eqSliders
    }

    private static func finite(_ t: TimeInterval) -> Double { t.isFinite && t > 0 ? t : 0 }
}
