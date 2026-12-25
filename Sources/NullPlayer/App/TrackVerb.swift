import AppKit

/// The library's play verbs, as every play menu titles them, with the engine call each makes.
/// Both library browsers build their rows' play items from `addMenuItems`, and their Enter
/// shortcuts run the same verbs; YouTube video rows put the same items in **Audio ▸** / **Video ▸**.
enum TrackVerb: CaseIterable {
    case play, playAndReplaceQueue, playNext, addToQueue

    var title: String {
        switch self {
        case .play: return "Play"
        case .playAndReplaceQueue: return "Play and Replace Queue"
        case .playNext: return "Play Next"
        case .addToQueue: return "Add to Queue"
        }
    }

    /// Whether the verb replaces what is playing, so a newer one supersedes it.
    var startsPlayback: Bool { self == .play || self == .playAndReplaceQueue }

    /// `playlist`: the one `tracks` are, which a replaced queue is known by.
    @MainActor
    func perform(_ tracks: [Track], of playlist: QueuePlaylist? = nil, on engine: AudioEngine = WindowManager.shared.audioEngine) {
        switch self {
        case .play: engine.playNow(tracks)
        case .playAndReplaceQueue: engine.loadTracks(tracks, from: playlist)
        case .playNext: engine.insertTracksAfterCurrent(tracks)
        case .addToQueue:
            let wasEmpty = engine.playlist.isEmpty
            engine.appendTracks(tracks)
            if wasEmpty { engine.playTrack(at: 0) }
        }
    }

    // MARK: - Running

    /// Bumped by every verb that starts playback: a newer one supersedes a play still resolving,
    /// so a slow server fetch never starts playing over what the user picked after it.
    @MainActor private static var playEpoch = 0

    /// A play started outside the verbs (a film opened straight in the video player) supersedes a
    /// verb's play still resolving, as a newer verb would. Returns the epoch the new play owns;
    /// `isCurrentPlay(_:)` says whether a later play has started since.
    @MainActor @discardableResult
    static func supersedePendingPlays() -> Int {
        playEpoch += 1
        NotificationCenter.default.post(name: playsSupersededNotification, object: nil)
        return playEpoch
    }

    /// Posted on main each time a play supersedes the ones still resolving.
    static let playsSupersededNotification = Notification.Name("TrackVerbPlaysSuperseded")

    @MainActor
    static func isCurrentPlay(_ epoch: Int) -> Bool { playEpoch == epoch }

    /// The newest play's epoch, for a play that resolves later and checks `isCurrentPlay(_:)` before it starts.
    @MainActor
    static var currentPlayEpoch: Int { playEpoch }

    /// Resolve the tracks, then perform; nil tracks leave everything as it is, as does a failed resolve,
    /// which is logged. `onEnd` runs after either, but not for a play superseded meanwhile
    /// (`playsSupersededNotification` tells of that).
    @MainActor
    func run(_ resolve: @escaping @MainActor () async throws -> [Track]?, of playlist: QueuePlaylist? = nil,
             on engine: AudioEngine = WindowManager.shared.audioEngine, onEnd: (@MainActor () -> Void)? = nil) {
        let epoch = startsPlayback ? Self.supersedePendingPlays() : Self.playEpoch
        Task { @MainActor in
            do {
                let tracks = try await resolve()
                guard !startsPlayback || Self.playEpoch == epoch else { return }
                if let tracks { perform(tracks, of: playlist, on: engine) }
            } catch is CancellationError {
            } catch {
                NSLog("%@ failed: %@", title, error.localizedDescription.redactingSensitiveURLQueryItems)
            }
            if !startsPlayback || Self.playEpoch == epoch { onEnd?() }
        }
    }

    @MainActor
    func run(_ playable: LibraryPlayable) {
        run({ try await playable.tracks() }, of: playable.queuePlaylist)
    }

    // MARK: - Menu

    /// Append one item per verb, each resolving the row's tracks when chosen.
    @MainActor
    static func addMenuItems(to menu: NSMenu, of playlist: QueuePlaylist? = nil, resolve: @escaping @MainActor () async throws -> [Track]) {
        for verb in allCases {
            menu.addItem(ClosureMenuItem(title: verb.title) { verb.run(resolve, of: playlist) })
        }
    }

    @MainActor
    static func addMenuItems(to menu: NSMenu, for playable: LibraryPlayable) {
        addMenuItems(to: menu, of: playable.queuePlaylist) { try await playable.tracks() }
    }
}
