import AppKit
import SceneKit
import simd

/// The scene and its physics. SceneKit calls the delegate on its render thread; what the main thread
/// shares with it — the hold and the marbles' last places — is behind `lock`.
final class MarbleWorld: NSObject, SCNSceneRendererDelegate {
    /// Points to a scene unit: Bullet, SceneKit's physics, is made for bodies about a unit across.
    static let scale: CGFloat = 100
    /// Six times what a unit-a-metre world has: a small thing falls many times its own size in a blink.
    private static let gravity: CGFloat = -60
    private static let wallBounce: CGFloat = 0.6
    private static let friction: CGFloat = 0.45
    private static let rollingDrag: CGFloat = 0.3
    /// The fastest a hand spins a marble, and what still counts as spinning, in radians a second.
    private static let maximumSpin = 40.0, leastSpin = 0.8
    private static let shrinkTime: TimeInterval = 0.25
    /// Room under the marbles for their shadows, in points.
    private static let floor: CGFloat = 2
    /// The Dock's block slides at the Dock's own pace, in points a second: about 87 points in 0.23 s, measured.
    private static let dockSpeed: CGFloat = 380
    /// How far a balloon goes in front of the glass and behind it, as shares of the eye's distance: a third bigger, half as big.
    private static let nearest: CGFloat = 0.25, farthest: CGFloat = 1

    private struct Marble {
        let title: String
        var radius: CGFloat
        var picture: CGImage
        let body: SCNNode
        let ball: SCNNode
        let shadow: SCNNode
        /// The picture the ball's shader samples: its contents are swapped for a new picture or style.
        let art: SCNMaterialProperty
        let motion = Motion()
    }

    /// What the render thread writes of a marble. A class, so that no frame writes to `marbles`, which the main thread reads
    /// without the lock.
    private final class Motion {
        /// How far it has rolled in the plane of the screen, in radians. Render thread only.
        var roll: Float = 0
        /// How a balloon hangs. Render thread only.
        var hang = simd_quatd(ix: 0, iy: 0, iz: 0, r: 1)
        /// Set spinning by the hand: it slips where it stands until it is nearly still. Behind the lock.
        var isSpun = false
    }

    /// A marble being turned where it stands: the hold keeps it there.
    private struct Turn {
        var pointer: CGPoint
        /// Turned by the pointer since the last frame, as `MarbleGeometry.turn`.
        var pending = SIMD3<Double>.zero
        /// In radians a second, smoothed over a few frames: what a release leaves it with.
        var spin = SIMD3<Double>.zero

        /// Takes in what the pointer turned it over `elapsed` seconds, and returns that as a spin: the marble keeps up with the
        /// pointer exactly, up to the fastest a hand spins one.
        mutating func add(_ turned: SIMD3<Double>, elapsed: TimeInterval) -> SIMD3<Double> {
            var new = turned / max(elapsed, 1.0 / 240)
            let rate = simd_length(new)
            if rate > maximumSpin { new *= maximumSpin / rate }
            spin += (new - spin) * 0.35
            return new
        }
    }

    /// What one physics frame takes from the main thread, all read together under the lock.
    private struct FrameInput {
        let hold: (index: Int, target: CGPoint)?
        let marbles: [Marble]
        let glassPull: Double
        let wind: SIMD3<Double>
        let inflation: BalloonInflation
        let drifts: Bool
        let dock: CGRect?
        let style: MarbleStyle
        /// The spin the hand's turn added this frame, if a turn is live.
        let turnedSpin: SIMD3<Double>?
    }

    let scene = SCNScene()
    let camera = SCNNode()
    var titles: [String] { marbles.map(\.title) }
    /// Both are called on the render thread; `onRest` with the `changeCount` the marbles came to rest after.
    var onFirstFrame: (() -> Void)?
    var onRest: ((Int) -> Void)?
    /// A game's new score, what was just scored in words, and the session it was set in (`setGame`). On the render thread.
    var onScore: ((MarbleGameKind, Int, String, Int) -> Void)?

