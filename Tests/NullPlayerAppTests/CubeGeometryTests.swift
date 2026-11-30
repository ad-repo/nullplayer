import XCTest
import simd
@testable import NullPlayer

/// Cube mode's pure geometry (`Windows/Cube/CubeGeometry.swift`), the library picture's crop, and
/// the Tiles grid's anchor across a width change that the cube's shared library depends on.
final class CubeGeometryTests: XCTestCase {
    private func assertClose(_ a: SIMD3<Double>, _ b: SIMD3<Double>, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertLessThan(simd_length(a - b), 1e-9, "\(a) is not \(b)", file: file, line: line)
    }

    func testEveryFaceComesForwardUpright() {
        for face in CubeFace.allCases {
            let orientation = face.forwardOrientation
            assertClose(orientation.act(face.basis.normal), [0, 0, 1])
            assertClose(orientation.act(face.basis.up), [0, 1, 0])
            XCTAssertEqual(CubeGeometry.snapped(orientation), face)
        }
    }

    func testQuarterTurnsBringTheNeighbourForward() {
        XCTAssertEqual(CubeGeometry.neighbour(of: .front, towards: CGVector(dx: -1, dy: 0)), .right)
        XCTAssertEqual(CubeGeometry.neighbour(of: .front, towards: CGVector(dx: 1, dy: 0)), .left)
        XCTAssertEqual(CubeGeometry.neighbour(of: .front, towards: CGVector(dx: 0, dy: 1)), .bottom)
        XCTAssertEqual(CubeGeometry.neighbour(of: .front, towards: CGVector(dx: 0, dy: -1)), .top)
        // Four quarter turns the same way come back round.
        var face = CubeFace.front
        for _ in 0..<4 { face = CubeGeometry.neighbour(of: face, towards: CGVector(dx: -1, dy: 0)) }
        XCTAssertEqual(face, .front)
    }

    /// At rest only the front face is in view, and it projects at exactly its own size, so the live
    /// skin view sits over it with no jump as a turn begins.
    func testAtRestOnlyTheFrontShowsAtItsOwnSize() {
        let geometry = CubeGeometry(size: CubeSize(edge: 500), front: .right)
        XCTAssertEqual(CubeFace.allCases.filter(geometry.isVisible), [.right])
        XCTAssertEqual(geometry.facing(.right), 1, accuracy: 1e-9)
        XCTAssertEqual(geometry.projectedSize.width, 500, accuracy: 1e-6)
        XCTAssertEqual(geometry.projectedSize.height, 500, accuracy: 1e-6)
    }

    /// The window is the turning square, never cut below the front face plus its margin, and kept on
    /// the screen; the scene is unscaled at rest and shrinks only when the turn needs more room.
    func testWindowFitsTheTurnAndScreen() {
        var geometry = CubeGeometry(size: CubeSize(edge: 500), front: .front)
        let side = geometry.requiredWindowSide
        XCTAssertGreaterThan(side, 500 * 3.0.squareRoot())
        let free = geometry.windowFrame(around: CGPoint(x: 1000, y: 1000), visible: nil,
                                        minimumFace: CGSize(width: 500, height: 500))
        XCTAssertEqual(free.size, CGSize(width: side, height: side))
        XCTAssertEqual(free.midX, 1000, accuracy: 1)
        // A minimum that fits: the window is cut to the screen and lies wholly on it, from any corner.
        let visible = CGRect(x: 0, y: 0, width: 600, height: 560)
        let clipped = geometry.windowFrame(around: CGPoint(x: 590, y: 550), visible: visible,
                                           minimumFace: CGSize(width: 500, height: 500))
        XCTAssertEqual(clipped.width, 600)
        XCTAssertEqual(clipped.height, 560)
        XCTAssertTrue(visible.contains(clipped), "\(clipped) is off the screen")

        XCTAssertEqual(geometry.sceneScale(in: CGSize(width: 524, height: 524)), 1, accuracy: 1e-9)
        geometry.orientation = simd_slerp(CubeFace.front.forwardOrientation, CubeFace.right.forwardOrientation, 0.5)
        XCTAssertLessThan(geometry.sceneScale(in: CGSize(width: 524, height: 524)), 1)
        XCTAssertEqual(geometry.sceneScale(in: CGSize(width: side, height: side)), 1, accuracy: 1e-9)
    }

    /// A minimum that cannot fit the screen keeps its size (cPro's skin minimum wins, as `CubeSize.clamped`
    /// does), so the window overhangs the screen. Pinned so a change to that policy is deliberate.
    func testMinimumThatCannotFitKeepsItsSize() {
        let geometry = CubeGeometry(size: CubeSize(edge: 500), front: .front)
        let small = CGRect(x: 0, y: 0, width: 600, height: 400)
        let frame = geometry.windowFrame(around: CGPoint(x: 590, y: 390), visible: small,
                                         minimumFace: CGSize(width: 500, height: 500))
        XCTAssertEqual(frame.width, 600)
        XCTAssertEqual(frame.height, 524, "never smaller than the front face plus its margin")
        XCTAssertEqual(frame.minX, 0)
    }

