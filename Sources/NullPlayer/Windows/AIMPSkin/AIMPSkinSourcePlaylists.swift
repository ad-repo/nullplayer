import Foundation

/// The playlists of the source the library browser is on, for a skin's playlist tabs, and the one the
/// queue was loaded from. NullPlayer has one queue: opening a playlist replaces it, as the library
/// browser's Play and Replace Queue does.
@MainActor
final class AIMPSkinSourcePlaylists {
    private let engine: AudioEngine
    private let onChange: () -> Void
    private let list: (LibraryBrowserSource) async -> [LibrarySourcePlaylist]
    private var playlists: [LibrarySourcePlaylist] = []
    private var observer: LibrarySourceObserver?
    private var listing: Task<Void, Never>?
    /// The source last asked for its playlists.
    private var source: LibraryBrowserSource?
    /// Clears `openingID` as soon as another play starts.
    private var superseded: NSObjectProtocol?
    /// The playlist being opened: a server's of 16,000 tracks takes seconds. None once another play started.
    private(set) var openingID: String?

    /// `list`: a source's playlists; a test passes its own.
    init(engine: AudioEngine, list: @escaping (LibraryBrowserSource) async -> [LibrarySourcePlaylist] = LibrarySourcePlaylist.list(of:),
         onChange: @escaping () -> Void) {
        self.engine = engine
        self.list = list
        self.onChange = onChange
        superseded = NotificationCenter.default.addObserver(forName: TrackVerb.playsSupersededNotification, object: nil, queue: nil) { [weak self] _ in
            MainActor.assumeIsolated { self?.endOpening() }
        }
    }

    deinit { superseded.map(NotificationCenter.default.removeObserver) }

    /// Whether the skin draws them: none are looked up for one that does not.
    var isShown = false {
        didSet {
            guard isShown != oldValue else { return }
            observer = isShown ? LibrarySourceObserver(listed: { [weak self] in self?.source }) { [weak self] in self?.refresh() } : nil
            isShown ? refresh() : clear()
        }
    }

    /// `playlists` as a snapshot carries them, made once per list.
    private(set) var names: [AIMPSkinPlayerSnapshot.SourcePlaylist] = []

    /// The listed playlist the queue was loaded from.
    var openID: String? {
        guard let queue = engine.queuePlaylist?.id else { return nil }
        return playlists.first { $0.playable.queuePlaylist?.id == queue }?.id
    }

    /// Replaces the queue with the playlist and plays it, as the library browser's Play and Replace Queue
    /// does, but for one with no tracks: that leaves the queue as it is.
    func open(_ id: String) {
        guard id != openingID, let playable = playlists.first(where: { $0.id == id })?.playable else { return }
        TrackVerb.playAndReplaceQueue.run({
            let tracks = try await playable.tracks()
            guard !tracks.isEmpty else { throw CancellationError() }
            return tracks
        }, of: playable.queuePlaylist, on: engine) { [weak self] in self?.endOpening() }
        // After the play began, which ended the one before.
        openingID = id
        onChange()
    }

    private func endOpening() {
        guard openingID != nil else { return }
        openingID = nil
        onChange()
    }

    /// Lists the source's playlists again. What they hold may have changed under the same names (a
    /// smart playlist's query), so they are always taken; the skin hears of other names only.
    func refresh() {
        listing?.cancel()
        let source = LibraryBrowserSource.restored()
        self.source = source
        listing = Task { [weak self, list] in
            let found = await list(source)
            guard !Task.isCancelled, let self else { return }
            self.playlists = Self.listed(found, of: source)
            let names = self.playlists.map { AIMPSkinPlayerSnapshot.SourcePlaylist(id: $0.id, name: $0.name) }
            guard names != self.names else { return }
            self.names = names
            self.onChange()
        }
    }

    /// `playlists` by name. Plex sometimes returns one twice under different ids: once by title, as the
    /// library browser lists it (`buildPlexPlaylistItems`).
    static func listed(_ playlists: [LibrarySourcePlaylist], of source: LibraryBrowserSource) -> [LibrarySourcePlaylist] {
        var playlists = playlists
        if case .plex = source {
            var seen = Set<String>()
            playlists = playlists.filter { seen.insert($0.name.lowercased()).inserted }
        }
        return playlists.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func clear() {
        listing?.cancel()
        listing = nil
        playlists = []
        names = []
        openingID = nil
    }
}
