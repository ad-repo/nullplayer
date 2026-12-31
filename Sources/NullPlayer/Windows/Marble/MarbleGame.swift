import SceneKit

/// The games to play with the marbles. Endless: a score, and no clock.
enum MarbleGameKind: CaseIterable {
    case hoops, bubbles

    var title: String { self == .hoops ? "Hoops" : "Bubble Pop" }
    var hint: String { self == .hoops ? "Toss a marble through the hoop" : "Toss a marble at the bubbles" }

    /// What the hotkey goes on to: none, each game in turn, and none again.
    static func after(_ kind: MarbleGameKind?) -> MarbleGameKind? {
        guard let kind, let index = allCases.firstIndex(of: kind) else { return allCases.first }
        return allCases.dropFirst(index + 1).first
    }

    /// The most ever scored in it.
    var best: Int {
        get { UserDefaults.standard.integer(forKey: bestKey) }
        nonmutating set { UserDefaults.standard.set(newValue, forKey: bestKey) }
    }
    private var bestKey: String { self == .hoops ? "marbleHoopsBest" : "marbleBubblesBest" }

    /// `radius` is the largest marble's; `isCalm` is Reduce Motion.
    func make(size: CGSize, radius: CGFloat, isCalm: Bool) -> MarbleGame {
        switch self {
        case .hoops: HoopsGame(size: size, radius: radius, isCalm: isCalm)
        case .bubbles: BubblesGame(size: size, radius: radius, isCalm: isCalm)
        }
    }
}

/// A marble as a game sees it, in points.
struct GameMarble {
    let centre: CGPoint
    let radius: CGFloat
    let isHeld: Bool
}

/// One game: its targets and its score. Render thread only; `MarbleWorld` calls it once a physics frame. In points, but for its nodes.
protocol MarbleGame: AnyObject {
    /// Everything it shows.
    var node: SCNNode { get }
    var score: Int { get }
    /// The hand let go of a marble, at `place`.
    func toss(_ index: Int, from place: CGPoint)
    /// The largest marble has a new radius.
    func resize(radius: CGFloat)
    /// What was scored in this frame, in words, and whether the game still has something to do once the marbles rest.
    func step(_ marbles: [GameMarble], elapsed: TimeInterval) -> (award: String?, isBusy: Bool)
}

/// The games' arithmetic. Each looks at the whole way a marble went in a frame, up to 75 points: one that is only looked at where it
/// ends up goes through its target unseen.
enum GameGeometry {
    /// Whether the way from `start` to `end` goes down through a hoop at `hoop`, `halfWidth` to either side.
    static func crossesHoop(from start: CGPoint, to end: CGPoint, hoop: CGPoint, halfWidth: CGFloat) -> Bool {
        guard start.y >= hoop.y, end.y < hoop.y else { return false }
        let x = start.x + (end.x - start.x) * (start.y - hoop.y) / (start.y - end.y)
        return abs(x - hoop.x) < halfWidth
    }

    /// Whether the way from `start` to `end` comes within `reach` of `centre`, from outside: a marble let go inside a bubble does not hit it.
    static func hitsBubble(from start: CGPoint, to end: CGPoint, centre: CGPoint, reach: CGFloat) -> Bool {
        let way = CGVector(dx: end.x - start.x, dy: end.y - start.y), length = way.dx * way.dx + way.dy * way.dy
        let there = CGVector(dx: centre.x - start.x, dy: centre.y - start.y)
        guard hypot(there.dx, there.dy) > reach else { return false }
        let share = length > 0 ? min(max((there.dx * way.dx + there.dy * way.dy) / length, 0), 1) : 0
        return hypot(there.dx - way.dx * share, there.dy - way.dy * share) <= reach
    }

    /// Whether a marble that went `before` in one frame and `after` in the next came off a side or the top of `size` in between.
    /// The turn may have come in the frame before, with the marble going out again as far as `after`, so both moves count
    /// towards how near the wall it was.
    static func bounces(before: CGVector, after: CGVector, at centre: CGPoint, radius: CGFloat, in size: CGSize) -> Bool {
        func near(_ gap: CGFloat, _ speed: CGFloat) -> Bool { gap - radius < speed + 4 }
        return (before.dx < 0 && after.dx > 0 && near(centre.x, abs(before.dx) + abs(after.dx)))
            || (before.dx > 0 && after.dx < 0 && near(size.width - centre.x, abs(before.dx) + abs(after.dx)))
            || (before.dy > 0 && after.dy < 0 && near(size.height - centre.y, abs(before.dy) + abs(after.dy)))
    }

    /// A random place in `x` and `y` that `isFree`, or the last one tried on a crowded screen.
    static func place(x: ClosedRange<CGFloat>, y: ClosedRange<CGFloat>, isFree: (CGPoint) -> Bool) -> CGPoint {
        var place = CGPoint.zero
        for _ in 0..<30 {
            place = CGPoint(x: .random(in: x), y: .random(in: y))
            if isFree(place) { break }
        }
        return place
    }

    /// `lower...upper`, or their middle on a screen too small for it.
    static func range(_ lower: CGFloat, _ upper: CGFloat) -> ClosedRange<CGFloat> {
        lower <= upper ? lower...upper : (lower + upper) / 2...(lower + upper) / 2
    }
}
