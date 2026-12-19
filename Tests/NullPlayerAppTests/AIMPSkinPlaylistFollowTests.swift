import XCTest
@testable import NullPlayer

/// The skin's own playlist follows the playing track by the rule every family's playlist uses
/// (`PlayingRowPlacement`): the least scroll that shows it, or under shuffle the row centred.
@MainActor
final class AIMPSkinPlaylistFollowTests: XCTestCase {
    /// A playlist of `rows` rows, ten points each, in as many points of room.
    private func viewport(_ rows: Int) -> AIMPSkinPlaylistViewport {
        .init(rows: rows, room: CGFloat(rows) * 10, metrics: .init(item: 10, header: 0))
    }

    private func runtime(playing index: Int, shuffle: Bool = false) throws -> (AIMPSkinRuntime, AIMPSkinPlayerSnapshot) {
        var player = AIMPSkinPlayerSnapshot.probe
        player.playlist = .init(rows: (1...40).map { .init(title: "Track \($0)", seconds: 120) })
        player.playlistIndex = index
        player.shuffle = shuffle
        return (AIMPSkinRuntime(skin: try AIMPSkinScriptTests.skin(scripts: [:]), player: player), player)
    }

    /// Before a frame says how many rows show, the follow waits; the first frame scrolls to the
    /// playing row (a skin just loaded follows it too).
    func testFollowWaitsForTheFirstFrame() throws {
        let (runtime, _) = try runtime(playing: 25)
        XCTAssertEqual(runtime.state.lists.playlistTop, 0)
        runtime.notePlaylistViewport(viewport(10))
        XCTAssertEqual(runtime.state.lists.playlistTop, 16, "the least scroll: the playing row at the foot")
    }

    /// Without shuffle a row already in view leaves the scroll alone; one below scrolls just far
    /// enough to show it.
    func testEdgePlacementWithoutShuffle() throws {
        var (runtime, player) = try runtime(playing: 0)
        runtime.notePlaylistViewport(viewport(10))
        XCTAssertEqual(runtime.state.lists.playlistTop, 0)
        player.playlistIndex = 6
        runtime.update(player: player)
        XCTAssertEqual(runtime.state.lists.playlistTop, 0, "row 6 is in view")
        player.playlistIndex = 12
        runtime.update(player: player)
        XCTAssertEqual(runtime.state.lists.playlistTop, 3, "row 12 at the foot of ten rows")
    }

    /// Under shuffle the playing row is centred, in view or not, and clamped at the ends.
    func testCentredUnderShuffle() throws {
        var (runtime, player) = try runtime(playing: 0, shuffle: true)
        runtime.notePlaylistViewport(viewport(10))
        XCTAssertEqual(runtime.state.lists.playlistTop, 0, "clamped at the top")
        player.playlistIndex = 20
        runtime.update(player: player)
        XCTAssertEqual(runtime.state.lists.playlistTop, 15)
        player.playlistIndex = 18
        runtime.update(player: player)
        XCTAssertEqual(runtime.state.lists.playlistTop, 13, "centred again though already in view")
        player.playlistIndex = 39
        runtime.update(player: player)
        XCTAssertEqual(runtime.state.lists.playlistTop, 30, "clamped at the bottom")
    }

    /// A scroll the user made stays until the track changes.
    func testUserScrollStaysUntilTheTrackChanges() throws {
        var (runtime, player) = try runtime(playing: 2)
        runtime.notePlaylistViewport(viewport(10))
        runtime.state.lists.playlistTop = 20
        player.volume = 0.3
        runtime.update(player: player)
        XCTAssertEqual(runtime.state.lists.playlistTop, 20)
        runtime.notePlaylistViewport(viewport(12))
        XCTAssertEqual(runtime.state.lists.playlistTop, 20, "a resize does not pull it back")
    }

    /// Headers take room of their own: AIMP 2's rows over a 170-point list with 26-point headers show
    /// four at the top, but the playing row 12 sits at 512 in the list, so the follow scrolls to row 11,
    /// the first whose top leaves row 12's 60 points in view.
    func testFollowCountsEachHeaderWhereItLies() throws {
        var player = AIMPSkinPlayerSnapshot.probe
        let groups = Array(repeating: "a", count: 9) + ["b", "c", "d"] + Array(repeating: "e", count: 28)
        player.playlist = .init(rows: groups.enumerated().map { .init(title: "Track \($0.offset)", seconds: 120, group: $0.element) })
        let runtime = AIMPSkinRuntime(skin: try AIMPSkinScriptTests.skin(scripts: [:]), player: player)
        runtime.notePlaylistViewport(.init(rows: 4, room: 170, metrics: .init(item: 34, header: 26)))
        player.playlistIndex = 12
        runtime.update(player: player)
        XCTAssertEqual(runtime.state.lists.playlistTop, 11)
    }
}
