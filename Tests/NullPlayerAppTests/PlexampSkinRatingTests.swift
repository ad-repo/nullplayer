import XCTest
@testable import NullPlayer

final class PlexampSkinRatingTests: XCTestCase {
    func testRateStepsAStarAndClearsAfterFive() {
        XCTAssertEqual(PlexampSkinRating.rated("rate", current: nil), .some(2))
        XCTAssertEqual(PlexampSkinRating.rated("rate", current: 6), .some(8))
        XCTAssertEqual(PlexampSkinRating.rated("rate", current: 10), .some(nil))
    }

    func testRateNSetsOrClears() {
        XCTAssertEqual(PlexampSkinRating.rated("rate:6", current: 2), .some(6))
        XCTAssertEqual(PlexampSkinRating.rated("rate:6", current: 6), .some(nil), "already n clears it")
        XCTAssertEqual(PlexampSkinRating.rated("toggle", current: 6), .none)
        XCTAssertEqual(PlexampSkinRating.input(nil), -1)
        XCTAssertEqual(PlexampSkinRating.input(8), 8)
    }
}
