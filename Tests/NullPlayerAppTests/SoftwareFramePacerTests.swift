import XCTest
@testable import NullPlayer

final class SoftwareFramePacerTests: XCTestCase {
    func testSurfaceStaysWithinTheBudgetAtTheViewsAspect() {
        let pacer = SoftwareFramePacer()
        XCTAssertTrue(pacer.surfaceSize(width: 300, height: 200) == (300, 200))
        XCTAssertTrue(pacer.surfaceSize(width: 2560, height: 1440) == (640, 360))
        let tall = pacer.surfaceSize(width: 1000, height: 2000)
        XCTAssertLessThanOrEqual(tall.width * tall.height, 640 * 360)
        XCTAssertEqual(Double(tall.height) / Double(tall.width), 2, accuracy: 0.02)
    }

    func testRestsAsLongAsTheFrameTook() {
        var pacer = SoftwareFramePacer()
        XCTAssertTrue(pacer.shouldDraw(at: 0))
        pacer.drew(from: 1, to: 1.25)
        XCTAssertFalse(pacer.shouldDraw(at: 1.4))
        XCTAssertTrue(pacer.shouldDraw(at: 1.5))
    }

    func testStepsDownOnlyWhenMostFramesAreSlow() {
        var pacer = SoftwareFramePacer()
        func run(slow: Int) {
            for i in 0..<SoftwareFramePacer.window { pacer.drew(from: 0, to: i < slow ? 0.05 : 0.002) }
        }
        run(slow: 3)
        XCTAssertEqual(pacer.level, 0)
        for _ in 0..<5 { run(slow: 30) }
        XCTAssertEqual(pacer.level, SoftwareFramePacer.pixelBudgets.count - 1)
    }

    func testVerySlowFramesStepDownWithinAFewFramesAndCPUEnginesStopEarlier() {
        var pacer = SoftwareFramePacer(drawsWithGL: false)
        pacer.drew(from: 0, to: 0.6)
        XCTAssertEqual(pacer.level, 0, "one hitch, such as a preset load")
        for _ in 0..<3 { pacer.drew(from: 0, to: 0.24) }
        XCTAssertEqual(pacer.level, 1)
        for _ in 0..<40 { pacer.drew(from: 0, to: 0.24) }
        XCTAssertEqual(pacer.level, SoftwareFramePacer.pixelBudgets.count - 2)
    }
}
