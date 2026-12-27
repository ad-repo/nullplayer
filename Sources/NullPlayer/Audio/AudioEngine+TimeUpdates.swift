import NullPlayerCore
import Foundation

extension AudioEngine {
    // MARK: - Time Updates

    var currentTime: TimeInterval {
        // When casting, interpolate from start position
        if isCastingActive {
            guard let session = CastManager.shared.activeSession else {
                return 0
            }
            // If cast playback is active (startDate is set), interpolate
            if let startDate = session.playbackStartDate {
                let elapsed = Date().timeIntervalSince(startDate)
                let interpolated = session.position + elapsed
                let trackDuration = currentTrack?.duration ?? 0
                // Don't exceed duration
                return trackDuration > 0 ? min(interpolated, trackDuration) : interpolated
            }
            // Cast is paused - return the last saved position
            return session.position
        }
        
        if isStreamingPlayback {
            // Get time from streaming player
            return streamingPlayer?.currentTime ?? 0
        } else {
            // Use manual time tracking based on when playback started
            guard state == .playing, let startDate = playbackStartDate else {
                return _currentTime
            }
            
            let elapsed = Date().timeIntervalSince(startDate)
            return _currentTime + elapsed * TimeInterval(playbackSpeed)
        }
    }
    
    var duration: TimeInterval {
        // When casting, use track metadata
        if isCastingActive {
            return currentTrack?.duration ?? 0
        }

        if isStreamingPlayback {
            // Get duration from streaming player, fall back to track metadata
            let streamDuration = streamingPlayer?.duration ?? 0
            return streamDuration > 0 ? streamDuration : (currentTrack?.duration ?? 0)
        } else {
            // For cue tracks, return the duration between start and end offsets
            if let cueStart = currentTrack?.cueStartOffset {
                if let cueEnd = currentTrack?.cueEndOffset {
                    return cueEnd - cueStart
                } else {
                    // Last cue track: play to EOF
                    guard let file = audioFile else { return 0 }
                    let fileDuration = Double(file.length) / file.processingFormat.sampleRate
                    return fileDuration - cueStart
                }
            }

            guard let file = audioFile else { return 0 }
            return Double(file.length) / file.processingFormat.sampleRate
        }
    }
    
    /// Start cast playback time tracking (called when cast playback begins)
    /// Note: Prefer initializeCastPlayback() for new casts to avoid flash on slow networks
    /// Scan forward from currentIndex for the first Sonos-compatible track.
    /// Updates currentIndex and returns the track, or nil if none found.
    func advanceToFirstSonosCompatibleTrack() -> Track? {
        var idx = currentIndex + 1
        while idx < playlist.count {
            let candidate = playlist[idx]
            if CastManager.isSonosCompatible(candidate, allowUnknownSampleRate: true) {
                currentIndex = idx
                currentTrack = candidate
                return candidate
            }
            NSLog("AudioEngine: Skipping '%@' (%@) — not supported by Sonos",
                  candidate.title, candidate.url.pathExtension)
            idx += 1
        }
        return nil
    }

    func startCastPlayback(from position: TimeInterval = 0) {
        NSLog("AudioEngine: startCastPlayback from=%.1f track='%@'", position, currentTrack?.title ?? "nil")
        // CastManager has already updated activeSession with position and playbackStartDate
        _currentTime = position
        lastReportedTime = position
        suspendedLocalPlaybackClockForSleep = false

        // Update playback state and start UI updates
        state = .playing
        startTimeUpdates()

        // Report cast playback start to Plex (for dashboard "Now Playing" and the play count)
        // A Plex player reports its own plays, and a second report would count each one twice. This
        // only ends the report of what was playing here before the cast.
        if CastManager.shared.activeSession?.device.type == .plexPlayer {
            PlexPlaybackReporter.shared.trackDidStop(at: position, finished: false)
        } else if let track = currentTrack {
            PlexPlaybackReporter.shared.trackDidStart(track, at: position)
        }

        // Notify delegate of track change
        delegate?.audioEngineDidChangeTrack(currentTrack)
        delegate?.audioEngineDidUpdateTime(current: position, duration: duration)
    }
    
