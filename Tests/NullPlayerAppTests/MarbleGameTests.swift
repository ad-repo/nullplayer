import SceneKit
import XCTest
@testable import NullPlayer

/// The games' rules, and the games in the marbles' own world, stepped offscreen.
/// `MARBLE_RENDER_DIR=<folder> swift test --filter MarbleGameTests` writes a picture of each.
final class MarbleGameTests: XCTestCase {
    private let size = CGSize(width: 1400, height: 800)

    private func marble(_ x: CGFloat, _ y: CGFloat, held: Bool = false) -> GameMarble {
        GameMarble(centre: CGPoint(x: x, y: y), radius: 40, isHeld: held)
    }

    // MARK: - Rules

    func testTheHotkeyGoesRound() {
        XCTAssertEqual(MarbleGameKind.after(nil), .hoops)
        XCTAssertEqual(MarbleGameKind.after(.hoops), .bubbles)
        XCTAssertNil(MarbleGameKind.after(.bubbles))
    }

    func testOnlyDownThroughTheHoopCounts() {
        let hoop = CGPoint(x: 700, y: 400)
        func crosses(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat) -> Bool {
            GameGeometry.crossesHoop(from: CGPoint(x: x0, y: y0), to: CGPoint(x: x1, y: y1), hoop: hoop, halfWidth: 80)
        }
        XCTAssertTrue(crosses(700, 402, 700, 398))
        XCTAssertTrue(crosses(560, 437, 840, 362), "a fast one, outside at both ends")
        XCTAssertFalse(crosses(700, 398, 700, 402), "up")
        XCTAssertFalse(crosses(800, 402, 800, 398), "beside it")
    }

    func testABubbleIsHitOnTheWayAndFromOutside() {
        let centre = CGPoint(x: 500, y: 500)
        XCTAssertTrue(GameGeometry.hitsBubble(from: CGPoint(x: 300, y: 500), to: CGPoint(x: 700, y: 500), centre: centre, reach: 50))
        XCTAssertFalse(GameGeometry.hitsBubble(from: CGPoint(x: 300, y: 560), to: CGPoint(x: 700, y: 560), centre: centre, reach: 50))
        XCTAssertFalse(GameGeometry.hitsBubble(from: CGPoint(x: 510, y: 500), to: CGPoint(x: 700, y: 500), centre: centre, reach: 50))
        let still = CGPoint(x: 460, y: 500)
        XCTAssertFalse(GameGeometry.hitsBubble(from: still, to: still, centre: centre, reach: 50), "a bubble drifted onto a marble at rest")
    }

    // MARK: - Hoops

    /// A game with its hoop up, and one marble that has just been let go at `start`.
    private func hoops(tossedFrom start: (CGPoint) -> CGPoint) throws -> (HoopsGame, CGPoint) {
        let game = HoopsGame(size: size, radius: 40)
        _ = game.step([marble(20, 20, held: true)], elapsed: 1.0 / 60)
        let hoop = try XCTUnwrap(game.hoop)
        game.toss(0, from: start(hoop))
        return (game, hoop)
    }

    /// Has the marble there and still: carried there in one frame, it would seem to have come from far too fast.
    private func put(_ game: HoopsGame, _ marble: GameMarble) {
        for _ in 0..<2 { _ = game.step([marble], elapsed: 1.0 / 60) }
    }

    private func fall(_ game: HoopsGame, through hoop: CGPoint, held: Bool = false) -> String? {
        put(game, marble(hoop.x, hoop.y + 30, held: held))
        return game.step([marble(hoop.x, hoop.y - 30, held: held)], elapsed: 1.0 / 60).award
    }

    func testABasketScoresOnceAndMovesTheHoop() throws {
        let (game, hoop) = try hoops { CGPoint(x: $0.x, y: $0.y - 300) }
        XCTAssertEqual(fall(game, through: hoop), "+100 SWISH!")
        XCTAssertEqual(game.hoop, hoop, "it waits for the marble to be through")
        var isBusy = true
        for _ in 0..<60 { isBusy = game.step([marble(hoop.x, 40)], elapsed: 1.0 / 60).isBusy }
        XCTAssertFalse(isBusy)
        let new = try XCTUnwrap(game.hoop)
        XCTAssertNotEqual(new, hoop)
        XCTAssertNil(fall(game, through: new), "not tossed again")
        XCTAssertEqual(game.score, 100)
    }

