import Foundation

/// What a Plex player is asked to play: a song and the ones after it, so that it goes from one to the
/// next without NullPlayer. The player fetches them from the server itself, so it gets the songs'
/// identities and never a stream URL or the user's token.
struct PlexCastQueue: Equatable {
    struct Entry: Equatable {
        let track: Track
        let ratingKey: String

        var trackID: UUID { track.id }

        /// The same song, whatever was filled in on the track since.
        static func == (one: Entry, other: Entry) -> Bool {
            one.trackID == other.trackID && one.ratingKey == other.ratingKey
        }
    }

    /// Keeps the request a sane length. A longer playlist gets a new queue when this one runs out.
    static let limit = 200

    let serverID: String
    let entries: [Entry]
    /// The song the player is on.
    var index = 0

    var current: Entry { entries[index] }
    var next: Entry? { entries.indices.contains(index + 1) ? entries[index + 1] : nil }

    /// How Plex names library items across servers.
    var uri: String {
        "server://\(serverID)/com.plexapp.plugins.library/library/metadata/"
            + entries[index...].map(\.ratingKey).joined(separator: ",")
    }

    /// Nil when `track` isn't music on a Plex server; upcoming tracks that aren't are left out. The queue
    /// ends before a song on another server, or a repeat, which the player's status can't tell from
    /// the first.
    init?(_ track: Track, upcoming: [Track] = []) {
        guard let ratingKey = Self.songKey(of: track), let serverID = Self.serverID(of: track) else { return nil }
        var entries = [Entry(track: track, ratingKey: ratingKey)]
        var keys: Set = [ratingKey]
        for next in upcoming.prefix(Self.limit - 1) {
            guard let key = Self.songKey(of: next) else { continue }
            guard Self.serverID(of: next) == serverID, keys.insert(key).inserted else { break }
            entries.append(Entry(track: next, ratingKey: key))
        }
        self.serverID = serverID
        self.entries = entries
    }

    /// The queue a player still has from before NullPlayer was quit, on the song with `ratingKey`,
    /// made of the restored playlist's tracks. It ends before a song the playlist no longer has; nil
    /// when that leaves out the one playing.
    init?(_ cast: PlexPlayerCast, on ratingKey: String?, in playlist: [Track]) {
        var tracks: [String: Track] = [:]
        for track in playlist where !track.isStreamingPlaceholder && Self.serverID(of: track) == cast.serverID {
            if let key = Self.songKey(of: track), tracks[key] == nil { tracks[key] = track }
        }
        entries = cast.ratingKeys.prefix { tracks[$0] != nil }.map { Entry(track: tracks[$0]!, ratingKey: $0) }
        serverID = cast.serverID
        guard let index = entries.firstIndex(where: { $0.ratingKey == ratingKey }) else { return nil }
        self.index = index
    }

    private static func songKey(of track: Track) -> String? {
        track.mediaType == .audio ? track.plexRatingKey : nil
    }

    private static func serverID(of track: Track) -> String? {
        track.plexServerId ?? PlexManager.shared.currentServer?.id
    }
}

/// What it takes to find a cast again after a relaunch, since the player plays on without NullPlayer.
struct PlexPlayerCast: Codable, Equatable {
    let deviceID: String
    let deviceName: String
    let product: String?
    let address: String
    let port: Int
    /// The player's own id for the queue. Another one means it was given something else since.
    let playQueueID: String
    let serverID: String
    let ratingKeys: [String]

    var device: CastDevice {
        CastDevice(id: deviceID, name: deviceName, type: .plexPlayer, address: address, port: port,
                   manufacturer: "Plex", modelName: product)
    }
}

/// What a Plex player says it is doing: the music line of its Companion timeline.
struct PlexPlayerStatus: Equatable {
    enum State: String { case playing, paused, buffering, stopped }

    var state: State
    var position: TimeInterval = 0
    var ratingKey: String?
    var playQueueID: String?

    init(state: State, position: TimeInterval = 0, ratingKey: String? = nil, playQueueID: String? = nil) {
        self.state = state
        self.position = position
        self.ratingKey = ratingKey
        self.playQueueID = playQueueID
    }