    private let size: CGSize
    private let physics: BallPhysics
    private let lens: MarbleLens
    private var marbles: [Marble] = []
    private var style: MarbleStyle
    private let windows: [MarbleWindow]
    private let lock = NSLock()
    /// Where each is seen on the screen, and how much its depth scales it.
    private var places: [(centre: CGPoint, scale: CGFloat)] = []
    private var hold: (index: Int, target: CGPoint)?
    /// Set only while there is a `hold`.
    private var turning: Turn?
    /// The held marble's, kept here because a body's `velocity` is current only in the physics callback.
    private var heldVelocity = SCNVector3Zero
    /// How hard gravity presses the marbles onto the glass, in g: 0 for an upright screen.
    private var glassPull = 0.0
    /// Gravity as last set, in g, and what multiplies it. Main thread only.
    private var pull = SIMD3<Double>(0, -1, 0), lift: CGFloat = 1
    /// The air's own speed, in units a second.
    private var wind = SIMD3<Double>.zero
    /// How high the balloons float, and whether the air moves them about there.
    private var inflation = BalloonInflation.full, drifts = false
    /// Where the Dock is, and the block that is moving there.
    private var dockTarget: CGRect?
    private var dockPlace: CGRect?
    private let dockNode = SCNNode()
    /// Physics and body edits from the main thread, run on the render thread before the next step.
    private var edits: [() -> Void] = []
    /// How many changes `edit` has queued, drained or not.
    private var editCount = 0
    private var lastFrame: TimeInterval?
    private var stillSince: TimeInterval?
    /// Render thread only.
    private var game: (kind: MarbleGameKind, play: MarbleGame, session: Int)?

    init(size: CGSize, windows: [MarbleWindow], style: MarbleStyle, marbleSize: MarbleSize = .medium) {
        self.size = size
        self.windows = windows
        self.style = style
        physics = style.kind.physics
        lens = MarbleLens(size: size, hasDepth: physics.rises)
        super.init()
        scene.background.contents = NSColor.clear
        scene.lightingEnvironment.contents = MarbleMaterial.studio
        scene.lightingEnvironment.intensity = 1.5
        scene.physicsWorld.gravity = SCNVector3(0, Self.gravity * physics.weight, 0)
        // Finer than a frame, for bounces this quick.
        scene.physicsWorld.timeStep = 1.0 / 240
        // Held until the windows have shrunk (`letGo`).
        scene.physicsWorld.speed = 0

        let eye = SCNCamera()
        eye.projectionDirection = .vertical
        eye.zFar = 100
        if physics.rises {
            // A point at the glass is a point of the screen, as it is without depth.
            eye.fieldOfView = 2 * atan(size.height / 2 / lens.distance) * 180 / .pi
        } else {
            eye.usesOrthographicProjection = true
            eye.orthographicScale = Double(size.height / 2 / Self.scale)
        }
        camera.camera = eye
        camera.position = SCNVector3(size.width / 2 / Self.scale, size.height / 2 / Self.scale, physics.rises ? lens.distance / Self.scale : 20)
        scene.rootNode.addChildNode(camera)

        addWalls()
        let bounds = CGRect(origin: .zero, size: size)
        for (index, window) in windows.enumerated() {
            let radius = radius(for: window, marbleSize)
            let start = MarbleGeometry.start(frame: window.frame, radius: radius, index: index, in: bounds)
            addMarble(window, radius: radius, at: start)
            places.append((start, 1))
        }
    }

    // MARK: - Building

    private func radius(for window: MarbleWindow, _ marbleSize: MarbleSize) -> CGFloat {
        MarbleGeometry.radius(forWindow: window.frame.size, marbleSize) * physics.radiusScale
    }

    /// Four thick boxes just outside the panel: a thin plane lets a hard throw through. With depth they lean along the lines of
    /// sight, so that whatever touches one is seen at the screen's edge, and there is one in front and one behind.
    private func addWalls() {
        let width = size.width / Self.scale, height = size.height / Self.scale, floor = Self.floor / Self.scale
        let thick: CGFloat = 6, eye = lens.distance / Self.scale
        // The room widens away from the eye.
        let long = physics.rises ? eye * 3 : 8, wider = physics.rises ? max(width, height) * 2 : 0
        /// `edge` is where the wall's inside meets the glass, and `out` the way out through it.
        func wall(_ w: CGFloat, _ h: CGFloat, _ length: CGFloat, edge: SIMD3<Double>, out: SIMD3<Double>, turn: simd_quatd = simd_quatd(ix: 0, iy: 0, iz: 0, r: 1)) {
            let node = SCNNode()
            let place = edge + turn.act(out * thick / 2)
            node.position = SCNVector3(place.x, place.y, place.z)
            node.simdOrientation = simd_quatf(vector: SIMD4<Float>(turn.vector))
            let box = SCNBox(width: w, height: h, length: length, chamferRadius: 0)
            let body = SCNPhysicsBody(type: .static, shape: SCNPhysicsShape(geometry: box))
            body.restitution = Self.wallBounce
            body.friction = Self.friction
            node.physicsBody = body
            scene.rootNode.addChildNode(node)
        }
        let across = width + thick * 2 + wider, up = height + thick * 2 + wider
        let x = atan(width / 2 / eye), y = atan(height / 2 / eye)
        wall(across, thick, long, edge: [width / 2, floor, 0], out: [0, -1, 0], turn: simd_quatd(angle: -y, axis: [1, 0, 0]))
        wall(across, thick, long, edge: [width / 2, height, 0], out: [0, 1, 0], turn: simd_quatd(angle: y, axis: [1, 0, 0]))
        wall(thick, up, long, edge: [0, height / 2, 0], out: [-1, 0, 0], turn: simd_quatd(angle: x, axis: [0, 1, 0]))
        wall(thick, up, long, edge: [width, height / 2, 0], out: [1, 0, 0], turn: simd_quatd(angle: -x, axis: [0, 1, 0]))
        guard physics.rises else { return }
        wall(across, up, thick, edge: [width / 2, height / 2, eye * Self.nearest], out: [0, 0, 1])
        wall(across, up, thick, edge: [width / 2, height / 2, -eye * Self.farthest], out: [0, 0, -1])
    }

