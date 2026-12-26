import Accelerate
import AppKit
import CoreVideo
import IOSurface

/// The Plexamp player's one view: it runs the skin a frame at a time (the host's inputs, the program,
/// the layout, the paint) and takes the pointer: a key's action or `onTap`, the seek bar, the volume,
/// a dial. Anywhere else a press drags the window.
///
/// The frames are drawn on a thread of their own (`frames`), so the main thread only sets a frame's inputs
/// and shows its picture. A frame is only ever started from the main thread, and the main thread waits for
/// the one being drawn before it reads or sets anything of the skin's (`stage`, `skin`), so the two never
/// touch the skin at once.
@MainActor
final class PlexampSkinMainView: NSView {
    /// Live: the window's frames never wait on a shader compiling or running (`PlexampShaderRuntime`).
    private let shaders: PlexampShaderRuntime? = {
        let runtime = PlexampShaderRuntime()
        runtime?.live = true
        return runtime
    }()
    /// The stage, once the frame being drawn (if any) is in: the main thread's every read and write of it waits so.
    var stage: PlexampSkinStage? {
        settle()
        return drawnStage
    }
    private var drawnStage: PlexampSkinStage?
    private let frames = DispatchQueue(label: "NullPlayer.PlexampFrames", qos: .userInteractive)
    /// What the frame thread is handed and hands back (`FrameState`).
    private let frameState = FrameState()
    /// Whether a frame is being drawn and not yet shown.
    private var inFlight = false
    let host = PlexampSkinHost()
    lazy var queueMenu = PlexampQueueMenuTarget()
    private var displayLink: CADisplayLink?
    /// What the pointer is doing: a press on a control and how it is moved (`PlexampSkinMainView+Pointer`).
    var gesture: Gesture = .idle {
        didSet { stage?.renderer.pressedControl = gesture.pressedNode.map(PlexampRenderer.key) }
    }
    /// Asked to open the player's menu at a point in the view.
    var onMenu: ((NSPoint) -> Void)?

    /// What a press is doing. Each case is one transition's result; `mouseDragged` and `mouseUp` switch on it.
    enum Gesture {
        case idle
        /// A press on a key: a tap, or a drag that becomes a swipe or a hold.
        case key(Hit)
        /// A queue row dragged left and not yet let go: its queue index, how far it is pulled (0 and below) and its width.
        case swipe(index: Int, x: Double, width: Double)
        /// A queue row held and dragged to a new place: its queue index and how far it is moved, in points.
        case hold(index: Int, y: Double)
        case seek(Hit)
        case volume(Hit)
        case dial(Hit, lastAngle: Double, turned: Double)

        /// The control the press is on, for the frame to draw pressed; nil while a row is swiped or held.
        var pressedNode: PlexampSceneNode? {
            switch self {
            case .key(let h), .seek(let h), .volume(let h), .dial(let h, _, _): return h.node
            case .idle, .swipe, .hold: return nil
            }
        }
    }

