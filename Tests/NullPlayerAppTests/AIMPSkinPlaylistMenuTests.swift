import XCTest
@testable import NullPlayer

/// The skin's own playlist selects as NullPlayer's playlists do (click, Shift, Command) and opens
/// NullPlayer's playlist menu over that selection (`AIMPSkinPlaylistMenuTarget`). Tracks are
/// placeholders that never play; the queue is emptied again after each test.
@MainActor
final class AIMPSkinPlaylistMenuTests: XCTestCase {
    private var engine: AudioEngine { WindowManager.shared.audioEngine }

    override func tearDown() async throws {
        engine.clearPlaylist()
    }

    func testAClickSelectsShiftExtendsAndCommandToggles() {
        var lists = AIMPSkinState.Lists()
        lists.select(2)
        XCTAssertEqual(lists.playlistSelection, [2])
        lists.select(5, extending: true)
        XCTAssertEqual(lists.playlistSelection, [2, 3, 4, 5], "from the anchor")
        lists.select(0, extending: true)
        XCTAssertEqual(lists.playlistSelection, [0, 1, 2], "the anchor stays")
        lists.select(7, toggling: true)
        XCTAssertEqual(lists.playlistSelection, [0, 1, 2, 7])
        lists.select(1, toggling: true)
        XCTAssertEqual(lists.playlistSelection, [0, 2, 7])
        lists.select(nil)
        XCTAssertEqual(lists.playlistSelection, [])
        XCTAssertNil(lists.playlistAnchor)
        lists.select(3)
        lists.select(5, toggling: true)
        lists.setSearch(.playlist, "x", shown: [0, 5, 6])
        XCTAssertEqual(lists.playlistSelection, [5], "a chosen row the search hides is no longer chosen; one it shows stays")
        XCTAssertEqual(lists.playlistAnchor, 5)
        lists.setSearch(.playlist, "xy", shown: [6])
        XCTAssertEqual(lists.playlistSelection, [])
        XCTAssertNil(lists.playlistAnchor)
        XCTAssertNil(lists.playlistFocus)
    }

    func testTheMenuActsOnTheSelectionAndARightClickedRowJoinsIt() throws {
        let (target, runtime) = try make(tracks: 4)
        runtime.state.lists.playlistSelection = [1, 2]

        var menu = target.menu(clickedRow: 2)
        XCTAssertEqual(runtime.state.lists.playlistSelection, [1, 2], "a row inside the selection keeps it")
        XCTAssertFalse(try XCTUnwrap(menu.item(withTitle: "File Info...")).isEnabled, "File Info is for one row")

        menu = target.menu(clickedRow: 3)
        XCTAssertEqual(runtime.state.lists.playlistSelection, [3], "a row outside it is selected first")
        XCTAssertTrue(try XCTUnwrap(menu.item(withTitle: "File Info...")).isEnabled)
        XCTAssertEqual(target.fileInfoTrack?.title, "Track 3")

        runtime.state.lists.playlistSelection = [0, 2]
        target.removeSelected(nil)
        XCTAssertEqual(engine.playlist.map(\.title), ["Track 1", "Track 3"])
        XCTAssertEqual(runtime.state.lists.playlistSelection, [])

        runtime.state.lists.playlistSelection = [1]
        target.cropSelection(nil)
        XCTAssertEqual(engine.playlist.map(\.title), ["Track 3"])
    }

    /// Show Track Details is ticked by what the rows show, and choosing it asks for the other.
    func testTheMenuShowsAndTogglesTheTrackDetails() throws {
        let (target, runtime) = try make(tracks: 1)
        var toggles = 0
        target.toggleDetails = { toggles += 1 }
        let shown = target.menu(clickedRow: nil)
        let index = shown.indexOfItem(withTitle: "Show Track Details")
        XCTAssertEqual(try XCTUnwrap(shown.item(at: index)).state, .on)
        shown.performActionForItem(at: index)
        XCTAssertEqual(toggles, 1)

        var player = runtime.player
        player.playlistShowsDetails = false
        runtime.update(player: player)
        XCTAssertEqual(target.menu(clickedRow: nil).item(withTitle: "Show Track Details")?.state, .off)
    }

