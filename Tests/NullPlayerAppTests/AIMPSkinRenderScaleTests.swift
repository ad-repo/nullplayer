import CoreGraphics
import XCTest
@testable import NullPlayer

/// The draw scale of an AIMP form: capped, floored at 1, and 1 once the frame would pass
/// `AIMPSkinPolicy.maximumFramePixels` (IZOT's deck draws 16 fps at 2 and 30 at 1).
final class AIMPSkinRenderScaleTests: XCTestCase {
    private let cap: CGFloat = 2

    func testAFrameWithinTheLimitDrawsAtTheWantedScaleCappedAtTwo() {
        let small = CGSize(width: 300, height: 200)
        XCTAssertEqual(AIMPSkinPolicy.renderScale(2, displaySize: small, cap: cap), 2)
        XCTAssertEqual(AIMPSkinPolicy.renderScale(3, displaySize: small, cap: cap), 2, "capped")
        XCTAssertEqual(AIMPSkinPolicy.renderScale(1.5, displaySize: small, cap: cap), 1.5)
        XCTAssertEqual(AIMPSkinPolicy.renderScale(0.5, displaySize: small, cap: cap), 1, "never below 1")
    }

    func testAFrameOverTheLimitDrawsAtOneNotBetween() {
        // IZOT's 1558 × 1086 at 2 is ~6.8 Mpx, over 4 Mpx: 1, not the 1.54 in between.
        let izot = CGSize(width: 1558, height: 1086)
        XCTAssertEqual(AIMPSkinPolicy.renderScale(2, displaySize: izot, cap: cap), 1)
        XCTAssertEqual(AIMPSkinPolicy.renderScale(1.54, displaySize: izot, cap: cap), 1)
    }

    func testTheLimitIsOnTheDeviceFrame() {
        // 1000 × 1000 at 2 is exactly 4 Mpx: not over, so it keeps 2.
        let edge = CGSize(width: 1000, height: 1000)
        XCTAssertEqual(AIMPSkinPolicy.renderScale(2, displaySize: edge, cap: cap), 2)
        XCTAssertEqual(AIMPSkinPolicy.renderScale(2, displaySize: CGSize(width: 1001, height: 1000), cap: cap), 1)
    }
}
