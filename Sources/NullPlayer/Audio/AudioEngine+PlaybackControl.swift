import AVFoundation
import Foundation

extension AudioEngine {
    // MARK: - Playback Control
    
    func play() {
        // If video casting is active, forward to video player
        if isVideoCastingActive {
            guard !AudioEngine.isHeadless else { return }
            WindowManager.shared.toggleVideoCastPlayPause()
            return
        }

        // If local video playback is active, don't start audio playback
        // (video has its own playback controls via the video player window)
        if !AudioEngine.isHeadless && WindowManager.shared.isVideoActivePlayback {
            NSLog("play(): Local video is active - ignoring audio play request")
            return
        }
        
        // If audio casting is active, forward command to CastManager
        if isCastingActive {
            NSLog("CastManager(#304 diag): play() cast gate — sessionState=%@ isCasting=%d isCastingActive=%d selectedSonosRooms=%d",
                  String(describing: CastManager.shared.activeSession?.state), CastManager.shared.isCasting ? 1 : 0, isCastingActive ? 1 : 0, CastManager.shared.selectedSonosRooms.count)
            Task {
                try? await CastManager.shared.resume()
            }
            return
        }

        if state != .playing {
            staleStreamingRefreshRetriedServiceIdentity = nil
        }
        
        if localTrackPreparation.update({ $0.intent = .playing }) { return }
        guard currentTrack != nil || !playlist.isEmpty else { return }

        // No local-graph gate here: streaming renders through AudioStreaming's own engine
        // and EQ, so a broken local graph must not block it. The gate lives on the local
        // branch below and on the local load paths.
        
        if currentTrack == nil && !playlist.isEmpty {
            if shuffleEnabled {
                currentIndex = startShufflePlaybackCycle() ?? 0
            } else {
                currentIndex = 0
                alignShufflePlaybackPositionForSelectedTrack(currentIndex)
            }
            loadTrack(at: currentIndex, intent: .playing)
            return
        }

        if let track = currentTrack {
            // A video belongs to the video player, never to the audio pipeline below. Right after
            // `loadTrack` routed it (`loadTracks` and the playlist call `play()` straight behind
            // the load) it is on its way, so routing it again would start it twice (M22).
            // Otherwise, a film that was closed or ran out, it is routed again once.
            if track.playbackRoute == .video {
                if pendingVideoHandOffTrackID != track.id,
                   let index = playlist.firstIndex(where: { $0.id == track.id }) {
                    loadTrack(at: index)
                }
                return
            }

            if track.isStreamingPlaceholder,
               currentIndex >= 0 && currentIndex < playlist.count {
                resolvePlaceholderTrackAndOptionallyPlay(at: currentIndex, autoPlayOnSuccess: true)
                return
            }

            let trackIsStreaming = track.url.scheme == "http"
                || track.url.scheme == "https"
                || track.isStreamingPlaceholder
            let hasStreamingPlayer = streamingPlayer != nil
            let hasLocalAudioFile = audioFile != nil
            let needsPipelineReload = Self.shouldReloadPlaybackPipelineForCurrentTrack(
                trackURL: track.url,
                isStreamingPlayback: isStreamingPlayback,
                hasStreamingPlayer: hasStreamingPlayer,
                hasLocalAudioFile: hasLocalAudioFile,
                isStreamingPlaceholder: track.isStreamingPlaceholder
            )

            if needsPipelineReload {
                // Resolve stale playback pipeline state before resuming.
                // This prevents local/streaming mismatches after cast handoffs.
                let reloadIndex: Int
                if currentIndex >= 0 && currentIndex < playlist.count && playlist[currentIndex].id == track.id {
                    reloadIndex = currentIndex
                } else if let foundIndex = playlist.firstIndex(where: { $0.id == track.id }) {
                    currentIndex = foundIndex
                    reloadIndex = foundIndex
                } else {
                    NSLog("play(): unable to reload current track '%@' - not found in playlist", track.title)
                    return
                }

                NSLog("play(): reloading track due to pipeline mismatch (trackStreaming=%d, isStreamingPlayback=%d, hasStreamingPlayer=%d, hasAudioFile=%d)",
                      trackIsStreaming ? 1 : 0,
                      isStreamingPlayback ? 1 : 0,
                      hasStreamingPlayer ? 1 : 0,
                      hasLocalAudioFile ? 1 : 0)
                loadTrack(at: reloadIndex, intent: .playing)
                return
            }
        }
        
        if isStreamingPlayback {
            // Streaming playback via AudioStreaming (with EQ support), which owns its own
            // AVAudioEngine — deliberately not gated on local graph recovery.
            NSLog("play(): Starting streaming playback via AudioStreaming (state: %@)", String(describing: streamingPlayer?.state ?? .stopped))
            
            // If streaming player is stopped (not paused), we need to reload the URL
            // resume() only works on a paused player, not a stopped one
            if let playerState = streamingPlayer?.state, playerState == .stopped || playerState == .error {
                NSLog("play(): Streaming player is stopped/error - reloading track")
                // Reload the current track to restart playback
                if currentIndex >= 0 && currentIndex < playlist.count {
                    loadTrack(at: currentIndex)
                    // play() will be called again after loadTrack completes and starts playing
                    return
                }
            }
            
            fadeInResume { streamingPlayer?.resume() }
            playbackStartDate = Date()
            suspendedLocalPlaybackClockForSleep = false
            state = .playing
            startTimeUpdates()

            // Report resume to Plex
            if currentTrack != nil {
                PlexPlaybackReporter.shared.trackDidResume(at: currentTime)
            }
            
            // Report resume to Subsonic
            SubsonicPlaybackReporter.shared.trackResumed()
            
            // Report resume to Jellyfin
            JellyfinPlaybackReporter.shared.trackResumed()

            // Report resume to Emby
            EmbyPlaybackReporter.shared.trackResumed()
        } else {
            // Local file playback via AVAudioEngine
            guard rebuildAudioGraphIfDeferredAfterCast() else {
                deferPlaybackIntentUntilAudioGraphReady(.play)
                return
            }

            // Ensure we have a valid audio file loaded before attempting to play
            guard audioFile != nil else {
                NSLog("play(): No audio file loaded - cannot start local playback")
                return
            }
            
            do {
                if !engine.isRunning {
                    try engine.start()
                }
                
                // Reinstall spectrum tap if it was removed during pause
                // The tap is removed on pause to save CPU from FFT processing
                installSpectrumTap(format: nil)

                // #348: A redundant play() press while already playing must not rewind the
                // clock. playerNode.play() is a no-op here, but resetting playbackStartDate
                // below would collapse currentTime back to the stale _currentTime baseline.
                // Fold accumulated elapsed time in first (same idiom as setPlaybackSpeed()).
                // Gate on the active local node still playing so the pipeline-reload path —
                // which stops the node and resets _currentTime to 0 — is treated as a fresh
                // start, not a fold (state can still be .playing there). After a completed
                // Sweet Fades crossfade the active node is crossfadePlayerNode, so check
                // whichever node currently owns playback.
                let activeNode = crossfadePlayerIsActive ? crossfadePlayerNode : playerNode
                if state == .playing, activeNode.isPlaying {
                    _currentTime = currentTime
                    lastReportedTime = _currentTime
                }

                fadeInResume { activeNode.play() }
                playbackStartDate = Date()  // Start tracking time
                suspendedLocalPlaybackClockForSleep = false
                state = .playing
                startTimeUpdates()
                
                // Report resume to Plex (local files won't have plexRatingKey so this is a no-op)
                if currentTrack != nil {
                    PlexPlaybackReporter.shared.trackDidResume(at: currentTime)
                }
                
                // Report resume to Subsonic
                SubsonicPlaybackReporter.shared.trackResumed()

                // Report resume to Jellyfin
                JellyfinPlaybackReporter.shared.trackResumed()

                // Report resume to Emby
                EmbyPlaybackReporter.shared.trackResumed()
            } catch {
                print("Failed to start audio engine: \(error)")
            }
        }
    }
    
