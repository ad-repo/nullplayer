import XCTest
@testable import NullPlayer

final class PlexampSkinRatingTests: XCTestCase {
    func testRateStepsAStarAndClearsAfterFive() {
        XCTAssertEqual(PlexampSkinRating.rated("rate", current: nil), .set(2))
        XCTAssertEqual(PlexampSkinRating.rated("rate", current: 6), .set(8))
        XCTAssertEqual(PlexampSkinRating.rated("rate", current: 10), .set(nil))
    }

    func testRateNSetsOrClears() {
        XCTAssertEqual(PlexampSkinRating.rated("rate:6", current: 2), .set(6))
        XCTAssertEqual(PlexampSkinRating.rated("rate:6", current: 6), .set(nil), "already n clears it")
        XCTAssertEqual(PlexampSkinRating.rated("toggle", current: 6), .notRating)
        XCTAssertEqual(PlexampSkinRating.input(nil), -1)
        XCTAssertEqual(PlexampSkinRating.input(8), 8)
    }
}
