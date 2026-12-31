import CoreGraphics
import Foundation
import simd

/// The Gatefold shape: a record's sleeve, the player on its left page and the queue on its right one, with the cover on its
/// outside. It is turned by hand like the Solid, and the right page folds on its hinge: over the player, or round behind it.
final class PlexampGatefold: PlexampTurnedMotion {
    static let room: CGFloat = 152
    /// How it starts and comes back to, in degrees: how far it is turned, and its right page folded.
    private static let open = (x: 13.0, y: 12.0, fold: -28.0), shut = (x: 10.0, y: -38.0, fold: -flat)
    /// As far as it folds: short of lying in the other page.
    private static let flat = 179.5

    var turning = PlexampTurning(x: open.x, y: open.y, steepest: 35)
    /// How far the right page is turned from lying beside the left: below 0 towards the eye, over it; above 0 behind it.
    private(set) var fold = open.fold
    private var foldGoal: Double?
    /// Which page and which side of it each mesh last made is, by its index in `meshes`.
    private var faces: [(isRight: Bool, isOutside: Bool)] = []
    /// The middles of the sides the page folds by in the window, its own free one and with the pages together the left one's, and
    /// how far from them the sides can reach.
    private var freeSides: [(top: SIMD2<Float>, bottom: SIMD2<Float>)] = [], sideReach: Float = 0

    /// The open sleeve's size for a player of `size`.
    static func body(_ size: CGSize) -> CGSize { CGSize(width: size.width, height: min(size.height, (size.width * 0.56).rounded())) }

    /// How large to draw it, so that it stays in the window however it is turned and folded: how far it reaches goes by the
    /// player's width, and a 960 point wide one just fits in the window of a 960x640 player.
    private static func scale(_ size: CGSize) -> Float {
        let share = size.width / 960
        return Float(min(1, (size.width + room * 2) / ((960 + room * 2) * share), (size.height + room * 2) / ((640 + room * 2) * share)))
    }

    private var isOpen: Bool { abs(foldGoal ?? fold) < 90 }
    var turnTitle: String? { isOpen ? "Close the Sleeve" : "Open the Sleeve" }

    var isTurnedOver: Bool { !isOpen }

    /// Shuts it to its cover, or opens it, facing the eye again either way.
    func turnOver() {
        go(to: isOpen ? Self.shut : Self.open)
    }

    private func go(to: (x: Double, y: Double, fold: Double)) {
        let y = turning.goal?.y ?? turning.y
        foldGoal = to.fold
        turning.go(toX: to.x, y: to.y + 360 * ((y - to.y) / 360).rounded())
    }

    /// What a press on it does: nothing yet, which let go there opens or shuts it; turn it; or fold its page, from a fold.
    private enum Hold { case pressed(isEdge: Bool), turning, folding(from: Double) }
    private var hold: Hold?
    /// Where the press, or the fold, began on the screen.
    private var heldAt = CGPoint.zero

    /// By a strip along the page's free edge, as a queue's rows reach across it, or by the board's side there.
    /// And the second press of a double click, on whatever the first has it opening over.
    func grabs(_ pointer: PlexampShapePointer) -> Bool { pointer.clicks > 1 && foldGoal != nil || isEdge(pointer, within: 0.06) }
    private func isEdge(_ pointer: PlexampShapePointer, within share: CGFloat) -> Bool {
        if let on = pointer.on { return isEdge(mesh: on.mesh, flat: on.flat, player: pointer.player, within: share) }
        return freeSides.contains { side in
            let p = SIMD2(Float(pointer.point.x), Float(pointer.point.y)) - side.top, along = side.bottom - side.top
            return simd_distance(p, along * simd_clamp(simd_dot(p, along) / max(simd_length_squared(along), 1), 0, 1)) < sideReach
        }
    }

    func press(_ pointer: PlexampShapePointer) -> Bool {
        // A double click does what one click does: its second press leaves the sleeve on its way.
        if pointer.clicks > 1, foldGoal != nil { return true }
        hold = .pressed(isEdge: isEdge(pointer, within: 0.25))
        heldAt = pointer.screen
        turning.hold(pointer)
        return true
    }

