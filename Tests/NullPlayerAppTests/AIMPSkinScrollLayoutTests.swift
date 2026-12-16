import XCTest
@testable import NullPlayer

/// ad-repo/nullplayer#848: scrolling a skin's playlist re-measured its whole window (outline, glass
/// mask, shadow) on every step.
final class AIMPSkinScrollLayoutTests: XCTestCase {
    /// A list scrolled or its selection changed moves no part of a form; a quick search does (its
    /// rows decide whether the playlist scrolls), as does a script's change.
    func testScrollingIsNotALayoutChange() {
        let old = AIMPSkinState()
        var scrolled = old
        scrolled.lists.playlistTop = 12
        scrolled.lists.select(3)
        XCTAssertFalse(scrolled.layoutMoved(from: old))
        var searched = old
        searched.lists.setSearch(.playlist, "abc", shown: [])
        XCTAssertTrue(searched.layoutMoved(from: old))
        var editing = old
        editing.lists.searchEditing = .playlist
        XCTAssertTrue(editing.layoutMoved(from: old))
        var scripted = old
        scripted.script.config["x"] = "1"
        XCTAssertTrue(scripted.layoutMoved(from: old))
    }
}
