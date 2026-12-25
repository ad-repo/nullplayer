import AVFoundation
import NullPlayerCore
import Foundation

extension AudioEngine {
    /// Routes a selection once. Local success/failure publication shares one completion seam;
    /// a transport's bound and Play Now rollback travel together through any failed-file skip.
    /// `intent` is the state the loaded track is left in: `.playing` starts it, `.paused` holds it.
    func loadTrack(at index: Int, intent: PlaybackState = .stopped,
                           transport: TrackLoadTransport = .init()) {
        guard index >= 0 && index < playlist.count else { return }
        clearCrossfadeDeclineLatch()

        // Any explicit track load supersedes pending deferred local-load completions.
        cancelPendingLocalLoad()
        
        // Prevent concurrent loads - skip if already loading to avoid dual playback
        guard !isLoadingTrack else {
            NSLog("loadTrack: Blocked - already loading a track")
            return
        }
        isLoadingTrack = true
        defer { isLoadingTrack = false }
        
        let track = playlist[index]
        if staleStreamingRefreshRetriedServiceIdentity != nil,
           staleStreamingRefreshRetriedServiceIdentity != track.streamingServiceIdentity {
            staleStreamingRefreshRetriedServiceIdentity = nil
        }

        let route = track.playbackRoute

        _ = stopRadioIfLoadingNonRadioContent(
            incomingTrackURL: track.url,
            context: "loadTrack"
        )

        // Route video tracks to the video player
        if route == .video {
            NSLog("AudioEngine: Routing video track to video player: %@", track.title)
            videoPlayNow = transport.playNow
            // A film replaces the outgoing track: stop it, while it is still current, so its
            // reporters hear a stop at its real position and the engine hands over at 0:00,
            // stopped. The film reports through the video window's reporter.
            stopLocalOnly()
            currentTrack = track
            currentIndex = index
            isStreamingPlayback = false  // Reset to neutral state for video playback
            
            // Route to video player via WindowManager
            guard !AudioEngine.isHeadless else { return }
            pendingVideoHandOffTrackID = track.id
            DispatchQueue.main.async {
                if self.pendingVideoHandOffTrackID == track.id { self.pendingVideoHandOffTrackID = nil }
                WindowManager.shared.playVideoTrack(track)
            }
            return
        }

        stopVideoBeforeLoadingAudio(logPrefix: "loadTrack")

        // An about:blank placeholder still waits on its async URL fetch. It becomes current, with
        // the outgoing track stopped, so the caller's `play()` resolves it; left out, `play()`
        // resumed the outgoing track while the playlist highlight moved on (#583).
        if route == .unresolved {
            NSLog("loadTrack: placeholder track '%@' — current, awaiting async URL fetch", track.title)
            stopLocalOnly()
            currentTrack = track
            currentIndex = index
            if intent == .playing { play() }
            return
        }

        if route == .streaming {
            loadStreamingTrack(track)
        } else {
            guard rebuildAudioGraphIfDeferredAfterCast() else {
                deferPlaybackIntentUntilAudioGraphReady(.loadTrack(index: index, intent: intent, transport: transport))
                return
            }

            loadLocalTrack(track, intent: intent, transport: transport)
        }
    }

    /// Immediate selections and automatic advances share the same preparation owner, with
    /// the existing delayed-skip policy instead of a bounded transport/Play Now request.
    func loadLocalTrackForImmediatePlayback(_ track: Track, at index: Int, userInitiated: Bool = false) {
        stopVideoBeforeLoadingAudio(logPrefix: "loadLocalTrackForImmediatePlayback")
        cancelPendingLocalLoad()
        guard rebuildAudioGraphIfDeferredAfterCast() else {
            deferPlaybackIntentUntilAudioGraphReady(.loadLocalImmediate(index: index))
            return
        }
        playbackGeneration += 1
        let request = LocalTrackPreparation.Request(track: track, index: index,
            playbackGeneration: playbackGeneration, policy: .immediate(userInitiated: userInitiated), intent: .playing)
        // A cue song ends at its mark with the album's file still open; preparing that file for each song would
        // copy it from a network volume every time. A song the user picks opens its file again, as any file does:
        // it may have changed on disk, and a pick in the first seconds drops a loudness analysis under way.
        if track.isCueTrack, !userInitiated, finishLoadWithOpenFile(request) { return }
        prepareForLocalTrackLoad()
        prepareLocalTrack(request)
    }