    /// The Viz Cube's edge: the chosen one when it fits, else the largest that leaves its window on the screen.
    func testFittedEdgeKeepsTheChoiceWhenItFits() {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 720)
        XCTAssertEqual(CubeGeometry.fittedEdge(750, visible: screen), 696)
        XCTAssertEqual(CubeGeometry.fittedEdge(500, visible: screen), 500)
        XCTAssertEqual(CubeGeometry.fittedEdge(750, visible: nil), 750)
        let window = CubeGeometry(size: CubeSize(edge: 696), front: .front).windowFrame(
            around: CGPoint(x: 720, y: 360), visible: screen, minimumFace: CGSize(width: 696, height: 696))
        XCTAssertTrue(screen.contains(window))
    }

    func testHalfwayBetweenTwoFacesBothAreInView() {
        var geometry = CubeGeometry(size: CubeSize(edge: 500), front: .front)
        geometry.orientation = simd_slerp(CubeFace.front.forwardOrientation, CubeFace.right.forwardOrientation, 0.5)
        XCTAssertEqual(Set(CubeFace.allCases.filter(geometry.isVisible)), [.front, .right])
    }

    func testTrackballTravelOfOneRadiusIsAQuarterTurn() {
        let turn = CubeGeometry.trackballTurn(delta: CGVector(dx: 120, dy: 0), radius: 120)
        XCTAssertEqual(turn.angle, .pi / 2, accuracy: 1e-9)
        assertClose(turn.axis, [0, 1, 0])
        XCTAssertEqual(CubeGeometry.trackballTurn(delta: .zero, radius: 120).angle, 0, accuracy: 1e-9)
    }

    /// The largest minimum wins, then the smallest maximum; where they conflict the minimum wins.
    func testClampedKeepsEveryFaceWithinItsLimits() {
        let minimum = [CGSize(width: 300, height: 200), CGSize(width: 250, height: 350)]
        let maximum = [CGSize(width: 900, height: 700), CGSize(width: 800, height: 800)]
        XCTAssertEqual(CubeSize(edge: 100).clamped(minimum: minimum, maximum: maximum), CubeSize(edge: 350))
        XCTAssertEqual(CubeSize(edge: 1000).clamped(minimum: minimum, maximum: maximum), CubeSize(edge: 700))
        XCTAssertEqual(CubeSize(edge: 500).clamped(minimum: minimum, maximum: maximum), CubeSize(edge: 500))
        XCTAssertEqual(CubeSize(edge: 500).clamped(minimum: [CGSize(width: 400, height: 400)],
                                                   maximum: [CGSize(width: 300, height: 300)]),
                       CubeSize(edge: 400))
    }

    /// A snap leaves at the speed it was given, ends at rest on the target, and never overshoots.
    func testSettleCarriesItsSpeedAndComesToRest() {
        for slope in [0.0, 1.0, 3.0, 9.0] {
            XCTAssertEqual(CubeGeometry.settle(0, initialSlope: slope), 0)
            XCTAssertEqual(CubeGeometry.settle(1, initialSlope: slope), 1, accuracy: 1e-12)
            XCTAssertEqual(CubeGeometry.settle(1, initialSlope: slope) - CubeGeometry.settle(0.999, initialSlope: slope),
                           0, accuracy: 1e-4)
            let samples = stride(from: 0.0, through: 1, by: 0.01).map { CubeGeometry.settle($0, initialSlope: slope) }
            XCTAssertEqual(samples, samples.sorted())
        }
        XCTAssertEqual(CubeGeometry.settle(0.001, initialSlope: 1) / 0.001, 1, accuracy: 0.01)
    }

    /// A face whose skin is not installed takes an installed skin no face has, then the installed
    /// ones again in turn; with nothing installed the names stay.
    func testMissingFaceSkinsAreFilledFromTheInstalledOnes() {
        XCTAssertEqual(CubeState.filling(["a", "gone", "b", "lost"], from: ["a", "b", "c", "d"]), ["a", "c", "b", "d"])
        XCTAssertEqual(CubeState.filling(["gone", "lost", "x"], from: ["a"]), ["a", "a", "a"])
        XCTAssertEqual(CubeState.filling(["a", "gone", "lost", "x"], from: ["a", "b"]), ["a", "b", "a", "b"])
        XCTAssertEqual(CubeState.filling(["gone"], from: []), ["gone"])
    }

    /// The shared library's picture fills each skin's holder unstretched, from its top-left (y up).
    func testLibraryPictureIsCroppedFromTheTopLeft() throws {
        let context = try XCTUnwrap(CGContext(data: nil, width: 400, height: 200, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let picture = try XCTUnwrap(context.makeImage())
        XCTAssertEqual(CubeLayerView.topLeftCrop(of: picture, toFill: CGSize(width: 100, height: 100)),
                       CGRect(x: 0, y: 0, width: 0.5, height: 1))
        XCTAssertEqual(CubeLayerView.topLeftCrop(of: picture, toFill: CGSize(width: 400, height: 100)),
                       CGRect(x: 0, y: 0.5, width: 1, height: 0.5))
    }

    /// A width change keeps the top row's first item at the top: the same offset in points would
    /// land on a different row once the column count changes.
    func testTileGridKeepsItsTopRowAcrossAWidthChange() {
        // Two columns of 100 pt rows, scrolled to item 6 (row 3) and a quarter into it.
        let anchor = ArtTileGridView.anchor(atOffset: 325, rowHeight: 100, columns: 2)
        XCTAssertEqual(anchor.item, 6)
        XCTAssertEqual(anchor.fraction, 0.25, accuracy: 1e-9)
        // Item 6 is in row 1 of four columns (80 pt rows), and back in row 3 of two.
        XCTAssertEqual(ArtTileGridView.offset(of: anchor, rowHeight: 80, columns: 4), 1.25 * 80, accuracy: 1e-9)
        XCTAssertEqual(ArtTileGridView.offset(of: anchor, rowHeight: 100, columns: 2), 325, accuracy: 1e-9)
    }
}