    /// Where the Dock is now, nil for none on this screen.
    func setDock(_ block: CGRect?) {
        lock.withLock { dockTarget = block }
        wake()
    }

    /// Moves the Dock's block towards the Dock. True while it still has some way to go. (Render thread.)
    private func moveDock(to target: CGRect?, elapsed: TimeInterval) -> Bool {
        guard let target else {
            dockNode.removeFromParentNode()
            dockPlace = nil
            return false
        }
        // A Dock of another size (an app opened) is a new block, in the same place.
        if dockPlace?.size != target.size {
            let box = SCNBox(width: target.width / Self.scale, height: target.height / Self.scale, length: 8, chamferRadius: 0)
            let body = SCNPhysicsBody(type: .kinematic, shape: SCNPhysicsShape(geometry: box))
            body.restitution = Self.wallBounce
            body.friction = Self.friction
            dockNode.physicsBody = body
            // The first one is where the Dock is; the marbles are not down yet.
            dockPlace = CGRect(origin: dockPlace?.origin ?? target.origin, size: target.size)
            if dockNode.parent == nil { scene.rootNode.addChildNode(dockNode) }
        }
        guard var place = dockPlace else { return false }
        let step = Self.dockSpeed * elapsed
        place.origin.x += min(max(target.minX - place.minX, -step), step)
        place.origin.y += min(max(target.minY - place.minY, -step), step)
        // Not `!=`: added up in fractions, the place may never be exactly the Dock's.
        let moved = max(abs(place.minX - target.minX), abs(place.minY - target.minY)) > 0.01
        dockPlace = place
        dockNode.position = SCNVector3(place.midX / Self.scale, place.midY / Self.scale, 0)
        return moved
    }

    private func makeBody(_ r: CGFloat) -> SCNPhysicsBody {
        // No continuous collision detection: past its threshold Bullet eats the bounce (see marble-mode skill).
        let body = SCNPhysicsBody(type: .dynamic, shape: SCNPhysicsShape(geometry: SCNSphere(radius: r)))
        body.mass = r * r * r * 10
        body.restitution = physics.bounce
        body.friction = Self.friction
        body.rollingFriction = 0
        body.damping = physics.damping
        body.angularDamping = physics.angularDamping
        // Marbles roll in one plane, so none is ever hidden behind another.
        body.velocityFactor = SCNVector3(1, 1, physics.rises ? 1 : 0)
        return body
    }

    private func addMarble(_ window: MarbleWindow, radius: CGFloat, at start: CGPoint) {
        let r = radius / Self.scale
        let node = SCNNode()
        node.position = SCNVector3(start.x / Self.scale, start.y / Self.scale, 0)
        let sphere = SCNSphere(radius: r)
        let body = makeBody(r)
        body.angularVelocity = SCNVector4(CGFloat.random(in: -1...1), CGFloat.random(in: -1...1), 0.3, .random(in: 0.2...0.6))
        node.physicsBody = body

        sphere.segmentCount = 96
        let art = MarbleMaterial.picture(MarbleMaterial.squareArt(window.picture, for: style))
        sphere.materials = [MarbleMaterial.make(style, art: art, index: marbles.count)]
        let ball = SCNNode(geometry: sphere)
        if physics.rises {
            let tail = MarbleMaterial.balloonTail(style, index: marbles.count)
            tail.scale = SCNVector3(r, r, r)
            ball.addChildNode(tail)
        }
        node.addChildNode(ball)

        let patch = SCNPlane(width: r * 2, height: r * 0.25)
        let shade = SCNMaterial()
        shade.lightingModel = .constant
        shade.diffuse.contents = MarbleMaterial.contactShadow
        shade.writesToDepthBuffer = false
        patch.materials = [shade]
        let shadow = SCNNode(geometry: patch)
        shadow.position = SCNVector3(node.position.x, Self.floor / Self.scale, -4)
        shadow.opacity = 0
        scene.rootNode.addChildNode(shadow)
        scene.rootNode.addChildNode(node)
        marbles.append(Marble(title: window.title, radius: radius, picture: window.picture, body: node, ball: ball, shadow: shadow, art: art))
    }