    /// Cue neighbours reuse the reader and its backing owner/normalization. False, with nothing done, when
    /// another file is open, or a fade is under way, which only the full load resets.
    private func finishLoadWithOpenFile(_ request: LocalTrackPreparation.Request) -> Bool {
        guard !isStreamingPlayback, !isCrossfading, let openFile = audioFile,
              currentTrack?.url == request.track.url else { return false }
        makePlayerNodePrimary()
        clearGaplessSuccessor()
        finishLocalTrackLoad(request, result: .success(openFile), reuseExistingFile: true)
        return true
    }

    /// Shows the track as current, with no reader, while its file prepares off main. A Pause
    /// intent shows as paused; a Play intent stays stopped until there is audio to start.
    private func prepareLocalTrack(_ request: LocalTrackPreparation.Request) {
        audioFile = nil
        currentTrack = request.track
        _currentTime = 0
        lastReportedTime = 0
        state = request.intent == .paused ? .paused : .stopped
        stopTimeUpdates()
        let url = request.track.url
        localTrackPreparation.start(request, priority: .userInitiated) {
            try await LocalTrackPreparation.prepare(url)
        } publish: { [weak self] request, outcome in
            // `prepare` throws only cancellation, which is never published.
            // Matched by ID: an edit above the row moves `currentIndex` with it while the file prepares.
            guard let self, let result = try? outcome.get(),
                  self.playlist.indices.contains(self.currentIndex),
                  self.playlist[self.currentIndex].id == request.track.id else { return }
            var request = request
            request.index = self.currentIndex
            // The playlist was edited while the file prepared, so the Play Now's skip bound and
            // rollback no longer point at its tracks; finish as a plain load, as graph recovery does.
            if case .transport(let transport) = request.policy,
               let playNow = transport.playNow, !playNow.isInPlace(in: self.playlist) {
                request.policy = .transport(.init())
            }
            self.finishLocalTrackLoad(request, result: result)
        }
    }

    /// Both the native open and asynchronous preparation publish here; neither re-enters
    /// loadTrack to install a prepared file. Only a failed selection can advance to another row.
    private func finishLocalTrackLoad(_ request: LocalTrackPreparation.Request,
                                     result: Result<AVAudioFile, LocalTrackPreparation.Failure>,
                                     reuseExistingFile: Bool = false) {
        switch result {
        case .success(let file):
            commitShufflePlaybackAdvance(to: request.index)
            commitLoadedLocalTrack(file, track: request.track,
                generation: request.playbackGeneration, reuseExistingFile: reuseExistingFile)
            guard currentTrack != nil else { return }
            switch request.intent {
            case .playing: play()
            case .paused: state = .paused
            default: break
            }
        case .failure(let failure):
            let underlying = failure.underlying
            let reported = UserPlayRequestFailure(failure: TrackLoadFailure(track: request.track, error: underlying),
                                                  fileIsMissing: failure.fileIsMissing)
            switch request.policy {
            case .immediate(let userInitiated):
                handleLocalTrackLoadFailure(track: request.track, error: underlying,
                    advanceToNextTrack: failure.folderIsPresent,
                    userRequest: userInitiated && failure.folderIsPresent ? reported : nil)
                if userInitiated && !failure.folderIsPresent {
                    delegate?.audioEngineUserPlayRequestDidFail(request.track, error: underlying,
                                                                fileIsMissing: failure.fileIsMissing)
                }
            case .transport(var transport):
                let first = transport.firstFailure ?? reported
                handleLocalTrackLoadFailure(track: request.track, error: underlying)
                if failure.folderIsPresent,
                   request.index + 1 <= min(transport.lastSkippable ?? .max, playlist.count - 1) {
                    transport.firstFailure = first
                    currentIndex = request.index + 1
                    isLoadingTrack = false
                    loadTrack(at: currentIndex, intent: request.intent, transport: transport)
                } else if let playNow = transport.playNow {
                    withdrawPlayNow(playNow, failure: first.failure, fileIsMissing: first.fileIsMissing)
                } else if failure.folderIsPresent {
                    // Nothing after it would open: the queue ran out, as `advancePastFailedTrack`'s end does.
                    stopAfterQueueExhausted()
                }
            }
        }
    }

