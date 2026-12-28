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
    /// Tells the audio host which tracks Reload Tags is about to put in which tracks' rows (old, new),
    /// so each row stays the same entry (`AIMPSkinAudioEngineHost.noteReplacements`).
    var noteReplacements: (([(old: Track.ID, new: Track.ID)]) -> Void)?

    /// Shows or hides the rows' details, for every skin (`AIMPSkinStore.playlistShowsDetails`).
    var toggleDetails: (() -> Void)?

    private var engine: AudioEngine { WindowManager.shared.audioEngine }

    /// The selected rows still in the playlist and shown by the quick search: a command never
    /// reaches a track the search hides. The rows are refreshed first (`shown`): a refresh that
    /// finds the playlist changed clears the selection, which must not be read before it.
    var selection: Set<Int> { selection(shown: shown) }

    /// `selection` among `shown` rows already read, so a command that also needs them refreshes once.
    private func selection(shown: Set<Int>) -> Set<Int> {
        (runtime?.state.lists.playlistSelection ?? []).intersection(shown)
    }

    /// The rows the quick search shows (all of them with no search), in order.
    private var shownRows: [Int] {
        let rows = engine.playlist.indices
        refreshRows?()
        guard let runtime, !runtime.state.lists.playlistSearch.isEmpty else { return Array(rows) }
        return runtime.host.playlistIndices(matching: runtime.state.lists.playlistSearch).filter(rows.contains)
    }

    private var shown: Set<Int> { Set(shownRows) }

    /// Selects `rows` from `anchor`, as one change of the skin's state; the focused row stays (Select
    /// All, Select None and Invert, not measured in AIMP).
    private func select(_ rows: Set<Int>, anchor: Int?) {
        change {
            $0.playlistSelection = rows
            $0.playlistAnchor = anchor
        }
    }

    /// The track File Info is about: the one selected row, else the playing track.
    var fileInfoTrack: Track? {
        let selection = selection
        if selection.count == 1, let row = selection.first { return engine.playlist[row] }
        return engine.currentTrack
    }

    /// NullPlayer's playlist menu over the skin's playlist; `clickedRow` outside the selection is
    /// selected first. After its Show Artist and Show Album, the skin playlist's own Show Track Details.
    func menu(clickedRow: Int?, openPlaylist: @MainActor () -> NSMenuItem? = { SourcePlaylistMenu.shared.item() }) -> NSMenu {
        let menu = PlaylistMenuBuilder.menu(target: self, clickedRow: clickedRow,
                                            state: .init(selectedRows: selection, hasTracks: !engine.playlist.isEmpty),
                                            autoenablesItems: false, openPlaylist: openPlaylist)
        menu.addItem(.separator())
        let details = ClosureMenuItem(title: "Show Track Details") { [weak self] in self?.toggleDetails?() }
        details.state = (runtime?.player.playlistShowsDetails ?? true) ? .on : .off
        menu.addItem(details)
        return menu
    }

    /// A right-click on a row outside the selection: it alone is selected and focused, as a click
    /// selects it (`Lists.select`), and as AIMP 5.40 moves both (4X All-in-One, 2026-12-19).
    func selectForMenu(_ row: Int) { change { $0.select(row) } }

    /// Chooses no row: selection, anchor and focus, as a rebuild of the playlist does (`AIMPSkinRuntime.update`).
    private func clearSelection() { change { $0.select(nil) } }

    /// Changes the skin's lists as one change of its state.
    private func change(_ edit: (inout AIMPSkinState.Lists) -> Void) {
        guard let runtime else { return }
        var lists = runtime.state.lists
        edit(&lists)
        runtime.state.lists = lists
    }

    func playSelected(_ sender: Any?) {
        guard let row = selection.min() else { return }
        engine.playTrack(at: row)
    }

    // MARK: Removing

    // Each clears the selection before it removes, and only when it removes a row: removing the
    // playing row loads the next track in its place, which the runtime selects
    // (`AIMPSkinRuntime.followPlayingRow`), as AIMP 5.40 selects the next row.
    func removeSelected(_ sender: Any?) {
        remove(selection)
    }

    /// The shown rows not selected go; the rows the quick search hides stay with the selection.
    func cropSelection(_ sender: Any?) {
        let shown = shown
        let selected = selection(shown: shown)
        guard !selected.isEmpty else { return }
        remove(shown.subtracting(selected))
    }

    func removeAll(_ sender: Any?) {
        guard !engine.playlist.isEmpty else { return }
        clearSelection()
        engine.clearPlaylist()
    }

    func removeDeadFiles(_ sender: Any?) {
        remove(PlaylistMenuBuilder.deadFileRows())
    }

    private func remove(_ rows: Set<Int>) {
        guard !rows.isEmpty else { return }
        clearSelection()
        PlaylistMenuBuilder.removeTracks(at: rows)
    }

    // MARK: Selecting

    func selectAll(_ sender: Any?) {
        let rows = shownRows
        select(Set(rows), anchor: rows.first)
    }
    func selectNone(_ sender: Any?) { select([], anchor: nil) }
    func invertSelection(_ sender: Any?) {
        let shown = shown
        select(shown.subtracting(selection(shown: shown)), anchor: nil)
    }

    // MARK: Sorting

    func sortByTitle(_ sender: Any?) { engine.sortPlaylist(by: .title) }
    func sortByArtist(_ sender: Any?) { engine.sortPlaylist(by: .artist) }
    func sortByAlbum(_ sender: Any?) { engine.sortPlaylist(by: .album) }
    func sortByFilename(_ sender: Any?) { engine.sortPlaylist(by: .filename) }
    func sortByPath(_ sender: Any?) { engine.sortPlaylist(by: .path) }
    func reverse(_ sender: Any?) { engine.reversePlaylist() }
    func randomize(_ sender: Any?) { engine.shufflePlaylist() }

    // MARK: What AIMP's actions ask of the selection (the maintainer's choices)

    /// The selected tracks, in playlist order.
    private var selectedTracks: [Track] {
        let playlist = engine.playlist
        return selection.sorted().filter(playlist.indices.contains).map { playlist[$0] }
    }

    /// AIMP's queue and bookmarks: the selected tracks added to the end (`addToQueue`) or played next.
    func queueSelected(_ verb: TrackVerb) {
        let tracks = selectedTracks
        guard !tracks.isEmpty else { return }
        verb.perform(tracks)
    }

    /// The selected tracks' file paths, one a line (a stream's URL).
    func copySelectedPaths() {
        let tracks = selectedTracks
        guard !tracks.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(tracks.map { $0.url.isFileURL ? $0.url.path : $0.url.absoluteString }.joined(separator: "\n"),
                                       forType: .string)
    }

    /// The selected local files shown in Finder.
    func showSelectedInFinder() { Self.showInFinder(selectedTracks) }

    /// `tracks`' local files selected in Finder (AIMP's Show in Finder, for the selection or the
    /// playing file); a stream has none, and with none Finder is not opened.
    static func showInFinder(_ tracks: [Track]) {
        let urls = tracks.map(\.url).filter(\.isFileURL)
        if !urls.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(urls) }
    }

    /// The selected plain local files' tags read again, each row replaced where it still is. A cue
    /// sheet's track, or a server's, a radio recording or a YouTube download (`playHistorySource`), is
    /// left alone: read from its file alone it would lose its offsets or its origin. A track holds no library details (rating, play count), so none
    /// are lost.
    func reloadSelectedTags() {
        let files = selectedTracks.filter { $0.playHistorySource == .local && !$0.isCueTrack }.map { (id: $0.id, url: $0.url) }
        guard !files.isEmpty else { return }
        Task.detached(priority: .userInitiated) {
            let reread = files.map { (id: $0.id, track: Track(url: $0.url)) }
            await MainActor.run { [weak self] in
                let engine = WindowManager.shared.audioEngine
                self?.noteReplacements?(reread.map { (old: $0.id, new: $0.track.id) })
                for each in reread { engine.replaceTrack(id: each.id, with: each.track) }
            }
        }
    }

    // MARK: File Info

    /// NullPlayer's File Info sheet on the skin's window, for the selected row, else the playing
    /// track: the menu's item and AIMP's `acPlayableFileShowFileInfoAtCursor` alike.
    func showFileInfo(_ sender: Any?) {
        guard let window, let track = fileInfoTrack else { return }
        PlaylistMenuBuilder.fileInfoAlert(for: track).beginSheetModal(for: window)
    }
}
