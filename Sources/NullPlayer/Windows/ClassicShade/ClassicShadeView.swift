import AppKit

/// A rolled-up Classic window's content (`SkinElements.Windowshade`): the window's own view steps
/// aside for it while it is rolled up (`ClassicShadeController`), so that view never has to lay
/// itself out in 14 pixels.
final class ClassicShadeView: NSView {
    private typealias Shade = SkinElements.Windowshade

    let kind: ClassicShadeWindow
    /// The window's own view, which goes on answering its keys and dropped files.
    private let fullView: NSView
    /// The full view's visualizer levels, nil while it shows none: one copy, so a paused picture is the same rolled up and down.
    private let levels: () -> [Float]?
    /// What the window does for each button but the roll-up one.
    private let press: (ButtonType) -> Void

    private var time: TimeInterval = 0
    private var duration: TimeInterval = 0
    private var pressed: Shade.Control?
    private var draggedPosition: CGFloat?
    private var lastSeekTime: Date?
    private var isDraggingWindow = false
    private var windowDragStartPoint: NSPoint = .zero
    private var isHighlighted = false
    private var scrollStepper = ScrollWheelStepper()
    private var volumeTimer: Timer?
    let tooltips = ClassicTooltips()
    /// One for each control, kept: a screen reader acts on the one it was handed before.
    private lazy var accessibilityElements = Shade.controls(of: kind, width: skinWidth).map { accessibilityElement(for: $0.control) }
    private var shownVolume: (Float, Float) = (-1, 0)

