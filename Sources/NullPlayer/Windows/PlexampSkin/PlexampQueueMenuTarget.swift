import AppKit

/// NullPlayer's playlist menu (`PlaylistMenuBuilder`) on a right-click over a Plexamp skin's queue rows,
/// as the other families' playlists have it. A skin draws no selection, so the menu acts on the row
/// clicked; Select All and Invert carry over to the next menu opened inside what they chose.
@MainActor
final class PlexampQueueMenuTarget: NSObject, PlaylistMenuTarget {
    private var selected: Set<Int> = []
    private var engine: AudioEngine { WindowManager.shared.audioEngine }

    /// The menu for the queue's `row` (its playlist index, `queueIndex`).
    func menu(row: Int) -> NSMenu {
        let menu = PlaylistMenuBuilder.menu(target: self, clickedRow: row,
                                            state: .init(selectedRows: selected, hasTracks: !engine.playlist.isEmpty),
                                            autoenablesItems: false)
        SourcePlaylistMenu.shared.offer(in: menu, belowPlay: true)
        return menu
    }

    func selectForMenu(_ row: Int) { selected = [row] }
    func playSelected(_ sender: Any?) { if let i = selected.min() { engine.playTrack(at: i) } }
    func removeSelected(_ sender: Any?) { PlaylistMenuBuilder.removeTracks(at: selected); selected = [] }
    func cropSelection(_ sender: Any?) { PlaylistMenuBuilder.cropPlaylist(to: selected); selected = [] }
    func removeAll(_ sender: Any?) { engine.clearPlaylist(); selected = [] }
    func removeDeadFiles(_ sender: Any?) { PlaylistMenuBuilder.removeDeadFiles(); selected = [] }
    func selectAll(_ sender: Any?) { selected = Set(engine.playlist.indices) }
    func selectNone(_ sender: Any?) { selected = [] }
    func invertSelection(_ sender: Any?) { selected = Set(engine.playlist.indices).subtracting(selected) }
    func sortByTitle(_ sender: Any?) { engine.sortPlaylist(by: .title) }
    func sortByArtist(_ sender: Any?) { engine.sortPlaylist(by: .artist) }
    func sortByAlbum(_ sender: Any?) { engine.sortPlaylist(by: .album) }
    func sortByFilename(_ sender: Any?) { engine.sortPlaylist(by: .filename) }
    func sortByPath(_ sender: Any?) { engine.sortPlaylist(by: .path) }
    func reverse(_ sender: Any?) { engine.reversePlaylist() }
    func randomize(_ sender: Any?) { engine.shufflePlaylist() }
    func showFileInfo(_ sender: Any?) { if let i = selected.min() { PlaylistMenuBuilder.showFileInfo(forTrackAt: i) } }
}