    /// Closes a local film before an audio track loads in its place. Runs before the load takes
    /// its `deferredLocalTrackLoadToken` and `playbackGeneration`: closing the film stops the
    /// engine it paused (`videoPlaybackDidStop`), which bumps both, so a load that captured them
    /// first dropped its own open and the audio never started (M14).
    /// Skipped while casting — cast() handles video→audio teardown via its mismatch check, so
    /// stopping here would race with castNewTrack. `isVideoContentActive`, not
    /// `isVideoActivePlayback`: the latter goes false at end of media, and a film that has run out
    /// still owns its window, which would be left hanging over the app while the audio plays.
    private func stopVideoBeforeLoadingAudio(logPrefix: String) {
        guard !AudioEngine.isHeadless && WindowManager.shared.isVideoContentActive && !isAnyCastingActive else { return }
        NSLog("%@: Stopping video playback before loading audio track", logPrefix)
        WindowManager.shared.stopVideo()
    }

    /// Only `loadTrack` calls this, after it has cancelled any pending local load.
    private func loadLocalTrack(_ track: Track, intent: PlaybackState, transport: TrackLoadTransport) {
        playbackGeneration += 1
        let request = LocalTrackPreparation.Request(track: track, index: currentIndex,
            playbackGeneration: playbackGeneration, policy: .transport(transport), intent: intent)

        if finishLoadWithOpenFile(request) { return }
        prepareForLocalTrackLoad()
        do {
            if let file = try LocalAudioFile.openNatively(track.url) {
                finishLocalTrackLoad(request, result: .success(file))
            } else {
                prepareLocalTrack(request)
            }
        } catch {
            // The stats are on this thread only because the native open just read the same path on it.
            finishLocalTrackLoad(request, result: .failure(.init(error, url: track.url)))
        }
    }

    private func prepareForLocalTrackLoad() {
        // Clear any pre-scheduled gapless track (we're loading a new track explicitly).
        clearGaplessSuccessor()
        clearCrossfadeDeclineLatch()

        // Stop any streaming playback.
        streamingPlayer?.stop()
        isStreamingPlayback = false
        suspendedLocalPlaybackClockForSleep = false

        // Reset crossfade state and force local primary node to audible unity gain.
        // Rapid source switches can otherwise leave playerNode.volume at 0.
        resetLocalCrossfadeStateForDirectPlayback()
        playerNode.stop()

        // Reset AudioEngine's adaptive normalization peaks for clean start.
        // When streaming was active, AudioEngine just forwarded StreamingAudioPlayer's
        // pre-normalized data without updating its own peaks. These stale peaks
        // would cause erratic spectrum levels when switching back to local.
        spectrumGlobalPeak = 0.0
        spectrumGlobalReferenceLevel = 0.0
        spectrumRegionPeaks = [0.0, 0.0, 0.0]
        spectrumRegionReferenceLevels = [0.0, 0.0, 0.0]

        // Reset spectrum analyzer state when switching sources.
        NotificationCenter.default.post(name: NSNotification.Name("ResetSpectrumState"), object: nil)
    }