    func pause() {
        NSLog("AudioEngine.pause() called - isVideoCastingActive=%d, isCastingActive=%d", isVideoCastingActive ? 1 : 0, isCastingActive ? 1 : 0)
        
        // If video casting is active, forward to video player
        if isVideoCastingActive {
            guard !AudioEngine.isHeadless else { return }
            WindowManager.shared.toggleVideoCastPlayPause()
            return
        }

        // If audio casting is active, forward command to CastManager.
        // Use isAudioCastRoutingActive so the .loaded phase (before first status) is included.
        if isAudioCastRoutingActive {
            if !isCastingActive {
                NSLog("AudioEngine.pause() - routing through .loaded audio cast session")
            }
            NSLog("AudioEngine.pause() - forwarding to CastManager")
            Task {
                do {
                    try await CastManager.shared.pause()
                    NSLog("AudioEngine.pause() - CastManager.pause() completed")
                } catch {
                    NSLog("AudioEngine.pause() - CastManager.pause() failed: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
                }
            }
            return
        }

        pauseLocalOnly(fadeOut: true)
    }
    
    /// Pause local playback only (used internally when casting takes over).
    ///
    /// `fadeOut` (a user pause) fades the output first and pauses the players when the fade ends;
    /// `state` and the clock change at once either way, since callers read them straight after.
    func pauseLocalOnly(fadeOut: Bool = false) {
        // Only the primary player is paused below, so a fade in flight would keep the incoming
        // track playing, and its timer would complete the fade while paused.
        cancelCrossfade()
        audioGraphRecovery.clearPendingIntent()
        if localTrackPreparation.update({ $0.intent = .paused }) {
            state = .paused
            return
        }
        let fadesOut = fadeOut && pauseFadeEnabled && state == .playing
        // Save current position before pausing. A local file plays on through the fade, and its
        // clock is manual, so the tail is added or every faded pause would put it further behind.
        let fadeTail = fadesOut && !isStreamingPlayback ? TransportFade.duration * TimeInterval(outputFades.transport.gain) : 0
        let pausePosition = currentTime + fadeTail
        _currentTime = pausePosition
        lastReportedTime = pausePosition
        playbackStartDate = nil
        suspendedLocalPlaybackClockForSleep = false

        let pausePlayers = { [self] in
            if isStreamingPlayback {
                streamingPlayer?.pause()
            } else {
                let activeNode = crossfadePlayerIsActive ? crossfadePlayerNode : playerNode
                activeNode.pause()
                // Remove spectrum tap when paused to save CPU (FFT is expensive)
                // Tap will be reinstalled when playback resumes
                mixerNode.removeTap(onBus: 0)  // Changed from playerNode - tap is now on mixerNode
            }
        }
        if fadesOut {
            // A resume replaces the ramp, so this never runs; a seek, stop or track change bumps
            // the generation and has already set the players up itself. Either way the gain is
            // left where the ramp put it: a seek stays paused at 0 until the resume ramps it up,
            // and a stop or load resets it. A player pause lands a render cycle or more later (a
            // stream's later still), and restoring the gain here played that tail at full level (#699).
            let generation = playbackGeneration
            outputFades.transport.ramp(to: 0) { [weak self] in
                guard let self, self.state == .paused, self.playbackGeneration == generation else { return }
                pausePlayers()
            }
        } else {
            pausePlayers()
        }
        state = .paused
        stopTimeUpdates()
        
        // Report pause to Plex
        PlexPlaybackReporter.shared.trackDidPause(at: pausePosition)
        
        // Report pause to Subsonic
        SubsonicPlaybackReporter.shared.trackPaused()
        
        // Report pause to Jellyfin
        JellyfinPlaybackReporter.shared.trackPaused()

        // Report pause to Emby
        EmbyPlaybackReporter.shared.trackPaused()
    }

    func stop() {
        stopCount += 1
        // Cancel any in-progress crossfade
        cancelCrossfade()
        
        // If playing radio, notify RadioManager of manual stop (prevents auto-reconnect)
        if RadioManager.shared.isActive {
            RadioManager.shared.stop()
        }
        
        // If casting is active (or in .loaded pre-cast phase), apply the active device's stop policy.
        let castSession = CastManager.shared.activeSession
        NSLog("AudioEngine.stop(): isCastingActive=%d, activeSession=%@, currentCast=%@",
              isCastingActive ? 1 : 0,
              castSession.map { $0.device.name } ?? "nil",
              String(describing: CastManager.shared.currentCast))
        if isCastingActive || castSession != nil {
            Task {
                NSLog("AudioEngine.stop(): calling handleStopForActiveDevice")
                await CastManager.shared.handleStopForActiveDevice()
                NSLog("AudioEngine.stop(): handleStopForActiveDevice completed")
            }
        }
        
        stopLocalOnly()
    }
    
    /// Stop local playback without affecting cast session
    /// Used when loading new tracks while casting - we want to keep the cast session active
    func stopLocalOnly() {
        audioGraphRecovery.clearPendingIntent()
        // Invalidate any in-flight deferred local loads so they cannot restart playback after stop.
        cancelPendingLocalLoad()

        // Capture position before stopping for Plex reporting
        let stopPosition = currentTime

        haltAudioOutput()
        resetStoppedTransportToStart()
        
        // Report stop to Plex (not finished - user manually stopped)
        PlexPlaybackReporter.shared.trackDidStop(at: stopPosition, finished: false)
        
        // Report stop to Subsonic
        SubsonicPlaybackReporter.shared.trackStopped()
        
        // Report stop to Jellyfin
        JellyfinPlaybackReporter.shared.trackStopped()

        // Report stop to Emby
        EmbyPlaybackReporter.shared.trackStopped()

        // Clear spectrum analyzer
        clearSpectrum()
    }

    /// Stops both pipelines' primary players and both crossfade players, so no local audio is left
    /// running whichever pipeline was active; stopping the idle one is a no-op. The generation moves
    /// first: stopping a node fires its track's completion, which would otherwise run as a natural
    /// end and advance the playlist (a video double-clicked over playing audio loaded the next row).
    /// A streaming stop needs no guard: `AudioPlayer.stop()` records `.userAction` before its finish
    /// callback, and `StreamingAudioPlayer` forwards only `.eof` / `.none` as an end of stream.
    private func haltAudioOutput() {
        playbackGeneration += 1
        streamingPlayer?.stop()
        playerNode.stop()
        soundEffectsController.resetTails()
        // The stop discarded any successor scheduled behind the track, so its record goes too.
        clearGaplessSuccessor()
        resetLocalCrossfadeStateForDirectPlayback()
    }

    /// Leaves playback whose players the caller has just stopped at 0:00, stopped, with a local
    /// file queued again from its start, so `play()` has audio to play: `playerNode.stop()`
    /// discards everything scheduled on it. Shared by Stop and Stop Casting.
    func resetStoppedTransportToStart() {
        playbackStartDate = nil
        suspendedLocalPlaybackClockForSleep = false
        _currentTime = 0
        lastReportedTime = 0
        state = .stopped
        stopTimeUpdates()
        delegate?.audioEngineDidUpdateTime(current: 0, duration: duration)
        if !isStreamingPlayback, let file = audioFile {
            scheduleLocalFile(file, generation: playbackGeneration)
        }
    }

    /// Queues `file` on the player node from `position` seconds into the current track to the
    /// end of the file, completing through `handlePlaybackComplete(generation:)`. A cue track
    /// sits at its `cueStartOffset` into the shared file; every local schedule goes through here
    /// so none of them can start a cue track at the file's first track. Returns false, queueing
    /// nothing, when that point is at or past the end of the file.
    @discardableResult
    func scheduleLocalFile(_ file: AVAudioFile, fromTrackPosition position: TimeInterval = 0,
                                   generation: Int) -> Bool {
        let cueStart = currentTrack?.cueStartOffset ?? 0
        let startFrame = AVAudioFramePosition((position + cueStart) * file.processingFormat.sampleRate)
        guard startFrame < file.length else { return false }
        let completion: AVAudioPlayerNodeCompletionHandler = { [weak self] _ in
            DispatchQueue.main.async {
                self?.handlePlaybackComplete(generation: generation)
            }
        }
        // A segment's frame count is 32-bit (about 24 hours at 48 kHz); the whole file has no
        // such limit.
        if startFrame == 0 {
            playerNode.scheduleFile(file, at: nil, completionCallbackType: .dataPlayedBack,
                                    completionHandler: completion)
        } else {
            playerNode.scheduleSegment(file, startingFrame: startFrame,
                                       frameCount: AVAudioFrameCount(clamping: file.length - startFrame), at: nil,
                                       completionCallbackType: .dataPlayedBack, completionHandler: completion)
        }
        return true
    }
    
    /// Stop local playback when casting starts
    /// Fully stops streaming connections (important for Subsonic/Navidrome concurrent stream limits)
    /// but preserves track metadata and position for casting to use
    func stopLocalForCasting() {
        NSLog("AudioEngine: stopLocalForCasting - releasing streaming connection for cast")
        
        // Save current position before stopping
        let currentPosition = currentTime
        _currentTime = currentPosition
        lastReportedTime = currentPosition
        playbackStartDate = nil
        suspendedLocalPlaybackClockForSleep = false

        haltAudioOutput()
        state = .stopped
        stopTimeUpdates()
        
        // Don't report to Plex/Subsonic as "stopped" - casting is taking over playback
        // Don't clear spectrum or reset track metadata - casting needs it
        
        NSLog("AudioEngine: Local playback stopped for casting, position preserved: %.1fs", currentPosition)
    }
    
    func previous() {
        // Cancel any in-progress crossfade
        cancelCrossfade()
        
        guard !playlist.isEmpty else { return }
        
        // When casting local files, block rapid clicks - only accept if not already casting
        if isCastingActive && CastManager.shared.isLocalFileCastInProgress() {
            NSLog("AudioEngine: previous() blocked - local file cast in progress")
            return
        }
        
        // Capture previous index before changing (for rollback on cast failure)
        let previousIndex = currentIndex
        let previousTrack = currentTrack
        let shuffleSnapshot = captureShufflePlaybackState()
        
        if shuffleEnabled {
            guard let previousShuffleIndex = previousShuffleIndexForManualNavigation() else { return }
            currentIndex = previousShuffleIndex
        } else {
            currentIndex = (currentIndex - 1 + playlist.count) % playlist.count
        }
        
        // When casting, cast the new track instead of playing locally.
        // Use isAudioCastRoutingActive so the .loaded phase is included.
        if isAudioCastRoutingActive {
            let track = playlist[currentIndex]
            let isLocalFile = !track.isRadioStream && track.url.isFileURL

            // For local files, defer UI update until cast completes (prevents UI jumping during rapid clicks)
            // For streaming, update immediately since there's no async delay
            if !isLocalFile {
                currentTrack = track
            }

            Task {
                do {
                    try await CastManager.shared.castNewTrack(track)
                    // For local files, update UI after successful cast
                    if isLocalFile {
                        await MainActor.run {
                            self.currentTrack = track
                        }
                    }
                } catch {
                    NSLog("AudioEngine: previous() cast failed: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
                    await MainActor.run {
                        self.currentIndex = previousIndex
                        self.currentTrack = previousTrack
                        self.restoreShufflePlaybackState(shuffleSnapshot)
                    }
                }
            }
            return
        }
        
        loadTrack(at: currentIndex, intent: localPlaybackIntent)
    }
    
    func next() {
        // Cancel any in-progress crossfade
        cancelCrossfade()
        
        guard !playlist.isEmpty else { return }
        
        // When casting local files, block rapid clicks - only accept if not already casting
        if isCastingActive && CastManager.shared.isLocalFileCastInProgress() {
            NSLog("AudioEngine: next() blocked - local file cast in progress")
            return
        }
        
        // Capture previous index before changing (for rollback on cast failure)
        let previousIndex = currentIndex
        let previousTrack = currentTrack
        let shuffleSnapshot = captureShufflePlaybackState()
        
        if shuffleEnabled {
            guard let nextShuffleIndex = nextShuffleIndexForManualNavigation() else { return }
            currentIndex = nextShuffleIndex
        } else {
            currentIndex = (currentIndex + 1) % playlist.count
        }
        
        // When casting, cast the new track instead of playing locally.
        // Use isAudioCastRoutingActive so the .loaded phase is included.
        if isAudioCastRoutingActive {
            let track = playlist[currentIndex]
            let isLocalFile = !track.isRadioStream && track.url.isFileURL

            // For local files, defer UI update until cast completes (prevents UI jumping during rapid clicks)
            // For streaming, update immediately since there's no async delay
            if !isLocalFile {
                currentTrack = track
            }

            Task {
                do {
                    try await CastManager.shared.castNewTrack(track)
                    // For local files, update UI after successful cast
                    if isLocalFile {
                        await MainActor.run {
                            self.currentTrack = track
                        }
                    }
                } catch {
                    NSLog("AudioEngine: next() cast failed: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
                    await MainActor.run {
                        self.currentIndex = previousIndex
                        self.currentTrack = previousTrack
                        self.restoreShufflePlaybackState(shuffleSnapshot)
                    }
                }
            }
            return
        }
        
        loadTrack(at: currentIndex, intent: localPlaybackIntent)
    }
    
    /// Seek relative to current position
    /// Uses the last reported time from the delegate (most accurate for UI sync)
    func seekBy(seconds: TimeInterval) {
        let newTime = max(0, min(duration, lastReportedTime + seconds))
        seek(to: newTime)
    }
    
    
    /// Skip multiple tracks forward or backward
    func skipTracks(count: Int) {
        // Cancel any in-progress crossfade
        cancelCrossfade()
        
        guard !playlist.isEmpty else { return }
        
        // When casting local files, block rapid clicks - only accept if not already casting
        if isCastingActive && CastManager.shared.isLocalFileCastInProgress() {
            NSLog("AudioEngine: skipTracks() blocked - local file cast in progress")
            return
        }
        
        if shuffleEnabled {
            // In shuffle mode, skip one at a time (next/previous handle casting)
            for _ in 0..<abs(count) {
                if count > 0 { next() } else { previous() }
            }
            return
        }
        
        // Capture previous index before changing (for rollback on cast failure)
        let previousIndex = currentIndex
        
        // Calculate new index with wraparound
        var newIndex = currentIndex + count
        while newIndex < 0 { newIndex += playlist.count }
        newIndex = newIndex % playlist.count
        
        currentIndex = newIndex
        
        // When casting, cast the new track instead of playing locally.
        // Use isAudioCastRoutingActive so the .loaded phase is included.
        if isAudioCastRoutingActive {
            let track = playlist[currentIndex]
            let isLocalFile = !track.isRadioStream && track.url.isFileURL

            // For local files, defer UI update until cast completes (prevents UI jumping during rapid clicks)
            // For streaming, update immediately since there's no async delay
            if !isLocalFile {
                currentTrack = track
            }
            
            Task {
                do {
                    try await CastManager.shared.castNewTrack(track)
                    // For local files, update UI after successful cast
                    if isLocalFile {
                        await MainActor.run {
                            self.currentTrack = track
                        }
                    }
                } catch {
                    NSLog("AudioEngine: skipTracks() cast failed: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
                    // Restore index on failure to keep playlist navigation consistent
                    if isLocalFile {
                        await MainActor.run {
                            self.currentIndex = previousIndex
                        }
                    }
                }
            }
            return
        }
        
        loadTrack(at: currentIndex, intent: localPlaybackIntent)
    }
    
    
    
    func seek(to time: TimeInterval) {
        // Cancel any in-progress crossfade
        cancelCrossfade()
        clearCrossfadeDeclineLatch()

        // If casting is active, forward command to CastManager
        if isCastingActive {
            // CastManager will update activeSession position and playbackStartDate
            _currentTime = time
            lastReportedTime = time

            Task {
                try? await CastManager.shared.seek(to: time)
            }
            return
        }
        
        // Get duration for clamping
        let currentDuration = duration
        
        // Guard against seeking when duration is unknown
        guard currentDuration > 0 else {
            NSLog("AudioEngine: Cannot seek - duration is 0 or unknown")
            return
        }
        
        // Clamp time to valid range
        // Use 1.0s buffer for streaming (seeking too close to EOF can crash the player)
        // Use 0.5s buffer for local files
        let eofBuffer: TimeInterval = isStreamingPlayback ? 1.0 : 0.5

        // Seeking into the final EOF region of a fully-buffered stream drives the
        // AudioStreaming player into an error state (which stops playback). When a
        // forward seek reaches the end of a streaming track, let the track finish
        // playing instead of issuing a doomed seek — it will advance naturally.
        if isStreamingPlayback && time >= currentDuration - eofBuffer && time > currentTime {
            NSLog("AudioEngine: Ignoring forward streaming seek into EOF region (%.2f/%.2f) - letting track finish", time, currentDuration)
            return
        }

        let seekTime = max(0, min(time, currentDuration - eofBuffer))
        refreshEndFade(at: seekTime)
        
        if isStreamingPlayback {
            // Streaming playback - seek via AudioStreaming with debouncing
            // Cancel any pending seek and reset work items to prevent stale closures
            streamingSeekWorkItem?.cancel()
            streamingSeekResetWorkItem?.cancel()
            
            // Update UI immediately for responsiveness
            lastReportedTime = seekTime
            delegate?.audioEngineDidUpdateTime(current: seekTime, duration: currentDuration)

            // If already seeking, just update the target and return
            // The debounced work item will use the latest value
            if isSeekingStreaming {
                NSLog("AudioEngine: Seek debounced - already seeking, will seek to %.2f", seekTime)
                // Schedule the actual seek after a short delay
                let workItem = DispatchWorkItem { [weak self] in
                    guard let self = self else { return }
                    self.isSeekingStreaming = true
                    NSLog("AudioEngine: Executing debounced seek to %.2f", seekTime)
                    self.streamingPlayer?.seek(to: seekTime)
                    // Schedule reset with a cancellable work item
                    self.scheduleSeekingReset()
                }
                streamingSeekWorkItem = workItem
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: workItem)
                return
            }
            
            // First seek - execute immediately
            isSeekingStreaming = true
            NSLog("AudioEngine: Seeking streaming to %.2f", seekTime)
            streamingPlayer?.seek(to: seekTime)
            
            // Reset seeking flag after a delay to allow player to stabilize
            scheduleSeekingReset()
        } else {
            // Local file playback - seek via AVAudioEngine
            guard let file = audioFile else { return }

            let wasPlaying = state == .playing

            makePlayerNodePrimary()

            _currentTime = seekTime
            lastReportedTime = seekTime  // Keep in sync
            playbackStartDate = nil  // Will be set when play resumes
            suspendedLocalPlaybackClockForSleep = false

            // Increment generation to invalidate old completion handlers
            playbackGeneration += 1

            // Stop current playback. That unschedules any gapless successor, so its record goes and
            // the one after the current track is queued again below.
            playerNode.stop()
            clearGaplessSuccessor()

            // Schedule from the new position with a new completion handler
            guard scheduleLocalFile(file, fromTrackPosition: seekTime, generation: playbackGeneration) else { return }
            scheduleNextTrackForGapless()

            // Resume if was playing
            if wasPlaying {
                playbackStartDate = Date()  // Start tracking from seek position
                suspendedLocalPlaybackClockForSleep = false
                playerNode.play()
                startTimeUpdates()  // Ensure timer is running for UI updates
            } else {
                // Notify delegate of new position so UI updates while paused
                // (e.g. after seek-on-restore: playTrack→pause→seek, timer is stopped so no periodic update fires)
                delegate?.audioEngineDidUpdateTime(current: seekTime, duration: currentDuration)
            }
        }
    }
    
    /// Schedule a cancellable reset of the isSeekingStreaming flag
    /// This ensures old reset closures don't fire when new seeks come in
    private func scheduleSeekingReset() {
        // Cancel any existing reset work item
        streamingSeekResetWorkItem?.cancel()
        
        // Create a new cancellable reset work item
        let resetItem = DispatchWorkItem { [weak self] in
            self?.isSeekingStreaming = false
        }
        streamingSeekResetWorkItem = resetItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: resetItem)
    }
}
