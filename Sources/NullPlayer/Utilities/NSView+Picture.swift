import AppKit

extension NSView {
    /// The view as AppKit draws it now. A GPU-drawn view inside it comes out blank; see `shownPicture`.
    func displayedPicture() -> CGImage? {
        guard let rep = bitmapImageRepForCachingDisplay(in: bounds) else { return nil }
        cacheDisplay(in: bounds, to: rep)
        return rep.cgImage
    }

    /// `displayedPicture` with each visualization on show drawn in, read back from its engine.
    func shownPicture() -> CGImage? {
        guard let base = displayedPicture() else { return nil }
        let engines = visualizationViews.filter { !$0.isHiddenOrHasHiddenAncestor && !$0.visibleRect.isEmpty }
        guard !engines.isEmpty, bounds.width > 0,
              let context = CGContext(data: nil, width: base.width, height: base.height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return base }
        let scale = CGFloat(base.width) / bounds.width
        context.draw(base, in: CGRect(x: 0, y: 0, width: base.width, height: base.height))
        for engine in engines {
            var frame = convert(engine.bounds, from: engine)
            if isFlipped { frame.origin.y = bounds.height - frame.maxY }
            let pixels = CGRect(x: frame.minX * scale, y: frame.minY * scale, width: frame.width * scale, height: frame.height * scale)
            guard let picture = engine.renderOffscreenImage(pixelWidth: Int(pixels.width), pixelHeight: Int(pixels.height)) else { continue }
            // The readback's first row is its bottom one.
            context.saveGState()
            context.translateBy(x: 0, y: pixels.minY + pixels.maxY)
            context.scaleBy(x: 1, y: -1)
            context.draw(picture, in: pixels)
            context.restoreGState()
        }
        return context.makeImage() ?? base
    }

    private var visualizationViews: [VisualizationGLView] {
        subviews.flatMap { view in (view as? VisualizationGLView).map { [$0] } ?? view.visualizationViews }
    }
}
