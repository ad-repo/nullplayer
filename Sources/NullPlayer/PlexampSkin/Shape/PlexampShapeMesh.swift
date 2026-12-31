import CoreGraphics
import simd

/// One plane of the player bent into a shape: triangles whose corners each know their place on the flat player and
/// in the window. The GPU draws it, and the pointer and VoiceOver find their way through it.
struct PlexampShapeMesh: Equatable {
    struct Vertex: Equatable {
        /// In window points, y down, homogeneous: shown at `x/w`, `y/w`, so a turned plane keeps its perspective.
        var place: SIMD4<Float>
        /// The point of the flat player there, in its window points.
        var flat: SIMD2<Float>
        /// How much a `sheet`, a `panel` or an `edge` is lit there, in x; y pads it to the shader's layout.
        private var light = SIMD2<Float>()

        init(place: SIMD4<Float>, flat: SIMD2<Float>, light: Float = 0) {
            self.place = place
            self.flat = flat
            self.light.x = light
        }

        init(_ x: Float, _ y: Float, flat: SIMD2<Float>) { self.init(place: SIMD4(x, y, 0, 1), flat: flat) }

        var shown: SIMD2<Float> { SIMD2(place.x, place.y) / place.w }
    }

    /// What is drawn on it.
    enum Paint: Equatable {
        /// The plane, which the pointer finds the player through.
        case plane
        /// The plane as mere ground under the others, spread wider than it is.
        case ground
        /// Not the plane but a soft edge round what is on it, in the backdrop's own colours: what keeps a skin's words and
        /// keys readable with no backdrop under them, dark round light ones and light round dark ones.
        case halo
        /// The shadow of what is on the plane, soft.
        case shadow
        /// What is on the plane as a dark solid: the sides of a cut-out, many of them one behind another.
        case side
        /// The soft shadow of a `panel` alone, reaching `haloReach` past it.
        case cast(CGRect, radius: Float)
        /// An area of the flat player, as a face of a solid or a piece: its corners rounded by `radius`, and lit.
        case panel(CGRect, radius: Float)
        /// The plane's colours along a solid's side, lit.
        case edge
        /// The plane laid on a solid, shown as far as it is lit: a sleeve's spine.
        case label
        /// One colour. `isGlow`: fading out to where `flat.y` is 1 or -1.
        case colour(SIMD3<Float>, isGlow: Bool)

        /// Whether a point on it is a point of the flat player.
        var isPlayer: Bool {
            switch self {
            case .plane, .panel: return true
            case .ground, .halo, .shadow, .side, .cast, .edge, .label, .colour: return false
            }
        }
        /// Whether it is drawn from the plane blurred, and reaches past it.
        var isSoft: Bool { self == .halo || self == .shadow }
    }

    let plane: PlexampPlane.Kind
    let paint: Paint
    /// How far a halo or a shadow goes past the player's edges, in window points.
    static let haloReach: CGFloat = 16
    let vertices: [Vertex]
    let indices: [UInt32]

    /// A player of `size`, as `area` of it.
    init(_ plane: PlexampPlane.Kind, _ paint: Paint = .plane, player size: CGSize, columns: Int = 1, rows: Int = 1, place: (CGPoint) -> SIMD4<Float>) {
        self.init(plane, paint, area: CGRect(origin: .zero, size: size), columns: columns, rows: rows, place: place)
    }

    /// An area of the player (a soft one, with `haloReach` round it) cut into `columns` by `rows` cells, each corner put
    /// where `place` says.
    init(_ plane: PlexampPlane.Kind, _ paint: Paint, area: CGRect, columns: Int = 1, rows: Int = 1, place: (CGPoint) -> SIMD4<Float>) {
        let area = paint.isSoft ? area.insetBy(dx: -Self.haloReach, dy: -Self.haloReach) : area
        let vertices = (0...rows).flatMap { row in
            (0...columns).map { column in
                let p = CGPoint(x: area.minX + area.width * CGFloat(column) / CGFloat(columns), y: area.minY + area.height * CGFloat(row) / CGFloat(rows))
                return Vertex(place: place(p), flat: SIMD2(Float(p.x), Float(p.y)))
            }
        }
        self.init(plane, paint, vertices, Self.grid(columns: columns, rows: rows))
    }

    init(_ plane: PlexampPlane.Kind, _ paint: Paint, _ vertices: [Vertex], _ indices: [UInt32]) {
        self.plane = plane
        self.paint = paint
        self.vertices = vertices
        self.indices = indices
    }