    func testPuttingAMarbleInScoresNothing() throws {
        let (near, hoop) = try hoops { CGPoint(x: $0.x, y: $0.y + 100) }
        XCTAssertNil(fall(near, through: hoop))
        let (held, other) = try hoops { CGPoint(x: $0.x, y: $0.y - 300) }
        XCTAssertNil(fall(held, through: other, held: true))
    }

    func testABankShotScoresTwo() throws {
        let (game, hoop) = try hoops { CGPoint(x: $0.x, y: $0.y - 300) }
        put(game, marble(100, 700))
        for x in [60, 80] as [CGFloat] { _ = game.step([marble(x, 700)], elapsed: 1.0 / 60) }
        XCTAssertEqual(fall(game, through: hoop), "+200 BANK SHOT!")
    }

    /// The turn came in the frame before: the marble is 10.6 from the wall now, and the next frame has it going out at 18.4.
    func testAWallBankCountsAfterTheTurn() {
        XCTAssertTrue(GameGeometry.bounces(before: CGVector(dx: -3.398, dy: 0), after: CGVector(dx: 18.414, dy: 0),
                                           at: CGPoint(x: 50.602, y: 400), radius: 40, in: size))
    }

    func testATurnInMidAirIsNoBankShot() throws {
        let (game, hoop) = try hoops { CGPoint(x: $0.x, y: $0.y - 300) }
        put(game, marble(700, 600))
        for x in [660, 690] as [CGFloat] { _ = game.step([marble(x, 600)], elapsed: 1.0 / 60) }
        XCTAssertEqual(fall(game, through: hoop), "+100 SWISH!")
    }

    /// A resize moves the marbles, which the way from where they were is not: nothing is scored by it, and the toss goes on.
    func testAResizeScoresNothingAndKeepsTheToss() throws {
        let (game, hoop) = try hoops { CGPoint(x: $0.x, y: $0.y - 300) }
        put(game, marble(hoop.x, hoop.y + 10))
        game.resize(radius: 20)
        XCTAssertNil(game.step([marble(hoop.x, hoop.y - 50)], elapsed: 1.0 / 60).award)
        XCTAssertEqual(fall(game, through: hoop), "+100 SWISH!")
    }

    func testTheHoopTakesTheMarblesSize() throws {
        let (game, hoop) = try hoops { CGPoint(x: $0.x, y: $0.y - 300) }
        _ = fall(game, through: hoop)
        for radius in [18, 28, 78] as [CGFloat] {
            game.resize(radius: radius)
            XCTAssertEqual(game.halfWidth, radius * 3.5)
            XCTAssertEqual(game.score, 100)
        }
    }

    /// Nothing an effect puts up outlives it.
    func testEffectsClearUp() {
        for isCalm in [false, true] {
            let effects = GameEffects(size: size, isCalm: isCalm), scene = SCNScene(), renderer = SCNRenderer(device: nil, options: nil)
            scene.rootNode.addChildNode(effects.node)
            renderer.scene = scene
            effects.shock(at: CGPoint(x: 700, y: 400), radius: 100, colour: .white)
            effects.rush(at: CGPoint(x: 700, y: 400), halfWidth: 100, colour: .white)
            effects.sparks(at: CGPoint(x: 700, y: 400), count: 20, speed: 500, dot: 9, colours: [.white])
            effects.shout("SWISH!", at: CGPoint(x: 0, y: 5000), height: 56, colour: .white)
            XCTAssertEqual(effects.node.childNodes.count, isCalm ? 1 : 31)
            step(renderer, seconds: GameEffects.length + 0.2)
            XCTAssertEqual(effects.node.childNodes.count, 0)
        }
    }

