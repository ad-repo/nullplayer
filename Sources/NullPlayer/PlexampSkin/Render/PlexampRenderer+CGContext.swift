import Accelerate
import CoreGraphics
import Metal

extension CGContext {
    /// Smaller pictures cost more to hand out of the pool than to make, so only those from 256 KiB up are pooled.
    static let pooledMinimumBytes = 1 << 18
    /// A blend's vImage pass costs more than the draw it replaces below a quarter of a megapixel.
    static let blendMinimumPixels: CGFloat = 250_000

    /// `rect` with its edges rounded to whole pixels.
    private static func wholePixels(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minX.rounded(), y: rect.minY.rounded(), width: rect.maxX.rounded() - rect.minX.rounded(), height: rect.maxY.rounded() - rect.minY.rounded())
    }

    /// Whether `rect` already sits on whole pixels: `near` is its rounding.
    private static func isWhole(_ rect: CGRect, _ near: CGRect) -> Bool {
        abs(near.minX - rect.minX) < 0.01 && abs(near.minY - rect.minY) < 0.01 && abs(near.maxX - rect.maxX) < 0.01 && abs(near.maxY - rect.maxY) < 0.01
    }

    /// An 8-bit premultiplied sRGB bitmap, the pixel format the skin's layers and pictures are drawn into; clear, unless
    /// all of it is about to be painted. A large one's memory is `PlexampBufferPool`'s, back there once the context and
    /// its `picture()` are let go.
    static func premultipliedSRGB(width: Int, height: Int, cleared: Bool = true) -> CGContext? {
        let rowBytes = (width * 4 + 63) / 64 * 64
        guard width > 0, height > 0, rowBytes * height >= Self.pooledMinimumBytes, let device = PlexampBufferPool.device,
              let buffer = PlexampBufferPool.shared.take(rowBytes * height, device) else {
            return CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                             space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        }
        return premultipliedSRGB(over: buffer, width: width, height: height, rowBytes: rowBytes, cleared: cleared)
    }

    /// The same over a pooled buffer, which goes back to `PlexampBufferPool` once the context and its `picture()` are let go.
    static func premultipliedSRGB(over buffer: MTLBuffer, width: Int, height: Int, rowBytes: Int, cleared: Bool) -> CGContext? {
        if cleared { memset(buffer.contents(), 0, buffer.length) }
        let held = Unmanaged.passRetained(buffer as AnyObject)
        guard let c = CGContext(data: buffer.contents(), width: width, height: height, bitsPerComponent: 8, bytesPerRow: rowBytes,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue,
                                releaseCallback: { held, _ in
            if let held, let buffer = Unmanaged<AnyObject>.fromOpaque(held).takeRetainedValue() as? MTLBuffer { PlexampBufferPool.shared.give(buffer) }
        }, releaseInfo: held.toOpaque()) else { held.release(); return nil }
        return c
    }

    /// The bitmap's own pixels as a picture, with no copy: what is drawn into the context later shows in it, so it is
    /// for a context that is finished with, or a picture used at once.
    func picture() -> CGImage? {
        guard let data, let colorSpace else { return nil }
        let held = Unmanaged.passRetained(self)
        guard let provider = CGDataProvider(dataInfo: held.toOpaque(), data: data, size: bytesPerRow * height,
                                            releaseData: { held, _, _ in if let held { Unmanaged<CGContext>.fromOpaque(held).release() } })
        else { held.release(); return nil }
        return CGImage(width: width, height: height, bitsPerComponent: bitsPerComponent, bitsPerPixel: bitsPerPixel, bytesPerRow: bytesPerRow,
                       space: colorSpace, bitmapInfo: bitmapInfo, provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    /// The pixels, rows from the top, in which two bitmaps of a size differ; empty when they are alike, nil when they are
    /// of different sizes.
    func difference(from other: CGContext) -> CGRect? {
        guard width == other.width, height == other.height, bytesPerRow == other.bytesPerRow, let a = data, let b = other.data else { return nil }
        let used = width * 4
        // Most often they are alike: a quarter of the rows a core, before looking for where they aren't.
        let bands = 4, same = UnsafeMutablePointer<Bool>.allocate(capacity: bands)
        defer { same.deallocate() }
        let height = height, rowBytes = bytesPerRow
        DispatchQueue.concurrentPerform(iterations: bands) { band in
            let rows = height * band / bands..<height * (band + 1) / bands
            same[band] = memcmp(a + rows.lowerBound * rowBytes, b + rows.lowerBound * rowBytes, rows.count * rowBytes) == 0
        }
        if (0..<bands).allSatisfy({ same[$0] }) { return .zero }
        func differs(_ y: Int) -> Bool { memcmp(a + y * bytesPerRow, b + y * bytesPerRow, used) != 0 }
        guard let top = (0..<height).first(where: differs), let foot = (top..<height).last(where: differs) else { return .zero }
        var left = width, right = -1
        for y in top...foot {
            let p = (a + y * bytesPerRow).assumingMemoryBound(to: UInt32.self), q = (b + y * bytesPerRow).assumingMemoryBound(to: UInt32.self)
            if let x = (0..<left).first(where: { p[$0] != q[$0] }) { left = x }
            if let x = (right + 1..<width).last(where: { p[$0] != q[$0] }) { right = x }
        }
        return CGRect(x: left, y: top, width: right - left + 1, height: foot - top + 1)
    }

    /// Draws an image upright in a context whose user space is y-down. A picture within a pixel of `rect`'s
    /// size in device pixels (an offscreen layer or a shader's output, made at whole pixels; a cover scaled
    /// by `resampled`) lands on whole pixels at exactly its own size: Core Graphics copies such a draw
    /// (0.23 ms for 1560x1520) where a fraction of a pixel's offset or scale resamples it all (7.5 ms).
    /// With an `opacity`, the picture is faded before it is drawn: under a context's alpha Core Graphics blends it
    /// on a path some eight times slower (6.4 ms against 0.8 for 1300x1300).
    func draw(flipped image: CGImage, in rect: CGRect, opacity: Double = 1) {
        let fade = opacity < 0.998
        if fade, let faded = image.faded(opacity) { draw(flipped: faded, in: rect); return }
        let rect = pixelAligned(rect, for: image) ?? rect
        saveGState()
        // The alpha is the state of this save, so the fallback (a picture `faded` can't make) leaves none behind.
        if fade { setAlpha(opacity) }
        translateBy(x: rect.minX, y: rect.maxY)
        scaleBy(x: 1, y: -1)
        draw(image, in: CGRect(origin: .zero, size: rect.size))
        restoreGState()
    }

    /// `image` blended onto the bitmap's own pixels, spread over the cores: 0.7 ms for a full 3600x2260 window where Core
    /// Graphics, on one, takes 2.2. Only for a context that draws straight onto its bitmap (`PlexampDrawContext.isPlain`).
    /// False, having drawn nothing, for a small picture (handing it out costs more), one not on whole pixels, one a clip cuts between two,
    /// or any drawn in a space that reverses an axis.
    func blend(_ image: CGImage, in rect: CGRect, opacity: Double) -> Bool {
        let t = userSpaceToDeviceSpaceTransform
        guard !reversesAxes, let base = data, bitsPerPixel == 32, alphaInfo == .premultipliedLast, image.isPremultipliedRGBA,
              let device = pixelAligned(rect, for: image)?.applying(t) else { return false }
        let whole = CGRect(x: device.minX.rounded(), y: device.minY.rounded(), width: CGFloat(image.width), height: CGFloat(image.height))
        let clip = boundingBoxOfClipPath.applying(t), near = Self.wholePixels(clip)
        guard Self.isWhole(clip, near) || clip.contains(whole) else { return false }
        let shown = whole.intersection(clip.contains(whole) ? whole : near).intersection(CGRect(x: 0, y: 0, width: width, height: height))
        guard shown.width * shown.height >= Self.blendMinimumPixels else { return false }
        guard let picture = opacity < 0.998 ? image.faded(opacity) : image, let pixels = picture.dataProvider?.data,
              CFDataGetLength(pixels) >= picture.bytesPerRow * picture.height, let bytes = CFDataGetBytePtr(pixels) else { return false }
        let w = vImagePixelCount(shown.width), h = vImagePixelCount(shown.height)
        var top = vImage_Buffer(data: UnsafeMutableRawPointer(mutating: bytes) + Int(shown.minY - whole.minY) * picture.bytesPerRow + Int(shown.minX - whole.minX) * 4,
                                height: h, width: w, rowBytes: picture.bytesPerRow)
        var bottom = vImage_Buffer(data: base + Int(shown.minY) * bytesPerRow + Int(shown.minX) * 4, height: h, width: w, rowBytes: bytesPerRow)
        // Named for BGRA, but only alpha's place, last, matters to it.
        return vImagePremultipliedAlphaBlend_BGRA8888(&top, &bottom, &bottom, vImage_Flags(kvImageNoFlags)) == kvImageNoError
    }

    /// Whether the space reverses an axis (a scale of -1, a mirror). Pictures made in device pixels and copied back in
    /// such a space come out turned, so they are drawn only through the space's own drawing.
    var reversesAxes: Bool {
        let t = userSpaceToDeviceSpaceTransform
        return t.a < 0 || t.d < 0
    }

    /// `rect` moved to whole device pixels and sized to `image`'s own, in an unturned space where the
    /// picture is within a pixel of it; nil otherwise. The picture moves at most half a pixel.
    func pixelAligned(_ rect: CGRect, for image: CGImage) -> CGRect? {
        let t = userSpaceToDeviceSpaceTransform
        guard t.b == 0, t.c == 0 else { return nil }
        let device = rect.applying(t)
        let w = CGFloat(image.width), h = CGFloat(image.height)
        guard abs(device.width - w) < 1.01, abs(device.height - h) < 1.01 else { return nil }
        return CGRect(x: device.minX.rounded(), y: device.minY.rounded(), width: w, height: h).applying(t.inverted())
    }

    /// The whole device pixels `area` covers inside the clip (an unturned space). The clip is the only bound to go by:
    /// inside a transparency layer the device's origin is the layer's, not the bitmap's.
    func shownPixels(of area: CGRect) -> CGRect {
        let shown = area.intersection(boundingBoxOfClipPath)
        return shown.isEmpty ? .zero : shown.applying(userSpaceToDeviceSpaceTransform).integral
    }

    /// A bitmap over the whole device pixels `area` covers inside the clip, in this context's user space, and where
    /// those pixels are; nil in a turned or reversed space, or where nothing of it shows.
    func layer(over area: CGRect) -> (context: CGContext, device: CGRect)? {
        let t = userSpaceToDeviceSpaceTransform
        guard t.b == 0, t.c == 0, !reversesAxes else { return nil }
        let clip = boundingBoxOfClipPath, device = shownPixels(of: area)
        guard !device.isEmpty, let c = CGContext.premultipliedSRGB(width: Int(device.width), height: Int(device.height)) else { return nil }
        // These device pixels, moved to the layer's corner, in the layer's user space (y up over its own device's y down).
        c.concatenate(t.concatenating(CGAffineTransform(translationX: -device.minX, y: -device.minY))
            .concatenating(c.userSpaceToDeviceSpaceTransform.inverted()))
        if !clip.contains(area) { c.clip(to: clip) }
        return (c, device)
    }
}

extension PlexampRenderer {
    /// Whether two frames are the same picture, byte for byte (`memcmp`: a fraction of a frame's cost).
    nonisolated static func samePixels(_ a: CFData?, _ b: CFData?) -> Bool {
        guard let a, let b, CFDataGetLength(a) == CFDataGetLength(b), let pa = CFDataGetBytePtr(a), let pb = CFDataGetBytePtr(b) else { return false }
        return memcmp(pa, pb, CFDataGetLength(a)) == 0
    }
}

extension CGImage {
    /// Whether two pictures of a size hold the same bytes.
    func looksLike(_ other: CGImage) -> Bool {
        guard width == other.width, height == other.height, bytesPerRow == other.bytesPerRow, let a = dataProvider?.data, let b = other.dataProvider?.data
        else { return false }
        return PlexampRenderer.samePixels(a, b)
    }

    /// 8-bit premultiplied RGBA, as the skin's layers and shaders' results are.
    var isPremultipliedRGBA: Bool {
        bitsPerComponent == 8 && bitsPerPixel == 32 && alphaInfo == .premultipliedLast && bitmapInfo.intersection(.byteOrderMask).rawValue == 0
    }

    /// The picture at `opacity`, every channel of its premultiplied pixels scaled; nil for one that isn't
    /// `isPremultipliedRGBA`.
    func faded(_ opacity: Double) -> CGImage? {
        guard isPremultipliedRGBA, let space = colorSpace, let data = dataProvider?.data, CFDataGetLength(data) >= bytesPerRow * height,
              let bytes = CFDataGetBytePtr(data), let out = malloc(bytesPerRow * height) else { return nil }
        var source = vImage_Buffer(data: UnsafeMutableRawPointer(mutating: bytes), height: vImagePixelCount(height), width: vImagePixelCount(width), rowBytes: bytesPerRow)
        var target = vImage_Buffer(data: out, height: source.height, width: source.width, rowBytes: bytesPerRow)
        let k = Int16((min(1, max(0, opacity)) * 4_096).rounded())
        let matrix: [Int16] = [k, 0, 0, 0, 0, k, 0, 0, 0, 0, k, 0, 0, 0, 0, k]
        // Rounded to the nearest: half the divisor added before it divides.
        let half = [Int32](repeating: 2_048, count: 4)
        guard vImageMatrixMultiply_ARGB8888(&source, &target, matrix, 4_096, nil, half, vImage_Flags(kvImageNoFlags)) == kvImageNoError,
              let provider = CGDataProvider(dataInfo: nil, data: out, size: bytesPerRow * height, releaseData: { _, bytes, _ in free(UnsafeMutableRawPointer(mutating: bytes)) })
        else { free(out); return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: bytesPerRow, space: space,
                       bitmapInfo: bitmapInfo, provider: provider, decode: nil, shouldInterpolate: shouldInterpolate, intent: renderingIntent)
    }
}
