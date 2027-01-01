import CoreGraphics

/// The player's own rating control, which a skin places with `"widget": "rating"` (skins.md § `widget`): five stars, as
/// NullPlayer rates, in the middle of the node. The other widgets are Plexamp's own player's parts; no skin in the
/// corpus places one, and they draw nothing.
enum PlexampRatingWidget {
    static func isOne(_ n: PlexampSceneNode) -> Bool { n.type == "widget" && n.node.properties["widget"] as? String == "rating" }

    /// The star of five at a point of the node, 1 to 5; nil beside them.
    static func star(at p: CGPoint, in frame: CGRect, scale: CGFloat) -> Int? {
        (1...5).first { cell($0, in: frame, scale: scale).contains(p) }
    }

    /// The window's points from one star to the next: the stars are the app's own, the same size whatever the skin's scale
    /// (measured in Plexamp 5.1.0-beta.6).
    private static let pitch: CGFloat = 16

    /// `scale`: the window's points to one of the skin's.
    static func cell(_ i: Int, in frame: CGRect, scale: CGFloat) -> CGRect {
        let pitch = pitch / max(scale, 0.01)
        return CGRect(x: frame.midX + (CGFloat(i) - 3.5) * pitch, y: frame.minY, width: pitch, height: frame.height)
    }
}
