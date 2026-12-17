import CoreGraphics
import Foundation

/// A picture's pixels, read once as the frame is drawn (off main), so a hit test on main reads one
/// byte of them rather than copying the picture.
struct AIMPAlphaMask: Equatable, Sendable {
    let width: Int
    let height: Int
    private let pixels: Data
    private let bytesPerRow: Int
    /// Where alpha sits in a pixel: first of ARGB or last of RGBA, in memory order.
    private let offset: Int
    /// Colour stored times alpha, undone to read a pixel's grey (`grey`).
    private let premultiplied: Bool
    /// Read mirrored, as a mirrored control draws its picture (`flipped`).
    private var flipX = false
    private var flipY = false

    /// Nil for a picture that is not 32 bits a pixel (hit as its whole rect).
    init?(_ image: CGImage?) {
        guard let image, image.bitsPerPixel == 32, let data = image.dataProvider?.data else { return nil }
        // Alpha is the first byte of ARGB, or the last; little-endian swaps the order in memory.
        let alphaFirst = [CGImageAlphaInfo.premultipliedFirst, .first].contains(image.alphaInfo)
        offset = alphaFirst != image.bitmapInfo.contains(.byteOrder32Little) ? 0 : 3
        premultiplied = [CGImageAlphaInfo.premultipliedFirst, .premultipliedLast].contains(image.alphaInfo)
        width = image.width
        height = image.height
        bytesPerRow = image.bytesPerRow
        pixels = data as Data
    }

    /// The mask of a skin picture's frame, read once for every control that hits by it: a frame's
    /// pixels are a copy (`CGDataProvider.data`), and two controls on one 512 × 512 frame copied
    /// 2 MiB at each layout. Kept unflipped; each control mirrors its own (`flipped`). Held weakly
    /// by its frame, so a frame the picture lets go of takes its mask too. A frame drawn once (the
    /// deck's own render) reads with `init` instead, so it never fills the cache.
    static func shared(_ image: CGImage?) -> AIMPAlphaMask? {
        guard let image else { return nil }
        return masks.value(ObjectIdentifier(image), isValid: { $0.isRead(from: image) }) {
            SharedMask(source: image, mask: AIMPAlphaMask(image))
        }.mask
    }

    private final class SharedMask: @unchecked Sendable {
        private weak var source: CGImage?
        let mask: AIMPAlphaMask?
        init(source: CGImage, mask: AIMPAlphaMask?) { self.source = source; self.mask = mask }
        func isRead(from image: CGImage) -> Bool { source === image }
    }

    private static let masks = AIMPSkinCache<ObjectIdentifier, SharedMask>(limit: 512, byteLimit: 32 << 20) {
        $0.mask?.pixels.count ?? 0
    }

    /// The same pixels mirrored across, down or both, as a control's `FlipHorizontally` and
    /// `FlipVertically` draw them.
    func flipped(x: Bool, y: Bool) -> AIMPAlphaMask {
        var mask = self
        mask.flipX = mask.flipX != x
        mask.flipY = mask.flipY != y
        return mask
    }

    func covers(_ x: Int, _ y: Int) -> Bool { alpha(x, y) > 0 }

    /// The pixel's alpha, 0 outside the picture.
    func alpha(_ x: Int, _ y: Int) -> UInt8 {
        guard let at = pixel(x, y) else { return 0 }
        return pixels[pixels.startIndex + at + offset]
    }

    /// The pixel's grey, 0–255: the mean of its red, green and blue, nil where it is clear. A
    /// masked selector reads its position from it (`AIMPSkinTarget.Kind.pick`).
    func grey(_ x: Int, _ y: Int) -> Double? {
        guard let at = pixel(x, y) else { return nil }
        let bytes = (0..<4).map { Double(pixels[pixels.startIndex + at + $0]) }
        let alpha = bytes[offset]
        guard alpha > 0 else { return nil }
        let colour = (bytes.reduce(0, +) - alpha) / 3
        return premultiplied ? min(255, colour * 255 / alpha) : colour
    }

    /// Where the pixel starts in `pixels`, read mirrored as drawn; nil outside the picture.
    private func pixel(_ x: Int, _ y: Int) -> Int? {
        guard x >= 0, y >= 0, x < width, y < height else { return nil }
        let x = flipX ? width - 1 - x : x, y = flipY ? height - 1 - y : y
        let at = y * bytesPerRow + x * 4
        return at + 4 <= pixels.count ? at : nil
    }

    /// The bounding box of every pixel with any alpha, nil when nothing is drawn: the part of a
    /// frame drawn in (`AIMPSkinMainView.contentRect`), which the deck's window shows
    /// (`AIMPSkinSizing.shownRect`). Measured inward from the edges, so a
    /// solid deck costs a row and a column rather than every pixel: it runs whenever a counter or
    /// page changes, which some skins do every tick (Sony TC-RX80's reels).
    var drawnBounds: CGRect? {
        pixels.withUnsafeBytes { raw -> CGRect? in
            let bytes = raw.bindMemory(to: UInt8.self)
            func drawn(_ x: Int, _ y: Int) -> Bool {
                let at = y * bytesPerRow + x * 4 + offset
                return at < bytes.count && bytes[at] > 0
            }
            func rowDrawn(_ y: Int) -> Bool { (0..<width).contains { drawn($0, y) } }
            guard let minY = (0..<height).first(where: rowDrawn),
                  let maxY = (minY..<height).reversed().first(where: rowDrawn) else { return nil }
            var minX = width, maxX = -1
            for y in minY...maxY {
                // Only the columns outside what is already known can widen the box.
                if let x = (0..<minX).first(where: { drawn($0, y) }) { minX = x }
                if let x = (max(maxX + 1, minX)..<width).reversed().first(where: { drawn($0, y) }) { maxX = x }
            }
            guard maxX >= minX else { return nil }
            return CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
        }
    }
}
