import AVFoundation
import CoreAudio
import AudioToolbox
import NullPlayerCore
import ObjCExceptionCatcher
import Foundation

extension AudioEngine {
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
                self.rebuildAudioGraphUnlessCastActive()
            }
        }
    }

    /// Rebuilds the local graph, or defers the rebuild while cast routing is active. Every
    /// scheduled rebuild goes through here, so none of them can touch the graph under a cast.
    private func rebuildAudioGraphUnlessCastActive() {
        guard CastManager.shared.activeSession == nil, !isAnyCastingActive else {
            audioGraphRecovery.deferRebuild()
            NSLog("AudioEngine: Deferring graph rebuild while cast routing is active")
            return
        }
        rebuildAudioGraph()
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
        case .playTrack(let trackID, let row):
            // By ID: a drag while the request was held moves the row, not the track. A track
            // removed meanwhile has nothing to play.
            guard let index = playlistRow(of: trackID, preferring: row) else { return }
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

    /// Replace the local nodes of the failed graph. The WMP WOW node is the one kept: it is
    /// re-attached, as `testReplacementCarriesTheSRSNodeIntoTheNewGraph` pins. Returns the format
    /// the new graph was connected with, or nil when it could not be built.
    private func replaceFailedAudioGraph() -> AVAudioFormat? {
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
        soundEffectsController.replaceLocalNodes()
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
        guard attached else { return nil }
        playerNode.volume = 1
        crossfadePlayerNode.volume = 0
        playerNode.pan = balance
        crossfadePlayerNode.pan = balance
        var volumeError: NSError?
        guard NPObjCExceptionCatch({
            self.engine.mainMixerNode.outputVolume = outputVolume
        }, &volumeError) else { return nil }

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
              reconnectAudioGraph(format: format) else { return nil }
        audioGraphNeedsReplacement = false
        return format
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
            self?.rebuildAudioGraphUnlessCastActive()
        }
    }

    /// Rebuild the audio graph with the new output format
    /// Called after a device change that affects the audio format
    private func rebuildAudioGraph() {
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

        // Get new format from the updated output device. A graph awaiting replacement is judged
        // by the fresh engine's format in replaceFailedAudioGraph(), never by the failed one's.
        let mixerFormat = engine.mainMixerNode.outputFormat(forBus: 0)
        guard audioGraphNeedsReplacement || (mixerFormat.sampleRate > 0 && mixerFormat.channelCount > 0) else {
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
            guard let replacementFormat = replaceFailedAudioGraph() else {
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
            connectedFormat = replacementFormat
        } else {
            // The format read once above, which is the one the graph was connected with. A
            // second read here could already report a device change that landed mid-rebuild.
            connectedFormat = mixerFormat
        }
        audioGraphRecovery.finishRebuild()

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

#if DEBUG
    /// Recovery tests drive a real graph rebuild through this hook. Production code reaches the
    /// rebuild only through the recovery entry points above.
    func rebuildAudioGraphForTesting() {
        rebuildAudioGraph()
    }
#endif
}