    private func commitLoadedLocalTrack(_ newAudioFile: AVAudioFile, track: Track, generation: Int, reuseExistingFile: Bool = false) {
        NSLog("loadLocalTrack: file loaded successfully, format: %@", newAudioFile.processingFormat.description)
        clearCrossfadeDeclineLatch()

        // Install spectrum analyzer tap.
        installSpectrumTap(format: nil)

        audioFile = newAudioFile
        currentTrack = track
        _currentTime = 0
        lastReportedTime = 0
        consecutiveTrackLoadFailures = 0

        // Volume normalization gain is a property of the backing file. When reusing the
        // already-open file (an adjacent cue track, or re-selecting the current track),
        // the gain is unchanged — keep it and skip the whole-file re-analysis. Otherwise
        // analyze asynchronously to avoid blocking UI/playback startup on slow disks/NAS.
        if reuseExistingFile {
            // Keep existing normalizationGain (already analyzed + applied for this file).
        } else if volumeNormalizationEnabled {
            analyzeAndApplyNormalization(file: newAudioFile, generation: generation)
        } else {
            normalizationGain = 1.0
            applyNormalizationGain()
        }

        NSLog("loadLocalTrack: Stopping playerNode and scheduling file...")
        playerNode.stop()

        // A cue track plays from its start offset to EOF (cueEndOffset is enforced via duration getter and seek bounds)
        guard scheduleLocalFile(newAudioFile, generation: generation) else {
            NSLog("loadLocalTrack: Track start offset beyond file length")
            handleLocalTrackLoadFailure(track: track, error: NSError(domain: "CueSheet", code: -1, userInfo: ["message": "Cue offset out of range"]))
            return
        }

        // Reset cue boundary detector for fresh load
        cueBoundaryBaseIndex = currentIndex

        // Pre-schedule next track for gapless playback.
        if gaplessPlaybackEnabled {
            scheduleNextTrackForGapless()
        }

        // Report track start to Plex (no-op for local files without plexRatingKey).
        PlexPlaybackReporter.shared.trackDidStart(track, at: 0)

        // Report track start to Subsonic.
        if let subsonicId = track.subsonicId,
           let serverId = track.subsonicServerId,
           let trackDuration = track.duration {
            SubsonicPlaybackReporter.shared.trackStarted(trackId: subsonicId, serverId: serverId, duration: trackDuration)
        }

        // Report track start to Jellyfin.
        if let jellyfinId = track.jellyfinId,
           let serverId = track.jellyfinServerId,
           let trackDuration = track.duration {
            JellyfinPlaybackReporter.shared.trackStarted(trackId: jellyfinId, serverId: serverId, duration: trackDuration)
        }

        // Report track start to Emby.
        if let embyId = track.embyId,
           let serverId = track.embyServerId,
           let trackDuration = track.duration {
            EmbyPlaybackReporter.shared.trackStarted(trackId: embyId, serverId: serverId, duration: trackDuration)
        }

        prepareNextLocalCrossfade()
        NSLog("loadLocalTrack: file scheduled, EQ bypass = %d, normGain = %.2f", eqNode.bypass, normalizationGain)
    }


