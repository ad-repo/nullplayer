import AppKit
import XCTest
@testable import NullPlayer

@MainActor
final class PlexampMenuDefaultsTests: XCTestCase {
    /// Run alone (`--filter PlexampMenuDefaultsTests`): the defaults are registered process-wide, so an earlier test in the
    /// same run would hide a missing registration.
    func testTheMenuShowsTheDefaultsBeforeAnyPlexampSkinIsWorn() {
        _ = WindowManager.shared
        let menu = ContextMenuBuilder.buildPlexampSkinsMenu()
        for title in ["Queue Beside Player", "Skin Sounds"] {
            XCTAssertEqual(menu.items.first { $0.title == title }?.state, .on, title)
        }
    }
}
