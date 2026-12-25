import AppKit
import NullPlayerCore
import Foundation

/// A playlist as the queue knows it (`AudioEngine.queuePlaylist`), made by `LibraryPlayable.queuePlaylist`.
struct QueuePlaylist: Equatable {
    let name: String
    /// Unlike its name, no other playlist's: the source and its server, then the playlist's own id there.
    let id: String
}

extension AudioEngine {
    // MARK: - File Loading

    /// Replaces the queue's tracks. A replacement is not the queue it was, so it is no longer that playlist's;
    /// a caller that loaded a playlist sets `queuePlaylist` after this.
    func replaceQueue(with tracks: [Track]) {
        playlist.removeAll()
        playlist.append(contentsOf: tracks)
        queuePlaylist = nil
    }

    func loadFiles(_ urls: [URL]) {
        NSLog("loadFiles: %d URLs", urls.count)
        let tracks = importableTracks(urls)
        loadTracks(tracks)
        enrichPlaylistFormatsAsync(for: tracks.map(\.id))
    }

    /// The playlist's Add ▸: `loadFiles` on an empty queue, otherwise appends behind it and leaves
    /// the current track playing.
    func appendFiles(_ urls: [URL]) {
        // An empty queue loads, which replaces it and so drops its playlist; adding to it keeps that.
        guard !playlist.isEmpty else {
            let named = queuePlaylist
            loadFiles(urls)
            queuePlaylist = named
            return
        }
        let tracks = importableTracks(urls)
        appendTracks(tracks)
        enrichPlaylistFormatsAsync(for: tracks.map(\.id))
    }

    /// Lightweight tracks for the URLs that pass the quick existence-and-extension check; the rest
    /// are reported. Full format validation happens at playback time.
    private func importableTracks(_ urls: [URL]) -> [Track] {
        let validation = AudioFileValidator.quickValidate(urls: urls, includeVideo: true)
        if validation.hasInvalidFiles {
            AudioFileValidator.notifyInvalidFiles(validation.invalidFiles)
        }
        let tracks = validation.validURLs.compactMap { Track(lightweightURL: $0) }
        NSLog("importableTracks: %d tracks created (%d invalid)", tracks.count, validation.invalidFiles.count)
        return tracks
    }

    static func shouldStopRadioForIncomingTrack(
        isRadioActive: Bool,
        currentStationURL: URL?,
        incomingTrackURL: URL?
    ) -> Bool {
        guard isRadioActive else { return false }
        guard let stationURL = currentStationURL, let incomingTrackURL else { return true }
        return stationURL != incomingTrackURL
    }

    static func shouldReloadPlaybackPipelineForCurrentTrack(
        trackURL: URL,
        isStreamingPlayback: Bool,
        hasStreamingPlayer: Bool,
        hasLocalAudioFile: Bool,
        isStreamingPlaceholder: Bool = false
    ) -> Bool {
        let trackIsStreaming = isStreamingPlaceholder
            || trackURL.scheme == "http"
            || trackURL.scheme == "https"
        return (trackIsStreaming && (!isStreamingPlayback || !hasStreamingPlayer)) ||
            (!trackIsStreaming && (isStreamingPlayback || !hasLocalAudioFile))
    }

    static func shouldAttemptStreamingURLRefreshAfterError(
        track: Track?,
        isRadioActive: Bool,
        previouslyRetriedServiceIdentity: String?
    ) -> Bool {
        guard !isRadioActive,
              let track,
              !track.isStreamingPlaceholder,
              track.url.scheme == "http" || track.url.scheme == "https",
              let serviceIdentity = track.streamingServiceIdentity else {
            return false
        }
        return previouslyRetriedServiceIdentity != serviceIdentity
    }

    @discardableResult
    func stopRadioIfLoadingNonRadioContent(incomingTrackURL: URL?, context: String) -> Bool {
        let shouldStopRadio = Self.shouldStopRadioForIncomingTrack(
            isRadioActive: RadioManager.shared.isActive,
            currentStationURL: RadioManager.shared.currentStation?.url,
            incomingTrackURL: incomingTrackURL
        )

        if shouldStopRadio {
            NSLog("%@: stopping RadioManager (loading non-radio content)", context)
            RadioManager.shared.stop()
        }

        return RadioManager.shared.isActive && !shouldStopRadio
    }
    
