import CoreGraphics

/// An `AudionFaceScene` to pixels: integer scale, nearest-neighbour, alpha kept. The harness and
/// the face window both draw through this, so what the sweep measures is what the screen shows.
/// The compositing reproduces FaceKit `AudionFaceView`'s layer stack in one CGContext; see
/// `AudionFaceDrawOp.Layer`.
enum AudionFaceRenderer {
    /// The whole face, or only `region` (face pixels): an image of the region alone, pixel for pixel
    /// what the whole face shows there, because every op composites only within its own rect.
    /// `AudionFaceCanvas` redraws the face window through regions.
    static func render(_ scene: AudionFaceScene, region: AudionFaceRect? = nil) -> CGImage? {
        let scale = scene.scale
        func device(_ rect: AudionFaceRect) -> CGRect { rect.scaled(by: scale).flipped(inHeight: scene.height * scale) }
        let bounds = device(region ?? AudionFaceRect(x: 0, y: 0, width: scene.width, height: scene.height))
        /// A buffer the size of `bounds`, drawn into in the whole face's device coordinates.
        func buffer() -> CGContext? {
            let context = CGContext.audionFaceBitmap(width: Int(bounds.width), height: Int(bounds.height))
            context?.translateBy(x: -bounds.minX, y: -bounds.minY)
            return context
        }
        guard let canvas = buffer() else { return nil }
        /// Draws an op's artwork: smoothly from its xBR-magnified copy for Smooth Pixel Art when it is
        /// drawn magnified, else (or until that copy is ready) as authored, nearest-neighbour.
        func draw(_ op: AudionFaceDrawOp, in context: CGContext) {
            let smooth = scene.smooth && scale > 1
                ? PixelArtSmoothing.magnified(op.image, devicePixelsPerPixel: CGFloat(scale), setPixels: scene.artworkPixels)
                : nil
            context.interpolationQuality = smooth == nil ? .none : .high
            context.draw(smooth ?? op.image, in: device(op.rect))
        }

        for layer in AudionFaceDrawOp.Layer.allCases {
            let ops = scene.ops.filter { $0.element.layer == layer }
            switch layer {
            case .base:
                for op in ops { canvas.clear(device(op.rect)); draw(op, in: canvas) }
            case .buttons:
                for op in ops { draw(op, in: canvas) }
            case .readouts:
                guard !ops.isEmpty, let readouts = buffer() else { continue }
                for op in ops { readouts.clear(device(op.rect)); draw(op, in: readouts) }
                // A stream animation replaces the readouts it covers, as faces like Plasmat and Nixie
                // Tube draw it; FaceKit draws them over it, so only the gaps between digits animate.
                for op in scene.ops { if case .animation = op.element { readouts.clear(device(op.rect)) } }
                readouts.makeImage().map { canvas.draw($0, in: bounds) }
            case .mask:
                guard let op = ops.first, let content = canvas.makeImage() else { continue }
                canvas.saveGState()
                canvas.clear(bounds)
                draw(op, in: canvas)
                canvas.setBlendMode(.sourceIn)
                canvas.draw(content, in: bounds)
                canvas.restoreGState()
            case .labels:
                for op in ops {
                    guard case .label(_, let offset) = op.element else { continue }
                    let box = device(op.rect)
                    canvas.saveGState()
                    canvas.clip(to: box)
                    // Top-aligned at its own pixel size, as FaceKit's flipped label lays it out.
                    canvas.draw(op.image, in: CGRect(x: box.minX + CGFloat(offset),
                                                     y: box.maxY - CGFloat(op.image.height),
                                                     width: CGFloat(op.image.width), height: CGFloat(op.image.height)))
                    canvas.restoreGState()
                }
            }
        }
        return canvas.makeImage()
    }
}
