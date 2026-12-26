import CoreGraphics

/// The player's own rating control, which a skin places with `"widget": "rating"` (skins.md § `widget`): five stars, as
/// NullPlayer rates, in the middle of the node. The other widgets are Plexamp's own player's parts; no skin in the
/// corpus places one, and they draw nothing.
enum PlexampRatingWidget {
    static func isOne(_ n: PlexampSceneNode) -> Bool { n.type == "widget" && n.node.properties["widget"] as? String == "rating" }

    /// The star of five at a point of the node, 1 to 5; nil beside them.
    static func star(at p: CGPoint, in frame: CGRect) -> Int? {
        (1...5).first { cell($0, in: frame).contains(p) }
    }

    /// Points from one star to the next: Plexamp's 32 pixels in a 960x640 window.
    // ponytail: in the skin's points, so the stars grow with the skin; Plexamp's may keep the app's own size.
    private static let pitch = 16.4

    static func cell(_ i: Int, in frame: CGRect) -> CGRect {
        CGRect(x: frame.midX + (CGFloat(i) - 3.5) * pitch, y: frame.minY, width: pitch, height: frame.height)
    }
}