    /// Initialize cast playback tracking without starting the timer
    /// Called when casting starts - actual playback timer begins when Chromecast reports PLAYING state
    /// This prevents clock sync issues when buffering (especially for 4K on slow networks)
    func initializeCastPlayback(from position: TimeInterval = 0) {
        NSLog("AudioEngine: initializeCastPlayback from=%.1f track='%@'", position, currentTrack?.title ?? "nil")
        // CastManager has already set activeSession position to 0 and playbackStartDate to nil
        _currentTime = position
        lastReportedTime = position
        suspendedLocalPlaybackClockForSleep = false

        // Set state to playing so UI shows cast mode, but timer won't advance until we get PLAYING status
        state = .playing
        startTimeUpdates()

        // Report cast playback start to Plex (for dashboard "Now Playing" and the play count)
        if let track = currentTrack {
            PlexPlaybackReporter.shared.trackDidStart(track, at: position)
        }
        
        // Notify delegate of track change (but not time - wait for Chromecast status)
        delegate?.audioEngineDidChangeTrack(currentTrack)
    }
    
    /// Pause cast playback time tracking
    func pauseCastPlayback() {
        let castStartPosition = CastManager.shared.activeSession?.position ?? 0
        NSLog("AudioEngine: pauseCastPlayback at=%.1f", castStartPosition)
        PlexPlaybackReporter.shared.trackDidPause(at: castStartPosition)
        state = .paused
    }

    /// Sonos reported the transport stopped at/near the end of the current track — advance to the
    /// next track instead of pausing (GH #415). Delegates to the shared cast-advance path, which
    /// already guards against re-entrancy via `isAdvancingCastTrack`.
    func castPlaybackDidEndNaturally() {
        castTrackDidFinish()
    }
    
    /// The cast device went to another track of its own queue. Playing a track draws a new shuffle
    /// order, but the device keeps to its queue.
    func castDeviceDidSkip(to index: Int) {
        let order = playOrder
        playTrack(at: index)
        adoptShuffleOrder(order, at: index)
    }

