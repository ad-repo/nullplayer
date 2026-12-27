import NullPlayerCore
import Foundation

extension AudioEngine {
    // MARK: - Playlist Management
    
    func clearPlaylist() {
        NSLog("clearPlaylist: isStreamingPlayback=%d", isStreamingPlayback)
        clearCrossfadeDeclineLatch()
        placeholderResolutionTasks.values.forEach { $0.cancel() }
        placeholderResolutionTasks.removeAll()
        staleStreamingRefreshRetriedServiceIdentity = nil
        stop()
        isStreamingPlayback = false
        replaceQueue(with: [])
        currentIndex = -1
        currentTrack = nil
        audioFile = nil
        
        // Stop Plex playback tracking
        PlexPlaybackReporter.shared.stopTracking()
        
        // Stop Subsonic playback tracking
        SubsonicPlaybackReporter.shared.trackStopped()
        
        // Report stop to Jellyfin
        JellyfinPlaybackReporter.shared.trackStopped()

        // Report stop to Emby
        EmbyPlaybackReporter.shared.trackStopped()

        NSLog("clearPlaylist: done, playlist count=%d", playlist.count)
        clearShufflePlaybackState()
        playlistDidChange()
    }

    /// Helper to expand a .cue file or detect a sibling .cue next to an audio file.
    /// Returns an array of virtual tracks if expansion succeeds, or nil if no cue is found/applicable.
    /// - Parameter url: The URL to process (either a .cue file or an audio file with sibling .cue)
    /// - Returns: Expanded cue tracks if a .cue is found and parses, otherwise nil
    static func tracksForCueOrSibling(url: URL) -> [Track]? {
        let ext = url.pathExtension.lowercased()

        // If the URL is a .cue file, try to parse it directly
        if ext == "cue" {
            do {
                let cue = try CueSheet.parse(from: url)
                return CueSheet.expandToTracks(cue: cue, cueFileURL: url)
            } catch {
                NSLog("AudioEngine: Failed to parse .cue file '%@': %@", url.lastPathComponent, error.localizedDescription.redactingSensitiveURLQueryItems)
                return nil
            }
        }

        // If the URL is an audio file, check for a sibling .cue
        if let siblingCueURL = CueSheet.siblingCue(for: url) {
            do {
                let cue = try CueSheet.parse(from: siblingCueURL)
                // The opened audio file IS the backing for a sibling cue — use it directly
                // rather than the cue's FILE line, which may be stale or a leftover
                // placeholder pointing at a nonexistent file.
                return CueSheet.expandToTracks(cue: cue, cueFileURL: siblingCueURL, backingOverride: url)
            } catch {
                NSLog("AudioEngine: Failed to parse sibling .cue for '%@': %@", url.lastPathComponent, error.localizedDescription.redactingSensitiveURLQueryItems)
                return nil
            }
        }

        return nil
    }

    func removeTrack(at index: Int) {
        guard index >= 0 && index < playlist.count else { return }
        
        playlist.remove(at: index)
        
        if index == currentIndex {
            stop()
            currentTrack = nil
            audioFile = nil
            if !playlist.isEmpty {
                currentIndex = min(index, playlist.count - 1)
                invalidateShufflePlaybackStateAfterPlaylistMutation()
                loadTrack(at: currentIndex)
            } else {
                currentIndex = -1
                clearShufflePlaybackState()
            }
        } else if index < currentIndex {
            currentIndex -= 1
            invalidateShufflePlaybackStateAfterPlaylistMutation()
        } else {
            invalidateShufflePlaybackStateAfterPlaylistMutation()
        }
        
        playlistDidChange()
    }
    
    /// A skin script's move of one row (`.wal` `PlEdit.moveTo`, `.wmz` `movePlaylistItem`). Unlike
    /// a drag, a destination outside the queue is refused rather than clamped.
    func moveTrack(from sourceIndex: Int, to destinationIndex: Int) {
        guard playlist.indices.contains(sourceIndex), playlist.indices.contains(destinationIndex) else { return }
        moveTracks([sourceIndex], by: destinationIndex - sourceIndex)
    }
    
