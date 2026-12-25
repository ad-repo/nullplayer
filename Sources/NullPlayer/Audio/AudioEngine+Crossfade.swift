import AVFoundation
import NullPlayerCore
import Foundation

extension AudioEngine {
    // MARK: - Sweet Fades (Crossfade)
    
    /// Start crossfade to the next track
    func startCrossfade() {
        guard !isCrossfading else { return }
        guard !isCastingActive else { return }
        if let declined = crossfadeDeclinedForBoundary,
           declined.index == currentIndex,
           declined.count == playlist.count {
            return
        }
        
        // Don't crossfade in repeat-one mode (unusual UX)
        if repeatEnabled && !shuffleEnabled {
            markCrossfadeDeclinedForCurrentBoundary()
            NSLog("Sweet Fades: Skipping crossfade - repeat single mode")
            return
        }
        
        let nextIndex = calculateNextTrackIndex()
        guard nextIndex >= 0 && nextIndex < playlist.count else {
            markCrossfadeDeclinedForCurrentBoundary()
            NSLog("Sweet Fades: No next track available")
            return
        }
        
        let nextTrack = playlist[nextIndex]
        guard Self.canHandOff(to: nextTrack, fromStreaming: isStreamingPlayback) else {
            markCrossfadeDeclinedForCurrentBoundary()
            NSLog("Sweet Fades: Skipping crossfade - '%@' (%@) can't follow on this pipeline", nextTrack.title, nextTrack.playbackRoute.rawValue)
            return
        }
        
        // Check track duration is sufficient (must be at least 2x fade duration)
        if let nextDuration = nextTrack.duration, nextDuration < sweetFadeDuration * 2 {
            markCrossfadeDeclinedForCurrentBoundary()
            NSLog("Sweet Fades: Skipping crossfade - next track too short (%.1fs < %.1fs)", nextDuration, sweetFadeDuration * 2)
            return
        }
        
        clearCrossfadeDeclineLatch()
        isCrossfading = true
        crossfadeTargetID = nextTrack.id
        NSLog("Sweet Fades: Starting crossfade to '%@'", nextTrack.title)
        
        if isStreamingPlayback {
            startStreamingCrossfade(to: nextTrack, nextIndex: nextIndex)
        } else {
            startLocalCrossfade(to: nextTrack, nextIndex: nextIndex)
        }
    }
    
    func prepareNextLocalCrossfade() {
        guard !isCrossfading else { return }
        // The casting check reads WindowManager.shared, whose init constructs this engine and runs
        // the options didSets; a loaded track first proves init is over, so it is checked first.
        guard crossfadesTracks, let current = currentTrack, audioFile != nil, !isStreamingPlayback,
              !isAnyCastingActive, !(repeatEnabled && !shuffleEnabled) else {
            localCrossfadePreparation.reset()
            return
        }
        let nextIndex = calculateNextTrackIndex()
        guard playlist.indices.contains(nextIndex), Self.canHandOff(to: playlist[nextIndex], fromStreaming: false) else {
            localCrossfadePreparation.reset()
            return
        }
        localCrossfadePreparation.prepare(current: current.id, next: playlist[nextIndex])
    }

