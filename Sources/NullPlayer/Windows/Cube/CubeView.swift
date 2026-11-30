import AppKit

/// The cube window's content: the six faces as layers in one 3D scene, with the six real skin views
/// laid over it as subviews. Only the front face's real view is ever shown, untransformed over its
/// face, so a snapped cube takes input exactly as a `.wal` window does; while the cube turns every
/// real view is hidden and the faces show their mirrors — each skin's last presented picture.
///
/// The faces live in a layer-hosting child (`CubeLayerView`), because a layer-hosting view must not
/// have subviews and the real skin views must be subviews of something in this window: a view
/// outside a window never paints, so a mirror would never update.
final class CubeView: NSView {
    let scene = CubeLayerView()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        scene.frame = bounds
        scene.autoresizingMask = [.width, .height]
        addSubview(scene)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { false }
    override var acceptsFirstResponder: Bool { true }
}

/// The 3D scene: a perspective root, a transform layer that depth-sorts, and one layer per face.
final class CubeLayerView: NSView {
    private let transformLayer = CATransformLayer()
    private(set) var faceLayers: [CubeFace: CALayer] = [:]
    /// Over each mirror, a picture of the views the skin hosts (the library, a browser): they draw
    /// themselves, so the skin's own picture has a hole where they sit.
    private var overlayLayers: [CubeFace: CALayer] = [:]
    /// Over that, the cube's shared content — the library browser, the visualization engine — at
    /// each face's own holder for it.
    private var sharedLayers: [WinampModernComponentKind: [CubeFace: CALayer]] = [:]
    /// Mouse input on the scene itself (around and between the faces), forwarded to the controller.
    var onMouseDown: ((NSEvent) -> Void)?
    var onMouseDragged: ((NSEvent) -> Void)?
    var onMouseUp: ((NSEvent) -> Void)?
    var onRightMouseDown: ((NSEvent) -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        let root = CALayer()
        root.backgroundColor = NSColor.clear.cgColor
        layer = root
        wantsLayer = true
        root.addSublayer(transformLayer)
        for face in CubeFace.allCases {
            let faceLayer = CALayer()
            faceLayer.isDoubleSided = false
            faceLayer.contentsGravity = .resize
            faceLayer.backgroundColor = NSColor(white: 0.1, alpha: 1).cgColor
            faceLayer.edgeAntialiasingMask = [.layerLeftEdge, .layerRightEdge, .layerTopEdge, .layerBottomEdge]
            faceLayer.allowsEdgeAntialiasing = true
            let overlay = CALayer()
            overlay.contentsGravity = .resize
            faceLayer.addSublayer(overlay)
            let library = CALayer()
            library.contentsGravity = .resize
            let visualization = CALayer()
            // The engine's readback is bottom row first; each skin's box is its own shape.
            visualization.transform = CATransform3DMakeScale(1, -1, 1)
            visualization.contentsGravity = .resizeAspectFill
            visualization.masksToBounds = true
            for (kind, shared) in [(WinampModernComponentKind.library, library), (.visualization, visualization)] {
                shared.isHidden = true
                faceLayer.addSublayer(shared)
                sharedLayers[kind, default: [:]][face] = shared
            }
            transformLayer.addSublayer(faceLayer)
            faceLayers[face] = faceLayer
            overlayLayers[face] = overlay
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Place every face for `geometry`, with no implicit animation: the controller animates.
    /// `scale` shrinks the projected scene, so a cube larger than its window can still turn in it.
    func apply(_ geometry: CubeGeometry, scale: CGFloat, mirrorsHidden: Set<CubeFace>) {
        // The runloop's implicit transaction, not one of its own: a transaction begun outside it (a
        // timer's) commits at once, while AppKit shows the live skin views at the end of the turn. A
        // mirror hidden in its own transaction left the window empty for a frame at every snap.
        CATransaction.setDisableActions(true)
        var perspective = CATransform3DIdentity
        perspective.m34 = -1 / geometry.eyeDistance
        let centre = CGPoint(x: bounds.midX, y: bounds.midY)
        // A sublayer transform works about the layer's anchor point, which AppKit puts at a view
        // layer's corner: moved to the centre, the eye looks straight at the cube, as `facing` assumes.
        if let layer {
            let anchor = CGPoint(x: bounds.width * layer.anchorPoint.x, y: bounds.height * layer.anchorPoint.y)
            let offset = CGPoint(x: centre.x - anchor.x, y: centre.y - anchor.y)
            layer.sublayerTransform = [CATransform3DMakeTranslation(-offset.x, -offset.y, 0),
                                       CATransform3DMakeScale(scale, scale, 1), perspective,
                                       CATransform3DMakeTranslation(offset.x, offset.y, 0)]
                .reduce(CATransform3DIdentity, CATransform3DConcat)
        }
        transformLayer.frame = bounds
        for (face, faceLayer) in faceLayers {
            faceLayer.bounds = CGRect(origin: .zero, size: geometry.size.faceSize(face))
            overlayLayers[face]?.frame = faceLayer.bounds
            faceLayer.position = centre
            faceLayer.transform = geometry.transform(of: face)
            faceLayer.isHidden = mirrorsHidden.contains(face) || geometry.facing(face) <= 0
        }
    }

    func setMirror(_ picture: CGImage, of face: CubeFace) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        faceLayers[face]?.contents = picture
        CATransaction.commit()
    }

    func setOverlay(_ picture: CGImage?, of face: CubeFace) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        overlayLayers[face]?.contents = picture
        CATransaction.commit()
    }