    func playTrack(at index: Int) {
        // Cancel any in-progress crossfade
        cancelCrossfade()
        
        guard index >= 0 && index < playlist.count else {
            NSLog("playTrack: invalid index %d (playlist count: %d)", index, playlist.count)
            return
        }
        
        // When casting local files, block rapid clicks - only accept if not already casting
        if isAudioCastRoutingActive && CastManager.shared.isLocalFileCastInProgress() {
            NSLog("AudioEngine: playTrack() blocked - local file cast in progress (sessionState=%@)",
                  String(describing: CastManager.shared.activeSession?.state))
            return
        }
        
        // Without a current row a new playlist was opened, and `castNewTrack` then stops the player.
        if currentIndex >= 0, isAudioCastRoutingActive, CastManager.shared.isCastingToPlexPlayer,
           !CastManager.shared.canCast(playlist[index]) {
            CastManager.shared.postError(.notOnPlex)
            return
        }

        NSLog("playTrack: playing track at index %d — isCastingActive=%d isVideoCastingActive=%d currentCast=%@",
              index, isCastingActive ? 1 : 0, isVideoCastingActive ? 1 : 0,
              String(describing: CastManager.shared.currentCast))

        // Use isAnyCastingActive so video-cast→audio-track routes through castNewTrack
        // (isCastingActive misses the .loaded phase where state != .casting yet)
        let wasCasting = isAnyCastingActive
        if wasCasting && !isCastingActive && CastManager.shared.currentCast == .audio {
            NSLog("AudioEngine: playTrack() routing through loaded audio cast session")
        }

        if !wasCasting, AudioEngine.playbackUsesLocalAudioGraph(playlist[index]) {
            guard rebuildAudioGraphIfDeferredAfterCast() else {
                deferPlaybackIntentUntilAudioGraphReady(.playTrack(trackID: playlist[index].id, row: index))
                return
            }
        }
        
        currentIndex = index
        if shuffleEnabled {
            anchorShufflePlaybackOrder(at: index)
        } else {
            alignShufflePlaybackPositionForSelectedTrack(index)
        }
        staleStreamingRefreshRetriedServiceIdentity = nil
        let track = playlist[index]

        if track.isStreamingPlaceholder {
            loadTrack(at: index)
            resolvePlaceholderTrackAndOptionallyPlay(at: index, autoPlayOnSuccess: true)
            return
        }
        
        if wasCasting {
            // When casting, don't set up local playback - just update track metadata and cast
            let isLocalFile = !track.isRadioStream && track.url.isFileURL
            
            // For local files, defer UI update until cast completes (prevents UI jumping during rapid clicks)
            // For streaming, update immediately since there's no async delay
            if !isLocalFile {
                currentTrack = track
            }
            _currentTime = 0
            lastReportedTime = 0
            
            NSLog("playTrack: casting is active, casting track at index %d (local=%d)", index, isLocalFile ? 1 : 0)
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
                    NSLog("playTrack: failed to cast track: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
                    // Fall back to local playback if casting fails
                    await MainActor.run {
                        self.loadTrack(at: index)
                        self.play()
                    }
                }
            }
        } else {
            _ = stopRadioIfLoadingNonRadioContent(
                incomingTrackURL: track.url,
                context: "playTrack"
            )

            let isDirectLocalAudio = track.url.isFileURL && track.mediaType != .video
            if isDirectLocalAudio {
                loadLocalTrackForImmediatePlayback(track, at: index, userInitiated: true)
            } else {
                loadTrack(at: index)
                play()
            }
        }
    }
    
    // MARK: - Playlist Sorting
    
    /// Sort criteria for playlist
    enum SortCriteria {
        case title
        case filename
        case path
        case duration
        case artist
        case album
    }
    
    /// Sort the playlist by the specified criteria
    func sortPlaylist(by criteria: SortCriteria, ascending: Bool = true) {
        reorderPlaylist { tracks in
            tracks.sort { track1, track2 in
                let comparison: ComparisonResult
            
                switch criteria {
                case .title:
                    comparison = track1.displayTitle.localizedCaseInsensitiveCompare(track2.displayTitle)
                case .filename:
                    comparison = track1.url.lastPathComponent.localizedCaseInsensitiveCompare(track2.url.lastPathComponent)
                case .path:
                    comparison = track1.url.path.localizedCaseInsensitiveCompare(track2.url.path)
                case .duration:
                    let d1 = track1.duration ?? 0
                    let d2 = track2.duration ?? 0
                    comparison = d1 < d2 ? .orderedAscending : (d1 > d2 ? .orderedDescending : .orderedSame)
                case .artist:
                    let a1 = track1.artist ?? ""
                    let a2 = track2.artist ?? ""
                    comparison = a1.localizedCaseInsensitiveCompare(a2)
                case .album:
                    let a1 = track1.album ?? ""
                    let a2 = track2.album ?? ""
                    comparison = a1.localizedCaseInsensitiveCompare(a2)
                }
            
                return ascending ? comparison == .orderedAscending : comparison == .orderedDescending
            }
        }
    }
    
    /// Shuffle the playlist (randomize order)
    func shufflePlaylist() {
        reorderPlaylist { $0.shuffle() }
    }
    
    /// Reverse the playlist order
    func reversePlaylist() {
        reorderPlaylist { $0.reverse() }
    }

    /// Shift the rows at `indices` by `offset`, keeping their order and the gaps between them, as a
    /// playlist drag moves its selection (M69). The offset is clamped so no row leaves the queue.
    /// Returns the rows' new indices. The current index and the shuffle order are carried through
    /// the move rather than rebuilt, so a drag that crosses many rows leaves the upcoming shuffle
    /// order as it was, but for the albums the move joins or parts under Shuffle by Album.
    @discardableResult
    func moveTracks(_ indices: Set<Int>, by offset: Int) -> Set<Int> {
        let moving = indices.filter { playlist.indices.contains($0) }
        guard let first = moving.min(), let last = moving.max() else { return [] }
        let shift = min(max(offset, -first), playlist.count - 1 - last)
        guard shift != 0 else { return moving }
        let order = Self.shiftedOrder(count: playlist.count, moving: moving, by: shift)
        var newIndex = order
        for (new, old) in order.enumerated() { newIndex[old] = new }
        let remap = { (index: Int) in newIndex.indices.contains(index) ? newIndex[index] : index }

        playlist = order.map { playlist[$0] }
        currentIndex = remap(currentIndex)
        if isValidShuffleOrder(shufflePlaybackOrder, count: playlist.count) {
            shufflePlaybackOrder = keepingAlbumsWhole(shufflePlaybackOrder.map(remap))
            pendingRepeatShuffleOrder = pendingRepeatShuffleOrder.map { keepingAlbumsWhole($0.map(remap)) }
            ensureShufflePlaybackOrderAligned(anchoredAt: currentIndex)
            // The next round was drawn to follow this one's last album. It goes when the move leaves another
            // album last, or puts the current one first in it; else it stays, its first song may be scheduled.
            if let next = pendingRepeatShuffleOrder?.first,
               !upcomingIndices.isEmpty || shuffleRun(around: next).contains(currentIndex) {
                pendingRepeatShuffleOrder = nil
            }
            clearCrossfadeDeclineLatch()
        } else {
            invalidateShufflePlaybackStateAfterPlaylistMutation()
        }
        playlistDidChange()
        return Set(moving.map { $0 + shift })
    }

    /// The playlist order after the rows at `moving` move `shift` slots on: `order[new]` is the
    /// row's old index. The other rows fill the remaining slots in their own order, and there are
    /// exactly as many of them as empty slots, so the iterator never runs dry.
    static func shiftedOrder(count: Int, moving: Set<Int>, by shift: Int) -> [Int] {
        var slots = [Int?](repeating: nil, count: count)
        for index in moving { slots[index + shift] = index }
        var rest = (0..<count).filter { !moving.contains($0) }.makeIterator()
        return slots.map { $0 ?? rest.next()! }
    }

    /// Reorder the queue, keeping `currentIndex` on the entry that was playing. Matched by
    /// `Track.id`, never by URL: every track of a cue sheet shares its file's URL, so a URL match put
    /// the current index on the sheet's first row after a Reverse while the same track played on.
    private func reorderPlaylist(_ reorder: (inout [Track]) -> Void) {
        let currentID = playlist.indices.contains(currentIndex) ? playlist[currentIndex].id : nil
        reorder(&playlist)
        if let currentID {
            currentIndex = playlist.firstIndex { $0.id == currentID } ?? -1
        }
        invalidateShufflePlaybackStateAfterPlaylistMutation()
        playlistDidChange()
    }

