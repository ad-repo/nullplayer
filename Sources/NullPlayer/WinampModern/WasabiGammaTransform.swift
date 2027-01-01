import Accelerate
import CoreGraphics
import Foundation

/// A colour-theme adjustment: one `<gammagroup value="r,g,b" gray="…" boost="…">`.
///
/// This is Winamp's own integer arithmetic, measured on Winamp 5.9.2 for Windows with a probe skin. It
/// runs on the **stored** sRGB bytes, never in linear light, in this order:
///
/// 1. `gray="1"` replaces every channel with the brightest of the three, `gray="2"` with their mean.
/// 2. `boost` non-zero halves the pixel into the upper half, `v / 2 + 127` (`+ 128` for a `<color>`).
///    That is how a skin recolours a black template: Anaheim Player 01's themed bitmaps are pure black
///    with only an alpha mask, and every `<color>` it declares is `0,0,0`. It applies with an amount of
///    0 too, so `value="0,0,0" boost="1"` is **not** a no-op.
/// 3. Each channel is scaled by `(4096 + amount) / 4096`, rounded down, and clamped.
///
/// `boost="2"` measured the same as `boost="1"`. See `reference/rendering/colour.md`.
struct WasabiGammaTransform: Equatable {
    enum Gray { case none, brightest, mean }

    /// Per-channel amounts as the XML writes them, −4096…4096. 0 leaves a channel alone.
    var red: Int
    var green: Int
    var blue: Int
    let gray: Gray
    let boosts: Bool

    static let identity = WasabiGammaTransform(value: "0,0,0", gray: nil, boost: nil)
    var isIdentity: Bool { red == 0 && green == 0 && blue == 0 && gray == .none && !boosts }

    /// Build from the raw XML attributes of one `<gammagroup>`. `gray` and `boost` are modes, not flags.
    init(value: String, gray: String?, boost: String?) {
        func number(_ text: some StringProtocol) -> Int {
            Int(max(-65536, min(65536, Double(text.trimmingCharacters(in: .whitespaces)) ?? 0)))
        }
        let amounts = value.split(separator: ",").map { number($0) } + [0, 0, 0]
        red = amounts[0]
        green = amounts[1]
        blue = amounts[2]
        switch number(gray ?? "0") {
        case 0: self.gray = .none
        case 2: self.gray = .mean
        default: self.gray = .brightest
        }
        boosts = number(boost ?? "0") != 0
    }

    /// One `<color>`, 0…255 per channel.
    func apply(red: Int, green: Int, blue: Int) -> (red: Int, green: Int, blue: Int) {
        apply(red: red, green: green, blue: blue, lift: 128)
    }

    /// One bitmap pixel, its channels premultiplied by `alpha`. The lift shrinks with the alpha, so a
    /// soft edge keeps its shape; alpha itself is never changed.
    ///
    /// A positive amount may leave a channel **above** its alpha, so a soft edge adds light to what is
    /// behind it. Winamp 5.9.2 does exactly that: the ceiling is 255, not the alpha.
    func apply(red: Int, green: Int, blue: Int, alpha: Int) -> (red: Int, green: Int, blue: Int) {
        apply(red: red, green: green, blue: blue, lift: 127 * alpha / 255)
    }

    private func apply(red r: Int, green g: Int, blue b: Int, lift: Int) -> (red: Int, green: Int, blue: Int) {
        func scaled(_ channel: Int, _ amount: Int) -> Int {
            let value = boosts ? channel / 2 + lift : channel
            return max(0, min(255, (value * (4096 + amount)) >> 12))
        }
        switch gray {
        case .none:
            return (scaled(r, red), scaled(g, green), scaled(b, blue))
        case .brightest:
            let level = max(r, g, b)
            return (scaled(level, red), scaled(level, green), scaled(level, blue))
        case .mean:
            let level = (r + g + b) / 3
            return (scaled(level, red), scaled(level, green), scaled(level, blue))
        }
    }

    /// A bitmap with every pixel put through the transform.
    func apply(to image: CGImage) -> CGImage {
        guard !isIdentity, let context = image.storedBytesContext(), let data = context.data else { return image }
        if gray == .none && !boosts {
            scaleChannels(of: context, data: data)
        } else {
            mapPixels(data.bindMemory(to: UInt8.self, capacity: context.bytesPerRow * context.height),
                      count: context.width * context.height)
        }
        return context.makeImage() ?? image
    }

    /// Without a mode each channel depends on itself alone, so three tables do it. A Swift loop over the
    /// pixels took 74 ms a megapixel against 0.6 in a debug build, which is what live QA runs.
    private func scaleChannels(of context: CGContext, data: UnsafeMutableRawPointer) {
        let levels = (0...255).map { apply(red: $0, green: $0, blue: $0) }
        let identity = (0...255).map(UInt8.init)
        var buffer = vImage_Buffer(data: data, height: vImagePixelCount(context.height),
                                   width: vImagePixelCount(context.width), rowBytes: context.bytesPerRow)
        // In memory order, RGBA, whatever the ARGB in the call's name says.
        _ = vImageTableLookUp_ARGB8888(&buffer, &buffer, levels.map { UInt8($0.red) },
                                       levels.map { UInt8($0.green) }, levels.map { UInt8($0.blue) },
                                       identity, vImage_Flags(kvImageNoFlags))
    }

    /// The modes mix the channels or read the alpha, which a table per channel cannot.
    private func mapPixels(_ pixels: UnsafeMutablePointer<UInt8>, count: Int) {
        for offset in stride(from: 0, to: count * 4, by: 4) where pixels[offset + 3] > 0 {
            let out = apply(red: Int(pixels[offset]), green: Int(pixels[offset + 1]),
                            blue: Int(pixels[offset + 2]), alpha: Int(pixels[offset + 3]))
            pixels[offset] = UInt8(out.red)
            pixels[offset + 1] = UInt8(out.green)
            pixels[offset + 2] = UInt8(out.blue)
        }
    }
}

extension CGImage {
    /// The image as tightly packed premultiplied RGBA in its **own** RGB space, so the bytes read are the
    /// bytes the file stores: a colour-managed draw would shift them. sRGB for an image with no RGB space.
    func storedBytesContext() -> CGContext? {
        let stored = colorSpace.flatMap { $0.model == .indexed ? $0.baseColorSpace : $0 }
        let space = stored.flatMap { $0.model == .rgb && $0.supportsOutput ? $0 : nil }
            ?? CGColorSpace(name: CGColorSpace.sRGB)
        guard let space,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setBlendMode(.copy)
        context.draw(self, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context
    }
}
