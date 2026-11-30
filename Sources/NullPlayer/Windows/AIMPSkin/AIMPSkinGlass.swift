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

    /// The mask for `image` (the frame as the view shows it, top row first), as Aero glass blurred a
    /// whole window frame however faintly the skin tinted it: each row from its first to its last
    /// pixel the skin draws, clear beyond them (a rounded corner), and only inside the box its mostly
    /// opaque pixels span: the soft shadow Windows 7-era skins draw outside their frame line (AIMP
    /// Win7, Windows Media Player 12 SB: a ramp 15–18 px wide) would otherwise blur to a dark halo
    /// around the window. Nil when the skin draws nothing
    /// partly transparent inside the box its mostly opaque pixels span: a skin drawn opaque, or one
    /// whose only translucency is a soft shadow around it, gets no blur.
    static func mask(for image: CGImage) -> CGImage? {
        let width = image.width, height = image.height
        guard width > 0, height > 0, width * height <= 16_000_000,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue)
        else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let data = context.data else { return nil }
        // Rows as the context lays them out, which may pad past `width`.
        let stride = context.bytesPerRow
        let alpha = data.bindMemory(to: UInt8.self, capacity: stride * height)
        // A faint anti-aliased edge is not glass: only alpha the skin means as a see-through area.
        let drawn: UInt8 = 8, solid: UInt8 = 128
        var minX = width, minY = height, maxX = -1, maxY = -1
        var spans = [(first: Int, last: Int)?](repeating: nil, count: height)
        for y in 0..<height {
            for x in 0..<width {
                let value = alpha[y * stride + x]
                if value >= solid { minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y) }
                if value >= drawn { spans[y] = (spans[y]?.first ?? x, x) }
            }
        }
        guard maxX >= minX, maxY >= minY else { return nil }
        var translucent = false
        scan: for y in minY...maxY {
            for x in minX...maxX {
                let value = alpha[y * stride + x]
                if value >= drawn, value < 248 { translucent = true; break scan }
            }
        }
        guard translucent else { return nil }
        for y in 0..<height {
            let span = (minY...maxY).contains(y) ? spans[y].map { (max($0.first, minX), min($0.last, maxX)) } : nil
            for x in 0..<width { alpha[y * stride + x] = span.map { x >= $0.0 && x <= $0.1 } == true ? 255 : 0 }
        }
        return context.makeImage()
    }
}
