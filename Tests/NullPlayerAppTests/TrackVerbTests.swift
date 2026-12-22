import AppKit
import XCTest
@testable import NullPlayer

@MainActor
final class TrackVerbTests: XCTestCase {
    func testMenuListsTheFourVerbsInOrder() {
        let menu = NSMenu()
        TrackVerb.addMenuItems(to: menu) { [] }

        XCTAssertEqual(menu.items.map(\.title), ["Play", "Play and Replace Queue", "Play Next", "Add to Queue"])
    }

    /// Each item must reach its own handler. An action named `perform(_:)` once resolved to
    /// NSObject's `performSelector:`, so every click raised "unrecognized selector" and was dropped.
    func testEachMenuItemResolvesItsRowWhenChosen() async {
        _ = NSApplication.shared
        let menu = NSMenu()
        var resolved = 0
        let allResolved = expectation(description: "every item resolved its row")
        allResolved.expectedFulfillmentCount = TrackVerb.allCases.count
        TrackVerb.addMenuItems(to: menu) {
            resolved += 1
            allResolved.fulfill()
            throw CancellationError() // Stop before the verb reaches the audio engine.
        }

        for (index, item) in menu.items.enumerated() {
            let action = try! XCTUnwrap(item.action)
            XCTAssertEqual(NSStringFromSelector(action), "runAction")
            XCTAssertTrue((item.target as AnyObject).responds(to: action))
            menu.performActionForItem(at: index)
        }

        await fulfillment(of: [allResolved], timeout: 2)
        XCTAssertEqual(resolved, TrackVerb.allCases.count)
    }

    /// A play started after a radio generation began supersedes it; the radio's own epoch is still current until then.
    func testALaterPlaySupersedesAPendingOne() {
        let radio = TrackVerb.supersedePendingPlays()
        XCTAssertTrue(TrackVerb.isCurrentPlay(radio))

        TrackVerb.supersedePendingPlays()
        XCTAssertFalse(TrackVerb.isCurrentPlay(radio))
    }

    /// Each supersede is announced, so a radio generation's loading screen can end as soon as it is superseded (M151).
    func testASupersedeIsAnnounced() {
        let announced = expectation(forNotification: TrackVerb.playsSupersededNotification, object: nil)
        TrackVerb.supersedePendingPlays()
        wait(for: [announced], timeout: 1)
    }
}
