import Foundation

/// Casting to another Plex player (Plexamp, Caldera). Unlike other cast devices it is given the
/// upcoming tracks too and goes from one to the next by itself, so the engine follows it.
extension CastManager {
    private static let plexPlayerCastKey = "ongoingPlexPlayerCast"

    /// The players found, with the one being cast to even when it missed the last search.
    var plexPlayerDevices: [CastDevice] {
        let found = plexPlayerManager.discovery.devices
        guard let active = plexPlayerManager.activeSession?.device, !found.contains(active) else { return found }
        return [active] + found
    }

    var isCastingToPlexPlayer: Bool { activeSession?.device.type == .plexPlayer }

    /// Whether the engine has to notice the end of the track being cast by its own clock. A Plex
    /// player goes on to the next one by itself, unless an edit, shuffle or repeat has changed what
    /// comes next.
    var castTrackEndIsPredicted: Bool {
        guard isCastingToPlexPlayer else { return true }
        guard plexPlayerManager.clockIsFresh else { return false }
        guard let next = plexPlayerManager.queue?.next else { return true }
        let engine = resolvedAudioEngine
        return engine.upcomingIndices.lazy.map { engine.playlist[$0] }.first { PlexCastQueue($0) != nil }?.id != next.trackID
    }

    /// `track` and what the engine would play after it, for a Plex player.
    @MainActor
    func plexPlayerMetadata(for track: Track) throws -> CastMetadata {
        let engine = resolvedAudioEngine
        // By the row, as `track` is not the current one until the player has it.
        let isCurrentRow = engine.playlist.indices.contains(engine.currentIndex) && engine.playlist[engine.currentIndex].id == track.id
        let upcoming = isCurrentRow ? engine.upcomingIndices.lazy.map { engine.playlist[$0] } : nil
        guard let queue = PlexCastQueue(track, upcoming: upcoming.map { Array($0.prefix(PlexCastQueue.limit)) } ?? []) else {
            throw CastError.notOnPlex
        }
        return plexPlayerMetadata(for: track, queue: queue)
    }

    private func plexPlayerMetadata(for track: Track, queue: PlexCastQueue) -> CastMetadata {
        CastMetadata(title: track.title, artist: track.artist, album: track.album,
                     artworkURL: castArtworkURL(for: track), duration: track.duration, plexQueue: queue)
    }

    /// `castNewTrack` for a Plex player, inside its serialized operation. False when a newer request took over.
    @MainActor
    func castNewTrackToPlexPlayer(_ track: Track, generation: Int) async throws -> Bool {
        do {
            try await plexPlayerManager.cast(metadata: plexPlayerMetadata(for: track))
        } catch {
            // The newer request has moved the queue, which this one must not put back.
            guard generation == castTrackGeneration else { return false }
            resolvedAudioEngine.pauseCastPlayback()
            let player = plexPlayerManager.activeSession?.device.name ?? "The player"
            throw CastError.songNotTaken(player, playing: plexPlayerManager.queue?.current.track)
        }
        guard generation == castTrackGeneration else { return false }
        resolvedAudioEngine.publishCastRow(track)
        // Not 0 when the player went to the track by itself.
        resolvedAudioEngine.startCastPlayback(from: plexPlayerManager.activeSession?.position ?? 0)
        NotificationCenter.default.post(name: Self.playbackStateDidChangeNotification, object: nil)
        return true
    }

    /// `resume()` for a Plex player. It says itself why Play does nothing on a track that isn't on
    /// Plex, as the engine drops what `resume()` throws.
    @MainActor
    func resumePlexPlayer() async throws {
        guard let track = resolvedAudioEngine.currentTrack else { throw CastError.noTrackPlaying }
        guard PlexCastQueue(track) != nil else {
            postError(.notOnPlex)
            throw CastError.notOnPlex
        }
        try await plexPlayerManager.resume(with: plexPlayerMetadata(for: track))
    }

    // MARK: - Following the player

    @MainActor
    func startFollowingPlexPlayer() {
        guard let session = plexPlayerManager.activeSession else { return }
        plexPlayerManager.startPolling(onReading: { [weak self] in self?.follow($0) }, onLost: { [weak self] in
            NSLog("CastManager: Plex player unreachable, ending the cast")
            _ = self?.enqueueInflight { [weak self] in
                guard let self, self.plexPlayerManager.activeSession === session else { return }
                // Before the teardown, which would tell a player that is just out of reach to stop.
                self.plexPlayerManager.disconnect()
                await self._stopCastingCore()
                await CueCast.shared.removeAll()
            }
        })
    }

