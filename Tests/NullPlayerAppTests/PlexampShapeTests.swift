import AppKit
import IOSurface
import simd
import XCTest
@testable import NullPlayer

/// A Plexamp skin's shapes: the way through their meshes and back, the picture they make, the window round it, and the
/// choice kept for each skin.
@MainActor
final class PlexampShapeTests: XCTestCase {
    private let size = CGSize(width: 400, height: 300)

    /// A panel turned about its left edge and seen in perspective, bent a little: what the harder shapes are made of.
    private var turned: PlexampShapeMesh {
        PlexampShapeMesh(.player, player: size, columns: 8, rows: 6) { p in
            let x = Float(p.x) * cos(0.7), z = Float(p.x) * sin(0.7) + 6 * sin(Float(p.y) / 40), w = 1 + z / 900
            return SIMD4(60 + x, 50 + Float(p.y), 0, 1) * SIMD4(1, 1, 1, w)
        }
    }

    func testAPointGoesThroughAShapeAndBack() throws {
        for meshes in PlexampSkinShape.allCases.filter({ !$0.isHalved }).map({ $0.meshes(player: size) }) + [[turned]] where !meshes.isEmpty {
            for x in stride(from: 1.0, to: 400, by: 21) {
                for y in stride(from: 1.0, to: 300, by: 17) {
                    let shown = try XCTUnwrap(meshes.shown(CGPoint(x: x, y: y)))
                    let back = try XCTUnwrap(meshes.flat(at: shown)).point
                    XCTAssertEqual(back.x, x, accuracy: 0.05)
                    XCTAssertEqual(back.y, y, accuracy: 0.05)
                }
            }
        }
    }

    /// The outline is the track: found where it is drawn, from the top round to it, and nowhere else.
    func testTheSongRingIsSoughtByItsEdge() throws {
        let ring = PlexampSongRing()
        // A quiet first half and a loud second, a quarter played.
        let loud = (0..<PlexampSongRing.count).map { $0 < PlexampSongRing.count / 2 ? 0.2 : 1.0 }
        var moment = PlexampShapeMoment(elapsed: 1, progress: 0.25, loudness: loud)
        _ = ring.meshes(player: size, moment)
        let meshes = ring.meshes(player: size, moment)
        XCTAssertEqual(ring.meshes(player: size, moment), meshes, "at rest once the track is in")
        let room = PlexampSongRing.room, middle = CGPoint(x: room + size.width / 2, y: room + size.height / 2)
        XCTAssertEqual(try XCTUnwrap(ring.share(at: CGPoint(x: room + size.width, y: middle.y), isHeld: false)), 0.25, accuracy: 0.01)
        // The loud side stands out, the quiet one hardly.
        XCTAssertEqual(try XCTUnwrap(ring.share(at: CGPoint(x: room - 40, y: middle.y), isHeld: false)), 0.75, accuracy: 0.01)
        XCTAssertNil(ring.share(at: CGPoint(x: room + size.width + 40, y: middle.y), isHeld: false))
        XCTAssertNil(ring.share(at: middle, isHeld: false))
        XCTAssertNotNil(ring.share(at: middle, isHeld: true))
        // Another track grows out of this one; under Reduce Motion it is there at once.
        moment.loudness = []; moment.elapsed = 0.1
        XCTAssertNotEqual(ring.meshes(player: size, moment), ring.meshes(player: size, moment))
        moment.loudness = loud; moment.isStill = true
        XCTAssertEqual(ring.meshes(player: size, moment), ring.meshes(player: size, moment))
    }

    /// A press finds the player on the slab's front and the queue on its back, never the one it doesn't show; a flip comes
    /// to rest, and two come back to where it was.
    func testTheSolidShowsTheQueueOnItsBack() throws {
        let solid = PlexampSolid(), moment = PlexampShapeMoment(elapsed: 0.05), flat = PlexampSkinShape.solid.flat(player: size)
        let front = CGPoint(x: flat.width * 0.2, y: 100), back = CGPoint(x: flat.width * 0.7, y: 100)
        func after(_ frames: Int) -> [PlexampShapeMesh] { (0..<frames).map { _ in solid.meshes(player: size, moment) }.last! }
        let rest = after(1)
        XCTAssertEqual(after(1), rest, "still by itself")
        try assertFound(front, in: rest)
        XCTAssertNil(rest.shown(back))
        solid.turnOver()
        let flipped = after(60)
        XCTAssertEqual(after(1), flipped)
        try assertFound(back, in: flipped)
        XCTAssertNil(flipped.shown(front))
        solid.turnOver()
        XCTAssertEqual(after(60), rest)
        // Let go on the move it runs on, then stops; held still first it stops at once.
        solid.turning.turn(CGVector(dx: 40, dy: 0), in: 0.02); solid.turning.letGo(after: 0.01)
        let thrown = after(1)
        XCTAssertNotEqual(after(1), thrown)
        _ = after(100)
        XCTAssertEqual(after(1), after(1))
        solid.turning.turn(CGVector(dx: 40, dy: 0), in: 0.02); solid.turning.letGo(after: 0.5)
        XCTAssertEqual(after(1), after(1))
    }

    /// A double click flips the slab all the way, though the pointer moves a point or so after it; only a drag past 4 points
    /// from the press turns it, and an ordinary drag still does.
    func testASmallMoveAfterADoubleClickKeepsTheFlip() {
        let solid = PlexampSolid(), moment = PlexampShapeMoment(elapsed: 0.05)
        var pointer = PlexampShapePointer(point: .zero, screen: CGPoint(x: 100, y: 100), time: 0, player: size)
        _ = solid.press(pointer)
        pointer.clicks = 2; pointer.time = 0.1
        _ = solid.press(pointer)
        pointer.screen.x += 1; pointer.time = 0.12
        solid.drag(pointer)
        pointer.time = 0.2
        solid.release(pointer)
        for _ in 0..<60 { _ = solid.meshes(player: size, moment) }
        XCTAssertEqual(solid.turning.y, 180 - 26, accuracy: 0.1, "the flip runs to its end")

        pointer.clicks = 1; pointer.time = 1
        _ = solid.press(pointer)
        pointer.screen.x += 40; pointer.time = 1.05
        solid.drag(pointer)
        let before = solid.turning.y
        pointer.screen.x += 10; pointer.time = 1.1
        solid.drag(pointer)
        XCTAssertGreaterThan(solid.turning.y, before, "an ordinary drag still turns it")
    }

    /// Open, both halves of the sleeve can be used; shut, its cover hides them.
    func testTheGatefoldShutsToItsCover() throws {
        let sleeve = PlexampGatefold(), moment = PlexampShapeMoment(elapsed: 0.05), flat = PlexampSkinShape.gatefold.flat(player: size)
        func after(_ frames: Int) -> [PlexampShapeMesh] { (0..<frames).map { _ in sleeve.meshes(player: size, moment) }.last! }
        let open = after(1)
        for x in [0.1, 0.4, 0.6, 0.9] { try assertFound(CGPoint(x: flat.width * x, y: 60), in: open) }
        sleeve.turnOver()
        let shut = after(30)
        XCTAssertEqual(after(1), shut)
        XCTAssertEqual(shut.suffix(2).map(\.plane), [.cover, .spine])
        let under = try XCTUnwrap(shut.shown(CGPoint(x: flat.width * 0.25, y: 100)))
        XCTAssertNil(shut.flat(at: under))
        sleeve.turnOver()
        XCTAssertEqual(after(30), open)
    }

