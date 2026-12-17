import CoreGraphics
import QuartzCore
import AppKit
import simd

/// One face of the cube. Raw values are the face numbers the menu and the saved state use.
enum CubeFace: Int, CaseIterable {
    case front, right, back, left, top, bottom

    /// Outward normal, texture right and texture up, in cube space (x right, y up, z towards the
    /// viewer — Core Animation's axes). Right × up = normal for every face, so each is a rotation.
    var basis: (normal: SIMD3<Double>, right: SIMD3<Double>, up: SIMD3<Double>) {
        switch self {
        case .front: return ([0, 0, 1], [1, 0, 0], [0, 1, 0])
        case .back: return ([0, 0, -1], [-1, 0, 0], [0, 1, 0])
        case .right: return ([1, 0, 0], [0, 0, -1], [0, 1, 0])
        case .left: return ([-1, 0, 0], [0, 0, 1], [0, 1, 0])
        case .top: return ([0, 1, 0], [1, 0, 0], [0, 0, -1])
        case .bottom: return ([0, -1, 0], [1, 0, 0], [0, 0, 1])
        }
    }

    /// Which box dimensions are this face's width and height.
    var axes: (width: CubeAxis, height: CubeAxis) {
        switch self {
        case .front, .back: return (.width, .height)
        case .left, .right: return (.depth, .height)
        case .top, .bottom: return (.width, .depth)
        }
    }

    /// The axis along this face's normal: half of it is the face's distance from the centre.
    var depthAxis: CubeAxis {
        switch self {
        case .front, .back: return .depth
        case .left, .right: return .width
        case .top, .bottom: return .height
        }
    }

    /// The orientation that shows this face forward and upright.
    var forwardOrientation: simd_quatd {
        let (normal, right, up) = basis
        // The rotation taking (right, up, normal) to (x, y, z) is the transpose of the one whose
        // columns they are.
        return simd_quatd(simd_double3x3(rows: [right, up, normal]))
    }
}

enum CubeAxis: CaseIterable { case width, height, depth }

/// The box: front and back are W×H, left and right D×H, top and bottom W×D. In view points. Kept a
/// true cube — every face the same square — by `init(edge:)` and `clamped`.
struct CubeSize: Equatable {
    var width: CGFloat
    var height: CGFloat
    var depth: CGFloat

    init(width: CGFloat, height: CGFloat, depth: CGFloat) {
        self.width = width
        self.height = height
        self.depth = depth
    }

    init(edge: CGFloat) { self.init(width: edge, height: edge, depth: edge) }

    /// Both cubes' edge at a UI Size: 400 points at 100%. UI Size is the cubes' only size.
    static func edge(uiScale: CGFloat) -> CGFloat { 400 * uiScale }

    subscript(axis: CubeAxis) -> CGFloat {
        get {
            switch axis {
            case .width: return width
            case .height: return height
            case .depth: return depth
            }
        }
        set {
            switch axis {
            case .width: width = newValue
            case .height: height = newValue
            case .depth: depth = newValue
            }
        }
    }

    func faceSize(_ face: CubeFace) -> CGSize {
        CGSize(width: self[face.axes.width], height: self[face.axes.height])
    }

    /// The cube's edge clamped to every face's limits: the largest minimum wins, then the smallest
    /// maximum, unless the two conflict, where the minimum wins (that face cannot draw any smaller).
    func clamped(minimum: [CGSize], maximum: [CGSize]) -> CubeSize {
        let low = minimum.reduce(1) { max($0, $1.width, $1.height) }
        let high = maximum.reduce(CGFloat.greatestFiniteMagnitude) { min($0, $1.width, $1.height) }
        return CubeSize(edge: max(low, min(high, width)))
    }

    /// Half the diagonal: the radius the cube sweeps as it turns.
    var radius: CGFloat { 0.5 * (width * width + height * height + depth * depth).squareRoot() }
}

