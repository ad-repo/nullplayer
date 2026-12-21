import XCTest
@testable import NullPlayer

/// UI Size's steps below 50% and between 50% and 90% are AIMP's alone (`offersSmallUISizes`).
final class UIScaleLevelFamilyTests: XCTestCase {
    func testOnlyAIMPOffersTheSmallSteps() {
        XCTAssertEqual(UIScaleLevel.levels(for: .aimp).first, .p25)
        XCTAssertEqual(UIScaleLevel.levels(for: .aimp), UIScaleLevel.allCases)
        for family in PlayerUIControllerFamily.allCases where family != .aimp {
            XCTAssertEqual(UIScaleLevel.levels(for: family).map(\.percent),
                           [50, 90, 100, 105, 110, 115, 125, 135, 150, 175, 200, 250, 300], "\(family)")
        }
    }

    /// A small step carried by a mode switch out of AIMP lands on the nearest level the target offers.
    func testASmallStepLeavingAIMPTakesTheNearestOfferedLevel() {
        XCTAssertEqual(UIScaleLevel.p25.offered(by: .classic), .p50)
        XCTAssertEqual(UIScaleLevel.p40.offered(by: .winampModern), .p50)
        XCTAssertEqual(UIScaleLevel.p80.offered(by: .sonique), .p90)
        XCTAssertEqual(UIScaleLevel.p25.offered(by: .aimp), .p25)
        XCTAssertEqual(UIScaleLevel.p135.offered(by: .classic), .p135)
    }

    /// 70% is exactly 20 points from both 50% and 90%; the tie goes to the larger level, even though the
    /// factor distances are not exactly equal in floating point.
    func testATieLeavingAIMPTakesTheLargerLevel() {
        XCTAssertEqual(UIScaleLevel.p70.offered(by: .classic), .p90)
    }
}