    /// With a quick search, Select All and Invert Selection reach only the rows it shows, so Remove
    /// Selected cannot take a hidden track: here the search shows none of them.
    func testSelectionCommandsStayInsideTheQuickSearch() throws {
        let (target, runtime) = try make(tracks: 4)
        runtime.state.lists.playlistSearch = "no such track"
        target.selectAll(nil)
        XCTAssertEqual(runtime.state.lists.playlistSelection, [])
        target.invertSelection(nil)
        XCTAssertEqual(runtime.state.lists.playlistSelection, [], "the hidden tracks stay out")
        runtime.state.lists.playlistSelection = [0, 1]
        target.removeSelected(nil)
        XCTAssertEqual(engine.playlist.count, 4, "a hidden selected track is not removed")
    }

    /// A search that matches one row: Select All takes only it, Invert Selection stays inside the
    /// match, and Remove Selected keeps every track the search hides.
    func testSelectionCommandsActOnlyOnTheRowsASearchShows() throws {
        let (target, runtime) = try make(tracks: 4)
        target.refreshRows = { [engine] in
            var player = AIMPSkinPlayerSnapshot()
            player.playlist = .init(rows: engine.playlist.map { .init(title: $0.title ?? "", seconds: 0) }, generation: 1)
            runtime.update(player: player)
        }
        runtime.state.lists.playlistSearch = "Track 1"
        target.selectAll(nil)
        XCTAssertEqual(runtime.state.lists.playlistSelection, [1])
        target.invertSelection(nil)
        XCTAssertEqual(runtime.state.lists.playlistSelection, [], "inverted within the one match")
        target.invertSelection(nil)
        XCTAssertEqual(runtime.state.lists.playlistSelection, [1])
        runtime.state.lists.playlistSelection = [0, 1, 3]
        target.removeSelected(nil)
        XCTAssertEqual(engine.playlist.map(\.title), ["Track 0", "Track 2", "Track 3"], "only the shown track goes")
    }

    /// The selection is read after the rows are refreshed: a reorder the refresh finds clears it, so
    /// Remove Selected cannot take the track that moved under the selected row.
    func testTheSelectionIsReadAfterTheRowsAreRefreshed() throws {
        let (target, runtime) = try make(tracks: 2)
        var generation = 0
        target.refreshRows = { [engine] in
            generation += 1
            var player = AIMPSkinPlayerSnapshot()
            player.playlist = .init(rows: engine.playlist.map { .init(title: $0.title ?? "", seconds: 0) }, generation: generation)
            runtime.update(player: player)
        }
        runtime.state.lists.playlistSearch = "Track"
        target.selectAll(nil)
        runtime.state.lists.playlistSelection = [0]
        engine.reversePlaylist()
        target.removeSelected(nil)
        XCTAssertEqual(engine.playlist.count, 2, "the reorder cleared the selection before it was read")
        XCTAssertEqual(runtime.state.lists.playlistSelection, [])
    }

    /// With no quick search too: a reorder the refresh finds clears the selection before it is read.
    func testTheSelectionIsReadAfterTheRowsAreRefreshedWithoutASearch() throws {
        let (target, runtime) = try make(tracks: 2)
        var generation = 0
        target.refreshRows = { [engine] in
            generation += 1
            var player = AIMPSkinPlayerSnapshot()
            player.playlist = .init(rows: engine.playlist.map { .init(title: $0.title ?? "", seconds: 0) }, generation: generation)
            runtime.update(player: player)
        }
        target.selectAll(nil)
        runtime.state.lists.playlistSelection = [0]
        engine.reversePlaylist()
        target.removeSelected(nil)
        XCTAssertEqual(engine.playlist.count, 2, "the reorder cleared the selection before it was read")
        XCTAssertEqual(runtime.state.lists.playlistSelection, [])
    }

