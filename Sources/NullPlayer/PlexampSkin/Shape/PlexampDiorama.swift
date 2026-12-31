import CoreGraphics
import Foundation
import simd

/// The Diorama shape: a stage set in the hand. The backdrop is a thick board with the cover on its back, and the player
/// and its queue stand out in front of it, cut out thick.
final class PlexampDiorama: PlexampFlippedMotion {
    static let room: CGFloat = 100

    private static let rest = (x: 9.0, y: -24.0)

    init() { super.init(rest: Self.rest) }

    override func meshes(player size: CGSize, _ moment: PlexampShapeMoment) -> [PlexampShapeMesh] {
        turning.step(moment)
        let w = Float(size.width), h = Float(size.height), short = min(w, h)
        /// The board's face and the player's are `deep` behind and before the middle it turns about.
        let deep = short * 0.12, thick = short * 0.07, bevel = thick * 0.22, radius = max(14, bevel + 4), cut = short * 0.02
        let half = SIMD2(w, h) / 2, reach = Float(PlexampShapeMesh.haloReach)
        let eye = PlexampEye(centre: half + Float(Self.room), distance: max(w, h) * 2.4)
        var turn = PlexampEye.turn(x: turning.x, y: turning.y)
        // At rest the tilt would lift what stands out off the board's top, and to its side: it stands that much lower, and half as far across.
        let out = PlexampEye.turn(x: Self.rest.x, y: Self.rest.y) * SIMD3(0, 0, 2 * deep), shift = SIMD2(-out.x / 2, -out.y)
        /// How much larger or smaller a part at `depth` is, to be as large to the eye as it is flat.
        func scale(_ depth: Float) -> Float { 1 - depth / eye.distance }
        // As the Solid, smaller where a corner would leave the window in this pose; the soft edges reach furthest.
        let corners = [-deep - thick, -deep, deep].flatMap { z in
            [Float(-1), 1].flatMap { x in [Float(-1), 1].map { y in turn * SIMD3(((half + reach) * scale(z) + (z > 0 ? simd_abs(shift) : .zero)) * SIMD2(x, y), z) } }
        }
        turn *= eye.scale(corners, within: eye.centre)

        /// A little smaller than the board, or a turn would soon put its words past it.
        func layer(_ plane: PlexampPlane.Kind, _ paint: PlexampShapeMesh.Paint, _ area: CGRect, depth: Float) -> PlexampShapeMesh {
            PlexampShapeMesh(plane, paint, area: area) { p in eye.place(turn * SIMD3((SIMD2(Float(p.x), Float(p.y)) - half) * scale(depth) * 0.94 + shift, depth)) }
        }
        let whole = CGRect(origin: .zero, size: size), isInFront = eye.sees(turn * SIMD3(0, 0, deep), facing: turn * SIMD3(0, 0, 1))
        // The queue and the player at one depth, or a turn would hide a part of the one behind the other, and take its clicks.
        // What is solid on them is cut out thick: its dark sides, as copies of it under a point and a half apart, under its face. From behind only they show.
        let copies = Int((cut / 1.5).rounded(.up)), planes = [PlexampPlane.Kind.queue, .player]
        let sides = (0..<copies).flatMap { i in planes.map { layer($0, .side, whole, depth: deep - cut * (1 - Float(i) / Float(copies))) } }
        // Their shadow is close behind: further back, a turn slides it out as a second copy of the words.
        let objects = isInFront ? planes.map { layer($0, .shadow, whole, depth: deep - cut * 1.6) } + sides + planes.map { layer($0, .plane, whole, depth: deep) } : sides.reversed()

        let grown = scale(-deep), bw = w * grown, bh = h * grown, middle = turn * SIMD3(0, 0, -deep - thick / 2)
        var board = [PlexampSolid.rim(.backdrop, bw, bh, thick: thick, bevel: bevel, radius: radius, eye, turn, at: middle) { edge, _ in edge / grown + half }]
        for side: Float in [1, -1] {
            let normal = turn * SIMD3(0, 0, side)
            guard eye.sees(middle + normal * thick / 2, facing: normal) else { continue }
            let light = PlexampEye.light(simd_normalize(normal)) * 0.5
            let vertices = [SIMD2<Float>(0, 0), SIMD2(1, 0), SIMD2(0, 1), SIMD2(1, 1)].map { at -> PlexampShapeMesh.Vertex in
                let p = SIMD3((at.x - 0.5) * (bw - 2 * bevel) * side, (at.y - 0.5) * (bh - 2 * bevel), side * thick / 2)
                return .init(place: eye.place(middle + turn * p), flat: at * half * 2, light: light)
            }
            board.append(PlexampShapeMesh(side > 0 ? .backdrop : .cover, .panel(whole, radius: radius - bevel), vertices, PlexampShapeMesh.grid(columns: 1, rows: 1)))
        }
        return isInFront ? board + objects : objects + board
    }
}