    private func startLocalCrossfade(to nextTrack: Track, nextIndex: Int) {
        guard let currentID = currentTrack?.id else { return }
        crossfadeIncomingStartDate = nil
        localCrossfadePreparation.openForFade(current: currentID, next: nextTrack) { [weak self] result in
            guard let self, self.isCrossfading else { return }
            guard self.currentTrack?.id == currentID, self.playlist.indices.contains(nextIndex),
                  self.playlist[nextIndex].id == nextTrack.id else {
                self.cancelCrossfade()
                return
            }
            do {
                guard let nextFile = try result.get() else {
                    self.isCrossfading = false
                    self.crossfadeTargetID = nil
                    self.markCrossfadeDeclinedForCurrentBoundary()
                    NSLog("Sweet Fades: Opus preparation not ready; keeping outgoing audio through EOF")
                    return
                }
                self.beginLocalCrossfade(nextFile: nextFile, nextIndex: nextIndex)
            } catch {
                self.isCrossfading = false
                self.crossfadeTargetID = nil
                self.crossfadeIncomingStartDate = nil
                NSLog("Sweet Fades: Cannot open next track: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
            }
        }
    }

    private func beginLocalCrossfade(nextFile: AVAudioFile, nextIndex: Int) {
        // Invalidate the outgoing player's completion handler from loadLocalTrack()
        // so it doesn't call trackDidFinish() when the outgoing track's audio finishes
        self.playbackGeneration += 1
        let currentGeneration = self.playbackGeneration

        // Determine which player is currently active and which will be the crossfade target
        let outgoingPlayer = self.crossfadePlayerIsActive ? self.crossfadePlayerNode : self.playerNode
        let incomingPlayer = self.crossfadePlayerIsActive ? self.playerNode : self.crossfadePlayerNode

        // Schedule on incoming player with proper completion handler
        // Uses .dataPlayedBack so trackDidFinish fires when this track ends after crossfade
        incomingPlayer.stop()
        incomingPlayer.volume = 0
        incomingPlayer.scheduleFile(nextFile, at: nil, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            DispatchQueue.main.async {
                self?.handlePlaybackComplete(generation: currentGeneration)
            }
        }

        // Start the incoming player
        incomingPlayer.play()
        self.crossfadeIncomingStartDate = Date()

        // `audioFile` stays the outgoing track's until `completeCrossfade`, so a cancel
        // (seek, pause-resume) keeps playing the file the clock and `currentTrack` describe.
        self.crossfadeAudioFile = nextFile

        // Start volume ramp
        self.startCrossfadeVolumeRamp(
            outgoingVolume: { v in outgoingPlayer.volume = v },
            incomingVolume: { v in incomingPlayer.volume = v },
            completion: { [weak self] in
                guard let self else { return }
                // The target's row as it is now: a drag mid-fade moves it.
                guard let row = self.playlistRow(of: self.crossfadeTargetID, preferring: self.calculateNextTrackIndex()) else {
                    self.abandonCrossfadeTarget()
                    return
                }
                self.completeCrossfade(nextFile: nextFile, nextIndex: row)
            }
        )
    }

    private func startStreamingCrossfade(to nextTrack: Track, nextIndex: Int) {
        // Invalidate any stale completion handlers (defense-in-depth for streaming path)
        playbackGeneration += 1
        
        // Rebuild the secondary streaming player for each crossfade.
        // Reusing a previously stopped AudioStreaming graph can leave AVAudioUnitEQ
        // parameter objects pointing at invalid state, which crashes during EQ sync.
        crossfadeStreamingPlayer?.delegate = nil
        crossfadeStreamingPlayer?.stop()
        crossfadeStreamingPlayer = StreamingAudioPlayer(
            eqConfiguration: activeEQConfiguration,
            profileNode: eqProfileController.makeStreamingNode(),
            pitchNode: tuningController.makeStreamingPitchNode(),
            soundEffectNodes: soundEffectsController.makeStreamingNodes(),
            wowNode: wmpWOWController.makeStreamingNode()
        )
        crossfadeStreamingPlayer?.rate = tuningController.rate
        crossfadeStreamingPlayer?.balance = balance
        routeStreamingPlayers()
        // Mirror the active analyzer-demand flags so the incoming track drives the meters (Cava's
        // full-rate stereo tap, plus the decimated stereo tap) during the crossfade, not just after.
        crossfadeStreamingPlayer?.stereoNeeded = stereoNeeded
        crossfadeStreamingPlayer?.fullStereoNeeded = fullStereoNeeded
        // Note: We don't set delegate - we handle state internally during crossfade
        
        // Sync EQ settings to crossfade player
        syncEQToStreamingPlayer(crossfadeStreamingPlayer)
        
        // Start next track at volume 0
        crossfadeStreamingPlayer?.volume = 0
        crossfadeStreamingPlayer?.play(url: nextTrack.url)

        // Start volume ramp - multiply crossfade values by master volume
        // (unlike local playback where mainMixerNode handles master volume,
        // streaming players need volume incorporated into the crossfade)
        let masterVolume = volume
        startCrossfadeVolumeRamp(
            outgoingVolume: { [weak self] v in
                guard let self, self.isCrossfading else { return }
                self.streamingPlayer?.volume = masterVolume * v
            },
            incomingVolume: { [weak self] v in
                guard let self, self.isCrossfading else { return }
                self.crossfadeStreamingPlayer?.volume = masterVolume * v
            },
            completion: { [weak self] in
                guard let self else { return }
                guard let row = self.playlistRow(of: self.crossfadeTargetID, preferring: self.calculateNextTrackIndex()) else {
                    self.abandonCrossfadeTarget()
                    return
                }
                self.completeStreamingCrossfade(nextIndex: row)
            }
        )
    }

    /// The incoming track left the queue mid-fade: drop the fade and end the outgoing track as if no
    /// fade had run, so the queue advances from its row. `trackDidFinish` is safe here because
    /// `cancelCrossfade` has cleared `isCrossfading`, and the ramp completes from a main-run-loop timer.
    private func abandonCrossfadeTarget() {
        NSLog("Sweet Fades: incoming track left the queue mid-fade; advancing from the outgoing one")
        cancelCrossfade()
        trackDidFinish()
    }
    
    /// Perform volume ramping during crossfade
    private func startCrossfadeVolumeRamp(
        outgoingVolume: @escaping (Float) -> Void,
        incomingVolume: @escaping (Float) -> Void,
        completion: @escaping () -> Void
    ) {
        let startTime = Date()
        let fadeDuration = sweetFadeDuration
        let interval: TimeInterval = 0.05  // 50ms updates for smooth fading
        // Note: Crossfade ramps between 0 and 1.0 (unity) for relative mixing
        // Actual output volume is controlled by mainMixerNode.outputVolume
        
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] timer in
            guard let self = self else {
                timer.invalidate()
                return
            }
            
            let elapsed = Date().timeIntervalSince(startTime)
            let progress = min(1.0, elapsed / fadeDuration)

            // Normalized equal-power crossfade to prevent volume peaks
            // Standard equal-power: cos(angle) + sin(angle) peaks at 1.414 at midpoint
            // We normalize so the sum is always 1.0, preventing clipping while
            // maintaining the smooth perceptual balance of equal-power curves
            let angle = progress * .pi / 2
            let rawOut = Float(cos(angle))
            let rawIn = Float(sin(angle))
            let sum = rawOut + rawIn  // Ranges from 1.0 to ~1.414 back to 1.0
            let outVol = rawOut / sum  // Normalized: sum always = 1.0
            let inVol = rawIn / sum

            outgoingVolume(outVol)
            incomingVolume(inVol)

            if progress >= 1.0 {
                timer.invalidate()
                self.crossfadeTimer = nil
                completion()
            }
        }
        