    /// The digits run on only while the scoreboard is up: stopping it ends their timer, and Reduce Motion never starts one.
    func testTheScoreboardStopsCountingWhenItLeaves() {
        let board = MarbleScoreboard()
        board.begin(width: size.width, scale: 2, record: 0, hint: "Toss", isCalm: false)
        board.show(500)
        XCTAssertTrue(board.isCounting)
        board.stop()
        XCTAssertFalse(board.isCounting)

        let calm = MarbleScoreboard()
        calm.begin(width: size.width, scale: 2, record: 0, hint: "Toss", isCalm: true)
        calm.show(500)
        XCTAssertFalse(calm.isCounting)
    }

    func testScoresHaveSixDigits() {
        XCTAssertEqual(MarbleScoreboard.digits(300), "000300")
        XCTAssertEqual(MarbleScoreboard.digits(1_234_500), "1234500")
    }

    // MARK: - Bubble Pop

    /// Goes through the first `count` bubbles that are up, in one toss: from outside each to its middle.
    private func pop(_ count: Int, in game: BubblesGame, held: Bool = false) {
        for bubble in game.bubbles.filter({ $0.wait == nil }).prefix(count) {
            // Teleported, by a new toss that is not counted as one: only the last leg may touch a bubble.
            _ = game.step([marble(bubble.centre.x, bubble.centre.y - 5000, held: held)], elapsed: 0)
            _ = game.step([marble(bubble.centre.x, bubble.centre.y, held: held)], elapsed: 0)
        }
    }

    func testMoreBubblesInOneTossAreWorthMore() {
        let game = BubblesGame(size: size, radius: 40)
        _ = game.step([marble(700, 40)], elapsed: 1.0 / 60)
        XCTAssertEqual(game.bubbles.filter { $0.wait == nil }.count, 6)
        pop(1, in: game)
        XCTAssertEqual(game.score, 0, "nothing was tossed")
        game.toss(0, from: CGPoint(x: 700, y: 40))
        pop(1, in: game, held: true)
        XCTAssertEqual(game.score, 0, "it was held")
        game.toss(0, from: CGPoint(x: 700, y: -5000))
        // However many the way there went through, they counted up one at a time.
        pop(6, in: game)
        let popped = game.bubbles.filter { $0.wait != nil }.count
        XCTAssertEqual(popped, 6)
        XCTAssertEqual(game.score, 2100)
        var isBusy = true
        for _ in 0..<100 { isBusy = game.step([marble(700, 40)], elapsed: 1.0 / 60).isBusy }
        XCTAssertFalse(isBusy, "all are back")
    }

    func testEachTossCountsFromOne() {
        // The layout is random, and can leave no clear way in to any bubble: then that layout is set aside for another.
        for _ in 0..<50 {
            let game = BubblesGame(size: size, radius: 40)
            _ = game.step([marble(700, 40)], elapsed: 1.0 / 60)
            guard let first = clearWay(game) else { continue }
            game.toss(0, from: first.start)
            _ = game.step([marble(first.end.x, first.end.y)], elapsed: 0)
            XCTAssertEqual(game.score, 100)
            guard let second = clearWay(game) else { continue }
            game.toss(0, from: second.start)
            _ = game.step([marble(second.end.x, second.end.y)], elapsed: 0)
            XCTAssertEqual(game.score, 200)
            return
        }
        XCTFail("no layout in 50 had a clear way in")
    }

    /// A way in from one side of a bubble that is up, that no other bubble that is up lies on; nil when there is none.
    private func clearWay(_ game: BubblesGame) -> (start: CGPoint, end: CGPoint)? {
        let sides = [CGVector(dx: 0, dy: -1), CGVector(dx: 0, dy: 1), CGVector(dx: -1, dy: 0), CGVector(dx: 1, dy: 0)]
        for index in game.bubbles.indices where game.bubbles[index].wait == nil {
            let bubble = game.bubbles[index], r = game.radius(of: bubble)
            for side in sides {
                // From just outside it, so that only the last leg reaches it.
                let start = CGPoint(x: bubble.centre.x + side.dx * (r + 41), y: bubble.centre.y + side.dy * (r + 41))
                let end = CGPoint(x: bubble.centre.x + side.dx * (r + 38), y: bubble.centre.y + side.dy * (r + 38))
                let clear = game.bubbles.indices.allSatisfy { other in
                    other == index || game.bubbles[other].wait != nil
                        || !GameGeometry.hitsBubble(from: start, to: end, centre: game.bubbles[other].centre, reach: game.radius(of: game.bubbles[other]) + 40)
                }
                if clear { return (start, end) }
            }
        }
        return nil
    }

