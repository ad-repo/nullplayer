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
        let plane = UnsafeBufferPointer(start: data.bindMemory(to: UInt8.self, capacity: context.bytesPerRow * height),
                                        count: context.bytesPerRow * height)
        return mask(plane: plane, width: width, height: height, stride: context.bytesPerRow)
    }

    /// The mask of `alpha`'s pixels inside `crop` (the frame's own alpha, read off the main thread:
    /// no image drawn again), the same as `mask(for:)` of the frame's image cropped there.
    static func mask(alpha: AIMPAlphaMask, crop: CGRect) -> CGImage? {
        guard let plane = alpha.plane(in: crop) else { return nil }
        return mask(plane: plane.bytes, width: plane.width, height: plane.height)
    }

    /// The mask of an alpha plane `width` bytes a row, top row first.
    static func mask(plane bytes: [UInt8], width: Int, height: Int) -> CGImage? {
        bytes.withUnsafeBufferPointer { mask(plane: $0, width: width, height: height, stride: width) }
    }

    /// The mask of an alpha plane, top row first, `stride` bytes a row: see `mask(for:)`. Plain
    /// loops over raw bytes: run for every outline change of a frame up to 4K, generic ranges cost
    /// tens of milliseconds a pass in a debug build.
    private static func mask(plane buffer: UnsafeBufferPointer<UInt8>, width: Int, height: Int, stride: Int) -> CGImage? {
        guard width > 0, height > 0, width * height <= 16_000_000, buffer.count >= stride * (height - 1) + width,
              let alpha = buffer.baseAddress else { return nil }
        // A faint anti-aliased edge is not glass: only alpha the skin means as a see-through area.
        let drawn: UInt8 = 8, solid: UInt8 = 128
        var minX = width, minY = height, maxX = -1, maxY = -1
        var first = [Int](repeating: -1, count: height), last = [Int](repeating: -1, count: height)
        var y = 0
        while y < height {
            let row = y * stride
            var x = 0, rowFirst = -1, rowLast = -1, rowMinSolid = width, rowMaxSolid = -1
            while x < width {
                let value = alpha[row + x]
                if value >= drawn {
                    if rowFirst < 0 { rowFirst = x }
                    rowLast = x
                    if value >= solid {
                        if x < rowMinSolid { rowMinSolid = x }
                        rowMaxSolid = x
                    }
                }
                x += 1
            }
            first[y] = rowFirst; last[y] = rowLast
            if rowMaxSolid >= 0 {
                if rowMinSolid < minX { minX = rowMinSolid }
                if rowMaxSolid > maxX { maxX = rowMaxSolid }
                if y < minY { minY = y }
                maxY = y
            }
            y += 1
        }
        guard maxX >= minX, maxY >= minY else { return nil }
        var translucent = false
        y = minY
        scan: while y <= maxY {
            let row = y * stride
            var x = minX
            while x <= maxX {
                let value = alpha[row + x]
                if value >= drawn, value < 248 { translucent = true; break scan }
                x += 1
            }
            y += 1
        }
        guard translucent else { return nil }
        var out = [UInt8](repeating: 0, count: width * height)
        out.withUnsafeMutableBufferPointer { buffer in
            guard let base = buffer.baseAddress else { return }
            var y = minY
            while y <= maxY {
                if first[y] >= 0 {
                    let from = max(first[y], minX), to = min(last[y], maxX)
                    if from <= to { (base + y * width + from).update(repeating: 255, count: to - from + 1) }
                }
                y += 1
            }
        }
        // An alpha-only image, as the context `mask(for:)` drew into makes one.
        return out.withUnsafeMutableBytes { raw in
            CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue)?.makeImage()
        }
    }
}
