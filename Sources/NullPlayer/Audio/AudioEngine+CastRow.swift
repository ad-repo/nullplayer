import Foundation

/// Casting a row of the queue: every queue move that reaches a cast device ends here.
extension AudioEngine {
    /// Where the queue stood before a move, to go back to when nothing could be cast.
    struct QueuePosition {
        let index: Int
        let track: Track?
        let shuffle: ShufflePlaybackStateSnapshot
    }

    var queuePosition: QueuePosition {
        QueuePosition(index: currentIndex, track: currentTrack, shuffle: captureShufflePlaybackState())
    }

    /// The device took `track`, the row the cast settled on: it becomes the current track before the start of
    /// its playback is reported. A stream already is, from `castCurrentRow`, and each set is announced.
    func publishCastRow(_ track: Track) {
        if track.url.isFileURL || currentTrack?.id != track.id { currentTrack = track }
    }

    func restoreQueuePosition(_ position: QueuePosition) {
        currentIndex = position.index
        currentTrack = position.track
        restoreShufflePlaybackState(position.shuffle)
    }

    /// How a row the device cannot play is passed over.
    enum CastPassOver {
        /// On to the end of the queue, as playback advances by itself.
        case advance
        /// As the Next and Previous buttons move, round the ends, but not back to the row they left.
        case step(forward: Bool, from: Int)
        /// As `advance`, but only through the rows of a Play Now: the others are the queue the user had.
        case within(Range<Int>)
    }

    /// Casts the row at `currentIndex`, or the first one after it the device can play, and makes that row
    /// the current track. `onEnd` gets the error when nothing was cast; the queue is the caller's to put back.
    /// `caller` names the call site in the log.
    func castCurrentRow(_ caller: String, passingOver: CastPassOver = .advance,
                        onEnd: @escaping @MainActor (Error?) async -> Void) {
        let track = playlist[currentIndex]
        // For local files, defer UI update until cast completes (prevents UI jumping during rapid clicks)
        // For streaming, update immediately since there's no async delay
        let isLocalFile = !track.isRadioStream && track.url.isFileURL
        if !isLocalFile { currentTrack = track }

        Task { @MainActor in
            do {
                let cast = try await CastManager.shared.castNewTrack(
                    track, nextRow: passingOverRows(passingOver, on: CastManager.shared.activeSession?.device))
                // Audio is published as it starts (`publishCastRow`); only a video is published here, after it returns.
                if let cast, cast.mediaType == .video, self.currentTrack?.id != cast.id { self.currentTrack = cast }
                await onEnd(nil)
            } catch {
                NSLog("AudioEngine: %@ cast failed: %@", caller, error.localizedDescription.redactingSensitiveURLQueryItems)
                await onEnd(error)
            }
        }
    }

    /// `castCurrentRow` for a row the user asked for. `previous` is the queue as it stood before the move.
    /// When the device can play none of the rows, the queue goes back to `previous` (or, with no `previous`
    /// because the queue was replaced, to no track selected) and the track that is heard plays on, with the
    /// error shown; nothing plays here, because a refusal is not a failed cast. Nor does it when the device
    /// did not take the song but keeps what it had (`songNotTaken`). Any other failure goes back to
    /// `previous`, or with `playsLocally` plays the row at `currentIndex` here.
    func castRequestedRow(_ caller: String, passingOver: CastPassOver = .advance,
                          previous: QueuePosition?, playsLocally: Bool = false) {
        let heard = currentTrack
        castCurrentRow(caller, passingOver: passingOver) { error in
            guard let error else { return }
            if let refusal = error as? CastError, case .nothingPlayable = refusal {
                if let previous {
                    self.restoreQueuePosition(previous)
                } else {
                    self.currentIndex = -1
                    self.currentTrack = heard
                    // A load of the queue stopped the clock for the replacement; the heard track still plays.
                    if self.isCastingActive { self.startTimeUpdates() }
                }
                CastManager.shared.postError(refusal)
            } else if let failure = error as? CastError, case .songNotTaken(_, let playing) = failure {
                self.songWasNotTaken(playing: playing, previous: previous)
                CastManager.shared.postError(failure)
            } else if playsLocally {
                self.loadTrack(at: self.currentIndex)
                self.play()
            } else if let previous {
                self.restoreQueuePosition(previous)
            }
        }
    }