    /// Each shape takes a press on its own part and goes on from it: the view knows none of them.
    func testAShapeTakesItsOwnDrags() throws {
        let moment = PlexampShapeMoment(elapsed: 0.05)
        func pointer(_ meshes: [PlexampShapeMesh], _ flat: CGPoint, by: CGVector = .zero, at time: Double = 0) throws -> PlexampShapePointer {
            let point = try XCTUnwrap(meshes.shown(flat))
            return PlexampShapePointer(point: point, screen: CGPoint(x: by.dx, y: by.dy), time: time, on: meshes.top(at: point).map { ($0.grip.mesh, $0.point) }, player: size, canSeek: true)
        }
        let sleeve = PlexampGatefold(), flat = PlexampSkinShape.gatefold.flat(player: size), open = sleeve.meshes(player: size, moment)
        let edge = CGPoint(x: flat.width * 0.98, y: 100), middle = CGPoint(x: flat.width * 0.25, y: 100)
        XCTAssertTrue(sleeve.grabs(try pointer(open, edge)))
        XCTAssertFalse(sleeve.grabs(try pointer(open, middle)))
        // The board's side past that edge is the page's too, and no point of the player.
        var side = try pointer(open, CGPoint(x: flat.width - 0.5, y: 100))
        side.point.x += 4
        XCTAssertNil(open.top(at: side.point))
        side.on = nil
        XCTAssertTrue(sleeve.grabs(side))
        // By its edge it folds, elsewhere it turns, and a click shuts it.
        let fold = sleeve.fold, y = sleeve.turning.y
        for (at, folds) in [(edge, true), (middle, false)] {
            XCTAssertTrue(sleeve.press(try pointer(open, at)))
            sleeve.drag(try pointer(open, at, by: CGVector(dx: 10, dy: 0), at: 0.1))
            sleeve.drag(try pointer(open, at, by: CGVector(dx: 60, dy: 0), at: 0.2))
            sleeve.release(try pointer(open, at, by: CGVector(dx: 60, dy: 0), at: 1))
            XCTAssertEqual(sleeve.fold == fold, false, "folded by the first drag")
            XCTAssertEqual(sleeve.turning.y == y, folds)
        }
        XCTAssertEqual(sleeve.turnTitle, "Open the Sleeve", "folded behind")
        XCTAssertTrue(sleeve.press(try pointer(open, middle)))
        sleeve.release(try pointer(open, middle))
        XCTAssertEqual(sleeve.turnTitle, "Close the Sleeve")

        let scatter = PlexampScatter()
        scatter.cut([CGRect(x: 0, y: 0, width: 200, height: 300), CGRect(x: 200, y: 0, width: 200, height: 300)], skin: "A shape test's skin", size: size, left: [])
        let apart = scatter.meshes(player: size, moment), at = CGPoint(x: 100, y: 150), from = scatter.pieces[0].place.by
        XCTAssertTrue(scatter.press(try pointer(apart, at)))
        scatter.drag(try pointer(apart, at, by: CGVector(dx: 30, dy: -20)))
        XCTAssertEqual(scatter.pieces[0].place.by, from + SIMD2(30, 20))

        let ring = PlexampSongRing()
        _ = ring.meshes(player: size, moment)
        var top = PlexampShapePointer(point: CGPoint(x: PlexampSongRing.room + size.width, y: PlexampSongRing.room + size.height / 2), screen: .zero, time: 0, player: size)
        XCTAssertFalse(ring.press(top), "a stream can't be sought in")
        top.canSeek = true
        XCTAssertTrue(ring.seeks(top), "an outline press is a seek, so no edge takes it")
        var inside = top
        inside.point = CGPoint(x: PlexampSongRing.room + size.width / 2, y: PlexampSongRing.room + size.height / 2)
        XCTAssertFalse(ring.seeks(inside))
        XCTAssertTrue(ring.press(top))
        XCTAssertEqual(try XCTUnwrap(ring.scrub), 0.25, accuracy: 0.02)
        ring.release(top)
        XCTAssertNil(ring.scrub)
    }

    /// Its boards leave no holes: not at the hinge between them, nor where a corner's rounding runs to a point.
    func testTheGatefoldHasNoHoles() throws {
        let sleeve = PlexampGatefold(), flat = PlexampSkinShape.gatefold.flat(player: size)
        let meshes = sleeve.meshes(player: size, PlexampShapeMoment(elapsed: 0.05))
        func isCovered(_ p: CGPoint) -> Bool {
            meshes.contains { mesh in
                stride(from: 0, to: mesh.indices.count, by: 3).contains { i in
                    let c = mesh.indices[i..<i + 3].map { mesh.vertices[Int($0)].shown }, p = SIMD2(Float(p.x), Float(p.y))
                    let turns = (0..<3).map { k in (c[(k + 1) % 3] - c[k], p - c[k]) }.map { $0.0.x * $0.1.y - $0.0.y * $0.1.x }
                    return turns.allSatisfy { $0 >= 0 } || turns.allSatisfy { $0 <= 0 }
                }
            }
        }
        let half = flat.width / 2
        for y in stride(from: 0.1, through: 0.9, by: 0.1) {
            let a = try XCTUnwrap(meshes.shown(CGPoint(x: half - 0.1, y: flat.height * y))), b = try XCTUnwrap(meshes.shown(CGPoint(x: half + 0.1, y: flat.height * y)))
            for k in stride(from: 0.0, through: 1, by: 0.05) { XCTAssertTrue(isCovered(CGPoint(x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k)), "hinge \(y) \(k)") }
        }
        for (x, y) in [(0.0, 0.0), (0, flat.height), (flat.width, 0), (flat.width, flat.height)] {
            let corner = try XCTUnwrap(meshes.shown(CGPoint(x: x, y: y)))
            XCTAssertTrue(isCovered(CGPoint(x: corner.x + (x == 0 ? -0.3 : 0.3), y: corner.y + (y == 0 ? -0.3 : 0.3))), "corner \(x) \(y)")
        }
    }

    /// Its page folds over the player and behind it, by its free edge; turned round it shows the cover, and it opens facing the eye.
    func testTheGatefoldFoldsBothWaysAndTurns() throws {
        let sleeve = PlexampGatefold(), moment = PlexampShapeMoment(elapsed: 0.05), flat = PlexampSkinShape.gatefold.flat(player: size)
        func after(_ frames: Int) -> [PlexampShapeMesh] { (0..<frames).map { _ in sleeve.meshes(player: size, moment) }.last! }
        let player = CGPoint(x: flat.width * 0.25, y: 100), queue = CGPoint(x: flat.width * 0.75, y: 100)
        func isEdge(_ p: CGPoint, _ meshes: [PlexampShapeMesh]) throws -> Bool {
            let on = try XCTUnwrap(meshes.top(at: p))
            return sleeve.isEdge(mesh: on.grip.mesh, flat: on.point, player: size, within: 0.25)
        }
        let open = after(1)
        XCTAssertTrue(try isEdge(XCTUnwrap(open.shown(CGPoint(x: flat.width * 0.98, y: 100))), open))
        XCTAssertFalse(try isEdge(XCTUnwrap(open.shown(queue)), open))
        XCTAssertFalse(try isEdge(XCTUnwrap(open.shown(player)), open))

        // Dragged right it goes behind, and the player is on top, all of it.
        sleeve.bend(from: sleeve.fold, by: 1000, player: size)
        let behind = after(1)
        try assertFound(player, in: behind)
        try assertFound(CGPoint(x: flat.width * 0.02, y: 100), in: behind)
        XCTAssertNil(behind.shown(queue))
        XCTAssertEqual(after(1), behind, "it stays as it is left")
        // Turned round, the cover on the other page is out.
        sleeve.turning.turn(CGVector(dx: 400, dy: 0), in: 0.02); sleeve.turning.letGo(after: 1)
        XCTAssertNil(after(1).shown(player))

        // Dragged left it goes over the player: the cover is on top, and its free edge is at the left.
        sleeve.turnOver()
        XCTAssertEqual(after(60), open)
        sleeve.bend(from: sleeve.fold, by: -1000, player: size)
        let shut = after(1), under = try XCTUnwrap(shut.shown(player))
        XCTAssertNil(shut.flat(at: under))
        XCTAssertTrue(try isEdge(XCTUnwrap(shut.shown(CGPoint(x: flat.width * 0.02, y: 100))), shut))
        XCTAssertFalse(try isEdge(under, shut))
    }

