import CoreGraphics
import simd
import Foundation

/// The easing curves a skin names: a transition's `curve` (`ease`, `linear`, `spring`) and an
/// `animate`'s `ease` (`inOut`, `linear`, `in`, `out`, or a cubic Bézier as CSS gives one).
enum PlexampCurve: Equatable {
    case bezier(Double, Double, Double, Double)
    case spring

    static let ease = PlexampCurve.bezier(0.25, 0.1, 0.25, 1)
    static let inOut = PlexampCurve.bezier(0.42, 0, 0.58, 1)
    static let linear = PlexampCurve.bezier(0, 0, 1, 1)

    static func parse(_ raw: Any?, fallback: PlexampCurve) -> PlexampCurve {
        switch raw {
        case "ease" as String: return .ease
        case "linear" as String: return .linear
        case "spring" as String: return .spring
        case "inOut" as String: return .inOut
        case "in" as String: return .bezier(0.42, 0, 1, 1)
        case "out" as String: return .bezier(0, 0, 0.58, 1)
        case let p as [NSNumber] where p.count == 4:
            return .bezier(p[0].doubleValue, p[1].doubleValue, p[2].doubleValue, p[3].doubleValue)
        default: return fallback
        }
    }

    /// Progress along the curve at `t` (0–1 of the time); 1 exactly at the end, so an ease comes to rest.
    func at(_ t: Double) -> Double {
        guard t < 1 else { return 1 }
        guard t > 0 else { return 0 }
        switch self {
        case .spring:
            // A damped spring that settles by the end of its time, a little overshoot on the way.
            return 1 - exp(-7 * t) * cos(9 * t)
        case let .bezier(x1, y1, x2, y2):
            if x1 == y1, x2 == y2 { return t }
            func bez(_ s: Double, _ a: Double, _ b: Double) -> Double {
                let u = 1 - s
                return 3 * u * u * s * a + 3 * u * s * s * b + s * s * s
            }
            // Solve x(s) = t by bisection: sixteen halvings are well under a pixel over any transition.
            var lo = 0.0, hi = 1.0, s = t
            for _ in 0..<16 {
                s = (lo + hi) / 2
                if bez(s, x1, x2) < t { lo = s } else { hi = s }
            }
            return bez(s, y1, y2)
        }
    }
}

/// What the renderer keeps from frame to frame so a value moves rather than jumps
/// (`skins.md` § *Every node*: `transition`, § *What a skin costs*: `animate`; `language.md`
/// § *Hovered and current*): each eased property's way from its old value to its new, each `animate`
/// node's entrance, each queue entry's `item.at`, and where each sliding text started. All on the wall
/// clock (`realTime`). An eased value is drawn at once the first time it is seen.
final class PlexampMotion {
    struct Key: Hashable {
        var node: ObjectIdentifier
        var entry: Int
        var property: String
    }

    private struct Track {
        var from: PlexampValue
        var to: PlexampValue
        var start: Double
        var seconds: Double
        var curve: PlexampCurve
        var seen: Double
    }

    private var tracks: [Key: Track] = [:]
    private(set) var now = 0.0
    private var started = false
    /// The nodes drawn this frame and last frame, so a node that turns on can be told from one already on.
    private var seenNow: Set<Key> = []
    private var seenBefore: Set<Key>?
    private var frames = 0

    /// Starts a frame at `now` (`realTime`); a second scene drawn in the same frame (the queue) shares it.
    func beginFrame(now: Double) {
        guard !started || now != self.now else { return }
        if started { seenBefore = seenNow }
        seenNow = []
        started = true
        self.now = now
        frames += 1
        if frames % 300 == 0 { tracks = tracks.filter { now - $0.value.seen < 5 } }
    }

    /// `target`, eased over `seconds` from wherever the property was drawn when its target last changed.
    func ease(_ key: Key, to target: PlexampValue, seconds: Double, curve: PlexampCurve) -> PlexampValue {
        // A number written as words is the number here: as words it would equal the 0 it leaves, and never start.
        var target = target
        if case .string = target, let n = target.numeral { target = .float(n) }
        guard var t = tracks[key] else {
            tracks[key] = Track(from: target, to: target, start: now, seconds: seconds, curve: curve, seen: now)
            return target
        }
        if !PlexampOperators.equal(t.to, target) {
            t.from = shown(t)
            t.to = target
            t.start = now
            t.seconds = seconds
            t.curve = curve
        }
        t.seen = now
        tracks[key] = t
        return shown(t)
    }

    private func shown(_ t: Track) -> PlexampValue {
        let p = t.seconds > 0 ? t.curve.at((now - t.start) / t.seconds) : 1
        if p >= 1 { return t.to }
        return Self.mix(t.from, t.to, p)
    }

