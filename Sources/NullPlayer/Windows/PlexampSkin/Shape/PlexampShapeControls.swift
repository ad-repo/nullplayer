import AppKit

/// What a shaped window has in place of a title bar, while the pointer is over it: a bar on the player's top edge that
/// moves it, minimizes it and changes its shape, and a corner that resizes it. Hidden, they let clicks through as the rest of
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
    }

    /// Puts them on the edges of a player at `player`, touching it, so the pointer gets to them without leaving the window.
    func place(round player: NSRect) {
        minimizeButton?.isHidden = !isShaped
        let size = bar.fittingSize
        guard isShaped else {
            // In the band the skin keeps clear, past the traffic lights.
            bar.frame = NSRect(x: 76, y: ((PlexampSkinStage.desktopTopInset - size.height) / 2).rounded(), width: size.width, height: size.height)
            return
        }
        bar.frame = NSRect(x: (player.midX - size.width / 2).rounded(), y: player.minY - size.height, width: size.width, height: size.height)
        corner.setFrameOrigin(NSPoint(x: player.maxX - 6, y: player.maxY - 6))
    }

    func pointerIsOver(_ isOver: Bool) {
        hiding?.cancel()
        hiding = nil
        if isOver { return show(true) }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.owner?.isDraggingCorner != true else { return }
            self.show(false)
        }
        hiding = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.linger, execute: work)
    }

    private func show(_ shows: Bool) {
        // Full screen has no band, and so no button.
        let hasPlace = isShaped || owner?.window?.styleMask.contains(.fullScreen) == false
        bar.isHidden = !(shows && hasPlace)
        corner.isHidden = !(shows && isShaped)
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

/// The corner a shaped window is resized by: its own edges are clear, and clicks go through them.
private final class PlexampShapeCorner: NSView {
    weak var player: PlexampSkinMainView?
    private var start: (pointer: NSPoint, frame: NSRect)?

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
            lines.move(to: NSPoint(x: bounds.maxX - 5, y: bounds.minY + inset))
            lines.line(to: NSPoint(x: bounds.minX + inset, y: bounds.maxY - 5))
        }
        lines.lineWidth = 1.5
        lines.stroke()
    }

    override var isFlipped: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        start = (NSEvent.mouseLocation, window.frame)
        player?.isDraggingCorner = true
    }

    /// The top left stays; the pointer keeps its hold of the bottom right.
    override func mouseDragged(with event: NSEvent) {
        guard let start, let window else { return }
        let now = NSEvent.mouseLocation, was = start.frame
        let size = NSSize(width: max(window.minSize.width, was.width + now.x - start.pointer.x),
                          height: max(window.minSize.height, was.height - now.y + start.pointer.y))
        window.setFrame(NSRect(x: was.minX, y: was.maxY - size.height, width: size.width, height: size.height), display: true)
    }

    override func mouseUp(with event: NSEvent) {
        start = nil
        player?.isDraggingCorner = false
    }
}
