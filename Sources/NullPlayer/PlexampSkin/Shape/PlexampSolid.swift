import CoreGraphics
import Foundation
import simd

/// The Solid shape: a thick slab with the player on its front and the queue on its back. It is still until it is turned
/// by hand or flipped over, and stays as it is left.
final class PlexampSolid: PlexampTurnedMotion {
    static let room: CGFloat = 72
    /// The pose it starts in and flips back to, in degrees: turned enough for its side to show.
    private static let rest = (x: 7.0, y: -26.0)

    var turning = PlexampTurning(x: rest.x, y: rest.y, steepest: 40)

    /// The slab's size for a player of `size`: `aspect` times as wide as tall, or narrower with its window.
    static func body(_ size: CGSize, aspect: Double) -> CGSize { CGSize(width: min(size.width, (size.height * aspect).rounded()), height: size.height) }

    var turnTitle: String? { "Turn Over" }
    var isTurnedOver: Bool { cos((turning.goal?.y ?? turning.y) * .pi / 180) < 0 }

    func turnOver() {
        turning.go(toX: Self.rest.x, y: (((turning.goal?.y ?? turning.y) - Self.rest.y) / 180).rounded() * 180 + 180 + Self.rest.y)
    }

    /// Where the press began: a drag turns it only once the pointer is 4 points from there, so a double click's flip runs on.
    private var pressedAt: CGPoint?

    /// A drag turns it, and a double click flips it.
    func press(_ pointer: PlexampShapePointer) -> Bool {
        turning.hold(pointer)
        pressedAt = pointer.screen
        if pointer.clicks == 2 { turnOver() }
        return true
    }
    func drag(_ pointer: PlexampShapePointer) {
        if let from = pressedAt {
            guard hypot(pointer.screen.x - from.x, pointer.screen.y - from.y) > 4 else { return }
            pressedAt = nil
            turning.hold(pointer)
            return
        }
        turning.drag(pointer)
    }
    func release(_ pointer: PlexampShapePointer) {
        pressedAt = nil
        if turning.goal == nil { turning.release(pointer) }
    }

    func meshes(player size: CGSize, _ moment: PlexampShapeMoment) -> [PlexampShapeMesh] {
        turning.step(moment)
        let body = Self.body(size, aspect: moment.aspect), w = Float(body.width), h = Float(body.height)
        let thick = min(w, h) * 0.12, bevel = thick * 0.22, radius = min(w, h) * 0.09
        let eye = PlexampEye(centre: SIMD2(Float(size.width / 2 + Self.room), Float(size.height / 2 + Self.room)), distance: max(w, h) * 3)
        var turn = PlexampEye.turn(x: turning.x, y: turning.y)
        // Its room doesn't grow with the player: where a corner would leave the window in this pose, the slab is drawn smaller.
        let corners = [Float(-1), 1].flatMap { x in [Float(-1), 1].flatMap { y in [Float(-1), 1].map { turn * (SIMD3(x * w, y * h, $0 * thick) / 2) } } }
        turn *= eye.scale(corners, within: eye.centre)
        var meshes = [Self.rim(.whole, w, h, thick: thick, bevel: bevel, radius: radius, eye, turn) { edge, side in
            (edge * SIMD2(side, 1)) + SIMD2(side < 0 ? w * 1.5 : w / 2, h / 2)
        }]
        for isBack in [false, true] {
            let side: Float = isBack ? -1 : 1, normal = turn * SIMD3(0, 0, side)
            guard eye.sees(normal * thick / 2, facing: normal) else { continue }
            let light = PlexampEye.light(simd_normalize(normal)) * 0.5, from: Float = isBack ? w : 0
            let vertices = [SIMD2<Float>(0, 0), SIMD2(1, 0), SIMD2(0, 1), SIMD2(1, 1)].map { at -> PlexampShapeMesh.Vertex in
                let p = SIMD3((at.x - 0.5) * (w - 2 * bevel) * side, (at.y - 0.5) * (h - 2 * bevel), side * thick / 2)
                return .init(place: eye.place(turn * p), flat: SIMD2(from + at.x * w, at.y * h), light: light)
            }
            meshes.append(PlexampShapeMesh(.whole, .panel(CGRect(x: CGFloat(from), y: 0, width: body.width, height: body.height), radius: radius - bevel), vertices, PlexampShapeMesh.grid(columns: 1, rows: 1)))
        }
        return meshes
    }

    /// A slab's side, a rounded one, in the colours at the edges of the pictures it joins: only what the eye sees of it.
    /// The slab's middle is at `middle`, and `flat` says where on `plane` a point `edge` from it is, on its front (1) or back (-1).
    static func rim(_ plane: PlexampPlane.Kind, _ w: Float, _ h: Float, thick: Float, bevel: Float, radius: Float, _ eye: PlexampEye, _ turn: simd_float3x3,
                    at middle: SIMD3<Float> = .zero, flat: (_ edge: SIMD2<Float>, _ side: Float) -> SIMD2<Float>) -> PlexampShapeMesh {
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
                            return (middle + turn * p, turn * simd_normalize(SIMD3(end.out * ring.out, side * (1 - ring.out * ring.out).squareRoot())),
                                    flat(end.at - end.out * 4, side))
                        }
                    }
                    // By its diagonals: at a corner the inner side can be a mere point.
                    var normal = simd_cross(corners[3].p - corners[0].p, corners[2].p - corners[1].p)
                    if simd_dot(normal, corners[0].normal + corners[3].normal) < 0 { normal = -normal }
                    guard eye.sees(corners[0].p, facing: normal) else { continue }
                    let first = UInt32(vertices.count)
                    vertices += corners.map { .init(place: eye.place($0.p), flat: $0.flat, light: PlexampEye.light($0.normal)) }
                    indices += [0, 1, 2, 1, 3, 2].map { first + $0 }
                }
            }
        }
        return PlexampShapeMesh(plane, .edge, vertices, indices)
    }
}
