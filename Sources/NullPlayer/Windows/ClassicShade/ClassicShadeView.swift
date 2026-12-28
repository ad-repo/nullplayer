import AppKit

/// A rolled-up Classic window's content (`SkinElements.Windowshade`): the window's own view steps
/// aside for it while it is rolled up (`ClassicShadeController`), so that view never has to lay
/// itself out in 14 pixels.
final class ClassicShadeView: NSView {
    private typealias Shade = SkinElements.Windowshade

    let kind: ClassicShadeWindow
    /// The window's own view, which goes on answering its keys and dropped files.
    private let fullView: NSView
    /// Acts for the main window's buttons.
    var press: ((ButtonType) -> Void)?

    private var time: TimeInterval = 0
    private var duration: TimeInterval = 0
    private var levels: [Float] = []
    private var pressed: Shade.Control?
    private var draggedPosition: CGFloat?
    private var isDraggingWindow = false
    private var windowDragStartPoint: NSPoint = .zero
    private var isHighlighted = false
    private var scrollStepper = ScrollWheelStepper()
    private var volumeTimer: Timer?
    private var shownVolume: (Float, Float) = (-1, 0)

    init(kind: ClassicShadeWindow, fullView: NSView) {
        self.kind = kind
        self.fullView = fullView
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .duringViewResize
        registerForDraggedTypes(fullView.registeredDraggedTypes)
        setAccessibilityRole(.group)
        setAccessibilityIdentifier("\(kind.rawValue)Windowshade")
        setAccessibilityLabel("Rolled-up \(kind == .main ? "main window" : kind.rawValue)")

        let center = NotificationCenter.default
        for name: Notification.Name in [.audioPlaybackStateChanged, .audioTrackDidChange, .timeDisplayModeDidChange] {
            center.addObserver(self, selector: #selector(refresh), name: name, object: nil)
        }
        center.addObserver(self, selector: #selector(highlightDidChange(_:)), name: .connectedWindowHighlightDidChange, object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit { volumeTimer?.invalidate() }

    // MARK: - What it shows

    @objc private func refresh() { needsDisplay = true }

    @objc private func highlightDidChange(_ notification: Notification) {
        let windows = notification.userInfo?["highlightedWindows"] as? Set<NSWindow> ?? []
        let highlighted = windows.contains { $0 === window }
        guard highlighted != isHighlighted else { return }
        isHighlighted = highlighted
        needsDisplay = true
    }

    func updateTime(current: TimeInterval, duration: TimeInterval) {
        guard draggedPosition == nil, Int(current) != Int(time) || duration != self.duration
                || abs(current - time) >= 1 else { return }
        time = current
        self.duration = duration
        needsDisplay = true
    }

    func updateSpectrum(_ levels: [Float]) {
        self.levels = levels
        if window != nil { setNeedsDisplay(viewRect(of: Shade.Main.visualization)) }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        volumeTimer?.invalidate()
        volumeTimer = nil
        pressed = nil
        isDraggingWindow = false
        draggedPosition = nil
        guard window != nil, kind == .equalizer else { return }
        // ponytail: nothing announces a volume or balance change, so the thumbs look 4 times a second;
        // drop this if `AudioEngine` ever posts one.
        volumeTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            guard let self, self.window?.isVisible == true else { return }
            let engine = WindowManager.shared.audioEngine
            if self.shownVolume != (engine.volume, engine.balance) { self.needsDisplay = true }
        }
    }

    // MARK: - Geometry

    /// View points per skin pixel. The two differ by what rounding the window's size leaves.
    private var scale: CGSize {
        let across = kind == .playlist ? WindowManager.shared.playlistChromeScale : bounds.width / Shade.width
        return CGSize(width: max(0.01, across), height: max(0.01, bounds.height / Shade.height))
    }

    private var skinWidth: CGFloat { kind == .playlist ? bounds.width / scale.width : Shade.width }

    private func skinPoint(_ event: NSEvent) -> NSPoint {
        let point = convert(event.locationInWindow, from: nil)
        return NSPoint(x: point.x / scale.width, y: (bounds.height - point.y) / scale.height)
    }

    private func viewRect(of rect: NSRect) -> NSRect {
        NSRect(x: rect.minX * scale.width, y: bounds.height - rect.maxY * scale.height,
               width: rect.width * scale.width, height: rect.height * scale.height).insetBy(dx: -1, dy: -1)
    }

    // MARK: - Drawing

    private var state: SkinRenderer.WindowshadeState {
        let wm = WindowManager.shared, engine = wm.audioEngine
        var state = SkinRenderer.WindowshadeState(isActive: window?.isKeyWindow ?? true, pressed: pressed)
        switch kind {
        case .main:
            state.position = draggedPosition ?? (duration > 0 ? CGFloat(time / duration) : nil)
            let shown = draggedPosition.map { TimeInterval($0) * duration } ?? time
            state.time = wm.timeDisplayMode == .remaining && duration > 0 ? shown - duration : shown
            state.levels = levels
        case .equalizer:
            state.volume = CGFloat(engine.volume)
            state.balance = CGFloat(engine.balance + 1) / 2
        case .playlist:
            guard engine.playlist.indices.contains(engine.currentIndex) else { break }
            let track = engine.playlist[engine.currentIndex]
            state.title = "\(engine.currentIndex + 1). \(EQProfileResolver.shared.queueTitle(for: track))"
            if let length = track.duration, length > 0 { state.length = PlaylistView.clock(Int(length), hours: false) }
        }
        return state
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        if kind == .equalizer {
            let engine = WindowManager.shared.audioEngine
            shownVolume = (engine.volume, engine.balance)
        }
        context.saveGState()
        context.translateBy(x: 0, y: bounds.height)
        context.scaleBy(x: scale.width, y: -scale.height)
        SkinRenderer.current.drawWindowshade(kind, state: state, width: skinWidth, in: context)
        context.restoreGState()
        if isHighlighted {
            NSColor.white.withAlphaComponent(0.15).setFill()
            bounds.fill()
        }
    }

    // MARK: - Mouse

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        let point = skinPoint(event)
        if let control = Shade.control(at: point, of: kind, width: skinWidth) {
            pressed = control
            if control.isSlider { drag(control, to: point.x) }
            needsDisplay = true
            return
        }
        // An odd count is the first click of the next double-click.
        if event.clickCount.isMultiple(of: 2) {
            WindowManager.shared.setRolledUp(false, kind)
            return
        }
        guard let window else { return }
        isDraggingWindow = true
        windowDragStartPoint = event.locationInWindow
        WindowManager.shared.windowWillStartDragging(window, fromTitleBar: true)
    }

    override func mouseDragged(with event: NSEvent) {
        if let pressed, pressed.isSlider {
            drag(pressed, to: skinPoint(event).x)
            needsDisplay = true
        } else if isDraggingWindow, let window {
            let point = event.locationInWindow
            let origin = NSPoint(x: window.frame.minX + point.x - windowDragStartPoint.x,
                                 y: window.frame.minY + point.y - windowDragStartPoint.y)
            window.setFrameOrigin(WindowManager.shared.windowWillMove(window, to: origin))
        }
    }

    override func mouseUp(with event: NSEvent) {
        if isDraggingWindow, let window {
            isDraggingWindow = false
            WindowManager.shared.windowDidFinishDragging(window)
        }
        guard let control = pressed else { return }
        pressed = nil
        needsDisplay = true
        if let position = draggedPosition {
            draggedPosition = nil
            seek(to: position)
        } else if !control.isSlider, Shade.control(at: skinPoint(event), of: kind, width: skinWidth) == control {
            perform(control)
        }
    }

    private func drag(_ control: Shade.Control, to x: CGFloat) {
        guard let track = Shade.track(of: control) else { return }
        let value = Shade.value(at: x, in: track)
        let engine = WindowManager.shared.audioEngine
        switch control {
        case .position: draggedPosition = duration > 0 ? value : nil
        case .volume: engine.volume = Float(value)
        // Half a thumb's travel either side of the middle is the middle.
        case .balance: engine.balance = abs(value - 0.5) < 0.04 ? 0 : Float(value * 2 - 1)
        default: break
        }
    }

    private func seek(to position: CGFloat) {
        let wm = WindowManager.shared
        time = duration * TimeInterval(position)
        if wm.isVideoActivePlayback {
            wm.seekVideo(to: time)
        } else {
            wm.audioEngine.seek(to: time)
        }
    }

    private func perform(_ control: Shade.Control) {
        switch control {
        case .shade: WindowManager.shared.setRolledUp(false, kind)
        case .close: if let press { press(.close) } else { window?.close() }
        case .menu: press?(.menu)
        case .minimize: press?(.minimize)
        case .previous: press?(.previous)
        case .play: press?(.play)
        case .pause: press?(.pause)
        case .stop: press?(.stop)
        case .next: press?(.next)
        case .eject: press?(.eject)
        case .position, .volume, .balance: break
        }
    }

    override func scrollWheel(with event: NSEvent) {
        let steps = scrollStepper.steps(for: event)
        guard steps != 0, kind != .playlist else { return }
        MainWindowKeys.stepVolume(steps)
        needsDisplay = true
    }

    // MARK: - What the full view goes on doing

    override var acceptsFirstResponder: Bool { true }
    override func keyDown(with event: NSEvent) { fullView.keyDown(with: event) }
    override func menu(for event: NSEvent) -> NSMenu? { ContextMenuBuilder.buildMenu() }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { fullView.draggingEntered(sender) }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool { fullView.performDragOperation(sender) }
}

/// The controller of a Classic window that rolls up. `WindowManager` decides when
/// (`setRolledUp`); the controller puts the matching view in the window.
protocol ClassicShadeController: NSWindowController {
    var shadeKind: ClassicShadeWindow { get }
    var fullView: NSView { get }
    var shadeView: ClassicShadeView { get }
}

extension ClassicShadeController {
    /// The view for the state `WindowManager` has the window in.
    func syncShade() {
        let view = WindowManager.shared.isRolledUp(shadeKind) ? shadeView : fullView
        guard let window, window.contentView !== view else { return }
        window.contentView = view
        window.makeFirstResponder(view)
        view.markSubtreeForDisplayAndLayout()
    }
}