    /// A control under the pointer, and how a view point maps into the skin points its frame is in
    /// (the player's part or the queue's, scrolled), kept for the drag that follows.
    struct Hit {
        var node: PlexampSceneNode
        var local: (NSPoint) -> CGPoint
    }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.contentsGravity = .resize
        layer?.backgroundColor = NSColor.black.cgColor
        host.onContentChange = { [weak self] in self?.needsFrame = true }
        setAccessibilityIdentifier("PlexampSkinMainView")
        setAccessibilityRole(.group)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) { nil }

    /// UI Size, as Plexamp desktop's Font Size: it zooms the skin inside the window, which keeps its size.
    var uiScale: CGFloat = 1 {
        didSet { stage?.zoom = Self.zoom(uiScale); drawFrame() }
    }
    /// Window points per skin point: Plexamp's Normal Font Size is 0.8 (skins.md § `scale`), at UI Size 100%.
    nonisolated static func zoom(_ uiScale: CGFloat) -> Double { 0.8 * Double(max(0.1, uiScale)) }

    var skin: PlexampSkin? {
        get {
            settle()
            return wornSkin
        }
        set {
            settle()
            wornSkin = newValue
            drawnStage = newValue.map { PlexampSkinStage(skin: $0, shaders: shaders) }
            drawnStage?.zoom = Self.zoom(uiScale)
            frameState.stage = drawnStage
            gesture = .idle
            accessibilityElements = [:]
            drawFrame()
            // A screen reader keeps the last skin's elements until told the layout changed.
            NSAccessibility.post(element: self, notification: .layoutChanged)
        }
    }
    private var wornSkin: PlexampSkin?

    private var needsFrame = true
    /// Kept across `accessibilityChildren()` calls, by control, so VoiceOver's focus survives a frame;
    /// a new skin drops them.
    var accessibilityElements: [PlexampRenderer.ControlKey: PlexampSkinAccessibilityElement] = [:]

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // The link holds the view until it is invalidated here, as the view leaves its window.
        displayLink?.invalidate()
        displayLink = nil
        guard window != nil else { return }
        // In step with the display, at 60 fps while anything moves; a skin at rest draws a few times a second (`tick`).
        let link = displayLink(target: self, selector: #selector(tick))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self))
    }

    override func mouseMoved(with event: NSEvent) {
        let key = hit(viewPoint(event)).map { PlexampRenderer.key($0.node) }
        guard key != stage?.renderer.hoveredControl else { return }
        stage?.renderer.hoveredControl = key
        (key == nil ? NSCursor.arrow : NSCursor.pointingHand).set()
        drawFrame()
    }

    override func mouseExited(with event: NSEvent) {
        stage?.renderer.hoveredControl = nil
        NSCursor.arrow.set()
        drawFrame()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        // Drawn before the resize shows, so the window never stretches the last size's picture.
        drawFrame(waiting: true)
    }

    /// In step with the display: the frame drawn since the last tick is shown now and the next one started, so
    /// every frame waits one tick to show, never part of one. A frame still being drawn lets this tick pass.
    @objc func tick() {
        guard let window, window.occlusionState.contains(.visible) else { return }
        if inFlight {
            guard frameState.isFinished else { return }
            settle()
        }
        // Let go, a rubber-banded player springs back.
        if let stage, stage.pull != 0, ProcessInfo.processInfo.systemUptime - pulledAt > 0.08 {
            stage.pull = abs(stage.pull) < 0.5 ? 0 : stage.pull * 0.8
            drawFrame()
            return
        }
        // A skin can stop drawing (skins.md § *What a skin costs*): after two frames that came out the same,
        // draw a few times a second to notice what changes on its own, at once for anything the host says.
        if restingFrames >= 2, !needsFrame, Date().timeIntervalSince(lastDrawn) < Self.restInterval { return }
        drawFrame()
    }

    static let restInterval: TimeInterval = 0.25
    /// The queue row a repeat drew for `index`, in skin points.
    func rowFrame(_ index: Int) -> CGRect? {
        var frame: CGRect?
        for scene in [stage?.lastBelow, stage?.lastScene].compactMap({ $0 }) where frame == nil {
            scene.visit { n in
                guard frame == nil, n.type == "repeat" else { return }
                frame = n.children.first { Int(PlexampBuiltins.member($0.entry ?? .void, "queueIndex").number) == index }?.frame
            }
        }
        return frame
    }

    /// Where the pointer went down, and when (`holdToMove` after it).
    var pressedAt: NSPoint?
    var pressedTime: TimeInterval = 0
    /// The queue row being swiped out or held, as the frame draws it (`PlexampSkinContent.swipe`, `.held`).
    var swipe: (index: Int, x: Double, width: Double)? {
        if case .swipe(let index, let x, let width) = gesture { return (index, x, width) }
        return nil
    }
    var held: (index: Int, y: Double)? {
        if case .hold(let index, let y) = gesture { return (index, y) }
        return nil
    }
    /// When the trackpad last pulled the player past its top (`PlexampSkinStage.pull`).
    var pulledAt: TimeInterval = 0
    static let holdToMove: TimeInterval = 0.4
    /// How many frames in a row came out the same as the one before.
    private var restingFrames = 0
    private var lastDrawn = Date.distantPast

    /// Whether two frames are the same picture, byte for byte (`memcmp`: a fraction of a frame's cost).
    nonisolated static func samePixels(_ a: CFData?, _ b: CFData?) -> Bool {
        guard let a, let b, CFDataGetLength(a) == CFDataGetLength(b), let pa = CFDataGetBytePtr(a), let pb = CFDataGetBytePtr(b) else { return false }
        return memcmp(pa, pb, CFDataGetLength(a)) == 0
    }

    func updateSpectrum(_ levels: [Float]) { host.spectrum = levels }

    /// Starts a frame on the frame thread with this moment's inputs, or, while one is being drawn, asks the next
    /// tick for one. `waiting` draws it before returning.
    func drawFrame(waiting: Bool = false) {
        guard waiting || !inFlight else { needsFrame = true; return }
        guard let stage, bounds.width > 1, bounds.height > 1 else { return }
        var content = host.update(stage.machine, window: bounds.size)
        content.swipe = swipe
        content.held = held
        stage.content = content
        let pixelRatio = Double(window?.backingScaleFactor ?? 2), size = bounds.size
        // The title bar the traffic lights sit in, which the skin is drawn under (`safe` keeps clear of it).
        stage.topInset = window.map { $0.frame.height - $0.contentLayoutRect.height } ?? 0
        needsFrame = false
        inFlight = true
        let state = frameState
        state.stage = stage
        frames.async {
            guard let stage = state.stage else { return }
            let started = CFAbsoluteTimeGetCurrent()
            let image = stage.frame(window: size, pixelRatio: pixelRatio)
            let pixels = image?.dataProvider?.data
            let same = image != nil && Self.samePixels(pixels, state.lastPixels)
            if image != nil { state.lastPixels = pixels }
            // One-frame inputs: lit for the frame after their event, then off.
            stage.machine.inputs["dialTick"] = .float(0)
            stage.machine.inputs["seekTap"] = .float(0)
            state.finish((same ? nil : image.flatMap(state.surface), same, stage.machine.takeActions()))
            state.log.note(CFAbsoluteTimeGetCurrent() - started)
        }
        if waiting { settle() }
    }

    /// Waits for the frame being drawn, if any, and shows it: its picture, whether the skin rests, its actions.
    private func settle() {
        guard inFlight else { return }
        frames.sync {}
        let done = frameState.take()
        inFlight = false
        guard let done else { return }
        // A frame the same as the last is not shown again.
        if done.same {
            restingFrames += 1
        } else if let image = done.image {
            restingFrames = 0
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer?.contents = image
            CATransaction.commit()
        }
        lastDrawn = Date()
        for action in done.actions { host.perform(action) }
    }

    // MARK: - Hit testing

    func viewPoint(_ event: NSEvent) -> NSPoint { convert(event.locationInWindow, from: nil) }

    /// What a tap on a text does: its `action`, `""` for nothing; without one, a text showing `{end}`
    /// switches it and one showing the track's words opens the menu (skins.md § `text`: `action`).
    static func textAction(_ n: PlexampSceneNode) -> String {
        if let action = n.node.properties["action"] as? String { return action }
        let text = (n.node.properties["text"] as? String) ?? ""
        if text.contains("{end}") { return "endFormat" }
        if ["{title}", "{artist}", "{album}", "{albumYear}"].contains(where: text.contains) { return "menu" }
        return ""
    }

    static func isControl(_ n: PlexampSceneNode) -> Bool {
        switch n.type {
        case "button", "seek", "seekprint", "volume", "dial": return true
        case "text": return !Self.textAction(n).isEmpty
        default: return n.node.properties["role"] as? String == "button"
        }
    }

    /// The topmost control under a view point: the last drawn wins, a child over its parent; in the
    /// queue's column, or under the player once the page is scrolled into it, the queue's.
    func hit(_ v: NSPoint) -> Hit? {
        guard let stage else { return nil }
        let s = CGFloat(stage.lastMetrics?.scale ?? 1)
        let boxKey = stage.scrollsBox.map { ObjectIdentifier($0.node) }
        let columnScroll = stage.columnScroll
        // `dy` is what the scrolled box adds below it: a point in the box is moved down by its scroll.
        func search(_ n: PlexampSceneNode, _ q: CGPoint, _ dy: CGFloat) -> (PlexampSceneNode, CGFloat)? {
            var inner = dy
            if ObjectIdentifier(n.node) == boxKey {
                guard let frame = stage.scrollsBox?.frame, frame.contains(CGPoint(x: q.x, y: q.y)) else { return nil }
                inner += columnScroll
            }
            let p = CGPoint(x: q.x, y: q.y + inner - dy)
            for child in n.children.reversed() { if let found = search(child, p, inner) { return found } }
            return Self.isControl(n) && n.frame.contains(q) ? (n, dy) : nil
        }
        func found(_ scene: PlexampScene?, origin: CGPoint, scroll: CGFloat) -> Hit? {
            let base = { (v: NSPoint) in CGPoint(x: (v.x - origin.x) / s, y: (v.y - origin.y) / s + scroll) }
            guard let scene, let (node, dy) = search(scene.root, base(v), 0) else { return nil }
            return Hit(node: node, local: { CGPoint(x: base($0).x, y: base($0).y + dy) })
        }
        if let column = stage.columnRect {
            return column.contains(v) ? found(stage.lastBelow, origin: column.origin, scroll: 0)
                                      : found(stage.lastScene, origin: stage.playerRect.origin, scroll: 0)
        }
        let page = stage.lastMetrics?.layoutSize.height ?? 0
        if stage.lastBelow != nil, stage.scroll > 0, v.y / s >= page - stage.scroll {
            return found(stage.lastBelow, origin: .zero, scroll: stage.scroll - page)
        }
        return found(stage.lastScene, origin: .zero, scroll: stage.scroll)
    }

    /// Scrolls the page up into the queue, or back to the player (the `queue` key, skins.md § Actions);
    /// beside the player the queue already shows; NullPlayer's playlist where the skin draws none.
    func toggleQueue() {
        guard let stage, stage.hasQueue else {
            WindowManager.shared.togglePlaylist()
            return
        }
        guard stage.hasBelow else { return }
        let page = stage.lastMetrics?.layoutSize.height ?? 0
        stage.scroll = stage.scroll > 0 ? 0 : min(stage.belowHeight, page)
        drawFrame()
    }

    /// Whether the skin's queue is on screen: beside the player, or the page scrolled into it.
    var isQueueShowing: Bool { stage.map { $0.columnRect != nil || $0.scroll > 0 } ?? false }

    func share(_ p: CGPoint, in n: PlexampSceneNode) -> Double {
        let vertical = n.node.properties["vertical"] as? Bool == true
        let v = vertical ? 1 - (p.y - n.frame.minY) / max(n.frame.height, 1) : (p.x - n.frame.minX) / max(n.frame.width, 1)
        return Double(min(1, max(0, v)))
    }

    static func angle(_ p: CGPoint, _ n: PlexampSceneNode) -> Double {
        // Turns clockwise from the top.
        let a = atan2(Double(p.x - n.frame.midX), -Double(p.y - n.frame.midY)) / (2 * .pi)
        return a < 0 ? a + 1 : a
    }
}

