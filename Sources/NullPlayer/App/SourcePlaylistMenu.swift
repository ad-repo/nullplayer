import AppKit
import NullPlayerCore

/// **Open Playlist ▸**, below Play in the playlist menu of the skins that list no playlists themselves (NullPlayer's
/// Playlist window, a `.wal` playlist, a Plexamp queue, an AIMP skin without tabs): the library source's, as an
/// AIMP skin's tabs have them. None are looked up before the first menu opens; from then on they follow the source.
@MainActor
final class SourcePlaylistMenu {
    /// Replaced in tests.
    static var shared = SourcePlaylistMenu(playlists: AIMPSkinSourcePlaylists(engine: WindowManager.shared.audioEngine, onChange: {}),
                                           engine: WindowManager.shared.audioEngine)

    private let playlists: AIMPSkinSourcePlaylists
    private let engine: AudioEngine
    /// The submenu that says "Loading…". It is filled where it is, as a menu can stay open for longer.
    private weak var waiting: NSMenu?

    init(playlists: AIMPSkinSourcePlaylists, engine: AudioEngine) {
        self.playlists = playlists
        self.engine = engine
        playlists.onListed = { [weak self] in self?.fillWaiting() }
    }

    /// Nothing for a source without playlists, or whose server isn't connected. `belowPlay` in a song list's menu.
    func offer(in menu: NSMenu, belowPlay: Bool) {
        playlists.isShown = true
        if playlists.hasFailed { playlists.refresh() }
        if !playlists.names.isEmpty {
            PlaylistMenuBuilder.offerPlaylists(items(), in: menu, belowPlay: belowPlay)
        } else if playlists.isListing {
            waiting = PlaylistMenuBuilder.offerPlaylists([Self.note("Loading…")], in: menu, belowPlay: belowPlay)
        }
    }

    private func fillWaiting() {
        guard let waiting else { return }
        self.waiting = nil
        let items = items()
        waiting.items = !items.isEmpty ? items : [Self.note(playlists.hasFailed ? "Couldn't Load Playlists" : "No Playlists")]
    }

    /// By letter once they are many, the open one checked.
    private func items() -> [NSMenuItem] {
        let open = playlists.openingID ?? engine.queuePlaylist?.id
        return ContextMenuBuilder.groupedAlphabetically(playlists.names.map { playlist in
            let id = playlist.id
            let item = ClosureMenuItem(title: playlist.name) { [weak playlists] in playlists?.open(id) }
            item.state = id == open ? .on : .off
            return item
        }, over: PlaylistMenuBuilder.flatPlaylistLimit)
    }

    private static func note(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }
}
