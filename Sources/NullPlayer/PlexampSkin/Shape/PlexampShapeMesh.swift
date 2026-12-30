import CoreGraphics
import simd

/// One plane of the player bent into a shape: triangles whose corners each know their place on the flat player and
/// in the window. The GPU draws it, and the pointer and VoiceOver find their way through it.
struct PlexampShapeMesh {
    struct Vertex {
        /// In window points, y down, homogeneous: shown at `x/w`, `y/w`, so a turned plane keeps its perspective.
        var place: SIMD4<Float>
        /// The point of the flat player there, in its window points.
        var flat: SIMD2<Float>
        private var padding = SIMD2<Float>()

        init(place: SIMD4<Float>, flat: SIMD2<Float>) {
            self.place = place
            self.flat = flat
        }

        var shown: SIMD2<Float> { SIMD2(place.x, place.y) / place.w }
    }

    let plane: PlexampPlane.Kind
    /// Not the plane but a soft edge round what is on it, in the backdrop's own colours: what keeps a skin's words and
    /// keys readable with no backdrop under them, dark round light ones and light round dark ones.
    let isHalo: Bool
    /// How far a halo goes past the player's edges, in window points.
    static let haloReach: CGFloat = 16
    let vertices: [Vertex]
    let indices: [UInt32]

    /// A player of `size` (a halo, with `haloReach` round it) cut into `columns` by `rows` cells, each corner put where
    /// `place` says.
    init(_ plane: PlexampPlane.Kind, isHalo: Bool = false, player size: CGSize, columns: Int = 1, rows: Int = 1, place: (CGPoint) -> SIMD4<Float>) {
        self.plane = plane
        self.isHalo = isHalo
        let area = CGRect(origin: .zero, size: size).insetBy(dx: isHalo ? -Self.haloReach : 0, dy: isHalo ? -Self.haloReach : 0)
        vertices = (0...rows).flatMap { row in
            (0...columns).map { column in
                let p = CGPoint(x: area.minX + area.width * CGFloat(column) / CGFloat(columns), y: area.minY + area.height * CGFloat(row) / CGFloat(rows))
                return Vertex(place: place(p), flat: SIMD2(Float(p.x), Float(p.y)))
            }
        }
        let across = UInt32(columns + 1)
        indices = (0..<UInt32(rows)).flatMap { row in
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
        fileprivate let mesh: Int
        fileprivate let triangle: Int
    }

    /// The point of the flat player under a window point, on the mesh drawn last there, and the triangle it is on. Off
    /// the shape, the one `held` goes on to, so a seek dragged past the edge stays at its end; nil without one.
    func flat(at point: CGPoint, held: Grip? = nil) -> (point: CGPoint, grip: Grip)? {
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
        for mesh in indices.reversed() {
            for triangle in (0..<self[mesh].triangles).reversed() {
                let grip = Grip(mesh: mesh, triangle: triangle)
                if let found = find(grip, inside: true) { return (found, grip) }
            }
        }
        guard let held, held.mesh < count, held.triangle < self[held.mesh].triangles else { return nil }
        return find(held, inside: false).map { ($0, held) }
    }

    /// Where the window shows a point of the flat player: `flat(at:)` the other way.
    func shown(_ point: CGPoint) -> CGPoint? {
        let p = SIMD2(Float(point.x), Float(point.y))
        for mesh in reversed() {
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
