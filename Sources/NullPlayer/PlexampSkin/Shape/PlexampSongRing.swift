import CoreGraphics
import Foundation
import simd

/// The Song-shaped shape: the player inside an outline that is its track, the loudness wrapped round it clockwise from the
/// top. The played part is lit and has sunk; a press on the outline seeks.
final class PlexampSongRing: PlexampShapeMotion {
    static let room: CGFloat = 72
    /// How much of its size the player has inside the outline, whose corners are round: at 1 they would cut its own.
    static let inside: CGFloat = 0.8
    /// Between an ellipse (2) and a rectangle, so a player of any proportions fits.
    private static let roundness: Float = 2.8
    /// Points round the outline.
    static let count = 400

    /// The outline with no loudness, by the size it is for: points evenly spaced along it and which way is out there.
    private var ring: (size: CGSize, points: [SIMD2<Float>], out: [SIMD2<Float>])?
    /// How far each point stands out, 0 to 1: as it was when the track changed, as it will be, and how far it has got.
    private var from = [Float](repeating: 0, count: count), to = [Float](repeating: 0, count: count), mix: Float = 1
    private var loudness: [Double] = []
    /// The outline as last drawn, for a press to find.
    private var outline: [SIMD2<Float>] = []

    /// Where a press on the outline has got to.
    private(set) var scrub: Double?
    func press(_ pointer: PlexampShapePointer) -> Bool {
        scrub = pointer.canSeek ? share(at: pointer.point, isHeld: false) : nil
        return scrub != nil
    }
    func drag(_ pointer: PlexampShapePointer) { scrub = share(at: pointer.point, isHeld: true) }
    func release(_ pointer: PlexampShapePointer) { scrub = nil }
    func seeks(_ pointer: PlexampShapePointer) -> Bool { pointer.canSeek && share(at: pointer.point, isHeld: false) != nil }

    /// How far through the track the outline is at a window point; nil away from it, unless a press on it has got there.
    func share(at point: CGPoint, isHeld: Bool) -> Double? {
        guard let ring, outline.count == Self.count else { return nil }
        let p = SIMD2(Float(point.x), Float(point.y))
        let distances = outline.indices.map { i -> Float in
            let start = ring.points[i] - ring.out[i] * 8, along = outline[i] + ring.out[i] * 8 - start
            return simd_distance(p, start + along * simd_clamp(simd_dot(p - start, along) / simd_length_squared(along), 0, 1))
        }
        guard let nearest = distances.indices.min(by: { distances[$0] < distances[$1] }), isHeld || distances[nearest] < 8 else { return nil }
        return Double(nearest) / Double(Self.count)
    }

    func meshes(player size: CGSize, _ moment: PlexampShapeMoment) -> [PlexampShapeMesh] {
        take(moment)
        let ring = ring(for: size), n = Self.count
        let most = min(52, Float(min(size.width, size.height)) * 0.16)
        let eased = mix * mix * (3 - 2 * mix), head = Float(min(1, max(0, moment.progress))) * Float(n)
        outline = (0..<n).map { i in
            let ahead = Float(i) - head
            let sunk = ahead < 0 ? 0.3 + 0.7 * exp(ahead / 5) : 1
            return ring.points[i] + ring.out[i] * (from[i] + (to[i] - from[i]) * eased) * most * sunk
        }
        let room = Float(Self.room), half = SIMD2(Float(size.width), Float(size.height)) / 2, centre = half + room
        // The backdrop spread to where the outline can reach.
        let spread = half / (half + most)
        func ground(_ p: SIMD2<Float>) -> PlexampShapeMesh.Vertex { .init(p.x, p.y, flat: half + (p - centre) * spread) }
        let body = PlexampShapeMesh(.backdrop, .ground, [ground(centre)] + ring.points.map(ground) + outline.map(ground), Self.bodyIndices)
        let scale = Float(Self.inside)
        let player = [PlexampPlane.Kind.player, .queue].map { plane in
            PlexampShapeMesh(plane, player: size) { p in
                let q = centre + (SIMD2(Float(p.x), Float(p.y)) - half) * scale
                return SIMD4(q.x, q.y, 0, 1)
            }
        }
        // The played part ends between two points.
        let last = min(n - 1, Int(head)), next = outline[(last + 1) % n]
        let knob = outline[last] + (next - outline[last]) * (head - Float(last))
        let played = Array(outline[0...last]) + [knob], rest = [knob] + Array(outline[(last + 1)...]) + [outline[0]]
        return [body] + player + [Self.line(rest, width: 2.5, moment.accent * 0.62), Self.glow(played, moment.accent),
                                  Self.line(played, width: 4, moment.accent), Self.disc(knob, radius: 7)]
    }

    /// The track's loudness as the outline's heights. A new track's grows out of the last one's.
    private func take(_ moment: PlexampShapeMoment) {
        mix = moment.isStill ? 1 : min(1, mix + Float(moment.elapsed) * 1.2)
        guard moment.loudness != loudness else { return }
        loudness = moment.loudness
        let eased = mix * mix * (3 - 2 * mix)
        from = zip(from, to).map { $0 + ($1 - $0) * eased }
        to = Self.heights(loudness)
        mix = moment.isStill ? 1 : 0
    }

