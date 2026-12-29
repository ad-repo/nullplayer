import AppKit

/// The library's spinner over a card in Flow or Tiles, on dimmed art, with how far a download has got
/// under it. On ‹ Back it sits below the label and dims nothing.
final class ArtBusyLayer: CALayer {
    private let progress: () -> Double?
    private let onBack: Bool
    private let color: NSColor
    private var step = 0

    init(item: LibraryArtItem, progress: @escaping () -> Double?, style: LibraryArtStyle) {
        self.progress = progress
        onBack = item.isBack
        color = item.isBack ? style.titleColor : .white
        super.init()
        contentsScale = NSScreen.main?.backingScaleFactor ?? 2
        if !onBack { backgroundColor = NSColor.black.withAlphaComponent(0.6).cgColor }
        needsDisplayOnBoundsChange = true
        setNeedsDisplay()
    }

    override init(layer: Any) {
        let source = layer as? ArtBusyLayer
        progress = source?.progress ?? { nil }
        onBack = source?.onBack ?? false
        color = source?.color ?? .white
        super.init(layer: layer)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func show(step: Int) {
        self.step = step
        setNeedsDisplay()
    }

    /// Each step replaces the last at once, with no cross-fade.
    override func action(forKey event: String) -> CAAction? { NSNull() }

    static func percentText(_ fraction: Double) -> String { "\(Int(fraction * 100))%" }

    override func draw(in context: CGContext) {
        MainActor.assumeIsolated {
            // The spinner's and the text's colours go to AppKit's current context, which a layer does not set.
            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            let percent = progress().map(Self.percentText)
            let radius = min(bounds.height * (onBack ? 0.12 : 0.22), 32)
            let centerY = bounds.height * (onBack ? 0.2 : percent == nil ? 0.5 : 0.6)
            LibraryBrowserListPainter.drawSpinner(in: context, center: CGPoint(x: bounds.midX, y: centerY),
                                                  innerRadius: radius * 0.45, outerRadius: radius, lineWidth: radius * 0.2,
                                                  color: color, step: step)
            guard let percent else { return }
            let font = NSFont.monospacedDigitSystemFont(ofSize: min(max(bounds.height * 0.16, 12), 22), weight: .semibold)
            let text = NSAttributedString(string: percent, attributes: [.font: font, .foregroundColor: color])
            text.draw(at: NSPoint(x: bounds.midX - text.size().width / 2, y: bounds.height * 0.08))
        }
    }
}