    func testBubblesStayOnTheScreen() {
        let game = BubblesGame(size: size, radius: 78)
        for _ in 0..<6000 { _ = game.step([], elapsed: 1.0 / 30) }
        for bubble in game.bubbles {
            XCTAssertTrue(CGRect(origin: .zero, size: size).insetBy(dx: -2, dy: -2)
                .contains(CGRect(x: bubble.centre.x, y: bubble.centre.y, width: 0, height: 0).insetBy(dx: -game.radius(of: bubble), dy: -game.radius(of: bubble))))
        }
    }

    /// Reduce Motion: a popped bubble is gone at once, and comes back at full size without animating.
    func testBubblesDoNotAnimateWithReduceMotion() {
        let game = BubblesGame(size: size, radius: 40, isCalm: true)
        _ = game.step([marble(700, 40)], elapsed: 1.0 / 60)
        game.toss(0, from: CGPoint(x: 700, y: -5000))
        pop(1, in: game)
        let index = game.bubbles.firstIndex { $0.wait != nil }!
        XCTAssertTrue(game.bubbles[index].node.isHidden)
        XCTAssertFalse(game.bubbles[index].node.hasActions)
        for _ in 0..<120 { _ = game.step([marble(700, 40)], elapsed: 1.0 / 60) }
        let shown = game.bubbles[index].node
        XCTAssertNil(game.bubbles[index].wait)
        XCTAssertFalse(shown.isHidden)
        XCTAssertEqual(shown.scale.x, 1)
        XCTAssertFalse(shown.hasActions)
    }

    /// A resize that makes a bubble bigger puts a bubble that is up back on the screen, where drift would not while the marbles rest.
    func testABubbleResizedBigStaysOnTheScreen() {
        let game = BubblesGame(size: size, radius: 20)
        _ = game.step([], elapsed: 1.0 / 60)
        game.resize(radius: 150)
        for bubble in game.bubbles where bubble.wait == nil {
            let r = game.radius(of: bubble)
            XCTAssertGreaterThanOrEqual(bubble.centre.x - r, 0)
            XCTAssertLessThanOrEqual(bubble.centre.x + r, size.width)
            XCTAssertGreaterThanOrEqual(bubble.centre.y - r, 0)
            XCTAssertLessThanOrEqual(bubble.centre.y + r, size.height)
        }
    }

    /// A bubble that drifts onto a marble, which is outside it where it was and inside it where it is, still pops.
    func testABubbleDriftingTowardsAMovingMarbleStillPops() {
        let game = BubblesGame(size: size, radius: 40)
        _ = game.step([], elapsed: 1.0 / 60)
        let bubble = game.bubbles[0], r = game.radius(of: bubble)
        let speed = hypot(bubble.velocity.dx, bubble.velocity.dy), dt: CGFloat = 1.0 / 60
        let way = CGVector(dx: bubble.velocity.dx / speed, dy: bubble.velocity.dy / speed)
        // Just outside the bubble where it is, and inside it once it has drifted this frame.
        let ahead = r + 40 + speed * dt / 2
        let start = CGPoint(x: bubble.centre.x + way.dx * ahead, y: bubble.centre.y + way.dy * ahead)
        let end = CGPoint(x: bubble.centre.x + bubble.velocity.dx * dt, y: bubble.centre.y + bubble.velocity.dy * dt)
        game.toss(0, from: start)
        _ = game.step([marble(end.x, end.y)], elapsed: dt)
        XCTAssertNotNil(game.bubbles[0].wait, "the bubble it drifted onto was not popped")
    }