    /// Takes up a cast that went on while the app was quit. With shuffle on, the tracks of the
    /// device's `queue` come first, in its order.
    func rejoinCast(at index: Int, queue: [UUID], position: TimeInterval, isPlaying: Bool) {
        selectTrackForDisplay(at: index)
        let rows = Dictionary(playlist.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        let queued = queue.compactMap { rows[$0] }
        adoptShuffleOrder(queued + Set(playlist.indices).subtracting(queued).shuffled(), at: index)
        startCastPlayback(from: position)
        if !isPlaying { pauseCastPlayback() }
    }

    /// Reset cast time to 0 but keep cast session active
    /// Used when user presses stop - allows playing another track without re-selecting device
    func resetCastTime() {
        // Get current position from activeSession and report to Plex
        let castStartPosition = CastManager.shared.activeSession?.position ?? 0
        PlexPlaybackReporter.shared.trackDidStop(at: castStartPosition, finished: false)

        state = .stopped
    }
    
    /// Resume cast playback time tracking
    func resumeCastPlayback() {
        let castStartPosition = CastManager.shared.activeSession?.position ?? 0
        NSLog("AudioEngine: resumeCastPlayback at=%.1f", castStartPosition)
        PlexPlaybackReporter.shared.trackDidResume(at: castStartPosition)
        state = .playing
    }
    
    /// Update cast position from Chromecast status updates
    /// This syncs the local time tracking with the actual position from the cast device
    func updateCastPosition(currentTime: TimeInterval, isPlaying: Bool, isBuffering: Bool) {
        guard isCastingActive else {
            NSLog("AudioEngine: updateCastPosition called but isCastingActive=false (state=%@) — ignoring",
                  String(describing: CastManager.shared.activeSession?.state))
            return
        }

        let prevState = state
        let isFirstStatus = CastManager.shared.activeSession?.state == .loaded

        // Only assign `state` when it actually changes. The cast status poll calls this
        // ~once per second for the whole cast session, and `state`'s didSet posts
        // .audioPlaybackStateChanged on *every* assignment (Swift didSet has no equality
        // check). Assigning the same value each poll fired a notification storm that made
        // NowPlayingManager re-push MPNowPlayingInfoCenter (and re-fetch remote artwork)
        // thousands of times, leaking network/dispatch objects into the gigabytes over a
        // long session. Guarding the assignment keeps the didSet firing only on real
        // transitions.
        let newState: PlaybackState = (isBuffering || isPlaying) ? .playing : .paused
        if newState != prevState {
            state = newState
        }

        if prevState != state || isFirstStatus {
            NSLog("AudioEngine: updateCastPosition t=%.1f playing=%d buffering=%d → state=%@ (firstStatus=%d)",
                  currentTime, isPlaying ? 1 : 0, isBuffering ? 1 : 0,
                  String(describing: state), isFirstStatus ? 1 : 0)
        }

        _currentTime = currentTime
        lastReportedTime = currentTime
        suspendedLocalPlaybackClockForSleep = false

        if isFirstStatus {
            delegate?.audioEngineDidUpdateTime(current: currentTime, duration: duration)
        }
    }
    
    /// Returns local control to where Stop leaves it once a cast has ended: stopped at 0:00 with
    /// the file queued again. Casting stopped the player node, which discarded its schedule;
    /// without queueing the file again Play would run an empty node and stay silent.
    func stopCastPlayback() {
        NSLog("AudioEngine: stopCastPlayback at=%.1f track='%@'", currentTime, currentTrack?.title ?? "nil")

        playbackGeneration += 1
        // A Stop pressed during the cast already queued the file; queueing it again on top would
        // play it twice.
        playerNode.stop()
        // A track picked during the cast only replaced `currentTrack`, never the open file, so the
        // file is the pre-cast track's. Drop it and Play reloads the track on screen.
        if let file = audioFile, LocalAudioFile.sourceURL(of: file) != currentTrack?.url {
            audioFile = nil
        }
        resetStoppedTransportToStart()
    }
    
    /// Decay spectrum to empty when not playing locally
    private func decaySpectrum() {
        var hasData = false
        for i in 0..<spectrumData.count {
            spectrumData[i] *= 0.85  // Gradual decay
            if spectrumData[i] > 0.01 {
                hasData = true
            } else {
                spectrumData[i] = 0
            }
        }
        
        // Only update delegate if there's still data decaying
        if hasData {
            delegate?.audioEngineDidUpdateSpectrum(spectrumData)
            NotificationCenter.default.post(
                name: .audioSpectrumDataUpdated,
                object: self,
                userInfo: ["spectrum": spectrumData]
            )
        }
    }
    
    /// Clear spectrum immediately
    func clearSpectrum() {
        for i in 0..<spectrumData.count {
            spectrumData[i] = 0
        }
        spectrumRegionPeaks = [0.0, 0.0, 0.0]  // Reset adaptive peaks for new track
        spectrumRegionReferenceLevels = [0.0, 0.0, 0.0]
        spectrumGlobalPeak = 0.0  // Reset global adaptive peak
        spectrumGlobalReferenceLevel = 0.0
        delegate?.audioEngineDidUpdateSpectrum(spectrumData)
        NotificationCenter.default.post(
            name: .audioSpectrumDataUpdated,
            object: self,
            userInfo: ["spectrum": spectrumData]
        )
    }
    
    func startTimeUpdates() {
        // Invalidate any existing timer before creating a new one to prevent duplicate timers
        stopTimeUpdates()
        // A restart of the same track (repeat one, Play after Stop) keeps the old end fade, which
        // can be near silence; set it now rather than at the first tick 0.1 s in.
        refreshEndFade(at: currentTime)

        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            
            // When casting, skip time updates until we've received first status from Chromecast
            // This prevents showing stale/incorrect time before sync (flash issue on slow networks)
            if self.isAdvancingCastTrack ||
               (self.isCastingActive && CastManager.shared.activeSession?.state == .loaded) {
                return
            }
            
            let current = self.currentTime
            let trackDuration = self.duration
            self.lastReportedTime = current
            self.delegate?.audioEngineDidUpdateTime(current: current, duration: trackDuration)
            self.checkpointActiveRadioSessionIfNeeded()
            
            // Update Plex playback position (for the timeline updates)
            PlexPlaybackReporter.shared.updatePosition(current)
            
            // Update Subsonic playback position (for scrobbling)
            if let track = self.currentTrack,
               let subsonicId = track.subsonicId,
               let serverId = track.subsonicServerId {
                SubsonicPlaybackReporter.shared.updatePlayback(
                    trackId: subsonicId,
                    serverId: serverId,
                    position: current,
                    duration: trackDuration
                )
            }
            
            // Update Jellyfin playback position (for scrobbling)
            if let track = self.currentTrack,
               let jellyfinId = track.jellyfinId,
               let serverId = track.jellyfinServerId {
                JellyfinPlaybackReporter.shared.updatePlayback(
                    trackId: jellyfinId,
                    serverId: serverId,
                    position: current,
                    duration: trackDuration
                )
            }

            // Update Emby playback position (for scrobbling)
            if let track = self.currentTrack,
               let embyId = track.embyId,
               let serverId = track.embyServerId {
                EmbyPlaybackReporter.shared.updatePlayback(
                    trackId: embyId,
                    serverId: serverId,
                    position: current,
                    duration: trackDuration
                )
            }
            
            // Decay spectrum when not playing locally (casting or stopped)
            if self.isCastingActive || self.state != .playing {
                self.decaySpectrum()
            }

            // Fade Out Only fades this track's end; the normal end-of-track advance plays the next.
            // Before the cue mark is checked, which can change the track that `current` belongs to.
            self.refreshEndFade(at: current)

            // End a cue track at its mark: gapless into the sheet's next song, or as any track ends.
            // The checks below are about the track that `current` belongs to.
            if self.finishCueTrackIfMarkReached(at: current) { return }

            // Check if we should start crossfade (Sweet Fades)
            if self.crossfadesTracks && !self.isCrossfading && !self.isCastingActive && self.state == .playing {
                let timeRemaining = trackDuration - current
                if timeRemaining > 0 && timeRemaining <= self.sweetFadeDuration {
                    self.startCrossfade()
                }
            }
            
            // When casting, check if track has finished and auto-advance
            let isCastPlaying = CastManager.shared.activeSession?.playbackStartDate != nil
            if self.isCastingActive,
               isCastPlaying,  // Casting is playing (not paused)
               trackDuration > 0,
               current >= trackDuration - 0.5,  // Within 0.5s of end
               CastManager.shared.castTrackEndIsPredicted {
                NSLog("AudioEngine: Cast track finished, advancing to next")
                self.castTrackDidFinish()
            }
        }
        // Add to common modes so it runs during menu tracking and other modal states
        RunLoop.main.add(timer, forMode: .common)
        timeUpdateTimer = timer
    }

