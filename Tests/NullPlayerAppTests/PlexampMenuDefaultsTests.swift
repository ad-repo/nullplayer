import AppKit
import XCTest
@testable import NullPlayer

@MainActor
final class PlexampMenuDefaultsTests: XCTestCase {
    /// Run alone (`--filter PlexampMenuDefaultsTests`): the defaults are registered process-wide, so an earlier test in the
    /// same run would hide a missing registration. `WindowManager.shared` is not touched first: it would register them itself.
    func testTheMenuShowsTheDefaultsBeforeAnyPlexampSkinIsWorn() {
        let menu = ContextMenuBuilder.buildPlexampSkinsMenu()
        for title in ["Queue Beside Player", "Skin Sounds"] {
            XCTAssertEqual(menu.items.first { $0.title == title }?.state, .on, title)
        }
    }
}