    /// Crop Selection removes the shown rows not selected, and keeps the ones the search hides.
    func testCropKeepsTheRowsTheSearchHides() throws {
        let (target, runtime) = try make(tracks: 12)
        target.refreshRows = { [engine] in
            var player = AIMPSkinPlayerSnapshot()
            player.playlist = .init(rows: engine.playlist.map { .init(title: $0.title ?? "", seconds: 0) }, generation: 1)
            runtime.update(player: player)
        }
        runtime.state.lists.playlistSearch = "1"
        target.selectAll(nil)
        XCTAssertEqual(runtime.state.lists.playlistSelection, [1, 10, 11])
        runtime.state.lists.playlistSelection = [10]
        target.cropSelection(nil)
        XCTAssertEqual(engine.playlist.map(\.title), (0..<12).filter { $0 != 1 && $0 != 11 }.map { "Track \($0)" })
    }

    /// A rebuild that only fills in sizes keeps the selection; two tracks of one title and length
    /// from different folders, swapped, or of sizes already known, do not; nor two entries of one
    /// file swapped in the same rebuild that fills their sizes in (its `order` moved).
    func testOnlyAFilledInSizeKeepsTheSelection() {
        typealias Playlist = AIMPSkinPlayerSnapshot.Playlist
        typealias Row = Playlist.Row
        func moved(_ new: [Row], _ old: [Row], reordered: Bool = false) -> Bool {
            AIMPSkinRuntime.onlySizesMoved(Playlist(rows: new, generation: 2, order: reordered ? 1 : 0), Playlist(rows: old, generation: 1))
        }
        let a = Row(title: "Mix", seconds: 60, group: "A"), b = Row(title: "Mix", seconds: 60, group: "B")
        var sizedA = a, sizedB = b
        sizedA.bytes = 10
        sizedB.bytes = 20
        XCTAssertTrue(moved([sizedA, sizedB], [a, b]))
        XCTAssertFalse(moved([b, a], [a, b]), "swapped across folders")
        var sameFolder = sizedB
        sameFolder.group = "A"
        XCTAssertFalse(moved([sameFolder, sizedA], [sizedA, sameFolder]), "swapped, sizes known")
        XCTAssertTrue(moved([sizedA, sizedA], [a, a]), "one file twice, sized")
        XCTAssertFalse(moved([sizedA, sizedA], [a, a], reordered: true), "one file twice, swapped as it was sized")
    }

    /// A right-click on a row outside the selection selects and focuses it, anchored there, as a
    /// click does: AIMP 5.40 moves the dotted focus rectangle with it (4X All-in-One, 2026-12-19).
    func testARightClickedRowIsSelectedAndFocused() throws {
        let (target, runtime) = try make(tracks: 5)
        runtime.state.lists.select(1)
        target.selectForMenu(3)
        XCTAssertEqual(runtime.state.lists.playlistSelection, [3])
        XCTAssertEqual(runtime.state.lists.playlistFocus, 3)
        XCTAssertEqual(runtime.state.lists.playlistAnchor, 3)
    }

    /// Remove Selected on the playing row: the selection goes before the row does, so the track the
    /// engine loads in its place is the one row selected after, as AIMP 5.40 selects the next row
    /// (4X All-in-One), not cleared by the removal's own clear.
    func testRemovingThePlayingRowSelectsTheTrackLoadedInItsPlace() throws {
        let (target, runtime) = try make(tracks: 5)
        _ = NSApplication.shared
        let host = AIMPSkinAudioEngineHost(engine: engine) {}
        defer { host.stop() }
        func refresh() {
            host.playlistChanged()
            host.refreshPlaylist()
            runtime.update(player: host.snapshot())
        }
        // The skin hears the engine as its window does: each change refreshes the player at once.
        let listener = EngineListener(refresh)
        let delegate = engine.delegate
        engine.delegate = listener
        defer { engine.delegate = delegate }
        engine.currentIndex = 2
        engine.currentTrack = engine.playlist[2]
        refresh()
        runtime.notePlaylistViewport(.rows(10))
        runtime.state.lists.select(2)
        target.removeSelected(nil)
        XCTAssertEqual(engine.playlist.map(\.title), ["Track 0", "Track 1", "Track 3", "Track 4"])
        XCTAssertEqual(runtime.state.lists.playlistSelection, [2])
        XCTAssertEqual(runtime.state.lists.playlistFocus, 2)
    }

