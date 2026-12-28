import AppKit
import SceneKit
import simd

/// One window as its marble needs it: its picture, name and screen frame.
struct MarbleWindow {
    let title: String
    let frame: NSRect
    let picture: CGImage
}

/// The transparent panel the marbles roll in: it covers one screen below its menu bar, floats over
/// other apps, and takes the mouse only while the pointer is on a marble.
final class MarbleOverlay: NSPanel {
    private let world: MarbleWorld
    private let marbleView: MarbleView
    private let area: CGRect
    private let dockShape = DockShape()
    private var dock: CGRect?
    /// Follows the pointer and the Dock. Polled: a window that ignores the mouse is told nothing about it, and
    /// nothing announces the Dock.
    private var pointerWatch: Timer?

    init(screen: NSScreen, windows: [MarbleWindow], style: MarbleStyle, marbleSize: MarbleSize, onDoubleClick: @escaping () -> Void) {
        // Down to the screen's very edge: the Dock, which draws over this panel, is a block in the scene.
        var area = screen.frame
        area.size.height = screen.visibleFrame.maxY - area.minY
        self.area = area
        world = MarbleWorld(size: area.size, windows: windows.map {
            MarbleWindow(title: $0.title, frame: $0.frame.offsetBy(dx: -area.minX, dy: -area.minY), picture: $0.picture)
        }, style: style, marbleSize: marbleSize)
        marbleView = MarbleView(world: world, size: area.size, onDoubleClick: onDoubleClick)
        super.init(contentRect: area, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .floating
        hidesOnDeactivate = false
        ignoresMouseEvents = true
        title = "NullPlayer — Marbles"
        contentView = marbleView
    }

    /// Goes up and drops the marbles; `onFirstFrame` runs once they are drawn, so the windows they
    /// stand for can go without a gap.
    func drop(shrinking: Bool, onFirstFrame: @escaping () -> Void) {
        world.onFirstFrame = { DispatchQueue.main.async(execute: onFirstFrame) }
        world.onRest = { [weak self] in 
            DispatchQueue.main.async {
                guard let self, self.marbleView.isRunning, !self.world.isHolding else { return }
                self.marbleView.isRunning = false
                #if DEBUG
                NSLog("Marble: at rest, rendering paused")
                #endif
            }
        }
        followDock()
        world.drop(shrinking: shrinking)
        orderFrontRegardless()
        marbleView.isRunning = true
        let watch = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            self?.followPointer()
            self?.followDock()
        }
        RunLoop.main.add(watch, forMode: .common)
        pointerWatch = watch
    }

    func setStyle(_ style: MarbleStyle) { world.setStyle(style) }

    func setMarbleSize(_ marbleSize: MarbleSize) {
        world.setMarbleSize(marbleSize)
        marbleView.isRunning = true
    }

    /// Gravity as the screen has it, in g: (0, -1, 0) for an upright one.
    func setGravity(_ gravity: SIMD3<Double>) {
        world.setGravity(gravity)
        marbleView.isRunning = true
    }

    /// Fades out and goes.
    func dismiss() {
        pointerWatch?.invalidate()
        pointerWatch = nil
        ignoresMouseEvents = true
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.25
            animator().alphaValue = 0
        }, completionHandler: { [self] in
            marbleView.isRunning = false
            orderOut(nil)
        })
    }

    private func followDock() {
        let now = dockShape.frame.flatMap { MarbleGeometry.dockBlock($0, in: area) }
        guard now != dock else { return }
        dock = now
        world.setDock(now)
        #if DEBUG
        NSLog("Marble: Dock %@", now.map { NSStringFromRect($0) } ?? "not here")
        #endif
        marbleView.isRunning = true
    }

    private func followPointer() {
        let pointer = convertPoint(fromScreen: NSEvent.mouseLocation)
        let ignores = !world.isHolding && world.marble(at: pointer) == nil
        if ignoresMouseEvents != ignores { ignoresMouseEvents = ignores }
    }
}

/// Draws the world and turns presses into grabs.
private final class MarbleView: SCNView {
    private let world: MarbleWorld
    private let onDoubleClick: () -> Void
    private lazy var marbleButtons = world.titles.indices.map { MarbleButton(index: $0, world: world, view: self, press: onDoubleClick) }

