import CoreGraphics
import Foundation
import simd

/// The Solid shape: a thick slab with the player on its front and the queue on its back. It is still until it is turned
/// by hand or flipped over, and stays as it is left.
final class PlexampSolid: PlexampShapeMotion {
    static let room: CGFloat = 72
    /// The pose it starts in and flips back to, in degrees: turned enough for its side to show.
    private static let rest = (x: 7.0, y: -26.0)
    private static let steepest = 40.0

    private var x = rest.x, y = rest.y
    /// Degrees a second, once let go.
    private var speed = 0.0
    /// The angle a flip is on its way to.
    private var goal: Double?
    private var isHeld = false

    /// The slab's size for a player of `size`: `aspect` times as wide as tall, or narrower with its window.
    static func body(_ size: CGSize, aspect: Double) -> CGSize { CGSize(width: min(size.width, (size.height * aspect).rounded()), height: size.height) }

    /// Turns it by a drag of `by` window points, that took `seconds`.
    func turn(_ by: CGVector, in seconds: Double) {
        isHeld = true
        goal = nil
        let turned = Double(by.dx) * 0.45
        y += turned
        x = max(-Self.steepest, min(Self.steepest, x - Double(by.dy) * 0.3))
        speed = speed * 0.5 + turned / max(seconds, 0.004) * 0.5
    }

    /// Lets it go, to run on if it was still moving.
    func letGo(after seconds: Double) {
        isHeld = false
        if seconds > 0.1 { speed = 0 }
        speed = max(-900, min(900, speed))
    }

    var turnTitle: String? { "Turn Over" }

    func turnOver() {
        isHeld = false
        speed = 0
        goal = (((goal ?? y) - Self.rest.y) / 180).rounded() * 180 + 180 + Self.rest.y
    }

    private func step(_ moment: PlexampShapeMoment) {
        let time = min(0.05, max(0, moment.elapsed))
        if let goal {
            let share = moment.isStill ? 1 : 1 - exp(-7 * time)
            y += (goal - y) * share
            x += (Self.rest.x - x) * share
            if abs(goal - y) < 0.05 {
                // Whole turns are dropped, or a pose come back to would differ in its last digits.
                (x, y) = (Self.rest.x, goal - 360 * ((goal + 180) / 360).rounded(.down))
                self.goal = nil
            }
        } else if !isHeld, speed != 0 {
            y += speed * time
            speed *= exp(-4 * time)
            if moment.isStill || abs(speed) < 2 { speed = 0 }
        }
    }

    func meshes(player size: CGSize, _ moment: PlexampShapeMoment) -> [PlexampShapeMesh] {
        step(moment)
        let body = Self.body(size, aspect: moment.aspect), w = Float(body.width), h = Float(body.height)
        let thick = min(w, h) * 0.12, bevel = thick * 0.22, radius = min(w, h) * 0.09
        let eye = PlexampEye(centre: SIMD2(Float(size.width / 2 + Self.room), Float(size.height / 2 + Self.room)), distance: max(w, h) * 3)
        let turn = PlexampEye.turn(x: x, y: y)
        var meshes = [rim(w, h, thick: thick, bevel: bevel, radius: radius, eye, turn)]
        for isBack in [false, true] {
            let side: Float = isBack ? -1 : 1, normal = turn * SIMD3(0, 0, side)
            guard eye.sees(normal * thick / 2, facing: normal) else { continue }
            let light = PlexampEye.light(normal) * 0.5, from: Float = isBack ? w : 0
            let vertices = [SIMD2<Float>(0, 0), SIMD2(1, 0), SIMD2(0, 1), SIMD2(1, 1)].map { at -> PlexampShapeMesh.Vertex in
                let p = SIMD3((at.x - 0.5) * (w - 2 * bevel) * side, (at.y - 0.5) * (h - 2 * bevel), side * thick / 2)
                return .init(place: eye.place(turn * p), flat: SIMD2(from + at.x * w, at.y * h), light: light)
            }
            meshes.append(PlexampShapeMesh(.whole, .panel(CGRect(x: CGFloat(from), y: 0, width: body.width, height: body.height), radius: radius - bevel), vertices, PlexampShapeMesh.grid(columns: 1, rows: 1)))
        }
        return meshes
    }

    /// The slab's side, a rounded one, in the colours at the edges of the pictures it joins: only what the eye sees of it.
    private func rim(_ w: Float, _ h: Float, thick: Float, bevel: Float, radius: Float, _ eye: PlexampEye, _ turn: simd_float3x3) -> PlexampShapeMesh {
        let perCorner = 10
        // Round the outline clockwise: the way out at each point, and the point.
        let outline = (0..<4).flatMap { corner in
            (0...perCorner).map { i -> (out: SIMD2<Float>, at: SIMD2<Float>) in
                let a = (Float(corner) + Float(i) / Float(perCorner)) * .pi / 2, out = SIMD2(sin(a), -cos(a))
                let middle = SIMD2((corner == 0 || corner == 1 ? 1 : -1) * (w / 2 - radius), (corner == 1 || corner == 2 ? 1 : -1) * (h / 2 - radius))
                return (out, middle + out * radius)
            }
        }
        var vertices: [PlexampShapeMesh.Vertex] = [], indices: [UInt32] = []
        for side: Float in [1, -1] {
            // From just under the face, over its rounded edge, to the middle of the side.
            let rings: [(out: Float, inset: Float, z: Float)] = [(0, bevel + 3, thick / 2 - 0.5), (0.7, bevel * 0.3, thick / 2 - bevel * 0.3), (1, 0, thick / 2 - bevel), (1, 0, 0)]
            for (inner, outer) in zip(rings, rings.dropFirst()) {
                for i in outline.indices {
                    let ends = [outline[i], outline[(i + 1) % outline.count]]
                    let corners = [inner, outer].flatMap { ring in
                        ends.map { end -> (p: SIMD3<Float>, normal: SIMD3<Float>, flat: SIMD2<Float>) in
                            let p = SIMD3(end.at - end.out * ring.inset, side * ring.z)
                            // Just inside the picture's edge.
                            let edge = (end.at - end.out * 4) * SIMD2(side, 1) + SIMD2(w, h) / 2
                            return (turn * p, turn * simd_normalize(SIMD3(end.out * ring.out, side * (1 - ring.out * ring.out).squareRoot())),
                                    edge + SIMD2(side < 0 ? w : 0, 0))
                        }
                    }
                    var normal = simd_cross(corners[1].p - corners[0].p, corners[2].p - corners[0].p)
                    if simd_dot(normal, corners[0].normal + corners[3].normal) < 0 { normal = -normal }
                    guard eye.sees(corners[0].p, facing: normal) else { continue }
                    let first = UInt32(vertices.count)
                    vertices += corners.map { .init(place: eye.place($0.p), flat: $0.flat, light: PlexampEye.light($0.normal)) }
                    indices += [0, 1, 2, 1, 3, 2].map { first + $0 }
                }
            }
        }
        return PlexampShapeMesh(.whole, .edge, vertices, indices)
    }
}