    init?(timeline data: Data) {
        final class Reader: NSObject, XMLParserDelegate {
            var music: [String: String]?
            func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                        qualifiedName: String?, attributes: [String: String]) {
                if name == "Timeline", attributes["type"] == "music" { music = attributes }
            }
        }
        let reader = Reader()
        let parser = XMLParser(data: data)
        parser.delegate = reader
        parser.parse()
        guard let music = reader.music, let state = music["state"].flatMap(State.init) else { return nil }
        self.init(state: state, position: (music["time"].flatMap(Double.init) ?? 0) / 1000,
                  ratingKey: music["ratingKey"], playQueueID: music["playQueueID"])
    }

    /// What a status means for the song NullPlayer asked for.
    enum Reading: Equatable {
        /// Nothing to act on: the player has not got to the song yet.
        case waiting
        case following(position: TimeInterval, isPlaying: Bool)
        /// The player went to another song of the queue, by itself at the end of the last one
        /// (`naturally`) or because another controller skipped.
        case moved(to: Int, naturally: Bool)
        case finished
        /// Stopped, or given something else to play, from another controller.
        case takenOver
        /// The player took the queue and never got to its song: it can't reach the server, say.
        case neverStarted
    }

    /// - Parameters:
    ///   - hasStarted: the player has reported the queue's song since it was sent.
    ///   - lastPosition: NullPlayer's own clock, since a stopped player reports no position. Nil when
    ///     the song wasn't running or, after a sleep, where it got to is unknown; then nothing the
    ///     player did counts as the song's end, which would start the next one.
    func reading(for queue: PlexCastQueue, hasStarted: Bool, lastPosition: TimeInterval?,
                 duration: TimeInterval) -> Reading {
        if state != .stopped, ratingKey == queue.current.ratingKey {
            return .following(position: position, isPlaying: state != .paused)
        }
        guard hasStarted else { return .waiting }
        func isWithin(_ seconds: TimeInterval) -> Bool {
            duration > 0 && lastPosition.map { $0 >= duration - seconds } ?? false
        }
        if state != .stopped, let index = queue.entries.firstIndex(where: { $0.ratingKey == ratingKey }) {
            // Plex players fade songs into each other over up to 15 s.
            return .moved(to: index, naturally: index == queue.index + 1 && isWithin(20))
        }
        // A song from outside the queue is someone else's, however near its end this one was.
        if state != .stopped, ratingKey != nil { return .takenOver }
        // Two missed polls short of the end still counts as the end.
        return isWithin(3) ? .finished : .takenOver
    }
}

/// Plays Plex music on another Plex player (Plexamp, Caldera) over Plex Companion, the HTTP remote
/// control those players serve on the LAN. The player reports the plays to the server itself.
final class PlexPlayerManager {
    typealias Transport = (URLRequest) async throws -> (Data, URLResponse)