    /// A marble that was tossed and has come to rest scores nothing when a bubble drifts onto it.
    func testABubbleDriftingOntoAMarbleAtRestScoresNothing() {
        let game = BubblesGame(size: size, radius: 40)
        _ = game.step([], elapsed: 1.0 / 60)
        let bubble = game.bubbles[0], reach = game.radius(of: bubble) + 40
        let speed = hypot(bubble.velocity.dx, bubble.velocity.dy), dt: CGFloat = 1.0 / 60
        let ahead = reach + speed * dt / 2
        let place = CGPoint(x: bubble.centre.x + bubble.velocity.dx / speed * ahead, y: bubble.centre.y + bubble.velocity.dy / speed * ahead)
        game.toss(0, from: place)
        _ = game.step([marble(place.x, place.y)], elapsed: dt)
        let after = game.bubbles[0].centre
        XCTAssertLessThan(hypot(after.x - place.x, after.y - place.y), reach, "the bubble did not reach the marble")
        XCTAssertEqual(game.score, 0)
    }

    /// A bubble that grows in the frame a marble goes across its place was not there for that way: it is hit from the next frame.
    func testABubbleGrownAcrossTheWayIsNotPopped() {
        // A screen this small leaves each bubble one place to grow into, so the test knows where it is.
        let game = BubblesGame(size: CGSize(width: 40, height: 40), radius: 20)
        game.toss(0, from: CGPoint(x: -100, y: 27))
        _ = game.step([marble(100, 27)], elapsed: 1.0 / 60)
        XCTAssertEqual(game.score, 0, "it grew across the way")
        _ = game.step([marble(-100, 27)], elapsed: 1.0 / 60)
        XCTAssertGreaterThan(game.score, 0, "the next frame it is hit")
    }

    // MARK: - In the world

    private var clock: TimeInterval = 100

    private func world(_ count: Int = 3) -> (MarbleWorld, SCNRenderer) {
        let context = CGContext(data: nil, width: 300, height: 200, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(NSColor.systemTeal.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: 300, height: 200))
        let picture = context.makeImage()!
        let world = MarbleWorld(size: size, windows: (0..<count).map {
            MarbleWindow(title: "Window \($0)", frame: CGRect(x: 200 + $0 * 350, y: 60, width: 300, height: 200), picture: picture)
        }, style: .glass)
        let renderer = SCNRenderer(device: nil, options: nil)
        renderer.scene = world.scene
        renderer.pointOfView = world.camera
        renderer.delegate = world
        world.drop(shrinking: false)
        return (world, renderer)
    }

    private func step(_ renderer: SCNRenderer, seconds: Double, each: () -> Void = {}) {
        SCNTransaction.flush()
        for _ in 0..<Int(seconds * 60) {
            clock += 1.0 / 60
            renderer.update(atTime: clock)
            each()
        }
    }

    func testAGameRestsAndLeavesNothingBehind() {
        for kind in MarbleGameKind.allCases {
            let (world, renderer) = world()
            step(renderer, seconds: 1)
            let before = world.scene.rootNode.childNodes.count
            world.setGame(kind)
            var rested = false
            world.onRest = { _ in rested = true }
            step(renderer, seconds: 15)
            XCTAssertTrue(rested, "\(kind) keeps the drawing going")
            XCTAssertEqual(world.scene.rootNode.childNodes.count, before + 1)
            world.setGame(nil)
            step(renderer, seconds: 0.1)
            XCTAssertEqual(world.scene.rootNode.childNodes.count, before)
        }
    }

    /// Started while the marbles lie still, a game has the time to appear before the drawing pauses.
    func testAGameAppearsWholeBeforeTheRest() {
        for wait in [0.1, 0.3, 0.45, 0.5] {
            let (world, renderer) = world(1)
            var rests = 0
            world.onRest = { _ in rests += 1 }
            step(renderer, seconds: 12)
            XCTAssertGreaterThan(rests, 0)
            step(renderer, seconds: wait)
            world.setGame(.hoops)
            let seen = rests, start = clock
            var restedAt: TimeInterval?
            step(renderer, seconds: 2) { if rests > seen { restedAt = restedAt ?? self.clock - start } }
            XCTAssertGreaterThan(restedAt ?? 0, 0.45, "after \(wait)")
        }
    }