    /// `picture` of the shared `kind` (library or visualization) on every face with a holder for it
    /// in `frames` (face points, bottom-left origin); the other faces show none.
    func setShared(_ kind: WinampModernComponentKind, _ pictures: [CubeFace: CGImage], at frames: [CubeFace: CGRect]) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (face, layer) in sharedLayers[kind] ?? [:] {
            let frame = frames[face] ?? .zero
            let picture = pictures[face]
            layer.isHidden = picture == nil || frames[face] == nil
            // Bounds and position, not frame: the visualization's layer is flipped.
            layer.bounds = CGRect(origin: .zero, size: frame.size)
            layer.position = CGPoint(x: frame.midX, y: frame.midY)
            layer.contents = picture
            if kind == .library, let picture { layer.contentsRect = Self.topLeftCrop(of: picture, toFill: frame.size) }
        }
        CATransaction.commit()
    }

    /// The part of `picture` that fills `size` unstretched, anchored at its top-left as a list or grid
    /// is: each skin's holder is its own shape. Unit coordinates, y up.
    static func topLeftCrop(of picture: CGImage, toFill size: CGSize) -> CGRect {
        guard picture.height > 0, size.height > 0 else { return CGRect(x: 0, y: 0, width: 1, height: 1) }
        let ratio = (size.width / size.height) / (CGFloat(picture.width) / CGFloat(picture.height))
        if ratio < 1 { return CGRect(x: 0, y: 0, width: ratio, height: 1) }
        return CGRect(x: 0, y: 1 - 1 / ratio, width: 1, height: 1 / ratio)
    }

    override func mouseDown(with event: NSEvent) { onMouseDown?(event) }
    override func mouseDragged(with event: NSEvent) { onMouseDragged?(event) }
    override func mouseUp(with event: NSEvent) { onMouseUp?(event) }
    override func rightMouseDown(with event: NSEvent) { onRightMouseDown?(event) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// A borderless window that takes the keyboard. The cube's lets the controller see ⌥-drags and
/// ⌘-arrows before the front skin does; zen's (`CubeZenBackdrop`) hands its keys and right-clicks to
/// its visualizer.
final class CubeWindow: NSWindow {
    /// Returns true when the controller consumed the event.
    var interceptor: ((NSEvent) -> Bool)?
    /// Returns true when the visualizer consumed the key.
    var keyHandler: ((NSEvent) -> Bool)?
    /// The visualizer's own menu, on a right-click anywhere on it.
    var menuProvider: (() -> NSMenu?)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func sendEvent(_ event: NSEvent) {
        if interceptor?(event) == true { return }
        if event.type == .rightMouseDown, let menu = menuProvider?(), let view = contentView {
            return NSMenu.popUpContextMenu(menu, with: event, for: view)
        }
        super.sendEvent(event)
    }

    override func keyDown(with event: NSEvent) {
        if keyHandler?(event) != true { super.keyDown(with: event) }
    }
}
