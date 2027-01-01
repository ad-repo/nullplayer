import Foundation

/// How a `dial` node turns (skins.md § `dial`): round its centre, or along it as a strip.
struct PlexampDial {
    enum Motion: String { case ring, horizontal, vertical }

    let node: PlexampNode
    let motion: Motion

    init(_ node: PlexampNode) {
        self.node = node
        motion = (node.properties["motion"] as? String).flatMap(Motion.init) ?? .ring
    }

    /// Whether a press at `p` takes hold of it: not in a ring's hole, a share of its radius (`inner`).
    func holds(_ p: CGPoint, in frame: CGRect) -> Bool {
        guard motion == .ring else { return true }
        let inner = (node.properties["inner"] as? NSNumber)?.doubleValue ?? 0.4
        return hypot(p.x - frame.midX, p.y - frame.midY) >= inner * min(frame.width, frame.height) / 2
    }

    /// `dialAt`: turns clockwise from the top, or 0 to 1 along a strip.
    func at(_ p: CGPoint, in frame: CGRect) -> Double {
        switch motion {
        case .ring:
            let a = atan2(p.x - frame.midX, frame.midY - p.y) / (2 * .pi)
            return a < 0 ? a + 1 : a
        case .horizontal: return min(1, max(0, (p.x - frame.minX) / max(frame.width, 1)))
        case .vertical: return min(1, max(0, (p.y - frame.minY) / max(frame.height, 1)))
        }
    }

    /// The steps a drag from `a` to `b` is, a part of one too: right, down or clockwise steps up, or the other way with `reverse`.
    func steps(from a: CGPoint, to b: CGPoint, in frame: CGRect, machine: PlexampMachine) -> Double {
        let travel: Double
        switch motion {
        case .ring:
            let d = at(b, in: frame) - at(a, in: frame)
            travel = d - d.rounded()
        case .horizontal: travel = b.x - a.x
        case .vertical: travel = b.y - a.y
        }
        // One for every target, or a list of one for each.
        let written = node.properties["detent"], list = written as? [NSNumber] ?? (written as? NSNumber).map { [$0] } ?? []
        let detent = list.isEmpty ? 0 : list[min(index(machine), list.count - 1)].doubleValue
        return (node.properties["reverse"] as? Bool == true ? -1 : 1) * travel / (detent > 0 ? detent : motion == .ring ? 1.0 / 30 : 12)
    }

    /// Its `targets`, as a list or one name.
    var targets: [String] { node.properties["targets"] as? [String] ?? (node.properties["targets"] as? String).map { [$0] } ?? [] }

    /// What it turns: the first of its `targets`, or the one `select`'s variable picks.
    func target(_ machine: PlexampMachine) -> String {
        targets.isEmpty ? "volume" : targets[min(index(machine), targets.count - 1)]
    }

    /// The first target that is none of `volume`, `rate`, `seek` or `var:<name>` (skins.md § `dial`): an error in the skin.
    var unknownTarget: String? {
        targets.first { !["volume", "rate", "seek"].contains($0) && !$0.hasPrefix("var:") }
    }

    private func index(_ machine: PlexampMachine) -> Int {
        (node.properties["select"] as? String).map { max(0, machine[$0].whole) } ?? 0
    }
}
