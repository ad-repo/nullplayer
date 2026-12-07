import CoreGraphics
import Foundation
import ImageIO

/// A `<bitmap>`'s sprite cut — its `x`/`y`/`w`/`h` applied to the decoded file — and the pixel
/// questions asked of one. The renderer draws the cut; the initializer measures a frame's strips
/// from it, so both read the same rectangle out of the atlas.
extension WasabiResourceCache {
    /// A `<bitmap>` definition's file, decoded and cut. Nil for one with no file (`$solid`), or
    /// whose file cannot be read.
    static func cutImage(of definition: WalResourceDefinition, in vfs: WalVirtualFileSystem,
                         zeroIsWhole: Bool = false) -> CGImage? {
        guard definition.kind == "bitmap", let path = definition.logicalFile,
              let data = try? vfs.data(at: path, location: definition.source),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        return cut(image, attributes: definition.attributes, zeroIsWhole: zeroIsWhole)
    }

    /// Whether a `<bitmap>` is the generated `file="$solid"` kind: no file, its pixels are its colour.
    static func isSolid(_ definition: WalResourceDefinition) -> Bool {
        definition.kind == "bitmap" && definition.attributes["file"]?.lowercased() == "$solid"
    }

    /// Whether a generated or padded image of `width`x`height` pixels answers to the production pixel budget,
    /// the one every decoded file does. The product is safe in Int: callers clamp each side to 2²⁴.
    static func fitsImageLimit(width: Int, height: Int) -> Bool {
        width * height <= WasabiResourceLimits.production.maximumImagePixels
    }

