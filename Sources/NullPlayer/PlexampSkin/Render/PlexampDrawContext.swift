import CoreGraphics

/// Where a node is drawn and what the nodes round it have set for it. A value, handed down the tree: what a node changes
/// reaches its children and nothing after them.
struct PlexampDrawContext {
    var cg: CGContext
    /// Device pixels per skin point, for shaders and offscreen layers.
    var pixelScale: Double
    /// The scene's root, whose leading backdrop layers are drawn as one kept picture.
    var root: PlexampSceneNode?
    /// How far the page is scrolled up into the queue; a `fixed` node stays where it sits on the screen.
    var scroll: CGFloat = 0
    /// How far the player is pulled past its top (`PlexampSkinStage.pull`): the skin moves down with it, and
    /// each `bleed` layer grows from its bottom edge to fill the gap (skins.md § `bleed`).
    var pull: CGFloat = 0
    /// Drawing the scene's backdrop alone: the root's own paint and the children laid over the whole of it that
    /// hold nothing to read or touch (skins.md § `queueBackdrop`).
    var backdropOnly = false
    /// The queue column's scrolling box: its rows drawn moved up by `offset`, clipped to it, and faded
    /// out over `fade` points at its foot (skins.md § `scrolls`, `queueFade`).
    var scrollBox: (node: ObjectIdentifier, frame: CGRect, offset: CGFloat, fade: CGFloat)?
    /// How the repeat round the node moves its entries.
    var repeatMove: (seconds: Double, curve: PlexampCurve)?
    /// The node being drawn flat into a picture of itself, for its 3D turn.
    var flattening: PlexampSceneNode?

    /// The opacity of a node that paints with one drawing, for that drawing to take (`PlexampRenderer.paintsOnce`).
    var opacity = 1.0

    /// The same, drawn into another surface, which is itself drawn at the opacity.
    func onto(_ cg: CGContext) -> PlexampDrawContext {
        var other = self
        other.cg = cg
        other.opacity = 1
        return other
    }
}
