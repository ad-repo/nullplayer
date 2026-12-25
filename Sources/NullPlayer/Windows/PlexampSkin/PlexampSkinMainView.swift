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
        case key(PlexampSceneNode)
        case seek(PlexampSceneNode)
        case volume(PlexampSceneNode)
        case dial(PlexampSceneNode, lastAngle: Double, turned: Double)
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
    }

    required init?(coder: NSCoder) { nil }

    var skin: PlexampSkin? {
        didSet {
            stage = skin.map { PlexampSkinStage(skin: $0, shaders: shaders) }
            press = nil
            drawFrame()
        }
    }

    private var needsFrame = true

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        timer?.invalidate()
        guard window != nil else { return }
        // ponytail: one 30 fps clock while the window shows; a skin that is still could draw less often.
        let t = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in self?.tick() }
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
        let p = skinPoint(convert(event.locationInWindow, from: nil))
        let key = control(at: p).map(PlexampRenderer.key)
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
        drawFrame()
    }

    func updateSpectrum(_ levels: [Float]) { MainActor.assumeIsolated { host.spectrum = levels } }

    private func drawFrame() {
        guard let stage, bounds.width > 1, bounds.height > 1 else { return }
        let content = MainActor.assumeIsolated { host.update(stage.machine) }
        stage.content = content
        let scale = window?.backingScaleFactor ?? 2
        if let image = stage.frame(window: bounds.size, pixelRatio: Double(scale)) {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer?.contents = image
            CATransaction.commit()
        }
        // One-frame inputs: lit for the frame after their event, then off.
        stage.machine.inputs["dialTick"] = .float(0)
        stage.machine.inputs["seekTap"] = .float(0)
        let actions = stage.machine.takeActions()
        MainActor.assumeIsolated { for a in actions { host.perform(a) } }
        needsFrame = false
    }

    // MARK: - Hit testing

    /// A view point in the skin's points.
    private func skinPoint(_ p: NSPoint) -> CGPoint {
        let s = CGFloat(stage?.lastMetrics?.scale ?? 1)
        return CGPoint(x: p.x / s, y: p.y / s)
    }

    private static func isControl(_ n: PlexampSceneNode) -> Bool {
        switch n.type {
        case "button", "seek", "seekprint", "volume", "dial": return true
        case "text": return n.node.properties["action"] as? String != nil && (n.node.properties["action"] as? String) != ""
        default: return n.node.properties["role"] as? String == "button"
        }
    }

    /// The topmost control under a point (in the window's skin points): the last drawn wins, a child
    /// over its parent; the queue under the player once the page is scrolled into it.
    private func control(at p: CGPoint) -> PlexampSceneNode? {
        func search(_ n: PlexampSceneNode, _ q: CGPoint) -> PlexampSceneNode? {
            for child in n.children.reversed() { if let hit = search(child, q) { return hit } }
            return Self.isControl(n) && n.frame.contains(q) ? n : nil
        }
        guard let stage else { return nil }
        let scroll = stage.scroll
        let pageHeight = stage.lastMetrics?.layoutSize.height ?? 0
        if let below = stage.lastBelow, scroll > 0, p.y >= pageHeight - scroll {
            return search(below.root, CGPoint(x: p.x, y: p.y - (pageHeight - scroll)))
        }
        return stage.lastScene.flatMap { search($0.root, CGPoint(x: p.x, y: p.y + scroll)) }
    }

    /// Scrolls the page up into the queue, or back to the player (the `queue` key, skins.md § Actions).
    func toggleQueue() {
        guard let stage, stage.hasBelow else {
            MainActor.assumeIsolated { WindowManager.shared.togglePlaylist() }
            return
        }
        let page = stage.lastMetrics?.layoutSize.height ?? 0
        stage.scroll = stage.scroll > 0 ? 0 : min(stage.belowHeight, page)
        drawFrame()
    }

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
        let p = skinPoint(convert(event.locationInWindow, from: nil))
        guard let n = control(at: p) else {
            window?.performDrag(with: event)
            return
        }
        switch n.type {
        case "seek", "seekprint":
            press = .seek(n)
            MainActor.assumeIsolated { host.scrubPosition = share(p, in: n) }
        case "volume":
            press = .volume(n)
            MainActor.assumeIsolated { host.setVolume(share(p, in: n)) }
        case "dial":
            press = .dial(n, lastAngle: Self.angle(p, n), turned: 0)
            stage?.machine.inputs["dialTouch"] = .float(1)
            stage?.machine.inputs["dialAt"] = .float(Self.angle(p, n))
        default:
            press = .key(n)
        }
        stage?.renderer.pressedControl = PlexampRenderer.key(n)
        drawFrame()
    }

    override func mouseDragged(with event: NSEvent) {
        let p = skinPoint(convert(event.locationInWindow, from: nil))
        switch press {
        case .seek(let n): MainActor.assumeIsolated { host.scrubPosition = share(p, in: n) }
        case .volume(let n): MainActor.assumeIsolated { host.setVolume(share(p, in: n)) }
        case .dial(let n, let last, let turned):
            let a = Self.angle(p, n)
            var d = a - last
            if d > 0.5 { d -= 1 } else if d < -0.5 { d += 1 }
            let detent = 1.0 / 30
            var total = turned + d
            let machine = stage?.machine
            machine?.inputs["dialAt"] = .float(a)
            while abs(total) >= detent {
                let step = total > 0 ? 1.0 : -1.0
                total -= step * detent
                turnDial(n, by: step)
            }
            press = .dial(n, lastAngle: a, turned: total)
        default: break
        }
        drawFrame()
    }

    /// One detent of a dial: the volume a 32nd, the position 2 s (dial: `targets`, `select`).
    private func turnDial(_ n: PlexampSceneNode, by step: Double) {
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
        let p = skinPoint(convert(event.locationInWindow, from: nil))
        defer {
            press = nil
            stage?.renderer.pressedControl = nil
            stage?.machine.inputs["dialTouch"] = .float(0)
            drawFrame()
        }
        switch press {
        case .seek(let n):
            MainActor.assumeIsolated {
                host.seek(toShare: share(p, in: n))
                host.scrubPosition = nil
            }
        case .key(let n) where n.frame.contains(p):
            activate(n, at: p)
        default:
            break
        }
    }

    /// A key let go over itself: its action, or its `onTap` for a node with a role.
    private func activate(_ n: PlexampSceneNode, at p: CGPoint) {
        guard let machine = stage?.machine else { return }
        machine.externals["item"] = n.entry ?? .void
        if n.node.properties["role"] as? String == "button" {
            machine.runHandler("onTap", [.record(["node": .node(0), "pos": .vector(SIMD4(Double(p.x), Double(p.y), 0, 0), 2)])])
        }
        let action = n.node.value("action", machine: machine)?.text ?? ""
        guard !action.isEmpty else { return }
        let viewPoint = NSPoint(x: n.frame.midX * CGFloat(stage?.lastMetrics?.scale ?? 1), y: n.frame.maxY * CGFloat(stage?.lastMetrics?.scale ?? 1))
        MainActor.assumeIsolated {
            _ = host.perform(action, entry: n.entry, machine: machine, menuAt: { [weak self] in self?.onMenu?(viewPoint) },
                             queue: { [weak self] in self?.toggleQueue() })
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        onMenu?(convert(event.locationInWindow, from: nil))
    }

    override func scrollWheel(with event: NSEvent) {
        let p = skinPoint(convert(event.locationInWindow, from: nil))
        guard let n = control(at: p), n.type == "dial" || n.type == "volume" else {
            // Anywhere else the wheel scrolls the page, the player up into its queue.
            guard let stage, stage.hasBelow else { return }
            let s = CGFloat(stage.lastMetrics?.scale ?? 1)
            stage.scroll -= (event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * 12) / s
            drawFrame()
            return
        }
        let step: Double = event.scrollingDeltaY > 0 ? 1 : event.scrollingDeltaY < 0 ? -1 : 0
        guard step != 0 else { return }
        switch n.type {
        case "dial": turnDial(n, by: step)
        case "volume": MainActor.assumeIsolated { host.setVolume(host.volume + step / 32) }
        default: return
        }
        drawFrame()
    }
}
