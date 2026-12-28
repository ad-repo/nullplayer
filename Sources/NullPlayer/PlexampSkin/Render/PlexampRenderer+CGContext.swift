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
    func draw(flipped image: CGImage, in rect: CGRect) {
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
}
