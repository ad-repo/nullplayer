import NullPlayerCore
import Foundation

extension AudioEngine {
    /// Handle playback completion with generation check
    func handlePlaybackComplete(generation: Int) {
        // Ignore if this completion handler is from a stale playback session
        // (e.g., user seeked or loaded a new track since this was scheduled)
        guard generation == playbackGeneration else { return }
        
        // Also ignore if we're not in a playing state (user manually stopped)
        guard state == .playing else { return }
        
        trackDidFinish()
    }
    
    func trackDidFinish() {
        // Safety guard: if a crossfade is in progress, ignore stray completion callbacks
        // (the crossfade handles the transition via completeCrossfade/completeStreamingCrossfade)
        guard !isCrossfading else {
            NSLog("trackDidFinish: Ignoring during crossfade")
            return
        }
        clearCrossfadeDeclineLatch()

        // Notify observers that the current track finished naturally BEFORE advancing.
        // This lets SleepTimerManager distinguish natural completion from user skip.
        if let finishedTrack = currentTrack {
            NotificationCenter.default.post(
                name: .audioTrackDidFinishNaturally,
                object: self,
                userInfo: ["track": finishedTrack]
            )
        }

        // Report track finished to Plex (natural end)
        let finishPosition = duration
        PlexPlaybackReporter.shared.trackDidStop(at: finishPosition, finished: true)
        
        // Report track finished to Subsonic (track stopped is called since it finished)
        SubsonicPlaybackReporter.shared.trackStopped()
        
        // Report stop to Jellyfin
        JellyfinPlaybackReporter.shared.trackStopped()

        // Report stop to Emby
        EmbyPlaybackReporter.shared.trackStopped()

        // Record to radio history (track actually finished playing)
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

        // Record play event to analytics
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

        // Check if we have a gaplessly pre-scheduled next track (local files)
        if gaplessPlaybackEnabled, let successor = localGaplessSuccessor,
           let successorRow = playlistRow(of: successor.trackID, preferring: calculateNextTrackIndex()) {
            // Gapless transition - the next file is already scheduled
            currentIndex = successorRow
            commitShufflePlaybackAdvance(to: currentIndex)
            audioFile = successor.file
            currentTrack = playlist[currentIndex]
            _currentTime = 0
            lastReportedTime = 0
            playbackStartDate = Date()  // The local clock counts from here, not the previous track's start
            localGaplessSuccessor = nil

            // Notify delegate of track change
            delegate?.audioEngineDidChangeTrack(currentTrack)
            
            // Report new track to Plex
            PlexPlaybackReporter.shared.trackDidStart(currentTrack!, at: 0)
            
            // Report new track to Subsonic
            if let track = currentTrack,
               let subsonicId = track.subsonicId,
               let serverId = track.subsonicServerId,
               let trackDuration = track.duration {
                SubsonicPlaybackReporter.shared.trackStarted(trackId: subsonicId, serverId: serverId, duration: trackDuration)
            }
            
            // Report track start to Jellyfin
            if let track = currentTrack,
               let jellyfinId = track.jellyfinId,
               let serverId = track.jellyfinServerId,
               let trackDuration = track.duration {
                JellyfinPlaybackReporter.shared.trackStarted(trackId: jellyfinId, serverId: serverId, duration: trackDuration)
            }

            // Report track start to Emby
            if let track = currentTrack,
               let embyId = track.embyId,
               let serverId = track.embyServerId,
               let trackDuration = track.duration {
                EmbyPlaybackReporter.shared.trackStarted(trackId: embyId, serverId: serverId, duration: trackDuration)
            }

            // Apply normalization for the new track
            if volumeNormalizationEnabled {
                analyzeAndApplyNormalization(file: audioFile!)
            }
            
            // Schedule the next track for gapless
            scheduleNextTrackForGapless()
            
            NSLog("Gapless transition to: %@", currentTrack?.title ?? "Unknown")
            return
        }
        
        // Check if we have a gaplessly pre-scheduled streaming track
        // AudioStreaming library automatically plays the queued track, we just need to update metadata
        // A successor removed from the queue since is not marked: the normal advance below loads
        // the next row over it.
        if gaplessPlaybackEnabled && isStreamingPlayback && streamingPlayer?.hasQueuedTrack == true,
           let successorRow = takeStreamingGaplessSuccessorRow() {
            // Streaming gapless transition - the player already started the queued track
            currentIndex = successorRow
            commitShufflePlaybackAdvance(to: currentIndex)
            currentTrack = playlist[currentIndex]
            _currentTime = 0
            lastReportedTime = 0

            streamingPlayer?.clearQueue()  // Reset queue state (track already playing)
            
            // Notify delegate of track change
            delegate?.audioEngineDidChangeTrack(currentTrack)
            
            // Report new track to Plex
            PlexPlaybackReporter.shared.trackDidStart(currentTrack!, at: 0)
            
            // Report new track to Subsonic
            if let track = currentTrack,
               let subsonicId = track.subsonicId,
               let serverId = track.subsonicServerId,
               let trackDuration = track.duration {
                SubsonicPlaybackReporter.shared.trackStarted(trackId: subsonicId, serverId: serverId, duration: trackDuration)
            }
            
            // Report track start to Jellyfin
            if let track = currentTrack,
               let jellyfinId = track.jellyfinId,
               let serverId = track.jellyfinServerId,
               let trackDuration = track.duration {
                JellyfinPlaybackReporter.shared.trackStarted(trackId: jellyfinId, serverId: serverId, duration: trackDuration)
            }

            // Report track start to Emby
            if let track = currentTrack,
               let embyId = track.embyId,
               let serverId = track.embyServerId,
               let trackDuration = track.duration {
                EmbyPlaybackReporter.shared.trackStarted(trackId: embyId, serverId: serverId, duration: trackDuration)
            }

            // Schedule the next track for gapless
            scheduleNextTrackForGapless()
            
            NSLog("Streaming gapless transition to: %@", currentTrack?.title ?? "Unknown")
            return
        }

        advanceAfterNaturalTrackEnd()
    }