    /// Loudness, 0 to 1, as heights: spread over its own range, as a loud record is nearly level, and none at the two ends,
    /// which meet at the top.
    static func heights(_ loudness: [Double]) -> [Float] {
        let sorted = loudness.sorted()
        guard let high = sorted.last, high > 0 else { return [Float](repeating: 0, count: count) }
        let low = sorted[sorted.count / 20], range = max(high - low, 0.3)
        return (0..<count).map { i in
            let x = Double(i) / Double(count), v = loudness[min(loudness.count - 1, Int(x * Double(loudness.count)))]
            return Float((0.12 + 0.88 * max(0, 1 - (high - v) / range)) * min(1, x * 25, (1 - x) * 18))
        }
    }

    private func ring(for size: CGSize) -> (size: CGSize, points: [SIMD2<Float>], out: [SIMD2<Float>]) {
        if let ring, ring.size == size { return ring }
        let half = SIMD2(Float(size.width), Float(size.height)) / 2, centre = half + Float(Self.room), fine = 4096
        let dense = (0...fine).map { i -> SIMD2<Float> in
            // From the top, clockwise.
            let a = Float(i) / Float(fine) * 2 * .pi, x = sin(a), y = -cos(a)
            func bent(_ v: Float) -> Float { (v < 0 ? -1 : 1) * pow(abs(v), 2 / Self.roundness) }
            return centre + half * SIMD2(bent(x), bent(y))
        }
        var along = [Float(0)]
        for i in 1...fine { along.append(along[i - 1] + simd_distance(dense[i], dense[i - 1])) }
        var points: [SIMD2<Float>] = [], i = 1
        for k in 0..<Self.count {
            let goal = along[fine] * Float(k) / Float(Self.count)
            while along[i] < goal { i += 1 }
            points.append(dense[i - 1] + (dense[i] - dense[i - 1]) * (goal - along[i - 1]) / max(along[i] - along[i - 1], 1e-6))
        }
        let out = points.indices.map { k -> SIMD2<Float> in
            let d = points[(k + 1) % points.count] - points[(k + points.count - 1) % points.count]
            return simd_normalize(SIMD2(d.y, -d.x))
        }
        let made = (size: size, points: points, out: out)
        ring = made
        return made
    }

    // MARK: - Meshes

    /// The centre to the ring, and the ring to the outline: vertex 0, then `count` of each.
    private static let bodyIndices: [UInt32] = (0..<UInt32(count)).flatMap { i -> [UInt32] in
        let n = UInt32(count), a = 1 + i, b = 1 + (i + 1) % n
        return [0, a, b, a, a + n, b, b, a + n, b + n]
    }

    /// A line through `points`: a quad for each stretch, run on by half the width at both ends to close the corners.
    private static func line(_ points: [SIMD2<Float>], width: Float, _ colour: SIMD3<Float>) -> PlexampShapeMesh {
        var vertices: [PlexampShapeMesh.Vertex] = [], indices: [UInt32] = []
        for (a, b) in zip(points, points.dropFirst()) where simd_distance(a, b) > 1e-3 {
            let along = simd_normalize(b - a) * width / 2, side = SIMD2(-along.y, along.x), first = UInt32(vertices.count)
            for p in [a - along - side, a - along + side, b + along - side, b + along + side] { vertices.append(.init(p.x, p.y, flat: .zero)) }
            indices += [first, first + 1, first + 2, first + 1, first + 3, first + 2]
        }
        return PlexampShapeMesh(.whole, .colour(colour, isGlow: false), vertices, indices)
    }

    /// A soft band along `points`, evened out so that it doesn't fold over itself at every spike.
    private static func glow(_ points: [SIMD2<Float>], _ colour: SIMD3<Float>) -> PlexampShapeMesh {
        let even = points.indices.map { i -> SIMD2<Float> in
            let near = points[max(0, i - 4)...min(points.count - 1, i + 4)]
            return near.reduce(.zero, +) / Float(near.count)
        }
        var vertices: [PlexampShapeMesh.Vertex] = [], side = SIMD2<Float>(0, -1)
        for i in even.indices {
            let d = even[min(even.count - 1, i + 1)] - even[max(0, i - 1)]
            if simd_length(d) > 1e-3 { side = simd_normalize(SIMD2(d.y, -d.x)) }
            for (p, across) in [(even[i] - side * 14, Float(-1)), (even[i] + side * 14, 1)] { vertices.append(.init(p.x, p.y, flat: SIMD2(0, across))) }
        }
        let indices = (0..<UInt32(max(0, even.count - 1))).flatMap { i in [0, 1, 2, 1, 3, 2].map { $0 + i * 2 } }
        return PlexampShapeMesh(.whole, .colour(colour, isGlow: true), vertices, indices)
    }

    private static func disc(_ centre: SIMD2<Float>, radius: Float) -> PlexampShapeMesh {
        let n = 32, rim = (0..<n).map { i -> PlexampShapeMesh.Vertex in
            let a = Float(i) / Float(n) * 2 * .pi
            return .init(centre.x + cos(a) * radius, centre.y + sin(a) * radius, flat: .zero)
        }
        return PlexampShapeMesh(.whole, .colour(SIMD3(repeating: 1), isGlow: false), [.init(centre.x, centre.y, flat: .zero)] + rim,
                                (0..<UInt32(n)).flatMap { [0, 1 + $0, 1 + ($0 + 1) % UInt32(n)] })
    }
}
