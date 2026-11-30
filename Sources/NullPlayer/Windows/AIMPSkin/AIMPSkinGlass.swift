import AppKit

/// The content of an AIMP skin window: the skin's view over a blur of what lies behind the window.
///
/// Windows 7-era skins (Windows Media Player 12 SB, AIMP Win7) draw their frames and bars mostly
/// transparent, for Aero glass to blur the desktop behind. With nothing behind them on macOS the
/// desktop showed through sharp, and AIMP itself, with no glass to ask for, draws those pixels black.
/// The blur stands in for the glass the skin was drawn for: masked to the pixels the skin draws
/// partly transparent (`AIMPSkinMainView.updateGlass`), hidden for a skin that draws none.
final class AIMPSkinWindowContent: NSView {
    let skin: AIMPSkinMainView
    private let glass = AIMPSkinGlassView()

    init(skin: AIMPSkinMainView) {
        self.skin = skin
        super.init(frame: skin.frame)
        glass.frame = bounds
        glass.autoresizingMask = [.width, .height]
        skin.frame = bounds
        skin.autoresizingMask = [.width, .height]
        addSubview(glass)
        addSubview(skin)
        skin.glass = glass
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Clicks are the skin's alone: where it lets one through (a transparent pixel) the window does too.
    override func hitTest(_ point: NSPoint) -> NSView? {
        skin.hitTest(convert(point, from: superview))
    }
}

/// The blur behind a skin's translucent pixels; it never takes a click.
final class AIMPSkinGlassView: NSVisualEffectView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        blendingMode = .behindWindow
        material = .underWindowBackground
        state = .active
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// The mask for `image` (the frame as the view shows it, top row first): opaque wherever the skin
    /// draws anything partly transparent or opaque, clear where it draws nothing; nil when the skin
    /// draws no partly transparent pixel, so there is nothing for a blur to show through.
    static func mask(for image: CGImage) -> CGImage? {
        let width = image.width, height = image.height
        guard width > 0, height > 0, width * height <= 16_000_000,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue)
        else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let data = context.data else { return nil }
        let alpha = data.bindMemory(to: UInt8.self, capacity: width * height)
        // A faint anti-aliased edge is not glass: only alpha the skin means as a see-through area.
        var translucent = false
        for index in 0..<(width * height) {
            let value = alpha[index]
            if value >= 8, value < 248 { translucent = true }
            alpha[index] = value >= 8 ? 255 : 0
        }
        return translucent ? context.makeImage() : nil
    }
}