    /// A playlist video's natural end follows the same queue rules as an audio track's — never
    /// `next()`, which wraps and only resumes a `.playing` engine — without audio reporters or
    /// gapless state. A film that never played — missing, unreadable or unreachable — is a bad
    /// file, as an audio open is: reported, then skipped, or stopped on when its folder is gone. The
    /// window has already closed, which stopped the engine the film paused.
    func videoTrackDidEnd(_ end: VideoPlayerWindowController.VideoEnd) {
        guard let track = currentTrack, track.mediaType == .video else { return }
        let playNow = videoPlayNow
        videoPlayNow = nil
        switch end {
        case .finished:
            NSLog("AudioEngine: Video track finished, advancing playlist")
            // A film that played breaks a failure streak, as an audio file that opens does.
            consecutiveTrackLoadFailures = 0
            advanceAfterNaturalTrackEnd()
        case .failed:
            let token = deferredLocalTrackLoadToken
            deferredIOQueue.async { [weak self] in
                let fileIsMissing = track.url.isFileURL && !FileManager.default.fileExists(atPath: track.url.path)
                let error: Error = fileIsMissing
                    ? CocoaError(.fileReadNoSuchFile, userInfo: [NSURLErrorKey: track.url])
                    : VideoOpenError()
                let folderIsPresent = Self.containingFolderIsPresent(track.url)
                DispatchQueue.main.async {
                    guard let self, self.deferredLocalTrackLoadToken == token else { return }
                    if let playNow {
                        self.continuePlayNow(playNow, pastFailedFilm: TrackLoadFailure(track: track, error: error),
                                             fileIsMissing: fileIsMissing, folderIsPresent: folderIsPresent)
                    } else {
                        self.handleLocalTrackLoadFailure(track: track, error: error, advanceToNextTrack: folderIsPresent)
                    }
                }
            }
        }
    }

