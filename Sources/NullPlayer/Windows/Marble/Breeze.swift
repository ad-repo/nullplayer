import Foundation
import simd

/// The wind a moving Mac makes in the room behind its screen: move it right, and the air blows left, as fast as the Mac moves. All
/// three ways: pushed away from you, it brings the air towards you.
///
/// An accelerometer feels no speed, so this adds up its readings less gravity, which the gyroscope keeps track of through a turn. The
/// sum leaks, or the least error would grow into a gale: it follows a push of up to a second or so, not a steady ride.
/// Everything here is in the axes of the Mac's base (`MarbleGeometry.screenGravity`).
struct Breeze {
    /// Scene units a second for a metre a second of the Mac. True to scale it would be about 50, which empties the screen at a nudge.
    static let strength = 14.0
    /// In scene units a second.
    static let maximum = 30.0

    private static let standardGravity = 9.81
    /// How long the readings take to correct gravity, and how long the sum lasts, in seconds.
    private static let settling = 1.5, memory = 0.8
    /// How long the air goes on moving once the Mac has stopped.
    private static let fading = 0.7
    /// Slower than this, in metres a second, is a desk being typed on.
    private static let least = 0.04
    /// The middle of the balloons' room from the Mac's own, in metres: a turn sweeps the air there past the screen.
    private static let reach = SIMD3<Double>(0, 0.3, 0.12)
    /// A gyroscope at rest does not read quite 0: under this, in degrees a second, it is taken to be resting.
    private static let resting = 1.5

    private var gravity: SIMD3<Double>?
    private var bias = SIMD3<Double>.zero
    private var air = SIMD3<Double>.zero
    private var wind = SIMD3<Double>.zero

    /// Takes an accelerometer reading in g and a gyroscope's in degrees a second, `elapsed` seconds after the last, and returns the
    /// wind in scene units a second. Without a gyroscope `turning` is zero, and a quick turn looks like a push.
    mutating func add(_ reading: SIMD3<Double>, turning: SIMD3<Double>, elapsed: Double) -> SIMD3<Double> {
        if simd_length(turning - bias) < Self.resting { bias += (turning - bias) * (gravity == nil ? 1 : elapsed / 2) }
        let turn = (turning - bias) * .pi / 180
        // What stays put in the room turns the other way in the Mac's axes.
        var still = gravity ?? reading
        still += simd_cross(still, turn) * elapsed
        air += simd_cross(air, turn) * elapsed
        wind += simd_cross(wind, turn) * elapsed

        // The sensor reads gravity less its own acceleration, so what is left is already the air's way, not the Mac's.
        let push = (reading - still) * Self.standardGravity
        gravity = still + (reading - still) * (elapsed / Self.settling)
        air = (air + push * elapsed) * (1 - elapsed / Self.memory)
        wind *= 1 - elapsed / Self.fading
        let passing = air + simd_cross(Self.reach, turn)
        // Only a stronger one takes over: the leak's small swing back, once the Mac stops, does not turn the wind round.
        if simd_length(passing) > max(simd_length(wind), Self.least) { wind = passing }
        let speed = simd_length(wind)
        guard speed > Self.least / 2 else { return .zero }
        return wind / speed * min(speed * Self.strength, Self.maximum)
    }
}
