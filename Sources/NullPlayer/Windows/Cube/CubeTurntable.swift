import AppKit
import simd

/// What a cube window does as its cube turns. The turntable owns the motion; the host owns what is
/// on the faces.
protocol CubeTurntableHost: AnyObject {
    var window: NSWindow? { get }
    /// How far the scene is shrunk to fit the window as it is now turned (`CubeGeometry.sceneScale`).
    var sceneScale: CGFloat { get }
    /// The host's own Idle Rotation setting.
    var idleRotation: CubeIdleRotation { get }
    /// Once, as a turn begins, before its first motion: the faces' last pictures go up.
    func turntableWillTurn()
    /// The motion has just become a turn: every live view is hidden from now on.
    func turntableDidStartTurning()
    /// The cube moved: place it again.
    func turntableDidMove()
    /// A frame of a turn, 60 a second for as long as the cube turns, moving or held still: what plays
    /// on the faces while the live views are hidden (an engine's readback) is drawn here, not on a move.
    func turntableDrawFrame()
    /// A snap has settled on `front`, the face that was in front before it being `old`.
    func turntableDidSettle(from old: CubeFace)
}

/// Turning a cube by hand and on its own: drag, momentum, snap to a face, ⌘-arrow quarter turns and
/// Idle Rotation. Both cubes use it — cPro-Cube (`CubeWindowController`) and the Viz Cube
/// (`VizCubeWindowController`).
final class CubeTurntable {
    /// The hover hint on every face of either cube.
    static let moveTooltip = "⌘-drag to move the cube"

    weak var host: CubeTurntableHost?
    var geometry: CubeGeometry
    /// The face snapped forward. Changes only when a snap settles.
    private(set) var front: CubeFace

    private enum Motion {
        case idle
        /// Pressed but not moved yet: still a click (a cPro tab is both), not a turn.
        case pressed(at: NSPoint, time: CFTimeInterval)
        /// ⌘-dragging the window.
        case moving(startMouse: NSPoint, startOrigin: NSPoint)
        /// Turning by hand.
        case turning(last: NSPoint)
        /// Moving on its own, on this frame timer (`animate`).
        case animating(Animation, Timer)

        enum Animation {
            /// Spinning on after a release.
            case spin
            /// Easing to a face.
            case snap
            /// Turning slowly while nobody uses the machine (Idle Rotation).
            case drift
        }

        var timer: Timer? {
            if case .animating(_, let timer) = self { return timer }
            return nil
        }

        var isTurning: Bool {
            switch self {
            case .turning, .animating: return true
            case .idle, .pressed, .moving: return false
            }
        }
    }
    /// A timer left behind by a change of motion stops with it, and the frames run while it turns.
    private var motion = Motion.idle {
        didSet {
            if oldValue.timer !== motion.timer { oldValue.timer?.invalidate() }
            if oldValue.isTurning != motion.isTurning { setFramesRunning(motion.isTurning) }
        }
    }
    /// The cube is turning, by hand or on its own: every live view is hidden.
    var isTurning: Bool { motion.isTurning }
    /// Calls `turntableDrawFrame` while the cube turns.
    private var frameTimer: Timer?
    /// The hand's turn rate as an angular velocity (axis × radians a second), and when it last moved:
    /// a release while it is still moving lets the cube spin on.
    private var spinVelocity = SIMD3<Double>(0, 0, 0)
    private var lastTurnTime: CFTimeInterval = 0
    /// Watches for the machine going idle while Idle Rotation is on.
    private var idleWatch: Timer?

    init(front: CubeFace) {
        self.front = front
        geometry = CubeGeometry(size: CubeSize(edge: 400), front: front)
    }

    /// Everything stops: the window is going away.
    func stop() {
        idleWatch?.invalidate()
        idleWatch = nil
        motion = .idle
    }

    // MARK: - Gestures

    func beginGesture(at point: NSPoint, moving: Bool) {
        // A press on a spinning or snapping cube catches it.
        if motion.timer != nil { return startTurning(at: point, since: CACurrentMediaTime()) }
        if moving, let window = host?.window {
            motion = .moving(startMouse: NSEvent.mouseLocation, startOrigin: window.frame.origin)
        } else {
            motion = .pressed(at: point, time: CACurrentMediaTime())
        }
    }

