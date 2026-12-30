import AppKit
import simd

/// What the windows turn into. Marbles and balloons share everything in this folder but what is here and their styles' looks.
enum MarbleKind: String {
    case marble, balloon

    var title: String { self == .marble ? "Marble" : "Balloon" }
    var dropTitle: String { self == .marble ? "Drop Marbles Now" : "Release Balloons Now" }
    var motionTitle: String { self == .marble ? "Tilt With This Mac" : "Tilt and Breezes From This Mac" }
    /// With ⇧⌘.
    var key: String { self == .marble ? "m" : "b" }
    /// The first is the default.
    var styles: [MarbleStyle] { MarbleStyle.allCases.filter { $0.kind == self } }

    var physics: BallPhysics {
        switch self {
        case .marble: BallPhysics(weight: 1, bounce: 0.93, damping: 0.05, angularDamping: 0.3, radiusScale: 1, floats: false)
        case .balloon: BallPhysics(weight: -0.12, bounce: 0.8, damping: 0.85, angularDamping: 0.9, radiusScale: 1.5, floats: true)
        }
    }
}

/// The helium setting: how fast the balloons rise, as a share of `BallPhysics.weight`. About 120, 370 and 900 points a second.
enum BalloonLift: String, CaseIterable {
    case slow, medium, fast

    var title: String { rawValue.capitalized }
    var scale: CGFloat {
        switch self {
        case .slow: 0.33
        case .medium: 1
        case .fast: 2.5
        }
    }
}

/// How full the balloons are, and so how high they float.
enum BalloonInflation: String, CaseIterable {
    case full, high, half, low, mixed

    var title: String { self == .mixed ? "Mixed Heights" : rawValue.capitalized }

    /// The height the balloon at `index` floats at, from 0 at the lowest it can be to 1 at the highest; nil goes all the way up.
    func height(of index: Int) -> Double? {
        switch self {
        case .full: nil
        case .high: 0.75
        case .half: 0.5
        case .low: 0.25
        // By the golden ratio, however many there are they are spread out.
        case .mixed: 0.2 + 0.7 * (Double(index) * 0.618 + 0.5).truncatingRemainder(dividingBy: 1)
        }
    }
}

struct BallPhysics {
    /// How strongly gravity pulls, a marble being 1. Below 0 it rises.
    let weight: CGFloat
    /// SceneKit multiplies the two surfaces' values: glass on glass keeps 0.86 of its speed, on the floor 0.56.
    let bounce: CGFloat
    /// The share of its speed the air takes in a second.
    let damping: CGFloat
    let angularDamping: CGFloat
    let radiusScale: CGFloat
    /// It has a room with depth to move in, where it hangs string down and rights itself. The others tumble in the plane of the glass.
    let floats: Bool
}

/// How a balloon hangs in its room, as a turn from string down and picture to the viewer.
enum BalloonGeometry {
    /// The farthest the air leans one over: the tangent of the angle.
    static let maximumLean = 0.55

    /// Its top towards `lift`, leaning into the way it moves at `velocity` (scene units a second), so that its string trails.
    /// Nil where nothing lifts it.
    static func upright(lift: SIMD3<Double>, velocity: SIMD3<Double>) -> simd_quatd? {
        guard simd_length(lift) > 0.5 else { return nil }
        let up = simd_normalize(lift)
        var lean = (velocity - up * simd_dot(velocity, up)) * 0.08
        if simd_length(lean) > maximumLean { lean = simd_normalize(lean) * maximumLean }
        let top = simd_normalize(up + lean)
        // Straight down, every axis is as good: the one that keeps the picture to the viewer.
        return top.y < -0.9999 ? simd_quatd(angle: .pi, axis: [0, 0, 1]) : simd_quatd(from: [0, 1, 0], to: top)
    }

    /// The share of `lift` left on a balloon of `radius` at `place` that floats at `height` (`BalloonInflation`), in a room of `size`: 1 well
    /// below there, 0 at it, and -1 well above, along whichever way is up. All in scene units.
    static func buoyancy(lift: SIMD2<Double>, place: SIMD2<Double>, height: Double, radius: Double, size: SIMD2<Double>) -> Double {
        let strength = simd_length(lift)
        guard strength > 0.5 else { return 1 }
        let up = lift / strength
        let room = simd_dot(simd_abs(up), size) - 2 * radius
        let off = (height - 0.5) * room - simd_dot(place - size / 2, up)
        // As stiff at any lift, so that they settle alike.
        return min(max(off * 4 / strength, -1), 1)
    }

    /// The slow air round a floating balloon, in scene units a second: each wanders by itself, about a balloon's width either way.
    static func drift(of index: Int, at time: TimeInterval) -> SIMD3<Double> {
        let own = Double(index)
        return [0.3 * sin(time * (0.23 + 0.03 * own.truncatingRemainder(dividingBy: 4)) + own * 2.4), 0.14 * sin(time * 0.9 + own * 1.7), 0]
    }

    /// `turn` after `elapsed` seconds of spinning at `spin` (radians a second) and righting itself towards `target`.
    static func righted(_ turn: simd_quatd, spin: SIMD3<Double>, towards target: simd_quatd?, elapsed: Double) -> simd_quatd {
        let rate = simd_length(spin)
        let spun = rate > 0.0001 ? simd_quatd(angle: rate * elapsed, axis: spin / rate) * turn : turn
        return target.map { simd_slerp(spun, $0, min(1, elapsed * 5)) } ?? spun
    }
}