    /// Pure logic to determine if the current track has reached the mark where the next row's begins.
    /// Separated from audio state for testability. Whether that row plays next is the caller's to check.
    /// Returns the next index if a boundary crossing should occur, or nil if not.
    static func shouldAdvanceCueTrackAtBoundary(
        currentIndex: Int,
        currentTime: TimeInterval,
        currentTrack: Track?,
        playlist: [Track]
    ) -> Int? {
        // Guard: current track must have cue offsets. `currentTime` is track-relative
        // (reset to 0 on each cue advance), but cueEndOffset/cueStartOffset are absolute
        // positions in the backing file — so compare against the track-relative length.
        guard let cueStart = currentTrack?.cueStartOffset,
              let cueEnd = currentTrack?.cueEndOffset else {
            return nil
        }

        // Guard: next track must exist in playlist
        guard currentIndex + 1 < playlist.count else {
            return nil
        }

        let nextTrack = playlist[currentIndex + 1]

        // Only advance if the next row goes on where this one ends: the same sheet and backing file (a
        // sheet opened through an audio file plays that file, not its FILE line's), and its next song,
        // which it is not after a move or a removal of rows
        guard let currentCueSourceURL = currentTrack?.cueSourceURL,
              nextTrack.cueSourceURL == currentCueSourceURL,
              nextTrack.url == currentTrack?.url,
              nextTrack.cueStartOffset == cueEnd else {
            return nil
        }

        // Check if we've crossed the boundary (track-relative time vs. track length)
        guard currentTime >= cueEnd - cueStart else {
            return nil
        }

        return currentIndex + 1
    }