    /// Load tracks with metadata (for Plex and other sources with pre-populated info)
    func loadTracks(_ tracks: [Track]) {
        NSLog("loadTracks: %d tracks, currentTrack=%@", tracks.count, currentTrack?.title ?? "nil")
        
        // Filter out missing local files (remote URLs pass through)
        var missingCount = 0
        let validTracks = tracks.filter { track in
            // Remote URLs (Plex/Subsonic streams) don't need file existence check
            if track.url.scheme == "http" || track.url.scheme == "https" {
                return true
            }
            // Local file - check existence
            if FileManager.default.fileExists(atPath: track.url.path) {
                return true
            }
            missingCount += 1
            return false
        }
        
        // Show single alert if any files were missing
        if missingCount > 0 {
            DispatchQueue.main.async {
                let alert = NSAlert()
                alert.messageText = "Files Not Found"
                alert.informativeText = missingCount == 1
                    ? "1 file could not be found and was skipped."
                    : "\(missingCount) files could not be found and were skipped."
                alert.alertStyle = .warning
                alert.runModal()
            }
        }
        
        NSLog("loadTracks: %d valid tracks (%d skipped)", validTracks.count, missingCount)
        
        let isRadioContent = stopRadioIfLoadingNonRadioContent(
            incomingTrackURL: validTracks.first?.url,
            context: "loadTracks"
        )
        
        // Check if we're currently casting - we want to keep the cast session active
        let wasCasting = isCastingActive
        
        // Stop current playback. While casting, keep the cast session; for radio content, skip
        // stop(), whose RadioManager.stop() would break radio tracking.
        if wasCasting || isRadioContent {
            stopLocalOnly()
        } else {
            stop()
        }
        isStreamingPlayback = false
        
        replaceQueue(with: validTracks)

        enrichPlaylistFormatsAsync(for: validTracks.map(\.id))

        if !validTracks.isEmpty {
            if shuffleEnabled {
                currentIndex = startShufflePlaybackCycle() ?? 0
            } else {
                currentIndex = 0
                invalidateShufflePlaybackStateAfterPlaylistMutation()
            }
            
            if wasCasting {
                // When casting, don't set up local playback - just set the track metadata
                // and cast to the active device
                let track = playlist[currentIndex]
                let isLocalFile = !track.isRadioStream && track.url.isFileURL
                
                // For local files, defer UI update until cast completes (prevents UI jumping during rapid clicks)
                // For streaming, update immediately since there's no async delay
                if !isLocalFile {
                    currentTrack = track
                }
                _currentTime = 0
                lastReportedTime = 0
                
                NSLog("loadTracks: casting is active, casting new track '%@' (local=%d)", track.title, isLocalFile ? 1 : 0)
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
                        NSLog("loadTracks: failed to cast new track: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
                        // Fall back to local playback if casting fails
                        await MainActor.run {
                            self.loadTrack(at: self.currentIndex)
                            self.play()
                        }
                    }
                }
            } else {
                // Normal local playback
                NSLog("loadTracks: loading track at index %d", currentIndex)
                loadTrack(at: currentIndex)
                // A failed load leaves `currentTrack` nil, and `play()` reads nil as "start the
                // playlist from the top" — which started an unrelated track under the error.
                if currentTrack != nil { play() }
            }
        } else {
            invalidateShufflePlaybackStateAfterPlaylistMutation()
        }
        
