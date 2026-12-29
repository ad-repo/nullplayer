import AppKit

extension NSView {
    /// The view as AppKit draws it now, its shorter side at most `maxSide` pixels. A GPU-drawn view inside it comes out blank; see
    /// `shownPicture`.
    func displayedPicture(maxSide: CGFloat = .infinity) -> CGImage? {
        let scale = window?.backingScaleFactor ?? 1
        let shorter = min(bounds.width, bounds.height) * scale
        let ratio = shorter > 0 ? min(1, maxSide / shorter) : 1
        // Only the small rep is made when the picture is cut down: a full-size one would be thrown away.
        let small = ratio < 1 ? NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: max(1, Int(bounds.width * scale * ratio)), pixelsHigh: max(1, Int(bounds.height * scale * ratio)),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) : nil
        small?.size = bounds.size
        guard let rep = small ?? bitmapImageRepForCachingDisplay(in: bounds) else { return nil }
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
            // At the opacity the view is drawn at, as the window shows it.
            context.saveGState()
            context.setAlpha(source.opacity(in: self))
            context.draw(picture, in: pixels)
            context.restoreGState()
        }
        return context.makeImage() ?? base
    }

    /// The `alphaValue` this view is drawn at inside `ancestor`: its own and its superviews' up to, not including, `ancestor`.
    func opacity(in ancestor: NSView) -> CGFloat {
        var alpha: CGFloat = 1
        var view: NSView? = self
        while let current = view, current !== ancestor {
            alpha *= current.alphaValue
            view = current.superview
        }
        return alpha
    }

    /// The GPU-drawn views in this one, not looking inside one for more.
    var gpuPicturedViews: [any GPUPicturedView] {
        subviews.flatMap { view in (view as? any GPUPicturedView).map { [$0] } ?? view.gpuPicturedViews }
    }
}
