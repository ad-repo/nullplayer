import XCTest
@testable import NullPlayer

/// Marble mode's sizes, places and speeds, and when the windows may drop (`MarbleGeometry.swift`).
final class MarbleGeometryTests: XCTestCase {
    /// A flat room's walls stand at the edge, so a marble needs only its radius; a balloon's lean from the glass needs more.
    func testAWallLeaningAwayNeedsMoreRoomForABalloon() {
        let size = CGSize(width: 1400, height: 800)
        let flat = MarbleLens(size: size, hasDepth: false), room = MarbleLens(size: size, hasDepth: true)
        XCTAssertEqual(flat.wallInset(of: 57, halfSpan: flat.middle.x), 57, accuracy: 1e-9)
        XCTAssertEqual(room.wallInset(of: 57, halfSpan: room.middle.x), 66, accuracy: 0.05)
    }

    func testRadiusGrowsWithTheWindowWithinLimits() {
        let range = MarbleGeometry.radiusRange
        XCTAssertEqual(MarbleGeometry.radius(forWindow: CGSize(width: 40, height: 20), .medium), range.lowerBound)
        XCTAssertEqual(MarbleGeometry.radius(forWindow: CGSize(width: 4000, height: 3000), .medium), range.upperBound)
        XCTAssertEqual(MarbleGeometry.radius(forWindow: CGSize(width: 400, height: 360), .medium), 45.537, accuracy: 0.001)
    }

    func testEverySizeIsBiggerThanTheLast() {
        let radii = MarbleSize.allCases.map { MarbleGeometry.radius(forWindow: CGSize(width: 344, height: 145), $0) }
        XCTAssertEqual(radii, radii.sorted())
        XCTAssertEqual(Set(radii).count, radii.count)
        XCTAssertEqual(MarbleSize.allCases.map(\.title), ["Extra Small", "Small", "Medium", "Large"])
    }

    func testAMarbleStartsWhollyInside() {
        let bounds = CGRect(x: 0, y: 0, width: 1000, height: 700)
        let offScreen = CGRect(x: 1900, y: -600, width: 300, height: 200)
        XCTAssertEqual(MarbleGeometry.start(frame: offScreen, radius: 50, index: 3, in: bounds), CGPoint(x: 950, y: 50))
        let middle = CGRect(x: 400, y: 300, width: 200, height: 100)
        XCTAssertEqual(MarbleGeometry.start(frame: middle, radius: 50, index: 0, in: bounds), CGPoint(x: 500, y: 350))
        XCTAssertNotEqual(MarbleGeometry.start(frame: middle, radius: 50, index: 1, in: bounds), CGPoint(x: 500, y: 350))
    }

    func testTheHandPullsTowardsThePointerWithLimitedStrength() {
        let far = MarbleGeometry.handAcceleration(offset: CGVector(dx: 3000, dy: -4000), velocity: .zero)
        XCTAssertEqual(hypot(far.dx, far.dy), MarbleGeometry.handStrength, accuracy: 0.01)
        XCTAssertEqual(far.dy / far.dx, -4.0 / 3, accuracy: 0.001)
        let arriving = MarbleGeometry.handAcceleration(offset: CGVector(dx: 1, dy: 0), velocity: CGVector(dx: 1000, dy: 0))
        XCTAssertLessThan(arriving.dx, 0, "it slows a marble about to pass the pointer")
        let atSpeed = MarbleGeometry.handAcceleration(offset: CGVector(dx: 9000, dy: 0), velocity: CGVector(dx: MarbleGeometry.maximumSpeed, dy: 0))
        XCTAssertEqual(atSpeed.dx, 0, accuracy: 0.001)
    }

    func testAMarbleTurnsWithThePointer() {
        let centre = CGPoint(x: 100, y: 100)
        func turn(_ start: CGPoint, _ end: CGPoint, mode: TurnMode) -> SIMD3<Double> {
            MarbleGeometry.turn(from: start, to: end, centre: centre, radius: 40, mode: mode)
        }
        XCTAssertEqual(turn(centre, CGPoint(x: 120, y: 100), mode: .trackball), [0, 0.5, 0], "right: about the upright axis")
        XCTAssertEqual(turn(centre, CGPoint(x: 100, y: 120), mode: .trackball), [-0.5, 0, 0], "up: the front goes up")
        XCTAssertEqual(turn(CGPoint(x: 140, y: 100), CGPoint(x: 140, y: 104), mode: .dial).z, 0.1, accuracy: 0.0001, "a dial, anticlockwise")
        XCTAssertEqual(turn(centre, CGPoint(x: 101, y: 101), mode: .dial), .zero, "from the very middle there is no way to turn it")
    }

    /// The Mac tilted back `degrees` with its lid open 130.
    private func tiltedBack(_ degrees: Double) -> SIMD3<Double> {
        MarbleGeometry.screenGravity([0, sin(degrees * .pi / 180), -cos(degrees * .pi / 180)], lid: 130)
    }