    private func advanceAfterNaturalTrackEnd() {
        if repeatEnabled {
            if shuffleEnabled {
                // Repeat mode + shuffle: follow the shuffled cycle, reshuffling only after a full pass
                guard let nextIndex = peekNextShuffleIndexForPlayback() else {
                    stopAfterQueueExhausted()
                    return
                }
                currentIndex = nextIndex
                advanceToLocalTrackAsync(at: currentIndex)
            } else {
                // Repeat mode: loop current track
                advanceToLocalTrackAsync(at: currentIndex)
            }
        } else {
            // No repeat mode: check if we're at the end of playlist
            if shuffleEnabled {
                guard let nextIndex = peekNextShuffleIndexForPlayback() else {
                    stopAfterQueueExhausted()
                    return
                }
                currentIndex = nextIndex
                advanceToLocalTrackAsync(at: currentIndex)
            } else if currentIndex < playlist.count - 1 {
                // More tracks to play
                currentIndex += 1
                advanceToLocalTrackAsync(at: currentIndex)
            } else {
                // End of playlist, stop playback
                stopAfterQueueExhausted()
            }
        }
    }

    func stopAfterQueueExhausted() {
        // Check before posting — the notification is delivered synchronously on the main
        // thread, so SleepTimerManager.fire() runs before we decide whether to stop().
        // If it's handling end-of-queue it will call pause() or stop() itself.
        let sleepTimerHandling = SleepTimerManager.shared.state?.mode == .endOfQueue
        NotificationCenter.default.post(name: .audioQueueDidExhaust, object: self)
        if !sleepTimerHandling {
            stop()
        }
    }

    /// Advance playback to the track at `index` after a natural EOF.
    /// Local audio files are opened asynchronously on deferredIOQueue to avoid
    /// blocking the main thread on NAS/network-mounted volumes.
    /// Streaming tracks and placeholders fall through to the synchronous loadTrack path.
    func advanceToLocalTrackAsync(at index: Int) {
        guard index >= 0, index < playlist.count else { return }
        let nextTrack = playlist[index]
        if nextTrack.url.isFileURL && nextTrack.mediaType != .video {
            // Defensive guard: loadLocalTrackForImmediatePlayback bypasses loadTrack's
            // isLoadingTrack sentinel. Guard here in case a concurrent loadTrack call is
            // on the same run-loop turn (both run on main thread, so this is advisory).
            guard !isLoadingTrack else { return }
            _ = stopRadioIfLoadingNonRadioContent(incomingTrackURL: nextTrack.url,
                                                  context: "trackDidFinish")
            loadLocalTrackForImmediatePlayback(nextTrack, at: index)
        } else {
            // Streaming tracks, placeholders (about:blank URL fails isFileURL),
            // and video files use the existing synchronous path.
            commitShufflePlaybackAdvance(to: index)
            loadTrack(at: index)
            play()
        }
    }

    // MARK: - Gapless Playback
    