    init(kind: ClassicShadeWindow, fullView: NSView, levels: @escaping () -> [Float]? = { nil },
         press: @escaping (ButtonType) -> Void) {
        self.kind = kind
        self.fullView = fullView
        self.levels = levels
        self.press = press
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .duringViewResize
        registerForDraggedTypes(fullView.registeredDraggedTypes)
        setAccessibilityRole(.group)
        setAccessibilityIdentifier("\(kind.rawValue)Windowshade")
        setAccessibilityLabel("Rolled-up \(kind == .main ? "main window" : kind.rawValue)")

        let center = NotificationCenter.default
        for name: Notification.Name in [.audioPlaybackStateChanged, .audioTrackDidChange, .timeDisplayModeDidChange,
                                        .init("MainWindowVisChanged")] {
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
        // As the full view does, wait out the times from before a seek, and ignore one that isn't a number.
        guard draggedPosition == nil, current.isFinite,
              lastSeekTime.map({ Date().timeIntervalSince($0) >= 0.3 }) ?? true else { return }
        let duration = duration.isFinite ? duration : 0
        guard current.rounded(.down) != time.rounded(.down) || duration != self.duration
                || abs(current - time) >= 1 else { return }
        time = current
        self.duration = duration
        needsDisplay = true
    }

    /// Nothing plays any more, whatever was sought or is being dragged.
    func clearTime() {
        time = 0
        duration = 0
        draggedPosition = nil
        lastSeekTime = nil
        needsDisplay = true
    }

    func spectrumDidChange() {
        if window != nil { setNeedsDisplay(viewRect(of: Shade.Main.visualization).insetBy(dx: -1, dy: -1)) }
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

    var skinWidth: CGFloat { kind == .playlist ? bounds.width / scale.width : Shade.width }

    private func skinPoint(_ event: NSEvent) -> NSPoint {
        let point = convert(event.locationInWindow, from: nil)
        return NSPoint(x: point.x / scale.width, y: (bounds.height - point.y) / scale.height)
    }

    func viewRect(of rect: NSRect) -> NSRect {
        NSRect(x: rect.minX * scale.width, y: bounds.height - rect.maxY * scale.height,
               width: rect.width * scale.width, height: rect.height * scale.height)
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
            state.levels = levels()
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
        placeTooltips()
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
        } else if case .button(let button) = control,
                  Shade.control(at: skinPoint(event), of: kind, width: skinWidth) == control {
            activate(button)
        }
    }

    private func activate(_ button: ButtonType) {
        if button == .shade { WindowManager.shared.setRolledUp(false, kind) } else { press(button) }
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
        // The length now: the song may have changed since the drag began.
        let length = wm.isVideoActivePlayback ? wm.videoDuration : wm.audioEngine.duration
        guard length > 0, length.isFinite else {
            duration = 0
            return
        }
        duration = length
        time = duration * TimeInterval(position)
        lastSeekTime = Date()
        if wm.isVideoActivePlayback {
            wm.seekVideo(to: time)
        } else {
            wm.audioEngine.seek(to: time)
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
    override func keyDown(with event: NSEvent) {
        // The Delete keys would remove rows that can't be seen.
        if kind == .playlist, [51, 117].contains(event.keyCode) { return }
        fullView.keyDown(with: event)
        needsDisplay = true  // The key may have changed the visualization, which paused sends nothing new.
    }
    override func menu(for event: NSEvent) -> NSMenu? {
        // The playlist's looks up the row under the pointer, and the strip has none.
        (fullView as? PlaylistView)?.menu(clickedRow: nil) ?? fullView.menu(for: event)
    }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { fullView.draggingEntered(sender) }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool { fullView.performDragOperation(sender) }
}

// MARK: - Accessibility

extension ClassicShadeView {
    /// The strip's controls, which are drawn and not views, as the full main window's are.
    override func accessibilityChildren() -> [Any]? {
        guard let window else { return [] }
        return zip(accessibilityElements, Shade.controls(of: kind, width: skinWidth)).map { element, control in
            element.setAccessibilityFrame(window.convertToScreen(convert(viewRect(of: control.rect), to: nil)))
            return element
        }
    }

    private func accessibilityElement(for control: Shade.Control) -> ClassicShadeAccessibilityElement {
        let element = ClassicShadeAccessibilityElement()
        element.setAccessibilityElement(true)
        element.setAccessibilityParent(self)
        element.setAccessibilityLabel(Self.accessibilityLabel(of: control))
        let name: String
        if case .button(let button) = control {
            name = "\(button)Button"
            element.setAccessibilityRole(.button)
            element.press = { [weak self] in self?.activate(button) }
        } else {
            name = "\(control)Slider"
            element.setAccessibilityRole(.slider)
            element.value = { [weak self] in self?.value(of: control) ?? 0 }
            element.step = { [weak self] in self?.step(control, by: $0) }
        }
        element.setAccessibilityIdentifier("\(kind.rawValue)Windowshade.\(name)")
        return element
    }

    private func value(of slider: Shade.Control) -> CGFloat {
        let state = state
        return slider == .volume ? state.volume : slider == .balance ? state.balance : state.position ?? 0
    }

    /// A step up (1) or down (-1): the volume's and balance's as the scroll wheel's on the full window, the song's a twentieth.
    private func step(_ slider: Shade.Control, by direction: Int) {
        switch slider {
        case .volume: MainWindowKeys.stepVolume(direction)
        case .balance: WindowManager.shared.audioEngine.balance += Float(direction) * 0.1
        case .position: seek(to: min(1, max(0, value(of: .position) + CGFloat(direction) / 20)))
        case .button: return
        }
        needsDisplay = true
    }

    private static func accessibilityLabel(of control: Shade.Control) -> String {
        switch control {
        case .position: "Seek"
        case .volume: "Volume"
        case .balance: "Balance"
        case .button(.shade): "Roll Down"
        case .button(.menu): "Visualizations"
        case .button(.eject): "Open File"
        case .button(let button): "\(button)".capitalized
        }
    }
}

/// One of a strip's controls to a screen reader.
private final class ClassicShadeAccessibilityElement: NSAccessibilityElement {
    var press: (() -> Void)?
    /// A slider's, 0 to 1, as it is now.
    var value: (() -> CGFloat)?
    var step: ((Int) -> Void)?

    override func accessibilityValue() -> Any? { value.map { NSNumber(value: Double($0())) } }
    override func accessibilityPerformPress() -> Bool { press?(); return press != nil }
    override func accessibilityPerformIncrement() -> Bool { step?(1); return step != nil }
    override func accessibilityPerformDecrement() -> Bool { step?(-1); return step != nil }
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