    func testGravityFollowsEveryTilt() {
        let upright = MarbleGeometry.screenGravity([0, 0, -1], lid: 90)
        XCTAssertEqual(upright.x, 0)
        XCTAssertEqual(upright.y, -1, accuracy: 0.001)
        XCTAssertGreaterThan(MarbleGeometry.screenGravity([0.3, 0, -0.95], lid: 110).x, 0.2)
        // A slight tilt back only lightens the marbles; past level, the screen's top is its lowest edge.
        XCTAssertLessThan(tiltedBack(0).y, tiltedBack(15).y)
        XCTAssertLessThan(tiltedBack(15).y, -0.5)
        XCTAssertEqual(tiltedBack(50).y, 0, accuracy: 0.001)
        XCTAssertGreaterThan(tiltedBack(70).y, 0.3)
        XCTAssertLessThan(tiltedBack(-20).y, tiltedBack(0).y)
        XCTAssertEqual(upright.z, 0, accuracy: 0.001)
        XCTAssertEqual(tiltedBack(50).z, -1, accuracy: 0.001, "flat on its back, all of it is on the glass")
    }

    func testTheDockIsABlockAgainstItsEdge() {
        let area = CGRect(x: 0, y: 0, width: 1800, height: 1130), deep = MarbleGeometry.dockDepth
        XCTAssertEqual(MarbleGeometry.dockBlock(CGRect(x: 499, y: 0, width: 802, height: 82), in: area),
                       CGRect(x: 499, y: 82 - deep, width: 802, height: deep))
        XCTAssertEqual(MarbleGeometry.dockBlock(CGRect(x: 499, y: 0, width: 802, height: 0), in: area)?.maxY, 0, "hidden")
        XCTAssertEqual(MarbleGeometry.dockBlock(CGRect(x: 0, y: 200, width: 82, height: 700), in: area)?.maxX, 82, "on the left")
        XCTAssertEqual(MarbleGeometry.dockBlock(CGRect(x: 1718, y: 200, width: 82, height: 700), in: area)?.minX, 1718, "on the right")
        XCTAssertNil(MarbleGeometry.dockBlock(CGRect(x: 2300, y: 0, width: 802, height: 82), in: area), "another screen")
    }

    /// A marble's shadow falls on the Dock only from above it and over it; below a side Dock it is on the floor.
    func testAShadowFallsOnTheDockOnlyFromAbove() {
        let dock = CGRect(x: 0, y: 200, width: 60, height: 600)
        XCTAssertEqual(MarbleGeometry.shadowGround(floor: 2, dock: dock, centre: CGPoint(x: 40, y: 42)), 2, "below a side Dock")
        XCTAssertEqual(MarbleGeometry.shadowGround(floor: 2, dock: dock, centre: CGPoint(x: 40, y: 900)), 800, "above it")
        XCTAssertEqual(MarbleGeometry.shadowGround(floor: 2, dock: dock, centre: CGPoint(x: 200, y: 900)), 2, "beside it")
        XCTAssertEqual(MarbleGeometry.shadowGround(floor: 2, dock: nil, centre: CGPoint(x: 40, y: 900)), 2, "no Dock")
    }

    func testAHidingDockGrowsInFromItsEdge() {
        let screen = CGRect(x: 0, y: 0, width: 1800, height: 1169)
        func out(_ dock: CGRect) -> CGRect { MarbleGeometry.dockFrame(dock, thickness: 82, in: screen) }
        XCTAssertEqual(out(CGRect(x: 499, y: 0, width: 802, height: 0)), CGRect(x: 499, y: 0, width: 802, height: 82))
        XCTAssertEqual(out(CGRect(x: 0, y: 200, width: 0, height: 700)), CGRect(x: 0, y: 200, width: 82, height: 700))
        XCTAssertEqual(out(CGRect(x: 1800, y: 200, width: 0, height: 700)), CGRect(x: 1718, y: 200, width: 82, height: 700))
        let fixed = CGRect(x: 499, y: 0, width: 802, height: 70)
        XCTAssertEqual(out(fixed), fixed, "one that never hides has its own")
    }

    func testIdleDropWaitsAndHeedsEveryBlocker() {
        let clear: StandInBlockers = []
        XCTAssertTrue(clear.allowsIdleDrop(idle: 60, minutes: 1))
        XCTAssertFalse(clear.allowsIdleDrop(idle: 59, minutes: 1))
        XCTAssertFalse(clear.allowsIdleDrop(idle: 99_999, minutes: 0), "Off")
        for blocker in [StandInBlockers.noWindows, .compact, .fullScreen, .modal, .hidden, .videoPlaying] {
            XCTAssertFalse(blocker.allowsIdleDrop(idle: 600, minutes: 1))
            XCTAssertEqual(blocker.allowsManualDrop, blocker == .videoPlaying)
        }
    }
}