/// What the frame thread works with: the stage it draws, handed over as a frame starts; the last frame's
/// pixels, to tell a skin at rest; and the frame drawn and not yet shown, which the main thread's tick
/// looks for without waiting (locked).
private final class FrameState: @unchecked Sendable {
    typealias Finished = (image: IOSurface?, same: Bool, actions: [PlexampAction])
    var stage: PlexampSkinStage?
    var lastPixels: CFData?
    let log = FrameLog()
    /// The surfaces frames are shown in, reused once the window server is done with one, and the one handed
    /// out last, which may not be on screen yet.
    private var surfaces: [IOSurface] = []
    private var handedOut: IOSurface?
    private let lock = NSLock()
    private var finished: Finished?

    var isFinished: Bool { lock.withLock { finished != nil } }
    func finish(_ frame: Finished) { lock.withLock { finished = frame } }
    func take() -> Finished? {
        lock.withLock {
            defer { finished = nil }
            return finished
        }
    }

    /// A frame copied into a surface the layer shows as it is: in BGRA, Core Animation's order, and tagged
    /// sRGB, so the window server matches its colours to the screen's on the GPU. Given a picture, Core
    /// Animation converts and colour-matches it on the main thread as the layer commits (6 ms of a Glass frame).
    func surface(_ image: CGImage) -> IOSurface? {
        guard let data = image.dataProvider?.data, let bytes = CFDataGetBytePtr(data) else { return nil }
        surfaces.removeAll { $0.width != image.width || $0.height != image.height }
        let surface = surfaces.first { !$0.isInUse && $0 !== handedOut } ?? makeSurface(width: image.width, height: image.height)
        guard let surface else { return nil }
        handedOut = surface
        surface.lock(options: [], seed: nil)
        defer { surface.unlock(options: [], seed: nil) }
        var source = vImage_Buffer(data: UnsafeMutableRawPointer(mutating: bytes), height: vImagePixelCount(image.height),
                                   width: vImagePixelCount(image.width), rowBytes: image.bytesPerRow)
        var target = vImage_Buffer(data: surface.baseAddress, height: source.height, width: source.width, rowBytes: surface.bytesPerRow)
        guard vImagePermuteChannels_ARGB8888(&source, &target, [2, 1, 0, 3], vImage_Flags(kvImageNoFlags)) == kvImageNoError else { return nil }
        return surface
    }

