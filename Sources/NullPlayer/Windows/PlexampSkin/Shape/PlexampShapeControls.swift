import AppKit

/// What a shaped window has in place of a title bar, while the pointer is over it: on the skin, at its bottom right,
/// a bar that moves it, minimizes it and changes its shape, beside the corner that resizes it. Hidden, they let clicks through as the rest of
/// the window's clear parts do. Boxed has its title bar for the rest, and the Shape button alone beside the traffic lights.
@MainActor
final class PlexampShapeControls {
    private(set) weak var owner: PlexampSkinMainView?
    private let bar = PlexampShapeBar()
    private weak var minimizeButton: NSButton?
    private let corner = PlexampShapeCorner(frame: NSRect(x: 0, y: 0, width: 22, height: 22))
    private var hiding: DispatchWorkItem?
    /// How long they stay once the pointer has left: long enough to come back for them.
    private static let linger: TimeInterval = 0.8

    /// Where those shown are, in the player's view: a fitted window has room for them too.
    var shownFrames: [NSRect] { [bar, corner].filter { !$0.isHidden }.map(\.frame) }

    /// The window has a shape, or is Boxed.
    var isShaped = false { didSet { if isShaped != oldValue { show(false) } } }

    func add(to view: PlexampSkinMainView) {
        owner = view
        bar.orientation = .horizontal
        bar.spacing = 10
        bar.edgeInsets = NSEdgeInsets(top: 4, left: 12, bottom: 4, right: 12)
        for (symbol, label, action) in [("minus", "Minimize", #selector(minimize)), ("square.on.circle", "Shape", #selector(chooseShape(_:)))] {
            guard let image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)?
                .withSymbolConfiguration(.init(pointSize: 13, weight: .bold)) else { continue }
            let button = NSButton(image: image, target: self, action: action)
            button.isBordered = false
            // Scaled down, the minus is a dot.
            button.imageScaling = .scaleNone
            button.contentTintColor = .white
            button.toolTip = label
            button.setAccessibilityLabel(label)
            bar.addArrangedSubview(button)
            if minimizeButton == nil { minimizeButton = button }
        }
        for control in [bar, corner] {
            control.wantsLayer = true
            control.layer?.backgroundColor = CGColor(gray: 0.12, alpha: 0.9)
            control.layer?.cornerRadius = 8
            control.isHidden = true
            view.addSubview(control)
        }
        corner.player = view
        corner.setAccessibilityLabel("Resize")
        corner.layer?.maskedCorners = [.layerMaxXMinYCorner, .layerMaxXMaxYCorner]
    }

    /// The bar and the corner for VoiceOver, while they are shown.
    func accessibleChildren() -> [Any] { owner == nil ? [] : [bar, corner].filter { !$0.isHidden } }

    /// What they take up together, side by side.
    var stripSize: NSSize { NSSize(width: bar.fittingSize.width + corner.frame.width, height: corner.frame.height) }

    /// Puts them side by side with their bottom right at `end`; Boxed's one button has its own place.
    func place(endingAt end: NSPoint) {
        minimizeButton?.isHidden = !isShaped
        // Shaped, it runs on into the corner.
        let left: CACornerMask = [.layerMinXMinYCorner, .layerMinXMaxYCorner]
        bar.layer?.maskedCorners = isShaped ? left : left.union([.layerMaxXMinYCorner, .layerMaxXMaxYCorner])
        let size = bar.fittingSize
        guard isShaped else {
            // In the band the skin keeps clear, past the traffic lights.
            bar.frame = NSRect(x: 76, y: ((PlexampSkinStage.desktopTopInset - size.height) / 2).rounded(), width: size.width, height: size.height)
            return
        }
        corner.setFrameOrigin(NSPoint(x: end.x - corner.frame.width, y: end.y - corner.frame.height))
        bar.frame = NSRect(x: corner.frame.minX - size.width, y: corner.frame.minY, width: size.width, height: corner.frame.height)
    }

    func pointerIsOver(_ isOver: Bool) {
        hiding?.cancel()
        hiding = nil
        // On a shape being turned they would hang in the air.
        if isOver { return show(owner?.isShapeTurning != true) }
        let work = DispatchWorkItem { [weak self] in
            self?.show(false)
        }
        hiding = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.linger, execute: work)
    }

    func hide() { show(false) }

    private func show(_ shows: Bool) {
        // The window may have moved to a screen's edge since.
        if shows, bar.isHidden { owner?.placeShapeControls(onlyIfMoved: true) }
        // Full screen has no band, and so no button.
        let hasPlace = isShaped || owner?.window?.styleMask.contains(.fullScreen) == false
        let were = shownFrames
        bar.isHidden = !(shows && hasPlace)
        corner.isHidden = !(shows && isShaped)
        // Not as the shape is grabbed: its window is about to get its room back, and reading the outline would hold that up.
        if let owner, owner.fittedMeshes != nil, !owner.isShapeTurning, were != shownFrames { owner.fitWindow() }
    }

    @objc private func minimize() { owner?.window?.miniaturize(nil) }

    @objc private func chooseShape(_ sender: NSButton) {
        PlexampSkinShapeMenu.menu()?.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.maxY + 6), in: sender)
    }
}

/// The bar moves the window by its ends and the gaps between its buttons: some shapes answer a drag themselves.
private final class PlexampShapeBar: NSStackView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
}

/// The corner a shaped window is resized by, for one who doesn't try its edges (`PlexampSkinMainView.sides`).
private final class PlexampShapeCorner: NSView {
    weak var player: PlexampSkinMainView?

    override init(frame: NSRect) {
        super.init(frame: frame)
        toolTip = "Resize"
        setAccessibilityElement(true)
        setAccessibilityRole(.growArea)
        setAccessibilityLabel("Resize")
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.white.setStroke()
        let lines = NSBezierPath()
        for inset: CGFloat in [6, 11] {
            lines.move(to: NSPoint(x: bounds.minX + inset, y: bounds.minY + 5))
            lines.line(to: NSPoint(x: bounds.maxX - 5, y: bounds.maxY - inset))
        }
        lines.lineWidth = 1.5
        lines.stroke()
    }

    override var isFlipped: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }

    override func mouseDown(with event: NSEvent) { player?.resize(by: .init(x: 1, y: 1), from: event) }
}
