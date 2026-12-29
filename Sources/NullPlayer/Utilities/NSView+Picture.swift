import AppKit

extension NSView {
    /// The view as AppKit draws it now, its shorter side at most `maxSide` pixels. A GPU-drawn view inside it comes out blank; see
    /// `shownPicture`.
    func displayedPicture(maxSide: CGFloat = .infinity) -> CGImage? {
        guard var rep = bitmapImageRepForCachingDisplay(in: bounds) else { return nil }
        let ratio = maxSide / CGFloat(max(min(rep.pixelsWide, rep.pixelsHigh), 1))
        if ratio < 1, let small = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: max(1, Int(CGFloat(rep.pixelsWide) * ratio)), pixelsHigh: max(1, Int(CGFloat(rep.pixelsHigh) * ratio)),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) {
            small.size = bounds.size
            rep = small
        }
        cacheDisplay(in: bounds, to: rep)
        return rep.cgImage
    }

    /// `displayedPicture` with the newest frame of each GPU-drawn view on show drawn in.
    func shownPicture(maxSide: CGFloat = .infinity) -> CGImage? {
        guard let base = displayedPicture(maxSide: maxSide) else { return nil }
        let sources = gpuPicturedViews.filter { !$0.isHiddenOrHasHiddenAncestor && !$0.visibleRect.isEmpty }
        guard !sources.isEmpty, bounds.width > 0,
              let context = CGContext(data: nil, width: base.width, height: base.height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return base }
        let scale = CGFloat(base.width) / bounds.width
        context.draw(base, in: CGRect(x: 0, y: 0, width: base.width, height: base.height))
        for source in sources {
            var frame = convert(source.bounds, from: source)
            if isFlipped { frame.origin.y = bounds.height - frame.maxY }
            let pixels = CGRect(x: frame.minX * scale, y: frame.minY * scale, width: frame.width * scale, height: frame.height * scale)
            guard let picture = source.frameTap.latest
                    ?? source.frameNow(pixelWidth: Int(pixels.width), pixelHeight: Int(pixels.height)) else { continue }
            context.draw(picture, in: pixels)
        }
        return context.makeImage() ?? base
    }

    /// The GPU-drawn views in this one, not looking inside one for more.
    var gpuPicturedViews: [any GPUPicturedView] {
        subviews.flatMap { view in (view as? any GPUPicturedView).map { [$0] } ?? view.gpuPicturedViews }
    }
}