#if DEBUG
    func debugStartShuffleCycleForTesting(at index: Int) {
        guard index >= 0 && index < playlist.count else { return }
        currentIndex = index
        currentTrack = playlist[index]
        rebuildShufflePlaybackOrder(anchoredAt: index)
    }

    func debugStartPreferredShuffleCycleForTesting(_ indices: [Int]) -> Int? {
        let selectedIndex = startShufflePlaybackCycle(preferredIndices: indices)
        if let selectedIndex {
            currentIndex = selectedIndex
            currentTrack = playlist[selectedIndex]
        }
        return selectedIndex
    }

    func debugSelectTrackForShuffleTesting(_ index: Int) {
        guard index >= 0 && index < playlist.count else { return }
        currentIndex = index
        currentTrack = playlist[index]
        if shuffleEnabled {
            anchorShufflePlaybackOrder(at: index)
        } else {
            alignShufflePlaybackPositionForSelectedTrack(index)
        }
    }

    func debugPeekNextShuffleIndexForPlayback() -> Int? {
        peekNextShuffleIndexForPlayback()
    }

    func debugAdvanceShuffleIndexForPlayback() -> Int? {
        guard let nextIndex = nextShuffleIndexForPlaybackAdvance() else { return nil }
        currentIndex = nextIndex
        currentTrack = playlist[nextIndex]
        return nextIndex
    }
#endif
}
