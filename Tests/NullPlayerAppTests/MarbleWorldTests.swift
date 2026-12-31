import SceneKit
import XCTest
@testable import NullPlayer

/// The marbles' physics, stepped offscreen, and a picture of every style on request:
/// `MARBLE_RENDER_DIR=<folder> swift test --filter MarbleWorldTests`.
final class MarbleWorldTests: XCTestCase {
    private let size = CGSize(width: 1400, height: 800)

    private func picture(_ hue: CGFloat) -> CGImage {
        let context = CGContext(data: nil, width: 550, height: 232, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        for column in 0..<11 {
            for row in 0..<4 {
                context.setFillColor(NSColor(hue: hue + CGFloat(column) * 0.02, saturation: 0.8, brightness: (column + row) % 2 == 0 ? 0.95 : 0.35, alpha: 1).cgColor)
                context.fill(CGRect(x: column * 50, y: row * 58, width: 50, height: 58))
            }
        }
        return context.makeImage()!
    }

    private func world(_ count: Int, style: MarbleStyle = .glass) -> (MarbleWorld, SCNRenderer) {
        let windows = (0..<count).map {
            MarbleWindow(title: "Window \($0)", frame: CGRect(x: 60 + $0 * 170, y: 250, width: 300 + $0 * 60, height: 200 + $0 * 40),
                         picture: picture(CGFloat($0) * 0.13))
        }
        let world = MarbleWorld(size: size, windows: windows, style: style)
        let renderer = SCNRenderer(device: nil, options: nil)
        renderer.scene = world.scene
        renderer.pointOfView = world.camera
        renderer.delegate = world
        world.drop(shrinking: false)
        return (world, renderer)
    }

    private var clock: TimeInterval = 100

    private func step(_ renderer: SCNRenderer, seconds: Double, each: () -> Void = {}) {
        // No run loop turns here to commit what a test has just changed in the scene.
        SCNTransaction.flush()
        for _ in 0..<Int(seconds * 60) {
            clock += 1.0 / 60
            renderer.update(atTime: clock)
            each()
        }
    }

    func testMarblesFallAndComeToRest() {
        let (world, renderer) = world(6)
        var restedAt: TimeInterval?
        let start = clock
        world.onRest = { _ in restedAt = restedAt ?? self.clock - start }
        step(renderer, seconds: 12)
        XCTAssertNotNil(restedAt, "rendering never pauses")
        for index in 0..<6 {
            XCTAssertLessThan(world.frame(of: index).minY, 30, "marble \(index) is not at the bottom: \(world.frame(of: index))")
        }
    }

    /// Glass on a hard floor: it comes back up to about a third of its drop, then less each time.
    func testAFallingMarbleBounces() {
        let (world, renderer) = world(1)
        var heights: [CGFloat] = []
        step(renderer, seconds: 4) { heights.append(world.frame(of: 0).minY - 2) }
        let landing = heights.firstIndex { $0 < 25 }!
        let drop = heights[..<landing].max()!, rebound = heights[(landing + 3)...].max()!
        XCTAssertGreaterThan(rebound, drop * 0.15)
        XCTAssertLessThan(rebound, drop * 0.5)
        XCTAssertLessThan(heights.last!, 2)
    }

    /// The faster it lands the higher it comes back: a small marble from the top of a tall screen once stopped dead.
    func testAMarbleBouncesFromHighUp() throws {
        // Under `landedBelow` points up, a marble turning back has met the floor, which is `floorOffset` above the screen's bottom.
        let landedBelow: CGFloat = 100, floorOffset: CGFloat = 2
        // The rebound must be over a fifth of the drop: it was 10 points off a drop of 900 before the fix.
        let minimumRebound: CGFloat = 0.2
        for height in [950, 1150, 1350, 1550] {
            let window = MarbleWindow(title: "High", frame: CGRect(x: 550, y: height - 100, width: 300, height: 200), picture: picture(0))
            let world = MarbleWorld(size: CGSize(width: 1400, height: 1800), windows: [window], style: .glass, marbleSize: .small)
            let renderer = SCNRenderer(device: nil, options: nil)
            renderer.scene = world.scene
            renderer.delegate = world
            world.drop(shrinking: false)
            var heights: [CGFloat] = []
            step(renderer, seconds: 3) { heights.append(world.frame(of: 0).minY - floorOffset) }
            // The first frame down on the floor, where it starts to turn back up.
            let landing = try XCTUnwrap(heights.indices.dropFirst().dropLast().first {
                heights[$0] < landedBelow && heights[$0 + 1] >= heights[$0]
            }, "from \(height) it never landed")
            let drop = try XCTUnwrap(heights[..<landing].max())
            let rebound = try XCTUnwrap(heights[landing...].max())
            XCTAssertGreaterThan(rebound, drop * minimumRebound, "from \(height)")
        }
    }

    func testMarblesOnScreenTakeANewSize() {
        let (world, renderer) = world(6)
        step(renderer, seconds: 3)
        for size in [MarbleSize.large, .small, .extraSmall] {
            world.setMarbleSize(size)
            step(renderer, seconds: 8)
            for index in 0..<6 {
                let frame = world.frame(of: index)
                let radius = MarbleGeometry.radius(forWindow: CGSize(width: 300 + index * 60, height: 200 + index * 40), size)
                XCTAssertEqual(frame.width, radius * 2, accuracy: 0.01)
                XCTAssertTrue(CGRect(origin: .zero, size: self.size).insetBy(dx: -3, dy: -3).contains(frame), "\(size) \(frame)")
                for other in 0..<index {
                    let next = world.frame(of: other)
                    XCTAssertGreaterThan(hypot(frame.midX - next.midX, frame.midY - next.midY), (frame.width + next.width) / 2 - 3, "overlap")
                }
            }
        }
    }

    /// Balloons rise, gather under the menu bar string down, and let the drawing pause; one thrown down comes back up.
    func testBalloonsRiseAndComeToRest() {
        let (world, renderer) = world(4, style: .latex)
        var rests = 0
        world.onRest = { _ in rests += 1 }
        step(renderer, seconds: 20)
        XCTAssertGreaterThan(rests, 0, "rendering never pauses")
        func assertUp(_ when: String) {
            for index in 0..<4 {
                XCTAssertGreaterThan(world.frame(of: index).maxY, size.height - 30, "balloon \(index) is not at the top \(when)")
            }
        }
        assertUp("after the release")
        world.setMarbleSize(.small)
        step(renderer, seconds: 10)
        assertUp("after a new size")
        let from = CGPoint(x: world.frame(of: 0).midX, y: world.frame(of: 0).midY)
        world.grab(0, at: from)
        world.drag(to: CGPoint(x: from.x, y: 100))
        step(renderer, seconds: 1)
        XCTAssertLessThan(world.frame(of: 0).midY, 150, "the hand does not hold it")
        world.release()
        step(renderer, seconds: 15)
        assertUp("after being let go")
    }

    func testAWindCarriesBalloonsAndTheyRiseAgain() {
        let (world, renderer) = world(2, style: .latex)
        step(renderer, seconds: 10)
        let before = world.frame(of: 0).midX
        // 3 units, 300 points, a second.
        world.setWind([3, 0, 0])
        step(renderer, seconds: 2)
        let blown = world.frame(of: 0).midX - before
        XCTAssertGreaterThan(blown, 200)
        XCTAssertLessThan(blown, 600, "faster than the wind")
        world.setWind([0, -12, 0])
        step(renderer, seconds: 1)
        XCTAssertLessThan(world.frame(of: 0).midY, size.height * 0.6)
        world.setWind(.zero)
        var rests = 0
        world.onRest = { _ in rests += 1 }
        step(renderer, seconds: 15)
        XCTAssertGreaterThan(world.frame(of: 0).maxY, size.height - 30)
        XCTAssertGreaterThan(rests, 0, "rendering never pauses")
    }

    /// SceneKit draws a ball whose shader does not compile in plain magenta, and logs nothing.
    func testEveryStylesShaderCompiles() throws {
        for style in MarbleStyle.allCases {
            let (world, renderer) = world(1, style: style)
            step(renderer, seconds: 0.5)
            let image = renderer.snapshot(atTime: clock, with: size, antialiasingMode: .none)
            let pixels = try XCTUnwrap(image.tiffRepresentation.flatMap(NSBitmapImageRep.init))
            let frame = world.frame(of: 0), scale = CGFloat(pixels.pixelsWide) / size.width
            let colour = try XCTUnwrap(pixels.colorAt(x: Int(frame.midX * scale), y: Int((size.height - frame.midY + frame.height * 0.35) * scale))?.usingColorSpace(.sRGB))
            XCTAssertFalse(colour.redComponent > 0.9 && colour.blueComponent > 0.9 && colour.greenComponent < 0.2, "\(style)")
        }
    }

    /// The helium setting: more of it, faster up, and still at rest there.
    func testMoreHeliumLiftsFaster() {
        var arrivals: [TimeInterval] = []
        for lift in BalloonLift.allCases {
            let (world, renderer) = world(1, style: .latex)
            world.setLift(lift.scale)
            var rests = 0
            world.onRest = { _ in rests += 1 }
            step(renderer, seconds: 15)
            XCTAssertGreaterThan(rests, 0, "\(lift) never rests")
            // Let go of still and low down: the release at the start gives each a random push.
            let top = world.frame(of: 0)
            world.grab(0, at: CGPoint(x: top.midX, y: top.midY))
            world.drag(to: CGPoint(x: 700, y: 100))
            step(renderer, seconds: 2)
            world.release()
            let start = clock
            var arrival: TimeInterval?
            step(renderer, seconds: 15) { if world.frame(of: 0).maxY > self.size.height - 10 { arrival = arrival ?? self.clock - start } }
            arrivals.append(arrival ?? .infinity)
        }
        XCTAssertLessThan(arrivals[0], 12)
        XCTAssertGreaterThan(arrivals[0], arrivals[1] * 1.5)
        XCTAssertGreaterThan(arrivals[1], arrivals[2] * 1.3)
    }

    /// Air blowing into the screen takes the balloons with it, smaller, and out of it bigger; after, they are back at the glass. On screen all along.
    func testBalloonsMoveInDepth() {
        let (world, renderer) = world(5, style: .latex)
        step(renderer, seconds: 10)
        let bounds = CGRect(origin: .zero, size: size), full = world.frame(of: 0).width
        func blow(_ z: Double) -> CGFloat {
            world.setWind([0, 0, z])
            step(renderer, seconds: 2) {
                for index in 0..<5 {
                    let frame = world.frame(of: index)
                    XCTAssertTrue(bounds.contains(CGPoint(x: frame.midX, y: frame.midY)), "\(frame)")
                }
            }
            defer { world.setWind(.zero); step(renderer, seconds: 10) }
            return world.frame(of: 0).width / full
        }
        XCTAssertLessThan(blow(-12), 0.8)
        XCTAssertEqual(world.frame(of: 0).width / full, 1, accuracy: 0.05)
        XCTAssertGreaterThan(blow(12), 1.1)
        XCTAssertGreaterThan(world.frame(of: 0).maxY, size.height - 40)
    }

    /// The one in front takes the press, and the hand moves it as far as the pointer at any depth.
    func testTheHandHoldsABalloonInDepth() {
        let (world, renderer) = world(1, style: .latex)
        world.setWind([0, -4, -12])
        step(renderer, seconds: 2)
        let frame = world.frame(of: 0), to = CGPoint(x: 1100, y: 300)
        XCTAssertEqual(world.marble(at: CGPoint(x: frame.midX, y: frame.midY)), 0)
        world.grab(0, at: CGPoint(x: frame.midX, y: frame.midY))
        world.drag(to: to)
        step(renderer, seconds: 1.5)
        XCTAssertEqual(world.frame(of: 0).midX, to.x, accuracy: 15)
        XCTAssertEqual(world.frame(of: 0).midY, to.y, accuracy: 15)
    }

    /// A balloon's stretched bottom takes a press just under where the shader draws it, and not past it; a foil one has none.
    func testABalloonsStretchedBottomTakesAPress() {
        for (style, reach) in [(MarbleStyle.latex, CGFloat(0.25)), (.hotAir, 0.34), (.foil, 0)] {
            let (world, renderer) = world(1, style: style)
            step(renderer, seconds: 3)
            let frame = world.frame(of: 0), r = frame.width / 2
            func pressed(_ dy: CGFloat) -> Bool { world.marble(at: CGPoint(x: frame.midX, y: frame.midY + dy)) != nil }
            XCTAssertTrue(pressed(-r * (1 + reach) * 0.97), "\(style) just above its bottom")
            XCTAssertFalse(pressed(-r * (1 + reach) * 1.05), "\(style) below its bottom")
        }
    }

    /// A Mac pushed for half a second and stopped: along each axis, at two speeds, and with a gyroscope that does not read 0 at rest.
    func testAMovedMacMakesAWindAsFastAsItMoves() {
        let dt = 0.016, time = 0.5, bias = SIMD3<Double>(-0.04, 0.42, -0.03)
        func gust(_ peak: SIMD3<Double>) -> (strongest: SIMD3<Double>, turnedRound: Bool, after: SIMD3<Double>) {
            var breeze = Breeze(), strongest = SIMD3<Double>.zero, turnedRound = false, last = SIMD3<Double>.zero
            for frame in 0..<500 {
                let t = Double(frame) * dt - 1
                // Speed is a hump, peak * sin²; its slope is the acceleration, which the sensor reads the other way.
                let a = (0...time).contains(t) ? peak * .pi / time * sin(2 * .pi * t / time) : .zero
                last = breeze.add([0.02, 0.19, -0.98] - a / 9.81, turning: bias, elapsed: dt)
                if simd_length(last) > simd_length(strongest) { strongest = last }
                if simd_dot(last, peak) > 0 { turnedRound = true }
            }
            return (strongest, turnedRound, last)
        }
        for axis in [SIMD3<Double>(1, 0, 0), [0, 1, 0], [0, 0, 1]] {
            let slow = gust(axis * 0.3), fast = gust(axis * 0.9)
            XCTAssertLessThan(simd_dot(slow.strongest, axis), -0.6 * 0.3 * Breeze.strength)
            XCTAssertEqual(simd_length(slow.strongest + axis * simd_length(slow.strongest)), 0, accuracy: 0.01, "off its axis")
            XCTAssertEqual(simd_length(fast.strongest) / simd_length(slow.strongest), 3, accuracy: 0.05)
            XCTAssertFalse(slow.turnedRound)
            XCTAssertEqual(slow.after, .zero)
        }
        XCTAssertEqual(simd_length(gust([20, 0, 0]).strongest), Breeze.maximum, accuracy: 1e-9)
    }

    /// Tipped back by 30 degrees in half a second: the gyroscope says so, and there is only the little air the turn itself sweeps past.
    func testATurnedMacIsNotTakenForAPushedOne() {
        func strongest(hasGyroscope: Bool) -> Double {
            var breeze = Breeze(), angle = 0.0, most = 0.0
            for frame in 0..<300 {
                let rate = (60..<91).contains(frame) ? Double.pi / 3 : 0
                angle += rate * 0.016
                // About x, the front edge stays put and the back rises: gravity swings towards the user.
                let wind = breeze.add([0, -sin(angle), -cos(angle)], turning: hasGyroscope ? [rate * 180 / .pi, 0, 0] : .zero, elapsed: 0.016)
                most = max(most, simd_length(wind))
            }
            return most / Breeze.strength
        }
        // The room's middle, 0.32 m off, at a radian a second.
        XCTAssertLessThan(strongest(hasGyroscope: true), 0.4)
        XCTAssertGreaterThan(strongest(hasGyroscope: false), 1)
    }

    /// Less full they float lower, at any lift, each at its own height when mixed; the air moves them about, and without it they rest.
    func testInflationSetsHowHighBalloonsFloat() {
        func heights(_ inflation: BalloonInflation, lift: BalloonLift = .medium, drifting: Bool = false) -> [CGFloat] {
            let (world, renderer) = world(4, style: .latex)
            world.setLift(lift.scale)
            world.setInflation(inflation, drifting: drifting)
            step(renderer, seconds: 18)
            var rests = 0
            world.onRest = { _ in rests += 1 }
            step(renderer, seconds: 6)
            XCTAssertEqual(rests == 0, drifting, "\(inflation) \(lift)")
            return (0..<4).map {
                let frame = world.frame(of: $0)
                return (frame.midY - frame.height / 2) / (size.height - frame.height)
            }
        }
        for lift in BalloonLift.allCases {
            for (inflation, expected) in [(BalloonInflation.high, 0.75), (.half, 0.5), (.low, 0.25)] as [(BalloonInflation, CGFloat)] {
                for height in heights(inflation, lift: lift) { XCTAssertEqual(height, expected, accuracy: 0.05, "\(inflation) \(lift)") }
            }
        }
        for height in heights(.half, drifting: true) { XCTAssertEqual(height, 0.5, accuracy: 0.1) }
        let mixed = heights(.mixed).sorted()
        for (lower, higher) in zip(mixed, mixed.dropFirst()) { XCTAssertGreaterThan(higher - lower, 0.05) }
        XCTAssertGreaterThan(mixed[3] - mixed[0], 0.35)
    }

    /// Changed while they are up and at rest, they go to the new height; "up" is a tilted Mac's.
    func testANewInflationMovesRestingBalloons() {
        let (world, renderer) = world(1, style: .latex)
        step(renderer, seconds: 12)
        world.setInflation(.low, drifting: false)
        step(renderer, seconds: 12)
        XCTAssertLessThan(world.frame(of: 0).midY, size.height * 0.4)
        world.setGravity([-1, 0, 0])
        step(renderer, seconds: 15)
        XCTAssertLessThan(world.frame(of: 0).midX, size.width * 0.4)
        world.setInflation(.full, drifting: false)
        step(renderer, seconds: 15)
        XCTAssertGreaterThan(world.frame(of: 0).maxX, size.width - 30)
    }

    /// Turned like a marble: it follows the pointer and stays so while held, spins on after a flick, and rights itself at the end.
    func testTheHandTurnsABalloon() throws {
        let (world, renderer) = world(1, style: .latex)
        step(renderer, seconds: 10)
        let body = try XCTUnwrap(world.scene.rootNode.childNodes.first { $0.physicsBody?.type == .dynamic })
        let ball = try XCTUnwrap(body.childNodes.first)
        /// Where the picture faces: z is to the viewer.
        func front() -> SIMD3<Float> { (body.presentation.simdOrientation * ball.simdOrientation).act([0, 0, 1]) }
        XCTAssertGreaterThan(front().z, 0.98)

        let frame = world.frame(of: 0), middle = CGPoint(x: frame.midX, y: frame.midY)
        world.grab(0, at: middle, turning: true)
        // A radius to the right is a radian.
        for part in 1...20 {
            world.drag(to: CGPoint(x: middle.x + frame.width / 2 * CGFloat(part) / 20, y: middle.y))
            step(renderer, seconds: 1.0 / 60)
        }
        step(renderer, seconds: 0.1)
        XCTAssertEqual(front().x, Float(sin(1.0)), accuracy: 0.12)
        step(renderer, seconds: 1.5)
        XCTAssertEqual(front().x, Float(sin(1.0)), accuracy: 0.12, "it does not stay as it is held")
        XCTAssertEqual(world.frame(of: 0).midX, middle.x, accuracy: 6, "it left its place")

        for part in 1...8 {
            world.drag(to: CGPoint(x: middle.x + frame.width / 2 + CGFloat(part) * 20, y: middle.y))
            step(renderer, seconds: 1.0 / 60)
        }
        world.release()
        var turned: Float = 0, last = front(), rests = 0
        step(renderer, seconds: 1) {
            let now = front()
            turned += acos(min(1, simd_dot(now, last)))
            last = now
        }
        XCTAssertGreaterThan(turned, 2 * .pi, "a flick does not leave it spinning")
        world.onRest = { _ in rests += 1 }
        step(renderer, seconds: 25)
        XCTAssertGreaterThan(front().z, 0.98, "it does not face the viewer again")
        XCTAssertGreaterThan(rests, 0, "rendering never pauses")
    }

    func testABalloonHangsStringDownAndTrailsIt() throws {
        func top(lift: SIMD3<Double>, velocity: SIMD3<Double> = .zero) throws -> SIMD3<Double> {
            try XCTUnwrap(BalloonGeometry.upright(lift: lift, velocity: velocity)).act([0, 1, 0])
        }
        for way in [SIMD3<Double>(0, 1, 0), [1, 0, 0], [0, 0, 1], [0, -1, 0]] {
            XCTAssertEqual(simd_length(try top(lift: way * 7) - way), 0, accuracy: 1e-6)
        }
        XCTAssertGreaterThan(try top(lift: [0, 7, 0], velocity: [3, 0, 0]).x, 0.1)
        XCTAssertLessThan(try top(lift: [0, 7, 0], velocity: [0, 0, -3]).z, -0.1)
        XCTAssertNil(BalloonGeometry.upright(lift: .zero, velocity: [3, 0, 0]))
    }

    /// Resting marbles roll to the side a tilted Mac puts lowest, and to the top of one held upside down.
    func testMarblesFollowGravity() {
        let (world, renderer) = world(3)
        step(renderer, seconds: 12)
        world.setGravity([0.5, -0.85, 0])
        step(renderer, seconds: 5)
        XCTAssertGreaterThan((0..<3).map { world.frame(of: $0).minX }.min()!, size.width / 2)
        world.setGravity([0, 1, 0])
        step(renderer, seconds: 5)
        XCTAssertGreaterThan((0..<3).map { world.frame(of: $0).minY }.min()!, size.height / 2)
    }

    /// On a screen lying back a marble going up turns over the top: its near side goes up with it.
    func testAMarbleRollsUpTheGlass() {
        let (world, renderer) = world(1)
        step(renderer, seconds: 8)
        world.setGravity([0, 0.2, -0.98])
        var heights: [CGFloat] = []
        step(renderer, seconds: 0.4) { heights.append(world.frame(of: 0).midY / 100) }
        let body = world.scene.rootNode.childNodes.compactMap(\.physicsBody).first { $0.type == .dynamic }!
        let radius = world.frame(of: 0).width / 200
        // From where it went: outside the physics callback `velocity` is the last one set, not the one it has.
        let speed = (heights[heights.count - 1] - heights[heights.count - 2]) * 60
        XCTAssertGreaterThan(speed, 1)
        XCTAssertEqual(body.angularVelocity.x * body.angularVelocity.w, -speed / radius, accuracy: speed / radius * 0.35)
    }

    /// A Dock that slides in lifts the marbles over it and carries them; the others it leaves on the floor.
    /// Out again, all are back down.
    func testTheDockLiftsMarbles() {
        let (world, renderer) = world(6)
        // So wide that six marbles cannot all lie beside it.
        let hidden = CGRect(x: 100, y: -MarbleGeometry.dockDepth, width: size.width - 200, height: MarbleGeometry.dockDepth)
        world.setDock(hidden)
        step(renderer, seconds: 12)
        world.setDock(hidden.offsetBy(dx: 0, dy: 82))
        step(renderer, seconds: 12)
        var lifted = 0
        for index in 0..<6 {
            let frame = world.frame(of: index)
            if frame.midX > hidden.minX, frame.midX < hidden.maxX {
                lifted += 1
                XCTAssertGreaterThan(frame.minY, 79, "\(index) is inside the Dock: \(frame)")
            } else {
                XCTAssertLessThan(frame.minY, 82, "\(index) hangs: \(frame)")
                // The circle, not its square: one may lean on the Dock's corner.
                let gap = hypot(frame.midX - min(max(frame.midX, hidden.minX), hidden.maxX), max(frame.midY - 82, 0))
                XCTAssertGreaterThan(gap, frame.width / 2 - 4, "\(index) is in its side: \(frame)")
            }
        }
        XCTAssertGreaterThan(lifted, 0)
        world.setDock(hidden)
        step(renderer, seconds: 12)
        for index in 0..<6 { XCTAssertLessThan(world.frame(of: index).minY, 5) }
    }

    /// The slide ends, whatever fractions the Dock's place has, so that drawing pauses again.
    func testMarblesRestOnceTheDockIsOut() {
        for height in [81.84, 63.36, 47.3] {
            let (world, renderer) = world(3)
            let hidden = CGRect(x: 499.3, y: -MarbleGeometry.dockDepth, width: 802, height: MarbleGeometry.dockDepth)
            world.setDock(hidden)
            step(renderer, seconds: 6)
            world.setDock(hidden.offsetBy(dx: 3.1, dy: height))
            step(renderer, seconds: 1)
            var rests = 0
            world.onRest = { _ in rests += 1 }
            step(renderer, seconds: 14)
            XCTAssertGreaterThan(rests, 0, "never at rest on a Dock of \(height)")
        }
    }

    /// Under a degree sets a marble rolling, as it does glass; the sensor's own wander, 0.4, does not.
    func testASlightTiltRollsAMarble() {
        func rolled(_ tilt: Double) -> CGFloat {
            let (world, renderer) = world(1)
            step(renderer, seconds: 8)
            let from = world.frame(of: 0).midX
            world.setGravity([from < 700 ? tilt : -tilt, -0.85, -0.5])
            step(renderer, seconds: 3)
            return abs(world.frame(of: 0).midX - from)
        }
        XCTAssertGreaterThan(rolled(0.012), 40)
        XCTAssertLessThan(rolled(0.004), 5)
    }

    /// Rolled along the floor, a marble stops at the side of a Dock that is out.
    func testTheDockBlocksARollingMarble() {
        let (world, renderer) = world(1)
        world.setDock(CGRect(x: 600, y: 82 - MarbleGeometry.dockDepth, width: 500, height: MarbleGeometry.dockDepth))
        step(renderer, seconds: 5)
        world.setGravity([0.2, -0.98, 0])
        step(renderer, seconds: 5)
        XCTAssertEqual(world.frame(of: 0).maxX, 600, accuracy: 4)
    }

    func testAHardThrowStaysInside() throws {
        let (world, renderer) = world(6)
        step(renderer, seconds: 2)
        let bounds = CGRect(origin: .zero, size: size).insetBy(dx: -3, dy: -3)
        for target in [CGPoint(x: 9000, y: 400), CGPoint(x: -9000, y: 9000), CGPoint(x: 700, y: -9000)] {
            for index in 0..<6 {
                let frame = world.frame(of: index)
                world.grab(index, at: CGPoint(x: frame.midX, y: frame.midY))
                world.drag(to: target)
                step(renderer, seconds: 0.25)
                world.release()
                step(renderer, seconds: 0.4)
                for other in 0..<6 {
                    let place = world.frame(of: other)
                    XCTAssertTrue(bounds.contains(CGPoint(x: place.midX, y: place.midY)), "\(place)")
                }
            }
        }
    }

    /// Pulled past an edge or into a corner, a held marble rests against it instead of shaking, at the
    /// uneven frame times a display has. Even ones hide it: the first version passed with those and
    /// shook 14 points on screen.
    func testAMarbleHeldAgainstAnEdgeIsStill() {
        let targets = [CGPoint(x: 1700, y: 400), CGPoint(x: -300, y: 400), CGPoint(x: 700, y: 1100), CGPoint(x: 1700, y: -300)]
        for (target, count) in targets.map({ ($0, 1) }) + targets.map({ ($0, 6) }) + Array(repeating: (targets[3], 6), count: 5) {
            let (world, renderer) = world(count)
            step(renderer, seconds: 3)
            let start = world.frame(of: 0)
            world.grab(0, at: CGPoint(x: start.midX, y: start.midY))
            world.drag(to: target)
            step(renderer, seconds: 3)
            var places: [CGPoint] = []
            for frame in 0..<120 {
                clock += [1.0 / 120, 1.0 / 45, 1.0 / 90, 1.0 / 30][frame % 4]
                renderer.update(atTime: clock)
                places.append(CGPoint(x: world.frame(of: 0).midX, y: world.frame(of: 0).midY))
            }
            XCTAssertLessThan(shakeDistance(of: places), count == 1 ? 0.5 : 5, "towards \(target) among \(count)")
        }
    }

    /// Only steps that turn back on the one before: a marble may still roll over another into its corner.
    /// Stationary samples are left out first, or a still frame between two steps hides the turn.
    private func shakeDistance(of places: [CGPoint]) -> CGFloat {
        let steps = zip(places.dropFirst(), places).map { CGVector(dx: $0.x - $1.x, dy: $0.y - $1.y) }.filter { $0.dx != 0 || $0.dy != 0 }
        return zip(steps.dropFirst(), steps).filter { $0.dx * $1.dx + $0.dy * $1.dy < 0 }.map { hypot($0.0.dx, $0.0.dy) }.reduce(0, +)
    }

    /// Repeated one-point jitter with a still sample between each step is shake, and must not pass the single-marble limit.
    func testStillSamplesDoNotHideAReversal() {
        let pattern = [CGPoint(x: 700, y: 400), CGPoint(x: 700, y: 400), CGPoint(x: 701, y: 400), CGPoint(x: 701, y: 400)]
        let places = (0..<120).map { pattern[$0 % 4] }
        XCTAssertGreaterThan(shakeDistance(of: places), 0.5)
    }

    /// A rest is not reported in a frame that applied an edit: the edit came after that frame's step, so the marbles
    /// have not yet moved under it. Edits every frame hold the rest back; it is reported once they stop.
    func testRestWaitsForEditsToStop() {
        let (world, renderer) = world(1)
        var rests = 0
        world.onRest = { _ in rests += 1 }
        // A Dock that is not here is an edit too, and changes nothing.
        step(renderer, seconds: 6) { world.setDock(nil) }
        XCTAssertEqual(rests, 0, "a rest was reported while edits kept arriving")
        step(renderer, seconds: 3)
        XCTAssertGreaterThan(rests, 0, "no rest once the edits stopped")
    }

    func testAReleasedMarbleKeepsItsSpeed() {
        let (world, renderer) = world(1)
        step(renderer, seconds: 3)
        let start = world.frame(of: 0)
        world.grab(0, at: CGPoint(x: start.midX, y: start.midY))
        world.drag(to: CGPoint(x: start.midX + 150, y: start.midY + 150))
        step(renderer, seconds: 0.05)
        world.release()
        let thrown = world.frame(of: 0)
        step(renderer, seconds: 0.2)
        XCTAssertGreaterThan(world.frame(of: 0).midX, thrown.midX + 40)
    }

    /// Turning a marble leaves it where it is, keeps its front under the pointer, and a flick leaves it spinning there.
    func testAMarbleTurnsAndSpinsWhereItStands() throws {
        for style in [MarbleStyle.glass, .fullFace] {
            let (world, renderer) = world(1, style: style)
            step(renderer, seconds: 12)
            let place = world.frame(of: 0), ball = try XCTUnwrap(world.scene.rootNode.childNodes { node, _ in node.geometry is SCNSphere }.first)
            func facing() -> simd_quatf { ball.presentation.simdWorldOrientation }
            func angle(_ a: simd_quatf, _ b: simd_quatf) -> Float {
                let turn = (a.inverse * b).angle
                return min(turn, 2 * .pi - turn)
            }
            let still = facing()
            var pointer = CGPoint(x: place.midX, y: place.midY + place.height * 0.4)
            world.grab(0, at: pointer, turning: true)
            for _ in 0..<12 {
                pointer.x += place.width / 2 * 0.05
                world.drag(to: pointer)
                step(renderer, seconds: 1.0 / 60)
            }
            step(renderer, seconds: 1.0 / 30)
            // 0.6 of the radius: as many radians on a trackball. A dial's arm is 0.8 of it, and grows.
            let turned = angle(still, facing())
            XCTAssertEqual(turned, style == .glass ? 0.6 : 0.65, accuracy: 0.15, "\(style)")
            XCTAssertEqual(world.frame(of: 0).midX, place.midX, accuracy: 2, "\(style) moved")
            for _ in 0..<6 {
                pointer.x += place.width / 2 * 0.15
                world.drag(to: pointer)
                step(renderer, seconds: 1.0 / 60)
            }
            world.release()
            step(renderer, seconds: 0.2)
            let before = facing()
            step(renderer, seconds: 0.1)
            XCTAssertGreaterThan(angle(before, facing()), 0.15, "\(style) does not go on spinning")
            XCTAssertEqual(world.frame(of: 0).midX, place.midX, accuracy: 6, "\(style) ran off")
            var rested = false
            world.onRest = { _ in rested = true }
            step(renderer, seconds: 30)
            XCTAssertTrue(rested, "\(style) never comes to rest")
        }
    }

    /// A flick that ends before the next frame still spins the marble: the movement the frame never saw is the spin it is left with.
    func testAFlickThatEndsBeforeAFrameStillSpins() throws {
        let (world, renderer) = world(1)
        step(renderer, seconds: 12)
        let place = world.frame(of: 0), ball = try XCTUnwrap(world.scene.rootNode.childNodes { node, _ in node.geometry is SCNSphere }.first)
        let still = ball.presentation.simdWorldOrientation
        world.grab(0, at: CGPoint(x: place.midX, y: place.midY + place.height * 0.4), turning: true)
        world.drag(to: CGPoint(x: place.midX + 60, y: place.midY + place.height * 0.4))
        world.release()
        step(renderer, seconds: 0.1)
        let turned = (still.inverse * ball.presentation.simdWorldOrientation).angle
        XCTAssertGreaterThan(min(turned, 2 * .pi - turned), 0.15, "the flick was lost")
        // Letting go with a twitch, after holding still, is no flick.
        world.grab(0, at: CGPoint(x: place.midX, y: place.midY), turning: true)
        step(renderer, seconds: 0.5)
        world.drag(to: CGPoint(x: place.midX + 1, y: place.midY))
        world.release()
        step(renderer, seconds: 0.05)
        let held = ball.presentation.simdWorldOrientation
        step(renderer, seconds: 0.5)
        let after = (held.inverse * ball.presentation.simdWorldOrientation).angle
        XCTAssertLessThan(min(after, 2 * .pi - after), 0.2, "a twitch set it spinning")
    }

    /// Every change counts, so a rest reported before it can be told apart from the rest after it.
    func testEveryChangeCounts() {
        let (world, renderer) = world(1)
        step(renderer, seconds: 0.1)
        let before = world.changeCount
        world.setGravity([0, -1, 0])
        world.setMarbleSize(.large)
        world.setDock(CGRect(x: 0, y: 0, width: 400, height: 80))
        // The size is one: the marble's move and the game's reset are one change, so one drain applies both.
        XCTAssertEqual(world.changeCount, before + 3)
        step(renderer, seconds: 0.1)
        XCTAssertEqual(world.changeCount, before + 3, "stepping makes no change")
    }

    /// A live picture shows on a resting marble, leaves its physics asleep, and stays through a change of style.
    func testAMarbleShowsANewPicture() throws {
        func flat(_ colour: NSColor) -> CGImage {
            let context = CGContext(data: nil, width: 512, height: 512, bitsPerComponent: 8, bytesPerRow: 0,
                                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.setFillColor(colour.cgColor)
            context.fill(CGRect(x: 0, y: 0, width: 512, height: 512))
            return context.makeImage()!
        }
        let (world, renderer) = world(1)
        step(renderer, seconds: 6)
        world.scene.isPaused = true
        let place = world.frame(of: 0)
        func middle() throws -> NSColor {
            SCNTransaction.flush()
            let image = renderer.snapshot(atTime: clock, with: size, antialiasingMode: .none)
            let rep = try XCTUnwrap(NSBitmapImageRep(data: try XCTUnwrap(image.tiffRepresentation)))
            let scale = CGFloat(rep.pixelsWide) / size.width
            return try XCTUnwrap(rep.colorAt(x: Int(place.midX * scale), y: Int((size.height - place.midY) * scale))?.usingColorSpace(.deviceRGB))
        }
        let before = world.changeCount
        world.setPicture(MarblePicture(flat(.red), for: .glass), of: 0)
        let red = try middle()
        XCTAssertGreaterThan(red.redComponent, red.greenComponent + 0.2)
        world.setPicture(MarblePicture(flat(.green), for: .glass), of: 0)
        let green = try middle()
        XCTAssertGreaterThan(green.greenComponent, green.redComponent + 0.2)
        XCTAssertEqual(world.changeCount, before, "a picture is no change to the physics")
        world.setStyle(.fullFace)
        let restyled = try middle()
        XCTAssertGreaterThan(restyled.greenComponent, restyled.redComponent + 0.2, "a change of style brought an old picture back")
        // Made ready before the change of style, and shown after it.
        world.setPicture(MarblePicture(flat(.red), for: .glass), of: 0)
        let late = try middle()
        XCTAssertGreaterThan(late.redComponent, late.greenComponent + 0.2)
        XCTAssertEqual(world.frame(of: 0), place)
    }

    /// Full Face shows nothing but the window; the other styles set the whole window on a dim copy of itself.
    func testFullFaceIsFilledByThePicture() throws {
        let context = CGContext(data: nil, width: 600, height: 200, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(NSColor.white.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: 600, height: 200))
        let wide = context.makeImage()!
        func top(_ style: MarbleStyle) throws -> CGFloat {
            let art = NSBitmapImageRep(cgImage: MarbleMaterial.squareArt(wide, for: style))
            return try XCTUnwrap(art.colorAt(x: art.pixelsWide / 2, y: 20)).brightnessComponent
        }
        XCTAssertGreaterThan(try top(.fullFace), 0.95)
        XCTAssertLessThan(try top(.glass), 0.7)
    }

    /// However the marble tumbles, Full Face shows the front of its picture, and rolls with the marble.
    func testFullFaceStaysTurnedToTheViewer() throws {
        let (world, renderer) = world(1, style: .fullFace)
        let ball = try XCTUnwrap(world.scene.rootNode.childNodes { node, _ in node.geometry is SCNSphere }.first)
        var rolls: [Float] = []
        func look() {
            let front = ball.presentation.simdConvertVector([0, 0, 1], to: nil), up = ball.presentation.simdConvertVector([0, 1, 0], to: nil)
            XCTAssertGreaterThan(front.z, 0.98)
            rolls.append(up.x)
        }
        step(renderer, seconds: 4, each: look)
        // Thrown, because a drop may land with hardly any roll.
        let start = world.frame(of: 0)
        world.grab(0, at: CGPoint(x: start.midX, y: start.midY))
        world.drag(to: CGPoint(x: start.midX + (start.midX < size.width / 2 ? 150 : -150), y: start.midY))
        step(renderer, seconds: 0.1, each: look)
        world.release()
        step(renderer, seconds: 2, each: look)
        XCTAssertGreaterThan(try XCTUnwrap(rolls.max()) - (try XCTUnwrap(rolls.min())), 0.2, "it never rolls")
        let before = world.changeCount
        world.setStyle(.glass)
        XCTAssertGreaterThan(world.changeCount, before, "marbles at rest would not turn")
        step(renderer, seconds: 0.1)
        XCTAssertEqual(ball.simdOrientation.real, 1, accuracy: 0.0001, "the other styles tumble")
    }

    func testRendersEveryStyle() throws {
        guard let folder = ProcessInfo.processInfo.environment["MARBLE_RENDER_DIR"] else { throw XCTSkip("MARBLE_RENDER_DIR is not set") }
        for style in MarbleStyle.allCases {
            let (world, renderer) = world(5, style: style)
            step(renderer, seconds: 1.2)
            world.scene.background.contents = NSColor(white: 0.8, alpha: 1)
            let image = renderer.snapshot(atTime: clock, with: size, antialiasingMode: .multisampling4X)
            let png = NSBitmapImageRep(data: image.tiffRepresentation!)!.representation(using: .png, properties: [:])!
            try png.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(style.rawValue).png"))
            guard style.kind == .balloon else { continue }
            world.setWind([4, -3, -9])
            step(renderer, seconds: 1)
            let blown = renderer.snapshot(atTime: clock, with: size, antialiasingMode: .multisampling4X)
            try NSBitmapImageRep(data: blown.tiffRepresentation!)!.representation(using: .png, properties: [:])!
                .write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(style.rawValue)-blown.png"))
        }
    }
}
