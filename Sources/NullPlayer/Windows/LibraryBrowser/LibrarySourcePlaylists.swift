import Foundation

/// A playlist of a library source, as a skin's own playlist chooser lists it (a `.wmz`'s
/// `playlistCollection`, an AIMP skin's playlist tabs).
struct LibrarySourcePlaylist: Sendable {
    /// The source's own id for it: a server's playlist id, a local playlist's file URL.
    let id: String
    let name: String
    let playable: LibraryPlayable

    /// `source`'s playlists. A server's are its manager's cache, or a fetch when nothing has cached
    /// them yet: Plex fills its cache only when the browser's Playlists tab is opened. Throws when that fails.
    /// They are the server's its manager is connected to, which may not be `source`'s:
    /// `SourcePlaylists` asks `source.isConnected` before and after; a `.wmz`'s catalog does not.
    @MainActor
    static func list(of source: LibraryBrowserSource) async throws -> [LibrarySourcePlaylist] {
        func cached<T>(_ cached: [T], orFetched fetch: () async throws -> [T]) async throws -> [T] {
            cached.isEmpty ? try await fetch() : cached
        }
        switch source {
        case .local:
            // The library answers through its own queue, which a scan can hold.
            return await Task.detached {
                MediaLibrary.shared.playlistsSnapshot.map { .init(id: $0.url.absoluteString, name: $0.title, playable: .localPlaylist($0.url)) }
            }.value
        case .plex:
            let manager = PlexManager.shared
            let playlists = try await cached(manager.cachedPlaylists, orFetched: manager.fetchPlaylists)
            // A smart playlist is a query over one Plex library section, and one over a
            // section other than the current library cannot be opened: Plex answers 500
            // for its items and 404 for its query (measured 2026-09-24). Listing it gave
            // the skin a playlist that could never play.
            let section = manager.currentLibrary?.id
            return playlists.filter { playlist in
                guard playlist.isAudioPlaylist else { return false }
                guard playlist.smart, let section,
                      let owner = playlist.librarySectionID else { return true }
                return owner == section
            }.map { .init(id: $0.id, name: $0.title, playable: .plexPlaylist($0)) }
        case .subsonic:
            let manager = SubsonicManager.shared
            return try await cached(manager.cachedPlaylists, orFetched: manager.fetchPlaylists)
                .map { .init(id: $0.id, name: $0.name, playable: .subsonicPlaylist($0)) }
        case .jellyfin:
            let manager = JellyfinManager.shared
            return try await cached(manager.cachedPlaylists, orFetched: manager.fetchPlaylists)
                .map { .init(id: $0.id, name: $0.name, playable: .jellyfinPlaylist($0)) }
        case .emby:
            let manager = EmbyManager.shared
            return try await cached(manager.cachedPlaylists, orFetched: manager.fetchPlaylists)
                .map { .init(id: $0.id, name: $0.name, playable: .embyPlaylist($0)) }
        case .radio, .youtube:
            return []
        }
    }
}

/// Says when the source the library browser is on changed, or what it holds did: another source
/// picked, a local rescan landed, the server finished loading its lists, or its playlists changed.
@MainActor
final class LibrarySourceObserver {
    private var observers: [NSObjectProtocol] = []

    /// `listed`: the source the owner last listed. `LibraryBrowserSource` has no notification of its own:
    /// the browser writes it to defaults, and a defaults change is compared against this. The owner's, not
    /// one kept here: a change it could not take yet is told again at the next write. `hearsConnections`:
    /// told of the source's server connecting and disconnecting too.
    init(listed: @escaping @MainActor () -> LibraryBrowserSource?, hearsConnections: Bool = false,
         onChange: @escaping @MainActor () -> Void) {
        // Each notification counts only when it is about the selected source: every server
        // announces its own preload, and reading the Plex lists again because Emby finished
        // loading re-listed playlists and refreshed every window for nothing.
        var sources: [(Notification.Name, (LibraryBrowserSource) -> Bool)] = [
            (MediaLibrary.libraryDidChangeNotification, { if case .local = $0 { true } else { false } }),
            (PlexManager.libraryContentDidPreloadNotification, { if case .plex = $0 { true } else { false } }),
            (SubsonicManager.libraryContentDidPreloadNotification, { if case .subsonic = $0 { true } else { false } }),
            (JellyfinManager.libraryContentDidPreloadNotification, { if case .jellyfin = $0 { true } else { false } }),
            (EmbyManager.libraryContentDidPreloadNotification, { if case .emby = $0 { true } else { false } }),
            (PlexManager.playlistsDidChangeNotification, { if case .plex = $0 { true } else { false } }),
            (SubsonicManager.playlistsDidChangeNotification, { if case .subsonic = $0 { true } else { false } }),
            (JellyfinManager.playlistsDidChangeNotification, { if case .jellyfin = $0 { true } else { false } }),
            (EmbyManager.playlistsDidChangeNotification, { if case .emby = $0 { true } else { false } }),
        ]
        if hearsConnections {
            sources += [
                (PlexManager.connectionStateDidChangeNotification, { if case .plex = $0 { true } else { false } }),
                (SubsonicManager.connectionStateDidChangeNotification, { if case .subsonic = $0 { true } else { false } }),
                (JellyfinManager.connectionStateDidChangeNotification, { if case .jellyfin = $0 { true } else { false } }),
                (EmbyManager.connectionStateDidChangeNotification, { if case .emby = $0 { true } else { false } }),
            ]
        }
        for (name, concerns) in sources {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated {
                    guard concerns(LibraryBrowserSource.restored()) else { return }
                    onChange()
                }
            })
        }
        // Defaults are written off main too, and a `queue: .main` observer makes that writer wait for
        // main: it hops there without waiting.
        observers.append(NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil,
                                                                queue: nil) { [weak self] _ in
            DispatchQueue.main.async {
                guard self != nil, LibraryBrowserSource.restored() != listed() else { return }
                onChange()
            }
        })
    }

    deinit { observers.forEach(NotificationCenter.default.removeObserver) }
}
