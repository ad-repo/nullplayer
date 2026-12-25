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

    /// `playlists` as a snapshot carries them, made once per list.
    private(set) var names: [AIMPSkinPlayerSnapshot.SourcePlaylist] = []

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
        let play = TrackVerb.supersedePendingPlays()
        opening = (id, play)
        onChange()
        // The engine is held: the queue is named with its tracks, even if the skin went meanwhile.
        Task { [weak self, engine] in
            var tracks: [Track] = []
            do { tracks = try await playlist.playable.tracks() } catch is CancellationError {} catch {
                NSLog("Opening a playlist failed: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
            }
            if TrackVerb.isCurrentPlay(play), !tracks.isEmpty {
                engine.loadTracks(tracks)
                engine.playlistName = playlist.name
                self?.opened = playlist
            }
            guard let self else { return }
            // A later one has its own `opening`.
            if self.opening?.play == play { self.opening = nil }
            self.onChange()
        }
    }

    /// Lists the source's playlists again. What they hold may have changed under the same names (a
    /// smart playlist's query), so they are always taken; the skin hears of other names only.
    func refresh() {
        listing?.cancel()
        listing = Task { [weak self, list] in
            let source = LibraryBrowserSource.restored()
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
        opening = nil
    }
}
