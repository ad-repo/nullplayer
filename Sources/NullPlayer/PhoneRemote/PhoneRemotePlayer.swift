import Foundation

/// What the page shows of the player. A film on screen or cast is the active playback, as it is for the
/// main window's transport.
struct PhoneRemoteState: Encodable {
    struct Sleep: Encodable {
        /// Nil for a timer that waits for the song's or the queue's end.
        var seconds: Double?
        var end: End?

        enum End: String, Codable { case song, queue }
    }

    var playing: Bool
    var title: String?
    var artist: String?
    var album: String?
    var position: Double
    /// 0 for a stream, which cannot be seeked.
    var duration: Double
    var volume: Double
    var shuffle: AudioEngine.ShuffleMode
    var repeats: Bool
    /// Nil while no sleep timer runs.
    var sleep: Sleep?
    var isVideo: Bool
    /// The cast device's name; nil while this Mac plays.
    var device: String?
    /// Changes with the cover; nil when there is none.
    var cover: String?
    /// Changes with the queue's songs and their order.
    var queue: String
    /// Changes with those and with what a row shows: a song's length can be filled in later.
    var queueVersion: Int
    var queueCount: Int
    /// The current row; nil when there is none.
    var index: Int?
    /// Counts the states read: of two replies, the one with the higher number is the newer.
    var serial: Int

    @MainActor private static var read = 0

    @MainActor
    static func current() -> PhoneRemoteState {
        read += 1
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
            shuffle: engine.shuffleMode,
            repeats: engine.repeatEnabled,
            sleep: SleepTimerManager.shared.state.map(sleep),
            isVideo: isVideo,
            device: CastManager.shared.activeSession?.device.name,
            cover: isVideo ? nil : coverRevision(),
            queue: PhoneRemoteQueue.currentRevision(),
            queueVersion: engine.playlistVersion,
            queueCount: engine.playlist.count,
            index: engine.playlist.indices.contains(engine.currentIndex) ? engine.currentIndex : nil,
            serial: read)
        // A station's song is the title, and the station takes the artist's line.
        if let track, track.isRadioOrigin, let song = RadioManager.shared.currentMetadataTitle, !song.isEmpty {
            state.title = song
            state.artist = track.title
            state.album = nil
        }
        return state
    }

    private static func sleep(_ timer: SleepTimerManager.State) -> Sleep {
        switch timer.mode {
        case .timed: return Sleep(seconds: SleepTimerManager.shared.remainingSeconds)
        case .endOfTrack: return Sleep(end: .song)
        case .endOfQueue: return Sleep(end: .queue)
        }
    }

    /// JSON has no infinity, and a stream's length can be one.
    private static func finite(_ seconds: TimeInterval) -> Double { seconds.isFinite ? max(0, seconds) : 0 }

    @MainActor
    private static func coverRevision() -> String? {
        let manager = NowPlayingManager.shared
        guard manager.currentArtwork != nil else { return nil }
        return "\(manager.currentTrackId?.uuidString ?? "")-\(manager.artworkVersion)"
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

    /// The state's `queueVersion` these rows belong to.
    var version: Int
    var offset: Int
    var rows: [Row]

    static let maxRows = 200

    init(of tracks: [Track], version: Int, offset: Int, limit: Int) {
        let start = min(max(0, offset), tracks.count)
        let end = start + min(max(0, limit), Self.maxRows, tracks.count - start)
        self.offset = start
        self.version = version
        rows = tracks[start..<end].map {
            Row(id: $0.id.uuidString, title: $0.title, artist: $0.artist,
                duration: $0.duration.flatMap { $0.isFinite && $0 > 0 ? $0 : nil })
        }
    }

    @MainActor
    static func current(offset: Int, limit: Int) -> PhoneRemoteQueue {
        let engine = WindowManager.shared.audioEngine
        return PhoneRemoteQueue(of: engine.playlist, version: engine.playlistVersion, offset: offset, limit: limit)
    }

    /// A hash of the rows' ids, not a count of the playlist's changes: a row filled in after a restore keeps its
    /// id, and must not send the page's list back to the current song.
    static func revision(of tracks: [Track]) -> String {
        var hasher = Hasher()
        for track in tracks { hasher.combine(track.id) }
        return String(UInt(bitPattern: hasher.finalize()), radix: 36)
    }

    @MainActor private static var hashed: (version: Int, revision: String)?

    /// The player's own queue, hashed once per change: every phone asks each second, and a queue can be long.
    @MainActor
    static func currentRevision() -> String {
        let engine = WindowManager.shared.audioEngine
        if let hashed, hashed.version == engine.playlistVersion { return hashed.revision }
        let revision = revision(of: engine.playlist)
        hashed = (engine.playlistVersion, revision)
        return revision
    }
}

/// One press on the page. Play and pause are separate, so a press sent twice does not undo itself.
enum PhoneRemoteCommand {
    case play, pause, next, previous, nextAlbum, previousAlbum
    /// The row and the id of its song, so a queue that changed since the page read it plays nothing else.
    case jump(row: Int, id: String)
    case seek(seconds: Double)
    /// 0...1.
    case volume(Double)
    case shuffle(AudioEngine.ShuffleMode)
    case `repeat`(Bool)
    case sleep(minutes: Int)
    case sleepAtEnd(of: PhoneRemoteState.Sleep.End)
    case cancelSleep