    func drag(_ pointer: PlexampShapePointer) {
        switch hold {
        case .pressed(let isEdge)? where hypot(pointer.screen.x - heldAt.x, pointer.screen.y - heldAt.y) > 4:
            heldAt = pointer.screen
            hold = isEdge ? .folding(from: fold) : .turning
            turning.hold(pointer)
        case .turning?: turning.drag(pointer)
        case .folding(let from)?: bend(from: from, by: pointer.screen.x - heldAt.x, player: pointer.player)
        default: break
        }
    }

    func release(_ pointer: PlexampShapePointer) {
        switch hold {
        case .pressed?: turnOver()
        case .turning?: turning.release(pointer)
        case .folding(let from)?:
            let to = Self.rest(from: from, to: fold)
            // Shut or opened by the drag it comes to lie as after a click, its spine or its pages to the eye.
            if let pose = [Self.shut, Self.open].first(where: { $0.fold == to }), abs(to - from) > 1 { go(to: pose) } else { foldGoal = to }
        default: break
        }
        hold = nil
    }

    /// Where a page let go of goes on to by itself: from where the drag found it, the next of over the player, open and behind it
    /// that way; back where it was after a drag of next to nothing, or one taken back.
    private static func rest(from: Double, to fold: Double) -> Double {
        let rests = [shut.fold, open.fold, flat]
        if fold < from - 15 { return rests.last { $0 < from - 1 } ?? shut.fold }
        if fold > from + 15 { return rests.first { $0 > from + 1 } ?? flat }
        return rests.min { abs($0 - from) < abs($1 - from) }!
    }

    /// Whether a point of a mesh is by the right page's free edge, to fold it by: within `share` of the page. With the pages
    /// together the left one's is there too, and the only one to get hold of while the right one is behind it.
    func isEdge(mesh: Int, flat: CGPoint, player size: CGSize, within share: CGFloat) -> Bool {
        guard faces.indices.contains(mesh), faces[mesh].isRight || abs(fold) > 90 else { return false }
        let half = Self.body(size).width / 2, face = faces[mesh]
        // Inside each page has its half of the player, outside the whole cover, seen from behind.
        let width = face.isOutside ? half * 2 : half, isAtEnd = face.isRight != face.isOutside
        return isAtEnd ? flat.x > (face.isOutside ? 0 : face.isRight ? half : 0) + width * (1 - share) : flat.x < width * share
    }

    /// How far a drag folds the page from flat to flat, in window points: a big sleeve's own width would take the pointer off a
    /// laptop's screen.
    private static func travel(_ size: CGSize) -> Double { min(140, Double(body(size).width) / 4) }

    /// Folds the page by a drag `dx` window points to the right from where it was at `start`. One folded over or behind opens
    /// by a drag either way, fast at first: behind the player it is out of sight.
    func bend(from start: Double, by dx: CGFloat, player size: CGSize) {
        foldGoal = nil
        if abs(start) > 90 {
            let edge = cos(start * .pi / 180) + Double(abs(dx)) * 2 / Self.travel(size)
            fold = (start < 0 ? -1 : 1) * acos(min(1, edge)) * 180 / .pi
            return
        }
        // From behind, its free edge goes the other way.
        let side: Double = cos(turning.y * .pi / 180) < 0 ? -1 : 1
        fold = max(-Self.flat, min(Self.flat, start + side * Double(dx) * 180 / Self.travel(size)))
    }