    func setStyle(_ style: MarbleStyle) {
        lock.withLock { self.style = style }
        // The pictures here, as `setPicture` does: in the edit, one that has come since would be painted over by the older.
        for marble in marbles { marble.art.contents = MarbleMaterial.squareArt(marble.picture, for: style) }
        // The materials in the edit: a new one takes `art` from the one on the ball. It wakes resting marbles too, which have to
        // turn to the viewer, or back.
        edit { [marbles, physics] in
            for (index, marble) in marbles.enumerated() {
                marble.ball.geometry?.materials = [MarbleMaterial.make(style, art: marble.art, index: index)]
                guard physics.rises else { continue }
                let tail = MarbleMaterial.balloonTail(style, index: index)
                // The ball's own size, which an earlier edit may just have changed.
                if let r = (marble.ball.geometry as? SCNSphere)?.radius { tail.scale = SCNVector3(r, r, r) }
                marble.ball.childNodes.forEach { $0.removeFromParentNode() }
                marble.ball.addChildNode(tail)
            }
        }
    }

    /// Gives a marble its window's new picture. It draws even while the marbles rest, and wakes none.
    func setPicture(_ new: MarblePicture, of index: Int) {
        lock.withLock { marbles[index].picture = new.picture }
        // Made for the last style if that changed meanwhile.
        marbles[index].art.contents = new.style == style ? new.art : MarbleMaterial.squareArt(new.picture, for: style)
    }

    /// Queues a change to the scene or a body for the render thread, where SceneKit steps the physics.
    private func edit(_ change: @escaping () -> Void) {
        lock.withLock {
            edits.append(change)
            editCount += 1
        }
    }

    /// Wakes the physics for a frame with nothing to change, which still counts as a change for the rest report.
    private func wake() { edit {} }

    /// Changes made so far, for telling a rest report from a change that came after it.
    var changeCount: Int { lock.withLock { editCount } }

    /// Resizes the marbles where they are, each still standing where it stood.
    func setMarbleSize(_ marbleSize: MarbleSize) {
        var moves: [() -> Void] = []
        for index in marbles.indices {
            let marble = marbles[index]
            let radius = radius(for: windows[index], marbleSize)
            let r = radius / Self.scale, ratio = radius / marble.radius
            let body = makeBody(r), side: CGFloat = physics.rises ? -1 : 1
            moves.append {
                let sphere = marble.ball.geometry as? SCNSphere, patch = marble.shadow.geometry as? SCNPlane
                sphere?.radius = r
                for tail in marble.ball.childNodes { tail.scale = SCNVector3(r, r, r) }
                patch?.width *= ratio
                patch?.height *= ratio
                var place = marble.body.presentation.position
                // From the floor up, or for balloons from the ceiling down.
                place.y += (r - marble.radius / Self.scale) * side
                marble.body.position = place
                marble.body.physicsBody = body
            }
            lock.withLock { marbles[index].radius = radius }
        }
        let largest = largestRadius, queued = moves
        // One change, so one drain applies the moves and the game's reset together: a drain between them would let a
        // game measure a tossed marble's move from where it was.
        edit { [weak self] in
            queued.forEach { $0() }
            self?.game?.play.resize(radius: largest)
        }
    }

    private var largestRadius: CGFloat { marbles.map(\.radius).max() ?? 0 }

    /// Puts a game among the marbles in place of the one there, or with nil takes it away. `session` is the caller's count of
    /// games, reported with each score so that one from a game before can be told apart.
    func setGame(_ kind: MarbleGameKind?, session: Int = 0) {
        let largest = largestRadius, isCalm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        edit { [weak self] in
            guard let self else { return }
            // The marbles may have been still for a while: the pause would stop the new game half way in.
            stillSince = nil
            game?.play.node.removeFromParentNode()
            game = kind.map { ($0, $0.make(size: self.size, radius: largest, isCalm: isCalm), session) }
            if let node = game?.play.node { scene.rootNode.addChildNode(node) }
        }
    }