/// Where the cube's faces are for one orientation. Pure: the view turns these into layer transforms.
struct CubeGeometry {
    var size: CubeSize
    var orientation: simd_quatd
    /// How far the cube's centre sits behind the window's plane. The face snapped forward lies on
    /// the plane, so it projects at exactly its own size and the real skin view can sit over it.
    var centreDepth: CGFloat
    /// Distance from the plane to the eye, for the perspective (`m34 = -1 / eyeDistance`).
    var eyeDistance: CGFloat { 3 * max(size.width, size.height, size.depth) }

    init(size: CubeSize, front: CubeFace) {
        self.size = size
        orientation = front.forwardOrientation
        centreDepth = size[front.depthAxis] / 2
    }

    func rotated(_ vector: SIMD3<Double>) -> SIMD3<Double> { orientation.act(vector) }

    /// A face's centre in window space, relative to the cube's on-screen centre.
    func centre(of face: CubeFace) -> SIMD3<Double> {
        rotated(face.basis.normal) * Double(size[face.depthAxis] / 2) - [0, 0, Double(centreDepth)]
    }

    /// The size of the cube's projection on the window's plane: its corners seen from the eye.
    var projectedSize: CGSize {
        let eye = Double(eyeDistance)
        var reach = SIMD2<Double>(0, 0)
        let half = SIMD3(Double(size.width), Double(size.height), Double(size.depth)) / 2
        for corner in 0..<8 {
            let signs = SIMD3<Double>(corner & 1 == 0 ? -1 : 1, corner & 2 == 0 ? -1 : 1, corner & 4 == 0 ? -1 : 1)
            let p = rotated(signs * half) - [0, 0, Double(centreDepth)]
            reach = simd_max(reach, simd_abs(SIMD2(p.x, p.y)) * eye / (eye - p.z))
        }
        return CGSize(width: 2 * reach.x, height: 2 * reach.y)
    }

    /// The square the cube needs to turn in without clipping: its sweep, magnified by the perspective
    /// where it comes nearest the eye.
    var requiredWindowSide: CGFloat {
        let radius = size.radius, eye = eyeDistance
        let nearest = max(0, radius - min(size.width, size.height, size.depth) / 2)
        return (2 * radius * eye / max(1, eye - nearest)).rounded(.up) + 24
    }

    /// How far the scene is shrunk to fit a view of `bounds` as it is now turned. 1 whenever the
    /// projection fits — always at rest, where it is the front face — so nothing jumps as a turn
    /// begins, and the front face projects at its own size under its live view.
    func sceneScale(in bounds: CGSize) -> CGFloat {
        let projection = projectedSize
        let room = CGSize(width: max(0, bounds.width - 24), height: max(0, bounds.height - 24))
        return min(1, room.width / max(projection.width, 1), room.height / max(projection.height, 1))
    }

    /// The window's frame for the cube: the turning square, cut down to `visible` (the screen's
    /// visible frame), and never smaller than `minimumFace`. Keeps its centre, then is pulled back
    /// onto the screen.
    func windowFrame(around centre: CGPoint, visible: CGRect?, minimumFace: CGSize) -> CGRect {
        let side = requiredWindowSide
        var size = CGSize(width: side, height: side)
        if let visible {
            size.width = max(minimumFace.width + 24, min(size.width, visible.width))
            size.height = max(minimumFace.height + 24, min(size.height, visible.height))
        }
        var frame = CGRect(x: (centre.x - size.width / 2).rounded(), y: (centre.y - size.height / 2).rounded(),
                           width: size.width.rounded(.up), height: size.height.rounded(.up))
        if let visible {
            frame.origin.x = min(max(frame.minX, visible.minX), max(visible.minX, visible.maxX - frame.width))
            frame.origin.y = min(max(frame.minY, visible.minY), max(visible.minY, visible.maxY - frame.height))
        }
        return frame
    }

    /// The edge a cube can show on a screen whose visible frame is `visible`: `edge`, or the largest that
    /// keeps its window (the face and its margin) on the screen. The chosen edge is the caller's to keep.
    static func fittedEdge(_ edge: CGFloat, visible: CGRect?) -> CGFloat {
        guard let visible else { return edge }
        return min(edge, min(visible.width, visible.height).rounded(.down) - 24)
    }

