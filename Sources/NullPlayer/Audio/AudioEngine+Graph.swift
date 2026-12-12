import AVFoundation
import NullPlayerCore
import Foundation

extension AudioEngine {
    // MARK: - Setup
    
    /// The local chain from the players' mixer on, in signal order; each node feeds the next and the
    /// last feeds `mainMixerNode`. Setup, rebuild and replacement all walk this, so a new stage is
    /// one entry here.
    ///
    ///     playerNode ─┐
    ///                 ├─► mixerNode ─► EQ profile ─► pitch ─► EQ ─► sound effects ─► WMP enhancements ─► main mixer
    ///     crossfade ──┘
    ///
    /// Pitch sits AFTER the mixer so a single instance handles both player + crossfade, and the
    /// spectrum tap on mixerNode keeps capturing pre-profile, pre-pitch (source) frequencies.
    private var localEffectChain: [AVAudioNode] {
        [mixerNode, eqProfileController.localNode, tuningController.localPitchNode, eqNode]
            + soundEffectsController.localNodes + [wmpWOWController.localNode]
    }

    var localGraphNodes: [AVAudioNode] { [playerNode, crossfadePlayerNode] + localEffectChain }

    /// Attach whatever of the local graph is not attached: everything on a new engine, a replaced
    /// node, or one a failed rebuild detached.
    func attachLocalGraph() {
        for node in localGraphNodes where !engine.attachedNodes.contains(node) {
            engine.attach(node)
        }
    }

    func connectLocalGraph(format: AVAudioFormat) {
        engine.connect(playerNode, to: mixerNode, format: format)
        engine.connect(crossfadePlayerNode, to: mixerNode, format: format)
        let chain = localEffectChain
        for (node, next) in zip(chain, chain.dropFirst() + [engine.mainMixerNode as AVAudioNode]) {
            engine.connect(node, to: next, format: format)
        }
    }

    func setupAudioEngine() {
        attachLocalGraph()
        // Get the standard format from the mixer
        let mixerFormat = engine.mainMixerNode.outputFormat(forBus: 0)
        connectLocalGraph(format: mixerFormat)

        // Player nodes stay at unity gain (1.0) - volume applied at mainMixerNode
        // This ensures the spectrum tap captures volume-independent audio
        playerNode.volume = 1.0
        crossfadePlayerNode.volume = 0  // Still starts silent for crossfade
        playerNode.pan = balance
        crossfadePlayerNode.pan = balance
        
        // Apply initial volume to mainMixerNode (after EQ, before output)
        engine.mainMixerNode.outputVolume = volume
        
        // EQ is disabled (bypassed) by default - user must enable it
        eqNode.bypass = true
        
        // Load audio preferences
        loadAudioPreferences()
        
        // Prepare engine
        engine.prepare()
    }
    
    /// Load audio quality preferences from UserDefaults
    private func loadAudioPreferences() {
        gaplessPlaybackEnabled = UserDefaults.standard.bool(forKey: "gaplessPlaybackEnabled")
        volumeNormalizationEnabled = UserDefaults.standard.bool(forKey: "volumeNormalizationEnabled")
        sweetFadeEnabled = UserDefaults.standard.bool(forKey: "sweetFadeEnabled")
        // Load sweet fade duration with default of 5.0 seconds
        let savedDuration = UserDefaults.standard.double(forKey: "sweetFadeDuration")
        sweetFadeDuration = savedDuration > 0 ? savedDuration : 5.0
        sweetFadeOutOnly = UserDefaults.standard.bool(forKey: "sweetFadeOutOnly")
        pauseFadeEnabled = UserDefaults.standard.object(forKey: "pauseFadeEnabled") as? Bool ?? true
        tuningController.loadFromDefaults()
    }

    // MARK: - Reference Tuning

    /// Apply a Reference Tuning preset and persist it. Use `.off` to disable.
    func setTuningPreset(_ preset: PitchTuningController.Preset, persist: Bool = true) {
        tuningController.applyPreset(preset)
        if persist { tuningController.saveToDefaults() }
    }

    /// Direct cents override (used by --tuning-offset-cents). Source defaults to 440.
    /// Out-of-range cents are clamped by PitchTuningController.
    func setTuningOffsetCents(_ cents: Double, persist: Bool = true) {
        let source = 440.0
        let target = source * pow(2.0, cents / 1200.0)
        tuningController.applyPreset(.custom(source: source, target: target))
        if persist { tuningController.saveToDefaults() }
    }

    func setTuningEnabled(_ enabled: Bool, persist: Bool = true) {
        tuningController.setEnabled(enabled)
        if persist { tuningController.saveToDefaults() }
    }

