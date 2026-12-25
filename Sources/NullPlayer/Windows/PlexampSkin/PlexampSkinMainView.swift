import AppKit

/// The Plexamp player's one view: it runs the skin a frame at a time (the host's inputs, the program,
/// the layout, the paint) and takes the pointer: a key's action or `onTap`, the seek bar, the volume,
/// a dial. Anywhere else a press drags the window.
final class PlexampSkinMainView: NSView {
    private let shaders = PlexampShaderRuntime()
    private(set) var stage: PlexampSkinStage?
    let host = MainActor.assumeIsolated { PlexampSkinHost() }
    private var timer: Timer?
    /// The control a press went down on, and how it is being moved.
    private var press: Press?
    /// Asked to open the player's menu at a point in the view.
    var onMenu: ((NSPoint) -> Void)?

    private enum Press {
        case key(Hit)
        case seek(Hit)
        case volume(Hit)
        case dial(Hit, lastAngle: Double, turned: Double)
    }

    /// A control under the pointer, and how a view point maps into the skin points its frame is in
    /// (the player's part or the queue's, scrolled), kept for the drag that follows.
    private struct Hit {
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
        MainActor.assumeIsolated { host.onContentChange = { [weak self] in self?.needsFrame = true } }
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
    static func zoom(_ uiScale: CGFloat) -> Double { 0.8 * Double(max(0.1, uiScale)) }

    var skin: PlexampSkin? {
        didSet {
            stage = skin.map { PlexampSkinStage(skin: $0, shaders: shaders) }
            stage?.zoom = Self.zoom(uiScale)
            press = nil
            accessibilityElements = [:]
            drawFrame()
            // A screen reader keeps the last skin's elements until told the layout changed.
            NSAccessibility.post(element: self, notification: .layoutChanged)
        }
    }

    private var needsFrame = true
    /// Kept across `accessibilityChildren()` calls, by control, so VoiceOver's focus survives a frame;
    /// a new skin drops them.
    var accessibilityElements: [PlexampRenderer.ControlKey: PlexampSkinAccessibilityElement] = [:]

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        timer?.invalidate()
        guard window != nil else { return }
        // 60 fps while anything moves; a skin at rest draws a few times a second (`tick`).
        let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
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
        drawFrame()
    }

    private func tick() {
        guard let window, window.occlusionState.contains(.visible) else { return }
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
    private func rowFrame(_ index: Int) -> CGRect? {
        var frame: CGRect?
        for scene in [stage?.lastBelow, stage?.lastScene].compactMap({ $0 }) where frame == nil {
            scene.visit { n in
                guard frame == nil, n.type == "repeat" else { return }
                frame = n.children.first { Int(PlexampBuiltins.member($0.entry ?? .void, "queueIndex").number) == index }?.frame
            }
        }
        return frame
    }

    /// Where the pointer went down, and the queue row being swiped out (`PlexampSkinContent.swipe`).
    private var pressedAt: NSPoint?
    private var swipe: (index: Int, x: Double, width: Double)?
    /// The row held and dragged to a new place, and when the press began (`holdToMove` after it).
    private var held: (index: Int, y: Double)?
    private var pressedTime: TimeInterval = 0
    /// When the trackpad last pulled the player past its top (`PlexampSkinStage.pull`).
    private var pulledAt: TimeInterval = 0
    static let holdToMove: TimeInterval = 0.4
    /// How many frames in a row came out the same as the one before, and that frame's pixels.
    private var restingFrames = 0
    private var lastPixels: CFData?
    private var lastDrawn = Date.distantPast

    /// Whether two frames are the same picture, byte for byte (`memcmp`: a fraction of a frame's cost).
    static func samePixels(_ a: CFData?, _ b: CFData?) -> Bool {
        guard let a, let b, CFDataGetLength(a) == CFDataGetLength(b), let pa = CFDataGetBytePtr(a), let pb = CFDataGetBytePtr(b) else { return false }
        return memcmp(pa, pb, CFDataGetLength(a)) == 0
    }

    func updateSpectrum(_ levels: [Float]) { MainActor.assumeIsolated { host.spectrum = levels } }

    func drawFrame() {
        guard let stage, bounds.width > 1, bounds.height > 1 else { return }
        var content = MainActor.assumeIsolated { host.update(stage.machine, window: bounds.size) }
        content.swipe = swipe
        content.held = held
        stage.content = content
        let scale = window?.backingScaleFactor ?? 2
        // The title bar the traffic lights sit in, which the skin is drawn under (`safe` keeps clear of it).
        stage.topInset = window.map { $0.frame.height - $0.contentLayoutRect.height } ?? 0
        if let image = stage.frame(window: bounds.size, pixelRatio: Double(scale)) {
            let pixels = image.dataProvider?.data
            restingFrames = Self.samePixels(pixels, lastPixels) ? restingFrames + 1 : 0
            lastPixels = pixels
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer?.contents = image
            CATransaction.commit()
        }
        lastDrawn = Date()
        // One-frame inputs: lit for the frame after their event, then off.
        stage.machine.inputs["dialTick"] = .float(0)
        stage.machine.inputs["seekTap"] = .float(0)
        let actions = stage.machine.takeActions()
        MainActor.assumeIsolated { for a in actions { host.perform(a) } }
        needsFrame = false
    }

    // MARK: - Hit testing

    private func viewPoint(_ event: NSEvent) -> NSPoint { convert(event.locationInWindow, from: nil) }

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
    private func hit(_ v: NSPoint) -> Hit? {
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
            MainActor.assumeIsolated { WindowManager.shared.togglePlaylist() }
            return
        }
        guard stage.hasBelow else { return }
        let page = stage.lastMetrics?.layoutSize.height ?? 0
        stage.scroll = stage.scroll > 0 ? 0 : min(stage.belowHeight, page)
        drawFrame()
    }