    init(world: MarbleWorld, size: CGSize, onDoubleClick: @escaping () -> Void) {
        self.world = world
        self.onDoubleClick = onDoubleClick
        super.init(frame: NSRect(origin: .zero, size: size), options: nil)
        backgroundColor = .clear
        antialiasingMode = .multisampling4X
        preferredFramesPerSecond = 60
        scene = world.scene
        pointOfView = world.camera
        delegate = world
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// `isPlaying` alone does not stop the drawing: anything the world writes into its scene brings another frame.
    /// A paused scene is still, and the world leaves it alone.
    var isRunning = false {
        didSet {
            scene?.isPaused = !isRunning
            isPlaying = isRunning
        }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let marble = world.marble(at: point) else { return }
        if event.clickCount == 2 { return onDoubleClick() }
        world.grab(marble, at: point)
        isRunning = true
        NSCursor.closedHand.push()
    }

    override func mouseDragged(with event: NSEvent) { world.drag(to: convert(event.locationInWindow, from: nil)) }

    override func mouseUp(with event: NSEvent) {
        guard world.isHolding else { return }
        world.release()
        NSCursor.pop()
    }

    override func accessibilityChildren() -> [Any]? { marbleButtons }
}

/// A marble to VoiceOver: a button named after its window, whose press brings the windows back.
private final class MarbleButton: NSAccessibilityElement {
    private let index: Int
    private let world: MarbleWorld
    private weak var view: NSView?
    private let press: () -> Void

    init(index: Int, world: MarbleWorld, view: NSView, press: @escaping () -> Void) {
        self.index = index
        self.world = world
        self.view = view
        self.press = press
        super.init()
        setAccessibilityRole(.button)
        setAccessibilityLabel("\(world.titles[index]) marble")
        setAccessibilityHelp("Brings the windows back")
        setAccessibilityParent(view)
    }

    override func accessibilityFrame() -> NSRect {
        guard let view, let window = view.window else { return .zero }
        return window.convertToScreen(view.convert(world.frame(of: index), to: nil))
    }

    override func accessibilityPerformPress() -> Bool {
        press()
        return true
    }
}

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
    private static let shrinkTime: TimeInterval = 0.25
    /// Room under the marbles for their shadows, in points.
    private static let floor: CGFloat = 2
    /// The Dock's block slides at the Dock's own pace, in points a second: about 87 points in 0.23 s, measured.
    private static let dockSpeed: CGFloat = 380

    private struct Marble {
        let title: String
        var radius: CGFloat
        let art: CGImage
        let body: SCNNode
        let ball: SCNNode
        let shadow: SCNNode
    }

    let scene = SCNScene()
    let camera = SCNNode()
    var titles: [String] { marbles.map(\.title) }
    /// Both are called on the render thread.
    var onFirstFrame: (() -> Void)?
    var onRest: (() -> Void)?

    private let size: CGSize
    private var marbles: [Marble] = []
    private let windows: [MarbleWindow]
    private let lock = NSLock()
    private var centres: [CGPoint] = []
    private var hold: (index: Int, target: CGPoint)?
    /// The held marble's, kept here because a body's `velocity` is current only in the physics callback.
    private var heldVelocity = SCNVector3Zero
    /// How hard gravity presses the marbles onto the glass, in g: 0 for an upright screen.
    private var glassPull = 0.0
    /// Where the Dock is, and the block that is moving there.
    private var dockTarget: CGRect?
    private var dockPlace: CGRect?
    private let dockNode = SCNNode()
    private var lastFrame: TimeInterval?
    private var stillSince: TimeInterval?

    init(size: CGSize, windows: [MarbleWindow], style: MarbleStyle, marbleSize: MarbleSize = .medium) {
        self.size = size
        self.windows = windows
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
            addMarble(window, radius: radius, at: start, style: style)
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
        let body = SCNPhysicsBody(type: .dynamic, shape: SCNPhysicsShape(geometry: SCNSphere(radius: r)))
        body.mass = r * r * r * 10
        body.restitution = Self.bounce
        body.friction = Self.friction
        body.rollingFriction = 0
        body.damping = 0.05
        body.angularDamping = 0.3
        // They roll in one plane, so none is ever hidden behind another.
        body.velocityFactor = SCNVector3(1, 1, 0)
        body.continuousCollisionDetectionThreshold = r / 2
        return body
    }

    private func addMarble(_ window: MarbleWindow, radius: CGFloat, at start: CGPoint, style: MarbleStyle) {
        let r = radius / Self.scale
        let node = SCNNode()
        node.position = SCNVector3(start.x / Self.scale, start.y / Self.scale, 0)
        let sphere = SCNSphere(radius: r)
        let body = Self.makeBody(r)
        body.angularVelocity = SCNVector4(CGFloat.random(in: -1...1), CGFloat.random(in: -1...1), 0.3, .random(in: 0.2...0.6))
        node.physicsBody = body

        sphere.segmentCount = 96
        let art = MarbleMaterial.squareArt(window.picture)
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
        marbles.append(Marble(title: window.title, radius: radius, art: art, body: node, ball: ball, shadow: shadow))
    }

    func setStyle(_ style: MarbleStyle) {
        for marble in marbles { marble.ball.geometry?.materials = [MarbleMaterial.make(style, art: marble.art)] }
    }