    /// Whether the folder holding `url` is on disk and non-empty — what separates "this one file is
    /// bad" from "the volume it lives on is not there". An unmounted NAS leaves either no folder or
    /// an empty mount point, and skipping through a queue of tracks that are all on it would only
    /// walk the whole playlist error by error; stopping, as before, is the offline behaviour.
    /// Stats the filesystem, so never call it on the main thread. A server URL has no folder to lose.
    static func containingFolderIsPresent(_ url: URL) -> Bool {
        guard url.isFileURL else { return true }
        let folder = url.deletingLastPathComponent()
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory),
              isDirectory.boolValue else { return false }
        let entries = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return !entries.isEmpty
    }

    /// `advanceToNextTrack` is opt-in because `loadTrack(at:)` runs its own synchronous skip on a
    /// `false` return; only the asynchronous immediate-playback path — which is what `playTrack` and
    /// the natural end-of-track advance both use — dead-ended on an unreadable file. That path
    /// passes it only when the file's folder is present (`containingFolderIsPresent`), so a
    /// disconnected volume still stops playback instead of skipping. `userRequest` is carried into
    /// the advance so a double-clicked file with nothing after it is reported, not just stopped on.
    func handleLocalTrackLoadFailure(track: Track, error: Error, advanceToNextTrack: Bool = false,
                                             userRequest: UserPlayRequestFailure? = nil) {
        let fileExtension = track.url.pathExtension.lowercased()
        var errorMessage = "Failed to load '\(track.url.lastPathComponent)': \(error.localizedDescription)"

        // Add format-specific hints.
        if fileExtension == "wav" {
            errorMessage += " (WAV files with compressed audio or unusual formats may not be supported)"
        }

        NSLog("loadLocalTrack: FAILED to load file")
        NSLog("  File: %@", track.url.path)
        NSLog("  Extension: %@", fileExtension)
        NSLog("  Error: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
        if let nsError = error as NSError? {
            NSLog("  Error domain: %@, code: %d", nsError.domain, nsError.code)
        }

        stopPlaybackOnError()
        notifyTrackLoadFailure(track: track, error: error, message: errorMessage)

        if advanceToNextTrack {
            // Delayed so the message this just posted is actually readable in the marquee before
            // the next track's title replaces it — the same half-second the streaming codec-error
            // fallback already uses for the same reason. Anything the user starts inside that
            // window bumps the load token and wins — `stopLocalOnly` bumps it too, so a manual
            // Stop cancels the advance rather than being overridden by it. The failed position is
            // read when the timer fires, not captured now: removing or moving other rows inside the
            // window shifts `currentIndex` without bumping the token, and a captured index would
            // then skip a good track or land on the wrong neighbour.
            let token = deferredLocalTrackLoadToken
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                guard let self, self.deferredLocalTrackLoadToken == token,
                      self.state == .stopped else { return }
                self.advancePastFailedTrack(at: self.currentIndex, userRequest: userRequest)
            }
        }
    }

    /// Continue the queue past a track that could not be opened, rather than ending it.
    ///
    /// One unreadable file used to stop the player dead with the rest of the playlist still ahead
    /// of it — the whole-playlist symptom a single bad pair of entries produced.
    ///
    /// `userRequest` is the double-click that failed; when nothing is left to advance to, the queue
    /// ends on it and it is reported. An automatic advance passes none and ends silently.
    func advancePastFailedTrack(at failedIndex: Int, userRequest: UserPlayRequestFailure? = nil) {
        guard !playlist.isEmpty else { return }

        func endQueue() {
            consecutiveTrackLoadFailures = 0
            stopAfterQueueExhausted()
            if let userRequest {
                delegate?.audioEngineUserPlayRequestDidFail(userRequest.failure.track,
                                                            error: userRequest.failure.error,
                                                            fileIsMissing: userRequest.fileIsMissing)
            }
        }

        consecutiveTrackLoadFailures += 1
        guard consecutiveTrackLoadFailures < playlist.count else {
            NSLog("AudioEngine: %d consecutive load failures — ending queue rather than looping it",
                  consecutiveTrackLoadFailures)
            endQueue()
            return
        }

        let nextIndex: Int
        if shuffleEnabled {
            guard let peeked = peekNextShuffleIndexForPlayback() else {
                endQueue()
                return
            }
            nextIndex = peeked
        } else if failedIndex + 1 < playlist.count {
            nextIndex = failedIndex + 1
        } else if repeatEnabled {
            // Repeat-one over a file that will not open would retry the same failure forever, so a
            // failure always moves on; wrapping is the only thing repeat still means here.
            nextIndex = 0
        } else {
            endQueue()
            return
        }

        NSLog("AudioEngine: skipping unreadable track at index %d, advancing to %d", failedIndex, nextIndex)
        currentIndex = nextIndex
        advanceToLocalTrackAsync(at: nextIndex)
    }
    
    /// Stop playback completely when a track fails to load
    func stopPlaybackOnError() {
        playerNode.stop()
        resetLocalCrossfadeStateForDirectPlayback()
        audioFile = nil
        currentTrack = nil
        _currentTime = 0
        lastReportedTime = 0
        state = .stopped
        suspendedLocalPlaybackClockForSleep = false
        stopTimeUpdates()
    }
    
    /// Notify delegate and post notification when a track fails to load
    func notifyTrackLoadFailure(track: Track, error: Error, message: String) {
        DispatchQueue.main.async { [weak self] in
            self?.delegate?.audioEngineDidFailToLoadTrack(track, error: error)
            
            NotificationCenter.default.post(
                name: .audioTrackDidFailToLoad,
                object: self,
                userInfo: ["track": track, "error": error, "message": message]
            )
        }
    }
    
    private func loadStreamingTrack(_ track: Track) {
        NSLog("loadStreamingTrack: %@ - %@", track.artist ?? "Unknown", track.title)
        NSLog("  URL: %@", track.url.redacted)
        // Streaming does not use the local AVAudioEngine graph, so it is not gated on
        // local graph recovery. The local node calls below are safe on a graph awaiting
        // replacement: they only stop a node and remove a tap.
        
        // Stop local playback and REMOVE spectrum tap (streaming player has its own).
        // The reset also stops a finished or in-progress Sweet Fade's player and timer,
        // local or streaming, which would otherwise keep playing under the new stream.
        resetLocalCrossfadeStateForDirectPlayback()
        playerNode.stop()
        mixerNode.removeTap(onBus: 0)  // Critical: remove local spectrum tap
        audioFile = nil
        isStreamingPlayback = true
        streamingPlaybackConfirmed = false
        
        // Reset spectrum analyzer state when switching sources
        NotificationCenter.default.post(name: NSNotification.Name("ResetSpectrumState"), object: nil)
        
        // Set flag before starting new track - EOF callbacks from old track should be ignored
        isLoadingNewStreamingTrack = true
        
        // DON'T call stop() before play() - the AudioStreaming library handles this internally.
        // Calling stop() explicitly causes a race condition where the async stop callback
        // fires AFTER play(url:) is called, cancelling the newly queued track.
        
        // Create streaming player if needed
        if streamingPlayer == nil {
            streamingPlayer = StreamingAudioPlayer(
                eqConfiguration: activeEQConfiguration,
                profileNode: eqProfileController.makeStreamingNode(),
                pitchNode: tuningController.makeStreamingPitchNode(),
                soundEffectNodes: soundEffectsController.makeStreamingNodes(),
                wowNode: wmpWOWController.makeStreamingNode()
            )
            streamingPlayer?.rate = tuningController.rate
            streamingPlayer?.delegate = self
            routeStreamingPlayers()
            streamingPlayer?.spectrumNeeded = spectrumNeeded
            streamingPlayer?.waveformNeeded = waveformNeeded
            streamingPlayer?.stereoNeeded = stereoNeeded
            streamingPlayer?.fullStereoNeeded = fullStereoNeeded
            streamingPlayer?.magnitudesNeeded = magnitudesNeeded
            streamingPlayer?.beatsNeeded = beatsNeeded
        }
        streamingPlayer?.balance = balance

        // Sync EQ settings from main EQ to streaming player
        syncEQToStreamingPlayer()
        
        // Set volume
        streamingPlayer?.volume = volume
        
        currentTrack = track
        _currentTime = 0
        lastReportedTime = 0

        // Re-activate RadioManager if the URL belongs to a known station but radio isn't active.
        // This handles playlist replay and state-restore paths that bypass RadioManager.play(station:).
        RadioManager.shared.reactivateIfNeeded(for: track.url)

        // Increment generation
        playbackGeneration += 1

        // Start playback through the streaming player (routes through AVAudioEngine with EQ)
        streamingPlayer?.play(url: track.url)
        
        // Set state to playing immediately so play() doesn't try to reload
        state = .playing
        playbackStartDate = Date()
        suspendedLocalPlaybackClockForSleep = false
        startTimeUpdates()
        
        // Clear the loading flag after a brief delay to ensure EOF callback has passed
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            self?.isLoadingNewStreamingTrack = false
        }
        
        // Report track start to Plex
        PlexPlaybackReporter.shared.trackDidStart(track, at: 0)
        
        // Report track start to Subsonic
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

        // Queue the successor once AudioStreaming reports this track started (M103). Its startup
        // clears the library's queue, so a successor queued before that start was dropped.
        streamingPlayer?.runWhenStarted(track.url) { [weak self] in self?.scheduleNextTrackForGapless() }

        NSLog("  Created StreamingAudioPlayer, starting playback with EQ")
    }
    
    /// Sync EQ settings from the main engine's EQ to a streaming player's EQ
    /// - Parameter player: The streaming player to sync, or nil to sync to the primary streaming player
    func syncEQToStreamingPlayer(_ player: StreamingAudioPlayer? = nil) {
        let sp = player ?? streamingPlayer
        guard let targetPlayer = sp else { return }
        
        var bands: [Float] = []
        for i in 0..<activeEQConfiguration.bandCount {
            bands.append(eqNode.bands[i].gain)
        }
        
        targetPlayer.syncEQSettings(bands: bands, preamp: eqNode.globalGain, enabled: !eqNode.bypass)
    }
}