    /// Ends a cue track at its mark; the audio is scheduled to the end of the file. Where the next row is
    /// the sheet's next song and plays next, the audio just runs on into it (gapless). Anywhere else (rows
    /// moved or removed, a shuffle that goes elsewhere, Repeat One, the last row) the song ends here as a
    /// track ends at the end of its file, and the load that follows stops the audio.
    /// Returns whether the track ended, so that the rest of the tick leaves the next one alone.
    private func finishCueTrackIfMarkReached(at position: TimeInterval) -> Bool {
        // Guard: only applies to local playback. A cast ends its own tracks, and a crossfade is already on its
        // way to the next one.
        guard !isStreamingPlayback, !isCastingActive, !isCrossfading, audioFile != nil,
              currentTrack?.cueEndOffset != nil, position >= duration else {
            return false
        }

        guard let nextIndex = AudioEngine.shouldAdvanceCueTrackAtBoundary(
            currentIndex: currentIndex,
            currentTime: position,
            currentTrack: currentTrack,
            playlist: playlist
        ), upcomingIndices.first == nextIndex else {
            // A successor scheduled behind the rest of the file would be handed over to now, too early.
            clearGaplessSuccessor()
            // The next track's `play()` starts the clock again. A load that has to wait (the audio graph is not
            // ready) leaves it stopped, or every tick would end another track.
            stopTimeUpdates()
            trackDidFinish()
            return true
        }
        // The song ended, though its file did not: End of Current Track in the sleep timer waits for this.
        if let finishedTrack = currentTrack {
            NotificationCenter.default.post(name: .audioTrackDidFinishNaturally, object: self, userInfo: ["track": finishedTrack])
        }
        commitShufflePlaybackAdvance(to: nextIndex)

        // Advance to next cue track and reset time tracking. The audio is already this far into it; from 0,
        // each mark would be noticed later than the one before.
        let elapsed = max(0, currentTime - duration)
        currentIndex = nextIndex
        currentTrack = playlist[nextIndex]
        _currentTime = elapsed
        lastReportedTime = elapsed
        playbackStartDate = Date()  // Critical: restart the track-relative clock

        NSLog("AudioEngine: Advanced to cue track %d ('%@') at boundary", currentIndex, currentTrack?.title ?? "Unknown")
        return true
    }

    func handleRadioSessionPlaybackStateChange(from oldState: PlaybackState, to newState: PlaybackState) {
        switch newState {
        case .playing:
            startOrResumeActiveRadioSessionIfNeeded()
        case .paused:
            if oldState == .playing {
                pauseActiveRadioSessionIfNeeded()
            }
        case .stopped:
            flushActiveRadioSession()
        }
    }

    private func startOrResumeActiveRadioSessionIfNeeded() {
        guard let track = currentTrack, track.playHistorySource == .radio else {
            flushActiveRadioSession()
            return
        }
        guard isRadioPlaybackAudibleNow else {
            pauseActiveRadioSessionIfNeeded()
            return
        }

        let now = Date()
        if let existing = activeRadioSession {
            guard existing.stationURL == track.url else {
                flushActiveRadioSession()
                activeRadioSession = RadioSession(
                    track: track,
                    stationURL: track.url,
                    startedAt: now,
                    pausedAccumulator: 0,
                    lastPauseStartedAt: nil
                )
                return
            }

            if let pauseStartedAt = existing.lastPauseStartedAt {
                activeRadioSession?.pausedAccumulator += now.timeIntervalSince(pauseStartedAt)
                activeRadioSession?.lastPauseStartedAt = nil
            }
            return
        }

        activeRadioSession = RadioSession(
            track: track,
            stationURL: track.url,
            startedAt: now,
            pausedAccumulator: 0,
            lastPauseStartedAt: nil
        )
    }

    private func pauseActiveRadioSessionIfNeeded() {
        guard activeRadioSession != nil,
              activeRadioSession?.lastPauseStartedAt == nil else { return }
        activeRadioSession?.lastPauseStartedAt = Date()
    }

    private var isRadioPlaybackAudibleNow: Bool {
        if let session = CastManager.shared.activeSession,
           CastManager.shared.currentCast == .audio {
            return session.playbackStartDate != nil
        }
        return !isStreamingPlayback || streamingPlaybackConfirmed
    }

    private func checkpointActiveRadioSessionIfNeeded() {
        guard state == .playing,
              let session = activeRadioSession,
              session.lastPauseStartedAt == nil else { return }

        let now = Date()
        let listened = max(0, now.timeIntervalSince(session.startedAt) - session.pausedAccumulator)
        guard listened >= radioSessionCheckpointInterval else { return }

        recordRadioPlayEvent(for: session, listened: listened, playedAt: now, skipped: false)
        activeRadioSession = RadioSession(
            track: session.track,
            stationURL: session.stationURL,
            startedAt: now,
            pausedAccumulator: 0,
            lastPauseStartedAt: nil
        )
    }

    func flushActiveRadioSession(skipped: Bool = false) {
        guard var session = activeRadioSession else { return }

        let now = Date()
        if let pauseStartedAt = session.lastPauseStartedAt {
            session.pausedAccumulator += now.timeIntervalSince(pauseStartedAt)
            session.lastPauseStartedAt = nil
        }

        let listened = max(0, now.timeIntervalSince(session.startedAt) - session.pausedAccumulator)
        activeRadioSession = nil
        guard listened >= 1.0 else { return }

        recordRadioPlayEvent(for: session, listened: listened, playedAt: now, skipped: skipped)
    }

