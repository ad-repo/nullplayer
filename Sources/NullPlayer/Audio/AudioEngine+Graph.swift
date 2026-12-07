import AVFoundation
import AppKit
import Accelerate
import CoreAudio
import AudioToolbox
import AudioStreaming
import NullPlayerCore
import ObjCExceptionCatcher

extension AudioEngine {
    // MARK: - Setup
    
    /// The local chain from the players' mixer on, in signal order; each node feeds the next and the
    /// last feeds `mainMixerNode`. Setup, rebuild and replacement all walk this, so a new stage is
    /// one entry here.
    ///
    ///     playerNode ─┐
    ///                 ├─► mixerNode ─► EQ profile ─► pitch ─► EQ ─► WMP enhancements ─► main mixer
    ///     crossfade ──┘
    ///
    /// Pitch sits AFTER the mixer so a single instance handles both player + crossfade, and the
    /// spectrum tap on mixerNode keeps capturing pre-profile, pre-pitch (source) frequencies.
    private var localEffectChain: [AVAudioNode] {
        [mixerNode, eqProfileController.localNode, tuningController.localPitchNode, eqNode, wmpWOWController.localNode]
    }

    private var localGraphNodes: [AVAudioNode] { [playerNode, crossfadePlayerNode] + localEffectChain }

    /// Attach whatever of the local graph is not attached: everything on a new engine, a replaced
    /// node, or one a failed rebuild detached.
    private func attachLocalGraph() {
        for node in localGraphNodes where !engine.attachedNodes.contains(node) {
            engine.attach(node)
        }
    }