    /// UI Size's edge, fitted to `screen` (the main screen while a cube has no window yet). Both cubes size
    /// through this, so the screen rule is one rule.
    static func uiSizeEdge(on screen: NSScreen?) -> CGFloat {
        fittedEdge(CubeSize.edge(uiScale: WindowManager.shared.uiScaleLevel.scaleFactor),
                   visible: (screen ?? NSScreen.main)?.visibleFrame)
    }

    /// How squarely a face looks at the eye: 1 head on, 0 edge on, negative turned away.
    func facing(_ face: CubeFace) -> Double {
        let toEye = SIMD3<Double>(0, 0, Double(eyeDistance)) - centre(of: face)
        return simd_dot(rotated(face.basis.normal), simd_normalize(toEye))
    }

    /// Whether a face is in view at all, so it paints while the cube turns.
    func isVisible(_ face: CubeFace) -> Bool { facing(face) > 0 }

    /// The layer transform for a face layer whose bounds are its face size, centred on the cube.
    func transform(of face: CubeFace) -> CATransform3D {
        let (normal, right, up) = face.basis
        let r = rotated(right), u = rotated(up), n = rotated(normal)
        let c = centre(of: face)
        // Core Animation multiplies row vectors: rows are the images of x, y, z, then the translation.
        return CATransform3D(m11: r.x, m12: r.y, m13: r.z, m14: 0,
                             m21: u.x, m22: u.y, m23: u.z, m24: 0,
                             m31: n.x, m32: n.y, m33: n.z, m34: 0,
                             m41: c.x, m42: c.y, m43: c.z, m44: 1)
    }

    /// A trackball turn for a pointer movement of `delta` points (window space, y up). Travel of
    /// `radius` is a quarter turn: pass half the front face, and the point under the pointer follows
    /// it out to the cube's edge, as on a real trackball.
    static func trackballTurn(delta: CGVector, radius: CGFloat) -> simd_quatd {
        let distance = hypot(delta.dx, delta.dy)
        guard distance > 0 else { return simd_quatd(ix: 0, iy: 0, iz: 0, r: 1) }
        // Dragging right turns the front towards +x (about +y); dragging up turns it towards +y
        // (about -x).
        let axis = simd_normalize(SIMD3<Double>(-Double(delta.dy), Double(delta.dx), 0))
        return simd_quatd(angle: .pi / 2 * Double(distance / max(radius, 1)), axis: axis)
    }

    /// A snap's progress (0…1) at `t` (0…1 of its duration): a cubic leaving at `initialSlope` — the
    /// speed the cube already had, in progress per duration — and arriving at rest. Clamped to 3, past
    /// which the curve would overshoot.
    static func settle(_ t: Double, initialSlope: Double) -> Double {
        let m = min(3, max(0, initialSlope))
        return t * t * t * (m - 2) + t * t * (3 - 2 * m) + t * m
    }

    /// The face a release snaps forward: the one facing the viewer most squarely. It is then turned
    /// upright, whatever roll the drag left it at. (The nearest of the six upright orientations is
    /// not the same thing: from a side face a vertical quarter turn is equally near two of them.)
    static func snapped(_ orientation: simd_quatd) -> CubeFace {
        // allCases has six faces, so max is never nil.
        CubeFace.allCases.max { orientation.act($0.basis.normal).z < orientation.act($1.basis.normal).z }!
    }

    /// The face that comes forward when the cube is turned a quarter towards `direction` from
    /// `front` (window space, y up): left brings the right face forward, up the bottom face.
    static func neighbour(of front: CubeFace, towards direction: CGVector) -> CubeFace {
        let start = front.forwardOrientation
        let turn = trackballTurn(delta: direction, radius: 1)
        let turned = simd_quatd(angle: .pi / 2, axis: turn.axis) * start
        return snapped(turned)
    }
}
