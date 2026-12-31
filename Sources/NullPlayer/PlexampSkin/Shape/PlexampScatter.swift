import CoreGraphics
import Foundation
import simd

/// The Scatter shape: the player cut into its pieces, each left wherever it is dragged, and put back together.
final class PlexampScatter: PlexampShapeMotion {
    static let room: CGFloat = 40
    /// How far past the player's edges a piece goes: the window grows to hold it.
    // ponytail: one window for all the pieces, so its picture is as large as they are far apart; a window each if that costs too much.
    static let farthest: CGFloat = 480
    /// How far below a piece its shadow lies.
    private static let drop: CGFloat = 5
    /// Seconds to come apart or together.
    private static let time = 0.45

    /// Where a piece was left. `home` is its middle on the player, as shares of it: what tells the pieces apart from one
    /// launch, size or layout to the next.
    struct Place: Codable, Equatable {
        var home: SIMD2<Double>
        /// How far it is moved, in window points, and turned, in degrees.
        var by: SIMD2<Double>
        var turn: Double
        /// Closed by its ✕; nil in what was kept before there was one.
        var isClosed: Bool?
    }
    struct Piece: Equatable {
        /// The part of the player it is, in window points.
        let area: CGRect
        var place: Place
    }

    private(set) var pieces: [Piece] = []
    /// Where pieces were left that the skin doesn't show now (a track with no rating), for when it does again.
    private var away: [Place] = []
    /// The pieces' numbers, the one on top last.
    private var order: [Int] = []
    /// Those that aren't closed.
    private var open: [Int] { order.filter { pieces[$0].place.isClosed != true } }
    private var isApart = true
    /// The page is scrolled into a queue below, which the pieces weren't cut for: the player is whole until it is back.
    var isScrolled = false
    private var share = 1.0
    /// The pieces are the skin's objects alone, as Unboxed shows them, not cut out of its background.
    var isUnboxed = false
    private var showsObjects: Bool { isUnboxed && cutFor.map { PlexampSkinShape.unboxed.suits($0.skin) } == true }
    /// How many meshes a piece is made of.
    private var perPiece: Int { showsObjects ? 4 : 2 }
    /// The skin and the player's size the pieces were cut for.
    private(set) var cutFor: (skin: String, size: CGSize)?
    /// The room round the player in the window, as the window has it now.
    private(set) var margins = PlexampShapeMargins(room)
    var ownRoom: PlexampShapeMargins? { margins }
    /// The piece held, and where the pointer and the piece were at the press.
    private var held: (piece: Int, pointer: CGPoint, from: SIMD2<Double>)?

    func press(_ pointer: PlexampShapePointer) -> Bool {
        guard let i = pointer.on.flatMap({ piece(ofMesh: $0.mesh) }) else { return false }
        move(i, to: pieces[i].place.by)
        held = (i, pointer.screen, pieces[i].place.by)
        return true
    }
    func drag(_ pointer: PlexampShapePointer) {
        guard let held else { return }
        move(held.piece, to: held.from + SIMD2(Double(pointer.screen.x - held.pointer.x), Double(held.pointer.y - pointer.screen.y)))
    }
    func release(_ pointer: PlexampShapePointer) {
        held = nil
        keep()
    }

    var turnTitle: String? { isApart ? "Put It Back Together" : "Scatter Again" }
    var isTurnedOver: Bool { !isApart }
    /// Put back together it is whole: what was closed is back, and stays when it comes apart again.
    func turnOver() {
        isApart.toggle()
        guard !isApart, (pieces.map(\.place) + away).contains(where: { $0.isClosed == true }) else { return }
        reopen()
        keep()
    }
    private func reopen() {
        for i in pieces.indices { pieces[i].place.isClosed = nil }
        for i in away.indices { away[i].isClosed = nil }
    }

    /// Closes a piece, but never the last: there would be nothing left to bring them back by.
    func close(_ piece: Int) {
        guard open.count > 1, pieces.indices.contains(piece) else { return }
        pieces[piece].place.isClosed = true
    }

    /// Where a piece's ✕ goes, in window points: its top right corner. Nil for the last one open.
    func closeCorner(_ piece: Int) -> CGPoint? {
        guard open.count > 1, pieces.indices.contains(piece) else { return nil }
        let area = pieces[piece].area, at = Self.moved(CGPoint(x: area.maxX, y: area.minY), pieces[piece], share: 1)
        return CGPoint(x: CGFloat(at.x) + margins.left, y: CGFloat(at.y) + margins.top)
    }

