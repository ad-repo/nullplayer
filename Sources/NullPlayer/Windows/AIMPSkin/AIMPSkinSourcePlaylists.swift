import Foundation
import NullPlayerCore

/// The playlists of the source the library browser is on, for a skin's playlist tabs, and the one the
/// queue was loaded from. NullPlayer has one queue: opening a playlist replaces it, as the library
/// browser's Play and Replace Queue does.
@MainActor
final class AIMPSkinSourcePlaylists {
    private let engine: AudioEngine
    private let onChange: () -> Void
    private let list: (LibraryBrowserSource) async throws -> [LibrarySourcePlaylist]
    /// The playlists listed, each with what a queue loaded from it is known by, as it was then: a server's
    /// takes in the server, and the one connected may change before the next list lands.
    private var playlists: [(queue: QueuePlaylist, playable: LibraryPlayable)] = []
    private var observer: LibrarySourceObserver?
    private var listing: Task<Void, Never>?
    /// The source last asked for its playlists.
    private var source: LibraryBrowserSource?
    /// The source `playlists` are of.
    private var listedSource: LibraryBrowserSource?
    /// Clears `openingID` as soon as another play starts.
    private var superseded: NSObjectProtocol?
    /// The playlist being opened: a server's of 16,000 tracks takes seconds. None once another play started.
    private(set) var openingID: String?

    /// `list`: a source's playlists; a test passes its own.
    init(engine: AudioEngine, list: @escaping (LibraryBrowserSource) async throws -> [LibrarySourcePlaylist] = LibrarySourcePlaylist.list(of:),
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

    /// `playlists` as a snapshot carries them, each by its queue's ID (`QueuePlaylist.id`), made once per list.
    private(set) var names: [AIMPSkinPlayerSnapshot.SourcePlaylist] = []

    /// Replaces the queue with the playlist and plays it, as the library browser's Play and Replace Queue
    /// does, but for one with no tracks: that leaves the queue as it is.
    func open(_ id: String) {
        guard id != openingID, let playlist = playlists.first(where: { $0.queue.id == id }) else { return }
        TrackVerb.playAndReplaceQueue.run({
            let tracks = try await playlist.playable.tracks()
            return tracks.isEmpty ? nil : tracks
        }, of: playlist.queue, on: engine) { [weak self] in self?.endOpening() }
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
    /// smart playlist's query), so they are always taken; the skin hears of other names only. A failed
    /// fetch does not say the source has none: those already listed of it stay.
    func refresh() {
        listing?.cancel()
        let source = LibraryBrowserSource.restored()
        self.source = source
        listing = Task { [weak self, list] in
            let found = try? await list(source)
            guard !Task.isCancelled, let self, found != nil || source != self.listedSource else { return }
            self.listedSource = source
            self.playlists = []
            var names: [AIMPSkinPlayerSnapshot.SourcePlaylist] = []
            for playlist in Self.listed(found ?? [], of: source) {
                guard let queue = playlist.playable.queuePlaylist else { continue }
                self.playlists.append((queue, playlist.playable))
                names.append(.init(id: queue.id, name: playlist.name))
            }
            guard names != self.names else { return }
            self.names = names
            self.onChange()
        }
    }

    /// `playlists` by name, Plex's once by title, as the library browser lists them.
    static func listed(_ playlists: [LibrarySourcePlaylist], of source: LibraryBrowserSource) -> [LibrarySourcePlaylist] {
        var playlists = playlists
        if case .plex = source { playlists = PlexIdentity.uniquePlaylists(playlists, title: \.name) }
        return playlists.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func clear() {
        listing?.cancel()
        listing = nil
        listedSource = nil
        playlists = []
        names = []
        openingID = nil
    }
}