    /// Whether the skin's queue is on screen: beside the player, or the page scrolled into it.
    var isQueueShowing: Bool { stage.map { $0.columnRect != nil || $0.scroll > 0 } ?? false }

    private func share(_ p: CGPoint, in n: PlexampSceneNode) -> Double {
        let vertical = n.node.properties["vertical"] as? Bool == true
        let v = vertical ? 1 - (p.y - n.frame.minY) / max(n.frame.height, 1) : (p.x - n.frame.minX) / max(n.frame.width, 1)
        return Double(min(1, max(0, v)))
    }

    private static func angle(_ p: CGPoint, _ n: PlexampSceneNode) -> Double {
        // Turns clockwise from the top.
        let a = atan2(Double(p.x - n.frame.midX), -Double(p.y - n.frame.midY)) / (2 * .pi)
        return a < 0 ? a + 1 : a
    }

    // MARK: - The pointer

    override func mouseDown(with event: NSEvent) {
        // The host's round close button (`PlexampSkinStage.hostCloseRect`) does what a skin's `close` key does.
        if let stage, let r = stage.hostCloseRect, r.contains(viewPoint(event)) {
            MainActor.assumeIsolated { _ = host.perform("close", entry: nil, machine: stage.machine, menuAt: { _ in }, queue: {}) }
            return
        }
        guard let h = hit(viewPoint(event)) else {
            window?.performDrag(with: event)
            return
        }
        let n = h.node, p = h.local(viewPoint(event))
        pressedAt = viewPoint(event)
        pressedTime = ProcessInfo.processInfo.systemUptime
        switch n.type {
        case "seek", "seekprint":
            press = .seek(h)
            MainActor.assumeIsolated { host.scrubPosition = share(p, in: n) }
        case "volume":
            press = .volume(h)
            MainActor.assumeIsolated { host.setVolume(share(p, in: n)) }
        case "dial":
            press = .dial(h, lastAngle: Self.angle(p, n), turned: 0)
            stage?.machine.inputs["dialTouch"] = .float(1)
            stage?.machine.inputs["dialAt"] = .float(Self.angle(p, n))
        default:
            press = .key(h)
        }
        stage?.renderer.pressedControl = PlexampRenderer.key(n)
        drawFrame()
    }

