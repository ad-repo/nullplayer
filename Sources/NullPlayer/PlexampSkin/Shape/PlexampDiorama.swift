import CoreGraphics
import Foundation
import simd

/// The Diorama shape: the backdrop, the queue and the player each at its own depth, like a stage set, seen from where the
/// pointer is.
final class PlexampDiorama: PlexampShapeMotion {
    static let room: CGFloat = 100
    /// Where it is looked at from with the pointer elsewhere, as shares of the most it turns either way.
    private static let rest = SIMD2(0.45, -0.3)
    /// The most it turns, in degrees: about the upright axis, and the level one.
    private static let most = SIMD2(15.0, 10.0)

    private var goal = rest, at = rest

    /// Looked at from a point of the player, -1 to 1 across and down from its middle; from its resting place without one.
    func look(from point: SIMD2<Double>?) { goal = point.map { simd_clamp($0, SIMD2(-1, -1), SIMD2(1, 1)) } ?? Self.rest }

    func look(_ pointer: PlexampShapePointer?) -> Bool {
        look(from: pointer.map {
            SIMD2(($0.point.x - Self.room) / $0.player.width, ($0.point.y - Self.room) / $0.player.height) * 2 - 1
        })
        return true
    }

    func meshes(player size: CGSize, _ moment: PlexampShapeMoment) -> [PlexampShapeMesh] {
        if moment.isStill { goal = Self.rest }
        at += (goal - at) * (moment.isStill ? 1 : 1 - exp(-5 * min(0.05, max(0, moment.elapsed))))
        if simd_distance(at, goal) < 0.002 { at = goal }

        // Past a player of `PlexampEye.fullSize` the depth and the turn shrink with it, so the projected edges stay in the room.
        let fit = PlexampEye.fit(size)
        let deep = Float(min(size.width, size.height)) * 0.17 * Float(fit)
        let eye = PlexampEye(centre: SIMD2(Float(size.width / 2 + Self.room), Float(size.height / 2 + Self.room)), distance: Float(max(size.width, size.height)) * 2.2)
        let turn = PlexampEye.turn(x: -at.y * Self.most.y * Double(fit), y: at.x * Self.most.x * Double(fit))
        let middle = SIMD2(Float(size.width / 2), Float(size.height / 2))
        /// A part of the player at `depth`, as large to the eye as it is flat.
        func layer(_ plane: PlexampPlane.Kind, _ paint: PlexampShapeMesh.Paint, _ area: CGRect, depth: Float, down: Float = 0) -> PlexampShapeMesh {
            let scale = 1 - depth / eye.distance
            return PlexampShapeMesh(plane, paint, area: area) { p in
                eye.place(turn * SIMD3((SIMD2(Float(p.x), Float(p.y)) - middle) * scale + SIMD2(0, down), depth))
            }
        }
        let whole = CGRect(origin: .zero, size: size)
        // Beside each other the player and the queue have a depth each; one over the other they are one page.
        var player = whole
        if let column = moment.column { player = CGRect(x: column.minX > 0 ? 0 : column.maxX, y: 0, width: size.width - column.width, height: size.height) }
        let queue = moment.column ?? whole, ahead = moment.column == nil ? deep * 0.7 : deep * 0.2
        // Each part's shadow is close behind it: further back, a turn slides it out as a second copy of the words. The box's
        // own is drawn here too, as the pointer turns the box all the time and the window's shadow comes a moment late.
        let gap = deep * 0.15
        return [layer(.backdrop, .shadow, whole, depth: -deep, down: 5), layer(.backdrop, .panel(whole, radius: 14), whole, depth: -deep),
                layer(.queue, .shadow, queue, depth: ahead - gap, down: 5), layer(.player, .shadow, player, depth: deep * 0.7 - gap, down: 5),
                layer(.queue, .plane, queue, depth: ahead), layer(.player, .plane, player, depth: deep * 0.7)]
    }
}
