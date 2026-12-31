import CoreGraphics
import Foundation

/// A solid shape turned by hand (Solid, Gatefold, Diorama): how far, and how it runs on once let go. Still until then, and it stays
/// as it is left.
struct PlexampTurning {
    /// In degrees, as `PlexampEye.turn`.
    private(set) var x: Double
    private(set) var y: Double
    /// The most it leans towards the eye or away.
    let steepest: Double
    /// Degrees a second, once let go.
    private var speed = 0.0
    /// The pose it is on its way to.
    private(set) var goal: (x: Double, y: Double)?
    private var isHeld = false
    /// Where the pointer that holds it was last, and when.
    private var last = (screen: CGPoint.zero, time: TimeInterval(0))

    init(x: Double, y: Double, steepest: Double) {
        (self.x, self.y, self.steepest) = (x, y, steepest)
    }

    /// Takes hold of it, to `drag` from there: a new hold stops it where it is, and any pose it was on its way to.
    mutating func hold(_ pointer: PlexampShapePointer) {
        isHeld = true
        goal = nil
        speed = 0
        last = (pointer.screen, pointer.time)
    }

    mutating func drag(_ pointer: PlexampShapePointer) {
        turn(CGVector(dx: pointer.screen.x - last.screen.x, dy: last.screen.y - pointer.screen.y), in: pointer.time - last.time)
        last = (pointer.screen, pointer.time)
    }

    mutating func release(_ pointer: PlexampShapePointer) { letGo(after: pointer.time - last.time) }

    /// Turns it by a drag of `by` window points, that took `seconds`.
    mutating func turn(_ by: CGVector, in seconds: Double) {
        isHeld = true
        goal = nil
        let turned = Double(by.dx) * 0.45
        y += turned
        x = max(-steepest, min(steepest, x - Double(by.dy) * 0.3))
        speed = speed * 0.5 + turned / max(seconds, 0.004) * 0.5
    }

    /// Lets it go, to run on if it was still moving.
    mutating func letGo(after seconds: Double) {
        isHeld = false
        if seconds > 0.1 { speed = 0 }
        speed = max(-900, min(900, speed))
    }

    /// Turns it to a pose by itself.
    mutating func go(toX x: Double, y: Double) {
        isHeld = false
        speed = 0
        goal = (x, y)
    }

    mutating func step(_ moment: PlexampShapeMoment) {
        let time = min(0.05, max(0, moment.elapsed))
        if let goal {
            let share = moment.isStill ? 1 : 1 - exp(-7 * time)
            y += (goal.y - y) * share
            x += (goal.x - x) * share
            if max(abs(goal.y - y), abs(goal.x - x)) < 0.05 {
                // Whole turns are dropped, or a pose come back to would differ in its last digits.
                (x, y) = (goal.x, goal.y - 360 * ((goal.y + 180) / 360).rounded(.down))
                self.goal = nil
            }
        } else if !isHeld, speed != 0 {
            y += speed * time
            speed *= exp(-4 * time)
            if moment.isStill || abs(speed) < 2 { speed = 0 }
        }
    }
}

/// A shape turned by dragging it.
protocol PlexampTurnedMotion: PlexampShapeMotion {
    var turning: PlexampTurning { get set }
}

/// A shape with a front and a back: a drag turns it, and a double click flips it over (Solid, Diorama).
class PlexampFlippedMotion: PlexampTurnedMotion {
    /// The pose it starts in and flips back to, in degrees: turned enough for its side to show.
    private let rest: (x: Double, y: Double)
    var turning: PlexampTurning

    init(rest: (x: Double, y: Double)) {
        self.rest = rest
        turning = PlexampTurning(x: rest.x, y: rest.y, steepest: 40)
    }

    func meshes(player size: CGSize, _ moment: PlexampShapeMoment) -> [PlexampShapeMesh] { [] }

    var turnTitle: String? { "Turn Over" }
    var isTurnedOver: Bool { cos((turning.goal?.y ?? turning.y) * .pi / 180) < 0 }

    func turnOver() {
        turning.go(toX: rest.x, y: (((turning.goal?.y ?? turning.y) - rest.y) / 180).rounded() * 180 + 180 + rest.y)
    }

    /// Where the press began: a drag turns it only once the pointer is 4 points from there, so a double click's flip runs on.
    private var pressedAt: CGPoint?

    /// A drag turns it, and a double click flips it.
    func press(_ pointer: PlexampShapePointer) -> Bool {
        turning.hold(pointer)
        pressedAt = pointer.screen
        if pointer.clicks == 2 { turnOver() }
        return true
    }
    func drag(_ pointer: PlexampShapePointer) {
        if let from = pressedAt {
            guard hypot(pointer.screen.x - from.x, pointer.screen.y - from.y) > 4 else { return }
            pressedAt = nil
            turning.hold(pointer)
            return
        }
        turning.drag(pointer)
    }
    func release(_ pointer: PlexampShapePointer) {
        pressedAt = nil
        if turning.goal == nil { turning.release(pointer) }
    }
}
