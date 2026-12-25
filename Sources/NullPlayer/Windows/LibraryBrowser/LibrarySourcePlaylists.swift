import Foundation

/// A playlist of a library source, as a skin's own playlist chooser lists it (a `.wmz`'s
/// `playlistCollection`, an AIMP skin's playlist tabs).
struct LibrarySourcePlaylist: Equatable, Sendable {
    /// The source's own id for it: a server's playlist id, a local playlist's file URL.
    let id: String
    let name: String
    let playable: LibraryPlayable

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id && lhs.name == rhs.name }

    /// `source`'s playlists. A server's are its manager's cache, or a fetch when nothing has cached
    /// them yet: Plex fills its cache only when the browser's Playlists tab is opened. None when the
    /// fetch fails.
    @MainActor
    static func list(of source: LibraryBrowserSource) async -> [LibrarySourcePlaylist] {
        switch source {
        case .local:
            // The library answers through its own queue, which a scan can hold.
            return await Task.detached {
                MediaLibrary.shared.playlistsSnapshot.map { .init(id: $0.url.absoluteString, name: $0.title, playable: .localPlaylist($0.url)) }
            }.value
        case .plex:
            let manager = PlexManager.shared
            var cached = manager.cachedPlaylists
            if cached.isEmpty { cached = (try? await manager.fetchPlaylists()) ?? [] }
            // A smart playlist is a query over one Plex library section, and one over a
            // section other than the current library cannot be opened: Plex answers 500
            // for its items and 404 for its query (measured 2026-09-24). Listing it gave
            // the skin a playlist that could never play.
            let section = manager.currentLibrary?.id
            // Plex sometimes returns a playlist twice under different ids: once by title, as the browser lists it.
            var seenTitles = Set<String>()
            return cached.filter { playlist in
                guard playlist.isAudioPlaylist else { return false }
                if playlist.smart, let section, let owner = smartPlaylistSection(playlist.content), owner != section { return false }
                return seenTitles.insert(playlist.title.lowercased()).inserted
            }.map { .init(id: $0.id, name: $0.title, playable: .plexPlaylist($0)) }
        case .subsonic:
            let manager = SubsonicManager.shared
            var cached = manager.cachedPlaylists
            if cached.isEmpty { cached = (try? await manager.fetchPlaylists()) ?? [] }
            return cached.map { .init(id: $0.id, name: $0.name, playable: .subsonicPlaylist($0)) }
        case .jellyfin:
            let manager = JellyfinManager.shared
            var cached = manager.cachedPlaylists
            if cached.isEmpty { cached = (try? await manager.fetchPlaylists()) ?? [] }
            return cached.map { .init(id: $0.id, name: $0.name, playable: .jellyfinPlaylist($0)) }
        case .emby:
            let manager = EmbyManager.shared
            var cached = manager.cachedPlaylists
            if cached.isEmpty { cached = (try? await manager.fetchPlaylists()) ?? [] }
            return cached.map { .init(id: $0.id, name: $0.name, playable: .embyPlaylist($0)) }
        case .radio, .youtube:
            return []
        }
    }

    /// The library section a Plex smart playlist queries: its content URI is
    /// `library://…/directory/%2Flibrary%2Fsections%2F<id>%2Fall…`.
    private static func smartPlaylistSection(_ content: String?) -> String? {
        guard let decoded = content?.removingPercentEncoding,
              let range = decoded.range(of: "/library/sections/") else { return nil }
        let id = decoded[range.upperBound...].prefix { $0 != "/" && $0 != "?" }
        return id.isEmpty ? nil : String(id)
    }
}

/// Says when the source the library browser is on changed, or what it holds did: another source
/// picked, a local rescan landed, or the server finished loading its lists.
@MainActor
final class LibrarySourceObserver {
    private var observers: [NSObjectProtocol] = []
    /// The source last seen. `LibraryBrowserSource` has no notification of its own: the browser
    /// writes it to defaults, and a defaults change is compared against this.
    private var source = LibraryBrowserSource.restored()

    init(onChange: @escaping @MainActor () -> Void) {
        // Each notification counts only when it is about the selected source: every server
        // announces its own preload, and reading the Plex lists again because Emby finished
        // loading re-listed playlists and refreshed every window for nothing.
        let sources: [(Notification.Name, (LibraryBrowserSource) -> Bool)] = [
            (MediaLibrary.libraryDidChangeNotification, { if case .local = $0 { true } else { false } }),
            (PlexManager.libraryContentDidPreloadNotification, { if case .plex = $0 { true } else { false } }),
            (SubsonicManager.libraryContentDidPreloadNotification, { if case .subsonic = $0 { true } else { false } }),
            (JellyfinManager.libraryContentDidPreloadNotification, { if case .jellyfin = $0 { true } else { false } }),
            (EmbyManager.libraryContentDidPreloadNotification, { if case .emby = $0 { true } else { false } }),
        ]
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
                guard let self else { return }
                let source = LibraryBrowserSource.restored()
                guard source != self.source else { return }
                self.source = source
                onChange()
            }
        })
    }

    deinit { observers.forEach(NotificationCenter.default.removeObserver) }
}
