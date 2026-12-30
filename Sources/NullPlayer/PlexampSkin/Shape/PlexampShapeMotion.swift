import CoreGraphics
import Foundation

/// A shape that moves by itself: it keeps its state between frames and gives each one its meshes. Main thread.
protocol PlexampShapeMotion: AnyObject {
    /// The meshes for a player of `size` at this moment, back to front, in window points (`PlexampSkinShape.meshes`).
    /// The same ones twice running let a resting skin rest.
    func meshes(player size: CGSize, _ moment: PlexampShapeMoment) -> [PlexampShapeMesh]
    /// What its other side or state is called in the Shape menu, for a shape that has one: `turnOver` goes to it.
    var turnTitle: String? { get }
    func turnOver()
}

extension PlexampShapeMotion {
    var turnTitle: String? { nil }
    func turnOver() {}
}

/// What a moving shape is told for one frame. Nothing of the beat: a window that shakes to the music was tried and disliked.
struct PlexampShapeMoment {
    /// Seconds since the last frame.
    var elapsed = 0.0
    /// The skin's width by its height, for a shape that takes the skin's own (`PlexampSkin.faceAspect`).
    var aspect = PlexampSkin.plainAspect
    /// The queue's column of the player as last laid out; nil while it is under the player, or not there.
    var column: CGRect?
    /// How far through the track, 0 to 1.
    var progress = 0.0
    /// The track's loudness along its length, 0 to 1; empty until it is known, and for a stream.
    var loudness: [Double] = []
    /// The cover's accent colour.
    var accent = SIMD3<Float>(repeating: 0.8)
    /// Reduce Motion: nothing springs or grows.
    var isStill = false
}