    /// Colours through Oklab, so one keeps its lightness on the way; numbers straight.
    static func mix(_ a: PlexampValue, _ b: PlexampValue, _ p: Double) -> PlexampValue {
        switch (a, b) {
        case (.color(let x), .color(let y)): return .color(PlexampColor.mixOk(x, y, p))
        case (.vector(let x, let n), .vector(let y, let m)) where n == m: return .vector(x + (y - x) * p, n)
        case (.bool, _), (_, .bool), (.string, _), (_, .string): return p < 0.5 ? a : b
        default: return .float(a.number + (b.number - a.number) * p)
        }
    }

    /// How far an `animate` node has come in, 0 to 1: 1 for one that was already shown last frame or
    /// on the skin's first frame, rising from 0 for one whose `when` just turned it on.
    func entrance(_ key: Key, seconds: Double, curve: PlexampCurve) -> Double {
        seenNow.insert(key)
        let fresh = seenBefore.map { !$0.contains(key) } ?? false
        let k = Key(node: key.node, entry: key.entry, property: "entrance")
        if fresh { tracks[k] = Track(from: .float(0), to: .float(1), start: now, seconds: seconds, curve: curve, seen: now) }
        guard var t = tracks[k] else { return 1 }
        t.seen = now
        tracks[k] = t
        return shown(t).number
    }

    /// Seconds since `text` began to show in `key`, for a text that slides; restarts when the words change.
    func since(_ key: Key, text: String) -> Double {
        let k = Key(node: key.node, entry: key.entry, property: "scroll")
        let tag = PlexampValue.string(text)
        if var t = tracks[k], t.to == tag {
            t.seen = now
            tracks[k] = t
            return now - t.start
        }
        tracks[k] = Track(from: tag, to: tag, start: now, seconds: 0, curve: .linear, seen: now)
        return 0
    }
}

/// A sliding text's offset (`skins.md` § `text`: `scroll`): held `pause` seconds at its start, then
/// moving at `speed` points a second; a bounce goes to its end and back, never slower than 6 s a way;
/// a loop runs round with its start following two ems behind; `once` goes and comes back once.
enum PlexampTextScroll {
    /// `overflow` is how far the words run past the box; `width` the words' own width, a loop's lap less its gap.
    static func offset(mode: String, elapsed: Double, overflow: Double, width: Double, pause: Double, speed: Double, gap: Double) -> Double {
        guard overflow > 0, speed > 0 else { return 0 }
        let t = elapsed - pause
        guard t > 0 else { return 0 }
        switch mode {
        case "loop":
            // Wraps after a lap; the caller draws the second copy a lap on.
            return (t * speed).truncatingRemainder(dividingBy: width + gap)
        case "once":
            let way = overflow / speed
            if t < way { return t * speed }
            if t < way + pause { return overflow }
            if t < 2 * way + pause { return overflow - (t - way - pause) * speed }
            return 0
        default: // bounce
            let way = min(overflow / speed, 6)
            let cycle = 2 * (way + pause)
            let c = t.truncatingRemainder(dividingBy: cycle)
            if c < way { return overflow * c / way }
            if c < way + pause { return overflow }
            if c < 2 * way + pause { return overflow * (1 - (c - way - pause) / way) }
            return 0
        }
    }
}

/// How long and along what curve a node's properties ease, read from its keys.
enum PlexampMotionTiming {
    /// The properties a `transition` can ease (`skins.md` § *Every node*: `transition`).
    static let easable: Set<String> = ["fill", "stroke", "color", "shadow", "track", "opacity", "strokeWidth", "radius",
                                       "rotate", "scale", "translateX", "translateY", "blur", "shadowBlur", "shadowX", "shadowY"]

    private static func seconds(_ v: Any?) -> Double? { (v as? NSNumber)?.doubleValue }

    /// A property's easing: the node's `transition` for it, else its `hovered` (0.15 s) or `current`
    /// (0.3 s) block's when that block changes it; nil for one that jumps.
    static func property(_ node: PlexampNode, _ key: String) -> (seconds: Double, curve: PlexampCurve)? {
        guard easable.contains(key) else { return nil }
        let transition = node.properties["transition"]
        if let all = seconds(transition) { return (all, .ease) }
        if let spec = transition as? [String: Any], let s = seconds(spec[key]) {
            return (s, PlexampCurve.parse(spec["curve"], fallback: .ease))
        }
        if node.blocks["hovered"]?[key] != nil { return (0.15, .ease) }
        if node.blocks["current"]?[key] != nil { return (0.3, .ease) }
        return nil
    }

