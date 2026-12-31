import CoreGraphics
import Foundation

/// Where the queue goes, as the language numbers it (skins.md § `queueAt`).
enum PlexampQueuePlace: Int {
    /// NullPlayer's own playlist.
    case app = -2
    case none = -1
    case below = 0
    case right = 1
    case left = 2

    var isBeside: Bool { self == .right || self == .left }
}

/// How a window is shared between the player and its queue's column, and the scale the player is drawn at: worked out
/// before a frame's program runs, which reads it (skins.md § `below`, `queueAt`, `queueWidth`).
struct PlexampWindowLayout {
    let queueAt: PlexampQueuePlace
    /// The player's part of the window and the queue's column, in window points; no column below.
    let player: CGRect
    let column: CGRect?
    /// The player's size in the skin's points, and its scale.
    let metrics: PlexampSkinMetrics

    var scale: CGFloat { CGFloat(metrics.scale) }

    /// `whole` is the whole window's own metrics, and `queueAt` where the skin asks for its queue: a window too narrow
    /// for a column has it below. `isHalved`: a half each, for a shape's two faces, the queue's empty without one.
    init(skin: PlexampSkin, window: CGSize, zoom: Double, whole: PlexampSkinMetrics, queueAt: PlexampQueuePlace,
         isHalved: Bool = false) {
        var player = CGRect(origin: .zero, size: window), column: CGRect?
        if isHalved {
            player.size.width /= 2
            // Clear of the hinge and of the face's rounded edge.
            if queueAt.isBeside { column = player.offsetBy(dx: player.width, dy: 0).insetBy(dx: (player.width * 0.03).rounded(), dy: 0) }
        } else if queueAt.isBeside {
            func width(_ playerScale: CGFloat) -> CGFloat {
                Self.columnWidth(skin, window, playerScale: playerScale, wholeScale: CGFloat(whole.scale))
            }
            // The player's scale is its part's, and its part is what the column leaves: settle both.
            // Each step swings back most of the last, so it is damped by half; a dozen settle it.
            var s = CGFloat(whole.scale)
            for _ in 0..<12 {
                let part = CGSize(width: max(1, window.width - width(s)), height: window.height)
                s = (s + CGFloat(PlexampSkinMetrics.compute(skin.json, window: part, zoom: zoom).scale)) / 2
            }
            let cw = width(s)
            // "A screen that would leave the player under 320 points beside it keeps the queue below."
            if window.width - cw >= 320, (window.width - cw) / s >= 320 {
                let onRight = queueAt == .right
                column = CGRect(x: onRight ? window.width - cw : 0, y: 0, width: cw, height: window.height)
                player = CGRect(x: onRight ? 0 : cw, y: 0, width: window.width - cw, height: window.height)
            }
        }
        self.queueAt = queueAt.isBeside && column == nil ? .below : queueAt
        self.player = player
        self.column = column
        metrics = PlexampSkinMetrics.compute(skin.json, window: player.size, zoom: zoom)
    }

    /// The column's width in window points, as Plexamp's desktop lays it out (measured with probe skins and
    /// the nano at six sizes, `reference/harness.md` § *The oracle*): a share of the window, 38% by default
    /// and never under 320 window points, or `queueWidth` points at the whole window's scale in a landscape
    /// window and at the player's otherwise.
    // ponytail: the points rule is fitted to the measurements; the spec says only "points".
    private static func columnWidth(_ skin: PlexampSkin, _ window: CGSize, playerScale: CGFloat, wholeScale: CGFloat) -> CGFloat {
        switch skin.package.json["queueWidth"] {
        case let n as NSNumber:
            let wide = Double(window.width) >= Double(window.height) * skin.landscapeAt
            return CGFloat(n.doubleValue) * (wide ? wholeScale : playerScale)
        case let s as String where s.hasSuffix("%"): return max(320, window.width * CGFloat(Double(s.dropLast()) ?? 38) / 100)
        default: return max(320, window.width * 0.38)
        }
    }
}