    /// Real tosses by the hand, straight up into the bubbles, until one is hit.
    func testATossInTheWorldScores() {
        let (world, renderer) = world(1)
        step(renderer, seconds: 6)
        world.setGame(.bubbles, session: 3)
        var score = 0, sessions = Set<Int>()
        world.onScore = { _, new, _, session in
            score = new
            sessions.insert(session)
        }
        for _ in 0..<12 where score == 0 {
            step(renderer, seconds: 0.5)
            let frame = world.frame(of: 0), start = CGPoint(x: frame.midX, y: frame.midY)
            world.grab(0, at: start)
            var target = start
            step(renderer, seconds: 0.2) {
                target.x += start.x < 700 ? 15 : -15
                target.y += 35
                world.drag(to: target)
            }
            XCTAssertEqual(score, 0, "a held marble scored")
            world.release()
            step(renderer, seconds: 3)
        }
        XCTAssertGreaterThan(score, 0)
        XCTAssertEqual(sessions, [3], "a score names the game it was set in")
    }

    /// The rim's ends are solid, and a marble as large as they come falls between them.
    func testMarblesFallThroughTheHoop() throws {
        for marbleSize in MarbleSize.allCases {
            let r = MarbleGeometry.radiusRange.upperBound * marbleSize.scale
            let game = HoopsGame(size: size, radius: r)
            _ = game.step([], elapsed: 0)
            let hoop = try XCTUnwrap(game.hoop)
            for (offset, passes) in [(0, true), (game.halfWidth, false)] as [(CGFloat, Bool)] {
                let scene = SCNScene()
                scene.physicsWorld.gravity = SCNVector3(0, -60, 0)
                scene.physicsWorld.timeStep = 1.0 / 240
                scene.rootNode.addChildNode(game.node)
                let ball = SCNNode()
                ball.position = SCNVector3((hoop.x + offset) / 100, (hoop.y + r * 3) / 100, 0)
                ball.physicsBody = SCNPhysicsBody(type: .dynamic, shape: SCNPhysicsShape(geometry: SCNSphere(radius: r / 100)))
                ball.physicsBody?.velocityFactor = SCNVector3(1, 1, 0)
                scene.rootNode.addChildNode(ball)
                let renderer = SCNRenderer(device: nil, options: nil)
                renderer.scene = scene
                var farthest: CGFloat = 0
                step(renderer, seconds: 0.4) { farthest = max(farthest, abs(ball.presentation.position.x * 100 - hoop.x - offset)) }
                XCTAssertEqual(farthest < 1, passes, "\(marbleSize), \(offset) from the middle: moved \(farthest) aside")
            }
        }
    }

    func testRendersEveryGame() throws {
        guard let folder = ProcessInfo.processInfo.environment["MARBLE_RENDER_DIR"] else { throw XCTSkip("MARBLE_RENDER_DIR is not set") }
        let hoops = HoopsGame(size: size, radius: 42), bubbles = BubblesGame(size: size, radius: 42)
        for (name, game) in [("hoops", hoops), ("bubbles", bubbles)] as [(String, MarbleGame)] {
            let (world, renderer) = world()
            world.scene.background.contents = NSColor(white: 0.25, alpha: 1)
            world.scene.rootNode.addChildNode(game.node)
            _ = game.step([marble(20, 20)], elapsed: 1.0 / 60)
            step(renderer, seconds: 1)
            game.toss(0, from: CGPoint(x: 20, y: 20))
            if let hoop = hoops.hoop, name == "hoops" { XCTAssertNotNil(fall(hoops, through: hoop)) } else { pop(3, in: bubbles) }
            SCNTransaction.flush()
            for frame in 0..<6 {
                step(renderer, seconds: 0.1)
                let image = renderer.snapshot(atTime: clock, with: CGSize(width: 1400, height: 800), antialiasingMode: .multisampling4X)
                let file = URL(fileURLWithPath: folder).appendingPathComponent("game-\(name)-\(frame).png")
                try NSBitmapImageRep(data: XCTUnwrap(image.tiffRepresentation))?.representation(using: .png, properties: [:])?.write(to: file)
            }
        }
    }
}