    private func connectLocalGraph(format: AVAudioFormat) {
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
    
    // MARK: - Audio Configuration Change Handling
    
    /// Handle audio configuration changes (device format changes)
    /// Called when AVAudioEngine detects a configuration change (e.g., device sample rate changed)
    @objc func handleAudioConfigChange(_ notification: Notification) {
        // This notification is delivered on an unspecified thread. `engine` is a `var`
        // reassigned on main by replaceFailedAudioGraph(), so its identity is compared on
        // main; only the lock-guarded rebuild flag is safe to read here.
        guard let notifyingEngine = notification.object as? AVAudioEngine,
              !noteConfigChangeIfRebuilding() else { return }
        NSLog("AudioEngine: Configuration change detected")

        DispatchQueue.main.async { [weak self] in
            guard let self, notifyingEngine === self.engine else { return }

            self.audioGraphRecovery.scheduleConfigurationChange { [weak self] in
                guard let self else { return }

                // Reset the recovery budget here rather than when the notification
                // arrived: until this point the graph is still unusable, and clearing the
                // deferred state early opens a window where playback paths see a ready
                // gate and schedule onto a graph that has not been rebuilt yet.
                self.audioGraphRecovery.startNewRecoveryCycle()

                guard CastManager.shared.activeSession == nil, !self.isAnyCastingActive else {
                    self.audioGraphRecovery.deferRebuild()
                    NSLog("AudioEngine: Deferring graph rebuild while cast routing is active")
                    return
                }

                self.rebuildAudioGraph()
            }
        }
    }

    /// Whether playing this track renders through the local AVAudioEngine graph.
    /// Streaming tracks run on AudioStreaming's own engine and EQ, so local graph
    /// recovery must never gate them.
    static func playbackUsesLocalAudioGraph(_ track: Track) -> Bool {
        track.playbackRoute == .local
    }

    /// True while the local graph must not carry playback: either recovery is pending, or a
    /// failed replacement left its audio units unusable. `audioGraphNeedsReplacement` is
    /// tracked separately from the coordinator's state and outlives a recovery-cycle reset,
    /// so both have to be consulted before scheduling onto the graph.
    private var isAudioGraphUnusableForPlayback: Bool {
        audioGraphRecovery.isDeferred || audioGraphNeedsReplacement
    }

    /// Applies a deferred local graph rebuild once cast routing has fully cleared.
    /// Returns false when callers should avoid starting or scheduling playback.
    @discardableResult
    func rebuildAudioGraphIfDeferredAfterCast(clearPendingIntentOnSuccess: Bool = true) -> Bool {
        guard isAudioGraphUnusableForPlayback else { return true }
        guard CastManager.shared.activeSession == nil, !isAnyCastingActive else { return false }

        NSLog("AudioEngine: Applying deferred graph rebuild before local playback")
        rebuildAudioGraph()
        if clearPendingIntentOnSuccess, !isAudioGraphUnusableForPlayback {
            audioGraphRecovery.clearPendingIntent()
        }
        return !isAudioGraphUnusableForPlayback
    }

    func deferPlaybackIntentUntilAudioGraphReady(_ intent: AudioGraphRecoveryIntent) {
        audioGraphRecovery.startNewRecoveryCycle()
        audioGraphRecovery.deferRebuild()
        audioGraphRecovery.replacePendingIntent(with: intent)
        scheduleDeferredAudioGraphRebuildRetry()
    }

    private func scheduleDeferredAudioGraphRebuildRetry() {
        audioGraphRecovery.scheduleRetry { [weak self] in
            guard let self else { return }

            guard self.isAudioGraphUnusableForPlayback else { return }
            guard self.rebuildAudioGraphIfDeferredAfterCast(clearPendingIntentOnSuccess: false) else {
                self.scheduleDeferredAudioGraphRebuildRetry()
                return
            }

            self.replayPendingDeferredAudioGraphPlaybackIntent()
        }
    }

    private func replayPendingDeferredAudioGraphPlaybackIntent() {
        guard let intent = audioGraphRecovery.takePendingIntent() else { return }

        switch intent {
        case .play:
            play()
        case .playTrack(let index):
            playTrack(at: index)
        case .playNow(let request):
            if request.isInPlace(in: playlist) {
                startPlayNowLocally(request)
                // A failed Play Now takes its tracks back out of the playlist.
                playlistDidChange()
            } else if let index = playlist.firstIndex(where: { $0.id == request.startTrackID }) {
                // The playlist was edited while the request was held, so its skip bound and
                // rollback no longer point at its tracks; play the chosen track as a plain Play.
                playTrack(at: index)
            }
        case .loadTrack(let index, let intent, let transport):
            loadTrack(at: index, intent: intent, transport: transport)
        case .loadLocalImmediate(let index):
            guard index >= 0, index < playlist.count else { return }
            loadLocalTrackForImmediatePlayback(playlist[index], at: index)
        }
    }

    private func moveToNonPlayingStateAfterGraphRebuildFailure(
        position: TimeInterval,
        fallbackState: PlaybackState = .paused
    ) {
        playbackStartDate = nil
        suspendedLocalPlaybackClockForSleep = false
        _currentTime = position
        lastReportedTime = position
        state = fallbackState
        stopTimeUpdates()
    }

    private func reconnectAudioGraph(format mixerFormat: AVAudioFormat) -> Bool {
        var exceptionError: NSError?
        let connected = NPObjCExceptionCatch({
            #if DEBUG
            self.audioGraphRecovery.injectFaultForTesting(at: "connect")
            #endif
            self.attachLocalGraph()
            self.connectLocalGraph(format: mixerFormat)
        }, &exceptionError)

        guard connected else {
            let reason = exceptionError?.localizedFailureReason
                ?? exceptionError?.localizedDescription
                ?? "unknown Objective-C exception"
            NSLog("AudioEngine: AVAudioEngine graph reconnect failed; deferring rebuild: %@", reason)
            audioGraphRecovery.deferRebuild()
            return false
        }

        return true
    }

    private func disconnectAudioGraphForRebuild() -> Bool {
        var exceptionError: NSError?
        let disconnected = NPObjCExceptionCatch({
            #if DEBUG
            self.audioGraphRecovery.injectFaultForTesting(at: "disconnect")
            #endif
            let attached = self.engine.attachedNodes
            for node in self.localGraphNodes where attached.contains(node) {
                self.engine.disconnectNodeOutput(node)
            }
        }, &exceptionError)

        guard disconnected else {
            let reason = exceptionError?.localizedFailureReason
                ?? exceptionError?.localizedDescription
                ?? "unknown Objective-C exception"
            NSLog("AudioEngine: AVAudioEngine graph disconnect failed; deferring rebuild: %@", reason)
            audioGraphRecovery.deferRebuild()
            return false
        }

        return true
    }

    /// Replace every local node; none of the failed graph's audio units are reused.
    private func replaceFailedAudioGraph() -> Bool {
        audioGraphNeedsReplacement = true
        audioGraphRecovery.deferRebuild()
        NSLog("AudioEngine: Replacing failed local audio graph")
        let bypass = eqNode.bypass
        let preamp = eqNode.globalGain
        NotificationCenter.default.removeObserver(self, name: .AVAudioEngineConfigurationChange, object: engine)
        // This is the engine that just raised an Objective-C exception. `mainMixerNode`
        // realizes a connection on first access and `stop()` walks the same broken graph,
        // so neither may run unguarded. A failure here is not fatal — the engine is
        // discarded either way — but it must not take the process down.
        var outputVolume: Float = 1
        var teardownError: NSError?
        let torndown = NPObjCExceptionCatch({
            outputVolume = self.engine.mainMixerNode.outputVolume
            self.engine.stop()
        }, &teardownError)
        if !torndown {
            let reason = teardownError?.localizedFailureReason
                ?? teardownError?.localizedDescription
                ?? "unknown Objective-C exception"
            NSLog("AudioEngine: Failed graph teardown raised during replacement; continuing: %@", reason)
        }
        engine = AVAudioEngine()
        playerNode = AVAudioPlayerNode()
        crossfadePlayerNode = AVAudioPlayerNode()
        mixerNode = AVAudioMixerNode()
        eqNode = AVAudioUnitEQ(numberOfBands: EQBandProgram.physicalBandCount)
        tuningController.replaceLocalPitchNode()
        eqProfileController.replaceLocalNode()
        programEQNode(for: activeEQConfiguration)
        eqNode.bypass = bypass
        eqNode.globalGain = preamp

        defer {
            NotificationCenter.default.addObserver(self, selector: #selector(handleAudioConfigChange),
                                                  name: .AVAudioEngineConfigurationChange, object: engine)
        }
        var exceptionError: NSError?
        let attached = NPObjCExceptionCatch({
            self.attachLocalGraph()
        }, &exceptionError)
        guard attached else { return false }
        playerNode.volume = 1
        crossfadePlayerNode.volume = 0
        playerNode.pan = balance
        crossfadePlayerNode.pan = balance
        var volumeError: NSError?
        guard NPObjCExceptionCatch({
            self.engine.mainMixerNode.outputVolume = outputVolume
        }, &volumeError) else { return false }

        // Restore routing without changing the user's persisted device preference. A device
        // that went away is the most common cause of the failure being recovered from here,
        // so a rejected selection falls back to the system default (which the fresh engine
        // already uses) instead of failing every retry until the budget runs out.
        if var deviceID = currentOutputDeviceID {
            var status: OSStatus = -1
            if let unit = engine.outputNode.audioUnit {
                status = AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice,
                                              kAudioUnitScope_Global, 0, &deviceID,
                                              UInt32(MemoryLayout<AudioDeviceID>.size))
            }
            if status != noErr {
                NSLog("AudioEngine: Output device %u unavailable during graph replacement (status %d); falling back to the system default",
                      deviceID, status)
                currentOutputDeviceID = nil
            }
        }
        let format = engine.outputNode.inputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0,
              reconnectAudioGraph(format: format) else { return false }
        audioGraphNeedsReplacement = false
        return true
    }

