import AppKit
import SceneKit
import simd

/// The scene and its physics. SceneKit calls the delegate on its render thread; what the main thread
/// shares with it — the hold and the marbles' last places — is behind `lock`.
final class MarbleWorld: NSObject, SCNSceneRendererDelegate {
    /// Points to a scene unit: Bullet, SceneKit's physics, is made for bodies about a unit across.
    private static let scale: CGFloat = 100
    /// Six times what a unit-a-metre world has: a small thing falls many times its own size in a blink.
    private static let gravity: CGFloat = -60
    /// SceneKit multiplies the two surfaces' values: glass on glass keeps 0.86 of its speed, on the floor 0.56.
    private static let bounce: CGFloat = 0.93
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

    let scene = SCNScene()
    let camera = SCNNode()
    var titles: [String] { marbles.map(\.title) }
    /// Both are called on the render thread; `onRest` with the `changeCount` the marbles came to rest after.
    var onFirstFrame: (() -> Void)?
    var onRest: ((Int) -> Void)?

    private let size: CGSize
    private var marbles: [Marble] = []
    private var style: MarbleStyle
    private let windows: [MarbleWindow]
    private let lock = NSLock()
    private var centres: [CGPoint] = []
    private var hold: (index: Int, target: CGPoint)?
    /// Set only while there is a `hold`.
    private var turning: Turn?
    /// The held marble's, kept here because a body's `velocity` is current only in the physics callback.
    private var heldVelocity = SCNVector3Zero
    /// How hard gravity presses the marbles onto the glass, in g: 0 for an upright screen.
    private var glassPull = 0.0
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

    init(size: CGSize, windows: [MarbleWindow], style: MarbleStyle, marbleSize: MarbleSize = .medium) {
        self.size = size
        self.windows = windows
        self.style = style
        super.init()
        scene.background.contents = NSColor.clear
        scene.lightingEnvironment.contents = MarbleMaterial.studio
        scene.lightingEnvironment.intensity = 1.5
        scene.physicsWorld.gravity = SCNVector3(0, Self.gravity, 0)
        // Finer than a frame, for bounces this quick.
        scene.physicsWorld.timeStep = 1.0 / 240
        // Held until the windows have shrunk (`letGo`).
        scene.physicsWorld.speed = 0

        let lens = SCNCamera()
        lens.usesOrthographicProjection = true
        lens.orthographicScale = Double(size.height / 2 / Self.scale)
        lens.projectionDirection = .vertical
        lens.zFar = 100
        camera.camera = lens
        camera.position = SCNVector3(size.width / 2 / Self.scale, size.height / 2 / Self.scale, 20)
        scene.rootNode.addChildNode(camera)

        addWalls()
        let bounds = CGRect(origin: .zero, size: size)
        for (index, window) in windows.enumerated() {
            let radius = MarbleGeometry.radius(forWindow: window.frame.size, marbleSize)
            let start = MarbleGeometry.start(frame: window.frame, radius: radius, index: index, in: bounds)
            addMarble(window, radius: radius, at: start)
            centres.append(start)
        }
    }

    // MARK: - Building

    /// Four thick boxes just outside the panel: a thin plane lets a hard throw through.
    private func addWalls() {
        let width = size.width / Self.scale, height = size.height / Self.scale, floor = Self.floor / Self.scale
        let thick: CGFloat = 6
        func wall(_ w: CGFloat, _ h: CGFloat, _ x: CGFloat, _ y: CGFloat) {
            let node = SCNNode()
            node.position = SCNVector3(x, y, 0)
            let box = SCNBox(width: w, height: h, length: 8, chamferRadius: 0)
            let body = SCNPhysicsBody(type: .static, shape: SCNPhysicsShape(geometry: box))
            body.restitution = Self.wallBounce
            body.friction = Self.friction
            node.physicsBody = body
            scene.rootNode.addChildNode(node)
        }
        wall(width + thick * 2, thick, width / 2, floor - thick / 2)
        wall(width + thick * 2, thick, width / 2, height + thick / 2)
        wall(thick, height + thick * 2, -thick / 2, height / 2)
        wall(thick, height + thick * 2, width + thick / 2, height / 2)
    }

