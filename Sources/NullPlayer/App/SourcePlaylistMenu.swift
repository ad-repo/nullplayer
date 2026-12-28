import AppKit

/// **Open Playlist ▸** in the playlist menus of every skin family but `.wmz`, whose skins have their own catalog:
/// the library source's playlists. None are looked up before the first menu opens; from then on they follow the source.
@MainActor
final class SourcePlaylistMenu {
    /// Replaced in tests.
    static var shared = SourcePlaylistMenu(playlists: .shared)

    private let playlists: SourcePlaylists
    /// The submenu that says "Loading…". It is filled where it is, as a menu can stay open for longer.
    private weak var waiting: NSMenu?
    private var observer: NSObjectProtocol?

    init(playlists: SourcePlaylists) {
        self.playlists = playlists
        observer = NotificationCenter.default.addObserver(forName: SourcePlaylists.didChangeNotification, object: playlists, queue: nil) { [weak self] _ in
            MainActor.assumeIsolated { self?.fillWaiting() }
        }
    }

    deinit { observer.map(NotificationCenter.default.removeObserver) }

    /// Nil for a source without playlists, or whose server isn't connected.
    func item() -> NSMenuItem? {
        playlists.follow()
        guard playlists.names.isEmpty, playlists.isListing else { return PlaylistMenuBuilder.openPlaylistItem(items()) }
        let item = PlaylistMenuBuilder.openPlaylistItem([Self.note("Loading…")])
        waiting = item?.submenu
        return item
    }

    private func fillWaiting() {
        guard let waiting, !playlists.isListing else { return }
        self.waiting = nil
        let items = items()
        waiting.items = !items.isEmpty ? items : [Self.note(playlists.hasFailed ? "Couldn't Load Playlists" : "No Playlists")]
    }

    private func items() -> [NSMenuItem] {
        let open = playlists.openID
        return PlaylistMenuBuilder.openItems(playlists.names.map { playlist in
            (playlist.name, playlist.id == open, { [weak playlists] in playlists?.open(playlist.id) })
        })
    }

    private static func note(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }
}
