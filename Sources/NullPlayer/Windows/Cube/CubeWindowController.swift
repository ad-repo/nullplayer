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
                                  NSWindowDelegate, WinampModernFaceHosting, CubeTurntableHost {
    private(set) var faces: [CubeFace: WinampModernMainWindowController] = [:]
    private var faceViews: [CubeFace: WinampModernMainView] = [:]
    /// Turning the cube; it owns the geometry and the face in front.
    private(set) lazy var turntable: CubeTurntable = {
        let turntable = CubeTurntable(front: CubeState.front)
        turntable.host = self
        return turntable
    }()
    private var geometry: CubeGeometry {
        get { turntable.geometry }
        set { turntable.geometry = newValue }
    }
    private var front: CubeFace { turntable.front }
    private var isTurning: Bool { turntable.isTurning }
    /// The shared library as each face last showed it in front — its own mode, its own palette —
    /// pictured on that face mid-turn (`showLibraryOnFaces`).
    private var libraryPictures: [CubeFace: CGImage] = [:]
    private let cubeView = CubeView(frame: NSRect(x: 0, y: 0, width: 900, height: 900))
    /// The one library browser and visualization engine, shown by whichever face is in front.
    private let surfaces = WinampModernHostedSurfaces()

    /// The open gesture began in the window's event interceptor (⌥-drag), so its drags and release
    /// are the cube's too and never reach the skin under the pointer.
    private var gestureIsIntercepted = false
    /// The face whose title-bar drag is the open gesture. Once the turn hides it AppKit sends it
    /// nothing more, so the cube hands it the rest of the drag and the release (`intercept`).
    private weak var draggingFace: WinampModernMainView?
    /// Set while the cube writes sizes into its faces, so their echo is not read as a skin's request.
    private var isApplyingSizes = false
    /// Set while a face loads a skin: its opening canvas size is the skin's default, not a request.
    private var isLoadingFace = false
    private var pendingSizePush: DispatchWorkItem?
    /// Zen mode's own visualizer behind the cube, and the cube's window level before it floated.
    private var zen: (backdrop: CubeZenBackdrop, level: NSWindow.Level)?
    var isZen: Bool { zen != nil }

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
        scene.onMouseDragged = { [weak self] event in self?.turntable.dragGesture(to: event.locationInWindow) }
        scene.onMouseUp = { [weak self] _ in self?.turntable.endGesture() }
        scene.onRightMouseDown = { [weak self] event in
            guard let self else { return }
            NSMenu.popUpContextMenu(Self.cubeMenu(), with: event, for: cubeView)
        }
        loadFaces()
        centreOnScreen()
        turntable.idleRotationDidChange()
    }

    /// The window into the middle of the screen it is on — not `center()`'s upper third: the cube
    /// turns about its centre. Where the cube opens, and **Center on Screen**.
    func centreOnScreen() {
        guard let window, let screen = window.screen ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        window.setFrame(geometry.windowFrame(around: NSPoint(x: visible.midX, y: visible.midY), visible: visible,
                                             minimumFace: geometry.size.faceSize(front)), display: true)
    }

    // MARK: - Faces

    private func loadFaces() {
        let names = CubeState.faceSkinNames
        let installed = WinampModernSkinImporter.shared.installedSkins()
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
    /// front when it snaps in (`turntableDidSettle`).
    func mountsSharedSurfaces(_ view: WinampModernMainView) -> Bool { faceViews[front] === view }

    func hostedViewIsActive(_ view: WinampModernMainView) -> Bool {
        !isTurning && faceViews[front] === view
    }

    func hostedView(_ view: WinampModernMainView, beganDragAt point: NSPoint) {
        draggingFace = view
        turntable.beginGesture(at: point, moving: NSEvent.modifierFlags.contains(.command))
    }

    func hostedView(_ view: WinampModernMainView, draggedTo point: NSPoint) { turntable.dragGesture(to: point) }

    /// A face never shades: its size is the cube's, and a shade layout is a strip.
    func allowsLayout(_ layoutID: String) -> Bool {
        layoutID.caseInsensitiveCompare("shade") != .orderedSame
    }

    func hostedViewEndedDrag(_ view: WinampModernMainView) {
        draggingFace = nil
        turntable.endGesture()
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

    var sceneScale: CGFloat { geometry.sceneScale(in: cubeView.bounds.size) }

    // MARK: - Layout

    private func layout() {
        guard let window else { return }
        if !isTurning {
            let frame = geometry.windowFrame(around: NSPoint(x: window.frame.midX, y: window.frame.midY),
                                             visible: (window.screen ?? NSScreen.main)?.visibleFrame,
                                             minimumFace: geometry.size.faceSize(front))
            if frame.size != window.frame.size { window.setFrame(frame, display: false) }
        }
        cubeView.scene.apply(geometry, scale: sceneScale, mirrorsHidden: isTurning ? [] : [front])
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
    /// shows it, on every frame of a turn (`turntableDrawFrame`) — held still too: a picture taken
    /// once would stand still.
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

    // MARK: - CubeTurntableHost

    var idleRotation: CubeIdleRotation { CubeState.idleRotation }

    /// Every face back on the cube's size as the real views hide — a skin may have put itself back on
    /// its own size while it was turned away (its opening fit, an `onResize` script) — and the shared
    /// library pictured on them.
    func turntableWillTurn() {
        applySizes(to: CubeFace.allCases)
        showLibraryOnFaces()
    }

    func turntableDidStartTurning() {
        for face in faceViews.values { face.windowActiveStateDidChange() }
    }

    func turntableDidMove() { layout() }

    func turntableDrawFrame() { showVisualizationOnFaces() }

    func turntableDidSettle(from old: CubeFace) {
        let changed = front != old
        // The old front gives the shared library and engine up, keeping its browse mode; the new one's
        // reconcile takes them, in the mode it last showed.
        if changed {
            if let library = surfaces.library { CubeState.browseModes[old] = library.browseModeRawValue }
            faceViews[old]?.releaseSharedSurfaces()
            if let mode = CubeState.browseModes[front] { surfaces.library?.browseModeRawValue = mode }
        }
        layout()
        if changed { faceViews[front]?.needsLayout = true }
        focusFront()
        CubeState.front = front
        // NullPlayer's own windows wear the front skin's palette, and the menus route to it.
        if changed { NotificationCenter.default.post(name: .hostedSurfaceStyleDidChange, object: nil) }
    }

    private func sceneMouseDown(_ event: NSEvent) {
        turntable.beginGesture(at: event.locationInWindow, moving: event.modifierFlags.contains(.command))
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

    /// ⌥-drag anywhere turns the cube; ⌘-arrow turns it a quarter.
    private func intercept(_ event: NSEvent) -> Bool {
        switch event.type {
        case .leftMouseDown where event.modifierFlags.contains(.option):
            gestureIsIntercepted = true
            turntable.beginGesture(at: event.locationInWindow, moving: false)
            return true
        case .leftMouseDragged where gestureIsIntercepted:
            turntable.dragGesture(to: event.locationInWindow)
            return true
        case .leftMouseUp where gestureIsIntercepted:
            gestureIsIntercepted = false
            turntable.endGesture()
            return true
        case .leftMouseDragged where draggingFace?.isHidden == true:
            draggingFace?.mouseDragged(with: event)
            return true
        case .leftMouseUp where draggingFace?.isHidden == true:
            draggingFace?.mouseUp(with: event)
            return true
        case .keyDown where event.modifierFlags.contains(.command):
            return turntable.turnQuarter(keyCode: event.keyCode)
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
        turntable.stop()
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