    /// A configuration change delivered while `rebuildAudioGraph()` is mutating the graph is
    /// dropped by `handleAudioConfigChange` — most of them are provoked by that mutation.
    /// A genuine device change is not, so a completed rebuild re-reads its own output format
    /// and schedules one more rebuild when it no longer matches what was connected.
    /// Comparing formats is what makes this terminate: a self-provoked notification leaves
    /// the format the graph was just built with.
    private func rebuildAgainIfOutputFormatChangedDuringRebuild(connectedFormat: AVAudioFormat?) {
        guard takeConfigChangeArrivedDuringRebuild(), let connectedFormat else { return }
        let current = engine.mainMixerNode.outputFormat(forBus: 0)
        guard current.sampleRate > 0,
              current.sampleRate != connectedFormat.sampleRate
                || current.channelCount != connectedFormat.channelCount else { return }

        NSLog("AudioEngine: Output format changed during rebuild (%@ -> %@); rebuilding again",
              connectedFormat.description, current.description)
        audioGraphRecovery.scheduleConfigurationChange { [weak self] in
            self?.rebuildAudioGraph()
        }
    }

    /// Rebuild the audio graph with the new output format
    /// Called after a device change that affects the audio format
    func rebuildAudioGraph() {
        audioGraphRecovery.beginRebuild()
        isRebuildingAudioGraph = true
        var connectedFormat: AVAudioFormat?
        defer {
            isRebuildingAudioGraph = false
            rebuildAgainIfOutputFormatChangedDuringRebuild(
                connectedFormat: audioGraphNeedsReplacement ? nil : connectedFormat
            )
        }

        let wasPlaying = state == .playing
        let wasPaused = state == .paused
        let wasStopped = state == .stopped
        let currentPosition = currentTime
        let shouldRescheduleLocalTrack = !isStreamingPlayback && audioFile != nil
        let resumePosition: TimeInterval = (wasPlaying || wasPaused) ? currentPosition : 0

        // Get new format from the updated output device
        let mixerFormat = engine.mainMixerNode.outputFormat(forBus: 0)
        guard mixerFormat.sampleRate > 0, mixerFormat.channelCount > 0 else {
            // beginRebuild() cancelled any pending retry, so this path has to re-arm one or
            // a device that is still settling never gets rebuilt. The graph has not been
            // mutated yet and playback state is untouched, so no intent is recorded here —
            // the retry re-enters rebuildAudioGraph() and captures the state then.
            audioGraphRecovery.deferRebuild()
            NSLog("AudioEngine: Deferring graph rebuild because output format is not ready: %@", mixerFormat.description)
            scheduleDeferredAudioGraphRebuildRetry()
            return
        }

        NSLog("AudioEngine: Rebuilding graph with format: %@", mixerFormat.description)

        if engine.isRunning {
            engine.pause()
        }

        let tapWasInstalled = wasPlaying && !isStreamingPlayback
        mixerNode.removeTap(onBus: 0)
        playbackGeneration += 1 // Invalidate callbacks before stop releases scheduled buffers.
        playerNode.stop()
        crossfadePlayerNode.stop()
        if !isStreamingPlayback {
            clearGaplessSuccessor()
            crossfadeTimer?.invalidate()
            crossfadeTimer = nil
            isCrossfading = false
            localCrossfadePreparation.reset()
            crossfadeTargetID = nil
            crossfadePlayerNode.volume = 0
            crossfadeAudioFile = nil
            crossfadePlayerIsActive = false
            playerNode.volume = 1.0
        }

        // A caught exception can leave the graph partially disconnected. Retrying
        // mutations on that same graph indefinitely cannot repair its audio units.
        if audioGraphNeedsReplacement || !disconnectAudioGraphForRebuild() || !reconnectAudioGraph(format: mixerFormat) {
            guard replaceFailedAudioGraph() else {
                if wasPlaying && !isStreamingPlayback {
                    audioGraphRecovery.addPendingIntentIfAbsent(.play)
                }
                if !isStreamingPlayback {
                    moveToNonPlayingStateAfterGraphRebuildFailure(
                        position: resumePosition,
                        fallbackState: wasStopped ? .stopped : .paused
                    )
                }
                scheduleDeferredAudioGraphRebuildRetry()
                return
            }
        }
        audioGraphRecovery.finishRebuild()
        connectedFormat = engine.mainMixerNode.outputFormat(forBus: 0)

        if tapWasInstalled {
            installSpectrumTap(format: nil)
        }

        // Re-schedule current audio if a local file was loaded.
        if shouldRescheduleLocalTrack, let file = audioFile {
            do {
                if wasPlaying {
                    try engine.start()
                }
                
                // Increment generation to invalidate old completion handlers
                playbackGeneration += 1

                guard scheduleLocalFile(file, fromTrackPosition: resumePosition, generation: playbackGeneration) else {
                    NSLog("AudioEngine: No remaining frames after config change")
                    moveToNonPlayingStateAfterGraphRebuildFailure(
                        position: resumePosition,
                        fallbackState: wasStopped ? .stopped : .paused
                    )
                    return
                }
                if wasPlaying {
                    playerNode.play()
                    playbackStartDate = Date()
                    suspendedLocalPlaybackClockForSleep = false
                    state = .playing
                    startTimeUpdates()
                } else if wasPaused {
                    playbackStartDate = nil
                    suspendedLocalPlaybackClockForSleep = false
                    state = .paused
                    stopTimeUpdates()
                } else if wasStopped {
                    playbackStartDate = nil
                    suspendedLocalPlaybackClockForSleep = false
                    state = .stopped
                    stopTimeUpdates()
                }
                _currentTime = resumePosition
                lastReportedTime = resumePosition
                
                NSLog("AudioEngine: Re-scheduled local playback from %.2fs after config change (playing=%d)", resumePosition, wasPlaying ? 1 : 0)
            } catch {
                NSLog("AudioEngine: Failed to restart after config change: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
                audioGraphNeedsReplacement = true
                if wasPlaying {
                    audioGraphRecovery.addPendingIntentIfAbsent(.play)
                }
                moveToNonPlayingStateAfterGraphRebuildFailure(
                    position: resumePosition,
                    fallbackState: wasStopped ? .stopped : .paused
                )
                audioGraphRecovery.deferRebuild()
                scheduleDeferredAudioGraphRebuildRetry()
            }
        }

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
    
    func setupSpectrumAnalyzer() {
        // Create FFT setup
        fftSetup = vDSP_DFT_zop_CreateSetup(nil, vDSP_Length(fftSize), .FORWARD)
        
        // Note: The tap will be installed when loading a track with the correct format
        // Initial tap installation is deferred until we have an actual audio file
    }
    
    /// Install or reinstall the spectrum analyzer tap with the given format
    func installSpectrumTap(format: AVAudioFormat?) {
        // Remove existing tap if any
        // Tap on mixerNode (not playerNode) to capture BOTH players during crossfade
        mixerNode.removeTap(onBus: 0)
        
        // Install new tap on mixerNode - captures combined audio from both player nodes
        // This ensures visualization works during crossfade and regardless of which player is active
        mixerNode.installTap(onBus: 0, bufferSize: AVAudioFrameCount(fftSize), format: nil) { [weak self] buffer, _ in
            self?.processAudioBuffer(buffer)
        }
    }
    
    #if DEBUG
    private static let tracesTap = ProcessInfo.processInfo.environment["WINAMP_MODERN_VIS_GAPS"] != nil
    private static let tapTraceLock = NSLock()
    private static var tapTraceCounts: [Int: Int] = [:]
    private static var tapTraceReported: CFAbsoluteTime = 0
    private static func traceTapBuffer(frames: Int) {
        guard tracesTap else { return }
        tapTraceLock.lock()
        tapTraceCounts[frames, default: 0] += 1
        let now = CFAbsoluteTimeGetCurrent()
        guard now - tapTraceReported >= 1 else { return tapTraceLock.unlock() }
        let elapsed = tapTraceReported > 0 ? now - tapTraceReported : 1
        let counts = tapTraceCounts
        tapTraceCounts.removeAll(keepingCapacity: true)
        tapTraceReported = now
        tapTraceLock.unlock()
        let total = counts.values.reduce(0, +)
        let short = counts.filter { $0.key < 2_048 }.values.reduce(0, +)
        let shape = counts.sorted { $0.key < $1.key }
            .map { "\($0.key)x\($0.value)" }.joined(separator: " ")
        NSLog("%@", "WM-VIS-GAP tap buffers=\(total) rate=\(Int(Double(total) / elapsed))/s "
              + "short(<2048)=\(short) frames=[\(shape)]")
    }
    #endif

    private func processAudioBuffer(_ buffer: AVAudioPCMBuffer) {
        guard spectrumNeeded || waveformNeeded || stereoNeeded || fullStereoNeeded || magnitudesNeeded
              || beatsNeeded else { return }
        guard let channelData = buffer.floatChannelData else { return }

        let frameCount = Int(buffer.frameLength)
        guard frameCount > 0 else { return }
        #if DEBUG
        // `WINAMP_MODERN_VIS_GAPS` — what the mixer tap actually delivers, once a second: how many
        // buffers, the frame lengths among them, and how many were too short to publish full-rate
        // stereo. `installTap(bufferSize:)` is a *request*, not a contract, and a consumer that
        // needs a whole 2048 frames silently gets nothing from a shorter one.
        Self.traceTapBuffer(frames: frameCount)
        #endif
        let channelCount = Int(buffer.format.channelCount)
        let bufferSampleRate = buffer.format.sampleRate

        if waveformNeeded {
            enqueueWaveformSamplesAndPost(
                channelData: channelData,
                channelCount: channelCount,
                frameCount: frameCount,
                sampleRate: bufferSampleRate
            )
        }

        // Publish stereo PCM data when needed (independent of spectrum)
        if stereoNeeded && frameCount >= 512 {
            let pcmSize = 512
            let pcmStride = frameCount / pcmSize
            // Extract and downsample left and right channels
            if channelCount == 1 {
                // Mono: duplicate to both channels
                for i in 0..<pcmSize {
                    let sample = channelData[0][i * pcmStride]
                    stereoPcmLeft[i] = sample
                    stereoPcmRight[i] = sample
                }
            } else {
                // Stereo: separate channels
                for i in 0..<pcmSize {
                    stereoPcmLeft[i] = channelData[0][i * pcmStride]
                    stereoPcmRight[i] = channelData[1][i * pcmStride]
                }
            }

            // Post notification with left/right copies
            let leftCopy = Array(stereoPcmLeft)
            let rightCopy = Array(stereoPcmRight)
            NotificationCenter.default.post(
                name: .audioStereoPCMDataUpdated,
                object: self,
                userInfo: [
                    "left": leftCopy,
                    "right": rightCopy,
                    "sampleRate": bufferSampleRate
                ]
            )
        }

        // Publish full-rate (undecimated) stereo PCM data when needed
        if fullStereoNeeded && frameCount >= 2048 {
            // Extract exactly 2048 samples from the buffer
            let pcmSize = 2048
            if channelCount == 1 {
                // Mono: duplicate to both channels
                for i in 0..<pcmSize {
                    let sample = channelData[0][i]
                    fullStereoPcmLeft[i] = sample
                    fullStereoPcmRight[i] = sample
                }
            } else {
                // Stereo: separate channels
                for i in 0..<pcmSize {
                    fullStereoPcmLeft[i] = channelData[0][i]
                    fullStereoPcmRight[i] = channelData[1][i]
                }
            }

            // Post notification with left/right copies
            let leftCopy = Array(fullStereoPcmLeft)
            let rightCopy = Array(fullStereoPcmRight)
            NotificationCenter.default.post(
                name: .audioStereoPCMFullDataUpdated,
                object: self,
                userInfo: [
                    "left": leftCopy,
                    "right": rightCopy,
                    "sampleRate": bufferSampleRate
                ]
            )
        }

        // The FFT runs when spectrum OR raw magnitudes are demanded; the 75-band spectrum
        // work below is gated separately by `spectrumNeeded` so an octave-only (magnitudes)
        // consumer does not pay for it.
        // The BPM readout and beats hear every sample, ahead of the FFT's slice and throttle.
        if spectrumNeeded || magnitudesNeeded || beatsNeeded {
            bpmDetector.process(channels: channelData, channelCount: channelCount,
                                frameCount: frameCount, sampleRate: bufferSampleRate,
                                postBeats: beatsNeeded)
        }
        guard spectrumNeeded || magnitudesNeeded, frameCount >= fftSize, let fftSetup = fftSetup else { return }

        // Throttle updates to 60Hz max to prevent memory buildup
        let now = CFAbsoluteTimeGetCurrent()
        let shouldUpdate = now - lastSpectrumUpdateTime >= spectrumUpdateInterval
        guard shouldUpdate else { return }
        lastSpectrumUpdateTime = now

        // Get audio samples (mono mix if stereo) - use pre-allocated buffer
        if channelCount == 1 {
            memcpy(&fftSamples, channelData[0], fftSize * MemoryLayout<Float>.size)
        } else {
            // Mix stereo to mono
            for i in 0..<fftSize {
                fftSamples[i] = (channelData[0][i] + channelData[1][i]) / 2.0
            }
        }


        // Store raw PCM data for waveform visualization (before windowing)
        // Downsample to 512 samples for efficient storage and lowest latency
        let pcmSize = 512
        let pcmStride = fftSize / pcmSize
        for i in 0..<pcmSize {
            fftPcmSamples[i] = fftSamples[i * pcmStride]
        }

        // Post notification for low-latency visualization (direct from audio tap)
        // Copy to avoid data races since we reuse the buffer
        let pcmCopy = Array(fftPcmSamples)
        pcmUserInfo["pcm"] = pcmCopy
        pcmUserInfo["sampleRate"] = bufferSampleRate
        NotificationCenter.default.post(
            name: .audioPCMDataUpdated,
            object: self,
            userInfo: pcmUserInfo
        )

        // Also store in property for legacy access - coalesce dispatches
        if !pendingPcmUpdate {
            pendingPcmUpdate = true
            let pcmForMain = pcmCopy
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.pendingPcmUpdate = false
                self.pcmSampleRate = bufferSampleRate
                self.pcmData = pcmForMain
            }
        }

        // Apply Hann window - use pre-allocated buffers
        vDSP_hann_window(&fftWindow, vDSP_Length(fftSize), Int32(vDSP_HANN_NORM))
        vDSP_vmul(fftSamples, 1, fftWindow, 1, &fftSamples, 1, vDSP_Length(fftSize))
        
        // Perform FFT - use pre-allocated buffers
        // Zero out imagIn (realIn gets samples)
        memset(&fftImagIn, 0, fftSize * MemoryLayout<Float>.size)
        memcpy(&fftRealIn, &fftSamples, fftSize * MemoryLayout<Float>.size)
        
        vDSP_DFT_Execute(fftSetup, &fftRealIn, &fftImagIn, &fftRealOut, &fftImagOut)
        
        // Calculate magnitudes - use pre-allocated buffer
        for i in 0..<fftSize / 2 {
            fftMagnitudes[i] = sqrt(fftRealOut[i] * fftRealOut[i] + fftImagOut[i] * fftImagOut[i])
        }

        // Post raw linear magnitudes for octave band analysis (gated by magnitudesNeeded)
        if magnitudesNeeded {
            let magnitudesCopy = Array(fftMagnitudes.prefix(fftSize / 2))
            NotificationCenter.default.post(
                name: .audioFFTMagnitudesUpdated,
                object: self,
                userInfo: [
                    "magnitudes": magnitudesCopy,
                    "sampleRate": buffer.format.sampleRate,
                    "fftSize": fftSize
                ]
            )
        }

        // Everything below is the 75-band spectrum path; skip it for magnitudes-only consumers.
        guard spectrumNeeded else { return }

        // Convert to dB and normalize - use pre-allocated buffer
        var one: Float = 1.0
        vDSP_vdbcon(fftMagnitudes, 1, &one, &fftLogMagnitudes, 1, vDSP_Length(fftSize / 2), 0)
        
        // Map to 75 bands (classic skin-style) using logarithmic frequency mapping
        // Zero out pre-allocated buffer
        let bandCount = 75
        memset(&fftNewSpectrum, 0, bandCount * MemoryLayout<Float>.size)
        
        let minFreq: Float = 20
        let maxFreq: Float = 20000
        let sampleRate = Float(buffer.format.sampleRate)
        let binWidth = sampleRate / Float(fftSize)
        let normMode = spectrumNormalizationMode
        
        for band in 0..<bandCount {
            // Calculate band edges and center frequency
            let startFreq = minFreq * pow(maxFreq / minFreq, Float(band) / Float(bandCount))
            let endFreq = minFreq * pow(maxFreq / minFreq, Float(band + 1) / Float(bandCount))
            let centerFreq = sqrt(startFreq * endFreq)
            
            if normMode == .accurate {
                // Accurate mode - sum total power across all bins in band, then convert to dB
                // High freq bands have more bins, so total power scales with bandwidth
                let startBin = max(1, Int(startFreq / binWidth))
                let endBin = max(startBin, min(fftSize / 2 - 1, Int(endFreq / binWidth)))
                
                // Peak aggregation per band (BeSpec approach).
                // RMS averaging dilutes treble: a high-freq band with 80 mostly-empty bins
                // averages to near zero. Peak picks the loudest component, giving treble
                // equal standing with bass.
                var peakMag: Float = 0
                for bin in startBin...endBin {
                    if fftMagnitudes[bin] > peakMag { peakMag = fftMagnitudes[bin] }
                }

                // BeSpec calibration: HANN_CORRECTION (2.0) × energy-preserving FFT scale (1/√N).
                let bespecFactor: Float = 2.0 / sqrt(Float(fftSize))
                let calibratedMag = peakMag * bespecFactor
                let dB = 20.0 * log10(max(calibratedMag, 1e-10))

                let ceiling: Float = 0.0
                let floor: Float = -20.0
                let normalized = (dB - floor) / (ceiling - floor)
                
                fftNewSpectrum[band] = max(0, min(1.0, normalized))
            } else {
                // Adaptive/Dynamic modes - interpolate at center frequency
                let exactBin = centerFreq / binWidth
                let lowerBin = max(0, Int(exactBin))
                let upperBin = min(lowerBin + 1, fftSize / 2 - 1)
                let fraction = exactBin - Float(lowerBin)
                let interpMag = fftMagnitudes[lowerBin] * (1.0 - fraction) + fftMagnitudes[upperBin] * fraction
                
                // Apply bandwidth scaling and frequency weighting
                let bandMagnitude = interpMag * spectrumBandwidthScales[band]
                fftNewSpectrum[band] = bandMagnitude * spectrumFrequencyWeights[band]
            }
        }
        
        // Apply normalization based on selected mode
        switch normMode {
        case .accurate:
            // dB scaling already applied above - no additional processing needed
            break
            
        case .adaptive:
            // Global adaptive normalization - adapts to overall loudness
            // Preserves relative levels between frequency regions
            var globalPeak: Float = 0
            for i in 0..<bandCount {
                globalPeak = max(globalPeak, fftNewSpectrum[i])
            }
            
            if globalPeak > 0 {
                // Update global adaptive peak (slow rise, slower decay)
                if globalPeak > spectrumGlobalPeak {
                    spectrumGlobalPeak = spectrumGlobalPeak * 0.92 + globalPeak * 0.08
                } else {
                    spectrumGlobalPeak = spectrumGlobalPeak * 0.995 + globalPeak * 0.005
                }
                
                // Target reference level based on adaptive peak
                let targetReferenceLevel = max(spectrumGlobalPeak * 0.5, globalPeak * 0.3)
                
                // Smooth the reference level to prevent pulsing from max() jumps
                spectrumGlobalReferenceLevel = spectrumGlobalReferenceLevel * 0.85 + targetReferenceLevel * 0.15
                let referenceLevel = max(spectrumGlobalReferenceLevel, 0.001)
                
                // Normalize all bands using global reference
                for i in 0..<bandCount {
                    let normalized = min(1.0, fftNewSpectrum[i] / referenceLevel)
                    fftNewSpectrum[i] = pow(normalized, 0.5)  // Square root curve for dynamics
                }
            }
            
        case .dynamic:
            // Per-region normalization - best visual appeal for music
            // Each frequency region (bass, mid, treble) normalizes independently
            let regionRanges = [(0, 25), (25, 50), (50, 75)]  // bass, mid, treble
            
            for (regionIndex, (start, end)) in regionRanges.enumerated() {
                // Find peak in this region
                var regionPeak: Float = 0.0
                for i in start..<end {
                    regionPeak = max(regionPeak, fftNewSpectrum[i])
                }
                
                guard regionPeak > 0 else { continue }
                
                // Update adaptive peak for this region
                if regionPeak > spectrumRegionPeaks[regionIndex] {
                    spectrumRegionPeaks[regionIndex] = spectrumRegionPeaks[regionIndex] * 0.92 + regionPeak * 0.08
                } else {
                    spectrumRegionPeaks[regionIndex] = spectrumRegionPeaks[regionIndex] * 0.995 + regionPeak * 0.005
                }
                
                // Target reference level for this region
                let targetReferenceLevel = max(spectrumRegionPeaks[regionIndex] * 0.5, regionPeak * 0.3)
                
                // Smooth the reference level to prevent pulsing from max() jumps
                spectrumRegionReferenceLevels[regionIndex] = spectrumRegionReferenceLevels[regionIndex] * 0.85 + targetReferenceLevel * 0.15
                let referenceLevel = max(spectrumRegionReferenceLevels[regionIndex], 0.001)
                
                // Normalize bands in this region
                for i in start..<end {
                    let normalized = min(1.0, fftNewSpectrum[i] / referenceLevel)
                    fftNewSpectrum[i] = pow(normalized, 0.5)  // Square root curve
                }
            }
        }
        
        // Smooth with previous values (decay) and update on main thread.
        // Keep only the latest frame while one main-queue update is pending.
        let spectrumCopy = Array(fftNewSpectrum)
        var shouldScheduleSpectrumUpdate = false
        spectrumUpdateLock.lock()
        pendingSpectrumFrame = spectrumCopy
        if !spectrumUpdateScheduled {
            spectrumUpdateScheduled = true
            shouldScheduleSpectrumUpdate = true
        }
        spectrumUpdateLock.unlock()

        if shouldScheduleSpectrumUpdate {
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.spectrumUpdateLock.lock()
                let spectrumFrame = self.pendingSpectrumFrame
                self.pendingSpectrumFrame = nil
                self.spectrumUpdateScheduled = false
                self.spectrumUpdateLock.unlock()

                guard let spectrumFrame else { return }
                for i in 0..<bandCount {
                    // Fast attack, smooth decay for all modes
                    if spectrumFrame[i] > self.spectrumData[i] {
                        self.spectrumData[i] = spectrumFrame[i]
                    } else {
                        self.spectrumData[i] = self.spectrumData[i] * 0.90 + spectrumFrame[i] * 0.10
                    }
                }
                self.delegate?.audioEngineDidUpdateSpectrum(self.spectrumData)
                NotificationCenter.default.post(
                    name: .audioSpectrumDataUpdated,
                    object: self,
                    userInfo: ["spectrum": self.spectrumData]
                )
            }
        }
    }