    /// The pointer has moved far enough for a press to be a turn: hide the live views and turn.
    /// `time` is when the pointer was at `point`, so the first momentum sample divides the travel
    /// since the press by the time since the press.
    private func startTurning(at point: NSPoint, since time: CFTimeInterval) {
        willTurn()
        motion = .turning(last: point)
        spinVelocity = [0, 0, 0]
        lastTurnTime = time
        host?.turntableDidStartTurning()
        host?.turntableDidMove()
        host?.turntableDrawFrame()
    }

    private func setFramesRunning(_ running: Bool) {
        frameTimer?.invalidate()
        frameTimer = nil
        guard running else { return }
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.host?.turntableDrawFrame() }
        RunLoop.main.add(timer, forMode: .common)
        frameTimer = timer
    }

    /// Once a turn, before the motion that makes it one.
    private func willTurn() {
        guard !isTurning else { return }
        host?.turntableWillTurn()
    }

    func dragGesture(to point: NSPoint) {
        switch motion {
        case .idle, .animating: return
        case .pressed(let start, let time):
            guard hypot(point.x - start.x, point.y - start.y) >= 3 else { return }
            startTurning(at: start, since: time)
            dragGesture(to: point)
        case .moving(let startMouse, let startOrigin):
            let mouse = NSEvent.mouseLocation
            host?.window?.setFrameOrigin(NSPoint(x: startOrigin.x + mouse.x - startMouse.x,
                                                 y: startOrigin.y + mouse.y - startMouse.y))
        case .turning(let last):
            let face = geometry.size.faceSize(front)
            let scale = host?.sceneScale ?? 1
            let turn = CubeGeometry.trackballTurn(delta: CGVector(dx: point.x - last.x, dy: point.y - last.y),
                                                  radius: min(face.width, face.height) / 2 * scale)
            geometry.orientation = simd_normalize(turn * geometry.orientation)
            let now = CACurrentMediaTime()
            // A sample after a pause starts a fresh velocity: the one from before the pause has expired.
            if now - lastTurnTime >= Self.stillAfter { spinVelocity = [0, 0, 0] }
            if now > lastTurnTime, turn.angle > 0 {
                spinVelocity = 0.5 * spinVelocity + 0.5 * turn.axis * turn.angle / (now - lastTurnTime)
            }
            lastTurnTime = now
            motion = .turning(last: point)
            host?.turntableDidMove()
        }
    }

    func endGesture() {
        switch motion {
        case .turning:
            // A hand that stopped before letting go has no spin left in it.
            let isMoving = CACurrentMediaTime() - lastTurnTime < Self.stillAfter
            if isMoving, simd_length(spinVelocity) > Self.spinStopRate { return spin() }
            snap(to: CubeGeometry.snapped(geometry.orientation))
        case .pressed, .moving: motion = .idle
        case .idle, .animating: return
        }
    }

    /// The window into the middle of the screen it is on: the cube turns about its centre, not
    /// `center()`'s upper third. Where a cube opens, and the menus' **Center on Screen**.
    func centreWindowOnScreen() {
        guard let window = host?.window, let screen = window.screen ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        window.setFrame(geometry.windowFrame(around: NSPoint(x: visible.midX, y: visible.midY), visible: visible,
                                             minimumFace: geometry.size.faceSize(front)), display: true)
    }

    /// UI Size's edge, fitted to `screen` (the main screen while a cube has no window yet). Both cubes size
    /// through this, so the screen rule is one rule.
    static func uiSizeEdge(on screen: NSScreen?) -> CGFloat {
        CubeGeometry.fittedEdge(CubeSize.edge(uiScale: WindowManager.shared.uiScaleLevel.scaleFactor),
                                visible: (screen ?? NSScreen.main)?.visibleFrame)
    }

    /// Both cubes onto `size` (the caller clamps it to its faces), with the front plane where the live view sits.
    func fit(to size: CubeSize) {
        geometry.size = size
        geometry.centreDepth = size[front.depthAxis] / 2
    }

    /// A "Face N" menu item was hovered: turn to its face, and check it. Used by the Viz Cube's menu.
    func highlightFace(in menu: NSMenu, _ item: NSMenuItem?) {
        guard let face = item?.representedObject as? CubeFace else { return }
        turn(to: face)
        for other in menu.items where other.representedObject is CubeFace {
            other.state = other === item ? .on : .off
        }
    }

    /// ⌘-arrow turns a quarter towards the arrow. True when `keyCode` is an arrow.
    func turnQuarter(keyCode: UInt16) -> Bool {
        let directions: [UInt16: CGVector] = [123: CGVector(dx: -1, dy: 0), 124: CGVector(dx: 1, dy: 0),
                                               125: CGVector(dx: 0, dy: -1), 126: CGVector(dx: 0, dy: 1)]
        guard let direction = directions[keyCode] else { return false }
        switch motion {
        case .idle: snap(to: CubeGeometry.neighbour(of: front, towards: direction))
        // A spin, snap or drift retargets: the next quarter turn starts from the face now most forward.
        case .animating:
            snap(to: CubeGeometry.neighbour(of: CubeGeometry.snapped(geometry.orientation), towards: direction))
        // Swallowed while the hand moves the cube, not passed on: the front surface takes ⌘-arrow as its
        // own engine and preset key (`VisualizationKey`), so falling through would change the engine.
        default: break
        }
        return true
    }

    /// Turn to `face` and make it the front, catching a snap already under way (the menu, as the
    /// pointer moves down its faces). Never takes over a turn by hand.
    func turn(to face: CubeFace) {
        switch motion {
        case .idle where face != front, .animating: snap(to: face)
        default: return
        }
    }

    // MARK: - Motion

    /// Below this many radians a second a free spin ends in a snap to the face most forward.
    private static let spinStopRate = 1.5
    /// How long a hand must rest before its last movement stops counting: a release after this has no spin
    /// left in it, and a sample after this starts a fresh velocity.
    private static let stillAfter: CFTimeInterval = 0.08
    /// How fast a free spin slows: its rate falls by e every this many seconds.
    private static let spinDecay = 1.0
    /// How long a snap takes to settle, in seconds.
    private static let snapDuration = 0.6

    /// Spin on at the rate the hand let go at, slowing, then snap to the face that ends up forward.
    private func spin() {
        animate(.spin) { cube, elapsed in
            cube.spinVelocity *= exp(-elapsed / Self.spinDecay)
            let rate = simd_length(cube.spinVelocity)
            guard rate > Self.spinStopRate else {
                return cube.snap(to: CubeGeometry.snapped(cube.geometry.orientation), velocity: cube.spinVelocity)
            }
            cube.rotate(by: rate * elapsed, about: cube.spinVelocity / rate)
        }
    }

    /// Become the motion `animation`, on a 60 fps timer in every run-loop mode that hands `tick`
    /// the seconds since the last one. The timer stops with the motion.
    private func animate(_ animation: Motion.Animation, tick: @escaping (CubeTurntable, CFTimeInterval) -> Void) {
        var last = CACurrentMediaTime()
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] timer in
            guard let self else { return timer.invalidate() }
            let now = CACurrentMediaTime()
            tick(self, now - last)
            last = now
        }
        RunLoop.main.add(timer, forMode: .common)
        motion = .animating(animation, timer)
    }

    private func rotate(by angle: Double, about axis: SIMD3<Double>) {
        geometry.orientation = simd_normalize(simd_quatd(angle: angle, axis: axis) * geometry.orientation)
        host?.turntableDidMove()
    }

    /// Turn to `target` and settle there, then make it the live front face. The turn carries on at the
    /// speed `velocity` (a spin's, radians a second) already has towards `target`, so there is no kick
    /// at the start, and eases to rest (`CubeGeometry.settle`).
    private func snap(to target: CubeFace, velocity: SIMD3<Double> = .zero) {
        willTurn()
        let start = geometry.orientation, startDepth = geometry.centreDepth
        var end = target.forwardOrientation
        if simd_dot(start.vector, end.vector) < 0 { end = simd_quatd(vector: -end.vector) }
        let endDepth = geometry.size[target.depthAxis] / 2
        let duration = Self.snapDuration
        let delta = end * start.inverse
        let speed = delta.angle > 1e-6 ? max(0, simd_dot(velocity, delta.axis)) : 0
        let slope = delta.angle > 1e-6 ? speed * duration / delta.angle : 0
        var time = 0.0
        animate(.snap) { cube, elapsed in
            time += elapsed
            let linear = min(1, time / duration)
            let t = CubeGeometry.settle(linear, initialSlope: slope)
            cube.geometry.orientation = simd_slerp(start, end, t)
            cube.geometry.centreDepth = startDepth + (endDepth - startDepth) * CGFloat(t)
            if linear < 1 {
                cube.host?.turntableDidMove()
                return
            }
            cube.finishSnap(at: target)
        }
    }

    /// End a turn at once on the face most forward, as if its snap had finished (`turntableDidSettle`).
    func settleNow() {
        guard isTurning else { return }
        #if DEBUG
        NSLog("Cube: turn ended at once")
        #endif
        finishSnap(at: CubeGeometry.snapped(geometry.orientation))
    }

    private func finishSnap(at target: CubeFace) {
        let old = front
        front = target
        geometry.orientation = target.forwardOrientation
        geometry.centreDepth = geometry.size[target.depthAxis] / 2
        motion = .idle
        host?.turntableDidSettle(from: old)
    }

    // MARK: - Idle rotation

    /// Seconds without any input on the machine before the cube starts turning on its own.
    private static let idleDelay: CFTimeInterval = 30

    /// Idle Rotation was switched on or off (or the cube opened): watch for idleness, or stop.
    func idleRotationDidChange() {
        idleWatch?.invalidate()
        idleWatch = nil
        if case .animating(.drift, _) = motion { snap(to: CubeGeometry.snapped(geometry.orientation)) }
        guard let rotation = host?.idleRotation, rotation != .off else { return }
        let watch = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.checkIdle() }
        RunLoop.main.add(watch, forMode: .common)
        idleWatch = watch
    }

    /// Start drifting once the machine is idle and the cube is at rest on screen; any input since
    /// stops it on the face most forward.
    private func checkIdle() {
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: Self.anyInputEvent)
        // Hidden — the screen locked, another Space, minimized — counts as not idle: nobody sees it turn.
        let isIdle = idle >= Self.idleDelay && host?.window?.occlusionState.contains(.visible) == true
        switch motion {
        case .idle where isIdle:
            #if DEBUG
            NSLog("Cube: idle %.0fs, drifting", idle)
            #endif
            drift()
        case .animating(.drift, _) where !isIdle:
            #if DEBUG
            NSLog("Cube: input or hidden after drifting, snapping")
            #endif
            snap(to: CubeGeometry.snapped(geometry.orientation))
        default: break
        }
    }

    /// `kCGAnyInputEventType`, which Swift does not import: every kind of event, anywhere in the
    /// session, so the user is away from the machine and not only from the cube.
    private static let anyInputEvent = CGEventType(rawValue: ~0)!

    /// Turn slowly about a random axis that itself wanders about another, so no two drifts trace
    /// the same path.
    // ponytail: a host's per-tick readback runs for as long as it drifts, as in any turn; every
    // other tick if a release profile says idle drifting costs too much.
    private func drift() {
        func randomAxis() -> SIMD3<Double> {
            var axis = SIMD3<Double>(0, 0, 0)
            while simd_length(axis) < 0.1 { axis = SIMD3(.random(in: -1...1), .random(in: -1...1), .random(in: -1...1)) }
            return simd_normalize(axis)
        }
        var axis = randomAxis()
        let wanderAxis = randomAxis(), rate = host?.idleRotation.rate ?? 0
        willTurn()
        animate(.drift) { cube, elapsed in
            // The axis wanders at half the turn's rate.
            axis = simd_quatd(angle: rate / 2 * elapsed, axis: wanderAxis).act(axis)
            cube.rotate(by: rate * elapsed, about: axis)
        }
        host?.turntableDidStartTurning()
        host?.turntableDidMove()
        host?.turntableDrawFrame()
    }
}