    /// A shader uniform's easing: `"transition": {"uniforms": 0.2}` or `{"uniforms": {"glow": 0.2}}`.
    static func uniform(_ node: PlexampNode, _ name: String) -> (seconds: Double, curve: PlexampCurve)? {
        guard let spec = node.properties["transition"] as? [String: Any] else { return nil }
        let curve = PlexampCurve.parse(spec["curve"], fallback: .ease)
        if let all = seconds(spec["uniforms"]) { return (all, curve) }
        if let each = spec["uniforms"] as? [String: Any], let s = seconds(each[name]) { return (s, curve) }
        return nil
    }

    /// How a repeat's entries move (`animate`: 0.3 s along `inOut` by default; `false` for none).
    static func repeatMove(_ node: PlexampNode) -> (seconds: Double, curve: PlexampCurve)? {
        switch node.properties["animate"] {
        case let b as Bool where !b: return nil
        case let spec as [String: Any]:
            return (seconds(spec["seconds"]) ?? 0.3, PlexampCurve.parse(spec["ease"], fallback: .inOut))
        default: return (0.3, .inOut)
        }
    }

    /// A node that comes in as its `when` turns on (`animate` on a node with a `when`): its time, curve,
    /// whether it fades, and the slide it comes in from, in points.
    static func entrance(_ node: PlexampNode) -> (seconds: Double, curve: PlexampCurve, fade: Bool, from: CGPoint)? {
        guard node.type != "repeat", !node.when.isEmpty, let raw = node.properties["animate"] else { return nil }
        if let b = raw as? Bool { return b ? (0.3, .inOut, true, .zero) : nil }
        guard let spec = raw as? [String: Any] else { return nil }
        var fade = true, from = CGPoint.zero
        switch spec["enter"] {
        case let b as Bool where !b: return nil
        case let e as [String: Any]:
            fade = (e["fade"] as? Bool) ?? true
            if let f = e["from"] as? [String: Any] {
                from = CGPoint(x: seconds(f["x"]) ?? 0, y: seconds(f["y"]) ?? 0)
            }
        default: break
        }
        return (seconds(spec["seconds"]) ?? 0.3, PlexampCurve.parse(spec["ease"], fallback: .inOut), fade, from)
    }
}

/// A node turned in 3D (`rotateX`, `rotateY` in turns, about its centre, seen from `perspective` points):
/// where each corner of a picture of it lands.
enum PlexampPerspective {
    /// The eye's distance from the picture when a node sets no `perspective`.
    static let defaultEye = 800.0

    /// `corners` in the skin's points, projected about `centre`.
    static func project(_ corners: [CGPoint], centre: CGPoint, rotateX: Double, rotateY: Double, perspective: Double) -> [CGPoint] {
        let ax = rotateX * 2 * .pi, ay = rotateY * 2 * .pi
        let d = max(perspective, 1)
        return corners.map { c in
            let x = Double(c.x - centre.x), y = Double(c.y - centre.y)
            // About x (y down, z toward the viewer), then about y: a positive rotateY takes the right edge away.
            let y1 = y * cos(ax), z1 = y * sin(ax)
            let x2 = x * cos(ay) + z1 * sin(ay), z2 = -x * sin(ay) + z1 * cos(ay)
            let s = d / max(d - z2, 1)
            return CGPoint(x: Double(centre.x) + x2 * s, y: Double(centre.y) + y1 * s)
        }
    }

    /// The projective map taking each of four points to its partner, with its last entry 1 (column-major,
    /// as Metal reads it); nil when the points are degenerate.
    static func homography(from p: [CGPoint], to q: [CGPoint]) -> simd_float3x3? {
        guard p.count == 4, q.count == 4 else { return nil }
        var a = [[Double]](repeating: [Double](repeating: 0, count: 9), count: 8)
        for i in 0..<4 {
            let x = Double(p[i].x), y = Double(p[i].y), u = Double(q[i].x), v = Double(q[i].y)
            a[2 * i] = [x, y, 1, 0, 0, 0, -u * x, -u * y, u]
            a[2 * i + 1] = [0, 0, 0, x, y, 1, -v * x, -v * y, v]
        }
        for c in 0..<8 {
            guard let r = (c..<8).max(by: { abs(a[$0][c]) < abs(a[$1][c]) }), abs(a[r][c]) > 1e-12 else { return nil }
            a.swapAt(c, r)
            for k in 0..<8 where k != c {
                let f = a[k][c] / a[c][c]
                for j in c...8 { a[k][j] -= f * a[c][j] }
            }
        }
        let h = (0..<8).map { Float(a[$0][8] / a[$0][$0]) }
        return simd_float3x3(columns: (SIMD3(h[0], h[3], h[6]), SIMD3(h[1], h[4], h[7]), SIMD3(h[2], h[5], 1)))
    }
}