    /// A `$solid` bitmap's pixels: `color` at its `alpha` (0…255, default opaque), at its declared
    /// `w`/`h` or 1x1 without one, which a layer stretches to its rect. D-Reliction's beat visualizers
    /// cut a region out of one every frame (`player.Beat Layer`, #877). `alpha="0"` is a skin's
    /// invisible placeholder (cPro_MMD's `player.led.off`, Enkera's EQ thumb), so it stays clear.
    static func solidImage(of definition: WalResourceDefinition, color: CGColor) -> CGImage? {
        let width = max(1, pixels(definition.attributes["w"]) ?? 1)
        let height = max(1, pixels(definition.attributes["h"]) ?? 1)
        let alpha = CGFloat(min(255, max(0, pixels(definition.attributes["alpha"]) ?? 255))) / 255
        guard fitsImageLimit(width: width, height: height),
              let color = color.copy(alpha: alpha),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(color)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    /// The part of `image` a `<bitmap>` with these attributes names. `w`/`h` default to the rest of
    /// the image and are clamped to it; nil when the cut falls outside the image. `zeroIsWhole` reads
    /// a declared 0 as "the rest of the image" (see `declaredSize`).
    static func cut(_ image: CGImage, attributes: [String: String], zeroIsWhole: Bool = false) -> CGImage? {
        var fullImage = image
        // A negative offset reaches **before** the image: the rect starts in transparent space.
        // hm_Touch ships its timer digits as a one-row sheet and declares it `y="-30" h="60"`, so
        // the digits land on row 1 — where a bitmap font keeps them. Clamped to 0, the sheet was
        // one row tall and every digit fell off it: the player's big timer drew nothing.
        // `relatx`/`relaty` offsets count from the far edge and are not padding.
        if let padded = padForNegativeOffset(fullImage, attributes: attributes) {
            fullImage = padded
        }
        // With `relatx`/`relaty` a negative offset counts in from the far edge: Wurlitzer_v2 cuts its
        // right-hand frame pieces `x="-66" relatx="1"` from a 197px sheet, and clamped to 0 the right
        // corner drew the left one (B422). A positive one stays absolute: CardiumII's
        // `x="104" w="5" relatx="1"` is the last 5px of its 109px shadow.
        func offset(_ axis: String, _ relat: String, extent: Int) -> Int {
            let value = pixels(attributes[axis]) ?? 0
            return max(0, attributes[relat] == "1" && value < 0 ? extent + value : value)
        }
        let x = offset("x", "relatx", extent: fullImage.width)
        let topY = offset("y", "relaty", extent: fullImage.height)
        let width = max(1, min(fullImage.width - x,
                               declaredSize(attributes["w"], zeroIsWhole: zeroIsWhole) ?? fullImage.width - x))
        let height = max(1, min(fullImage.height - topY,
                                declaredSize(attributes["h"], zeroIsWhole: zeroIsWhole) ?? fullImage.height - topY))
        // `CGImage.cropping(to:)` addresses raw pixel data, whose origin is the image's TOP-left —
        // the same convention Wasabi's `y=` uses. Converting to a bottom-left origin here mirrored
        // every sprite's source rect about the sheet's centreline, so each element was cut from the
        // wrong row of the atlas.
        guard topY + height <= fullImage.height else { return nil }
        return fullImage.cropping(to: CGRect(x: x, y: topY, width: width, height: height))
    }

    /// `image` moved down/right by a declared negative `y`/`x`, on a transparent canvas, so the
    /// crop that follows can start at 0. Nil when there is nothing to pad.
    static func padForNegativeOffset(_ image: CGImage, attributes: [String: String]) -> CGImage? {
        func padding(_ axis: String, _ relat: String) -> Int {
            guard attributes[relat] != "1", let value = pixels(attributes[axis]) else { return 0 }
            return max(0, -value)
        }
        let left = padding("x", "relatx"), top = padding("y", "relaty")
        // The padded canvas answers to the same pixel budget as a decoded file: a skin's
        // `y="-20000"` must not allocate what no image in it could.
        // `pixels` bounds both offsets to 2²⁴, so the product cannot overflow.
        guard left > 0 || top > 0,
              fitsImageLimit(width: image.width + left, height: image.height + top),
              let context = CGContext(data: nil, width: image.width + left, height: image.height + top,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        // CGContext is bottom-left origin: the image's top edge sits `top` rows below the canvas top.
        context.draw(image, in: CGRect(x: left, y: 0, width: image.width, height: image.height))
        return context.makeImage()
    }

    /// A declared `w`/`h`. For a slider thumb (`zeroIsWhole`) a zero is "no size", the same as an
    /// absent one, so the cut runs to the edge of the file: BigBertha's `m_seek` is `w="0" h="0"` over
    /// a 72x59 file and its thumb is that file (B423). Anywhere else a zero stays a 1px cut, which is
    /// what the window pieces that declare one have always drawn (S7Reflex's `player.main.center` is
    /// placed by its layout and is wrong at full size).
    private static func declaredSize(_ value: String?, zeroIsWhole: Bool) -> Int? {
        guard let size = pixels(value), size != 0 || !zeroIsWhole else { return nil }
        return size
    }

    /// A geometry attribute as whole pixels: nil when absent, unparsable or not finite, and clamped
    /// to ±2²⁴ so a skin's `x="1e30"` cannot trap `Int(_:)` or overflow the arithmetic after it.
    private static func pixels(_ value: String?) -> Int? {
        guard let value = Double(value ?? ""), value.isFinite else { return nil }
        let limit = Double(1 << 24)
        return Int(min(limit, max(-limit, value)))
    }

    /// One answer per image. A hit test asks for every object under the pointer (`isClearMousetrap`),
    /// and each ask rasterised the whole bitmap: the click smoke's aim search pinned the main thread
    /// on Official_Austin_Powers_3_Skin (intake #11).
    private final class OpaqueBounds { let rect: CGRect?; init(_ rect: CGRect?) { self.rect = rect } }
    private static let opaqueBoundsCache = NSCache<CGImage, OpaqueBounds>()

    /// The box around `image`'s non-transparent pixels, top-left origin; nil when nothing in it is
    /// opaque.
    static func opaqueBounds(of image: CGImage) -> CGRect? {
        if let cached = opaqueBoundsCache.object(forKey: image) { return cached.rect }
        let rect = measuredOpaqueBounds(of: image)
        opaqueBoundsCache.setObject(OpaqueBounds(rect), forKey: image)
        return rect
    }

    private static func measuredOpaqueBounds(of image: CGImage) -> CGRect? {
        let width = image.width, height = image.height
        var alpha = [UInt8](repeating: 0, count: width * height)
        let drawn = alpha.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        return box(width: width, height: height) { alpha[$0] > 0 }
    }

    /// The box around the pixels `isOpaque` accepts, by buffer index; nil when it accepts none.
    private static func box(width: Int, height: Int, isOpaque: (Int) -> Bool) -> CGRect? {
        var minX = width, minY = height, maxX = -1, maxY = -1
        // The buffer's first row is the image's top row: a bitmap context's memory is top-down.
        for y in 0..<height {
            for x in 0..<width where isOpaque(y * width + x) {
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard maxX >= 0 else { return nil }
        return CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
    }

    /// `opaqueBounds` less a flat band at its left or right: a run of identical columns covering at
    /// least half the box is fill, not edge. Circlo_T_roniC's `frame-l.png` is a 44px opaque tile whose
    /// edge is its first 8 columns and the rest the body colour; read whole, its windows' contents
    /// sat 44px in and the browser's buttons ran into each other. A flat band of **rows** is trimmed
    /// only when it is the frame's own body colour (`body`, a flat base texture): a top or bottom
    /// band's other flat rows are where the title or the status bar sits, and trimming those put
    /// YoYoBoy's playlist over its Add/Rem/Sel bar. Trance_Critic_v2_0's `frame-tm.png` is 78 rows,
    /// a 27-row edge and then its navy base texture; Official_Coldplay_skin's 30-row tiles end in its
    /// grey one (B464, B475). Nil when the image draws no edge: nothing opaque, or nothing but body.
    static func edgeBounds(of image: CGImage, body: CGImage? = nil) -> CGRect? {
        guard let rgba = premultipliedPixels(of: image) else { return opaqueBounds(of: image) }
        let width = image.width, height = image.height
        // Premultiplied RGBA read as one little-endian word: alpha is the top byte.
        guard var box = Self.box(width: width, height: height, isOpaque: { rgba[$0] >> 24 > 0 }) else { return nil }
        if let fill = body.flatMap(flatColour) {
            let xs = Int(box.minX)..<Int(box.maxX)
            func isBody(_ y: Int) -> Bool { xs.allSatisfy { rgba[y * width + $0] == fill } }
            let ys = Int(box.minY)..<Int(box.maxY)
            guard let top = ys.first(where: { !isBody($0) }),
                  let bottom = ys.last(where: { !isBody($0) }) else { return nil }
            box = CGRect(x: box.minX, y: CGFloat(top), width: box.width, height: CGFloat(bottom - top + 1))
        }
        let rows = Int(box.minY)..<Int(box.maxY), columns = Array(Int(box.minX)..<Int(box.maxX))
        func column(_ x: Int) -> [UInt32] { rows.map { rgba[$0 * width + x] } }
        // How many columns from one end repeat the end column, stepping inward; 0 under half.
        func band(_ xs: [Int], of total: Int) -> Int {
            guard let first = xs.first else { return 0 }
            let end = column(first)
            let count = xs.dropFirst().prefix { column($0) == end }.count + 1
            return count * 2 >= total && count < total ? count : 0
        }
        let right = band(columns.reversed(), of: columns.count)
        let left = band(columns, of: columns.count - right)
        guard left + right < columns.count else { return box }
        return CGRect(x: box.minX + CGFloat(left), y: box.minY,
                      width: box.width - CGFloat(left + right), height: box.height)
    }

    /// The image's pixels as premultiplied RGBA words, top row first; nil when it cannot be drawn.
    private static func premultipliedPixels(of image: CGImage) -> [UInt32]? {
        let width = image.width, height = image.height
        var rgba = [UInt32](repeating: 0, count: width * height)
        let drawn = rgba.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? rgba : nil
    }

    /// The one opaque colour every pixel of `image` has, or nil for a texture, a gradient or alpha.
    private static func flatColour(of image: CGImage) -> UInt32? {
        guard let rgba = premultipliedPixels(of: image), let first = rgba.first,
              first >> 24 == 0xFF, rgba.allSatisfy({ $0 == first }) else { return nil }
        return first
    }
}