    /// A removal that removes nothing (no dead file, a crop of every shown row) keeps the selection.
    func testARemovalThatRemovesNothingKeepsTheSelection() throws {
        let (target, runtime) = try make(tracks: 3)
        // Streams: never dead (`deadFileRows`), where the helper's files are all missing.
        engine.clearPlaylist()
        engine.appendTracks((0..<3).map { Track(url: URL(string: "https://example.invalid/\($0).mp3")!, title: "Stream \($0)") })
        runtime.state.lists.select(1)
        target.removeDeadFiles(nil)
        XCTAssertEqual(runtime.state.lists.playlistSelection, [1], "no dead file")
        XCTAssertEqual(runtime.state.lists.playlistFocus, 1)
        runtime.state.lists.playlistSelection = [0, 1, 2]
        target.cropSelection(nil)
        XCTAssertEqual(runtime.state.lists.playlistSelection, [0, 1, 2], "a crop of every row")
        XCTAssertEqual(engine.playlist.count, 3)
    }

    func testTheSectionMenusComeFromTheBuilder() throws {
        let (target, runtime) = try make(tracks: 2)
        runtime.state.lists.playlistSelection = []
        let remove = try XCTUnwrap(AIMPSkinMainWindowController.popupMenu(.remove, playlist: target, clickedRow: nil, perform: { _ in }))
        XCTAssertEqual(remove.items.map(\.title), ["Remove Selected", "Crop Selection", "Remove All", "Remove Dead Files"])
        XCTAssertFalse(try XCTUnwrap(remove.items.first).isEnabled, "nothing selected")
        let misc = try XCTUnwrap(AIMPSkinMainWindowController.popupMenu(.sort, playlist: target, clickedRow: nil, perform: { _ in }))
        XCTAssertNil(AIMPSkinMainWindowController.popupMenu(.unavailable, playlist: target, clickedRow: nil, perform: { _ in }), "no stand-in: no menu")
        XCTAssertNotNil(misc.item(withTitle: "Sort")?.submenu)
        XCTAssertTrue(try XCTUnwrap(misc.item(withTitle: "File Info...")).target === target)
    }

    // MARK: - Helpers

    private func make(tracks: Int) throws -> (AIMPSkinPlaylistMenuTarget, AIMPSkinRuntime) {
        engine.clearPlaylist()
        engine.appendTracks((0..<tracks).map { index in
            Track(url: URL(fileURLWithPath: "/nonexistent/aimp-menu-\(index).mp3"), title: "Track \(index)")
        })
        let runtime = AIMPSkinRuntime(skin: try AIMPSkinLoader.load(data: AIMPSkinSurfaceRoutingTests.skinWithOwnPlaylist()), player: .probe)
        let target = AIMPSkinPlaylistMenuTarget()
        target.runtime = runtime
        return (target, runtime)
    }
}

/// Refreshes the skin on each playlist or track change, as `AIMPSkinMainWindowController` does.
@MainActor
private final class EngineListener: AudioEngineDelegate {
    private let refresh: () -> Void
    init(_ refresh: @escaping () -> Void) { self.refresh = refresh }
    func audioEngineDidChangePlaylist() { refresh() }
    func audioEngineDidChangeTrack(_ track: Track?) { refresh() }
    func audioEngineDidChangeState(_ state: PlaybackState) {}
    func audioEngineDidUpdateTime(current: TimeInterval, duration: TimeInterval) {}
    func audioEngineDidUpdateSpectrum(_ levels: [Float]) {}
    func audioEngineDidFailToLoadTrack(_ track: Track, error: Error) {}
    func audioEngineDidEncounterPlaybackError() {}
}