    private func recordRadioPlayEvent(for session: RadioSession, listened: TimeInterval, playedAt: Date, skipped: Bool) {
        _ = MediaLibraryStore.shared.insertPlayEvent(
            trackId: nil,
            trackURL: session.stationURL.absoluteString,
            title: session.track.title,
            artist: nil,
            album: nil,
            genre: session.track.genre,
            playedAt: playedAt,
            durationListened: listened,
            source: PlayHistorySource.radio.rawValue,
            skipped: skipped,
            contentType: "radio",
            outputDevice: CastManager.currentPlaybackDeviceName
        )
    }
    
    /// Handle cast track completion - advance to next track
    private func castTrackDidFinish() {
        guard !isAdvancingCastTrack else { return }
        isAdvancingCastTrack = true

        // Report track finished to Plex (natural end)
        PlexPlaybackReporter.shared.trackDidStop(at: duration, finished: true)

        // Record to radio history (track actually finished playing via cast)
        if let finishedTrack = currentTrack {
            switch finishedTrack.playHistorySource {
            case .plex:      PlexRadioHistory.shared.recordTrackPlayed(finishedTrack)
            case .subsonic:  SubsonicRadioHistory.shared.recordTrackPlayed(finishedTrack)
            case .jellyfin:  JellyfinRadioHistory.shared.recordTrackPlayed(finishedTrack)
            case .emby:      EmbyRadioHistory.shared.recordTrackPlayed(finishedTrack)
            case .local, .radio, .youtube:
                LocalRadioHistory.shared.recordTrackPlayed(finishedTrack)
            }
        }

        // Play event (analytics) — inline to survive quit
        if let finishedTrack = currentTrack {
            let trackId = finishedTrack.playHistoryTrackIdentifier
            let eventId = MediaLibraryStore.shared.insertPlayEvent(
                trackId: trackId,
                trackURL: finishedTrack.url.isFileURL ? finishedTrack.url.absoluteString : nil,
                title: finishedTrack.title,
                artist: finishedTrack.artist,
                album: finishedTrack.album,
                genre: finishedTrack.genre,
                playedAt: Date(),
                durationListened: finishedTrack.duration ?? 0,
                source: finishedTrack.playHistorySource.rawValue,
                skipped: false,
                outputDevice: CastManager.currentPlaybackDeviceName)
            if let eventId, finishedTrack.genre == nil || finishedTrack.genre?.isEmpty == true {
                Task.detached(priority: .utility) { [track = finishedTrack] in
                    await GenreDiscoveryService.shared.enrichPlayEvent(
                        id: eventId, title: track.title, artist: track.artist, album: track.album)
                }
            }
        }

        // Capture previous index before any changes (for rollback on cast failure)
        let previousIndex = currentIndex
        let previousTrack = currentTrack
        let shuffleSnapshot = captureShufflePlaybackState()
        
        if repeatEnabled {
            if shuffleEnabled {
                // Repeat mode + shuffle: follow the shuffled cycle, skipping what the device can't play
                var foundCompatibleTrack = false
                // The cycle never ends, so it must not be entered with nothing for a Plex player in it.
                let canContinue = !CastManager.shared.isCastingToPlexPlayer
                    || playlist.contains(where: CastManager.shared.canCast)
                while canContinue, let nextIndex = nextShuffleIndexForPlaybackAdvance() {
                    currentIndex = nextIndex
                    if CastManager.shared.canCast(playlist[nextIndex]) {
                        foundCompatibleTrack = true
                        break
                    }
                    NSLog("AudioEngine: Skipping '%@' (%@) — not supported by the cast device",
                          playlist[nextIndex].title,
                          playlist[nextIndex].url.pathExtension)
                }
                if !foundCompatibleTrack {
                    Task {
                        await CastManager.shared.softStopForActiveDevice()
                        await MainActor.run { self.isAdvancingCastTrack = false }
                    }
                    return
                }
            }
            // Cast the same or new random track
            let track = playlist[currentIndex]
            let isLocalFile = !track.isRadioStream && track.url.isFileURL
            
            // For local files, defer UI update until cast completes
            if !isLocalFile {
                currentTrack = track
            }
            
            Task {
                do {
                    try await CastManager.shared.castNewTrack(track)
                    if isLocalFile {
                        await MainActor.run {
                            self.currentTrack = track
                        }
                    }
                } catch {
                    NSLog("castTrackDidFinish: failed to cast: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
                    await MainActor.run {
                        self.currentIndex = previousIndex
                        self.currentTrack = previousTrack
                        self.restoreShufflePlaybackState(shuffleSnapshot)
                    }
                }
                await MainActor.run { self.isAdvancingCastTrack = false }
            }
        } else if !playlist.isEmpty {
            if shuffleEnabled {
                // Shuffle without repeat: advance through the current shuffled cycle once
                var foundCompatibleTrack = false
                while let nextIndex = nextShuffleIndexForPlaybackAdvance() {
                    currentIndex = nextIndex
                    if CastManager.shared.canCast(playlist[nextIndex]) {
                        foundCompatibleTrack = true
                        break
                    }
                    NSLog("AudioEngine: Skipping '%@' (%@) — not supported by the cast device",
                          playlist[nextIndex].title,
                          playlist[nextIndex].url.pathExtension)
                }
                if !foundCompatibleTrack {
                    // Previous and Play go on from the last song a Plex player had, not from the search's end.
                    if CastManager.shared.isCastingToPlexPlayer {
                        currentIndex = previousIndex
                        restoreShufflePlaybackState(shuffleSnapshot)
                    }
                    Task {
                        await CastManager.shared.softStopForActiveDevice()
                        await MainActor.run { self.isAdvancingCastTrack = false }
                    }
                    return
                }
                let track = playlist[currentIndex]
                let isLocalFile = !track.isRadioStream && track.url.isFileURL
                
                // For local files, defer UI update until cast completes
                if !isLocalFile {
                    currentTrack = track
                }
                
                Task {
                    do {
                        try await CastManager.shared.castNewTrack(track)
                        if isLocalFile {
                            await MainActor.run {
                                self.currentTrack = track
                            }
                        }
                    } catch {
                        NSLog("castTrackDidFinish: failed to cast shuffle: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
                        await MainActor.run {
                            self.currentIndex = previousIndex
                            self.currentTrack = previousTrack
                            self.restoreShufflePlaybackState(shuffleSnapshot)
                        }
                    }
                    await MainActor.run { self.isAdvancingCastTrack = false }
                }
            } else if currentIndex < playlist.count - 1 {
                // More tracks to play — advance, skipping what the device can't play
                currentIndex += 1
                while currentIndex < playlist.count {
                    if CastManager.shared.canCast(playlist[currentIndex]) { break }
                    NSLog("AudioEngine: Skipping '%@' (%@) — not supported by the cast device",
                          playlist[currentIndex].title,
                          playlist[currentIndex].url.pathExtension)
                    currentIndex += 1
                }
                guard currentIndex < playlist.count else {
                    if CastManager.shared.isCastingToPlexPlayer { currentIndex = previousIndex }  // as with shuffle
                    Task {
                        await CastManager.shared.softStopForActiveDevice()
                        await MainActor.run { self.isAdvancingCastTrack = false }
                    }
                    return
                }
                let track = playlist[currentIndex]
                let isLocalFile = !track.isRadioStream && track.url.isFileURL
                
                // For local files, defer UI update until cast completes
                if !isLocalFile {
                    currentTrack = track
                }
                
                Task {
                    do {
                        try await CastManager.shared.castNewTrack(track)
                        if isLocalFile {
                            await MainActor.run {
                                self.currentTrack = track
                            }
                        }
                    } catch {
                        NSLog("castTrackDidFinish: failed to cast next: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
                        await MainActor.run {
                            self.currentIndex = previousIndex
                            self.currentTrack = previousTrack
                            self.restoreShufflePlaybackState(shuffleSnapshot)
                        }
                    }
                    await MainActor.run { self.isAdvancingCastTrack = false }
                }
            } else {
                // End of playlist - apply the active device's stop policy.
                Task {
                    await CastManager.shared.softStopForActiveDevice()
                    await MainActor.run { self.isAdvancingCastTrack = false }
                }
            }
        } else {
            isAdvancingCastTrack = false
        }
    }
    
    func stopTimeUpdates() {
        timeUpdateTimer?.invalidate()
        timeUpdateTimer = nil
    }
}