    /// Pre-schedule the next track for gapless playback
    func scheduleNextTrackForGapless() {
        gaplessPreparation.reset()
        guard gaplessPlaybackEnabled else { return }
        
        // Don't queue if Sweet Fades is enabled - it handles transitions
        guard !sweetFadeEnabled else {
            NSLog("Gapless: Skipping - Sweet Fades enabled")
            return
        }
        
        // Don't queue when casting - playback is remote
        guard !isCastingActive else {
            NSLog("Gapless: Skipping - casting is active")
            return
        }

        // A station's end is a disconnect to RadioManager, so nothing queues behind one.
        guard currentTrack?.isRadioOrigin != true else { return }

        guard !repeatEnabled || shuffleEnabled else {
            // For repeat single track, we'll handle it in trackDidFinish
            return
        }
        
        let nextIndex = calculateNextTrackIndex()
        guard nextIndex >= 0 && nextIndex < playlist.count else {
            // No next track to schedule
            clearGaplessSuccessor()
            streamingPlayer?.clearQueue()
            return
        }
        
        let nextTrack = playlist[nextIndex]
        guard Self.canHandOff(to: nextTrack, fromStreaming: isStreamingPlayback) else {
            NSLog("Gapless: '%@' (%@) can't follow on this pipeline, leaving it to the end-of-track advance", nextTrack.title, nextTrack.playbackRoute.rawValue)
            return
        }

        if isStreamingPlayback {
            streamingPlayer?.queue(url: nextTrack.url)
            streamingGaplessSuccessorID = nextTrack.id
            NSLog("Gapless: Queued streaming track: %@", nextTrack.title)
        } else {
            // Clear the currently prepared local file while we asynchronously prepare the next one.
            clearGaplessSuccessor()

            let expectedPlaybackGeneration = playbackGeneration
            let currentTrackID = currentTrack?.id
            let nextURL = nextTrack.url
            gaplessPreparation.start(nextTrack.id, priority: .utility) {
                try await LocalAudioFile.prepareForPlayback(nextURL)
            } publish: { [weak self] _, result in
                guard let self, self.playbackGeneration == expectedPlaybackGeneration,
                      self.currentTrack?.id == currentTrackID,
                      self.gaplessPlaybackEnabled, !self.sweetFadeEnabled,
                      !self.isCastingActive, !self.isStreamingPlayback,
                      // By ID: `refreshLocalGaplessSuccessor` keeps this pending open across an
                      // edit that only moves the successor's row.
                      case let successorIndex = self.calculateNextTrackIndex(),
                      self.playlist.indices.contains(successorIndex),
                      self.playlist[successorIndex].id == nextTrack.id else { return }
                switch result {
                case .success(let nextFile):
                    let active = self.crossfadePlayerIsActive ? self.crossfadePlayerNode : self.playerNode
                    active.scheduleFile(nextFile, at: nil, completionHandler: nil)
                    self.localGaplessSuccessor = (nextFile, nextTrack.id)
                    NSLog("Gapless: Pre-scheduled next track: %@", nextTrack.title)
                case .failure(let error):
                    NSLog("Gapless: Failed to pre-schedule next track: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
                }
            }
        }
    }

    /// A queue edit may change the successor without changing currentIndex. Drop both
    /// a pending open and an already scheduled old file before accepting the new boundary.
    func refreshLocalGaplessSuccessor() {
        // A loaded track before the casting check, as in `prepareNextLocalCrossfade`.
        guard let current = currentTrack, !isStreamingPlayback, !isAnyCastingActive,
              let currentIndexInQueue = playlist.firstIndex(where: { $0.id == current.id }),
              currentIndexInQueue == currentIndex, audioFile != nil else { return }
        let nextIndex = calculateNextTrackIndex()
        let nextID = playlist.indices.contains(nextIndex) ? playlist[nextIndex].id : nil
        if let successor = localGaplessSuccessor, successor.trackID == nextID { return }
        if let pendingID = gaplessPreparation.payload, pendingID == nextID { return }
        let successorWasScheduled = localGaplessSuccessor != nil
        clearGaplessSuccessor()
        // AVAudioPlayerNode cannot unschedule one segment. Seeking to the current position
        // reschedules the current track alone, without the stale successor queued behind it.
        if successorWasScheduled { seek(to: currentTime) }
        if gaplessPlaybackEnabled && !sweetFadeEnabled { scheduleNextTrackForGapless() }
    }

    /// Repeat or Shuffle changed what follows the current track. Under Repeat One nothing may be
    /// scheduled or still opening behind it: re-seeking the current track unschedules a successor,
    /// as a queue edit does. Any other mode needs the successor the new order names.
    func reconcileLocalSuccessorWithPlaybackOrder() {
        guard repeatEnabled, !shuffleEnabled else { return refreshLocalGaplessSuccessor() }
        gaplessPreparation.reset()
        if localGaplessSuccessor != nil { seek(to: currentTime) }
    }

    /// Calculate the index of the next track based on shuffle/repeat settings
    func calculateNextTrackIndex() -> Int {
        guard !playlist.isEmpty else { return -1 }
        
        if shuffleEnabled {
            return peekNextShuffleIndexForPlayback() ?? -1
        } else {
            let next = currentIndex + 1
            return next < playlist.count ? next : -1
        }
    }

    /// Whether `track` can be fed straight into the pipeline now playing, as gapless and Sweet
    /// Fades do. Both bypass `loadTrack`, so anything it would route elsewhere (a video, a
    /// placeholder, the other pipeline, a station, which `loadTrack` activates in RadioManager)
    /// is left to the end-of-track advance.
    static func canHandOff(to track: Track, fromStreaming isStreamingPlayback: Bool) -> Bool {
        track.playbackRoute == (isStreamingPlayback ? .streaming : .local) && !track.isRadioOrigin
    }

    func clearCrossfadeDeclineLatch() {
        crossfadeDeclinedForBoundary = nil
    }

    func markCrossfadeDeclinedForCurrentBoundary() {
        crossfadeDeclinedForBoundary = (currentIndex, playlist.count)
    }
}
