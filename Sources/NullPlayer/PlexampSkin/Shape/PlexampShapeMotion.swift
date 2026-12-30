import CoreGraphics
import Foundation

/// A shape that moves by itself: it keeps its state between frames and gives each one its meshes. Main thread.
protocol PlexampShapeMotion: AnyObject {
    /// The meshes for a player of `size` at this moment, back to front, in window points (`PlexampSkinShape.meshes`).
    /// The same ones twice running let a resting skin rest.
    func meshes(player size: CGSize, _ moment: PlexampShapeMoment) -> [PlexampShapeMesh]
}

/// What a moving shape is told of the music for one frame. As it is made, nothing plays.
struct PlexampShapeMoment {
    /// Seconds since the last frame.
    var elapsed = 0.0
    var isPlaying = false
    /// The bass now over its long-run average: 1 as ever, up to 4 (`bass_att`).
    var bass = 0.0
    /// How far through the track, 0 to 1.
    var progress = 0.0
    /// The track's loudness along its length, 0 to 1; empty until it is known, and for a stream.
    var loudness: [Double] = []
    /// The cover's accent colour.
    var accent = SIMD3<Float>(repeating: 0.8)
    /// Reduce Motion: nothing pulses, sways or springs.
    var isStill = false

    /// A kick, 0 to 1.
    var beat: Double { isPlaying && !isStill ? min(1, max(0, (bass - 0.8) / 1.2)) : 0 }
}