    /// Cuts the player of `size` up by `areas`, each piece where it was left on this skin, or else a little out from its home.
    func cut(_ areas: [CGRect], skin: String, size: CGSize, left places: [Place]) {
        // One already on the desktop stays put when the skin's layout changes round it.
        let known = cutFor?.skin == skin && !pieces.isEmpty ? pieces.map(\.place) + away : places
        let middles = areas.map { SIMD2(Double($0.midX / size.width), Double($0.midY / size.height)) }
        pieces = zip(areas, middles).enumerated().map { i, piece in
            let (area, home) = piece
            if let near = known.min(by: { simd_distance($0.home, home) < simd_distance($1.home, home) }), simd_distance(near.home, home) < 0.12 {
                return Piece(area: area, place: Place(home: home, by: Self.reach(near.by, area: area, size: size), turn: near.turn, isClosed: near.isClosed))
            }
            let out = (home - 0.5) * SIMD2(Double(size.width), Double(size.height)) * SIMD2(0.22, 0.42)
            // Turned as far as moves its ends no more than a little, or a long strip lies across the next.
            let most = asin(min(1, 22 / Double(max(area.width, 1)))) * 180 / .pi
            return Piece(area: area, place: Place(home: home, by: out + SIMD2([-14.0, 16, -8, 12][i % 4], 0), turn: max(-most, min(most, [-5.0, 3, -2, 6, -3, 4, 2][i % 7]))))
        }
        away = known.filter { place in !middles.contains { simd_distance(place.home, $0) < 0.12 } }
        order = Array(pieces.indices)
        if open.isEmpty { reopen() }
        cutFor = (skin, size)
    }

    /// `by` kept in reach of a piece at `area`: its middle stays within `farthest` less a margin of the player's edges.
    private static func reach(_ by: SIMD2<Double>, area: CGRect, size: CGSize) -> SIMD2<Double> {
        let most = Double(farthest) - 60
        let low = SIMD2(-most - Double(area.midX), -most - Double(area.midY))
        let high = SIMD2(Double(size.width - area.midX) + most, Double(size.height - area.midY) + most)
        return simd_clamp(by, low, high)
    }

    /// Moves a piece to `by` window points from its home, on top of the others.
    func move(_ piece: Int, to by: SIMD2<Double>) {
        guard let size = cutFor?.size, pieces.indices.contains(piece) else { return }
        pieces[piece].place.by = Self.reach(by, area: pieces[piece].area, size: size)
        order.removeAll { $0 == piece }
        order.append(piece)
    }

    /// The piece one of its meshes shows, if they are apart.
    func piece(ofMesh mesh: Int) -> Int? { share == 1 && open.indices.contains(mesh / perPiece) ? open[mesh / perPiece] : nil }

    /// Makes room for the pieces where they are, and `spare` more; true where the window has to follow.
    func makeRoom(spare: CGFloat) -> Bool {
        guard let size = cutFor?.size else { return false }
        var wanted = PlexampShapeMargins(Self.room)
        for corner in open.map({ pieces[$0] }).flatMap({ piece in Self.corners(piece.area).map { Self.moved($0, piece, share: 1) } }) {
            let x = CGFloat(corner.x), y = CGFloat(corner.y), edge = PlexampShapeMesh.haloReach + Self.drop + 1
            wanted.left = max(wanted.left, edge - x)
            wanted.top = max(wanted.top, edge - y)
            wanted.right = max(wanted.right, x + edge - size.width)
            wanted.bottom = max(wanted.bottom, y + edge - size.height)
        }
        // While a piece is dragged it only grows, by a good step at a time: each is a new window size.
        if spare > 0 {
            guard wanted.left > margins.left || wanted.top > margins.top || wanted.right > margins.right || wanted.bottom > margins.bottom else { return false }
            wanted.left = max(margins.left, wanted.left + spare)
            wanted.top = max(margins.top, wanted.top + spare)
            wanted.right = max(margins.right, wanted.right + spare)
            wanted.bottom = max(margins.bottom, wanted.bottom + spare)
        }
        wanted.left.round(.up); wanted.top.round(.up); wanted.right.round(.up); wanted.bottom.round(.up)
        guard wanted != margins else { return false }
        margins = wanted
        return true
    }

