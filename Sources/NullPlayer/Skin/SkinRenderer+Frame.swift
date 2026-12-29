import AppKit

/// Drawing the pieces of a window frame so that they meet without a seam.
///
/// A classic window is drawn at 1.25 times its UI Size, so the edge of a sprite is often between two device
/// pixels. Two pieces that meet there each cover part of that pixel, and what is behind them shows through as a
/// thin line (#1305). On whole device pixels they meet exactly, whatever the scale and on any display.
extension SkinRenderer {
    /// `drawSprite` for a piece of a frame that touches another piece.
    func drawFrameSprite(from image: NSImage, sourceRect: NSRect, to destRect: NSRect, in context: CGContext) {
        let aligned = Self.pixelAligned(destRect, in: context)
        guard !aligned.isEmpty else { return }
        drawSprite(from: image, sourceRect: sourceRect, to: aligned, in: context)
    }

    /// Fills `rect` with `tile` side by side, the last one squeezed into what is left.
    func drawFrameRow(of tile: CGImage, in rect: NSRect, context: CGContext) {
        let image = NSImage(cgImage: tile, size: NSSize(width: tile.width, height: tile.height))
        for x in stride(from: rect.minX, to: rect.maxX, by: image.size.width) {
            let piece = NSRect(x: x, y: rect.minY, width: min(image.size.width, rect.maxX - x), height: rect.height)
            let aligned = Self.pixelAligned(piece, in: context)
            if !aligned.isEmpty { drawImage(image, in: aligned, context: context) }
        }
    }

    /// `rect` with each edge on the nearest device pixel of `context`. Rects that share an edge still share it.
    static func pixelAligned(_ rect: NSRect, in context: CGContext) -> NSRect {
        // Neighbours can work out a shared edge a rounding error apart, which counts when it is half way
        // between two pixels.
        func pixel(_ edge: CGFloat) -> CGFloat { ((edge * 1024).rounded() / 1024).rounded() }
        let device = context.convertToDeviceSpace(rect)
        let x = pixel(device.minX), y = pixel(device.minY)
        return context.convertToUserSpace(CGRect(x: x, y: y, width: pixel(device.maxX) - x, height: pixel(device.maxY) - y))
    }
}
