import XCTest
@testable import NullPlayer

/// `AIMPSkinState.layoutMoved(from:)` decides when a window measures its content again, which also
/// rebuilds its glass mask, sizing band and shadow. Scrolling and selecting in the skin's playlist
/// must not: each scroll step measured the whole frame on the main thread (Gilly Matt&Glossy, #848).
final class AIMPSkinStateLayoutTests: XCTestCase {
    func testScrollingSelectingAndEditingTheSearchDoNotMoveTheLayout() {
        let before = AIMPSkinState()
        var after = before
        after.lists.playlistTop = 40
        after.lists.select(3)
        after.lists.searchEditing = .playlist
        XCTAssertNotEqual(after, before)
        XCTAssertFalse(after.layoutMoved(from: before))
    }

    /// The search changes how many rows there are (`Playlist.Scrolling`), which a skin may show its
    /// scroll bar by.
    func testThePlaylistSearchMovesTheLayout() {
        let before = AIMPSkinState()
        var after = before
        after.lists.setSearch(.playlist, "dub")
        XCTAssertTrue(after.layoutMoved(from: before))
    }

    /// The runtime's seam: a list change that does not move the layout reaches the view without
    /// invalidating its content, so the view does not measure its frame again.
    @MainActor
    func testScrollingSelectingAndEditingDoNotInvalidateTheViewsContent() throws {
        let view = AIMPSkinMainView(frame: CGRect(x: 0, y: 0, width: 360, height: 96))
        view.runtime = AIMPSkinRuntime(skin: try AIMPSkinLoader.load(data: AIMPSkinSurfaceRoutingTests.skinWithOwnPlaylist()), player: .probe)
        let measured = view.generation.content
        view.runtime?.state.lists.playlistTop = 40
        view.runtime?.state.lists.select(3)
        view.runtime?.state.lists.searchEditing = .playlist
        XCTAssertEqual(view.generation.content, measured)
        view.runtime?.state.lists.setSearch(.playlist, "dub")
        XCTAssertGreaterThan(view.generation.content, measured, "the search changes the row count, so it measures")
    }

    func testScriptStateMovesTheLayout() {
        let before = AIMPSkinState()
        var after = before
        after.script["Panel"].visible = false
        XCTAssertTrue(after.layoutMoved(from: before))
    }
}
