import AppKit
import simd

/// Cube mode: six ClassicPro `.wal` skins on the faces of one 3D cube, in one borderless window.
///
/// Each face is a whole `.wal` engine instance — a `WinampModernMainWindowController` built with
/// `init(faceHosting:consumerID:surfaces:)` — so every skin keeps its own scripts, state, tabs and
/// EQ view. Playback reaches all six through this controller, and the library browser and
/// visualization engine are the cube's (`surfaces`), shown by the front face. The face
/// snapped forward is live and interactive (its real view sits untransformed over its face); the
/// others are mirrors of their last picture. Turning the cube moves only layer transforms, and a
/// face turned away stops painting (`WinampModernMainView.visibilityOverride`).
///
/// `WindowManager.walEngineController` resolves to the front face, so the View menu, the skin
/// surfaces and the palette NullPlayer's own windows wear follow the face you are looking at.
final class CubeWindowController: NSWindowController, MainWindowProviding, SkinSizedMainWindow,
                                  NSWindowDelegate, WinampModernFaceHosting {
    private(set) var faces: [CubeFace: WinampModernMainWindowController] = [:]
    private var faceViews: [CubeFace: WinampModernMainView] = [:]
    private var geometry = CubeGeometry(size: CubeSize(width: 400, height: 300, depth: 400), front: .front)
    private(set) var front: CubeFace = .front
    /// The shared library as each face last showed it in front — its own mode, its own palette —
    /// pictured on that face mid-turn (`showLibraryOnFaces`).
    private var libraryPictures: [CubeFace: CGImage] = [:]
    private let cubeView = CubeView(frame: NSRect(x: 0, y: 0, width: 900, height: 900))
    /// The one library browser and visualization engine, shown by whichever face is in front.
    private let surfaces = WinampModernHostedSurfaces()

    private enum Motion {
        case idle
        /// Pressed on a handle but not moved yet: still a click (a cPro tab is both), not a turn.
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
    }
    /// A timer left behind by a change of motion stops with it.
    private var motion = Motion.idle {
        didSet { if oldValue.timer !== motion.timer { oldValue.timer?.invalidate() } }
    }
    /// The cube is turning, by hand or on its own: every real view is hidden.
    private var isTurning: Bool {
        switch motion {
        case .turning, .animating: return true
        case .idle, .pressed, .moving: return false
        }
    }
    /// The open gesture began in the window's event interceptor (⌥-drag), so its drags and release
    /// are the cube's too and never reach the skin under the pointer.
    private var gestureIsIntercepted = false
    /// The face whose title-bar drag is the open gesture. Once the turn hides it AppKit sends it
    /// nothing more, so the cube hands it the rest of the drag and the release (`intercept`).
    private weak var draggingFace: WinampModernMainView?
    /// The hand's turn rate as an angular velocity (axis × radians a second), and when it last moved:
    /// a release while it is still moving lets the cube spin on.
    private var spinVelocity = SIMD3<Double>(0, 0, 0)
    private var lastTurnTime: CFTimeInterval = 0
    /// Set while the cube writes sizes into its faces, so their echo is not read as a skin's request.
    private var isApplyingSizes = false
    /// Set while a face loads a skin: its opening canvas size is the skin's default, not a request.
    private var isLoadingFace = false
    private var pendingSizePush: DispatchWorkItem?
    /// Zen mode's own visualizer behind the cube, and the cube's window level before it floated.
    private var zen: (backdrop: CubeZenBackdrop, level: NSWindow.Level)?
    var isZen: Bool { zen != nil }
    /// Watches for the machine going idle while Idle Rotation is on.
    private var idleWatch: Timer?

    /// The face `WindowManager` routes the `.wal` menus and surfaces to.
    var frontFaceController: WinampModernMainWindowController? { faces[front] }

    convenience init() {
        let window = CubeWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 900),
                                styleMask: [.borderless, .miniaturizable], backing: .buffered, defer: false)
        self.init(window: window)
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.title = "NullPlayer — cPro-Cube"
        window.delegate = self
        window.contentView = cubeView
        window.interceptor = { [weak self] event in self?.intercept(event) ?? false }
        window.setAccessibilityIdentifier("CubeMainWindow")
        surfaces.contentScaleFallback = { [weak self] in self?.frontFaceController?.skinScale ?? 1 }
        surfaces.linkSheetPresenter = { [weak self] in self?.frontFaceController?.presentEmbeddedLibraryLinkSheet() }
        let scene = cubeView.scene
        scene.onMouseDown = { [weak self] event in self?.sceneMouseDown(event) }
        scene.onMouseDragged = { [weak self] event in self?.dragGesture(to: event.locationInWindow) }
        scene.onMouseUp = { [weak self] _ in self?.endGesture() }
        scene.onRightMouseDown = { [weak self] event in
            guard let self else { return }
            NSMenu.popUpContextMenu(Self.cubeMenu(), with: event, for: cubeView)
        }
        loadFaces()
        centreOnScreen()
        idleRotationDidChange()
    }

    /// The window into the middle of the screen it is on — not `center()`'s upper third: the cube
    /// turns about its centre. Where the cube opens, and **Center on Screen**.
    func centreOnScreen() {
        guard let window, let screen = window.screen ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        window.setFrame(windowFrame(around: NSPoint(x: visible.midX, y: visible.midY), on: screen), display: true)
    }

    // MARK: - Faces

    private func loadFaces() {
        let names = CubeState.faceSkinNames
        let installed = WinampModernSkinImporter.shared.installedSkins()
        front = CubeState.front
        for face in CubeFace.allCases {
            let controller = WinampModernMainWindowController(faceHosting: self,
                                                              consumerID: "cube.face\(face.rawValue)",
                                                              surfaces: surfaces)
            faces[face] = controller
            guard let skin = installed.first(where: { $0.name == names[face.rawValue] }) else {
                NSLog("Cube: no installed skin '%@' for face %d", names[face.rawValue], face.rawValue)
                continue
            }
            load(skin.archiveURL, on: controller)
        }
        geometry = CubeGeometry(size: CubeState.size ?? openingSize(), front: front)
        resize(to: geometry.size)
        applySizes(to: CubeFace.allCases)
        layout()
        focusFront()
        NSLog("Cube: loaded %d faces, front %d, size %@", faceViews.count, front.rawValue,
              "\(geometry.size)")
    }

    /// A cube on the front skin's own size: its longer side.
    private func openingSize() -> CubeSize {
        let frontSize = faceViews[front]?.renderer.canvasSize ?? CGSize(width: 400, height: 300)
        return CubeSize(edge: max(frontSize.width, frontSize.height))
    }

    private func cubeFace(of controller: WinampModernMainWindowController) -> CubeFace? {
        faces.first { $0.value === controller }?.key
    }

    private func cubeFace(of view: WinampModernMainView) -> CubeFace? {
        faceViews.first { $0.value === view }?.key
    }

    /// Load a skin on a face. Its opening canvas size is the skin's default, not a request.
    private func load(_ url: URL, on controller: WinampModernMainWindowController) {
        isLoadingFace = true
        defer { isLoadingFace = false }
        controller.loadSkin(at: url)
    }

    private var loadedSkinNames: [String] { CubeFace.allCases.map { faces[$0]?.loadedSkinName ?? "" } }

    /// Put a different skin on one face. Only a skin that runs on the ClassicPro engine is kept. A
    /// skin may be on several faces; each keeps settings of its own (`settingsScope`).
    func selectSkin(_ url: URL, for face: CubeFace) {
        let name = url.deletingPathExtension().lastPathComponent
        guard let controller = faces[face] else { return NSSound.beep() }
        let previous = controller.loadedSkinURL
        load(url, on: controller)
        guard controller.loadedSkin?.vfs.didRead(fromMountRoot: ClassicProEngineStore.logicalMountRoot) == true else {
            NSLog("Cube: '%@' does not run on the ClassicPro engine; keeping the previous skin", name)
            if let previous { load(previous, on: controller) }
            applySizes(to: [face])
            layout()
            return NSSound.beep()
        }
        libraryPictures[face] = nil
        resize(to: geometry.size)
        applySizes(to: CubeFace.allCases)
        layout()
        CubeState.faceSkinNames = loadedSkinNames
        if face == front { focusFront() }
    }

    // MARK: - WinampModernFaceHosting

    func install(_ view: WinampModernMainView, of controller: WinampModernMainWindowController) {
        guard let face = cubeFace(of: controller) else { return }
        faceViews[face]?.removeFromSuperview()
        faceViews[face] = view
        view.isHidden = isTurning || face != front
        view.onFramePresented = { [weak self] picture in self?.cubeView.scene.setMirror(picture, of: face) }
        cubeView.addSubview(view)
    }

    /// A skin changed its own canvas. The cube's size is the user's alone: a skin that resizes itself
    /// — its remembered size restored after load, a layout switch, an `onResize` script — is put back.
    // ponytail: a skin that answered every resize with a size of its own would be put back ten times
    // a second; give up on a face after a few tries if one turns up.
    func face(_ controller: WinampModernMainWindowController, canvasSizeDidChange size: NSSize) {
        guard !isApplyingSizes, !isLoadingFace, let face = cubeFace(of: controller),
              size != geometry.size.faceSize(face) else { return }
        #if DEBUG
        NSLog("Cube: face %d resized itself to %@; put back on %@", face.rawValue, NSStringFromSize(size),
              NSStringFromSize(geometry.size.faceSize(face)))
        #endif
        pushSizesSoon()
    }

    /// Never hidden, unlike the faces' own views while turning: their frames keep coming, so every
    /// face in view moves mid-turn. A face turned away still stops (`visibilityOverride`).
    var displayLinkSource: NSView { cubeView }

    /// The front face holds the shared library and engine, through a turn too: they move to the next
    /// front when it snaps in (`finishSnap`).
    func mountsSharedSurfaces(_ view: WinampModernMainView) -> Bool { faceViews[front] === view }

    func hostedViewIsActive(_ view: WinampModernMainView) -> Bool {
        !isTurning && faceViews[front] === view
    }

    func hostedView(_ view: WinampModernMainView, beganDragAt point: NSPoint) {
        draggingFace = view
        beginGesture(at: point, moving: NSEvent.modifierFlags.contains(.command))
    }

    func hostedView(_ view: WinampModernMainView, draggedTo point: NSPoint) { dragGesture(to: point) }

    /// A face never shades: its size is the cube's, and a shade layout is a strip.
    func allowsLayout(_ layoutID: String) -> Bool {
        layoutID.caseInsensitiveCompare("shade") != .orderedSame
    }

    func hostedViewEndedDrag(_ view: WinampModernMainView) {
        draggingFace = nil
        endGesture()
    }

    // MARK: - Size

    /// Every face onto a cube of `edge`, within every face's limits.
    func setEdge(_ edge: CGFloat) {
        guard !isTurning else { return NSSound.beep() }
        resize(to: CubeSize(edge: edge))
        applySizes(to: CubeFace.allCases)
        layout()
        CubeState.size = geometry.size
    }

    /// The cube onto `size` within every face's limits, with the front plane where the live view
    /// sits: a clamp that grew the cube would otherwise leave the front face's mirror bigger than it.
    private func resize(to size: CubeSize) {
        geometry.size = clampedSize(size)
        geometry.centreDepth = geometry.size[front.depthAxis] / 2
    }

    private func clampedSize(_ size: CubeSize) -> CubeSize {
        let limits = faceViews.values.map(\.renderer.userResizeLimits)
        return size.clamped(minimum: limits.map(\.minimum), maximum: limits.map(\.maximum))
    }

    /// Every face onto the cube's size a moment from now, at most ten times a second, since each one
    /// runs its skin's `onResize` scripts.
    private func pushSizesSoon() {
        guard pendingSizePush == nil else { return }
        let push = DispatchWorkItem { [weak self] in
            guard let self else { return }
            pendingSizePush = nil
            applySizes(to: CubeFace.allCases)
            layout()
        }
        pendingSizePush = push
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: push)
    }

    private func applySizes(to targets: [CubeFace]) {
        isApplyingSizes = true
        defer { isApplyingSizes = false }
        for face in targets {
            faceViews[face]?.applyCanvasResize(geometry.size.faceSize(face))
        }
    }

    /// The square the cube needs to turn in without clipping: its sweep, magnified by the perspective
    /// where it comes nearest the eye.
    private var requiredWindowSide: CGFloat {
        let size = geometry.size, radius = size.radius, eye = geometry.eyeDistance
        let nearest = max(0, radius - min(size.width, size.height, size.depth) / 2)
        return (2 * radius * eye / max(1, eye - nearest)).rounded(.up) + 24
    }

    /// How far the scene is shrunk to fit the window as it is now turned. 1 whenever the projection
    /// fits — always at rest, where it is the front face — so nothing jumps as a turn begins, and the
    /// front face projects at its own size under its real view.
    private var sceneScale: CGFloat {
        let projection = geometry.projectedSize, room = cubeView.bounds.insetBy(dx: 12, dy: 12).size
        return min(1, room.width / max(projection.width, 1), room.height / max(projection.height, 1))
    }

    /// The window's frame for the cube: the turning square, cut down to the screen it is on, and
    /// never smaller than the front face. Keeps its centre, then is pulled back onto the screen.
    private func windowFrame(around centre: NSPoint, on screen: NSScreen?) -> NSRect {
        let side = requiredWindowSide
        let frontSize = geometry.size.faceSize(front)
        var size = NSSize(width: side, height: side)
        if let visible = screen?.visibleFrame {
            size.width = max(frontSize.width + 24, min(size.width, visible.width))
            size.height = max(frontSize.height + 24, min(size.height, visible.height))
        }
        var frame = NSRect(x: (centre.x - size.width / 2).rounded(), y: (centre.y - size.height / 2).rounded(),
                           width: size.width.rounded(.up), height: size.height.rounded(.up))
        if let visible = screen?.visibleFrame {
            frame.origin.x = min(max(frame.minX, visible.minX), max(visible.minX, visible.maxX - frame.width))
            frame.origin.y = min(max(frame.minY, visible.minY), max(visible.minY, visible.maxY - frame.height))
        }
        return frame
    }

    // MARK: - Layout

    private func layout() {
        guard let window else { return }
        if !isTurning {
            let frame = windowFrame(around: NSPoint(x: window.frame.midX, y: window.frame.midY),
                                    on: window.screen ?? NSScreen.main)
            if frame.size != window.frame.size { window.setFrame(frame, display: false) }
        }
        cubeView.scene.apply(geometry, scale: sceneScale, mirrorsHidden: isTurning ? [] : [front])
        if isTurning { showVisualizationOnFaces() }
        let centre = NSPoint(x: cubeView.bounds.midX, y: cubeView.bounds.midY)
        for (face, view) in faceViews {
            let isFrontLive = !isTurning && face == front
            if !isFrontLive, !view.isHidden {
                cubeView.scene.setOverlay(Self.hostedPicture(of: view, except: surfaces.library?.view), of: face)
            }
            view.isHidden = !isFrontLive
            if isFrontLive {
                view.setFrameOrigin(NSPoint(x: (centre.x - view.frame.width / 2).rounded(),
                                            y: (centre.y - view.frame.height / 2).rounded()))
            }
            // A face turned away or edge on paints nothing; one in view follows the window.
            let visible = isTurning ? geometry.isVisible(face) : face == front
            view.visibilityOverride = visible ? nil : false
        }
    }

    /// What a skin view hosts over its own picture — a browser — drawn where it sits and clear
    /// elsewhere, taken as the live face hides. The shared library is left out: it is the cube's,
    /// drawn on every face (`showLibraryOnFaces`). A view drawn out of process or on the GPU (a web
    /// page, a visualizer) comes out blank.
    private static func hostedPicture(of view: NSView, except shared: NSView?) -> CGImage? {
        let shown = view.subviews.filter { !$0.isHidden && !$0.frame.isEmpty && $0 !== shared }
        let scale = view.window?.backingScaleFactor ?? 2
        guard !shown.isEmpty,
              let context = CGContext(data: nil, width: Int((view.bounds.width * scale).rounded(.up)),
                                      height: Int((view.bounds.height * scale).rounded(.up)),
                                      bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                                          | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        context.scaleBy(x: scale, y: scale)
        for subview in shown {
            guard let image = picture(of: subview) else { continue }
            var frame = subview.frame
            if view.isFlipped { frame.origin.y = view.bounds.height - frame.maxY }
            context.draw(image, in: frame)
        }
        return context.makeImage()
    }

    private static func picture(of view: NSView) -> CGImage? {
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: rep)
        return rep.cgImage
    }

    /// The shared library on every face whose skin shows it: the front's as it is now, taken once as
    /// a turn begins (only the front can change it, and it is turning too), and every other face's
    /// as it last showed it. A face not pictured yet this session borrows the front's when its
    /// browse mode is the same one, and shows none otherwise.
    private func showLibraryOnFaces() {
        var frames: [CubeFace: CGRect] = [:]
        for (face, view) in faceViews { frames[face] = view.holderRect(of: .library) }
        guard let library = surfaces.library else { return cubeView.scene.setShared(.library, [:], at: frames) }
        if frames[front] != nil { libraryPictures[front] = Self.picture(of: library.view) }
        var pictures = libraryPictures
        let modes = CubeState.browseModes
        for face in CubeFace.allCases where pictures[face] == nil
            && [nil, library.browseModeRawValue].contains(modes[face]) {
            pictures[face] = libraryPictures[front]
        }
        cubeView.scene.setShared(.library, pictures, at: frames)
    }

    /// One frame of the shared engine, read back at its own size, on every face in view whose skin
    /// shows it. Every tick of a turn: a picture taken once would stand still while the cube moves.
    // ponytail: one synchronous GL readback per tick, only while turning; every other tick if a
    // release profile says so.
    private func showVisualizationOnFaces() {
        var frames: [CubeFace: CGRect] = [:]
        for (face, view) in faceViews where geometry.isVisible(face) { frames[face] = view.holderRect(of: .visualization) }
        guard !frames.isEmpty, let engine = (surfaces.visualization as? VisualizationMenuTarget)?.visualizationGLView
        else { return cubeView.scene.setShared(.visualization, [:], at: [:]) }
        let scale = window?.backingScaleFactor ?? 2
        let picture = engine.renderOffscreenImage(pixelWidth: Int((engine.bounds.width * scale).rounded()),
                                                  pixelHeight: Int((engine.bounds.height * scale).rounded()))
        // A frame the engine could not give (busy, not ready) keeps the last one up.
        if let picture { cubeView.scene.setShared(.visualization, frames.mapValues { _ in picture }, at: frames) }
    }

    private func focusFront() {
        guard let view = faceViews[front] else { return }
        window?.makeFirstResponder(view)
        for face in faceViews.values { face.windowActiveStateDidChange() }
    }

    // MARK: - Turning

    private func beginGesture(at point: NSPoint, moving: Bool) {
        // A press on a spinning or snapping cube catches it.
        if motion.timer != nil { return startTurning(at: point, since: CACurrentMediaTime()) }
        if moving, let window {
            motion = .moving(startMouse: NSEvent.mouseLocation, startOrigin: window.frame.origin)
        } else {
            motion = .pressed(at: point, time: CACurrentMediaTime())
        }
    }

    /// The pointer has moved far enough for a press to be a turn: hide the real views and turn.
    /// `time` is when the pointer was at `point`, so the first momentum sample divides the travel
    /// since the press by the time since the press.
    private func startTurning(at point: NSPoint, since time: CFTimeInterval) {
        prepareTurn()
        motion = .turning(last: point)
        spinVelocity = [0, 0, 0]
        lastTurnTime = time
        for face in faceViews.values { face.windowActiveStateDidChange() }
        layout()
    }

    /// Every face back on the cube's size as the real views hide — a skin may have put itself back on
    /// its own size while it was turned away (its opening fit, an `onResize` script) — and the shared
    /// library pictured on them. Once a turn, before the motion that makes it one.
    private func prepareTurn() {
        guard !isTurning else { return }
        applySizes(to: CubeFace.allCases)
        showLibraryOnFaces()
    }

    private func dragGesture(to point: NSPoint) {
        switch motion {
        case .idle, .animating: return
        case .pressed(let start, let time):
            guard hypot(point.x - start.x, point.y - start.y) >= 3 else { return }
            startTurning(at: start, since: time)
            dragGesture(to: point)
        case .moving(let startMouse, let startOrigin):
            let mouse = NSEvent.mouseLocation
            window?.setFrameOrigin(NSPoint(x: startOrigin.x + mouse.x - startMouse.x,
                                           y: startOrigin.y + mouse.y - startMouse.y))
        case .turning(let last):
            let face = geometry.size.faceSize(front)
            let turn = CubeGeometry.trackballTurn(delta: CGVector(dx: point.x - last.x, dy: point.y - last.y),
                                                  radius: min(face.width, face.height) / 2 * sceneScale)
            geometry.orientation = simd_normalize(turn * geometry.orientation)
            let now = CACurrentMediaTime()
            if now > lastTurnTime, turn.angle > 0 {
                spinVelocity = 0.5 * spinVelocity + 0.5 * turn.axis * turn.angle / (now - lastTurnTime)
            }
            lastTurnTime = now
            motion = .turning(last: point)
            layout()
        }
    }

    private func endGesture() {
        switch motion {
        case .turning:
            // A hand that stopped before letting go has no spin left in it.
            let isMoving = CACurrentMediaTime() - lastTurnTime < 0.08
            if isMoving, simd_length(spinVelocity) > Self.spinStopRate { return spin() }
            snap(to: CubeGeometry.snapped(geometry.orientation))
        case .pressed, .moving: motion = .idle
        case .idle, .animating: return
        }
    }

    /// Below this many radians a second a free spin ends in a snap to the face most forward.
    private static let spinStopRate = 1.5
    /// How fast a free spin slows: its rate falls by e every this many seconds.
    private static let spinDecay = 1.0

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
    private func animate(_ animation: Motion.Animation,
                         tick: @escaping (CubeWindowController, CFTimeInterval) -> Void) {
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
        layout()
    }

    private func sceneMouseDown(_ event: NSEvent) {
        beginGesture(at: event.locationInWindow, moving: event.modifierFlags.contains(.command))
    }

    /// How long a snap takes to settle, in seconds.
    private static let snapDuration = 0.6

    /// Turn to `target` and settle there, then make it the live front face. The turn carries on at the
    /// speed `velocity` (a spin's, radians a second) already has towards `target`, so there is no kick
    /// at the start, and eases to rest (`CubeGeometry.settle`).
    private func snap(to target: CubeFace, velocity: SIMD3<Double> = .zero) {
        prepareTurn()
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
            guard linear >= 1 else { return cube.layout() }
            cube.finishSnap(at: target)
        }
    }

    private func finishSnap(at target: CubeFace) {
        let changed = target != front
        // The old front gives the shared library and engine up, keeping its browse mode; the new one's
        // reconcile takes them, in the mode it last showed.
        if changed {
            if let library = surfaces.library { CubeState.browseModes[front] = library.browseModeRawValue }
            faceViews[front]?.releaseSharedSurfaces()
            if let mode = CubeState.browseModes[target] { surfaces.library?.browseModeRawValue = mode }
        }
        front = target
        geometry.orientation = target.forwardOrientation
        geometry.centreDepth = geometry.size[target.depthAxis] / 2
        motion = .idle
        layout()
        if changed { faceViews[target]?.needsLayout = true }
        focusFront()
        CubeState.front = target
        // NullPlayer's own windows wear the front skin's palette, and the menus route to it.
        if changed { NotificationCenter.default.post(name: .hostedSurfaceStyleDidChange, object: nil) }
    }

    /// Zen mode on or off: a visualizer of its own fills the screen and the cube floats over it.
    func setZen(_ on: Bool) {
        guard on != isZen, let window else { return }
        if let zen {
            self.zen = nil
            zen.backdrop.close()
            window.level = zen.level
            return
        }
        guard let screen = window.screen ?? NSScreen.main,
              let backdrop = CubeZenBackdrop(screen: screen, onExit: { [weak self] in self?.setZen(false) })
        else { return NSSound.beep() }
        zen = (backdrop, window.level)
        window.level = .floating
        backdrop.show(below: window)
        centreOnScreen()
    }

    /// Turn to `face` and make it the front, catching a snap already under way (the menu, as the
    /// pointer moves down its faces). Never takes over a turn by hand.
    func turn(to face: CubeFace) {
        switch motion {
        case .idle where face != front, .animating: snap(to: face)
        default: return
        }
    }

    // MARK: - Idle rotation

    /// Seconds without any input on the machine before the cube starts turning on its own.
    private static let idleDelay: CFTimeInterval = 30

    /// Idle Rotation was switched on or off (or the cube opened): watch for idleness, or stop.
    func idleRotationDidChange() {
        idleWatch?.invalidate()
        idleWatch = nil
        if case .animating(.drift, _) = motion { snap(to: CubeGeometry.snapped(geometry.orientation)) }
        guard CubeState.idleRotation != .off else { return }
        let watch = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.checkIdle() }
        RunLoop.main.add(watch, forMode: .common)
        idleWatch = watch
    }

    /// Start drifting once the machine is idle and the cube is at rest on screen; any input since
    /// stops it on the face most forward.
    private func checkIdle() {
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: Self.anyInputEvent)
        // Hidden — the screen locked, another Space, minimized — counts as not idle: nobody sees it turn.
        let isIdle = idle >= Self.idleDelay && window?.occlusionState.contains(.visible) == true
        switch motion {
        case .idle where isIdle:
            #if DEBUG
            NSLog("Cube: idle %.0fs, drifting (zen %d)", idle, isZen ? 1 : 0)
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
    // ponytail: the engine readback runs every tick for as long as it drifts, as in any turn; every
    // other tick if a release profile says idle drifting costs too much.
    private func drift() {
        func randomAxis() -> SIMD3<Double> {
            var axis = SIMD3<Double>(0, 0, 0)
            while simd_length(axis) < 0.1 { axis = SIMD3(.random(in: -1...1), .random(in: -1...1), .random(in: -1...1)) }
            return simd_normalize(axis)
        }
        var axis = randomAxis()
        let wanderAxis = randomAxis(), rate = CubeState.idleRotation.rate
        prepareTurn()
        animate(.drift) { cube, elapsed in
            // The axis wanders at half the turn's rate.
            axis = simd_quatd(angle: rate / 2 * elapsed, axis: wanderAxis).act(axis)
            cube.rotate(by: rate * elapsed, about: axis)
        }
        for face in faceViews.values { face.windowActiveStateDidChange() }
        layout()
    }

    /// ⌥-drag anywhere turns the cube; ⌘-arrow turns it a quarter.
    private func intercept(_ event: NSEvent) -> Bool {
        switch event.type {
        case .leftMouseDown where event.modifierFlags.contains(.option):
            gestureIsIntercepted = true
            beginGesture(at: event.locationInWindow, moving: false)
            return true
        case .leftMouseDragged where gestureIsIntercepted:
            dragGesture(to: event.locationInWindow)
            return true
        case .leftMouseUp where gestureIsIntercepted:
            gestureIsIntercepted = false
            endGesture()
            return true
        case .leftMouseDragged where draggingFace?.isHidden == true:
            draggingFace?.mouseDragged(with: event)
            return true
        case .leftMouseUp where draggingFace?.isHidden == true:
            draggingFace?.mouseUp(with: event)
            return true
        case .keyDown where event.modifierFlags.contains(.command):
            let directions: [UInt16: CGVector] = [123: CGVector(dx: -1, dy: 0), 124: CGVector(dx: 1, dy: 0),
                                                   125: CGVector(dx: 0, dy: -1), 126: CGVector(dx: 0, dy: 1)]
            guard let direction = directions[event.keyCode] else { return false }
            switch motion {
            case .idle: snap(to: CubeGeometry.neighbour(of: front, towards: direction))
            case .animating(.drift, _):
                snap(to: CubeGeometry.neighbour(of: CubeGeometry.snapped(geometry.orientation), towards: direction))
            default: break
            }
            return true
        default:
            return false
        }
    }

    // MARK: - MainWindowProviding

    func updateTrackInfo(_ track: Track?) { faces.values.forEach { $0.updateTrackInfo(track) } }
    func updateVideoTrackInfo(title: String, artworkTrack: Track?) {
        faces.values.forEach { $0.updateVideoTrackInfo(title: title, artworkTrack: artworkTrack) }
    }
    func clearVideoTrackInfo() { faces.values.forEach { $0.clearVideoTrackInfo() } }
    func updateTime(current: TimeInterval, duration: TimeInterval) {
        faces.values.forEach { $0.updateTime(current: current, duration: duration) }
    }
    func updatePlaybackState() { faces.values.forEach { $0.updatePlaybackState() } }
    func updateSpectrum(_ levels: [Float]) { faces.values.forEach { $0.updateSpectrum(levels) } }
    func skinDidChange() { faces.values.forEach { $0.skinDidChange() } }
    func windowVisibilityDidChange() { faces.values.forEach { $0.windowVisibilityDidChange() } }
    func setNeedsDisplay() { faceViews.values.forEach { $0.needsDisplay = true } }
    func playlistContentDidChange() { faces.values.forEach { $0.playlistContentDidChange() } }
    func playlistMarkersDidChange() { faces.values.forEach { $0.playlistMarkersDidChange() } }
    func prepareForTermination() { faces.values.forEach { $0.prepareForTermination() } }

    /// The cube always opens centred on the screen: a saved position is not restored.
    func clampRestoredFrame(_ frame: NSRect) -> NSRect { window?.frame ?? frame }

    func prepareForUITeardown() {
        setZen(false)
        idleWatch?.invalidate()
        idleWatch = nil
        motion = .idle
        pendingSizePush?.cancel()
        pendingSizePush = nil
        faces.values.forEach { $0.prepareForUITeardown() }
        faceViews.values.forEach { $0.removeFromSuperview() }
        faceViews.removeAll()
        surfaces.releaseLibrary()
        surfaces.releaseVisualization()
    }

    // MARK: - SkinSizedMainWindow

    /// UI Size does not reach the cube in this version: its size is the faces'.
    func applyUIScale(_ scale: CGFloat) {}
    func mainWindowSize(atScale scale: CGFloat) -> NSSize? { window?.frame.size }

    // MARK: - NSWindowDelegate

    /// One restore undoes Minimize All, as for every other main window.
    func windowDidDeminiaturize(_ notification: Notification) {
        guard let window else { return }
        WindowManager.shared.detachDockedWindowsAfterDeminiaturize(mainWindow: window)
    }

    func windowDidResize(_ notification: Notification) {
        guard !isTurning else { return }
        layout()
    }
}