        // Use .common mode so timer fires during menu tracking
        RunLoop.main.add(timer, forMode: .common)
        crossfadeTimer = timer
    }
    
    /// Complete local file crossfade
    private func completeCrossfade(nextFile: AVAudioFile, nextIndex: Int) {
        // Stop outgoing player
        let outgoingPlayer = crossfadePlayerIsActive ? crossfadePlayerNode : playerNode
        outgoingPlayer.stop()
        outgoingPlayer.volume = 0
        
        // Swap which player is active
        crossfadePlayerIsActive.toggle()
        
        // Ensure the now-active player is at unity volume
        // (mainMixerNode.outputVolume controls actual output level)
        let activePlayer = crossfadePlayerIsActive ? crossfadePlayerNode : playerNode
        activePlayer.volume = 1.0
        
        // Record outgoing track to radio history (track finished via crossfade)
        if let outgoingTrack = currentTrack {
            switch outgoingTrack.playHistorySource {
            case .plex:      PlexRadioHistory.shared.recordTrackPlayed(outgoingTrack)
            case .subsonic:  SubsonicRadioHistory.shared.recordTrackPlayed(outgoingTrack)
            case .jellyfin:  JellyfinRadioHistory.shared.recordTrackPlayed(outgoingTrack)
            case .emby:      EmbyRadioHistory.shared.recordTrackPlayed(outgoingTrack)
            case .local, .radio, .youtube:
                LocalRadioHistory.shared.recordTrackPlayed(outgoingTrack)
            }
        }

        // Record play event to analytics (track finished via crossfade)
        if let outgoingTrack = currentTrack {
            let trackId = outgoingTrack.playHistoryTrackIdentifier
            let eventId = MediaLibraryStore.shared.insertPlayEvent(
                trackId: trackId,
                trackURL: outgoingTrack.url.isFileURL ? outgoingTrack.url.absoluteString : nil,
                title: outgoingTrack.title,
                artist: outgoingTrack.artist,
                album: outgoingTrack.album,
                genre: outgoingTrack.genre,
                playedAt: Date(),
                durationListened: outgoingTrack.duration ?? 0,
                source: outgoingTrack.playHistorySource.rawValue,
                skipped: false,
                outputDevice: CastManager.currentPlaybackDeviceName)
            if let eventId, outgoingTrack.genre == nil || outgoingTrack.genre?.isEmpty == true {
                Task.detached(priority: .utility) { [track = outgoingTrack] in
                    await GenreDiscoveryService.shared.enrichPlayEvent(
                        id: eventId, title: track.title, artist: track.artist, album: track.album)
                }
            }
        }

        // Notify natural track completion before advancing (allows endOfTrack sleep timer to fire)
        if let outgoing = currentTrack {
            NotificationCenter.default.post(
                name: .audioTrackDidFinishNaturally,
                object: self,
                userInfo: ["track": outgoing]
            )
        }

        // Update state
        audioFile = nextFile
        currentIndex = nextIndex
        commitShufflePlaybackAdvance(to: nextIndex)
        currentTrack = playlist[nextIndex]
        _currentTime = 0
        lastReportedTime = 0
        playbackStartDate = crossfadeIncomingStartDate ?? Date()
        suspendedLocalPlaybackClockForSleep = false

        // Reset crossfade state
        isCrossfading = false
        crossfadeTargetID = nil
        crossfadeIncomingStartDate = nil
        clearCrossfadeDeclineLatch()

        // Notify delegate
        delegate?.audioEngineDidChangeTrack(currentTrack)
        
        // The outgoing song ends here whatever the incoming source, so close its Jellyfin play
        JellyfinPlaybackReporter.shared.trackStopped()

        // Report to Plex/Subsonic
        if let track = currentTrack {
            PlexPlaybackReporter.shared.trackDidStart(track, at: 0)
            
            if let subsonicId = track.subsonicId,
               let serverId = track.subsonicServerId,
               let trackDuration = track.duration {
                SubsonicPlaybackReporter.shared.trackStarted(trackId: subsonicId, serverId: serverId, duration: trackDuration)
            }
            
            // Report track start to Jellyfin
            if let jellyfinId = track.jellyfinId,
               let serverId = track.jellyfinServerId,
               let trackDuration = track.duration {
                JellyfinPlaybackReporter.shared.trackStarted(trackId: jellyfinId, serverId: serverId, duration: trackDuration)
            }

            // Report track start to Emby
            if let embyId = track.embyId,
               let serverId = track.embyServerId,
               let trackDuration = track.duration {
                EmbyPlaybackReporter.shared.trackStarted(trackId: embyId, serverId: serverId, duration: trackDuration)
            }
        }

        // Apply normalization for new track
        if volumeNormalizationEnabled {
            analyzeAndApplyNormalization(file: nextFile)
        }
        
        // Schedule next track for gapless (if enabled and Sweet Fades won't take over)
        if gaplessPlaybackEnabled && !sweetFadeEnabled {
            scheduleNextTrackForGapless()
        }
        
        prepareNextLocalCrossfade()
        NSLog("Sweet Fades: Crossfade complete, now playing: %@", currentTrack?.title ?? "Unknown")
    }
    
    /// Complete streaming crossfade
    private func completeStreamingCrossfade(nextIndex: Int) {
        // Nil delegate BEFORE stopping: the player reports .stopped on a later main-queue turn
        // and reads its delegate then, so the outgoing player's report goes nowhere
        streamingPlayer?.delegate = nil
        streamingPlayer?.stop()
        
        // Swap players - crossfade player becomes primary
        let oldPrimary = streamingPlayer
        streamingPlayer = crossfadeStreamingPlayer
        crossfadeStreamingPlayer = oldPrimary
        
        // Set delegate on new primary player
        streamingPlayer?.delegate = self
        streamingPlayer?.spectrumNeeded = spectrumNeeded
        streamingPlayer?.waveformNeeded = waveformNeeded
        streamingPlayer?.stereoNeeded = stereoNeeded
        streamingPlayer?.fullStereoNeeded = fullStereoNeeded
        streamingPlayer?.magnitudesNeeded = magnitudesNeeded
        streamingPlayer?.beatsNeeded = beatsNeeded
        // crossfadeStreamingPlayer (old primary) already has nil delegate from above
        
        // Restore primary player to master volume (crossfade ended at masterVolume * 1.0)
        streamingPlayer?.volume = volume
        
        // Record outgoing track to radio history (track finished via streaming crossfade)
        if let outgoingTrack = currentTrack {
            switch outgoingTrack.playHistorySource {
            case .plex:      PlexRadioHistory.shared.recordTrackPlayed(outgoingTrack)
            case .subsonic:  SubsonicRadioHistory.shared.recordTrackPlayed(outgoingTrack)
            case .jellyfin:  JellyfinRadioHistory.shared.recordTrackPlayed(outgoingTrack)
            case .emby:      EmbyRadioHistory.shared.recordTrackPlayed(outgoingTrack)
            case .local, .radio, .youtube:
                LocalRadioHistory.shared.recordTrackPlayed(outgoingTrack)
            }
        }

        // Record play event to analytics (track finished via streaming crossfade)
        if let outgoingTrack = currentTrack {
            let trackId = outgoingTrack.playHistoryTrackIdentifier
            let eventId = MediaLibraryStore.shared.insertPlayEvent(
                trackId: trackId,
                trackURL: outgoingTrack.url.isFileURL ? outgoingTrack.url.absoluteString : nil,
                title: outgoingTrack.title,
                artist: outgoingTrack.artist,
                album: outgoingTrack.album,
                genre: outgoingTrack.genre,
                playedAt: Date(),
                durationListened: outgoingTrack.duration ?? 0,
                source: outgoingTrack.playHistorySource.rawValue,
                skipped: false,
                outputDevice: CastManager.currentPlaybackDeviceName)
            if let eventId, outgoingTrack.genre == nil || outgoingTrack.genre?.isEmpty == true {
                Task.detached(priority: .utility) { [track = outgoingTrack] in
                    await GenreDiscoveryService.shared.enrichPlayEvent(
                        id: eventId, title: track.title, artist: track.artist, album: track.album)
                }
            }
        }

        // Notify natural track completion before advancing (allows endOfTrack sleep timer to fire)
        if let outgoing = currentTrack {
            NotificationCenter.default.post(
                name: .audioTrackDidFinishNaturally,
                object: self,
                userInfo: ["track": outgoing]
            )
        }

        // Update state
        currentIndex = nextIndex
        commitShufflePlaybackAdvance(to: nextIndex)
        currentTrack = playlist[nextIndex]
        _currentTime = 0
        lastReportedTime = 0
        playbackStartDate = Date()
        suspendedLocalPlaybackClockForSleep = false

        // Reset crossfade state
        isCrossfading = false
        crossfadeTargetID = nil
        clearCrossfadeDeclineLatch()

        // Notify delegate
        delegate?.audioEngineDidChangeTrack(currentTrack)

        // The outgoing song ends here whatever the incoming source, so close its Jellyfin play
        JellyfinPlaybackReporter.shared.trackStopped()

        // Report to Plex/Subsonic
        if let track = currentTrack {
            PlexPlaybackReporter.shared.trackDidStart(track, at: 0)

            if let subsonicId = track.subsonicId,
               let serverId = track.subsonicServerId,
               let trackDuration = track.duration {
                SubsonicPlaybackReporter.shared.trackStarted(trackId: subsonicId, serverId: serverId, duration: trackDuration)
            }

            // Report track start to Jellyfin
            if let jellyfinId = track.jellyfinId,
               let serverId = track.jellyfinServerId,
               let trackDuration = track.duration {
                JellyfinPlaybackReporter.shared.trackStarted(trackId: jellyfinId, serverId: serverId, duration: trackDuration)
            }

            // Report track start to Emby
            if let embyId = track.embyId,
               let serverId = track.embyServerId,
               let trackDuration = track.duration {
                EmbyPlaybackReporter.shared.trackStarted(trackId: embyId, serverId: serverId, duration: trackDuration)
            }
        }

        NSLog("Sweet Fades: Streaming crossfade complete, now playing: %@", currentTrack?.title ?? "Unknown")
    }
    
    /// Cancel an in-progress crossfade (called on seek, skip, stop)
    func cancelCrossfade() {
        guard isCrossfading else { return }
        
        crossfadeTimer?.invalidate()
        crossfadeTimer = nil
        
        // Invalidate any completion handlers from the crossfade immediately
        // (defense-in-depth: callers also increment generation, but this closes any gap)
        playbackGeneration += 1
        
        // Stop incoming track/player
        if isStreamingPlayback {
            crossfadeStreamingPlayer?.stop()
            crossfadeStreamingPlayer?.volume = 0
            // Restore primary player volume
            streamingPlayer?.volume = volume
        } else {
            // Stop the incoming player
            let incomingPlayer = crossfadePlayerIsActive ? playerNode : crossfadePlayerNode
            incomingPlayer.stop()
            incomingPlayer.volume = 0
            
            // Restore outgoing player volume to unity (mainMixerNode controls actual volume)
            let outgoingPlayer = crossfadePlayerIsActive ? crossfadePlayerNode : playerNode
            outgoingPlayer.volume = 1.0
        }
        
        isCrossfading = false
        localCrossfadePreparation.reset()  // cancel any in-flight local preparation
        crossfadeTargetID = nil
        crossfadeIncomingStartDate = nil
        crossfadeAudioFile = nil
        clearCrossfadeDeclineLatch()
        // `crossfadePlayerIsActive` is left alone: the outgoing player keeps playing and stays
        // primary. After an odd number of completed fades that is `crossfadePlayerNode`, and
        // resetting the flag here made a following seek reschedule the silenced `playerNode`.
        NSLog("Sweet Fades: Crossfade cancelled")
    }

    /// Hand local playback back to `playerNode`, which seek and the cue-neighbour reload always
    /// schedule on. After an odd number of completed fades `crossfadePlayerNode` is primary and
    /// `playerNode` was left at volume 0 by `completeCrossfade`, so the volume is restored here too.
    func makePlayerNodePrimary() {
        guard crossfadePlayerIsActive else { return }
        crossfadePlayerNode.stop()
        crossfadePlayerNode.volume = 0
        crossfadePlayerIsActive = false
        playerNode.volume = 1.0
    }

    /// Reset all crossfade internals and restore direct local playback defaults.
    /// This is used when loading/stopping tracks to prevent stale crossfade state
    /// from leaving local playback silent after rapid source switches.
    func resetLocalCrossfadeStateForDirectPlayback() {
        crossfadeTimer?.invalidate()
        crossfadeTimer = nil
        isCrossfading = false
        localCrossfadePreparation.reset()  // cancel any in-flight local preparation
        crossfadeTargetID = nil
        crossfadeIncomingStartDate = nil
        clearCrossfadeDeclineLatch()

        crossfadeStreamingPlayer?.stop()
        crossfadeStreamingPlayer?.volume = 0
        crossfadePlayerNode.stop()
        crossfadePlayerNode.volume = 0
        crossfadeAudioFile = nil
        crossfadePlayerIsActive = false

        // Local playback is scheduled on playerNode; keep it at unity gain.
        playerNode.volume = 1.0
        // A faded pause holds the output at 0 until a resume; a stream started directly by a load
        // (the same track reloaded after it dropped while paused) never ramps it back (#699).
        outputFades.transport.set(1)
    }
}