    func meshes(player size: CGSize, _ moment: PlexampShapeMoment) -> [PlexampShapeMesh] {
        turning.step(moment)
        if let goal = foldGoal {
            fold += (goal - fold) * (moment.isStill ? 1 : 1 - exp(-7 * min(0.05, max(0, moment.elapsed))))
            if abs(goal - fold) < 0.05 { (fold, foldGoal) = (goal, nil) }
        }
        let body = Self.body(size), half = Float(body.width / 2), h = Float(body.height)
        let thick = half * Float(PlexampSpine.share), bevel = thick * 0.11, radius = max(bevel * 2, bevel + 3)
        let eye = PlexampEye(centre: SIMD2(Float(size.width / 2 + Self.room), Float(size.height / 2 + Self.room)), distance: Float(body.width) * 3)
        // Shut, it is half as wide, and drawn a little larger.
        let turn = PlexampEye.turn(x: turning.x, y: turning.y) * Float(0.9 - 0.035 * cos(fold * .pi / 180)) * Self.scale(size)
        // It folds on the face that comes to lie inside, or the pages would go through each other.
        let hinge = PlexampEye.turn(x: 0, y: fold), pivot = SIMD3<Float>(0, 0, fold > 0 ? -thick : 0)
        let leftMiddle = SIMD3<Float>(-half / 2, 0, -thick / 2), rightMiddle = pivot + hinge * (SIMD3(half / 2, 0, -thick / 2) - pivot)
        // It turns about its own middle, wherever the page is.
        let middle = (leftMiddle + rightMiddle) / 2

        /// A page, a thick board: its side in the cover's colours, which wraps round it, then the faces of it the eye sees.
        /// `inside` and `outside`: by how much each face is lit, from the hinge to the free edge, as stops along it.
        func page(isRight: Bool, _ at: SIMD3<Float>, _ turned: simd_float3x3, inside: [(at: Float, light: Float)], outside: [(at: Float, light: Float)]) -> [PlexampShapeMesh] {
            let at = turn * (at - middle), way: Float = isRight ? 1 : -1
            var meshes = [PlexampSolid.rim(.cover, half, h, thick: thick, bevel: bevel, radius: radius, eye, turned, at: at) { edge, _ in SIMD2(half - edge.x * 2, edge.y + h / 2) }]
            for (side, stops) in [(Float(1), inside), (-1, outside)] {
                let normal = turned * SIMD3(0, 0, side)
                guard eye.sees(at + normal * thick / 2, facing: normal) else { continue }
                let lit = PlexampEye.light(simd_normalize(normal)) * 0.4, from = side > 0 && isRight ? half : 0, width = side > 0 ? half : half * 2
                let vertices = [Float(0), 1].flatMap { v in
                    stops.map { stop -> PlexampShapeMesh.Vertex in
                        let across = (stop.at - 0.5) * way
                        let p = at + turned * SIMD3(across * (half - 2 * bevel), (v - 0.5) * (h - 2 * bevel), side * thick / 2)
                        // The picture on the outside is seen from behind.
                        return .init(place: eye.place(p), flat: SIMD2(from + (0.5 + across * side) * width, v * h), light: stop.light + lit)
                    }
                }
                meshes.append(PlexampShapeMesh(side > 0 ? .whole : .cover, .panel(CGRect(x: CGFloat(from), y: 0, width: CGFloat(width), height: CGFloat(h)), radius: 3),
                                               vertices, PlexampShapeMesh.grid(columns: stops.count - 1, rows: 1)))
            }
            return meshes
        }
        let left = page(isRight: false, leftMiddle, turn, inside: [(0, -0.42), (0.09, 0), (1, 0)], outside: [(0, -0.2), (0.4, -0.25), (1, -0.4)])
        let right = page(isRight: true, rightMiddle, turn * hinge, inside: [(0, -0.46), (0.09, -0.04), (1, 0)], outside: [(0, -0.18), (0.6, 0), (1, 0.05)])
        func side(_ at: SIMD3<Float>, _ out: SIMD3<Float>) -> (top: SIMD2<Float>, bottom: SIMD2<Float>) {
            let ends = [-h / 2, h / 2].map { y -> SIMD2<Float> in
                let p = eye.place(turn * (at - middle + out + SIMD3(0, y, 0)))
                return SIMD2(p.x, p.y) / p.w
            }
            return (ends[0], ends[1])
        }
        freeSides = [side(rightMiddle, hinge * SIMD3(half / 2, 0, 0))] + (abs(fold) > 90 ? [side(leftMiddle, SIMD3(-half / 2, 0, 0))] : [])
        sideReach = thick * 0.7
        // Rounded, the pages leave a slit at the hinge: the cover goes on across it.
        let slit = fold > 0 ? bevel - thick : -bevel
        let binding = PlexampShapeMesh(.cover, .edge, [-h / 2 + radius, h / 2 - radius].flatMap { y in
            [(SIMD3(0, y, slit), Float(4)), (pivot + hinge * (SIMD3(0, y, slit) - pivot), half * 2 - 4)].map { p, flat in
                PlexampShapeMesh.Vertex(place: eye.place(turn * (p - middle)), flat: SIMD2(flat, y + h / 2), light: -0.45)
            }
        }, PlexampShapeMesh.grid(columns: 1, rows: 1))
        /// The track down its back, across both boards' sides: there once they lie together, and fading as they part.
        /// Under it the groove between their rounded edges is filled, in the colours beside it: it would run through the words.
        func spine() -> [PlexampShapeMesh] {
            let shown = (abs(Float(fold)) - 160) / 15
            guard shown > 0 else { return [] }
            let outer = fold > 0 ? -bevel : bevel - thick
            // The side towards the player's front first: seen from the hinge, it is on the left.
            let sides: [(Float) -> SIMD3<Float>] = [{ SIMD3(0, $0, outer) }, { pivot + hinge * (SIMD3(0, $0, outer) - pivot) }]
            let across = fold > 0 ? sides : sides.reversed(), reach = h / 2 - radius
            let corners = [-reach, reach].flatMap { y in across.map { turn * ($0(y) - middle) } }
            var normal = simd_cross(corners[1] - corners[0], corners[2] - corners[0])
            if simd_dot(normal, corners[0] + corners[3]) < 0 { normal = -normal }
            guard eye.sees(corners[0], facing: normal) else { return [] }
            let face: Float = fold > 0 ? -thick : 0, bend = fold > 0 ? bevel - thick : -bevel
            let boards: [((SIMD3<Float>) -> SIMD3<Float>, normal: SIMD3<Float>, flat: Float)] = [({ $0 }, SIMD3(1, 0, 0), 8), ({ pivot + hinge * ($0 - pivot) }, hinge * SIMD3(-1, 0, 0), half * 2 - 8)]
            let fills = boards.map { place, normal, flat in
                PlexampShapeMesh(.cover, .edge, [-reach, reach].flatMap { y in [bend, face].map { z in
                    PlexampShapeMesh.Vertex(place: eye.place(turn * (place(SIMD3(0, y, z)) - middle)), flat: SIMD2(flat, y + h / 2), light: PlexampEye.light(simd_normalize(turn * normal)))
                } }, PlexampShapeMesh.grid(columns: 1, rows: 1))
            }
            let vertices = zip(corners, [SIMD2<Float>(0, 0), SIMD2(1, 0), SIMD2(0, 1), SIMD2(1, 1)]).map {
                PlexampShapeMesh.Vertex(place: eye.place($0), flat: $1 * SIMD2(half * 2, h), light: min(1, shown))
            }
            return fills + [PlexampShapeMesh(.spine, .label, vertices, PlexampShapeMesh.grid(columns: 1, rows: 1))]
        }
        // The pages mirror each other in the plane halfway between them: the one on the eye's side of it is the nearer.
        let between = turn * (PlexampEye.turn(x: 0, y: fold / 2) * SIMD3(1, 0, 0))
        let isRightNearer = eye.sees(turn * (pivot - middle), facing: between)
        let pages = isRightNearer ? [(left, false), (right, true)] : [(right, true), (left, false)]
        faces = [(false, true)] + pages.flatMap { page in page.0.map { (page.1, $0.plane == .cover) } }
        return [binding] + pages.flatMap { $0.0 } + spine()
    }
}
