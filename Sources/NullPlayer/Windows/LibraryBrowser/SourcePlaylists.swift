import Foundation
import NullPlayerCore

/// The playlists of the source the library browser is on, for an AIMP skin's playlist tabs and **Open Playlist ▸**
/// (`SourcePlaylistMenu`), and the one the queue was loaded from. NullPlayer has one queue: opening a playlist
/// replaces it, as the library browser's Play and Replace Queue does.
@MainActor
final class SourcePlaylists {
    /// The app's. A `.wmz` skin's scripts read their own catalog of them (`WMPLibrarySource`).
    static let shared = SourcePlaylists(engine: WindowManager.shared.audioEngine)
    /// Posted on main, by the instance: other `names`, another `openingID`, or an answer that leaves no names.
    static let didChangeNotification = Notification.Name("SourcePlaylistsDidChange")

    struct Name: Equatable, Sendable {
        let id: String
        let name: String
    }

    /// Told the source's own id for a playlist (`LibrarySourcePlaylist.id`) just before it replaces the queue.
    typealias WillPlay = @MainActor (String) async -> Void

    private let engine: AudioEngine
    private let list: (LibraryBrowserSource) async throws -> [LibrarySourcePlaylist]
    /// The playlists of `source`, each with what a queue loaded from it is known by.
    private var playlists: [(queue: QueuePlaylist, listed: LibrarySourcePlaylist)] = []
    private var observer: LibrarySourceObserver?
    private var listing: Task<Void, Never>?
    /// The source last asked for its playlists; only its are listed.
    private var source: LibraryBrowserSource?
    /// Clears `openingID` as soon as another play starts.
    private var superseded: NSObjectProtocol?
    /// The playlist being opened: a server's of 16,000 tracks takes seconds. None once another play started.
    private(set) var openingID: String?
    /// The source is being asked, and the last answer was an error: a menu says so.
    private(set) var isListing = false
    private(set) var hasFailed = false

    /// `list`: a source's playlists; a test passes its own.
    init(engine: AudioEngine, list: @escaping (LibraryBrowserSource) async throws -> [LibrarySourcePlaylist] = LibrarySourcePlaylist.list(of:)) {
        self.engine = engine
        self.list = list
        superseded = NotificationCenter.default.addObserver(forName: TrackVerb.playsSupersededNotification, object: nil, queue: nil) { [weak self] _ in
            MainActor.assumeIsolated { self?.endOpening() }
        }
    }

    deinit { superseded.map(NotificationCenter.default.removeObserver) }

    /// Lists them, and from then on follows the source: for the first who shows them, as for a server it is a
    /// request. A list that failed is asked for again.
    func follow() {
        if observer == nil {
            observer = LibrarySourceObserver(listed: { [weak self] in self?.source }, hearsConnections: true) { [weak self] in self?.refresh() }
        } else if !hasFailed { return }
        refresh()
    }

    /// `playlists` as a menu or a snapshot carries them, each by its queue's ID (`QueuePlaylist.id`), made once per list.
    private(set) var names: [Name] = []

    /// The playlist being opened, else the one the queue was loaded from, which may be none of `names`.
    var openID: String? { openingID ?? engine.queuePlaylist?.id }

    /// Replaces the queue with the playlist and plays it, as the library browser's Play and Replace Queue
    /// does, but for one with no track that can be loaded, or whose server was switched meanwhile, its
    /// tracks then the other's: that leaves the queue as it is.
    func open(_ id: String, willPlay: WillPlay? = nil) {
        guard id != openingID, let source, source.isConnected, let playlist = playlists.first(where: { $0.queue.id == id }) else { return }
        TrackVerb.playAndReplaceQueue.run({ [weak self] in
            let tracks = try await playlist.listed.playable.tracks()
            guard source.isConnected, tracks.contains(where: AudioEngine.isLoadable) else { return nil }
            if self?.openingID == id { await willPlay?(playlist.listed.id) }
            return tracks
        }, of: playlist.queue, on: engine) { [weak self] in self?.endOpening() }
        // After the play began, which ended the one before.
        openingID = id
        tellOfChange()
    }

    private func endOpening() {
        guard openingID != nil else { return }
        openingID = nil
        tellOfChange()
    }

    private func tellOfChange() { NotificationCenter.default.post(name: Self.didChangeNotification, object: self) }

    /// Lists the source's playlists again. What they hold may have changed under the same names (a
    /// smart playlist's query), so they are always taken; the skin hears of other names only. A failed
    /// fetch does not say the source has none: those already listed of it stay. Another source's go at
    /// once, and a server's while it is not the one connected: they would be asked of the one that is. The
    /// observer tells when it connects.
    func refresh() {
        listing?.cancel()
        let source = LibraryBrowserSource.restored(), isAnother = source != self.source
        self.source = source
        isListing = source.hasPlaylists && source.isConnected
        hasFailed = false
        if isAnother || !isListing { show([], of: source) }
        guard isListing else { return }
        listing = Task { [weak self, list] in
            let found = try? await list(source)
            guard let self, !Task.isCancelled else { return }
            isListing = false
            // Whoever is connected answers: not the source's playlists if that changed meanwhile.
            if let found, source.isConnected { show(found, of: source) } else {
                hasFailed = true
                if names.isEmpty { tellOfChange() }
            }
        }
    }

    private func show(_ found: [LibrarySourcePlaylist], of source: LibraryBrowserSource) {
        playlists = []
        var names: [Name] = []
        for playlist in Self.listed(found, of: source) {
            guard let queue = playlist.playable.queuePlaylist else { continue }
            playlists.append((queue, playlist))
            names.append(.init(id: queue.id, name: playlist.name))
        }
        guard names != self.names || (names.isEmpty && !isListing) else { return }
        self.names = names
        tellOfChange()
    }

    /// `playlists` by name, Plex's once by title, as the library browser lists them.
    static func listed(_ playlists: [LibrarySourcePlaylist], of source: LibraryBrowserSource) -> [LibrarySourcePlaylist] {
        var playlists = playlists
        if case .plex = source { playlists = PlexIdentity.uniquePlaylists(playlists, title: \.name) }
        return playlists.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}