    private func enqueueWaveformSamplesAndPost(
        channelData: UnsafePointer<UnsafeMutablePointer<Float>>,
        channelCount: Int,
        frameCount: Int,
        sampleRate: Double
    ) {
        guard channelCount > 0 else { return }
        for i in 0..<frameCount {
            let left = channelData[0][i]
            let right = channelCount > 1 ? channelData[1][i] : left
            appendWaveformSample(left: left, right: right)
        }
        postAvailableWaveformChunks(sampleRate: sampleRate)
    }

    private func appendWaveformSample(left: Float, right: Float) {
        if waveformRingCount == waveformLeftRing.count {
            waveformRingReadIndex = (waveformRingReadIndex + 1) % waveformLeftRing.count
            waveformRingCount -= 1
        }

        waveformLeftRing[waveformRingWriteIndex] = left
        waveformRightRing[waveformRingWriteIndex] = right
        waveformRingWriteIndex = (waveformRingWriteIndex + 1) % waveformLeftRing.count
        waveformRingCount += 1
    }

    private func postAvailableWaveformChunks(sampleRate: Double) {
        let chunkSize = waveformLeftU8.count
        while waveformRingCount >= chunkSize {
            var index = waveformRingReadIndex
            for i in 0..<chunkSize {
                let leftInt = Int((waveformLeftRing[index] * 127.0) + 128.0)
                let rightInt = Int((waveformRightRing[index] * 127.0) + 128.0)
                waveformLeftU8[i] = UInt8(clamping: leftInt)
                waveformRightU8[i] = UInt8(clamping: rightInt)
                index += 1
                if index == waveformLeftRing.count {
                    index = 0
                }
            }

            waveformRingReadIndex = index
            waveformRingCount -= chunkSize

            waveformUserInfo["left"] = waveformLeftU8
            waveformUserInfo["right"] = waveformRightU8
            waveformUserInfo["sampleRate"] = sampleRate
            NotificationCenter.default.post(
                name: .audioWaveform576DataUpdated,
                object: self,
                userInfo: waveformUserInfo
            )
        }
    }
}
