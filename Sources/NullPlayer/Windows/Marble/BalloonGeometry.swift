import Foundation
import simd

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