    /// True while the game has something to do. (Render thread.)
    private func stepGame(_ marbles: [GameMarble], elapsed: TimeInterval) -> Bool {
        guard let game else { return false }
        let (award, isBusy) = game.play.step(marbles, elapsed: elapsed)
        if let award { onScore?(game.kind, game.play.score, award, game.session) }
        return isBusy
    }

    /// `seat` is the z that counts as upright for what has depth to fall in.
    func setGravity(_ gravity: SIMD3<Double>, seat: Double = 0) {
        pull = physics.rises ? [gravity.x, gravity.y, gravity.z - seat] : [gravity.x, gravity.y, 0]
        applyPull()
        lock.withLock { glassPull = physics.rises ? 0 : max(0, -gravity.z) }
    }

    func setLift(_ lift: CGFloat) {
        self.lift = lift
        applyPull()
    }

    /// With `drifting` a balloon that floats below the top is never quite still, and the drawing never pauses.
    func setInflation(_ inflation: BalloonInflation, drifting: Bool) {
        lock.withLock {
            self.inflation = inflation
            drifts = drifting
        }
        // Resting ones are asleep.
        edit { [marbles] in marbles.forEach { $0.body.physicsBody?.setResting(false) } }
    }

    private func applyPull() {
        let force = pull * -Self.gravity * physics.weight * lift, vector = SCNVector3(force.x, force.y, force.z)
        edit { [scene] in scene.physicsWorld.gravity = vector }
    }

    /// Moves the air: every ball that is not held drifts up to the wind's speed, by its own `damping`.
    func setWind(_ wind: SIMD3<Double>) {
        lock.withLock { self.wind = wind }
        wake()
    }

    /// Lets go. With `shrinking`, each window's picture first shrinks into its marble.
    func drop(shrinking: Bool) {
        guard shrinking else { return letGo() }
        for (marble, window) in zip(marbles, windows) {
            let plane = SCNPlane(width: window.frame.width / Self.scale, height: window.frame.height / Self.scale)
            let sheet = SCNMaterial()
            sheet.lightingModel = .constant
            sheet.diffuse.contents = window.picture
            sheet.readsFromDepthBuffer = false
            plane.materials = [sheet]
            let node = SCNNode(geometry: plane)
            // Over the marbles, by its order alone where nearer is bigger.
            let depth: CGFloat = physics.rises ? 0 : 5
            node.renderingOrder = 1
            node.position = SCNVector3(window.frame.midX / Self.scale, window.frame.midY / Self.scale, depth)
            let small = marble.radius * 1.2 / max(window.frame.width, window.frame.height)
            let shrink = SCNAction.group([.scale(to: small, duration: Self.shrinkTime),
                                          .move(to: SCNVector3(marble.body.position.x, marble.body.position.y, depth), duration: Self.shrinkTime),
                                          .sequence([.wait(duration: Self.shrinkTime * 0.5), .fadeOut(duration: Self.shrinkTime * 0.5)])])
            shrink.timingMode = .easeIn
            node.runAction(.sequence([shrink, .removeFromParentNode()]))
            scene.rootNode.addChildNode(node)
            marble.ball.scale = SCNVector3(0.01, 0.01, 0.01)
            marble.ball.runAction(.sequence([.wait(duration: Self.shrinkTime * 0.35), .scale(to: 1, duration: Self.shrinkTime * 0.65)]))
        }
        scene.rootNode.runAction(.sequence([.wait(duration: Self.shrinkTime),
                                            .run { [weak self] _ in self?.letGo() }]))
    }

    /// Each marble leaves with a little speed of its own, so they do not fall and land as one.
    private func letGo() {
        for marble in marbles {
            marble.body.physicsBody?.velocity = SCNVector3(CGFloat.random(in: -2.5...2.5), .random(in: -4...7), 0)
        }
        scene.physicsWorld.speed = 1
    }

    // MARK: - The hand (main thread)

    var isHolding: Bool { lock.withLock { hold != nil } }

