import AppKit

/// What the Viz Cube remembers between launches. Keys of its own, apart from cPro-Cube's (`CubeState`).
enum VizCubeState {
    private static let enginesKey = "vizCubeEngines"
    private static let frontKey = "vizCubeFront"
    private static let idleRotationKey = "vizCubeIdleRotation"

    /// Six of the eight engines, in face order. Geiss is left out because it keeps one core per
    /// process, so a second Geiss draws black; Smear for room.
    static let defaultEngines: [VisualizationType] = [.projectM, .tripex, .avs, .goom, .corona, .fractal]

    /// The engine on each face, in face order: the user's picks, or the defaults while the saved list
    /// is missing or not six known engines.
    static var engines: [VisualizationType] {
        get {
            let saved = UserDefaults.standard.stringArray(forKey: enginesKey) ?? []
            let types = saved.compactMap(VisualizationType.init(rawValue:))
            guard types.count == CubeFace.allCases.count && saved.count == types.count else { return defaultEngines }
            // Geiss keeps one core per process: a second saved Geiss falls back to its face's default.
            return types.enumerated().map { index, type in
                type == .geiss && types[..<index].contains(.geiss) ? defaultEngines[index] : type
            }
        }
        set { UserDefaults.standard.set(newValue.map(\.rawValue), forKey: enginesKey) }
    }

    static var front: CubeFace {
        get { CubeFace(rawValue: UserDefaults.standard.integer(forKey: frontKey)) ?? .front }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: frontKey) }
    }

    static var idleRotation: CubeIdleRotation {
        get { CubeIdleRotation(rawValue: UserDefaults.standard.integer(forKey: idleRotationKey)) ?? .off }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: idleRotationKey) }
    }
}

/// The Viz Cube: six visualization engines on the faces of one cube, in a borderless window of its
/// own, in every skin mode. It replaces the Visualizations window rather than running beside it —
/// opening either closes the other (`toggle`, `WindowManager.showProjectM`).
///
/// Each face is a standalone `WinampModernVisualizationSurfaceView`, the surface cube zen's backdrop
/// is: its own engine, menu and keys. At rest only the front face's surface is shown, centred over
/// its face and drawn by its own display link; the other five are hidden, so their engines are idle.
/// While the cube turns every surface is hidden, and each face in view is read back on every tick
/// (`renderOffscreenImage`) onto its face — one after another, on the main thread, so two instances
/// of an engine never render at once. The turning is `CubeTurntable`, shared with cPro-Cube.
final class VizCubeWindowController: NSWindowController, CubeTurntableHost {
    /// The open cube; nil while it is closed. Closing drops it, which frees all six engines.
    private(set) static var current: VizCubeWindowController?
    static var isVisible: Bool { current != nil }
    /// Wanted open: set by `show`, cleared by `close`. A show that failed still counts, so the next save keeps it.
    private(set) static var isWantedOpen = false

    private let cubeView = CubeView(frame: NSRect(x: 0, y: 0, width: 900, height: 900))
    private var faces: [CubeFace: WinampModernVisualizationSurfaceView] = [:]
    let turntable = CubeTurntable(front: VizCubeState.front)
    /// Each face's last read-back frame, kept up while a new one is not ready.
    private var pictures: [CubeFace: CGImage] = [:]

    private var edge: CGFloat { turntable.geometry.size.width }

