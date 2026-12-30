import CoreGraphics
import Foundation
import simd

/// The Gatefold shape: a record's sleeve, the player on its left page and the queue on its right one, with the cover on its
/// outside. It is turned by hand like the Solid, and the right page folds on its hinge: over the player, or round behind it.
final class PlexampGatefold: PlexampTurnedMotion {
    static let room: CGFloat = 152
    /// How it starts and comes back to, in degrees: how far it is turned, and its right page folded.
    private static let open = (x: 6.0, y: 12.0, fold: -28.0), shut = (x: 6.0, y: -16.0, fold: -flat)
    /// As far as it folds: short of lying in the other page.
    private static let flat = 179.5

    var turning = PlexampTurning(x: open.x, y: open.y, steepest: 35)
    /// How far the right page is turned from lying beside the left: below 0 towards the eye, over it; above 0 behind it.
    private(set) var fold = open.fold
    private var foldGoal: Double?
    /// Which page each mesh last made is of.
    private var isRight: [Bool] = []

    /// The open sleeve's size for a player of `size`.
    static func body(_ size: CGSize) -> CGSize { CGSize(width: size.width, height: min(size.height, (size.width * 0.56).rounded())) }

    private var isOpen: Bool { abs(foldGoal ?? fold) < 90 }
    var turnTitle: String? { isOpen ? "Close the Sleeve" : "Open the Sleeve" }

    /// Shuts it to its cover, or opens it, facing the eye again either way.
    func turnOver() {
        let to = isOpen ? Self.shut : Self.open, y = turning.goal?.y ?? turning.y
        foldGoal = to.fold
        turning.go(toX: to.x, y: to.y + 360 * ((y - to.y) / 360).rounded())
    }

    /// Whether a point of a mesh is by the right page's free edge, to fold it by: within `share` of the page.
    func isEdge(mesh: Int, flat: CGPoint, player size: CGSize, within share: CGFloat) -> Bool {
        guard isRight.indices.contains(mesh), isRight[mesh] else { return false }
        let half = Self.body(size).width / 2
        // On its inside the queue's half, on its outside the cover's picture from the edge on.
        return isShowingCover ? flat.x < half * 2 * share : flat.x > half * (2 - share)
    }
    private var isShowingCover = false

    /// Folds the page by a drag `dx` window points to the right from where it was at `start`.
    func bend(from start: Double, by dx: CGFloat, player size: CGSize) {
        foldGoal = nil
        // From behind, its free edge goes the other way.
        let side: Double = cos(turning.y * .pi / 180) < 0 ? -1 : 1
        fold = max(-Self.flat, min(Self.flat, start + side * Double(dx) * 360 / Double(Self.body(size).width)))
    }

    func meshes(player size: CGSize, _ moment: PlexampShapeMoment) -> [PlexampShapeMesh] {
        turning.step(moment)
        if let goal = foldGoal {
            fold += (goal - fold) * (moment.isStill ? 1 : 1 - exp(-7 * min(0.05, max(0, moment.elapsed))))
            if abs(goal - fold) < 0.05 { (fold, foldGoal) = (goal, nil) }
        }
        let body = Self.body(size), half = Float(body.width / 2), h = Float(body.height)
        let eye = PlexampEye(centre: SIMD2(Float(size.width / 2 + Self.room), Float(size.height / 2 + Self.room)), distance: Float(body.width) * 3)
        // Shut, it is half as wide, and drawn a little larger.
        let turn = PlexampEye.turn(x: turning.x, y: turning.y) * Float(0.915 - 0.035 * cos(fold * .pi / 180))
        let hinge = PlexampEye.turn(x: 0, y: fold)
        // It turns about its own middle, wherever the page is.
        let leftMiddle = SIMD3<Float>(-half / 2, 0, 0), rightMiddle = hinge * SIMD3<Float>(half / 2, 0, 0), middle = (leftMiddle + rightMiddle) / 2

        /// The side of a page the eye sees: across its flat picture from `from`, darker by the fold where `shade` says.
        func side(_ plane: PlexampPlane.Kind, _ from: Float, _ width: Float, _ normal: SIMD3<Float>, _ stops: [(at: Float, light: Float)], place: (Float) -> SIMD3<Float>) -> PlexampShapeMesh {
            let lit = PlexampEye.light(simd_normalize(normal)) * 0.4
            let vertices = [Float(0), 1].flatMap { v in
                stops.map { stop -> PlexampShapeMesh.Vertex in
                    let p = place(stop.at) - middle + SIMD3(0, (v - 0.5) * h, 0)
                    return .init(place: eye.place(turn * p), flat: SIMD2(from + stop.at * width, v * h), light: stop.light + lit)
                }
            }
            return PlexampShapeMesh(plane, .panel(CGRect(x: CGFloat(from), y: 0, width: CGFloat(width), height: CGFloat(h)), radius: 3), vertices, PlexampShapeMesh.grid(columns: stops.count - 1, rows: 1))
        }
        let leftNormal = turn * SIMD3(0, 0, 1), rightNormal = turn * (hinge * SIMD3(0, 0, 1))
        let leftAt = turn * (leftMiddle - middle), rightAt = turn * (rightMiddle - middle)
        let left = eye.sees(leftAt, facing: leftNormal)
            ? side(.whole, 0, half, leftNormal, [(0, 0), (0.82, 0), (1, -0.5)]) { SIMD3(($0 - 1) * half, 0, 0) }
            : side(.cover, 0, half * 2, -leftNormal, [(0, -0.4), (0.6, -0.25), (1, -0.2)]) { SIMD3(-$0 * half, 0, 0) }
        isShowingCover = !eye.sees(rightAt, facing: rightNormal)
        let right = isShowingCover
            ? side(.cover, 0, half * 2, -rightNormal, [(0, 0.05), (0.4, 0), (1, -0.18)]) { hinge * SIMD3((1 - $0) * half, 0, 0) }
            : side(.whole, half, half, rightNormal, [(0, -0.55), (0.2, -0.04), (1, 0)]) { hinge * SIMD3($0 * half, 0, 0) }
        // The right page is the nearer where it is on the eye's side of the left one.
        let isRightNearer = simd_dot(leftNormal, SIMD3(0, 0, eye.distance) - leftAt) * simd_dot(leftNormal, rightAt - leftAt) > 0
        isRight = isRightNearer ? [false, true] : [true, false]
        return isRightNearer ? [left, right] : [right, left]
    }
}