    static let shared: PlexPlayerManager = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 4
        let session = URLSession(configuration: configuration)
        return PlexPlayerManager { try await session.data(for: $0) }
    }()

    let discovery = PlexPlayerDiscovery()
    private(set) var activeSession: CastSession?

    /// The queue the player was given and how far it has got with it.
    private struct Run {
        var queue: PlexCastQueue
        let sentAt: Date
        /// Where in its first song the player was asked to start, or to go to before it had.
        var start: TimeInterval = 0
        /// The player has reported the queue's song since it was sent.
        var hasStarted = false
        /// The player's id for the queue, known once it has started on it.
        var playQueueID: String?
        /// The id of the queue this one replaced, if known. For a moment the player can still report that
        /// one, even on this very song (repeat one).
        var replacedID: String?
        /// The song the player went to by itself. Casting that one next only has to follow it.
        var arrived: (trackID: UUID, position: TimeInterval, at: Date)?
    }

    /// Nil when the player has nothing from here. A stop leaves it with an empty queue, which its own
    /// "play" can't restart.
    private var run: Run?
    /// After this long a song that hasn't started won't, so whatever the player does instead counts.
    private let startupGrace: TimeInterval
    /// Changed when a command goes out and when it is answered, so a status read in between, or on
    /// either side, is not applied after it.
    private var commandCount = 0
    private var commandID = 0
    private var polling: Task<Void, Never>?

    private let controllerID = "nullplayer-\(UUID().uuidString)"
    /// Replaced in tests.
    var transport: Transport

    @MainActor private lazy var volumeCoalescer = SonosVolumeCoalescer(
        send: { [weak self] percent in
            // Not a playback command: it must not make a song change look outdated.
            guard let self, let device = self.activeSession?.device else { return false }
            return (try? await self.request("playback/setParameters", ["volume": "\(percent)", "type": "music"], on: device)) != nil
        },
        currentKey: { [weak self] in self?.activeSession?.device.id }
    )

    init(startupGrace: TimeInterval = 10, transport: @escaping Transport) {
        self.startupGrace = startupGrace
        self.transport = transport
    }

    // MARK: - Session

    /// Throws when the player doesn't answer. For before a cast, which gives up what is playing now.
    @MainActor
    func checkAnswer(from device: CastDevice) async throws {
        do {
            _ = try await request("timeline/poll", ["wait": "0"], on: device)
        } catch {
            throw CastError.connectionFailed("\(device.name) did not answer")
        }
    }

    @MainActor
    func connect(to device: CastDevice) {
        let session = CastSession(device: device)
        session.state = .connected
        activeSession = session
        CastManager.postNotificationOnMain(name: CastManager.sessionDidChangeNotification)
    }

    /// Forgets the player without telling it anything: one that is playing plays on.
    @MainActor
    func disconnect() {
        polling?.cancel()
        polling = nil
        activeSession = nil
        run = nil
        volumeCoalescer.reset()
        CastManager.postNotificationOnMain(name: CastManager.sessionDidChangeNotification)
    }

    /// The cast to find again after a relaunch; nil when the player isn't on a queue from here.
    var ongoingCast: PlexPlayerCast? {
        guard let device = activeSession?.device, let run, let playQueueID = run.playQueueID else { return nil }
        return PlexPlayerCast(deviceID: device.id, deviceName: device.name, product: device.modelName,
                              address: device.address, port: device.port, playQueueID: playQueueID,
                              serverID: run.queue.serverID, ratingKeys: run.queue.entries.map(\.ratingKey))
    }

    /// What the player of an earlier cast is doing, or nil when it stopped or plays something else.
    /// Throws when it doesn't answer.
    @MainActor
    func status(of cast: PlexPlayerCast) async throws -> PlexPlayerStatus? {
        let data = try await request("timeline/poll", ["wait": "0"], on: cast.device)
        guard let status = PlexPlayerStatus(timeline: data),
              status.state != .stopped, status.playQueueID == cast.playQueueID else { return nil }
        return status
    }

    /// Takes up an earlier cast where the player is, without sending it anything.
    @MainActor
    func rejoin(_ cast: PlexPlayerCast, queue: PlexCastQueue, status: PlexPlayerStatus, metadata: CastMetadata) {
        let session = CastSession(device: cast.device)
        activeSession = session
        // Nothing was sent, so there is no start to wait for.
        run = Run(queue: queue, sentAt: .distantPast, hasStarted: true, playQueueID: cast.playQueueID)
        setSong(of: session, to: metadata, at: status.position, running: status.state != .paused)
    }

    // MARK: - Playback

    var queue: PlexCastQueue? { run?.queue }

    @MainActor
    func cast(metadata: CastMetadata, from position: TimeInterval = 0) async throws {
        guard let session = activeSession else { throw CastError.sessionNotActive }
        guard let queue = metadata.plexQueue else { throw CastError.notOnPlex }
        if !follow(queue.current, metadata, in: session) {
            try await play(queue, metadata, from: position, in: session)
        }
        CastManager.postNotificationOnMain(name: CastManager.sessionDidChangeNotification)
        CastManager.postNotificationOnMain(name: CastManager.playbackStateDidChangeNotification)
    }

    /// True when the player is on this song already, having got there by itself.
    @MainActor
    private func follow(_ entry: PlexCastQueue.Entry, _ metadata: CastMetadata, in session: CastSession) -> Bool {
        guard let arrived = run?.arrived, arrived.trackID == entry.trackID else { return false }
        run?.arrived = nil
        setSong(of: session, to: metadata, at: arrived.position + Date().timeIntervalSince(arrived.at), running: true)
        return true
    }

    @MainActor
    private func play(_ queue: PlexCastQueue, _ metadata: CastMetadata, from position: TimeInterval,
                      in session: CastSession) async throws {
        let previous = run
        let sentAt = Date()
        run = Run(queue: queue, sentAt: sentAt, start: position, replacedID: previous?.playQueueID)
        do {
            try await send("playback/createPlayQueue", [
                "type": "audio", "uri": queue.uri, "machineIdentifier": queue.serverID, "source": queue.serverID,
                "offset": "\(Int(position * 1000))", "paused": "0", "shuffle": "0", "repeat": "0",
                "continuous": "0", "own": "1",
            ])
        } catch {
            // The player is still on what it had. A stopped clock keeps the song's end from being
            // predicted, and this from being tried, again at every tick.
            if run?.sentAt == sentAt {
                run = previous
                run?.playQueueID = nil  // the queue can have arrived all the same, so the next status tells
            }
            setClock(of: session, to: previous == nil ? position : self.position(of: session), running: false)
            throw error
        }
        // A stop answered meanwhile may have reached the player before the queue did. The next status
        // read tells; until then the queue is ours, or another stop would not be sent.
        if run == nil, activeSession === session { run = Run(queue: queue, sentAt: sentAt, hasStarted: true) }
        setSong(of: session, to: metadata, at: position, running: true)
    }

    // Without a run the player is stopped or on someone else's music, so pause, stop and seek leave it
    // alone. A seek then only moves where Play starts, which the caller keeps.

    @MainActor
    func pause() async throws {
        guard run != nil else { return }
        try await send("playback/pause")
        guard let session = activeSession else { return }
        setClock(of: session, to: position(of: session), running: false)
    }

    /// - Parameter metadata: what to send if the player was stopped, which emptied its queue, or never
    ///   got to the current song.
    @MainActor
    func resume(with metadata: CastMetadata) async throws {
        guard let session = activeSession else { throw CastError.sessionNotActive }
        guard let queue = metadata.plexQueue else { throw CastError.notOnPlex }
        guard let run else { return try await play(queue, metadata, from: session.position, in: session) }
        guard run.queue.current == queue.current else { return try await play(queue, metadata, from: 0, in: session) }
        try await send("playback/play")
        setClock(of: session, to: session.position, running: true)
    }

    @MainActor
    func stop() async throws {
        guard let stopped = run else { return }
        run = nil
        do {
            try await send("playback/stop")
        } catch {
            if run == nil, activeSession != nil { run = stopped }
            throw error
        }
        // Its queue was still under way, and was answered before this.
        if run?.sentAt == stopped.sentAt { run = nil }
    }

    @MainActor
    func seek(to time: TimeInterval) async throws {
        guard run != nil else { return }
        run?.start = time
        try await send("playback/seekTo", ["offset": "\(Int(time * 1000))"])
    }

    @MainActor
    func setVolume(_ percent: Int) async {
        await volumeCoalescer.submit(percent)
    }

    // MARK: - Status

    enum Poll: Equatable {
        case read(PlexPlayerStatus.Reading)
        /// Nothing is meant to be playing, or a command went out while the player was answering.
        case outdated
        case unreachable
    }

    /// Follows the player until `disconnect()`. An outage has to last, in time and in polls, before
    /// `onLost`: a player that crashed is back in seconds, and so is Wi-Fi after a sleep.
    @MainActor
    func startPolling(onReading: @escaping @MainActor (PlexPlayerStatus.Reading) -> Void,
                      onLost: @escaping @MainActor () -> Void) {
        polling?.cancel()
        polling = Task { @MainActor [weak self] in
            var failures = 0
            var silentSince = Date()
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                // Before the poll, which would take in a song change meant for the next session's loop.
                if Task.isCancelled { return }
                guard let poll = await self?.poll(), !Task.isCancelled else { return }
                switch poll {
                case .outdated:
                    break
                case .unreachable:
                    if failures == 0 { silentSince = Date() }
                    failures += 1
                    if failures >= 5, Date().timeIntervalSince(silentSince) >= 20 { return onLost() }
                case .read(let reading):
                    failures = 0
                    onReading(reading)
                }
            }
        }
    }

    @MainActor
    func poll() async -> Poll {
        guard let session = activeSession, run != nil else { return .outdated }
        let commandsBefore = commandCount
        let data = try? await request("timeline/poll", ["wait": "0"], on: session.device)
        guard activeSession === session, commandCount == commandsBefore, var run else { return .outdated }
        guard let data, let status = PlexPlayerStatus(timeline: data) else { return .unreachable }

        let isStarting = Date().timeIntervalSince(run.sentAt) <= startupGrace
        var reading = status.reading(
            for: run.queue,
            hasStarted: run.hasStarted || !isStarting,
            lastPosition: run.hasStarted && session.playbackStartDate != nil && clockIsFresh ? position(of: session) : nil,
            duration: session.duration)
        if status.state != .stopped, let id = status.playQueueID {
            if isStarting, id == run.replacedID {
                reading = .waiting
            } else if let known = run.playQueueID, id != known, !isStarting || run.replacedID != nil {
                // Someone else's queue can have the same songs. At the start, without knowing the id from
                // before, `known` can be that one and this ours.
                reading = .takenOver
            }
        }
        if reading == .takenOver, !run.hasStarted { reading = .neverStarted }
        switch reading {
        case .following(let position, let isPlaying):
            let start = run.hasStarted ? 0 : run.start
            run.hasStarted = true
            run.playQueueID = status.playQueueID ?? run.playQueueID
            self.run = run
            setClock(of: session, to: position, running: isPlaying)
            // Plexamp starts every queue at 0:00, and drops a seek sent before the song plays.
            if start - position > 5 {
                let isThere = (try? await seek(to: start)) != nil
                if self.run?.sentAt == run.sentAt {
                    if isThere {
                        session.updateTrackingAfterSeek(to: start)
                    } else if isStarting {
                        self.run?.hasStarted = false  // so that the next status sends it there again
                    }
                }
                return .outdated
            }
        case .moved(let index, _):
            run.hasStarted = true
            run.queue.index = index
            run.arrived = (run.queue.entries[index].trackID, status.position, Date())
            self.run = run
        case .finished, .takenOver, .neverStarted:
            // Play has to send the song again.
            self.run = nil
            setClock(of: session, to: position(of: session), running: false)
        case .waiting:
            break
        }
        return .read(reading)
    }

    /// False after a sleep or an outage: the clock ran on, but what the player did is unknown. One
    /// status read that times out, 5 s with the wait before it, is neither.
    var clockIsFresh: Bool {
        guard let start = activeSession?.playbackStartDate else { return true }
        return Date().timeIntervalSince(start) < 10
    }

    /// Only once the player has the song: when one can't be sent, the length of the song the player
    /// is still on has to stay, as it tells that song's end from a stop.
    @MainActor
    private func setSong(of session: CastSession, to metadata: CastMetadata, at position: TimeInterval, running: Bool) {
        session.state = .casting
        session.metadata = metadata
        session.duration = metadata.duration ?? 0
        setClock(of: session, to: position, running: running)
    }

    @MainActor
    private func setClock(of session: CastSession, to position: TimeInterval, running: Bool) {
        session.position = position
        session.playbackStartDate = running ? Date() : nil
        session.isPlaying = running
    }

    private func position(of session: CastSession) -> TimeInterval {
        guard clockIsFresh, let start = session.playbackStartDate else { return session.position }
        return session.position + Date().timeIntervalSince(start)
    }

    // MARK: - Companion

    @MainActor
    private func send(_ command: String, _ parameters: [String: String] = [:]) async throws {
        guard let device = activeSession?.device else { throw CastError.sessionNotActive }
        commandCount += 1
        defer { commandCount += 1 }
        do {
            _ = try await request(command, parameters.merging(["type": "music"]) { given, _ in given }, on: device)
        } catch {
            NSLog("PlexPlayerManager: %@ failed on %@: %@", command, device.name, error.localizedDescription)
            throw error
        }
    }

    @MainActor
    private func request(_ command: String, _ parameters: [String: String], on device: CastDevice) async throws -> Data {
        commandID += 1
        var components = URLComponents()
        components.scheme = "http"
        components.host = device.address
        components.port = device.port
        components.path = "/player/\(command)"
        components.queryItems = parameters.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
            + [URLQueryItem(name: "commandID", value: "\(commandID)")]
        guard let url = components.url else { throw CastError.invalidURL }
        var request = URLRequest(url: url)
        request.setValue(controllerID, forHTTPHeaderField: "X-Plex-Client-Identifier")
        let (data, response) = try await transport(request)
        guard let status = (response as? HTTPURLResponse)?.statusCode, (200..<300).contains(status) else {
            throw CastError.playbackFailed("\(device.name) refused the command")
        }
        return data
    }
}
