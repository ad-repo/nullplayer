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
    /// The playlist last opened here, and its name then.
    private var opened: LibrarySourcePlaylist?
    /// The playlist whose tracks are on their way, and the play that is.
    private var opening: (id: String, play: Int)?

    /// `list`: a source's playlists; a test passes its own.
    init(engine: AudioEngine, list: @escaping (LibraryBrowserSource) async -> [LibrarySourcePlaylist] = LibrarySourcePlaylist.list(of:),
         onChange: @escaping () -> Void) {
        self.engine = engine
        self.list = list
        self.onChange = onChange
    }

    /// Whether the skin draws them: none are looked up for one that does not.
    var isShown = false {
        didSet {
            guard isShown != oldValue else { return }
            observer = isShown ? LibrarySourceObserver { [weak self] in self?.refresh() } : nil
            isShown ? refresh() : clear()
        }
    }

    var names: [AIMPSkinPlayerSnapshot.SourcePlaylist] { playlists.map { .init(id: $0.id, name: $0.name) } }

    /// The playlist the queue was loaded from: the one opened here while the queue keeps its name (a
    /// replaced queue drops it, `AudioEngine.replaceQueue`), else the first of the queue's name (one
    /// opened under the skin before this, or from its file).
    var openID: String? {
        guard let name = engine.playlistName else { return nil }
        if let opened, opened.name == name, playlists.contains(where: { $0.id == opened.id }) { return opened.id }
        return playlists.first { $0.name == name }?.id
    }

    /// The playlist being opened: a server's of 16,000 tracks takes seconds. None once another play started.
    var openingID: String? { opening.flatMap { TrackVerb.isCurrentPlay($0.play) ? $0.id : nil } }

    /// Replaces the queue with the playlist and plays it, once its tracks are in: not if another play
    /// was started meanwhile, nor for one with no tracks.
    func open(_ id: String) {
        guard id != openingID, let playlist = playlists.first(where: { $0.id == id }) else { return }
        var play = 0
        TrackVerb.playAndReplaceQueue.run({
            let tracks = try await playlist.playable.tracks()
            guard !tracks.isEmpty else { throw CancellationError() }
            return tracks
        }, ended: { [weak self] performed in
            guard let self else { return }
            if performed {
                self.engine.playlistName = playlist.name
                self.opened = playlist
            }
            // A later one has its own `opening`.
            if self.opening?.play == play { self.opening = nil }
            self.onChange()
        })
        play = TrackVerb.currentPlayEpoch
        opening = (id, play)
        onChange()
    }

    private func refresh() {
        listing?.cancel()
        listing = Task { [weak self, list] in
            let found = await list(LibraryBrowserSource.restored())
            guard !Task.isCancelled, let self else { return }
            let sorted = found.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            guard sorted != self.playlists else { return }
            self.playlists = sorted
            self.onChange()
        }
    }

    private func clear() {
        listing?.cancel()
        listing = nil
        playlists = []
    }
}