    /// Starting, skipping, pausing and seeking land a moment later, so each waits for that: the reply shows where
    /// it led.
    @MainActor
    func perform() async {
        let windows = WindowManager.shared, engine = windows.audioEngine, timer = SleepTimerManager.shared
        let isVideo = windows.isVideoActivePlayback
        func isPlaying() -> Bool { isVideo ? windows.isVideoPlaying : engine.state == .playing }
        let wasPlaying = isPlaying()
        func setPlaying(_ playing: Bool) async {
            // A cast's state follows its device, so a press can come while the one before it is on its way
            // there. It is sent after it, not dropped as a repeat.
            guard wasPlaying != playing || (!isVideo && engine.isCastingActive) else { return }
            windows.perform(playing ? .play : .pause)
            await MCPTools.settle { isPlaying() == playing }
        }
        // On a cast the queue moves to a file's row at once, and its song is the current one only when the device
        // took it. A cast that fails puts the queue back.
        func hasRowsSong() -> Bool {
            guard engine.isAudioCastRoutingActive, engine.playlist.indices.contains(engine.currentIndex) else { return true }
            return engine.playlist[engine.currentIndex].id == engine.currentTrack?.id
        }
        func skip(_ step: () -> Void) async {
            step()
            // The queue moves at once, or not at all; the song starts later. A film is skipped along, not changed.
            if !isVideo { await MCPTools.settle { isPlaying() == wasPlaying && hasRowsSong() } }
        }
        switch self {
        case .play: await setPlaying(true)
        case .pause: await setPlaying(false)
        case .next: await skip { windows.perform(.next) }
        case .previous: await skip { windows.perform(.previous) }
        // A film has no albums.
        case .nextAlbum: if !isVideo { await skip(engine.nextAlbum) }
        case .previousAlbum: if !isVideo { await skip(engine.previousAlbum) }
        case .jump(let target, let id):
            guard engine.playlist.indices.contains(target), engine.playlist[target].id.uuidString == id else { return }
            engine.playTrack(at: target)
            await MCPTools.settle { engine.currentIndex == target && engine.state == .playing && hasRowsSong() }
        case .seek(let seconds):
            let duration = isVideo ? windows.videoDuration : engine.duration
            guard duration.isFinite, duration > 0 else { return }
            let time = min(max(0, seconds), duration)
            let song = engine.currentTrack?.id
            isVideo ? windows.seekVideo(to: time) : engine.seek(to: time)
            // A cast is at the new place only once the device has answered. A skip meanwhile ends the wait.
            await MCPTools.settle {
                abs((isVideo ? windows.videoCurrentTime : engine.currentTime) - time) <= 1 || engine.currentTrack?.id != song
            }
        case .volume(let level): engine.volume = Float(min(max(0, level), 1))
        case .shuffle(let mode): engine.shuffleMode = mode
        case .repeat(let on): engine.repeatEnabled = on
        case .sleep(let minutes): timer.startTimed(minutes: minutes)
        case .sleepAtEnd(of: .song): timer.startEndOfTrack()
        case .sleepAtEnd(of: .queue): timer.startEndOfQueue()
        case .cancelSleep: timer.cancel()
        }
    }
}

/// As the page sends it: `{"action":"seek","value":42}`. A command without what its action needs is refused.
extension PhoneRemoteCommand: Decodable {
    private enum Action: String, Decodable {
        case play, pause, next, previous, nextAlbum, previousAlbum, jump, seek, volume, shuffle, `repeat`, sleep, cancelSleep
    }

    /// `value` is seconds for `seek`, 0...1 for `volume`, the row for `jump` and minutes for `sleep`.
    private enum Key: String, CodingKey { case action, value, on, shuffle, end, id }

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: Key.self)
        switch try fields.decode(Action.self, forKey: .action) {
        case .play: self = .play
        case .pause: self = .pause
        case .next: self = .next
        case .previous: self = .previous
        case .nextAlbum: self = .nextAlbum
        case .previousAlbum: self = .previousAlbum
        case .jump: self = .jump(row: try fields.decode(Int.self, forKey: .value), id: try fields.decode(String.self, forKey: .id))
        case .seek: self = .seek(seconds: try fields.decode(Double.self, forKey: .value))
        case .volume: self = .volume(try fields.decode(Double.self, forKey: .value))
        case .shuffle: self = .shuffle(try fields.decode(AudioEngine.ShuffleMode.self, forKey: .shuffle))
        case .repeat: self = .repeat(try fields.decode(Bool.self, forKey: .on))
        case .sleep:
            if let end = try fields.decodeIfPresent(PhoneRemoteState.Sleep.End.self, forKey: .end) {
                self = .sleepAtEnd(of: end)
            } else {
                let minutes = try fields.decode(Int.self, forKey: .value)
                guard (1...Int(MCPTools.maxSleepMinutes)).contains(minutes) else {
                    throw DecodingError.dataCorruptedError(forKey: .value, in: fields, debugDescription: "minutes out of range")
                }
                self = .sleep(minutes: minutes)
            }
        case .cancelSleep: self = .cancelSleep
        }
    }
}