    /// Where the Dock is now, nil for none on this screen.
    func setDock(_ block: CGRect?) {
        lock.withLock { dockTarget = block }
        edit {}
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

    private static func makeBody(_ r: CGFloat) -> SCNPhysicsBody {
        // No continuous collision detection: past its threshold Bullet eats the bounce (see marble-mode skill).
        let body = SCNPhysicsBody(type: .dynamic, shape: SCNPhysicsShape(geometry: SCNSphere(radius: r)))
        body.mass = r * r * r * 10
        body.restitution = Self.bounce
        body.friction = Self.friction
        body.rollingFriction = 0
        body.damping = 0.05
        body.angularDamping = 0.3
        // They roll in one plane, so none is ever hidden behind another.
        body.velocityFactor = SCNVector3(1, 1, 0)
        return body
    }

    private func addMarble(_ window: MarbleWindow, radius: CGFloat, at start: CGPoint) {
        let r = radius / Self.scale
        let node = SCNNode()
        node.position = SCNVector3(start.x / Self.scale, start.y / Self.scale, 0)
        let sphere = SCNSphere(radius: r)
        let body = Self.makeBody(r)
        body.angularVelocity = SCNVector4(CGFloat.random(in: -1...1), CGFloat.random(in: -1...1), 0.3, .random(in: 0.2...0.6))
        node.physicsBody = body

        sphere.segmentCount = 96
        let art = MarbleMaterial.picture(MarbleMaterial.squareArt(window.picture, for: style))
        sphere.materials = [MarbleMaterial.make(style, art: art)]
        let ball = SCNNode(geometry: sphere)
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
        // Resting marbles have to turn to the viewer, or back.
        edit {}
        for marble in marbles {
            marble.art.contents = MarbleMaterial.squareArt(marble.picture, for: style)
            marble.ball.geometry?.materials = [MarbleMaterial.make(style, art: marble.art)]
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

    /// Changes made so far, for telling a rest report from a change that came after it.
    var changeCount: Int { lock.withLock { editCount } }

    /// Resizes the marbles where they are, each still standing where it stood.
    func setMarbleSize(_ marbleSize: MarbleSize) {
        for index in marbles.indices {
            let marble = marbles[index]
            let radius = MarbleGeometry.radius(forWindow: windows[index].frame.size, marbleSize)
            let r = radius / Self.scale, ratio = radius / marble.radius
            edit {
                let sphere = marble.ball.geometry as? SCNSphere, patch = marble.shadow.geometry as? SCNPlane
                sphere?.radius = r
                patch?.width *= ratio
                patch?.height *= ratio
                var place = marble.body.presentation.position
                place.y += r - marble.radius / Self.scale
                marble.body.position = place
                marble.body.physicsBody = Self.makeBody(r)
            }
            lock.withLock { marbles[index].radius = radius }
        }
    }

    func setGravity(_ gravity: SIMD3<Double>) {
        let vector = SCNVector3(-Self.gravity * gravity.x, -Self.gravity * gravity.y, 0)
        edit { [scene] in scene.physicsWorld.gravity = vector }
        lock.withLock { glassPull = max(0, -gravity.z) }
    }

    /// Lets go. With `shrinking`, each window's picture first shrinks into its marble.
    func drop(shrinking: Bool) {
        guard shrinking else { return letGo() }
        for (marble, window) in zip(marbles, windows) {
            let plane = SCNPlane(width: window.frame.width / Self.scale, height: window.frame.height / Self.scale)
            let sheet = SCNMaterial()
            sheet.lightingModel = .constant
            sheet.diffuse.contents = window.picture
            plane.materials = [sheet]
            let node = SCNNode(geometry: plane)
            node.position = SCNVector3(window.frame.midX / Self.scale, window.frame.midY / Self.scale, 5)
            let small = marble.radius * 1.2 / max(window.frame.width, window.frame.height)
            let shrink = SCNAction.group([.scale(to: small, duration: Self.shrinkTime),
                                          .move(to: SCNVector3(marble.body.position.x, marble.body.position.y, 5), duration: Self.shrinkTime),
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
        lock.withLock { centres }.enumerated()
            .map { (index: $0.offset, distance: hypot($0.element.x - point.x, $0.element.y - point.y)) }
            .filter { $0.distance <= marbles[$0.index].radius }
            .min { $0.distance < $1.distance }?.index
    }

    func frame(of index: Int) -> CGRect {
        let centre = lock.withLock { centres[index] }, r = marbles[index].radius
        return CGRect(x: centre.x - r, y: centre.y - r, width: r * 2, height: r * 2)
    }

    /// Where on the marble the pointer took hold, so it does not jump to its middle.
    private var grip = CGVector.zero

    /// With `turning`, `drag` turns the marble where it stands instead of moving it.
    func grab(_ index: Int, at point: CGPoint, turning isTurn: Bool = false) {
        lock.withLock {
            turning = isTurn ? Turn(pointer: point) : nil
            marbles[index].motion.isSpun = false
            grip = CGVector(dx: centres[index].x - point.x, dy: centres[index].y - point.y)
            hold = (index, centres[index])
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
            if let last = turning?.pointer {
                turning?.pending += MarbleGeometry.turn(from: last, to: point, centre: centres[index], radius: marbles[index].radius,
                                                        mode: style.facesViewer ? .dial : .trackball)
                turning?.pointer = point
                return
            }
            let r = marbles[index].radius + 1
            hold?.target = CGPoint(x: min(max(point.x + grip.dx, r), size.width - r),
                                   y: min(max(point.y + grip.dy, Self.floor + r), size.height - r))
        }
    }

    /// The marble keeps the speed it has, which is the throw, and tumbles with it; one that was turned keeps its spin.
    func release() {
        let (held, v, turned) = lock.withLock { () -> (Int?, SCNVector3, Turn?) in
            defer {
                hold = nil
                turning = nil
            }
            return (hold?.index, heldVelocity, turning)
        }
        guard let index = held else { return }
        let node = marbles[index].body, speed = hypot(v.x, v.y), r = marbles[index].radius / Self.scale
        edit { [weak self] in
            guard let self, let body = node.physicsBody else { return }
            body.restitution = Self.bounce
            if let turned {
                // Here, with the spin: a frame in between would find it still and give it its grip back.
                self.lock.withLock { self.marbles[index].motion.isSpun = true }
                // A flick may end before a frame has seen its last movement: count that as one frame, at the view's 60 a second.
                var last = turned
                if last.pending != .zero { _ = last.add(last.pending, elapsed: 1.0 / 60) }
                // Slower than that it was let go of still, not flicked.
                return Self.setSpin(simd_length(last.spin) < Self.leastSpin ? .zero : last.spin, of: body)
            }
            guard speed > 1 else { return }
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
        let (held, marbles, glassPull, dock, style, turnedSpin) = lock.withLock { () -> ((index: Int, target: CGPoint)?, [Marble], Double, CGRect?, MarbleStyle, SIMD3<Double>?) in
            var spin: SIMD3<Double>?
            if let pending = turning?.pending {
                spin = turning?.add(pending, elapsed: elapsed)
                turning?.pending = .zero
            }
            return (hold, self.marbles, self.glassPull, dockTarget, self.style, spin)
        }
        let dockMoves = moveDock(to: dock, elapsed: elapsed)
        lastFrame = time
        let gravity = scene.physicsWorld.gravity
        var places: [CGPoint] = [], moving = held != nil || dockMoves || scene.physicsWorld.speed == 0
        for (index, marble) in marbles.enumerated() {
            guard let body = marble.body.physicsBody else { continue }
            // One asleep on the Dock would hang in the air as it goes.
            if dockMoves { body.setResting(false) }
            var place = marble.body.presentation.position
            var centre = CGPoint(x: place.x * Self.scale, y: place.y * Self.scale)
            if !CGRect(origin: .zero, size: size).contains(centre) {
                // Squeezed or thrown through a wall: back inside it.
                centre = MarbleGeometry.start(frame: CGRect(origin: centre, size: .zero), radius: marble.radius, index: 0,
                                              in: CGRect(origin: .zero, size: size))
                place = SCNVector3(centre.x / Self.scale, centre.y / Self.scale, 0)
                marble.body.position = place
                body.velocity = SCNVector3Zero
                body.resetTransform()
            }
            places.append(centre)
            if let held, held.index == index {
                lock.withLock { heldVelocity = body.velocity }
                let a = MarbleGeometry.handAcceleration(
                    offset: CGVector(dx: held.target.x - centre.x, dy: held.target.y - centre.y),
                    velocity: CGVector(dx: body.velocity.x * Self.scale, dy: body.velocity.y * Self.scale))
                // The hand carries its weight too, or it sags.
                body.applyForce(SCNVector3((a.dx / Self.scale - gravity.x) * body.mass, (a.dy / Self.scale - gravity.y) * body.mass, 0), asImpulse: false)
            } else if abs(body.velocity.y) < 0.2, body.velocity.x != 0 {
                // Rolling costs a steady little, so a slow marble stops; SceneKit's own damping only ever halves it.
                let drag = min(Self.rollingDrag, abs(body.velocity.x) * 30)
                body.applyForce(SCNVector3(body.velocity.x > 0 ? -drag * body.mass : drag * body.mass, 0, 0), asImpulse: false)
            }
            let isHeld = held?.index == index
            // Nil when no turn was live at the drain: a release that came since sets the spin, and it comes after this frame.
            if isHeld, let turnedSpin { Self.setSpin(turnedSpin, of: body) }
            let isSpun = lock.withLock { () -> Bool in
                if abs(body.angularVelocity.w) < Self.leastSpin { marble.motion.isSpun = false }
                return marble.motion.isSpun
            }
            // With its grip, a spinning marble would run off along the floor, or stop dead.
            let floorFriction = isSpun || (isHeld && turnedSpin != nil) ? 0 : Self.friction
            if body.friction != floorFriction { body.friction = floorFriction }
            if glassPull > 0, floorFriction > 0 { roll(body, radius: marble.radius / Self.scale, grip: min(1, glassPull / 4)) }
            if hypot(body.velocity.x, body.velocity.y) > 0.06 || abs(body.angularVelocity.w) > 0.1 { moving = true }
            castShadow(of: marble, at: place)
            let spin = body.angularVelocity
            marble.motion.roll += Float(spin.z * spin.w * elapsed)
            Self.orient(marble.ball, in: marble.body, roll: marble.motion.roll, facesViewer: style.facesViewer)
        }
        lock.withLock { centres = places }
        guard !moving else { return stillSince = nil }
        // An edit drained this frame came after the step above, so the marbles have not yet felt it: the next frame decides.
        if !changes.isEmpty { return }
        // A marble at the top of a throw is still for a moment too.
        if let since = stillSince { if time - since > 0.5 { stillSince = nil; onRest?(seen) } } else { stillSince = time }
    }

    /// The body tumbles every way; the ball in it takes that back, but for the roll. A Full Face keeps its picture to the viewer.
    private static func orient(_ ball: SCNNode, in body: SCNNode, roll: Float, facesViewer: Bool) {
        ball.simdOrientation = facesViewer
            ? body.presentation.simdOrientation.inverse * simd_quatf(angle: roll, axis: [0, 0, 1])
            : simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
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
        let r = marble.radius / Self.scale
        let centre = CGPoint(x: place.x * Self.scale, y: place.y * Self.scale)
        let ground = MarbleGeometry.shadowGround(floor: Self.floor, dock: dockPlace, centre: centre) / Self.scale
        let height = max(0, (place.y - r - ground) / (r * 4))
        marble.shadow.position = SCNVector3(place.x, ground, -4)
        marble.shadow.scale = SCNVector3(1 + height * 0.5, 1 + height * 0.5, 1)
        marble.shadow.opacity = scene.physicsWorld.speed == 0 ? 0 : max(0, 1 - height)
    }
}
