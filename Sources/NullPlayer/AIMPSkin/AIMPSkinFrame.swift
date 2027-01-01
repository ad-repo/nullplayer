import CoreGraphics
import Foundation

/// One drawn frame and what can be clicked on it.
struct AIMPSkinFrame: Sendable {
    let image: CGImage
    /// Topmost last, as drawn.
    let targets: [AIMPSkinTarget]
    /// The image's alpha: where the window is.
    var alpha: AIMPAlphaMask?
    /// Each shown control's tooltip (its `Hint`), topmost last.
    var hints: [Hint] = []
    struct Hint: Sendable {
        let rect: CGRect
        let text: String
        let control: AIMPSkinControl.ID
    }
    /// Where each named item and control was drawn, for `IsActive` on the next frame.
    var namedRects: [String: CGRect] = [:]
    /// A control's `OnMouseEnter`, `OnMouseMove` and `OnMouseLeave` handlers, where it was drawn.
    struct MouseHandlers: Sendable {
        let name: String
        /// The control's rect, which `X` and `Y` are measured from.
        let rect: CGRect
        let enter: String?
        let move: String?
        let leave: String?
        /// The part of `rect` in sight, when what holds it cuts it (a scroll view, a dock site).
        var visibleRect: CGRect? = nil

        /// Whether the pointer at `point` is over the control where it shows.
        func contains(_ point: CGPoint) -> Bool { (visibleRect ?? rect).contains(point) }
    }
    var mouseHandlers: [MouseHandlers] = []
    /// Each gauge's value this frame and how it eases toward it.
    var gauges: [AIMPSkinControl.ID: AIMPSkinGauges.Gauge] = [:]
    /// The quick search box's font, for the field the window types into over it.
    var searchFont: AIMPSkinFont?
    /// The items this layout hid (`AIMPSkinState.Script.autoHidden`), for the next frame's bindings.
    var autoHidden: Set<String> = []
    /// The visualization displays' rects, where an effects surface goes (`AIMPVisualMode.effects`).
    var visualizations: [CGRect] = []
    /// While effects run, what the skin draws over its visualization displays (ZiX v3.6's arrows and menu
    /// key, a display's `CoverFrame`), clear elsewhere, at `image`'s size: it goes over the effects surfaces.
    var effectsCover: CGImage?
    /// Pixels of `image` per skin pixel (the window's UI size times the screen's); every rect and
    /// point here is in skin pixels.
    var scale: CGFloat = 1

    /// What a left press at `point` reaches, and what lights under the pointer.
    func target(at point: CGPoint) -> AIMPSkinTarget? { AIMPSkinTarget.pressed(targets, at: point) }
    /// What a right click at `point` reaches: a label's own menu, whatever is under it.
    func rightTarget(at point: CGPoint) -> AIMPSkinTarget? { AIMPSkinTarget.topmost(targets, at: point) }
    /// The tooltip of the control a click at `point` reaches (`target`), shaped as its picture is:
    /// Aurorae's dial is five keys on one 170-px square (shuffle, repeat, previous, play, next),
    /// and the whole square said "Next track", the topmost. Over a key with none, none: never the
    /// playing track from a display under it. Where no click lands, a label's over its rect.
    func hint(at point: CGPoint) -> String? {
        if let target = target(at: point) {
            return hints.last(where: { $0.control == target.control && $0.rect.contains(point) })?.text
        }
        let clickable = Set(targets.map(\.control))
        return hints.last { $0.rect.contains(point) && !clickable.contains($0.control) }?.text
    }

    /// The colour drawn at `point`, `0xAARRGGBB`; nil off the image. Opaque pixels only: a translucent
    /// pixel's RGB comes back premultiplied by its alpha, as the image holds it.
    func colour(at point: CGPoint) -> UInt32? {
        let x = Int(point.x * scale), y = Int(point.y * scale)
        guard x >= 0, y >= 0, x < image.width, y < image.height, let pixel = image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)) else { return nil }
        var rgba = [UInt8](repeating: 0, count: 4)
        let drawn = rgba.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return true
        }
        guard drawn else { return nil }
        return UInt32(rgba[3]) << 24 | UInt32(rgba[0]) << 16 | UInt32(rgba[1]) << 8 | UInt32(rgba[2])
    }

    /// Whether a pixel is part of the window: anything drawn there.
    func isOpaque(at point: CGPoint) -> Bool { alpha?.covers(Int(point.x * scale), Int(point.y * scale)) ?? false }

    /// Whether the pixel at `point` is mostly opaque: part of what the skin shows, not the faint
    /// soft shadow or glow around it (which `isOpaque` counts, as a click there reaches the skin).
    func isSolid(at point: CGPoint) -> Bool { (alpha?.alpha(Int(point.x * scale), Int(point.y * scale)) ?? 0) >= 128 }

    /// The alpha from which a pixel is the skin's frame line, which AIMP docks and snaps by: the
    /// soft shadow some skins draw around their frame ramps up to about 200 over 4–18 px before it
    /// (AIMP 5.40, A4 3.2: two forms dock with their frame lines touching, their windows overlapping
    /// by both margins, and a form snaps to the screen edge with its margin past it).
    static let edgeAlpha: UInt8 = 200

    /// How far in from each side of `rect` (top first, as drawn) the skin's visible edge is, in skin
    /// pixels: the first pixel at least `edgeAlpha` opaque, looked for along three lines across each
    /// side (a notch or a rounded corner on one does not move it), at most `farthest` in. A side where
    /// any line finds none that near is not inset, so a skin with no margin docks by its whole rect.
    func visibleEdgeInsets(of rect: CGRect, farthest: CGFloat) -> NSEdgeInsets {
        guard let alpha, rect.width > 0, rect.height > 0 else { return NSEdgeInsets() }
        let reach = Int(farthest.rounded(.down))
        func inset(_ lines: [CGFloat], _ point: (CGFloat, CGFloat) -> CGPoint) -> CGFloat {
            CGFloat(lines.map { line in
                (0..<reach).first { step in
                    let p = point(line, CGFloat(step) + 0.5)
                    return alpha.alpha(Int(p.x * scale), Int(p.y * scale)) >= Self.edgeAlpha
                } ?? 0
            }.min() ?? 0)
        }
        let rows = [0.25, 0.5, 0.75].map { rect.minY + rect.height * $0 }
        let columns = [0.25, 0.5, 0.75].map { rect.minX + rect.width * $0 }
        return NSEdgeInsets(top: inset(columns) { x, step in CGPoint(x: x, y: rect.minY + step) },
                            left: inset(rows) { y, step in CGPoint(x: rect.minX + step, y: y) },
                            bottom: inset(columns) { x, step in CGPoint(x: x, y: rect.maxY - step) },
                            right: inset(rows) { y, step in CGPoint(x: rect.maxX - step, y: y) })
    }

    /// What the frame draws, in skin pixels (`AIMPAlphaMask.drawnBounds`, which counts `image`'s).
    var drawnBounds: CGRect? {
        alpha?.drawnBounds.map {
            CGRect(x: ($0.minX / scale).rounded(.down), y: ($0.minY / scale).rounded(.down),
                   width: ($0.maxX / scale).rounded(.up) - ($0.minX / scale).rounded(.down),
                   height: ($0.maxY / scale).rounded(.up) - ($0.minY / scale).rounded(.down))
        }
    }

    /// `rect`, in skin pixels, as a rect of `image`.
    func imageRect(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minX * scale, y: rect.minY * scale, width: rect.width * scale, height: rect.height * scale)
    }
}