    // MARK: - Playback Speed

    var playbackSpeed: Float {
        tuningController.rate
    }

    /// Apply tempo-preserving playback speed and persist it.
    func setPlaybackSpeed(_ value: Float, persist: Bool = true) {
        if !isStreamingPlayback, !isAnyCastingActive, state == .playing {
            _currentTime = currentTime
            lastReportedTime = _currentTime
            playbackStartDate = Date()
        }

        tuningController.setRate(value)
        if persist { tuningController.saveToDefaults() }

        let rate = tuningController.rate
        streamingPlayer?.rate = rate
        crossfadeStreamingPlayer?.rate = rate
        notifyPlaybackOptionsChanged()
    }
    
    /// Restore saved output device preference
    func restoreSavedOutputDevice() {
        guard let savedDeviceUID = UserDefaults.standard.string(forKey: "selectedOutputDeviceUID") else {
            return
        }
        
        // Find device by UID
        let devices = AudioOutputManager.shared.outputDevices
        guard let device = devices.first(where: { $0.uid == savedDeviceUID }) else {
            NSLog("AudioEngine: Saved output device not found: %@", savedDeviceUID)
            return
        }
        
        NSLog("AudioEngine: Restoring saved output device: %@ (%@)", device.name, savedDeviceUID)
        setOutputDevice(device.id)
    }
    
    func setupEqualizer() {
        // Program the live node for the boot layout (applies any canonical gains,
        // which start flat). EQ node is bypassed by default — user must enable via EQ window.
        programEQNode(for: activeEQConfiguration)
        eqNode.bypass = true
    }

    /// Program the shared 21-band EQ node for `config`: frequency, filter type,
    /// bandwidth, and bypass for every physical band, then apply that layout's
    /// canonical gains to its active bands. Re-runnable for live layout switching.
    ///
    /// Thread-safety: this mutates `frequency`/`filterType`/`bandwidth`/`bypass` on the
    /// live node while the render thread may be reading it. Layout switches are
    /// user-initiated and rare, so we accept a brief (~1 ms) reprogram artifact rather
    /// than gating on a buffer boundary. If it ever proves audible, pause/bypass the
    /// node around this call.
    func programEQNode(for config: EQConfiguration) {
        let program = EQBandProgram.program(for: config)
        for (index, setting) in program.enumerated() {
            let band = eqNode.bands[index]
            switch setting.role {
            case .lowShelf: band.filterType = .lowShelf
            case .highShelf: band.filterType = .highShelf
            case .parametric, .bypassed: band.filterType = .parametric
            }
            band.frequency = setting.frequency
            band.bandwidth = setting.bandwidth
            band.bypass = setting.bypass
        }

        activeEQConfiguration = config

        // Apply this layout's canonical gains to its active bands (flat if unseeded), and record
        // them, so the active layout always has an entry.
        let gains = canonicalGains[config.name] ?? Array(repeating: 0, count: config.bandCount)
        canonicalGains[config.name] = gains
        for (index, gain) in gains.enumerated() {
            eqNode.bands[index].gain = gain
        }
    }

    /// A layout's first use starts from another layout's curve, remapped; from then on it keeps
    /// its own.
    func seedGainsIfUnused(_ target: EQConfiguration, from source: EQConfiguration) {
        guard canonicalGains[target.name] == nil, let sourceGains = canonicalGains[source.name] else { return }
        canonicalGains[target.name] = EQBandRemapper.remap(gains: sourceGains, from: source, to: target)
    }

    /// Switch the active EQ layout (modern ↔ classic) on the live node without
    /// rebuilding it. Programs the new layout, restores its canonical gains (seeding
    /// from the previous layout only the first time a layout is used), and mirrors the
    /// change to the streaming player. Used by the live UI-mode switch.
    func applyEQLayout(forModernUI isModernUI: Bool) {
        let target = EQConfiguration.forModernUI(isModernUI)
        guard target != activeEQConfiguration else { return }

        seedGainsIfUnused(target, from: activeEQConfiguration)
        programEQNode(for: target)

        // Mirror the structural switch to both streaming graphs. The secondary player may be
        // actively fading in and can become primary immediately after this switch.
        streamingPlayer?.applyEQLayout(forModernUI: isModernUI)
        syncEQToStreamingPlayer()
        if let crossfadeStreamingPlayer {
            crossfadeStreamingPlayer.applyEQLayout(forModernUI: isModernUI)
            syncEQToStreamingPlayer(crossfadeStreamingPlayer)
        }
    }
    
}
