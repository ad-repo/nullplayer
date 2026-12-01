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

    func testScriptStateMovesTheLayout() {
        let before = AIMPSkinState()
        var after = before
        after.script["Panel"].visible = false
        XCTAssertTrue(after.layoutMoved(from: before))
    }
}