        playlistDidChange()
    }
    
    /// The context menu's Play Folder: audio only, like its Play File panel.
    func loadFolder(_ url: URL) {
        LocalFileDiscovery.discoverMediaURLsAsync(from: [url], includeVideo: false) { [weak self] urls in
            guard let self, !urls.isEmpty else { return }
            // loadFiles will call the delegate
            self.loadFiles(urls)
        }
    }

    /// Fills in what a lightweight import leaves out — duration, bitrate, sample rate and channels.
    /// Looks up each URL in the MediaLibrary in-memory index first (instant, no I/O).
    /// Falls back to AVAudioFile only for tracks not in the library — done off the main thread.
    private func enrichPlaylistFormatsAsync(for trackIDs: [UUID]) {
        guard !trackIDs.isEmpty else { return }
        let idsToEnrich = Set(trackIDs)

        // Snapshot tracks needing enrichment from the main actor.
        let snapshots: [(id: UUID, url: URL)] = playlist.compactMap { t in
            guard idsToEnrich.contains(t.id), t.lacksFormat, t.url.isFileURL else { return nil }
            return (id: t.id, url: t.url)
        }
        guard !snapshots.isEmpty else { return }

        // Try the MediaLibrary in-memory index first — O(1) per track, no disk I/O.
        var formats: [UUID: Track.Format] = [:]
        var needsFileIO: [(id: UUID, url: URL)] = []
        for item in snapshots {
            if let lib = MediaLibrary.shared.findTrack(byURL: item.url), lib.duration > 0,
               lib.bitrate != nil, lib.sampleRate != nil, lib.channels != nil {
                formats[item.id] = Track.Format(duration: lib.duration, bitrate: lib.bitrate,
                                                sampleRate: lib.sampleRate, channels: lib.channels)
            } else {
                needsFileIO.append(item)
            }
        }

        // Apply library hits immediately on the main thread.
        applyFormatUpdates(formats)

        // For anything not in the library, fall back to AVAudioFile on a background thread.
        guard !needsFileIO.isEmpty else { return }
        Task.detached(priority: .utility) { [weak self] in
            var fileFormats: [UUID: Track.Format] = [:]
            for item in needsFileIO {
                fileFormats[item.id] = await Track.Format.read(from: item.url)
            }
            guard !fileFormats.isEmpty else { return }
            // Snapshot before the actor hop: `MainActor.run`'s closure is @Sendable.
            let formatUpdates = fileFormats
            await MainActor.run { [weak self] in
                self?.applyFormatUpdates(formatUpdates)
            }
        }
    }

    /// Fills each unknown format field of the tracks whose UUIDs appear in `formats` — read from
    /// the file, or detected in the stream — in the playlist and on the playing track. Not a track
    /// change: the readouts redraw, and the BPM detector, the playlists' jump to the playing row,
    /// the artwork and Now Playing are left alone. Must be called on the main thread.
    func applyFormatUpdates(_ formats: [UUID: Track.Format]) {
        guard !formats.isEmpty else { return }
        var changed = false
        for (idx, track) in playlist.enumerated() {
            guard let format = formats[track.id] else { continue }
            let filled = track.filling(format)
            guard filled != track else { continue }
            playlist[idx] = filled
            changed = true
        }
        if let track = currentTrack, let format = formats[track.id] {
            let filled = track.filling(format)
            if filled != track {
                currentTrackStorage = filled
                delegate?.audioEngineDidChangeTrack(filled)
            }
        }
        // A reload here snapped every playlist back to the playing row each time a server stream
        // reported its format.
        if changed { playlistDidChange(rowsOnly: true) }
    }

    /// Puts each resolved track in the row of the placeholder whose ID it carries, wherever queue
    /// edits have moved that row. The queue is the same entries in the same order, so the playlists
    /// repaint and keep their scroll position and selection. A placeholder being resolved to play is
    /// left to that resolve, which loads it when it lands, and so is the current one: playing it gives
    /// it a fresh ID, which is what has its artwork loaded.
    func fillPlaceholders(_ resolved: [Track]) {
        let byID = Dictionary(resolved.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        var changed = false
        for (row, track) in playlist.enumerated() where track.isStreamingPlaceholder {
            guard track.id != currentTrack?.id, placeholderResolutionTasks[track.id] == nil,
                  let real = byID[track.id] else { continue }
            playlist[row] = real
            changed = true
        }
        guard changed else { return }
        clearCrossfadeDeclineLatch()
        playlistDidChange(rowsOnly: true)
    }

    /// Append tracks to the playlist without starting playback
    /// Used for restoring streaming tracks from saved state
    func appendTracks(_ tracks: [Track]) {
        guard !tracks.isEmpty else { return }
        playlist.append(contentsOf: tracks)
        invalidateShufflePlaybackStateAfterPlaylistMutation()
        playlistDidChange()
    }
    
    /// Set the playlist from pre-built Track objects without starting playback.
    /// Unlike setPlaylistFiles (which takes URLs), this accepts Track objects directly,
    /// preserving metadata and streaming IDs. Used by state restoration to maintain
    /// playlist ordering when mixing local and streaming tracks.
    func setPlaylistTracks(_ tracks: [Track]) {
        NSLog("setPlaylistTracks: %d tracks", tracks.count)
        replaceQueue(with: tracks)
        currentIndex = -1  // No track selected
        // Cancels a pending failed-track advance: it would read `-1` as the failed position and
        // start the new playlist's first track, which this call promises not to do.
        cancelPendingLocalLoad()
        invalidateShufflePlaybackStateAfterPlaylistMutation()
        playlistDidChange()
        enrichPlaylistFormatsAsync(for: tracks.map(\.id))
    }
    
    /// Select a track by index for display without loading or playing it.
    /// Used during state restoration when the real stream URL is pending an async fetch.
    func selectTrackForDisplay(at index: Int) {
        guard index >= 0 && index < playlist.count else { return }
        clearCrossfadeDeclineLatch()
        currentIndex = index
        currentTrack = playlist[index]
        state = .stopped
        _currentTime = 0
        lastReportedTime = 0
        delegate?.audioEngineDidChangeTrack(currentTrack)
    }

    /// Replace the track with `id` by `track`, at whatever row it holds now, without affecting
    /// playback. Returns that row, or nil when the track has left the queue. By ID, never by row:
    /// a resolve takes seconds, and a drag, Sort or Play Next meanwhile moves the row, so a row-keyed
    /// replace overwrote whatever track had moved in (M75). A restored queue's rows are filled in
    /// bulk by `fillPlaceholders` instead.
    @discardableResult
    func replaceTrack(id: UUID, with track: Track) -> Int? {
        guard let index = playlistRow(of: id) else { return nil }
        clearCrossfadeDeclineLatch()
        playlist[index] = track
        // A resolve or refresh gives the track a fresh ID; a queued successor or fade target that
        // held the old one follows the replacement, so its handoff still finds the row.
        if streamingGaplessSuccessorID == id { streamingGaplessSuccessorID = track.id }
        if crossfadeTargetID == id { crossfadeTargetID = track.id }
        playlistDidChange()
        return index
    }

    func resolvePlaceholderTrackAndOptionallyPlay(at index: Int, autoPlayOnSuccess: Bool) {
        guard index >= 0 && index < playlist.count else { return }
        let placeholder = playlist[index]
        guard placeholder.isStreamingPlaceholder else {
            if autoPlayOnSuccess {
                loadTrack(at: index)
                if state != .playing {
                    play()
                }
            }
            return
        }

        guard placeholder.isResolvableStreamingServiceTrack else {
            let message = "Cannot refresh streaming URL for \(placeholder.title)"
            let error = NSError(
                domain: "AudioEngine",
                code: 1001,
                userInfo: [NSLocalizedDescriptionKey: message]
            )
            notifyTrackLoadFailure(track: placeholder, error: error, message: message)
            return
        }

        if placeholderResolutionTasks[placeholder.id] != nil {
            NSLog("AudioEngine: placeholder resolve already in progress for '%@'", placeholder.title)
            return
        }

        NSLog("AudioEngine: resolving placeholder track '%@' at index %d", placeholder.title, index)
        let task = Task { [weak self] in
            guard let self else { return }
            let resolvedTrack = await StreamingTrackResolver.resolve(placeholder)

            await MainActor.run {
                self.placeholderResolutionTasks[placeholder.id] = nil
                // Still a placeholder in the queue: the restore's bulk fill keeps the ID, so the ID
                // alone does not say so. Edits since may have moved its row; `replaceTrack` finds it.
                guard self.playlist.first(where: { $0.id == placeholder.id })?.isStreamingPlaceholder == true else { return }

                guard let resolvedTrack else {
                    // The failure is shown in the readout of the track on screen; a placeholder a queue
                    // edit has moved behind the current track must not put its error there.
                    guard self.currentTrack?.id == placeholder.id else { return }
                    let message = "Cannot refresh streaming URL for \(placeholder.title)"
                    let error = NSError(
                        domain: "AudioEngine",
                        code: 1002,
                        userInfo: [NSLocalizedDescriptionKey: message]
                    )
                    self.notifyTrackLoadFailure(track: placeholder, error: error, message: message)
                    return
                }

                if let row = self.replaceTrack(id: placeholder.id, with: resolvedTrack), self.currentIndex == row {
                    self.loadTrack(at: row)
                    if autoPlayOnSuccess && self.state != .playing {
                        self.play()
                    }
                }
            }
        }

        placeholderResolutionTasks[placeholder.id] = task
    }
    
    /// Insert tracks immediately after the current position.
    /// If nothing is playing (currentIndex == -1), inserts at index 0.
    /// Starts playback if playlist was empty and startPlaybackIfEmpty is true.
    func insertTracksAfterCurrent(_ tracks: [Track], startPlaybackIfEmpty: Bool = true) {
        guard !tracks.isEmpty else { return }
        
        // When casting local files, block rapid clicks - only accept if not already casting
        if isCastingActive && CastManager.shared.isLocalFileCastInProgress() {
            NSLog("AudioEngine: insertTracksAfterCurrent() blocked - local file cast in progress")
            return
        }
        
        let wasEmpty = playlist.isEmpty
        let insertIndex = currentIndex >= 0 ? currentIndex + 1 : 0
        
        // Insert tracks at the calculated position
        playlist.insert(contentsOf: tracks, at: insertIndex)
        invalidateShufflePlaybackStateAfterPlaylistMutation()
        
        // No need to adjust currentIndex - we're inserting AFTER current
        
        // Start playback if playlist was empty
        if wasEmpty && startPlaybackIfEmpty {
            if shuffleEnabled {
                let insertedIndices = Array(insertIndex..<(insertIndex + tracks.count))
                currentIndex = startShufflePlaybackCycle(preferredIndices: insertedIndices) ?? 0
            } else {
                currentIndex = 0
                alignShufflePlaybackPositionForSelectedTrack(currentIndex)
            }
            
            // Check if we're currently casting
            let wasCasting = isCastingActive
            
            if wasCasting {
                // When casting, don't set up local playback - just update track metadata and cast
                let track = playlist[currentIndex]
                let isLocalFile = !track.isRadioStream && track.url.isFileURL
                
                // For local files, defer UI update until cast completes (prevents UI jumping during rapid clicks)
                // For streaming, update immediately since there's no async delay
                if !isLocalFile {
                    currentTrack = track
                }
                _currentTime = 0
                lastReportedTime = 0
                
                NSLog("insertTracksAfterCurrent: casting is active, casting track at index %d (local=%d)", currentIndex, isLocalFile ? 1 : 0)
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
                        NSLog("insertTracksAfterCurrent: failed to cast track: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
                        // Fall back to local playback if casting fails
                        await MainActor.run {
                            self.loadTrack(at: self.currentIndex)
                            self.play()
                        }
                    }
                }
            } else {
                loadTrack(at: currentIndex)
                // A failed load leaves `currentTrack` nil; see `playNow`.
                if currentTrack != nil { play() }
            }
        }
        
        playlistDidChange()
    }
    
    /// Insert tracks after current position and immediately play the first inserted track.
    /// This is the "Play Now" / "Jump the Line" behavior - adds to queue and starts playing immediately.
    func playNow(_ tracks: [Track]) {
        guard !tracks.isEmpty else { return }
        
        // When casting local files, block rapid clicks - only accept if not already casting
        if isCastingActive && CastManager.shared.isLocalFileCastInProgress() {
            NSLog("AudioEngine: playNow() blocked - local file cast in progress")
            return
        }

        _ = stopRadioIfLoadingNonRadioContent(
            incomingTrackURL: tracks.first?.url,
            context: "playNow"
        )
        
        let previousIndex = currentIndex
        let insertIndex = currentIndex >= 0 ? currentIndex + 1 : 0
        let insertedRange = insertIndex..<(insertIndex + tracks.count)
        
        // Insert tracks at the calculated position
        playlist.insert(contentsOf: tracks, at: insertIndex)
        
        // Jump to and play the first inserted track
        if shuffleEnabled {
            let insertedIndices = Array(insertedRange)
            currentIndex = startShufflePlaybackCycle(preferredIndices: insertedIndices) ?? insertIndex
        } else {
            currentIndex = insertIndex
            alignShufflePlaybackPositionForSelectedTrack(insertIndex)
        }
        
        // Check if we're currently casting
        let wasCasting = isCastingActive
        
        if wasCasting {
            // When casting, don't set up local playback - just update track metadata and cast
            let track = playlist[currentIndex]
            let isLocalFile = !track.isRadioStream && track.url.isFileURL
            
            // For local files, defer UI update until cast completes (prevents UI jumping during rapid clicks)
            // For streaming, update immediately since there's no async delay
            if !isLocalFile {
                currentTrack = track
            }
            _currentTime = 0
            lastReportedTime = 0
            
            NSLog("playNow: casting is active, casting track at index %d (local=%d)", currentIndex, isLocalFile ? 1 : 0)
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
                    NSLog("playNow: failed to cast track: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
                    // Fall back to local playback if casting fails
                    await MainActor.run {
                        self.loadTrack(at: self.currentIndex)
                        self.play()
                    }
                }
            }
        } else {
            startPlayNowLocally(PlayNowRequest(insertedRange: insertedRange,
                                               insertedTrackIDs: tracks.map(\.id),
                                               startIndex: currentIndex,
                                               previousIndex: previousIndex))
        }
        
        playlistDidChange()
    }

    func startPlayNowLocally(_ request: PlayNowRequest) {
        // The graph is still settling after a cast. Hold the whole Play Now: `loadTrack` would
        // hold it as a load only, and a `play()` for the track loaded before the cast would then
        // overwrite that, so recovery resumed the old track.
        if AudioEngine.playbackUsesLocalAudioGraph(playlist[request.startIndex]),
           !rebuildAudioGraphIfDeferredAfterCast() {
            NSLog("playNow: audio graph not ready after cast — holding Play Now for index %d", request.startIndex)
            deferPlaybackIntentUntilAudioGraphReady(.playNow(request))
            return
        }

        currentIndex = request.startIndex
        // A bad file is skipped only as far as the last inserted track: past it lies the queue
        // the user already had, and starting that would play something they did not ask for.
        loadTrack(at: currentIndex, intent: .playing,
                  transport: .init(lastSkippable: request.insertedRange.upperBound - 1, playNow: request))
    }

    /// Nothing the Play Now inserted could play, so the request is taken back out of the queue:
    /// left in, every retried double-click on a missing file added another dead copy of it.
    func withdrawPlayNow(_ request: PlayNowRequest, failure: TrackLoadFailure, fileIsMissing: Bool) {
        playlist.removeSubrange(request.insertedRange)
        currentIndex = request.previousIndex
        invalidateShufflePlaybackStateAfterPlaylistMutation()
        // An asynchronous failure arrives after the Play Now's own `playlistDidChange`.
        playlistDidChange()
        delegate?.audioEngineUserPlayRequestDidFail(failure.track, error: failure.error, fileIsMissing: fileIsMissing)
    }

    /// A Play Now film that failed in the video window, after `startPlayNowLocally` returned:
    /// carried on as that function's own skip would — to the next inserted track and never past
    /// the last, into the queue the user already had — or the request is taken back out.
    func continuePlayNow(_ request: PlayNowRequest, pastFailedFilm failure: TrackLoadFailure,
                                 fileIsMissing: Bool, folderIsPresent: Bool) {
        guard request.isInPlace(in: playlist), request.insertedRange.contains(currentIndex),
              playlist[currentIndex].id == failure.track.id else {
            // Edited while the film opened, so the bound no longer points at its tracks: fail it as
            // a plain row, as a held Play Now is played as a plain Play.
            handleLocalTrackLoadFailure(track: failure.track, error: failure.error, advanceToNextTrack: folderIsPresent)
            return
        }
        let nextIndex = currentIndex + 1
        handleLocalTrackLoadFailure(track: failure.track, error: failure.error)
        if folderIsPresent && nextIndex < request.insertedRange.upperBound {
            startPlayNowLocally(PlayNowRequest(insertedRange: request.insertedRange,
                                               insertedTrackIDs: request.insertedTrackIDs,
                                               startIndex: nextIndex,
                                               previousIndex: request.previousIndex))
        } else {
            withdrawPlayNow(request, failure: failure, fileIsMissing: fileIsMissing)
        }
        playlistDidChange()
    }
    
    /// Set the playlist files without starting playback (for state restoration)
    /// This clears the existing playlist and populates it with the given files,
    /// but does NOT load or play any track.
    func setPlaylistFiles(_ urls: [URL]) {
        NSLog("setPlaylistFiles: %d URLs", urls.count)
        
        // Filter out missing local files (remote URLs pass through)
        var missingCount = 0
        let validURLs = urls.filter { url in
            // Remote URLs (Plex/Subsonic streams) don't need file existence check
            if url.scheme == "http" || url.scheme == "https" {
                return true
            }
            // Local file - check existence
            if FileManager.default.fileExists(atPath: url.path) {
                return true
            }
            missingCount += 1
            return false
        }
        
        NSLog("setPlaylistFiles: %d valid URLs (%d missing)", validURLs.count, missingCount)
        
        let tracks = validURLs.compactMap { Track(lightweightURL: $0) }

        // Clear and set playlist without loading or playing
        replaceQueue(with: tracks)
        currentIndex = -1  // No track selected
        // Cancels a pending failed-track advance: it would read `-1` as the failed position and
        // start the new playlist's first track, which this call promises not to do.
        cancelPendingLocalLoad()
        invalidateShufflePlaybackStateAfterPlaylistMutation()

        playlistDidChange()
        enrichPlaylistFormatsAsync(for: tracks.map(\.id))
    }
}
