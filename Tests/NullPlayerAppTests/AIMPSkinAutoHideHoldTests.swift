import XCTest
@testable import NullPlayer

/// `AIMPSkinAutoHideHold`: row 141, Soot's deck flipping 410 ↔ 752 px as its `AutoHide` set and its
/// size fed each other, frame after frame.
final class AIMPSkinAutoHideHoldTests: XCTestCase {
    private let narrow: Set<String> = ["AioTrigger", "liPlVerticalTabsTrigger"]
    private let wide: Set<String> = ["liAioInfo", "liAioPillChannels"]

    func testAFrameByFrameCycleHoldsWhatEitherSetHides() {
        var hold = AIMPSkinAutoHideHold()
        var applied: Set<String> = []
        func offer(_ set: Set<String>, at clock: Double) {
            if let settled = hold.settle(set, current: applied, clock: clock) { applied = settled }
        }
        offer(narrow, at: 0.00)
        offer(wide, at: 0.03)
        offer(narrow, at: 0.06)
        XCTAssertEqual(applied, narrow.union(wide), "the set before last came back within a second: both hold")
        for (i, set) in [wide, narrow, wide, narrow].enumerated() { offer(set, at: 0.09 + Double(i) * 0.03) }
        XCTAssertEqual(applied, narrow.union(wide), "frames still offering one of the two change nothing")
        offer(["liAioVolume"], at: 0.30)
        XCTAssertEqual(applied, ["liAioVolume"], "a set outside the two (a resize) is applied")
    }

    func testTheUsersOwnBackAndForthIsApplied() {
        var hold = AIMPSkinAutoHideHold()
        var applied: Set<String> = []
        for (clock, set) in [(0.0, narrow), (2.0, wide), (4.0, narrow)] {
            if let settled = hold.settle(set, current: applied, clock: clock) { applied = settled }
            XCTAssertEqual(applied, set, "seconds apart, each set is the window's as it is")
        }
    }

    func testTheSameSetChangesNothing() {
        var hold = AIMPSkinAutoHideHold()
        XCTAssertNil(hold.settle(narrow, current: narrow, clock: 0))
    }
}