    @MainActor
    private func follow(_ reading: PlexPlayerStatus.Reading) {
        let engine = resolvedAudioEngine
        guard engine.isAudioCastRoutingActive else { return }
        switch reading {
        case .waiting:
            break
        case .following(let position, let isPlaying):
            if isPlaying {
                engine.updateCastPosition(currentTime: position, isPlaying: true, isBuffering: false)
            } else if engine.state == .playing {
                engine.pauseCastPlayback()
            }
        case .moved(let index, let naturally):
            // Either way the engine casts the track it lands on, and the manager sees that the player
            // is there already.
            if naturally {
                engine.castPlaybackDidEndNaturally()
            } else if let row = plexPlayerManager.queue?.entries[index...].lazy
                .compactMap({ entry in engine.playlist.firstIndex { $0.id == entry.trackID } }).first {
                // For a song that was removed here, the next one of the player's queue that was not.
                engine.castDeviceDidSkip(to: row)
            } else {
                Task {  // the end of the queue
                    await softStopForActiveDevice()
                    Self.postNotificationOnMain(name: Self.audioCastDidEndNotification)
                }
            }
        case .finished:
            engine.castPlaybackDidEndNaturally()
        case .takenOver, .neverStarted:
            engine.pauseCastPlayback()
            Self.postNotificationOnMain(name: Self.playbackStateDidChangeNotification)
            if reading == .neverStarted, let player = plexPlayerManager.activeSession?.device.name {
                postError(.playbackFailed("\(player) did not start the song"))
            }
            if reading == .takenOver { Self.postNotificationOnMain(name: Self.audioCastDidEndNotification) }
        }
    }

    // MARK: - Quit and relaunch

    /// A Plex player has the rest of the queue and needs nothing from here, so at quit it is left
    /// playing, and remembered.
    @MainActor
    func leavePlexPlayerPlaying() {
        // Without a cast now, one whose player did not answer at launch stays remembered.
        if let ongoing = plexPlayerManager.ongoingCast.flatMap({ try? JSONEncoder().encode($0) }) {
            UserDefaults.standard.set(ongoing, forKey: Self.plexPlayerCastKey)
        }
        if plexPlayerManager.activeSession != nil { plexPlayerManager.disconnect() }
    }

    /// After a relaunch, takes up the cast a Plex player went on with, if it is still on that queue.
    /// The playlist has to be back first, its streaming tracks resolved. Anything the user starts
    /// meanwhile wins.
    @MainActor
    func rejoinPlexPlayer() async {
        guard let data = UserDefaults.standard.data(forKey: Self.plexPlayerCastKey),
              let cast = try? JSONDecoder().decode(PlexPlayerCast.self, from: data) else { return }
        let generation = castTrackGeneration
        let task = enqueueInflight { [self] in
            // Forgotten only once the player answers: one that is out of reach is asked at the next launch.
            let status = try await plexPlayerManager.status(of: cast)
            UserDefaults.standard.removeObject(forKey: Self.plexPlayerCastKey)
            let engine = resolvedAudioEngine
            guard let status, let queue = PlexCastQueue(cast, on: status.ratingKey, in: engine.playlist),
                  let row = engine.playlist.firstIndex(where: { $0.id == queue.current.trackID }),
                  generation == castTrackGeneration, activeSession == nil,
                  engine.currentTrack == nil, engine.state == .stopped else {
                NSLog("CastManager: %@ is no longer on the queue from before the relaunch", cast.deviceName)
                return
            }
            NSLog("CastManager: rejoining %@ at %.1f", cast.deviceName, status.position)
            plexPlayerManager.rejoin(cast, queue: queue, status: status,
                                     metadata: plexPlayerMetadata(for: engine.playlist[row], queue: queue))
            engine.rejoinCast(at: row, queue: queue.entries.map(\.trackID), position: status.position,
                              isPlaying: status.state != .paused)
            startFollowingPlexPlayer()
            NotificationCenter.default.post(name: Self.sessionDidChangeNotification, object: nil)
            NotificationCenter.default.post(name: Self.playbackStateDidChangeNotification, object: nil)
        }
        try? await task.value
    }
}