    private static func corners(_ r: CGRect) -> [CGPoint] {
        [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.maxX, y: r.maxY)]
    }

    /// Where a point of the player is with its piece `share` of the way to its place.
    private static func moved(_ p: CGPoint, _ piece: Piece, share: Double) -> SIMD2<Double> {
        let middle = SIMD2(Double(piece.area.midX), Double(piece.area.midY)), d = SIMD2(Double(p.x), Double(p.y)) - middle
        let a = piece.place.turn * share * .pi / 180
        return middle + SIMD2(d.x * cos(a) - d.y * sin(a), d.x * sin(a) + d.y * cos(a)) + piece.place.by * share
    }

    func meshes(player size: CGSize, _ moment: PlexampShapeMoment) -> [PlexampShapeMesh] {
        let step = moment.isStill ? 1 : min(0.05, max(0, moment.elapsed)) / Self.time
        share = isApart && !isScrolled ? min(1, share + step) : max(0, share - step)
        let left = Double(margins.left), top = Double(margins.top)
        guard share > 0, !pieces.isEmpty else {
            return faces(CGRect(origin: .zero, size: size), radius: 12) { SIMD2(Double($0.x) + left, Double($0.y) + top) }
        }
        let out = share * share * (3 - 2 * share)
        return open.flatMap { i in faces(pieces[i].area, radius: 6) { Self.moved($0, pieces[i], share: out) + SIMD2(left, top) } }
    }

    /// An area of the player where `place` puts it, over its own shadow: the window's comes late, and apart from the pieces.
    private func faces(_ area: CGRect, radius: Float, place: (CGPoint) -> SIMD2<Double>) -> [PlexampShapeMesh] {
        func mesh(_ paint: PlexampShapeMesh.Paint, _ area: CGRect, down: CGFloat, _ plane: PlexampPlane.Kind = .whole) -> PlexampShapeMesh {
            // By its corners, as a halo's area would be spread, into the next piece's.
            PlexampShapeMesh(plane, paint, Self.corners(area).map { p in
                let at = place(p)
                return .init(place: SIMD4(Float(at.x), Float(at.y + Double(down)), 0, 1), flat: SIMD2(Float(p.x), Float(p.y)))
            }, PlexampShapeMesh.grid(columns: 1, rows: 1))
        }
        if showsObjects {
            let made = [PlexampPlane.Kind.player, .queue].map { mesh(.halo, area, down: 0, $0) } + [.player, .queue].map { mesh(.plane, area, down: 0, $0) }
            assert(made.count == perPiece, "piece(ofMesh:) counts \(perPiece) meshes a piece")
            return made
        }
        let reach = PlexampShapeMesh.haloReach
        let made = [mesh(.cast(area, radius: radius), area.insetBy(dx: -reach, dy: -reach), down: Self.drop), mesh(.panel(area, radius: radius), area, down: 0)]
        assert(made.count == perPiece, "piece(ofMesh:) counts \(perPiece) meshes a piece")
        return made
    }

    // MARK: - Where the pieces were left

    /// Whether the pieces are cut out of the background or not, for every skin.
    static let unboxedKey = "plexampScatterUnboxed"

    private static func key(_ skin: String) -> String { "plexampScatter." + skin }

    static func places(for skin: String, in defaults: UserDefaults = .standard) -> [Place] {
        defaults.data(forKey: key(skin)).flatMap { try? JSONDecoder().decode([Place].self, from: $0) } ?? []
    }

    func keep(in defaults: UserDefaults = .standard) {
        guard let skin = cutFor?.skin, let data = try? JSONEncoder().encode(pieces.map(\.place) + away) else { return }
        defaults.set(data, forKey: Self.key(skin))
    }
}

/// How a skin is cut up.
extension PlexampScatter {
    /// More are joined, the smallest first.
    private static let most = 8