    /// Builds the six faces first, so a machine with no GL pixel format gives nil and no window at all.
    private convenience init?(edge chosen: CGFloat) {
        let edge = CubeGeometry.fittedEdge(chosen, visible: NSScreen.main?.visibleFrame)
        var faces: [CubeFace: WinampModernVisualizationSurfaceView] = [:]
        for face in CubeFace.allCases {
            guard let surface = WinampModernVisualizationSurfaceView(
                surfaceFrame: NSRect(x: 0, y: 0, width: edge, height: edge), owner: .standalone)
            else {
                NSLog("VizCube: no GL pixel format; not opened")
                faces.values.forEach { $0.prepareForUITeardown() }
                return nil
            }
            faces[face] = surface
        }
        let window = CubeWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 900),
                                styleMask: [.borderless, .miniaturizable], backing: .buffered, defer: false)
        self.init(window: window)
        self.faces = faces
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.title = "NullPlayer — Viz Cube"
        window.contentView = cubeView
        window.interceptor = { [weak self] event in self?.intercept(event) ?? false }
        window.setAccessibilityIdentifier("VizCubeWindow")
        turntable.host = self
        turntable.geometry = CubeGeometry(size: CubeSize(edge: edge), front: turntable.front)
        let engines = VizCubeState.engines
        for (face, surface) in faces {
            // Hidden before it is in the window, so a face turned away never starts its engine.
            surface.isHidden = face != turntable.front
            surface.visualizationGLView?.toolTip = CubeTurntable.moveTooltip  // the GL view covers the surface
            cubeView.addSubview(surface)
            surface.switchEngine(to: engines[face.rawValue])
            surface.onEngineChange = { [weak surface] type in
                var engines = VizCubeState.engines
                // Geiss keeps one core per process, so a second Geiss face would draw black: the face goes back.
                if type == .geiss, engines.indices.contains(where: { $0 != face.rawValue && engines[$0] == .geiss }) {
                    NSSound.beep()
                    surface?.switchEngine(to: engines[face.rawValue])
                    return
                }
                engines[face.rawValue] = type
                VizCubeState.engines = engines
            }
        }
        layout()
        turntable.centreWindowOnScreen()
        turntable.idleRotationDidChange()
        NotificationCenter.default.addObserver(self, selector: #selector(followUISize), name: .doubleSizeDidChange,
                                               object: nil)
        NSLog("VizCube: opened, front %d, edge %.0f, engines %@", turntable.front.rawValue, edge,
              engines.map(\.rawValue).joined(separator: ", "))
    }

    // MARK: - Open and close

    static func show() {
        isWantedOpen = true
        guard current == nil else { return }
        guard let cube = VizCubeWindowController(edge: CubeSize.edge(uiScale: WindowManager.shared.uiScaleLevel.scaleFactor))
        else { return NSSound.beep() }
        current = cube
        cube.showWindow(nil)
        cube.faces[cube.turntable.front]?.resumeRendering()
    }

    static func close() {
        isWantedOpen = false
        guard let cube = current else { return }
        current = nil
        cube.turntable.stop()
        cube.faces.values.forEach { $0.prepareForUITeardown() }
        cube.window?.orderOut(nil)
    }

    /// Windows ▸ Viz Cube: one visualization window at a time, so the Visualizations window (or a
    /// `.wal` skin's AVS window) goes away first.
    static func toggle() {
        if isVisible { return close() }
        let windowManager = WindowManager.shared
        if windowManager.isProjectMVisible { windowManager.toggleProjectM() }
        show()
    }

    // MARK: - Layout

    private func layout() {
        guard let window else { return }
        let geometry = turntable.geometry, front = turntable.front, turning = turntable.isTurning
        if !turning {
            let frame = geometry.windowFrame(around: NSPoint(x: window.frame.midX, y: window.frame.midY),
                                             visible: (window.screen ?? NSScreen.main)?.visibleFrame,
                                             minimumFace: geometry.size.faceSize(front))
            if frame.size != window.frame.size { window.setFrame(frame, display: false) }
        }
        cubeView.scene.apply(geometry, scale: sceneScale, mirrorsHidden: turning ? [] : [front])
        let centre = NSPoint(x: cubeView.bounds.midX, y: cubeView.bounds.midY)
        for (face, surface) in faces {
            let isLive = !turning && face == front
            // Hiding stops the engine's display link, and showing starts it (`VisualizationGLView`).
            if surface.isHidden == isLive { surface.isHidden = !isLive }
            if isLive {
                surface.setFrameOrigin(NSPoint(x: (centre.x - surface.frame.width / 2).rounded(),
                                               y: (centre.y - surface.frame.height / 2).rounded()))
            }
        }
    }

    /// One frame of each face in view, read back at the face's own size, onto its face, on every frame
    /// of a turn (`turntableDrawFrame`): every surface is hidden then, so no display link draws them.
    // ponytail: up to three synchronous GL readbacks per tick on the main thread, only while turning.
    // Release, 2x (2026-11-30): 6–10 ms a tick at edge 500, 60 fps held; 9–14 ms at 750, about 36–50 fps
    // with three faces in view. Round-robin one face a tick only if a larger size or a slower machine needs it.
    private func showFacesWhileTurning() {
        let scale = window?.backingScaleFactor ?? 2
        let pixels = Int((edge * scale).rounded())
        let faceRect = CGRect(x: 0, y: 0, width: edge, height: edge)
        var frames: [CubeFace: CGRect] = [:]
        for face in CubeFace.allCases where turntable.geometry.isVisible(face) {
            frames[face] = faceRect
            // A frame the engine could not give (busy, not ready) keeps the last one up.
            if let picture = faces[face]?.visualizationGLView?.renderOffscreenImage(pixelWidth: pixels,
                                                                                    pixelHeight: pixels) {
                pictures[face] = picture
            }
        }
        cubeView.scene.setShared(.visualization, pictures, at: frames)
    }

    // MARK: - CubeTurntableHost

    var sceneScale: CGFloat { turntable.geometry.sceneScale(in: cubeView.bounds.size) }
    var idleRotation: CubeIdleRotation { VizCubeState.idleRotation }
    func turntableWillTurn() {}
    func turntableDidStartTurning() {}
    func turntableDidMove() { layout() }
    func turntableDrawFrame() { showFacesWhileTurning() }

    func turntableDidSettle(from old: CubeFace) {
        layout()
        VizCubeState.front = turntable.front
        followUISize()
    }

    // MARK: - Input

    /// A face has nothing to click, so the whole window is the cube's: a drag turns it, ⌘-drag moves
    /// the window, ⌘-arrows turn a quarter, and every other key is the front face's visualizer's.
    private func intercept(_ event: NSEvent) -> Bool {
        switch event.type {
        case .leftMouseDown:
            turntable.beginGesture(at: event.locationInWindow, moving: event.modifierFlags.contains(.command))
            // AppKit still sees the press, so the window becomes key and takes the keys.
            return false
        case .leftMouseDragged:
            turntable.dragGesture(to: event.locationInWindow)
            return true
        case .leftMouseUp:
            turntable.endGesture()
            return true
        case .rightMouseDown:
            NSMenu.popUpContextMenu(menu(), with: event, for: cubeView)
            return true
        case .keyDown where event.modifierFlags.contains(.command):
            return turntable.turnQuarter(keyCode: event.keyCode)
        case .keyDown:
            return faces[turntable.front]?.handleKeyDown(event) ?? false
        default:
            return false
        }
    }

    // MARK: - Menu

    /// The front face's own visualization menu — its engine, presets and settings change that face
    /// only — then the cube's (`cubeMenu`).
    private func menu() -> NSMenu {
        let menu = faces[turntable.front]?.buildMenu() ?? NSMenu()
        menu.addItem(.separator())
        let cubeItem = NSMenuItem(title: "Viz Cube", action: nil, keyEquivalent: "")
        cubeItem.submenu = Self.cubeMenu()
        menu.addItem(cubeItem)
        return menu
    }

    /// Every face onto UI Size's edge, or the largest that fits the window's screen. On a UI Size change,
    /// and again when a turn settles, since a change mid-turn (Idle Rotation included) waits for that.
    @objc private func followUISize() {
        let edge = CubeGeometry.fittedEdge(CubeSize.edge(uiScale: WindowManager.shared.uiScaleLevel.scaleFactor),
                                           visible: (window?.screen ?? NSScreen.main)?.visibleFrame)
        guard !turntable.isTurning, edge != self.edge else { return }
        turntable.geometry.size = CubeSize(edge: edge)
        turntable.geometry.centreDepth = edge / 2
        for surface in faces.values { surface.setFrameSize(NSSize(width: edge, height: edge)) }
        layout()
    }

    /// Put `type` on `face`; the face saves it (`onEngineChange`).
    func setEngine(_ type: VisualizationType, for face: CubeFace) { faces[face]?.switchEngine(to: type) }
}
