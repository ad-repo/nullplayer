import AppKit

/// The queue commands the skin's own playlist answers: NullPlayer's playlist menu
/// (`PlaylistMenuBuilder`) on a right-click over its rows and behind its `pmPlaylistMain` / `pmMisc`
/// keys, and the Remove and Misc section menus behind `pmDelete` and `pmSorting`, as `.wal`'s
/// `WinampModernPlaylistMenuTarget` answers its `PE_*` buttons. The selection is the skin's
/// (`AIMPSkinState.Lists.playlistSelection`); File Info is NullPlayer's sheet (`fileInfoAlert`).
///
/// One per window controller; `runtime` is the skin running now and `window` the one the last menu
/// opened over, which a sheet attaches to.
@MainActor
final class AIMPSkinPlaylistMenuTarget: NSObject, PlaylistMenuTarget {
    weak var runtime: AIMPSkinRuntime?
    weak var window: NSWindow?
    /// Brings the runtime's playlist rows up to the engine's playlist now, when a change is still to
    /// land: the snapshot is otherwise rebuilt a turn after a change, and a command between the two
    /// would read the old row numbers. Nothing to do when the rows are current.
    var refreshRows: (() -> Void)?

    private var engine: AudioEngine { WindowManager.shared.audioEngine }

    /// The selected rows still in the playlist and shown by the quick search: a command never
    /// reaches a track the search hides. The rows are refreshed first (`shown`): a refresh that
    /// finds the playlist changed clears the selection, which must not be read before it.
    var selection: Set<Int> {
        let shown = shown
        return (runtime?.state.lists.playlistSelection ?? []).intersection(shown)
    }

    /// The rows the quick search shows (all of them with no search), in order.
    private var shownRows: [Int] {
        let rows = engine.playlist.indices
        refreshRows?()
        guard let runtime, !runtime.state.lists.playlistSearch.isEmpty else { return Array(rows) }
        return runtime.host.playlistIndices(matching: runtime.state.lists.playlistSearch).filter(rows.contains)
    }

    private var shown: Set<Int> { Set(shownRows) }

    /// Selects `rows` from `anchor`, as one change of the skin's state.
    private func select(_ rows: Set<Int>, anchor: Int?) {
        guard let runtime else { return }
        var lists = runtime.state.lists
        lists.playlistSelection = rows
        lists.playlistAnchor = anchor
        runtime.state.lists = lists
    }

    /// The track File Info is about: the one selected row, else the playing track.
    var fileInfoTrack: Track? {
        let selection = selection
        if selection.count == 1, let row = selection.first { return engine.playlist[row] }
        return engine.currentTrack
    }

    /// NullPlayer's playlist menu over the skin's playlist; `clickedRow` outside the selection is
    /// selected first.
    func menu(clickedRow: Int?) -> NSMenu {
        PlaylistMenuBuilder.menu(target: self, clickedRow: clickedRow,
                                 state: .init(selectedRows: selection, hasTracks: !engine.playlist.isEmpty),
                                 autoenablesItems: false)
    }

    func selectForMenu(_ row: Int) { select([row], anchor: row) }

    func playSelected(_ sender: Any?) {
        guard let row = selection.min() else { return }
        engine.playTrack(at: row)
    }

    // MARK: Removing

    func removeSelected(_ sender: Any?) {
        PlaylistMenuBuilder.removeTracks(at: selection)
        select([], anchor: nil)
    }

    /// The shown rows not selected go; the rows the quick search hides stay with the selection.
    func cropSelection(_ sender: Any?) {
        let shown = shown, selected = selection
        guard !selected.isEmpty else { return }
        PlaylistMenuBuilder.cropPlaylist(to: selected.union(Set(engine.playlist.indices).subtracting(shown)))
        select([], anchor: nil)
    }

    func removeAll(_ sender: Any?) {
        engine.clearPlaylist()
        select([], anchor: nil)
    }

    func removeDeadFiles(_ sender: Any?) {
        PlaylistMenuBuilder.removeDeadFiles()
        select([], anchor: nil)
    }

    // MARK: Selecting

    func selectAll(_ sender: Any?) {
        let rows = shownRows
        select(Set(rows), anchor: rows.first)
    }
    func selectNone(_ sender: Any?) { select([], anchor: nil) }
    func invertSelection(_ sender: Any?) {
        select(shown.subtracting(selection), anchor: nil)
    }

    // MARK: Sorting

    func sortByTitle(_ sender: Any?) { engine.sortPlaylist(by: .title) }
    func sortByArtist(_ sender: Any?) { engine.sortPlaylist(by: .artist) }
    func sortByAlbum(_ sender: Any?) { engine.sortPlaylist(by: .album) }
    func sortByFilename(_ sender: Any?) { engine.sortPlaylist(by: .filename) }
    func sortByPath(_ sender: Any?) { engine.sortPlaylist(by: .path) }
    func reverse(_ sender: Any?) { engine.reversePlaylist() }
    func randomize(_ sender: Any?) { engine.shufflePlaylist() }

    // MARK: File Info

    /// NullPlayer's File Info sheet on the skin's window, for the selected row, else the playing
    /// track: the menu's item and AIMP's `acPlayableFileShowFileInfoAtCursor` alike.
    func showFileInfo(_ sender: Any?) {
        guard let window, let track = fileInfoTrack else { return }
        PlaylistMenuBuilder.fileInfoAlert(for: track).beginSheetModal(for: window)
    }
}