    /// The marble under a point of the panel, the nearest if two are.
    func marble(at point: CGPoint) -> Int? {
        let reach = MarbleMaterial.reachBelow(style)
        return lock.withLock { places }.enumerated()
            .map { (index: $0.offset, scale: $0.element.scale, centre: $0.element.centre) }
            .filter { Self.covers(point, centre: $0.centre, radius: marbles[$0.index].radius * $0.scale, reach: reach) }
            .map { (index: $0.index, scale: $0.scale, distance: hypot($0.centre.x - point.x, $0.centre.y - point.y)) }
            // The one in front, and of marbles, which are all as near, the closest to the point.
            .min { ($1.scale, $0.distance) < ($0.scale, $1.distance) }?.index
    }

    /// A sphere, and below its centre the stretch of a balloon's bottom (`reach`, in radii), as an ellipse; upright, as the shader draws it.
    // ponytail: upright only; a tossed balloon's stretch is not turned with it, so a tumbling one may miss a press on its tail.
    private static func covers(_ point: CGPoint, centre: CGPoint, radius: CGFloat, reach: CGFloat) -> Bool {
        let dx = point.x - centre.x, dy = point.y - centre.y
        let down = dy < 0 ? 1 + reach : 1
        return dx * dx + (dy / down) * (dy / down) <= radius * radius
    }

    func frame(of index: Int) -> CGRect {
        let (centre, scale) = lock.withLock { places[index] }, r = marbles[index].radius * scale
        return CGRect(x: centre.x - r, y: centre.y - r, width: r * 2, height: r * 2)
    }

    /// Where on the marble the pointer took hold, so it does not jump to its middle.
    private var grip = CGVector.zero

    /// With `turning`, `drag` turns the marble where it stands instead of moving it.
    func grab(_ index: Int, at point: CGPoint, turning isTurn: Bool = false) {
        lock.withLock {
            turning = isTurn ? Turn(pointer: point) : nil
            marbles[index].motion.isSpun = false
            let centre = places[index].centre
            grip = CGVector(dx: centre.x - point.x, dy: centre.y - point.y)
            hold = (index, centre)
            heldVelocity = SCNVector3Zero
        }
        // Nor does it bounce off what it is pressed against.
        let node = marbles[index].body
        edit { node.physicsBody?.restitution = 0 }
    }

    /// The marble stops just short of the walls: driven into one, it bounces off every frame.
    func drag(to point: CGPoint) {
        lock.withLock {
            guard let index = hold?.index else { return }
            let radius = marbles[index].radius * places[index].scale
            if let last = turning?.pointer {
                turning?.pending += MarbleGeometry.turn(from: last, to: point, centre: places[index].centre, radius: radius,
                                                        mode: style.facesViewer ? .dial : .trackball)
                turning?.pointer = point
                return
            }
            // Each wall leans from the glass, so a balloon needs more room from it than its radius (`MarbleLens.wallInset`).
            let across = lens.wallInset(of: radius, halfSpan: lens.middle.x) + 1
            let up = lens.wallInset(of: radius, halfSpan: lens.middle.y) + 1
            hold?.target = CGPoint(x: min(max(point.x + grip.dx, across), size.width - across),
                                   y: min(max(point.y + grip.dy, Self.floor + up), size.height - up))
        }
    }

    /// The marble keeps the speed it has, which is the throw, and tumbles with it; one that was turned keeps its spin.
    func release() {
        // Where it was held: the physics has stepped it once more by the time the edit below runs.
        let (held, v, turned, at) = lock.withLock { () -> (Int?, SCNVector3, Turn?, CGPoint) in
            let result = (hold?.index, heldVelocity, turning, hold.map { places[$0.index].centre } ?? .zero)
            hold = nil
            turning = nil
            return result
        }
        guard let index = held else { return }
        let node = marbles[index].body, speed = hypot(v.x, v.y), r = marbles[index].radius / Self.scale
        edit { [weak self] in
            guard let self, let body = node.physicsBody else { return }
            body.restitution = self.physics.bounce
            if let turned {
                // Here, with the spin: a frame in between would find it still and give it its grip back.
                self.lock.withLock { self.marbles[index].motion.isSpun = true }
                // A flick may end before a frame has seen its last movement: count that as one frame, at the view's 60 a second.
                var last = turned
                if last.pending != .zero { _ = last.add(last.pending, elapsed: 1.0 / 60) }
                // Slower than that it was let go of still, not flicked.
                return Self.setSpin(simd_length(last.spin) < Self.leastSpin ? .zero : last.spin, of: body)
            }
            self.game?.play.toss(index, from: at)
            guard speed > 1, !self.physics.rises else { return }
            body.angularVelocity = SCNVector4(-v.y / speed, v.x / speed, -0.4, min(speed / r, 14))
        }
    }

