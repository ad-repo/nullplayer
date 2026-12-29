import Accelerate
import CoreGraphics

extension CGContext {
    /// An 8-bit premultiplied sRGB bitmap, the pixel format the skin's layers and pictures are drawn into.
    static func premultipliedSRGB(width: Int, height: Int) -> CGContext? {
        CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    /// Draws an image upright in a context whose user space is y-down. A picture within a pixel of `rect`'s
    /// size in device pixels (an offscreen layer or a shader's output, made at whole pixels; a cover scaled
    /// by `resampled`) lands on whole pixels at exactly its own size: Core Graphics copies such a draw
    /// (0.23 ms for 1560x1520) where a fraction of a pixel's offset or scale resamples it all (7.5 ms).
    /// With an `opacity`, the picture is faded before it is drawn: under a context's alpha Core Graphics blends it
    /// on a path some eight times slower (6.4 ms against 0.8 for 1300x1300).
    func draw(flipped image: CGImage, in rect: CGRect, opacity: Double = 1) {
        if opacity < 0.998 {
            if let faded = image.faded(opacity) { draw(flipped: faded, in: rect); return }
            setAlpha(opacity)
        }
        let rect = pixelAligned(rect, for: image) ?? rect
        saveGState()
        translateBy(x: rect.minX, y: rect.maxY)
        scaleBy(x: 1, y: -1)
        draw(image, in: CGRect(origin: .zero, size: rect.size))
        restoreGState()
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
    /// those pixels are; nil in a turned space or where nothing of it shows.
    func layer(over area: CGRect) -> (context: CGContext, device: CGRect)? {
        let t = userSpaceToDeviceSpaceTransform
        guard t.b == 0, t.c == 0 else { return nil }
        let clip = boundingBoxOfClipPath, device = shownPixels(of: area)
        guard !device.isEmpty, let c = CGContext.premultipliedSRGB(width: Int(device.width), height: Int(device.height)) else { return nil }
        // These device pixels, moved to the layer's corner, in the layer's user space (y up over its own device's y down).
        c.concatenate(t.concatenating(CGAffineTransform(translationX: -device.minX, y: -device.minY))
            .concatenating(c.userSpaceToDeviceSpaceTransform.inverted()))
        if !clip.contains(area) { c.clip(to: clip) }
        return (c, device)
    }
}

extension CGImage {
    /// The picture at `opacity`, every channel of its premultiplied pixels scaled; nil for a picture that isn't 8-bit
    /// premultiplied RGBA, as the skin's layers and shaders' results are.
    func faded(_ opacity: Double) -> CGImage? {
        guard bitsPerComponent == 8, bitsPerPixel == 32, alphaInfo == .premultipliedLast, let space = colorSpace,
              bitmapInfo.intersection(.byteOrderMask).rawValue == 0, let data = dataProvider?.data, CFDataGetLength(data) >= bytesPerRow * height,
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
