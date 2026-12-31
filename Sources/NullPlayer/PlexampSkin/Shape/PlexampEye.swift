import CoreGraphics
import simd

/// Where a solid shape is seen from: `distance` window points in front of `centre`. x goes right, y down and z towards the eye.
struct PlexampEye {
    let centre: SIMD2<Float>
    let distance: Float

    /// A point round `centre` as a mesh's homogeneous `place`.
    func place(_ p: SIMD3<Float>) -> SIMD4<Float> {
        let w = max(0.05, 1 - p.z / distance)
        return SIMD4(centre.x * w + p.x, centre.y * w + p.y, 0, w)
    }

    /// Whether a surface at `p` facing `normal` is seen from its front.
    func sees(_ p: SIMD3<Float>, facing normal: SIMD3<Float>) -> Bool { simd_dot(normal, SIMD3(0, 0, distance) - p) > 0 }

    /// A shape's room doesn't grow with the player, but how far its corners reach does. Up to this many points on the
    /// longer side they fit; `fit` is a larger player's share of that.
    static let fullSize: CGFloat = 960
    static func fit(_ size: CGSize) -> CGFloat { min(1, fullSize / max(size.width, size.height, 1)) }
    /// The most `points` can be scaled by, about the middle, and stay within `half` a window of it as the eye sees them; 1 where they do.
    func scale(_ points: [SIMD3<Float>], within half: SIMD2<Float>) -> Float {
        points.reduce(1) { most, p in
            let need = simd_max((SIMD2(abs(p.x), abs(p.y)) * distance + half * p.z) / (half * distance), SIMD2(repeating: 1e-6))
            return min(most, 1 / need.max())
        }
    }

    /// Turned about the upright axis by `y`, then about the level one by `x`, in degrees, as CSS's `rotateX() rotateY()`.
    static func turn(x: Double, y: Double) -> simd_float3x3 {
        simd_float3x3(simd_quatf(angle: Float(x * .pi / 180), axis: SIMD3(1, 0, 0))) * simd_float3x3(simd_quatf(angle: Float(y * .pi / 180), axis: SIMD3(0, 1, 0)))
    }

    /// How much more, or less, a surface facing `normal` is lit from the upper left than one facing the eye.
    static func light(_ normal: SIMD3<Float>) -> Float { (simd_dot(normal, simd_normalize(SIMD3(-0.35, -0.6, 0.9))) - 0.78) * 0.5 }
}