    // MARK: - SCNSceneRendererDelegate (render thread)

    func renderer(_ renderer: SCNSceneRenderer, didRenderScene scene: SCNScene, atTime time: TimeInterval) {
        onFirstFrame?()
        onFirstFrame = nil
    }

    func renderer(_ renderer: SCNSceneRenderer, didSimulatePhysicsAtTime time: TimeInterval) {
        guard !scene.isPaused else { return }
        let (changes, seen) = lock.withLock { () -> ([() -> Void], Int) in
            defer { edits = [] }
            return (edits, editCount)
        }
        for change in changes { change() }
        let elapsed = min(max(time - (lastFrame ?? time), 0), 1.0 / 20)
        // One section, so the turn is the held marble's even if the main thread grabs another in between. The movement
        // drained here is counted into the spin here too: a release after this section already has it.
        let input = lock.withLock { () -> FrameInput in
            var spin: SIMD3<Double>?
            if let pending = turning?.pending {
                spin = turning?.add(pending, elapsed: elapsed)
                turning?.pending = .zero
            }
            return FrameInput(hold: hold, marbles: self.marbles, glassPull: self.glassPull, wind: self.wind, inflation: self.inflation,
                              drifts: self.drifts, dock: dockTarget, style: self.style, turnedSpin: spin)
        }
        let held = input.hold, glassPull = input.glassPull, style = input.style, turnedSpin = input.turnedSpin
        let dockMoves = moveDock(to: input.dock, elapsed: elapsed)
        lastFrame = time
        let gravity = scene.physicsWorld.gravity
        // What the damping takes off a ball's speed each second, as a share of it.
        let drag = -log(1 - physics.damping)
        var places: [(centre: CGPoint, scale: CGFloat)] = [], moving = held != nil || dockMoves || input.wind != .zero || scene.physicsWorld.speed == 0
        for (index, marble) in input.marbles.enumerated() {
            guard let body = marble.body.physicsBody else { continue }
            // One asleep on the Dock would hang in the air as it goes.
            if dockMoves { body.setResting(false) }
            var place = marble.body.presentation.position
            var centre = CGPoint(x: place.x * Self.scale, y: place.y * Self.scale), depth = place.z * Self.scale
            if !CGRect(origin: .zero, size: size).contains(lens.seen(centre, at: depth)) || depth < -lens.distance * Self.farthest
                || depth > lens.distance * Self.nearest {
                // Squeezed or thrown through a wall: back inside it.
                centre = MarbleGeometry.start(frame: CGRect(origin: centre, size: .zero), radius: marble.radius, index: 0,
                                              in: CGRect(origin: .zero, size: size))
                depth = 0
                place = SCNVector3(centre.x / Self.scale, centre.y / Self.scale, 0)
                marble.body.position = place
                body.velocity = SCNVector3Zero
                body.resetTransform()
            }
            places.append((lens.seen(centre, at: depth), lens.scale(at: depth)))
            if let held, held.index == index {
                lock.withLock { heldVelocity = body.velocity }
                let target = lens.placed(held.target, at: depth)
                let a = MarbleGeometry.handAcceleration(
                    offset: CGVector(dx: target.x - centre.x, dy: target.y - centre.y),
                    velocity: CGVector(dx: body.velocity.x * Self.scale, dy: body.velocity.y * Self.scale))
                // The hand carries its weight too, or it sags.
                body.applyForce(SCNVector3((a.dx / Self.scale - gravity.x) * body.mass, (a.dy / Self.scale - gravity.y) * body.mass, 0), asImpulse: false)
            } else if abs(body.velocity.y) < 0.2, body.velocity.x != 0 {
                // Rolling costs a steady little, so a slow marble stops; SceneKit's own damping only ever halves it.
                let drag = min(Self.rollingDrag, abs(body.velocity.x) * 30)
                body.applyForce(SCNVector3(body.velocity.x > 0 ? -drag * body.mass : drag * body.mass, 0, 0), asImpulse: false)
            }
            let isHeld = held?.index == index
            if physics.rises {
                let height = input.inflation.height(of: index)
                var air = input.wind
                if height != nil, input.drifts {
                    air += BalloonGeometry.drift(of: index, at: time)
                    moving = true
                }
                if !isHeld {
                    BalloonFlight.fly(body, at: place, radius: marble.radius / Self.scale, height: height, wind: air, drag: drag, gravity: gravity,
                                      size: [size.width / Self.scale, size.height / Self.scale])
                }
                BalloonFlight.home(body, at: place)
            }
            // Nil when no turn was live at the drain: a release that came since sets the spin, and it comes after this frame.
            if isHeld, let turnedSpin { Self.setSpin(turnedSpin, of: body) }
            let isSpun = lock.withLock { () -> Bool in
                if abs(body.angularVelocity.w) < Self.leastSpin { marble.motion.isSpun = false }
                return marble.motion.isSpun
            }
            // With its grip, a spinning marble would run off along the floor, or stop dead.
            let isTurned = isSpun || (isHeld && turnedSpin != nil)
            let floorFriction = isTurned ? 0 : Self.friction
            if body.friction != floorFriction { body.friction = floorFriction }
            if glassPull > 0, floorFriction > 0 { roll(body, radius: marble.radius / Self.scale, grip: min(1, glassPull / 4)) }
            if hypot(hypot(body.velocity.x, body.velocity.y), body.velocity.z) > 0.06 || abs(body.angularVelocity.w) > 0.1 { moving = true }
            castShadow(of: marble, at: place)
            if physics.rises {
                if BalloonFlight.hang(&marble.motion.hang, of: body, isTurned: isTurned, gravity: gravity, elapsed: elapsed) { moving = true }
                Self.orient(marble.ball, in: marble.body, to: simd_quatf(vector: SIMD4<Float>(marble.motion.hang.vector)))
            } else {
                let spin = body.angularVelocity
                marble.motion.roll += Float(spin.z * spin.w * elapsed)
                Self.orient(marble.ball, in: marble.body, to: style.facesViewer ? simd_quatf(angle: marble.motion.roll, axis: [0, 0, 1]) : nil)
            }
        }
        lock.withLock { self.places = places }
        if stepGame(zip(input.marbles, places).enumerated().map { index, marble in
            GameMarble(centre: marble.1.centre, radius: marble.0.radius, isHeld: held?.index == index)
        }, elapsed: elapsed) { moving = true }
        guard !moving else { return stillSince = nil }
        // An edit drained this frame came after the step above, so the marbles have not yet felt it: the next frame decides.
        if !changes.isEmpty { return }
        // A marble at the top of a throw is still for a moment too.
        if let since = stillSince { if time - since > 0.5 { stillSince = nil; onRest?(seen) } } else { stillSince = time }
    }

