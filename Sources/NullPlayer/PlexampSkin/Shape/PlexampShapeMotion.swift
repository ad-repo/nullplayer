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
    /// Whether it is on that other side or in that other state now, or on its way there: what the next time it is worn starts from.
    var isTurnedOver: Bool { get }

    /// Whether the shape takes a press here even over a control.
    func grabs(_ pointer: PlexampShapePointer) -> Bool
    /// A press on no control: true where it is the shape's, which its `drag` and `release` go on from, and false to drag the window.
    func press(_ pointer: PlexampShapePointer) -> Bool
    func drag(_ pointer: PlexampShapePointer)
    func release(_ pointer: PlexampShapePointer)
    /// The pointer moved over the shape, or (nil) left it: true where that changes the shape.
    func look(_ pointer: PlexampShapePointer?) -> Bool
    /// Where in the track the press has got to, on a part that seeks.
    var scrub: Double? { get }

    /// The room round the player where that is the shape's own to say, not `PlexampSkinShape.room`.
    var ownRoom: PlexampShapeMargins? { get }
    /// Makes the room fit, and `spare` more; true where the window has to follow.
    func makeRoom(spare: CGFloat) -> Bool
}

extension PlexampShapeMotion {
    var turnTitle: String? { nil }
    func turnOver() {}
    var isTurnedOver: Bool { false }
    func grabs(_ pointer: PlexampShapePointer) -> Bool { false }
    func press(_ pointer: PlexampShapePointer) -> Bool { false }
    func drag(_ pointer: PlexampShapePointer) {}
    func release(_ pointer: PlexampShapePointer) {}
    func look(_ pointer: PlexampShapePointer?) -> Bool { false }
    var scrub: Double? { nil }
    var ownRoom: PlexampShapeMargins? { nil }
    func makeRoom(spare: CGFloat) -> Bool { false }
}

/// Clear room on each side of the player, in window points.
struct PlexampShapeMargins: Equatable {
    var top: CGFloat, left: CGFloat, bottom: CGFloat, right: CGFloat
    init(_ all: CGFloat) { (top, left, bottom, right) = (all, all, all, all) }
}

/// Where the pointer is, for a shape it is over or holds.
struct PlexampShapePointer {
    /// In window points, y down.
    var point: CGPoint
    /// On the screen, y up: what a drag is measured by, as the window can move or grow under it.
    var screen: CGPoint
    /// In seconds, as an event's.
    var time: TimeInterval
    var clicks = 1
    /// The mesh it is on, and the point of that mesh's picture.
    var on: (mesh: Int, flat: CGPoint)?
    /// The player's size in the window.
    var player: CGSize
    /// Whether the track can be sought in.
    var canSeek = false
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
