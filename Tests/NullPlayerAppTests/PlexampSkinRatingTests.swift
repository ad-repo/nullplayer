import XCTest
@testable import NullPlayer

final class PlexampSkinRatingTests: XCTestCase {
    func testRateStepsAStarAndClearsAfterFive() {
        XCTAssertEqual(PlexampSkinRating.stepped(nil), 2)
        XCTAssertEqual(PlexampSkinRating.stepped(6), 8)
        XCTAssertNil(PlexampSkinRating.stepped(10))
    }

    func testRateNSetsOrClears() {
        XCTAssertEqual(PlexampSkinRating.set(6, current: 2), 6)
        XCTAssertNil(PlexampSkinRating.set(6, current: 6), "already n clears it")
        XCTAssertEqual(PlexampSkinRating.input(nil), -1)
        XCTAssertEqual(PlexampSkinRating.input(8), 8)
    }

    /// Every form a key's `action` takes, and what NullPlayer has nothing for.
    func testAKeysActionIsReadOnce() throws {
        let row = PlexampValue.record(["queueIndex": .int(7)])
        let read: [(String, PlexampAction?)] = [
            ("toggle", .toggle), ("prev", .previous), ("skipBack", .skipBack), ("cast", .outputs), ("speakers", .outputs),
            ("play", .playEntry(7)), ("rate", .stepRating), ("rate:6", .setRating(6)), ("rate:x", nil),
            ("flip:vizOn", .flip("vizOn")), ("set:tab=2", .set("tab", 2)), ("set:tab", nil), ("cycle:mode=3", .cycle("mode", 3)),
            ("dj", nil), ("", nil), ("other:thing", nil),
        ]
        for (text, action) in read { XCTAssertEqual(PlexampAction(key: text, entry: row), action, text) }

        let m = try PlexampSkinProgram.makeMachine(program: "state float mode = 2.0; state float on;", library: nil, settings: [], published: [])
        XCTAssertTrue(m.change(.cycle("mode", 3)))
        XCTAssertEqual(m["mode"], .float(0), "round again from the last")
        XCTAssertTrue(m.change(.flip("on")))
        XCTAssertEqual(m["on"], .float(1))
        XCTAssertFalse(m.change(.next), "the player's")
    }
}