    /// Resizes the marbles where they are, each still standing where it stood.
    func setMarbleSize(_ marbleSize: MarbleSize) {
        for index in marbles.indices {
            let marble = marbles[index]
            let radius = MarbleGeometry.radius(forWindow: windows[index].frame.size, marbleSize)
            let r = radius / Self.scale, ratio = radius / marble.radius
            let sphere = marble.ball.geometry as? SCNSphere, patch = marble.shadow.geometry as? SCNPlane
            sphere?.radius = r
            patch?.width *= ratio
            patch?.height *= ratio
            var place = marble.body.presentation.position
            place.y += r - marble.radius / Self.scale
            marble.body.position = place
            marble.body.physicsBody = Self.makeBody(r)
            lock.withLock { marbles[index].radius = radius }
        }
    }

    func setGravity(_ gravity: SIMD3<Double>) {
        scene.physicsWorld.gravity = SCNVector3(-Self.gravity * gravity.x, -Self.gravity * gravity.y, 0)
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

    func grab(_ index: Int, at point: CGPoint) {
        lock.withLock {
            grip = CGVector(dx: centres[index].x - point.x, dy: centres[index].y - point.y)
            hold = (index, centres[index])
            heldVelocity = SCNVector3Zero
        }
        // Nor does it bounce off what it is pressed against.
        marbles[index].body.physicsBody?.restitution = 0
    }

    /// The marble stops just short of the walls: driven into one, it bounces off every frame.
    func drag(to point: CGPoint) {
        lock.withLock {
            guard let index = hold?.index else { return }
            let r = marbles[index].radius + 1
            hold?.target = CGPoint(x: min(max(point.x + grip.dx, r), size.width - r),
                                   y: min(max(point.y + grip.dy, Self.floor + r), size.height - r))
        }
    }

    /// The marble keeps the speed it has, which is the throw, and tumbles with it.
    func release() {
        let (held, v) = lock.withLock { () -> (Int?, SCNVector3) in
            defer { hold = nil }
            return (hold?.index, heldVelocity)
        }
        guard let index = held, let body = marbles[index].body.physicsBody else { return }
        body.restitution = Self.bounce
        let speed = hypot(v.x, v.y)
        guard speed > 1 else { return }
        body.angularVelocity = SCNVector4(-v.y / speed, v.x / speed, -0.4, min(speed / (marbles[index].radius / Self.scale), 14))
    }

    // MARK: - SCNSceneRendererDelegate (render thread)

    func renderer(_ renderer: SCNSceneRenderer, didRenderScene scene: SCNScene, atTime time: TimeInterval) {
        onFirstFrame?()
        onFirstFrame = nil
    }

    func renderer(_ renderer: SCNSceneRenderer, didSimulatePhysicsAtTime time: TimeInterval) {
        guard !scene.isPaused else { return }
        let (held, marbles, glassPull, dock) = lock.withLock { (hold, self.marbles, self.glassPull, dockTarget) }
        let dockMoves = moveDock(to: dock, elapsed: min(max(time - (lastFrame ?? time), 0), 1.0 / 20))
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
            if glassPull > 0 { roll(body, radius: marble.radius / Self.scale, grip: min(1, glassPull / 4)) }
            if hypot(body.velocity.x, body.velocity.y) > 0.06 || abs(body.angularVelocity.w) > 0.1 { moving = true }
            castShadow(of: marble, at: place)
        }
        lock.withLock { centres = places }
        guard !moving else { return stillSince = nil }
        // A marble at the top of a throw is still for a moment too.
        if let since = stillSince { if time - since > 0.5 { stillSince = nil; onRest?() } } else { stillSince = time }
    }

    /// Brings a marble's spin `grip` of the way to rolling on the glass. The physics knows only the edges, so
    /// without this a marble slides up and down a leaning screen.
    private func roll(_ body: SCNPhysicsBody, radius: CGFloat, grip: Double) {
        let now = body.angularVelocity
        var spin = SIMD3<Double>(now.x, now.y, now.z) * Double(now.w)
        let wanted = MarbleGeometry.glassRoll(velocity: [body.velocity.x, body.velocity.y], radius: radius)
        spin.x += (wanted.x - spin.x) * grip
        spin.y += (wanted.y - spin.y) * grip
        let rate = simd_length(spin)
        body.angularVelocity = rate > 0.0001 ? SCNVector4(spin.x / rate, spin.y / rate, spin.z / rate, rate) : SCNVector4(0, 0, 1, 0)
    }

    /// Wider and fainter the higher the marble is.
    private func castShadow(of marble: Marble, at place: SCNVector3) {
        let r = marble.radius / Self.scale
        var ground = Self.floor / Self.scale
        if let dockPlace, dockPlace.minX / Self.scale < place.x, place.x < dockPlace.maxX / Self.scale { ground = max(ground, dockPlace.maxY / Self.scale) }
        let height = max(0, (place.y - r - ground) / (r * 4))
        marble.shadow.position = SCNVector3(place.x, ground, -4)
        marble.shadow.scale = SCNVector3(1 + height * 0.5, 1 + height * 0.5, 1)
        marble.shadow.opacity = scene.physicsWorld.speed == 0 ? 0 : max(0, 1 - height)
    }
}
