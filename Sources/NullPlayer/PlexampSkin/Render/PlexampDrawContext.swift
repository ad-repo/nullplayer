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
    /// The layers that fill the gap it leaves (`PlexampRenderer.growing`).
    var growing: Set<ObjectIdentifier> = []
    /// The part of the scene being drawn.
    var pass = PlexampPass.whole
    /// The queue column's scrolling box: its rows drawn moved up by `offset`, clipped to it, and faded
    /// out over `fade` points at its foot (skins.md § `scrolls`, `queueFade`).
    var scrollBox: (node: ObjectIdentifier, frame: CGRect, offset: CGFloat, fade: CGFloat)?
    /// How the repeat round the node moves its entries.
    var repeatMove: (seconds: Double, curve: PlexampCurve)?
    /// Whether the node is on a shelf: its entries move by its own `at`, not by the repeat's ease.
    var onShelf = false
    /// The node being drawn flat into a picture of itself, for its 3D turn.
    var flattening: PlexampSceneNode?

    /// The opacity of a node that paints with one drawing, for that drawing to take (`PlexampRenderer.paintsOnce`).
    var opacity = 1.0

    /// Whether `cg` draws straight onto its bitmap: its clip a rectangle, and no blend, shadow or transparency layer
    /// set. Core Graphics can't be asked, so whatever sets one says so (`covered`).
    private(set) var isPlain = true

    /// The same, under a clip that isn't a rectangle, a blend, a shadow or a transparency layer.
    var covered: PlexampDrawContext {
        var other = self
        other.isPlain = false
        return other
    }

    /// `body` drawn into a transparency layer of Core Graphics' own, at `opacity` and under what `cg` already holds; bounded
    /// by `area` when it is known. The one way to open one round nodes: they must know they are in it.
    func transparencyLayer(opacity: Double = 1, in area: CGRect? = nil, _ body: (PlexampDrawContext) -> Void) {
        cg.saveGState()
        cg.setAlpha(opacity)
        if let area { cg.beginTransparencyLayer(in: area, auxiliaryInfo: nil) } else { cg.beginTransparencyLayer(auxiliaryInfo: nil) }
        body(covered)
        cg.endTransparencyLayer()
        cg.restoreGState()
    }

    /// Draws a picture made on whole pixels over `rect`, straight onto the bitmap where it can be.
    func draw(_ image: CGImage, in rect: CGRect, opacity: Double = 1) {
        if isPlain, cg.blend(image, in: rect, opacity: opacity) { return }
        cg.draw(flipped: image, in: rect, opacity: opacity)
    }

    /// Draws a picture made in device pixels (a GPU result, a device-pixel layer) onto the device pixels `device`, as it
    /// is. `draw(_:in:)` takes a source picture, which a reversed or turned space turns: here the space is set aside first.
    func drawDevice(_ image: CGImage, at device: CGRect, opacity: Double = 1) {
        let t = cg.userSpaceToDeviceSpaceTransform, rect = device.applying(t.inverted())
        if isPlain, cg.blend(image, in: rect, opacity: opacity) { return }
        guard cg.reversesAxes || t.b != 0 || t.c != 0 else { cg.draw(flipped: image, in: rect, opacity: opacity); return }
        cg.saveGState()
        cg.concatenate(t.inverted())
        cg.draw(flipped: image, in: device, opacity: opacity)
        cg.restoreGState()
    }

    /// The same, drawn into another surface, which is itself drawn at the opacity.
    func onto(_ cg: CGContext) -> PlexampDrawContext {
        var other = self
        other.cg = cg
        other.opacity = 1
        other.isPlain = true
        return other
    }
}
