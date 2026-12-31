import SceneKit
import simd

/// What a balloon's body does in a frame that a marble's does not. `MarbleWorld` calls these from its physics callback, on the render
/// thread; the arithmetic is `BalloonGeometry`'s. In scene units.
enum BalloonFlight {
    /// What draws a balloon back to the glass, in units a second squared for each unit it is away.
    private static let homing: CGFloat = 3

    /// The air and the lift, for a balloon the hand has not got: carried by `wind`, floating at `height` (nil for the top), in a room of
    /// `size`. `gravity` is its whole lift, and `drag` the share of its speed the air takes in a second.
    static func fly(_ body: SCNPhysicsBody, at place: SCNVector3, radius: CGFloat, height: Double?, wind: SIMD3<Double>, drag: Double,
                    gravity: SCNVector3, size: SIMD2<Double>) {
        if let height {
            let left = BalloonGeometry.buoyancy(lift: [gravity.x, gravity.y], place: [place.x, place.y], height: height, radius: radius, size: size)
            push(body, [gravity.x * (left - 1), gravity.y * (left - 1), 0])
        }
        if wind != .zero {
            body.setResting(false)
            // The damping takes `drag` times its speed off it; pushed by as much of the wind's, it ends at the wind's.
            push(body, wind * drag)
        }
    }

    /// Back to the glass, held or not.
    static func home(_ body: SCNPhysicsBody, at place: SCNVector3) { push(body, [0, 0, -homing * place.z]) }

    /// Turns `hang` for a frame: by the body's own spin, and unless the hand turned it (`isTurned`), towards upright. True while it has
    /// some way to go.
    static func hang(_ hang: inout simd_quatd, of body: SCNPhysicsBody, isTurned: Bool, gravity: SCNVector3, elapsed: TimeInterval) -> Bool {
        // The hand's turn, and the spin it leaves, are a marble's.
        let damping = (isTurned ? MarbleKind.marble : .balloon).physics.angularDamping
        if body.angularDamping != damping { body.angularDamping = damping }
        let spin = body.angularVelocity, velocity = body.velocity
        let upright = isTurned ? nil : BalloonGeometry.upright(lift: [gravity.x, gravity.y, gravity.z], velocity: [velocity.x, velocity.y, velocity.z])
        hang = BalloonGeometry.righted(hang, spin: SIMD3(spin.x, spin.y, spin.z) * Double(spin.w), towards: upright, elapsed: elapsed)
        // |dot| is the cosine of half the angle still to go: about a degree.
        return upright.map { abs(simd_dot(hang.vector, $0.vector)) < 0.99996 } ?? false
    }

    private static func push(_ body: SCNPhysicsBody, _ acceleration: SIMD3<Double>) {
        let force = acceleration * body.mass
        body.applyForce(SCNVector3(force.x, force.y, force.z), asImpulse: false)
    }
}
