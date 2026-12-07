import AppKit
import XCTest
@testable import NullPlayer

final class RatingOverlayViewTests: XCTestCase {
    /// 1-5 rate 2-10 (key code 22 is the 6 key, not 5), Delete and Forward Delete clear, Esc
    /// dismisses, and any other key is left to the host.
    func testKeys() {
        let overlay = RatingOverlayView(frame: .zero)
        var rated: [Int] = []
        var dismissed = 0
        overlay.onRatingSelected = { rated.append($0) }
        overlay.onDismiss = { dismissed += 1 }

        XCTAssertTrue([18, 19, 20, 21, 23, 51, 117, 53].allSatisfy { overlay.handleKey($0) })
        XCTAssertEqual(rated, [2, 4, 6, 8, 10, 0, 0])
        XCTAssertEqual(dismissed, 1)

        XCTAssertFalse(overlay.handleKey(22))
        XCTAssertFalse(overlay.handleKey(3))  // F
        XCTAssertEqual(rated.count, 7)
    }
}