    private func makeSurface(width: Int, height: Int) -> IOSurface? {
        guard surfaces.count < 4, let surface = IOSurface(properties: [.width: width, .height: height, .bytesPerElement: 4,
                                                                    .pixelFormat: kCVPixelFormatType_32BGRA]) else { return nil }
        if let icc = CGColorSpace(name: CGColorSpace.sRGB)?.copyICCData() {
            IOSurfaceSetValue(unsafeBitCast(surface, to: IOSurfaceRef.self), kIOSurfaceColorSpace, icc)
        }
        surfaces.append(surface)
        return surface
    }
}

/// With `PLEXAMP_FRAME_LOG` set, the frame thread logs `PLEXAMP_LIVE fps=… ms=…` every two seconds: frames
/// drawn a second and the mean time each took (`plexamp-skin-guide/reference/harness.md` § *Frame cost*).
private final class FrameLog {
    private let on = ProcessInfo.processInfo.environment["PLEXAMP_FRAME_LOG"] != nil
    private var since = CFAbsoluteTimeGetCurrent(), frames = 0, busy = 0.0

    func note(_ seconds: Double) {
        guard on else { return }
        frames += 1
        busy += seconds
        let now = CFAbsoluteTimeGetCurrent()
        guard now - since >= 2 else { return }
        NSLog("PLEXAMP_LIVE fps=%.1f ms=%.2f", Double(frames) / (now - since), busy * 1000 / Double(frames))
        since = now; frames = 0; busy = 0
    }
}
