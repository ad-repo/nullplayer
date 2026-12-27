import Foundation

/// What the page shows of the player. A film on screen or cast is the active playback, as it is for the
/// main window's transport.
struct PhoneRemoteState: Encodable {
    var playing: Bool
    var title: String?
    var artist: String?
    var album: String?
    var position: Double
    /// 0 for a stream, which cannot be seeked.
    var duration: Double
    var volume: Double
    var shuffle: Bool
    var repeats: Bool
    var isVideo: Bool
    /// The cast device's name; nil while this Mac plays.
    var device: String?
    /// Changes with the cover; nil when there is none.
    var cover: String?
    /// Changes with the queue's rows.
    var queue: String
    var queueCount: Int
    /// The current row; nil when there is none.
    var index: Int?

    @MainActor
    static func current() -> PhoneRemoteState {
        let windows = WindowManager.shared, engine = windows.audioEngine
        let isVideo = windows.isVideoActivePlayback
        let track = isVideo ? nil : engine.currentTrack
        var state = PhoneRemoteState(
            playing: isVideo ? windows.isVideoPlaying : engine.state == .playing,
            title: isVideo ? windows.currentVideoTitle : track?.title,
            artist: track?.artist,
            album: track?.album,
            position: finite(isVideo ? windows.videoCurrentTime : engine.currentTime),
            duration: track == nil && !isVideo ? 0 : finite(isVideo ? windows.videoDuration : engine.duration),
            volume: Double(engine.volume),
            shuffle: engine.shuffleEnabled,
            repeats: engine.repeatEnabled,
            isVideo: isVideo,
            device: CastManager.shared.activeSession?.device.name,
            cover: isVideo ? nil : coverRevision(),
            queue: PhoneRemoteQueue.revision(of: engine.playlist),
            queueCount: engine.playlist.count,
            index: engine.playlist.indices.contains(engine.currentIndex) ? engine.currentIndex : nil)
        // A station's song is the title, and the station takes the artist's line.
        if let track, track.isRadioOrigin, let song = RadioManager.shared.currentMetadataTitle, !song.isEmpty {
            state.title = song
            state.artist = track.title
            state.album = nil
        }
        return state
    }

    /// JSON has no infinity, and a stream's length can be one.
    private static func finite(_ seconds: TimeInterval) -> Double { seconds.isFinite ? max(0, seconds) : 0 }

    @MainActor
    private static func coverRevision() -> String? {
        let manager = NowPlayingManager.shared
        guard let cover = manager.currentArtwork else { return nil }
        return "\(manager.currentTrackId?.uuidString ?? "")-\(ObjectIdentifier(cover).hashValue)"
    }
}

/// A stretch of the queue, in the playlist's own order. A queue can hold a whole library, so the page asks
/// only for the rows it shows.
struct PhoneRemoteQueue: Encodable {
    struct Row: Encodable {
        var id: String
        var title: String
        var artist: String?
        var duration: Double?
    }

    var queue: String
    var offset: Int
    var rows: [Row]

    static let maxRows = 200

    init(of tracks: [Track], offset: Int, limit: Int) {
        let start = min(max(0, offset), tracks.count)
        let end = start + min(max(0, limit), Self.maxRows, tracks.count - start)
        self.offset = start
        queue = Self.revision(of: tracks)
        rows = tracks[start..<end].map {
            Row(id: $0.id.uuidString, title: $0.title, artist: $0.artist,
                duration: $0.duration.flatMap { $0.isFinite && $0 > 0 ? $0 : nil })
        }
    }

    @MainActor
    static func current(offset: Int, limit: Int) -> PhoneRemoteQueue {
        PhoneRemoteQueue(of: WindowManager.shared.audioEngine.playlist, offset: offset, limit: limit)
    }

    /// Hashed, not counted: nothing in the engine numbers its queue's changes.
    static func revision(of tracks: [Track]) -> String {
        var hasher = Hasher()
        for track in tracks { hasher.combine(track.id) }
        return String(UInt(bitPattern: hasher.finalize()), radix: 36)
    }
}

/// One press on the page. Play and pause are separate, so a press sent twice does not undo itself.
struct PhoneRemoteCommand: Decodable {
    enum Action: String, Decodable { case play, pause, next, previous, seek, volume, shuffle, `repeat`, jump }

    var action: Action
    /// Seconds for `seek`, 0...1 for `volume`, the row for `jump`.
    var value: Double?
    /// For `shuffle` and `repeat`.
    var on: Bool?
    /// The song at the row `jump` names, so a queue that changed since the page read it plays nothing else.
    var id: String?

    /// Starting, skipping and pausing land a moment later, so each waits for that: the reply shows where it led.
    @MainActor
    func perform() async {
        let windows = WindowManager.shared, engine = windows.audioEngine
        let isVideo = windows.isVideoActivePlayback
        func isPlaying() -> Bool { isVideo ? windows.isVideoPlaying : engine.state == .playing }
        let wasPlaying = isPlaying(), row = engine.currentIndex
        switch action {
        case .play, .pause:
            guard wasPlaying != (action == .play) else { return }
            windows.perform(action == .play ? .play : .pause)
            await MCPTools.settle { isPlaying() != wasPlaying }
        case .next, .previous:
            windows.perform(action == .next ? .next : .previous)
            // A film is skipped along, not changed.
            if !isVideo { await MCPTools.settle { engine.currentIndex != row && isPlaying() == wasPlaying } }
        case .jump:
            guard let target = value.flatMap(Int.init(exactly:)), engine.playlist.indices.contains(target),
                  engine.playlist[target].id.uuidString == id else { return }
            engine.playTrack(at: target)
            await MCPTools.settle { engine.currentIndex == target && engine.state == .playing }
        case .seek:
            guard let value, value.isFinite else { return }
            let duration = isVideo ? windows.videoDuration : engine.duration
            guard duration.isFinite, duration > 0 else { return }
            let time = min(max(0, value), duration)
            isVideo ? windows.seekVideo(to: time) : engine.seek(to: time)
        case .volume:
            guard let value, value.isFinite else { return }
            engine.volume = Float(min(max(0, value), 1))
        case .shuffle:
            if let on { engine.shuffleEnabled = on }
        case .repeat:
            if let on { engine.repeatEnabled = on }
        }
    }
}