    override func mouseDragged(with event: NSEvent) {
        let v = viewPoint(event)
        switch press {
        case .seek(let h): MainActor.assumeIsolated { host.scrubPosition = share(h.local(v), in: h.node) }
        case .volume(let h): MainActor.assumeIsolated { host.setVolume(share(h.local(v), in: h.node)) }
        case .dial(let h, let last, let turned):
            let a = Self.angle(h.local(v), h.node)
            var d = a - last
            if d > 0.5 { d -= 1 } else if d < -0.5 { d += 1 }
            let detent = 1.0 / 30
            var total = turned + d
            stage?.machine.inputs["dialAt"] = .float(a)
            while abs(total) >= detent {
                let step = total > 0 ? 1.0 : -1.0
                total -= step * detent
                turnDial(h.node, by: step)
            }
            press = .dial(h, lastAngle: a, turned: total)
        case .key(let h):
            // A row still to play dragged right to left is swiped out of the queue (skins.md § *A play queue*).
            guard let stage, let entry = h.node.entry, let start = pressedAt else { break }
            let index = Int(PlexampBuiltins.member(entry, "queueIndex").number)
            let s = CGFloat(stage.lastMetrics?.scale ?? 1)
            let dx = (v.x - start.x) / s, dy = (v.y - start.y) / s
            // Held a moment and then dragged, a row moves (skins.md § *A play queue*); a party's host swipes only.
            if held != nil || (swipe == nil && ProcessInfo.processInfo.systemUptime - pressedTime >= Self.holdToMove && abs(dy) > 4) {
                held = (index, Double(dy))
                stage.renderer.pressedControl = nil
                break
            }
            guard swipe != nil || (dx < -6 && abs(dx) > abs(dy) * 1.5),
                  index > MainActor.assumeIsolated({ WindowManager.shared.audioEngine.currentIndex }) else { break }
            swipe = (index, Double(min(0, dx)), Double(rowFrame(index)?.width ?? h.node.frame.width))
            stage.renderer.pressedControl = nil
        default: break
        }
        drawFrame()
    }

    /// One detent of a dial: the volume a 32nd, the position 2 s (dial: `targets`, `select`).
    func turnDial(_ n: PlexampSceneNode, by step: Double) {
        guard let machine = stage?.machine else { return }
        machine.inputs["dialTick"] = .float(1)
        machine.inputs["dialDir"] = .float(step)
        machine.inputs["dialTurn"] = .float(machine.inputs["dialTurn"].number + step)
        let targets: [String]
        switch n.node.properties["targets"] {
        case let list as [String]: targets = list
        case let one as String: targets = [one]
        default: targets = ["volume"]
        }
        var index = 0
        if let select = n.node.properties["select"] as? String { index = Int(machine[select].number) }
        let target = targets.isEmpty ? "volume" : targets[min(max(index, 0), targets.count - 1)]
        MainActor.assumeIsolated {
            switch target {
            case "volume": host.setVolume(host.volume + step / 32)
            case "seek":
                let duration = machine.inputs["duration"].number
                if duration > 0 { host.seek(toShare: (machine.inputs["position"].number + step * 2) / duration) }
            default:
                if target.hasPrefix("var:") {
                    let name = String(target.dropFirst(4))
                    machine[name] = .float(machine[name].number + step)
                }
            }
        }
    }

    override func mouseUp(with event: NSEvent) {
        let v = viewPoint(event)
        defer {
            press = nil
            stage?.renderer.pressedControl = nil
            stage?.machine.inputs["dialTouch"] = .float(0)
            drawFrame()
        }
        if let h = held {
            held = nil
            // Its new place: as many rows on as the drag went, by the row's own height.
            let rowHeight = rowFrame(h.index)?.height ?? 1
            let target = h.index + Int((h.y / Double(max(rowHeight, 1))).rounded())
            MainActor.assumeIsolated {
                let engine = WindowManager.shared.audioEngine
                let to = min(max(0, target), engine.playlist.count - 1)
                if to != h.index { engine.moveTrack(from: h.index, to: to) }
            }
            return
        }
        if let s = swipe {
            swipe = nil
            if s.x / max(s.width, 1) <= -PlexampSkinContent.swipeArms {
                MainActor.assumeIsolated { PlaylistMenuBuilder.removeTracks(at: [s.index]) }
            }
            return
        }
        switch press {
        case .seek(let h):
            MainActor.assumeIsolated {
                host.seek(toShare: share(h.local(v), in: h.node))
                host.scrubPosition = nil
            }
        case .key(let h) where h.node.frame.contains(h.local(v)):
            activate(h.node, at: h.local(v), viewPoint: v)
        default:
            break
        }
    }