    /// The triangles of `columns` by `rows` cells whose corners are listed row by row.
    static func grid(columns: Int, rows: Int) -> [UInt32] {
        let across = UInt32(columns + 1)
        return (0..<UInt32(rows)).flatMap { row in
            (0..<UInt32(columns)).flatMap { column -> [UInt32] in
                let a = row * across + column
                return [a, a + 1, a + across, a + 1, a + across + 1, a + across]
            }
        }
    }

    fileprivate var triangles: Int { indices.count / 3 }
    fileprivate func corners(_ triangle: Int) -> (Vertex, Vertex, Vertex) {
        (vertices[Int(indices[triangle * 3])], vertices[Int(indices[triangle * 3 + 1])], vertices[Int(indices[triangle * 3 + 2])])
    }

    /// How much of each corner makes up `p`: all of them 0 or more inside the triangle, going on past it outside. Nil for
    /// a triangle seen edge on.
    fileprivate static func weights(_ p: SIMD2<Float>, _ a: SIMD2<Float>, _ b: SIMD2<Float>, _ c: SIMD2<Float>) -> SIMD3<Float>? {
        func cross(_ u: SIMD2<Float>, _ v: SIMD2<Float>) -> Float { u.x * v.y - u.y * v.x }
        let area = cross(b - a, c - a)
        guard abs(area) > 1e-4 else { return nil }
        let v = cross(p - a, c - a) / area, w = cross(b - a, p - a) / area
        return SIMD3(1 - v - w, v, w)
    }

    /// Lets a point on the line between two triangles be in one of them.
    fileprivate static let slack: Float = 1e-4
}

/// Finds points through a shape's meshes, both ways.
extension [PlexampShapeMesh] {
    /// The triangle of a mesh a press is on.
    struct Grip {
        let mesh: Int
        fileprivate let triangle: Int
    }

    /// The point of the flat player under a window point, on the mesh drawn last there, and the triangle it is on. With
    /// `held` (a drag), the point is on that triangle, wherever the pointer is, so a seek dragged past the edge or over
    /// another piece stays with its own part; nil without one, and on the cover or bare backdrop, which
    /// no control is on.
    func flat(at point: CGPoint, held: Grip? = nil) -> (point: CGPoint, grip: Grip)? {
        top(at: point, held: held).flatMap { [.cover, .backdrop].contains(self[$0.grip.mesh].plane) ? nil : $0 }
    }

    /// The same, on the cover too: a point of its picture there.
    func top(at point: CGPoint, held: Grip? = nil) -> (point: CGPoint, grip: Grip)? {
        let p = SIMD2(Float(point.x), Float(point.y))
        func find(_ grip: Grip, inside: Bool) -> CGPoint? {
            let (a, b, c) = self[grip.mesh].corners(grip.triangle)
            // A corner behind the eye has no place in the window.
            guard Swift.min(a.place.w, b.place.w, c.place.w) > 0,
                  let on = PlexampShapeMesh.weights(p, a.shown, b.shown, c.shown),
                  !inside || on.min() >= -PlexampShapeMesh.slack else { return nil }
            // Evenly spaced in the window isn't evenly spaced on a plane turned away: each corner counts by its nearness.
            let near = on / SIMD3(a.place.w, b.place.w, c.place.w), sum = near.sum()
            // Past a turned plane's horizon there is no point on it.
            guard sum > 0 else { return nil }
            let flat = (a.flat * near.x + b.flat * near.y + c.flat * near.z) / sum
            return CGPoint(x: CGFloat(flat.x), y: CGFloat(flat.y))
        }
        // A drag goes on along the part it began on, even where another part lies over the pointer now.
        if let held, held.mesh < count, held.triangle < self[held.mesh].triangles {
            return find(held, inside: false).map { ($0, held) }
        }
        for mesh in indices.reversed() where self[mesh].paint.isPlayer {
            for triangle in (0..<self[mesh].triangles).reversed() {
                let grip = Grip(mesh: mesh, triangle: triangle)
                if let found = find(grip, inside: true) { return (found, grip) }
            }
        }
        return nil
    }

    /// Where the window shows a point of the flat player: `flat(at:)` the other way.
    func shown(_ point: CGPoint) -> CGPoint? {
        let p = SIMD2(Float(point.x), Float(point.y))
        for mesh in reversed() where mesh.paint.isPlayer && mesh.plane != .cover {
            for triangle in 0..<mesh.triangles {
                let (a, b, c) = mesh.corners(triangle)
                guard let on = PlexampShapeMesh.weights(p, a.flat, b.flat, c.flat), on.min() >= -PlexampShapeMesh.slack else { continue }
                let place = a.place * on.x + b.place * on.y + c.place * on.z
                if place.w > 0 { return CGPoint(x: CGFloat(place.x / place.w), y: CGFloat(place.y / place.w)) }
            }
        }
        return nil
    }
}