    /// The parts of the last frame drawn that stand by themselves, in window points: the cover, the words, the seek bar, a
    /// row of keys, the queue in its column. A box over a third of the player is opened for what is in it.
    static func areas(of shown: PlexampFrameSnapshot) -> [CGRect] {
        let scale = shown.layout.scale, player = shown.layout.player
        let whole = player.width * player.height
        func area(_ r: CGRect) -> CGFloat { r.isNull ? 0 : r.width * r.height }
        func draws(_ n: PlexampSceneNode) -> Bool {
            n.type != "box" || n.node.properties["fill"] != nil || n.node.properties["shader"] != nil || n.children.contains(where: draws)
        }
        var found: [CGRect] = [], hasLayer = false
        func walk(_ n: PlexampSceneNode) {
            guard draws(n) else { return }
            guard !PlexampRenderer.isBackdropLayer(n) else { hasLayer = true; return }
            let r = CGRect(x: player.minX + n.frame.minX * scale, y: player.minY + n.frame.minY * scale, width: n.frame.width * scale, height: n.frame.height * scale)
                .intersection(player)
            // Anything else, a cover with a gloss on it, is one piece unless it is too large for that.
            let isBox = n.type == "box" || n.type == "post" || n.type == "feedback"
            if !n.children.isEmpty, n.type != "repeat", area(r) == 0 || area(r) > whole * (isBox ? 1.0 / 3 : 0.6) { return n.children.forEach(walk) }
            // A layer or a touch area over nearly everything is no piece.
            guard area(r) < whole * 0.6 else { hasLayer = true; return }
            if min(r.width, r.height) > 4 { found.append(r) }
        }
        shown.scene.root.children.forEach(walk)
        // Every control is on a piece, or it couldn't be reached.
        shown.scene.visit { n in
            let r = CGRect(x: player.minX + n.frame.minX * scale, y: player.minY + n.frame.minY * scale, width: n.frame.width * scale, height: n.frame.height * scale)
            guard n.isControl, min(r.width, r.height) > 1, area(r) < whole * 0.6, player.contains(CGPoint(x: r.midX, y: r.midY)) else { return }
            // Whole, where it stands out of its row (Vinyl's shuffle).
            if let i = found.firstIndex(where: { $0.contains(CGPoint(x: r.midX, y: r.midY)) }) { return found[i] = found[i].union(r.intersection(player)) }
            found.append(r.intersection(player))
        }
        // What lies on another is one piece with it.
        func joinOverlaps() {
            while let (i, j) = pair(found, where: { area($0.intersection($1)) > min(area($0), area($1)) * 0.15 }) { join(&found, i, j) }
        }
        joinOverlaps()
        while found.count > most {
            let i = found.indices.min { area(found[$0]) < area(found[$1]) }!
            let j = found.indices.filter { $0 != i }.min { area(found[$0].union(found[i])) - area(found[$0]) < area(found[$1].union(found[i])) - area(found[$1]) }!
            join(&found, min(i, j), max(i, j))
            joinOverlaps()
        }
        // What such a layer shows between the pieces, Baize's table or Amrta's cover, is a piece too; the plain ground beside a cover is not.
        while hasLayer, found.count < most + 2, let gap = largestGap(in: player, between: found), area(gap) > whole * 0.12, gap.width > player.width * 0.45, gap.height > 60 { found.append(gap) }
        found = found.map { $0.insetBy(dx: -8, dy: -6).intersection(player).integral }
        return (found.isEmpty ? [player] : found) + (shown.layout.column.map { [$0] } ?? [])
    }

    private static func pair(_ found: [CGRect], where touch: (CGRect, CGRect) -> Bool) -> (Int, Int)? {
        for i in found.indices { for j in found.indices where j > i && touch(found[i], found[j]) { return (i, j) } }
        return nil
    }

    /// The largest rectangle of `player` that none of `found` is in.
    private static func largestGap(in player: CGRect, between found: [CGRect]) -> CGRect? {
        let xs = Set(found.flatMap { [$0.minX, $0.maxX] } + [player.minX, player.maxX]).sorted()
        let ys = Set(found.flatMap { [$0.minY, $0.maxY] } + [player.minY, player.maxY]).sorted()
        var best: CGRect?
        for (i, left) in xs.enumerated() { for right in xs[(i + 1)...] { for (j, top) in ys.enumerated() { for bottom in ys[(j + 1)...] {
            let r = CGRect(x: left, y: top, width: right - left, height: bottom - top)
            guard r.width * r.height > (best.map { $0.width * $0.height } ?? 0), !found.contains(where: { $0.insetBy(dx: 0.5, dy: 0.5).intersects(r) }) else { continue }
            best = r
        } } } }
        return best
    }

    private static func join(_ found: inout [CGRect], _ i: Int, _ j: Int) {
        found[i] = found[i].union(found[j])
        found.remove(at: j)
    }

    /// Whether another frame's parts are other enough to cut the player again: not for a word a little longer.
    func differs(from areas: [CGRect]) -> Bool {
        areas.count != pieces.count || zip(areas, pieces).contains { a, b in
            max(abs(a.minX - b.area.minX), abs(a.minY - b.area.minY), abs(a.maxX - b.area.maxX), abs(a.maxY - b.area.maxY)) > 6
        }
    }
}