    /// A key let go over itself: its action, or its `onTap` for a node with a role.
    func activate(_ n: PlexampSceneNode, at p: CGPoint, viewPoint: NSPoint) {
        guard let machine = stage?.machine else { return }
        machine.externals["item"] = n.entry ?? .void
        if n.node.properties["role"] as? String == "button" {
            machine.runHandler("onTap", [.record(["node": .node(0), "pos": .vector(SIMD4(Double(p.x), Double(p.y), 0, 0), 2)])])
        }
        let action = n.type == "text" ? Self.textAction(n) : (n.node.value("action", machine: machine)?.text ?? "")
        guard !action.isEmpty else { return }
        MainActor.assumeIsolated {
            _ = host.perform(action, entry: n.entry, machine: machine, menuAt: { [weak self] menu in
                guard let self else { return }
                if let menu { menu.popUp(positioning: nil, at: viewPoint, in: self) } else { self.onMenu?(viewPoint) }
            },
                             queue: { [weak self] in self?.toggleQueue() })
        }
    }

    /// A right-click on a queue row opens NullPlayer's playlist menu for it; anywhere else the skin's menu.
    override func rightMouseDown(with event: NSEvent) {
        let at = convert(event.locationInWindow, from: nil)
        if let entry = hit(at)?.node.entry {
            let row = Int(PlexampBuiltins.member(entry, "queueIndex").number)
            if MainActor.assumeIsolated({ WindowManager.shared.audioEngine.playlist.indices.contains(row) }) {
                MainActor.assumeIsolated { queueMenu.menu(row: row) }.popUp(positioning: nil, at: at, in: self)
                return
            }
        }
        onMenu?(at)
    }
    private lazy var queueMenu = MainActor.assumeIsolated { PlexampQueueMenuTarget() }

    override func scrollWheel(with event: NSEvent) {
        let v = viewPoint(event)
        guard let stage else { return }
        let s = CGFloat(stage.lastMetrics?.scale ?? 1)
        let delta = (event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * 12) / s
        guard let h = hit(v), h.node.type == "dial" || h.node.type == "volume" else {
            // A trackpad pulling the player down past its top rubber-bands it (skins.md § `bleed`).
            let overPlayer = stage.columnRect.map { !$0.contains(v) } ?? true
            if event.hasPreciseScrollingDeltas, overPlayer, stage.scroll <= 0, delta > 0 || stage.pull > 0 {
                stage.pull = min(160, max(0, stage.pull + delta * 0.5))
                pulledAt = ProcessInfo.processInfo.systemUptime
                drawFrame()
                return
            }
            // And pushed up past the end of its queue below.
            if event.hasPreciseScrollingDeltas, stage.columnRect == nil, stage.atPageEnd, delta < 0 || stage.pull < 0 {
                stage.pull = max(-160, min(0, stage.pull + delta * 0.5))
                pulledAt = ProcessInfo.processInfo.systemUptime
                drawFrame()
                return
            }
            if let column = stage.columnRect {
                // Beside the player only the column's rows scroll.
                guard column.contains(v) else { return }
                stage.columnScroll -= delta
                stage.columnScrolledAt = Date()
            } else {
                // Below it, the page: the player up into its queue.
                guard stage.hasBelow else { return }
                stage.scroll -= delta
            }
            drawFrame()
            return
        }
        let step: Double = event.scrollingDeltaY > 0 ? 1 : event.scrollingDeltaY < 0 ? -1 : 0
        guard step != 0 else { return }
        switch h.node.type {
        case "dial": turnDial(h.node, by: step)
        case "volume": MainActor.assumeIsolated { host.setVolume(host.volume + step / 32) }
        default: return
        }
        drawFrame()
    }
}