    /// Puts the queue on the song the device plays on with. `previous` can be on another one, picked just
    /// before and not taken either. With nothing `playing` the row asked for stays, for Play to try again.
    private func songWasNotTaken(playing: Track?, previous: QueuePosition?) {
        if let playing {
            let row = playlist.firstIndex { $0.id == playing.id }
            currentIndex = row ?? -1
            currentTrack = row.map { playlist[$0] } ?? playing
            if let previous { restoreShufflePlaybackState(previous.shuffle) }
            if let row { alignShufflePlaybackPositionForSelectedTrack(row) }
        } else if playlist.indices.contains(currentIndex) {
            currentTrack = playlist[currentIndex]
        }
        // A load of the queue stopped the clock.
        if isCastingActive { startTimeUpdates() }
    }

    /// What `castCurrentTrack` casts: `track`, the current row, or the first one after it that `device` can
    /// play. That row becomes the current track; when there is none the queue stays where it was.
    func playableCurrentRow(_ track: Track, on device: CastDevice) async throws -> Track {
        let previous = await MainActor.run { queuePosition }
        do {
            // Nothing supersedes a first cast, so nil cannot come back.
            let playable = try await CastManager.shared.playableRow(
                from: track, on: device, isCurrent: { true }, nextRow: passingOverRows(.advance, on: device)) ?? track
            if playable.id != track.id { await MainActor.run { currentTrack = playable } }
            return playable
        } catch {
            await MainActor.run { restoreQueuePosition(previous) }
            throw error
        }
    }

    /// The `nextRow` for `CastManager.playableRow`: moves the queue past each refused row in `passingOver`,
    /// and gives the row it lands on. Nil once every row in the queue has been refused. Only the first is
    /// shown as a failed load: an unmounted volume refuses every row on it.
    func passingOverRows(_ passingOver: CastPassOver, on device: CastDevice?) -> @MainActor (Track, CastError) -> Track? {
        var refused = 0
        // A Plex player refuses most of a mixed playlist, and a repeating shuffle can have the rest of one
        // round and all of the next to look through.
        let rounds = device?.type == .plexPlayer ? 2 : 1
        return { row, reason in
            if refused == 0 { self.notifyTrackLoadFailure(track: row, error: reason, message: reason.localizedDescription) }
            refused += 1
            return refused < rounds * self.playlist.count ? self.rowAfterRefused(passingOver) : nil
        }
    }

    /// Moves the queue on from a refused row; nil when there is nowhere left to go.
    func rowAfterRefused(_ passOver: CastPassOver) -> Track? {
        guard playlist.indices.contains(currentIndex) else { return nil }
        switch passOver {
        case .advance:
            guard let index = playbackAdvanceIndex() ?? restartCastQueue() else { return nil }
            currentIndex = index
        case .step(let forward, let start):
            guard let index = forward ? nextQueueIndex(from: currentIndex) : previousQueueIndex(from: currentIndex),
                  index != start else { return nil }
            moveQueue(to: index, forward: forward)
        case .within(let rows):
            // Under shuffle the rows of a Play Now come first in the order.
            guard let index = playbackAdvanceIndex(), rows.contains(index) else { return nil }
            currentIndex = index
        }
        return playlist[currentIndex]
    }

    /// The row a cast goes to when the current one ends: the same one under Repeat without shuffle. With no
    /// row selected (a load the device refused, a cleared queue filled again) it starts at the top.
    func castIndexAfterFinish() -> Int? {
        if repeatEnabled, !shuffleEnabled, playlist.indices.contains(currentIndex) { return currentIndex }
        return playbackAdvanceIndex() ?? restartCastQueue()
    }

    /// The row playback goes to when the current one ends, or nil at the end of the queue. Under shuffle
    /// this moves the shuffle on.
    func playbackAdvanceIndex() -> Int? {
        if shuffleEnabled { return nextShuffleIndexForPlaybackAdvance() }
        return currentIndex + 1 < playlist.count ? currentIndex + 1 : nil
    }

    /// The row a cast goes to once the queue has run out, under `repeatsCastQueue`: the top of the queue, or a
    /// new shuffle round. Called only where the cast really advances, since a new round resets the order.
    func restartCastQueue() -> Int? {
        guard repeatsCastQueue, !playlist.isEmpty else { return nil }
        return shuffleEnabled ? startShufflePlaybackCycle() : 0
    }
}