    /// The body tumbles every way. With `turn` the ball in it takes that back and stands so to the viewer: a Full Face keeps its
    /// picture there but for the roll, and a balloon hangs. Without, it tumbles along.
    private static func orient(_ ball: SCNNode, in body: SCNNode, to turn: simd_quatf?) {
        ball.simdOrientation = turn.map { body.presentation.simdOrientation.inverse * $0 } ?? simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
    }

    private static func setSpin(_ spin: SIMD3<Double>, of body: SCNPhysicsBody) {
        let rate = simd_length(spin)
        body.angularVelocity = rate > 0.0001 ? SCNVector4(spin.x / rate, spin.y / rate, spin.z / rate, rate) : SCNVector4(0, 0, 1, 0)
    }

    /// Brings a marble's spin `grip` of the way to rolling on the glass. The physics knows only the edges, so
    /// without this a marble slides up and down a leaning screen.
    private func roll(_ body: SCNPhysicsBody, radius: CGFloat, grip: Double) {
        let now = body.angularVelocity
        var spin = SIMD3<Double>(now.x, now.y, now.z) * Double(now.w)
        let wanted = MarbleGeometry.glassRoll(velocity: [body.velocity.x, body.velocity.y], radius: radius)
        spin.x += (wanted.x - spin.x) * grip
        spin.y += (wanted.y - spin.y) * grip
        Self.setSpin(spin, of: body)
    }

    /// Wider and fainter the higher the marble is.
    private func castShadow(of marble: Marble, at place: SCNVector3) {
        // The balloons' floor is far below them.
        guard !physics.rises else { return }
        let r = marble.radius / Self.scale
        let centre = CGPoint(x: place.x * Self.scale, y: place.y * Self.scale)
        let ground = MarbleGeometry.shadowGround(floor: Self.floor, dock: dockPlace, centre: centre) / Self.scale
        let height = max(0, (place.y - r - ground) / (r * 4))
        marble.shadow.position = SCNVector3(place.x, ground, -4)
        marble.shadow.scale = SCNVector3(1 + height * 0.5, 1 + height * 0.5, 1)
        marble.shadow.opacity = scene.physicsWorld.speed == 0 ? 0 : max(0, 1 - height)
    }
}