    /// Folded behind or over the player its page is got hold of by the free edge on top, and a drag either way opens it; a
    /// double click on the shut sleeve opens it and leaves it open.
    func testAShutGatefoldIsEasyToOpen() throws {
        let moment = PlexampShapeMoment(elapsed: 0.05), flat = PlexampSkinShape.gatefold.flat(player: size)
        for way in [1000.0, -1000] {
            for dx in [-60.0, 60] {
                let sleeve = PlexampGatefold()
                _ = sleeve.meshes(player: size, moment)
                sleeve.bend(from: sleeve.fold, by: way, player: size)
                let meshes = sleeve.meshes(player: size, moment), at = try XCTUnwrap(meshes.shown(CGPoint(x: flat.width * 0.02, y: 100)))
                func pointer(_ by: CGFloat, clicks: Int = 1) -> PlexampShapePointer {
                    PlexampShapePointer(point: at, screen: CGPoint(x: by, y: 0), time: 0, clicks: clicks, on: meshes.top(at: at).map { ($0.grip.mesh, $0.point) }, player: size)
                }
                XCTAssertTrue(sleeve.grabs(pointer(0)))
                // The boards' sides past it too, or the drag would size the window.
                var side = pointer(0)
                let corner = try XCTUnwrap(meshes.shown(CGPoint(x: 0.5, y: 100)))
                (side.point, side.on) = (CGPoint(x: corner.x - 6, y: corner.y), nil)
                XCTAssertTrue(sleeve.grabs(side), "\(way)")
                XCTAssertTrue(sleeve.press(pointer(0)))
                sleeve.drag(pointer(dx / 10)); sleeve.drag(pointer(dx / 10 + dx))
                XCTAssertLessThan(abs(sleeve.fold), 150, "\(way) \(dx)")
                XCTAssertEqual(sleeve.fold > 0, way > 0)
                sleeve.drag(pointer(dx * 10))
                XCTAssertEqual(sleeve.fold, 0, accuracy: 0.01)
            }
        }
        // Let go, the page goes on by itself to the next place it rests, one a drag, and back after next to nothing.
        let rest = PlexampGatefold().fold
        for (from, dx, to) in [(rest, -30.0, -179.5), (rest, 30, 179.5), (rest, 5, rest), (-179.5, 30, rest), (-179.5, 500, rest), (179.5, 30, rest), (179.5, -500, rest)] {
            let sleeve = PlexampGatefold()
            if from != rest { sleeve.bend(from: rest, by: from * 10, player: size) }
            let meshes = sleeve.meshes(player: size, moment), at = try XCTUnwrap(meshes.shown(CGPoint(x: flat.width * (from == rest ? 0.98 : 0.02), y: 100)))
            func pointer(_ by: CGFloat) -> PlexampShapePointer {
                PlexampShapePointer(point: at, screen: CGPoint(x: by, y: 0), time: 0, on: meshes.top(at: at).map { ($0.grip.mesh, $0.point) }, player: size)
            }
            XCTAssertTrue(sleeve.press(pointer(0)))
            // The first 5 points only tell a drag from a click.
            let start = dx < 0 ? -5.0 : 5
            sleeve.drag(pointer(start)); sleeve.drag(pointer(start + dx)); sleeve.release(pointer(start + dx))
            for _ in 0..<60 { _ = sleeve.meshes(player: size, moment) }
            XCTAssertEqual(sleeve.fold, to, "\(from) by \(dx)")
            // Shut, it shows the track down its back, and nowhere else.
            XCTAssertEqual(sleeve.meshes(player: size, moment).contains { $0.plane == .spine }, to == -179.5, "\(to)")
        }
        // A drag of 140 points folds it all the way at any size, so that it never takes the pointer off the screen.
        for size in [size, CGSize(width: 1900, height: 1100)] {
            let sleeve = PlexampGatefold()
            sleeve.bend(from: 0, by: -140, player: size)
            XCTAssertLessThan(sleeve.fold, -179)
            sleeve.bend(from: sleeve.fold, by: 140, player: size)
            XCTAssertEqual(sleeve.fold, 0, accuracy: 0.01)
        }
        let sleeve = PlexampGatefold()
        sleeve.turnOver()
        for _ in 0..<30 { _ = sleeve.meshes(player: size, moment) }
        for clicks in [1, 2] {
            let pointer = PlexampShapePointer(point: CGPoint(x: size.width / 2, y: size.height / 2), screen: .zero, time: 0, clicks: clicks, on: nil, player: size)
            XCTAssertEqual(sleeve.grabs(pointer), clicks == 2)
            XCTAssertTrue(sleeve.press(pointer))
            sleeve.release(pointer)
            _ = sleeve.meshes(player: size, moment)
        }
        XCTAssertFalse(sleeve.isTurnedOver)
        for _ in 0..<60 { _ = sleeve.meshes(player: size, moment) }
        XCTAssertEqual(sleeve.fold, PlexampGatefold().fold)
    }

    /// However it is turned, the player and the queue are found on its front, each where it is drawn, and nothing past them
    /// on the board; from behind there is the cover alone. It stays as it is left.
    func testEveryControlOfTheDioramaIsReached() throws {
        let set = PlexampDiorama()
        let moment = PlexampShapeMoment(elapsed: 0.05)
        for (x, y) in [(9.0, -24.0), (0, 0), (30, 40), (-30, -40)] {
            set.turning.go(toX: x, y: y)
            let meshes = (0..<80).map { _ in set.meshes(player: size, moment) }.last!
            XCTAssertEqual(set.meshes(player: size, moment), meshes)
            for x in [20.0, 120, 230, 270, 380] { for y in [10.0, 150, 290] { try assertFound(CGPoint(x: x, y: y), in: meshes) } }
        }
        let board = try XCTUnwrap(set.meshes(player: size, moment).first { $0.plane == .backdrop && $0.paint.isPlayer })
        XCTAssertNil([board].flat(at: try XCTUnwrap([board].shown(CGPoint(x: 200, y: 150)))))
        set.turning.go(toX: 9, y: -24)
        XCTAssertFalse(set.isTurnedOver)
        set.turnOver()
        XCTAssertTrue(set.isTurnedOver)
        let back = (0..<80).map { _ in set.meshes(player: size, moment) }.last!
        XCTAssertEqual(back.last?.plane, .cover)
        XCTAssertFalse(back.contains { $0.paint == .plane })
    }

    /// A queue with no left margin beside the player is in the middle of a face of its own.
    func testTheQueueIsInTheMiddleOfItsFace() throws {
        let row: [String: Any] = ["type": "box", "style": ["height": 20], "fill": "#ff0000"]
        let package = try skin("a", root: ["type": "box", "style": ["flex": 1]], below: ["type": "box", "style": ["paddingHorizontal": 24], "styleBeside": ["paddingLeft": 0], "children": [row]])
        for isHalved in [true, false] {
            let stage = PlexampSkinStage(skin: package)
            stage.isHalved = isHalved
            stage.machine.inputs["beside"] = .bool(true)
            _ = try XCTUnwrap(stage.planes(window: CGSize(width: 960, height: 540), pixelRatio: 1, isSplit: false))
            let below = try XCTUnwrap(stage.lastBelow), box = try XCTUnwrap(below.root.children.first).frame
            XCTAssertEqual(abs(box.minX - (below.size.width - box.maxX)) < 0.6, isHalved, "\(box) in \(below.size)")
            XCTAssertGreaterThan(below.size.width - box.maxX, 0)
        }
    }

