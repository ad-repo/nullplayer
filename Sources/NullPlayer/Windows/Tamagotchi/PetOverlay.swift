import AppKit

/// The egg's size setting.
enum PetEggSize: String, CaseIterable {
    case small, medium, large

    var title: String { rawValue.capitalized }
    var size: CGSize {
        let scale: CGFloat = switch self {
        case .small: 0.5
        case .medium: 0.75
        case .large: 1
        }
        return CGSize(width: PetEggView.size.width * scale, height: PetEggView.size.height * scale)
    }
}

/// The egg on the desktop: a clear panel, so macOS passes clicks beside the egg through. Its `ignoresMouseEvents`
/// is never written, which would end that.
final class PetOverlay: NSPanel, StandInPanel {
    let screenView: PetScreen
    /// Tokens only work on the centre that issued them, so each set is removed from its own.
    private var observers: [NSObjectProtocol] = []
    private var workspaceObservers: [NSObjectProtocol] = []

    init(frame: CGRect, tint: NSColor, onDoubleClick: @escaping () -> Void) {
        let egg = PetEggView(tint: tint, onDoubleClick: onDoubleClick)
        screenView = egg.screen
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .floating
        hidesOnDeactivate = false
        title = "NullPlayer — \(TamagotchiMode.title)"
        contentView = egg
    }

    func appear() {
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: PetKeeper.didChange, object: nil, queue: .main) { [weak self] _ in self?.screenView.petChanged() },
            center.addObserver(forName: .audioPlaybackStateChanged, object: nil, queue: .main) { [weak self] _ in self?.screenView.petChanged() },
            center.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: self, queue: .main) { [weak self] _ in self?.updateRunning() },
        ]
        workspaceObservers = [
            NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main) { [weak self] _ in self?.updateRunning() },
        ]
        screenView.petChanged()
        orderFrontRegardless()
        updateRunning()
    }

    private func updateRunning() {
        let wanted = occlusionState.contains(.visible) && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if screenView.isRunning != wanted { screenView.isRunning = wanted }
    }

    func dismiss() {
        observers.forEach(NotificationCenter.default.removeObserver)
        workspaceObservers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        observers = []
        workspaceObservers = []
        screenView.isRunning = false
        orderOut(nil)
    }
}

/// The shell with its screen and three buttons, laid out at one size and shown at its window's.
fileprivate final class PetEggView: NSView {
    static let size = CGSize(width: 232, height: 286)

    let screen = PetScreen(frame: NSRect(origin: .zero, size: PetScreen.size))
    private let tint: NSColor
    private let onDoubleClick: () -> Void

    init(tint: NSColor, onDoubleClick: @escaping () -> Void) {
        self.tint = tint
        self.onDoubleClick = onDoubleClick
        super.init(frame: NSRect(origin: .zero, size: Self.size))
        screen.setFrameOrigin(NSPoint(x: (bounds.width - PetScreen.size.width) / 2, y: 84))
        screen.setAccessibilityElement(true)
        screen.setAccessibilityRole(.image)
        addSubview(screen)
        let buttons: [(String, Selector, CGFloat)] = [("Stats", #selector(pressA), 0), ("Greet", #selector(pressB), -8), ("Back", #selector(pressC), 0)]
        for (index, (label, action, dy)) in buttons.enumerated() {
            let button = PetButton(tint: tint, label: label, target: self, action: action)
            button.setFrameOrigin(NSPoint(x: bounds.midX - 11 + CGFloat(index - 1) * 40, y: 38 + dy))
            addSubview(button)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Scale, not relayout: the bounds stay at `size` and the frame's size scales everything drawn and every button's hit area
    /// with it, so a small egg is the same egg smaller.
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        setBoundsSize(Self.size)
        needsDisplay = true
    }

    /// A: the next page.
    @objc private func pressA() { screen.showsStats.toggle() }

    /// B: a new egg by a grave; else a hello.
    @objc private func pressB() {
        if PetKeeper.shared.tombstone != nil {
            screen.showsStats = false
            PetKeeper.shared.newEgg()
        } else {
            screen.greet()
        }
    }

    /// C: back to the pet.
    @objc private func pressC() { screen.showsStats = false }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { return onDoubleClick() }
        window?.performDrag(with: event)
    }

    override func menu(for event: NSEvent) -> NSMenu? { WindowToys.contextMenu(for: TamagotchiMode.rowsMenu()) }

    /// Rounder below than above.
    private var shell: NSBezierPath {
        let r = bounds.insetBy(dx: 6, dy: 6), widest = r.minY + r.height * 0.43
        let path = NSBezierPath()
        let kx = r.width / 2 * 0.56
        path.move(to: NSPoint(x: r.minX, y: widest))
        path.curve(to: NSPoint(x: r.midX, y: r.maxY), controlPoint1: NSPoint(x: r.minX, y: widest + r.height * 0.36), controlPoint2: NSPoint(x: r.midX - kx, y: r.maxY))
        path.curve(to: NSPoint(x: r.maxX, y: widest), controlPoint1: NSPoint(x: r.midX + kx, y: r.maxY), controlPoint2: NSPoint(x: r.maxX, y: widest + r.height * 0.36))
        path.curve(to: NSPoint(x: r.midX, y: r.minY), controlPoint1: NSPoint(x: r.maxX, y: widest - r.height * 0.27), controlPoint2: NSPoint(x: r.midX + kx, y: r.minY))
        path.curve(to: NSPoint(x: r.minX, y: widest), controlPoint1: NSPoint(x: r.midX - kx, y: r.minY), controlPoint2: NSPoint(x: r.minX, y: widest - r.height * 0.27))
        path.close()
        return path
    }

    override func draw(_ dirtyRect: NSRect) {
        let shell = self.shell
        NSGradient(colors: [tint.mixed(0.45, .white), tint, tint.mixed(0.3, .black)])?.draw(in: shell, relativeCenterPosition: NSPoint(x: -0.35, y: 0.5))
        tint.mixed(0.5, .black).setStroke()
        shell.lineWidth = 1.5
        shell.stroke()
        NSColor.white.withAlphaComponent(0.4).setFill()
        NSBezierPath(ovalIn: NSRect(x: 66, y: 248, width: 40, height: 12)).fill()
        let bezel = NSBezierPath(roundedRect: screen.frame.insetBy(dx: -9, dy: -9), xRadius: 14, yRadius: 14)
        tint.mixed(0.65, .black).setFill()
        bezel.fill()
    }
}

private final class PetButton: NSButton {
    private let tint: NSColor

    init(tint: NSColor, label: String, target: AnyObject, action: Selector) {
        self.tint = tint
        super.init(frame: NSRect(x: 0, y: 0, width: 22, height: 22))
        title = ""
        isBordered = false
        toolTip = label
        self.target = target
        self.action = action
        setAccessibilityLabel(label)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let circle = NSBezierPath(ovalIn: bounds.insetBy(dx: 1.5, dy: 1.5))
        let face = tint.mixed(0.6, .white)
        NSGradient(starting: isHighlighted ? face.mixed(0.3, .black) : face.mixed(0.4, .white), ending: face)?.draw(in: circle, angle: isFlipped ? 90 : -90)
        tint.mixed(0.6, .black).setStroke()
        circle.stroke()
    }
}

extension NSColor {
    /// This colour with `amount` of `other` in it.
    fileprivate func mixed(_ amount: CGFloat, _ other: NSColor) -> NSColor { blended(withFraction: amount, of: other) ?? self }

    /// A shell colour out of the player's picture: its average, made plastic. A grey one stays pale.
    static func petShell(from picture: CGImage?) -> NSColor {
        var pixel = [UInt8](repeating: 0, count: 4)
        if let picture {
            CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.draw(picture, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        let average = NSColor(srgbRed: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255, blue: CGFloat(pixel[2]) / 255, alpha: 1)
        let isGrey = average.saturationComponent < 0.08
        return NSColor(colorSpace: .sRGB, hue: average.hueComponent, saturation: isGrey ? 0.03 : min(0.75, average.saturationComponent + 0.25),
                       brightness: min(0.9, max(0.7, average.brightnessComponent)), alpha: 1)
    }
}