    /// A piece is found where it was dragged, in a window grown for it; the places are kept for the skin, whatever the size,
    /// and scrolled into the queue it is whole.
    func testThePiecesOfTheScatterStayWhereTheyAreLeft() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "PlexampScatterTests"))
        defer { defaults.removePersistentDomain(forName: "PlexampScatterTests") }
        let moment = PlexampShapeMoment(elapsed: 0.05), areas = [CGRect(x: 20, y: 20, width: 200, height: 150), CGRect(x: 20, y: 200, width: 360, height: 40)]
        let scatter = PlexampScatter()
        scatter.cut(areas, skin: "a", size: size, left: [])
        _ = scatter.makeRoom(spare: 0)
        let small = scatter.margins
        scatter.move(0, to: SIMD2(300, -100))
        XCTAssertTrue(scatter.makeRoom(spare: 120))
        XCTAssertGreaterThan(scatter.margins.right, small.right)
        XCTAssertFalse(scatter.makeRoom(spare: 120), "there is room to spare")
        XCTAssertTrue(scatter.makeRoom(spare: 0))
        var meshes = scatter.meshes(player: size, moment)
        XCTAssertEqual(scatter.meshes(player: size, moment), meshes)
        try assertFound(CGPoint(x: 100, y: 60), in: meshes)
        try assertFound(CGPoint(x: 300, y: 220), in: meshes)
        XCTAssertNil(meshes.shown(CGPoint(x: 300, y: 100)), "on no piece")
        let shown = try XCTUnwrap(meshes.shown(CGPoint(x: 120, y: 95)))
        XCTAssertEqual(shown.x, scatter.margins.left + 420, accuracy: 0.1)
        XCTAssertEqual(meshes.flat(at: shown).flatMap { scatter.piece(ofMesh: $0.grip.mesh) }, 0)
        for v in meshes.flatMap(\.vertices) {
            XCTAssertTrue(CGRect(x: 0, y: 0, width: size.width + scatter.margins.left + scatter.margins.right, height: size.height + scatter.margins.top + scatter.margins.bottom)
                .contains(CGPoint(x: CGFloat(v.shown.x), y: CGFloat(v.shown.y))))
        }

        scatter.keep(in: defaults)
        let next = PlexampScatter(), twice = CGAffineTransform(scaleX: 2, y: 2)
        next.cut(areas.map { $0.applying(twice) } + [CGRect(x: 700, y: 20, width: 80, height: 60)], skin: "a", size: size.applying(twice),
                 left: PlexampScatter.places(for: "a", in: defaults))
        XCTAssertEqual(next.pieces[0].place.by, SIMD2(300, -100))
        XCTAssertEqual(PlexampScatter.places(for: "b", in: defaults), [])

        // A page scrolled into the queue is whole.
        scatter.isScrolled = true
        for _ in 0..<12 { meshes = scatter.meshes(player: size, moment) }
        XCTAssertEqual(meshes.count, 2)
        try assertFound(CGPoint(x: 300, y: 100), in: meshes)
        // Out of reach it isn't let go.
        scatter.move(0, to: SIMD2(9000, 9000))
        XCTAssertLessThan(scatter.pieces[0].place.by.x, 1000)
    }

    /// A closed piece is gone, for the next launch too, until the pieces are reset; the last one can't be closed.
    func testAPieceOfTheScatterCloses() throws {
        let skin = "PlexampShapeTests closing", moment = PlexampShapeMoment(elapsed: 0.05)
        defer { UserDefaults.standard.removeObject(forKey: "plexampScatter." + skin) }
        let areas = [CGRect(x: 20, y: 20, width: 200, height: 150), CGRect(x: 20, y: 200, width: 360, height: 40)], scatter = PlexampScatter()
        scatter.cut(areas, skin: skin, size: size, left: [])
        let corner = try XCTUnwrap(scatter.closeCorner(0)), shown = try XCTUnwrap(scatter.meshes(player: size, moment).shown(CGPoint(x: 220, y: 20)))
        XCTAssertEqual(corner.x, shown.x, accuracy: 0.1)
        XCTAssertEqual(corner.y, shown.y, accuracy: 0.1)
        scatter.close(0)
        let meshes = scatter.meshes(player: size, moment)
        XCTAssertNil(meshes.shown(CGPoint(x: 100, y: 60)))
        try assertFound(CGPoint(x: 300, y: 220), in: meshes)
        XCTAssertEqual(scatter.piece(ofMesh: 1), 1)
        XCTAssertNil(scatter.closeCorner(1))
        scatter.close(1)
        XCTAssertEqual(scatter.pieces.map(\.place.isClosed), [true, nil])

        scatter.keep()
        let next = PlexampScatter()
        next.cut(areas, skin: skin, size: size, left: PlexampScatter.places(for: skin))
        XCTAssertEqual(next.pieces.map(\.place.isClosed), [true, nil])
        next.move(1, to: SIMD2(200, 90))
        next.reset()
        next.keep()
        XCTAssertEqual(next.meshes(player: size, moment).count, 4)
        let first = PlexampScatter()
        first.cut(areas, skin: skin, size: size, left: [])
        XCTAssertEqual(next.pieces, first.pieces, "where they first lay, still apart")
        XCTAssertEqual(PlexampScatter.places(for: skin), first.pieces.map(\.place))
    }

    /// Unboxed, the pieces are the skin's objects with no background, each still found and closed by itself; a skin that is all background keeps it.
    func testTheScattersPiecesCanBeUnboxed() throws {
        let moment = PlexampShapeMoment(elapsed: 0.05), areas = [CGRect(x: 20, y: 20, width: 200, height: 150), CGRect(x: 20, y: 200, width: 360, height: 40)]
        func scatter(_ skin: String) -> PlexampScatter {
            let scatter = PlexampScatter()
            scatter.isUnboxed = true
            scatter.cut(areas, skin: skin, size: size, left: [])
            return scatter
        }
        let unboxed = scatter("a"), meshes = unboxed.meshes(player: size, moment)
        XCTAssertFalse(meshes.contains { $0.plane == .whole })
        for (i, area) in areas.enumerated() {
            let middle = CGPoint(x: area.midX, y: area.midY)
            try assertFound(middle, in: meshes)
            XCTAssertEqual(meshes.flat(at: try XCTUnwrap(meshes.shown(middle))).flatMap { unboxed.piece(ofMesh: $0.grip.mesh) }, i)
        }
        XCTAssertTrue(scatter("Splat").meshes(player: size, moment).allSatisfy { $0.plane == .whole })
    }

    /// A piece the skin doesn't show for a while, as its layout changes with the track, is still closed when it does again.
    func testAClosedPieceIsRememberedThroughAnotherLayout() {
        let areas = [CGRect(x: 20, y: 20, width: 200, height: 150), CGRect(x: 20, y: 200, width: 360, height: 40)], scatter = PlexampScatter()
        scatter.cut(areas, skin: "a", size: size, left: [])
        scatter.close(1)
        scatter.cut([areas[0]], skin: "a", size: size, left: [])
        scatter.cut(areas, skin: "a", size: size, left: [])
        XCTAssertEqual(scatter.pieces.map(\.place.isClosed), [nil, true])
    }

    /// Worn again, after another shape or a launch, a shape is on the side it was left on.
    func testAShapeIsWornAgainAsItWasLeft() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "PlexampSideTests"))
        defer { defaults.removePersistentDomain(forName: "PlexampSideTests") }
        for shape in [PlexampSkinShape.solid, .gatefold] {
            let first = try XCTUnwrap(shape.motionAsLeft(player: size, in: defaults))
            XCTAssertFalse(first.isTurnedOver, "\(shape)")
            first.turnOver()
            shape.keepSide(of: first, in: defaults)
            let next = try XCTUnwrap(shape.motionAsLeft(player: size, in: defaults)), moment = PlexampShapeMoment(elapsed: 0.05)
            XCTAssertTrue(next.isTurnedOver, "\(shape)")
            XCTAssertEqual(next.meshes(player: size, moment), next.meshes(player: size, moment), "\(shape) is there already")
            next.turnOver()
            shape.keepSide(of: next, in: defaults)
            XCTAssertFalse(try XCTUnwrap(shape.motionAsLeft(player: size, in: defaults)).isTurnedOver, "\(shape)")
        }
    }

    /// A piece restored from a larger player is kept in reach of the smaller one, as a drag keeps it.
    func testARestoredPieceStaysInReach() {
        let scatter = PlexampScatter(), size = CGSize(width: 500, height: 320)
        scatter.cut([CGRect(x: 20, y: 20, width: 200, height: 150)], skin: "a", size: size,
                    left: [PlexampScatter.Place(home: SIMD2(0.24, 0.3), by: SIMD2(1500, 0), turn: 0)])
        // Its middle is at most 420 points past the player's right edge (`PlexampScatter.reach`).
        XCTAssertEqual(scatter.pieces[0].place.by.x, 800, accuracy: 0.001)
    }

    /// A drag keeps the piece it began on, though another piece lies over the pointer now.
    func testADragKeepsItsPieceOverAnother() throws {
        let scatter = PlexampScatter(), size = CGSize(width: 480, height: 320)
        // Each piece where it is cut, unturned, so the picture is the plain one.
        let places = [PlexampScatter.Place(home: SIMD2(100.0 / 480, 100.0 / 320), by: .zero, turn: 0), PlexampScatter.Place(home: SIMD2(340.0 / 480, 100.0 / 320), by: .zero, turn: 0)]
        scatter.cut([CGRect(x: 0, y: 0, width: 200, height: 200), CGRect(x: 240, y: 0, width: 200, height: 200)], skin: "a", size: size, left: places)
        scatter.move(1, to: SIMD2(-200, 0))
        let meshes = scatter.meshes(player: size, PlexampShapeMoment(elapsed: 0.05))
        let left = scatter.margins.left, top = scatter.margins.top
        let grip = try XCTUnwrap(meshes.flat(at: CGPoint(x: 30 + left, y: 100 + top))).grip
        let over = CGPoint(x: 150 + left, y: 100 + top)
        XCTAssertEqual(try XCTUnwrap(meshes.flat(at: over)).point.x, 350, accuracy: 0.5, "the piece on top")
        XCTAssertEqual(try XCTUnwrap(meshes.flat(at: over, held: grip)).point.x, 150, accuracy: 0.5, "the piece dragged")
    }

    /// Scrolled into a queue below, the player is whole, as the queue lies across the pieces; back up, they go back.
    func testAScrolledPageIsWhole() {
        let scatter = PlexampScatter(), size = CGSize(width: 480, height: 640)
        scatter.cut([CGRect(x: 0, y: 0, width: 200, height: 200), CGRect(x: 240, y: 300, width: 200, height: 200)], skin: "a", size: size, left: [])
        let places = scatter.pieces.map(\.place.by)
        func settled() -> Int { (0..<60).map { _ in scatter.meshes(player: size, PlexampShapeMoment(elapsed: 0.05)).count }.last! }
        XCTAssertEqual(settled(), 4)
        scatter.isScrolled = true
        XCTAssertEqual(settled(), 2)
        scatter.isScrolled = false
        XCTAssertEqual(settled(), 4)
        XCTAssertEqual(scatter.pieces.map(\.place.by), places)
    }

    /// A new hold stops a turn that runs on after a release; a drag keeps the momentum it builds.
    func testANewHoldStopsARunningTurn() {
        var turning = PlexampTurning(x: 0, y: 0, steepest: 40)
        func pointer(_ screen: CGFloat, at time: TimeInterval) -> PlexampShapePointer {
            PlexampShapePointer(point: .zero, screen: CGPoint(x: screen, y: 0), time: time, player: size)
        }
        turning.hold(pointer(100, at: 0))
        turning.drag(pointer(120, at: 0.05))
        turning.release(pointer(120, at: 0.05))
        turning.step(PlexampShapeMoment(elapsed: 0.05))
        XCTAssertGreaterThan(turning.y, 9, "let go while moving, it runs on")
        turning.hold(pointer(130, at: 0.2))
        let held = turning.y
        turning.step(PlexampShapeMoment(elapsed: 0.05))
        XCTAssertEqual(turning.y, held, accuracy: 1e-9)
    }

    private func assertFound(_ point: CGPoint, in meshes: [PlexampShapeMesh], line: UInt = #line) throws {
        let back = try XCTUnwrap(meshes.flat(at: try XCTUnwrap(meshes.shown(point), line: line)), line: line).point
        XCTAssertEqual(back.x, point.x, accuracy: 0.1, line: line)
        XCTAssertEqual(back.y, point.y, accuracy: 0.1, line: line)
    }

    /// The corners and sides stay in the window however it is turned.
    func testTheSolidShapesStayInTheirWindow() {
        for size in [CGSize(width: 960, height: 640), CGSize(width: 402, height: 874), CGSize(width: 640, height: 640), CGSize(width: 240, height: 240), CGSize(width: 960, height: 400), CGSize(width: 2400, height: 1280), CGSize(width: 1200, height: 2000), CGSize(width: 3696, height: 2016)] {
            for (shape, motion) in [(PlexampSkinShape.solid, PlexampSolid() as PlexampShapeMotion), (.gatefold, PlexampGatefold()), (.diorama, PlexampDiorama())] {
                XCTAssertLessThanOrEqual(overhang(shape, motion, at: size), 0, "\(shape) at \(size)")
            }
        }
    }

    /// Near-square players, where a turned shape reaches furthest past its room.
    func testTheSolidShapesStayInANearSquareWindow() {
        for size in [CGSize(width: 800, height: 800), CGSize(width: 960, height: 800), CGSize(width: 960, height: 960), CGSize(width: 1200, height: 1200), CGSize(width: 1400, height: 1400)] {
            for (shape, motion) in [(PlexampSkinShape.solid, PlexampSolid() as PlexampShapeMotion), (.gatefold, PlexampGatefold()), (.diorama, PlexampDiorama())] {
                XCTAssertLessThanOrEqual(overhang(shape, motion, at: size), 0, "\(shape) at \(size)")
            }
        }
    }

    /// A wide device is wider than it is tall, and as large as its window at rest.
    func testAWideSlabStaysInItsWindow() {
        for size in [CGSize(width: 960, height: 640), CGSize(width: 1400, height: 1400)] {
            XCTAssertLessThanOrEqual(overhang(.solid, PlexampSolid(), at: size, aspect: 1.6), 0, "\(size)")
        }
    }

    /// How far a shape's vertices reach past its window over a run of turns and looks, in points: 0 or less where all stay in.
    private func overhang(_ shape: PlexampSkinShape, _ motion: PlexampShapeMotion, at size: CGSize, aspect: Double = PlexampSkin.plainAspect) -> CGFloat {
        let window = CGRect(x: 0, y: 0, width: size.width + shape.room * 2, height: size.height + shape.room * 2)
        var past: CGFloat = 0
        for frame in 0..<800 {
            if let turned = motion as? PlexampTurnedMotion { turned.turning.turn(CGVector(dx: 9, dy: frame % 200 < 100 ? 9 : -9), in: 0.02) }
            // Through each fold, turned right round twice at it.
            if let sleeve = motion as? PlexampGatefold { sleeve.bend(from: Double(frame) * 0.45 - 180, by: 0, player: size) }
            for v in motion.meshes(player: size, .init(elapsed: 0.02, aspect: aspect)).flatMap(\.vertices) {
                past = max(past, -CGFloat(v.shown.x), -CGFloat(v.shown.y), CGFloat(v.shown.x) - window.maxX, CGFloat(v.shown.y) - window.maxY)
            }
        }
        return past
    }

    /// Off the shape there is nothing, but for a drag that began on it, which goes on past the edge.
    func testADragGoesOnPastTheEdge() throws {
        let meshes = PlexampSkinShape.flat.meshes(player: size), room = PlexampSkinShape.flat.room
        XCTAssertNil(meshes.flat(at: CGPoint(x: room - 5, y: 100)))
        let grip = try XCTUnwrap(meshes.flat(at: CGPoint(x: room + 5, y: 100))).grip
        let past = try XCTUnwrap(meshes.flat(at: CGPoint(x: room - 25, y: 100), held: grip)).point
        XCTAssertEqual(past.x, -25, accuracy: 0.05)
        XCTAssertEqual(past.y, 100 - room, accuracy: 0.05)
    }

    /// The flat shape shows the skin as Boxed does, to a rounding step, with clear room round it.
    func testTheFlatShapeShowsTheSkinAsBoxedDoes() throws {
        try XCTSkipIf(PlexampBufferPool.device == nil, "needs a GPU")
        func stage() throws -> PlexampSkinStage {
            PlexampSkinStage(skin: try skin("a", root: ["type": "box", "style": ["flex": 1, "padding": 40], "fill": "#204060", "children": [
                ["type": "box", "style": ["width": 90, "height": 60], "fill": "#ff8000", "radius": 12],
            ]]))
        }
        let frame = try XCTUnwrap(try stage().frame(window: size, pixelRatio: 2))
        let planes = try XCTUnwrap(try stage().planes(window: size, pixelRatio: 2))
        XCTAssertNil(planes[.queue])
        let room = PlexampSkinShape.flat.room, window = CGSize(width: size.width + room * 2, height: size.height + room * 2)
        let surface = try XCTUnwrap(PlexampFrameState().surface(planes, on: PlexampSkinShape.flat.meshes(player: size), player: size, window: window, pixelRatio: 2))
        XCTAssertEqual(surface.width, Int(window.width * 2))
        let data = try XCTUnwrap(frame.dataProvider?.data as Data?), edge = Int(room * 2)
        surface.lock(options: .readOnly, seed: nil)
        defer { surface.unlock(options: .readOnly, seed: nil) }
        let bytes = surface.baseAddress.assumingMemoryBound(to: UInt8.self)
        XCTAssertEqual(bytes[surface.bytesPerRow * 10 + 10 * 4 + 3], 0, "the room is clear")
        var most = 0
        for y in stride(from: 1, to: frame.height - 1, by: 3) {
            for x in stride(from: 1, to: frame.width - 1, by: 3) {
                let a = y * frame.bytesPerRow + x * 4, b = (y + edge) * surface.bytesPerRow + (x + edge) * 4
                for (c, d) in [(0, 2), (1, 1), (2, 0)] { most = max(most, abs(Int(data[a + c]) - Int(bytes[b + d]))) }
            }
        }
        XCTAssertLessThanOrEqual(most, 2)
    }

    /// Unboxed shows the objects and, close round them, the backdrop's own colour; the rest is clear, for clicks to go through.
    func testUnboxedShowsTheObjectsInAHaloOfTheirBackdrop() throws {
        try XCTSkipIf(PlexampBufferPool.device == nil, "needs a GPU")
        let stage = PlexampSkinStage(skin: try skin("a", root: ["type": "box", "style": ["flex": 1, "padding": 100], "fill": "#204060", "children": [
            ["type": "box", "style": ["width": 90, "height": 60], "fill": "#ff8000"],
            // A key that draws nothing: a click on it is still the player's, where its transforms put it.
            ["type": "button", "action": "next", "translateX": 60, "style": ["width": 40, "height": 20, "marginTop": 50]],
        ]]))
        let planes = try XCTUnwrap(stage.planes(window: size, pixelRatio: 2))
        let object = try XCTUnwrap(stage.lastScene?.root.children.first?.frame), scale = try XCTUnwrap(stage.layout?.scale)
        let box = object.applying(CGAffineTransform(scaleX: scale, y: scale))
        let shape = PlexampSkinShape.unboxed, window = CGSize(width: size.width + shape.room * 2, height: size.height + shape.room * 2)
        let surface = try XCTUnwrap(PlexampFrameState().surface(planes, on: shape.meshes(player: size), player: size, window: window, pixelRatio: 2))
        surface.lock(options: .readOnly, seed: nil)
        defer { surface.unlock(options: .readOnly, seed: nil) }
        /// Red, green, blue and alpha at a point of the player, premultiplied.
        func pixel(_ x: CGFloat, _ y: CGFloat) -> [Int] {
            let p = surface.baseAddress.assumingMemoryBound(to: UInt8.self) + Int((y + shape.room) * 2) * surface.bytesPerRow + Int((x + shape.room) * 2) * 4
            return [2, 1, 0, 3].map { Int(p[$0]) }
        }
        XCTAssertEqual(pixel(box.midX, box.midY), [255, 128, 0, 255])
        let halo = pixel(box.minX - 3, box.midY)
        XCTAssertGreaterThan(halo[3], 60)
        XCTAssertLessThan(halo[3], 255)
        for (c, wanted) in zip(halo, [0x20, 0x40, 0x60]) { XCTAssertEqual(Double(c) / Double(halo[3]) * 255, Double(wanted), accuracy: 4) }
        let key = try XCTUnwrap(stage.lastScene?.root.children.last?.frame).applying(CGAffineTransform(scaleX: scale, y: scale))
        XCTAssertEqual(pixel(key.midX + 60 * scale, key.midY), [0, 0, 0, 1])
        XCTAssertEqual(pixel(key.midX, key.midY), [0, 0, 0, 0])
        for (x, y) in [(box.minX - 16, box.midY), (box.maxX + 16, box.midY), (box.midX, box.maxY + 16), (-20, box.midY)] { XCTAssertEqual(pixel(x, y), [0, 0, 0, 0], "\(x), \(y)") }
    }

    /// One shape for every skin it suits, until each is let keep its own.
    func testOneShapeForAllSkinsOrEachItsOwn() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "PlexampShapeTests"))
        defer { defaults.removePersistentDomain(forName: "PlexampShapeTests") }
        func chosen(_ skin: String) -> PlexampSkinShape { PlexampSkinShape.chosen(for: skin, in: defaults) }
        XCTAssertEqual(chosen("a"), .boxed)
        PlexampSkinShape.unboxed.choose(for: "a", in: defaults)
        XCTAssertEqual(["a", "b", "Splat"].map(chosen), [.unboxed, .unboxed, .boxed], "Splat has nothing to unbox")
        // Off and on again over a skin it doesn't suit boxes no other.
        PlexampSkinShape.setPerSkin(true, wearing: "Splat", in: defaults)
        PlexampSkinShape.setPerSkin(false, wearing: "Splat", in: defaults)
        XCTAssertEqual(["a", "Splat"].map(chosen), [.unboxed, .boxed])

        PlexampSkinShape.setPerSkin(true, wearing: "a", in: defaults)
        XCTAssertEqual(["a", "b"].map(chosen), [.unboxed, .unboxed], "nothing changes until one is chosen")
        PlexampSkinShape.boxed.choose(for: "a", in: defaults)
        XCTAssertEqual(["a", "b"].map(chosen), [.boxed, .unboxed])

        // Back to one for all: the worn skin's.
        PlexampSkinShape.setPerSkin(false, wearing: "a", in: defaults)
        XCTAssertEqual(["a", "b"].map(chosen), [.boxed, .boxed])
        // One a later version knows and this one doesn't.
        defaults.set("moebius", forKey: "plexampSkinShape")
        XCTAssertEqual(chosen("a"), .boxed)
    }

    /// Next Shape goes round those a skin can wear, and never to the test's own.
    func testStepsRoundTheShapesThatSuit() {
        var seen = [PlexampSkinShape.boxed]
        while seen.count < 2 || seen.last != .boxed { seen.append(seen.last!.neighbour(1, for: "a")) }
        XCTAssertEqual(seen, PlexampSkinShape.allCases.filter { $0 != .flat } + [.boxed])
        XCTAssertEqual(PlexampSkinShape.boxed.neighbour(-1, for: "a"), seen[seen.count - 2])
        XCTAssertEqual(PlexampSkinShape.boxed.neighbour(1, for: "Splat"), .songShaped)
        XCTAssertFalse(PlexampSkinShape.diorama.suits("Splat"))
    }

    /// The player stays where it is as its window takes a shape and gives it up, and is what is saved.
    func testThePlayerStaysPutAsItsWindowChangesShape() throws {
        let keys = ["plexampSkinShape", "plexampSkinShapePerSkin", "plexampSkinShape.PlexampShapeTests skin"]
        defer { keys.forEach(UserDefaults.standard.removeObject) }
        keys.forEach(UserDefaults.standard.removeObject)
        let name = "PlexampShapeTests skin"
        PlexampSkinShape.setPerSkin(true, wearing: name)
        let controller = PlexampSkinMainWindowController()
        controller.prepareForUITeardown()
        let window = try XCTUnwrap(controller.window)
        controller.present((PlexampPresentedSkin(skin: try skin(name)), URL(fileURLWithPath: "/a.json")), error: nil)
        let player = NSRect(x: 200, y: 200, width: 500, height: 400), room = PlexampSkinShape.flat.room
        controller.restoreFrame(player)
        XCTAssertEqual(window.frame, player)
        XCTAssertTrue(window.isOpaque)

        controller.chooseShape(.flat)
        XCTAssertEqual(window.frame, player.insetBy(dx: -room, dy: -room))
        XCTAssertEqual(controller.frameForPersistence, player)
        XCTAssertFalse(window.styleMask.contains(.titled), "a titled window takes the clicks on its clear parts")
        XCTAssertFalse(window.isOpaque)
        XCTAssertTrue(window.canBecomeKey)
        controller.restoreFrame(player)
        XCTAssertEqual(window.frame, player.insetBy(dx: -room, dy: -room), "a relaunch does not grow it")

        // Worn by this skin alone.
        controller.present((PlexampPresentedSkin(skin: try skin("PlexampShapeTests other")), URL(fileURLWithPath: "/b.json")), error: nil)
        XCTAssertEqual(window.frame, player)
        XCTAssertTrue(window.styleMask.contains([.titled, .resizable]))
        XCTAssertTrue(window.isOpaque)
        XCTAssertTrue(window.hasShadow)
    }

    /// Where a plain drag turns the shape or moves a piece, ⌘-drag moves the window and starts nothing else, and a tooltip says so.
    func testACommandDragMovesAShapeThatTakesDrags() throws {
        final class Window: NSWindow { var drags = 0; override func performDrag(with event: NSEvent) { drags += 1 } }
        let window = Window(contentRect: NSRect(x: 0, y: 0, width: 700, height: 600), styleMask: .borderless, backing: .buffered, defer: true)
        let view = PlexampSkinMainView(frame: NSRect(x: 0, y: 0, width: 700, height: 600))
        window.contentView = view
        let press = try XCTUnwrap(NSEvent.mouseEvent(with: .leftMouseDown, location: NSPoint(x: 300, y: 300), modifierFlags: .command, timestamp: 0,
                                                     windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        for shape in [PlexampSkinShape.solid, .gatefold, .diorama, .scatter] {
            view.shape = shape
            XCTAssertNotNil(view.toolTip)
            view.updateTrackingAreas()
            XCTAssertTrue(view.trackingAreas.contains { $0.owner !== view }, "the tooltip's own area is left")
            let drags = window.drags
            view.mouseDown(with: press)
            XCTAssertEqual(window.drags, drags + 1, "\(shape)")
            guard case .idle = view.gesture else { return XCTFail("\(shape) took the press") }
        }
        view.shape = .unboxed
        XCTAssertNil(view.toolTip)
    }

    /// A shape follows the hand while its skin's frame is still being drawn, and stays there when that is in.
    func testAShapeTurnsWhileItsSkinIsBeingDrawn() throws {
        let view = PlexampSkinMainView(frame: NSRect(x: 0, y: 0, width: 700, height: 600))
        let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = view
        view.shape = .gatefold
        view.skin = try skin("a")
        view.drawFrame(waiting: true)
        let motion = try XCTUnwrap(view.motion as? PlexampGatefold), before = try XCTUnwrap(view.shown).meshes
        XCTAssertFalse(before.isEmpty)
        let slow = DispatchSemaphore(value: 0)
        view.frames.async { slow.wait() }
        view.drawFrame()
        motion.bend(from: motion.fold, by: -40, player: view.playerSize)
        view.tick()
        let end = Date() + 5
        while view.shown?.meshes == before, Date() < end { RunLoop.main.run(until: Date() + 0.01) }
        let turned = try XCTUnwrap(view.shown).meshes, picture = view.shownSurface
        slow.signal()
        XCTAssertNotEqual(turned, before)
        view.settle()
        XCTAssertEqual(view.shown?.meshes, turned, "back to where the slow frame had it")
        XCTAssertTrue(view.shownSurface === picture)
        view.drawFrame(waiting: true)
        XCTAssertEqual(view.shown?.meshes, turned)
        XCTAssertFalse(view.shownSurface === picture, "with the skin as it is now")
    }

    /// A shape changed while its last frame is still being drawn keeps its own side, not the one of the shape it was.
    func testASideIsKeptForTheShapeItBelongsTo() throws {
        let keys = [PlexampSkinShape.solid, .gatefold].map { "plexampShapeTurned." + $0.rawValue }
        let saved = keys.map { UserDefaults.standard.object(forKey: $0) }
        defer { for (key, value) in zip(keys, saved) { UserDefaults.standard.set(value, forKey: key) } }
        UserDefaults.standard.set(false, forKey: keys[0])
        UserDefaults.standard.set(true, forKey: keys[1])
        let view = PlexampSkinMainView(frame: NSRect(x: 0, y: 0, width: 700, height: 600))
        let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = view
        view.shape = .solid
        view.skin = try skin("a")
        view.drawFrame(waiting: true)
        view.isShapeStill = false
        let slow = DispatchSemaphore(value: 0)
        view.frames.async { slow.wait() }
        view.drawFrame()
        slow.signal()
        view.shape = .gatefold
        XCTAssertTrue(UserDefaults.standard.bool(forKey: keys[1]), "the Gatefold keeps the side it was closed on")
    }

    /// Still again after a turn, the shape gets its window fitted however slow the skin is.
    func testAWindowIsFittedAfterATurnWithASlowSkin() throws {
        let view = PlexampSkinMainView(frame: NSRect(x: 0, y: 0, width: 1264, height: 944))
        let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = view
        view.shape = .gatefold
        view.skin = try skin("a")
        let waits = DispatchSemaphore(value: 1)
        func run(_ seconds: Double) {
            let end = Date() + seconds
            while Date() < end {
                if waits.wait(timeout: .now()) == .success { view.frames.async { usleep(20_000); waits.signal() } }
                view.tick()
                RunLoop.main.run(until: Date() + 0.012)
            }
        }
        run(3)
        XCTAssertNotNil(view.fittedMeshes, "at first: still \(view.isShapeStill) stale \(view.areEdgesStale)")
        // What is docked to it follows once, when it is there: not as it is let go of on its way.
        var edges = 0
        view.onEdges = { edges += 1 }
        XCTAssertTrue(view.turnShape())
        run(0.3)
        XCTAssertNil(view.fittedMeshes)
        XCTAssertEqual(edges, 0)
        run(3)
        XCTAssertNotNil(view.fittedMeshes, "still \(view.isShapeStill) stale \(view.areEdgesStale)")
        XCTAssertEqual(edges, 1)
    }

    /// Words that fit a sleeve's spine stay; longer ones wait, go by, and begin again, but not for who wants no motion.
    func testLongWordsGoByOnTheSpine() throws {
        let sleeve = CGSize(width: 900, height: 500), round = 60.0
        func pictures(_ title: String, isStill: Bool = false) throws -> [Data] {
            let spine = PlexampSpine()
            var content = PlexampSkinContent()
            content.fields = ["artist": "Someone", "title": title]
            return try [100, 101, 103, 104, 104 + round].map { time in
                let plane = try XCTUnwrap(spine.plane(for: sleeve, pixelRatio: 1, content, at: time, isStill: isStill))
                return try XCTUnwrap(plane.context.picture()?.dataProvider?.data as Data?)
            }
        }
        XCTAssertEqual(Set(try pictures("Short")).count, 1)
        let long = String(repeating: "A long title ", count: 9), moving = try pictures(long)
        XCTAssertEqual(moving[0], moving[1])
        XCTAssertEqual(Set(moving.dropFirst()).count, 4)
        XCTAssertEqual(Set(try pictures(long, isStill: true)).count, 1)
    }

    /// The windows docked to a shape slide the whole way, along with a player that is moved meanwhile, and are told of once.
    func testDockedWindowsGlideAllTheWay() {
        let window = NSWindow(contentRect: NSRect(x: 300, y: 300, width: 90, height: 60), styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let glide = PlexampDockGlide()
        var arrivals = 0
        glide.start([(window, -31, 17)]) { arrivals += 1 }
        for time in [0.1, 0.25, 0.4] { glide.advance(to: time) }
        XCTAssertLessThan(window.frame.minX, 300)
        XCTAssertGreaterThan(window.frame.minX, 269)
        window.setFrameOrigin(NSPoint(x: window.frame.minX + 50, y: window.frame.minY))
        XCTAssertEqual(arrivals, 0)
        glide.finish()
        glide.finish()
        XCTAssertEqual(window.frame.origin, NSPoint(x: 319, y: 317))
        XCTAssertEqual(arrivals, 1)
    }

    /// What a shaped player docks by is what is seen of it: its solid part, without its shadow or the clear room.
    func testTheEdgesItDocksByAreTheOnesSeen() throws {
        let surface = try XCTUnwrap(IOSurface(properties: [.width: 100, .height: 80, .bytesPerElement: 4, .pixelFormat: kCVPixelFormatType_32BGRA]))
        XCTAssertNil(PlexampSkinMainView.seen(in: surface))
        surface.lock(options: [], seed: nil)
        let bytes = surface.baseAddress.assumingMemoryBound(to: UInt8.self)
        for y in 5..<75 { for x in 5..<95 { bytes[y * surface.bytesPerRow + x * 4 + 3] = 115 } }
        for (x, y) in [(20, 30), (60, 12), (71, 50), (40, 66)] { bytes[y * surface.bytesPerRow + x * 4 + 3] = 255 }
        surface.unlock(options: [], seed: nil)
        XCTAssertEqual(PlexampSkinMainView.seen(in: surface), CGRect(x: 20, y: 12, width: 52, height: 55))
    }

    /// A fitted window's outline: a run for each part of a row, equal rows as one, a point wider each way, and it reaches its box's edges.
    func testAWindowsOutlineIsWhatThePictureShows() throws {
        let surface = try XCTUnwrap(IOSurface(properties: [.width: 100, .height: 80, .bytesPerElement: 4, .pixelFormat: kCVPixelFormatType_32BGRA]))
        XCTAssertTrue(PlexampSkinMainView.outline(in: surface, width: 50, height: 40).isEmpty)
        surface.lock(options: [], seed: nil)
        let bytes = surface.baseAddress.assumingMemoryBound(to: UInt8.self)
        for y in 20..<40 { for x in (20..<40).map({ $0 }) + (60..<80).map({ $0 }) { bytes[y * surface.bytesPerRow + x * 4 + 3] = 255 } }
        for x in 20..<80 { bytes[40 * surface.bytesPerRow + x * 4 + 3] = 1 }
        surface.unlock(options: [], seed: nil)
        XCTAssertEqual(PlexampSkinMainView.outline(in: surface, width: 50, height: 40),
                       [CGRect(x: 9, y: 10, width: 12, height: 10), CGRect(x: 29, y: 10, width: 12, height: 10), CGRect(x: 9, y: 20, width: 32, height: 1)])
    }

    /// The strip goes on what is seen, as near its bottom right as it is wholly on it, and in the part of the view that is on the screen.
    func testTheStripsPlaceIsOnTheSkin() throws {
        let surface = try XCTUnwrap(IOSurface(properties: [.width: 800, .height: 600, .bytesPerElement: 4, .pixelFormat: kCVPixelFormatType_32BGRA]))
        let view = CGSize(width: 400, height: 300), strip = CGSize(width: 80, height: 20), all = CGRect(origin: .zero, size: view)
        XCTAssertNil(PlexampSkinMainView.spot(for: strip, on: surface, view: view, in: all))
        surface.lock(options: [], seed: nil)
        let bytes = surface.baseAddress.assumingMemoryBound(to: UInt8.self)
        // A sheet from 40, 40 to 300, 240 with a slanted foot, and a scrap too small for it further out.
        for y in 80..<480 { for x in 80..<600 where y < 480 - (600 - x) / 10 { bytes[y * surface.bytesPerRow + x * 4 + 3] = 255 } }
        for y in 500..<520 { for x in 700..<720 { bytes[y * surface.bytesPerRow + x * 4 + 3] = 255 } }
        surface.unlock(options: [], seed: nil)
        let end = try XCTUnwrap(PlexampSkinMainView.spot(for: strip, on: surface, view: view, in: all))
        XCTAssertTrue(CGRect(x: 280, y: 215, width: 20, height: 25).contains(end), "\(end)")
        let low = try XCTUnwrap(PlexampSkinMainView.spot(for: strip, on: surface, view: view, in: CGRect(x: 0, y: 0, width: 400, height: 150)))
        XCTAssertTrue(CGRect(x: 280, y: 130, width: 20, height: 20).contains(low), "\(low)")
        // An area off the sheet and the scrap: their intersection is null, which must not be converted to whole points.
        XCTAssertNil(PlexampSkinMainView.spot(for: strip, on: surface, view: view, in: CGRect(x: 0, y: 0, width: 20, height: 20)))
    }

    /// The edges and corners of what is seen take hold, an inner edge doesn't, and a drag moves those sides alone.
    func testAShapeIsSizedByItsOwnEdges() throws {
        typealias Sides = PlexampSkinMainView.Sides
        let surface = try XCTUnwrap(IOSurface(properties: [.width: 400, .height: 300, .bytesPerElement: 4, .pixelFormat: kCVPixelFormatType_32BGRA]))
        surface.lock(options: [], seed: nil)
        let bytes = surface.baseAddress.assumingMemoryBound(to: UInt8.self)
        // From 40, 40 to 300, 240, with a hole in the middle.
        for y in 40..<240 { for x in 40..<300 where !(100..<200).contains(x) || !(100..<160).contains(y) { bytes[y * surface.bytesPerRow + x * 4 + 3] = 255 } }
        surface.unlock(options: [], seed: nil)
        func sides(_ x: CGFloat, _ y: CGFloat) -> Sides? { PlexampSkinMainView.sides(at: CGPoint(x: x, y: y), on: surface, view: CGSize(width: 400, height: 300)) }
        XCTAssertEqual(sides(297, 140), Sides(x: 1))
        XCTAssertEqual(sides(150, 43), Sides(y: -1))
        XCTAssertEqual(sides(290, 230), Sides(x: 1, y: 1))
        XCTAssertEqual(sides(45, 52), Sides(x: -1, y: -1))
        XCTAssertNil(sides(98, 130), "the hole's edge")
        XCTAssertNil(sides(320, 140), "beside it")
        XCTAssertNil(sides(250, 140), "well inside")

        // A shut sleeve in the right half of its player.
        let player = NSRect(x: 100, y: 100, width: 800, height: 400), inside = NSEdgeInsets(top: 20, left: 400, bottom: 40, right: 0)
        func seen(_ p: NSRect) -> NSRect {
            let x = p.width / player.width, y = p.height / player.height
            return NSRect(x: p.minX + 400 * x, y: p.minY + 40 * y, width: p.width - 400 * x, height: p.height - 60 * y)
        }
        let wide = seen(PlexampSkinMainView.resized(player, seenInside: inside, by: Sides(x: 1), CGSize(width: 40, height: 9), keepsProportions: false))
        XCTAssertEqual([wide.minX, wide.maxX, wide.minY, wide.maxY].map { $0.rounded() }, [500, 940, 140, 480])
        let whole = seen(PlexampSkinMainView.resized(player, seenInside: inside, by: Sides(x: -1, y: -1), CGSize(width: -40, height: 0), keepsProportions: true))
        for (found, wanted) in zip([whole.minX, whole.maxX, whole.minY, whole.width * 340], [460, 900, 140, whole.height * 400]) { XCTAssertEqual(found, wanted, accuracy: wanted / 100 + 1) }
        let small = PlexampSkinMainView.resized(player, seenInside: inside, by: Sides(x: 1, y: 1), CGSize(width: -900, height: 900), keepsProportions: true)
        XCTAssertEqual(small.size, CGSize(width: 480, height: 240))
    }

    /// In a fitted window the player's view keeps its size and reaches past it, and has the window to itself again after.
    func testThePlayersViewKeepsItsSizeInAFittedWindow() {
        let view = PlexampSkinMainView(frame: NSRect(x: 0, y: 0, width: 500, height: 400)), content = PlexampWindowContent(view)
        content.trim = NSEdgeInsets(top: 40, left: 30, bottom: 20, right: 10)
        content.setFrameSize(NSSize(width: 460, height: 340))
        XCTAssertEqual(view.frame, NSRect(x: -30, y: -40, width: 500, height: 400))
        content.trim = NSEdgeInsets()
        content.setFrameSize(NSSize(width: 500, height: 400))
        XCTAssertEqual(view.frame, NSRect(x: 0, y: 0, width: 500, height: 400))
    }

    /// Windows docked to any side of the player are found, through one another too, and none that only lie near.
    func testWhatIsDockedToEachSideIsFound() {
        func window(_ x: CGFloat, _ y: CGFloat) -> NSWindow {
            let w = NSWindow(contentRect: NSRect(x: x, y: y, width: 100, height: 50), styleMask: .borderless, backing: .buffered, defer: true)
            w.isReleasedWhenClosed = false
            w.orderFront(nil)
            return w
        }
        let player = NSRect(x: 400, y: 300, width: 200, height: 200)
        let left = window(300, 350), further = window(200, 360), above = window(450, 500), apart = window(290, 440), right = window(600, 350)
        let all = [left, further, above, apart, right]
        defer { all.forEach { $0.close() } }
        XCTAssertEqual(WindowManager.windowsDocked(leftOf: player, among: all, threshold: 3), [left, further])
        XCTAssertEqual(WindowManager.windowsDocked(above: player, among: all, threshold: 3), [above])
        XCTAssertEqual(WindowManager.windowsDocked(rightOf: player, among: all, threshold: 3), [right])
    }

    /// Minimize, Shape and the resize corner are one strip at a shaped player's bottom right. `PLEXAMP_STRIP_OUT` writes it.
    func testItsButtonsSitBesideTheResizeCorner() throws {
        let view = PlexampSkinMainView(frame: NSRect(x: 0, y: 0, width: 480, height: 380))
        let controls = PlexampShapeControls()
        controls.add(to: view)
        controls.isShaped = true
        controls.place(endingAt: NSPoint(x: 456, y: 356))
        controls.pointerIsOver(true)
        let corner = try XCTUnwrap(view.subviews.first { $0.accessibilityRole() == .growArea })
        let bar = try XCTUnwrap(view.subviews.compactMap { $0 as? NSStackView }.first)
        XCTAssertEqual(corner.frame, NSRect(x: 434, y: 334, width: 22, height: 22))
        XCTAssertEqual(bar.frame.maxX, corner.frame.minX)
        XCTAssertEqual([bar.frame.minY, bar.frame.height], [corner.frame.minY, corner.frame.height])
        XCTAssertFalse(bar.isHidden || corner.isHidden)
        guard let out = ProcessInfo.processInfo.environment["PLEXAMP_STRIP_OUT"] else { return }
        let part = NSRect(x: 300, y: 300, width: 180, height: 80), rep = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: part))
        view.layoutSubtreeIfNeeded()
        view.cacheDisplay(in: part, to: rep)
        try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out))
    }

    private func skin(_ name: String, root: [String: Any] = ["type": "box", "style": ["flex": 1]], below: [String: Any]? = nil) throws -> PlexampSkin {
        var json: [String: Any] = ["format": 0, "name": name, "landscape": "root", "root": root]
        json["below"] = below
        return try PlexampSkin(package: PlexampSkinPackage(url: URL(fileURLWithPath: "/\(name).json"), name: name, json: json, root: nil))
    }
}
