import Foundation
import simd

/// Marble mode's arithmetic, in points in the overlay's space (origin bottom-left).
/// How a pointer turns a marble where it stands: a trackball, or a dial in the plane of the screen.
enum TurnMode { case trackball, dial }

enum MarbleGeometry {
    /// At `MarbleSize.medium`.
    static let radiusRange: ClosedRange<CGFloat> = 38...46
    /// The fastest a hand can throw a marble, in points a second.
    static let maximumSpeed: CGFloat = 4500
    /// The most a hand speeds a marble up, in points a second squared: about seven times its weight.
    static let handStrength: CGFloat = 40_000

    /// A bigger window makes a slightly bigger marble.
    static func radius(forWindow size: CGSize, _ marbleSize: MarbleSize) -> CGFloat {
        let side = (max(size.width, 0) * max(size.height, 0)).squareRoot()
        return min(max(side * 0.12, radiusRange.lowerBound), radiusRange.upperBound) * marbleSize.scale
    }

    /// Where the marble of a window at `frame` appears: the window's middle, wholly inside `bounds`.
    /// `index` sets marbles of windows with one middle slightly apart, so they do not start as one.
    static func start(frame: CGRect, radius: CGFloat, index: Int, in bounds: CGRect) -> CGPoint {
        let room = bounds.insetBy(dx: min(radius, bounds.width / 2), dy: min(radius, bounds.height / 2))
        return CGPoint(x: min(max(frame.midX + CGFloat(index) * 2, room.minX), room.maxX),
                       y: min(max(frame.midY, room.minY), room.maxY))
    }

    /// How far the block standing in for the Dock goes on past the screen's edge, so that it rises out of it.
    static let dockDepth: CGFloat = 400

    /// `dock` with `thickness` if it has none of its own, growing in from its edge of `screen`.
    static func dockFrame(_ dock: CGRect, thickness: CGFloat, in screen: CGRect) -> CGRect {
        guard min(dock.width, dock.height) < 1 else { return dock }
        if dock.width >= dock.height {
            return CGRect(x: dock.minX, y: dock.minY, width: dock.width, height: thickness)
        }
        let isLeft = dock.midX < screen.midX
        return CGRect(x: isLeft ? dock.minX : dock.maxX - thickness, y: dock.minY, width: thickness, height: dock.height)
    }

    /// The solid block for a Dock at `dock` against one edge of `area`, in `area`'s own coordinates; nil when
    /// it is on another screen.
    static func dockBlock(_ dock: CGRect, in area: CGRect) -> CGRect? {
        guard dock.insetBy(dx: -1, dy: -1).intersects(area) else { return nil }
        let shape = dock.offsetBy(dx: -area.minX, dy: -area.minY)
        if dock.width >= dock.height {
            return CGRect(x: shape.minX, y: shape.maxY - dockDepth, width: shape.width, height: dockDepth)
        }
        let isLeft = shape.midX < area.width / 2
        return CGRect(x: isLeft ? shape.maxX - dockDepth : shape.minX, y: shape.minY, width: dockDepth, height: shape.height)
    }

    /// The height, in points, a marble's shadow falls on: the floor, or the Dock block's top for a marble above it and over it.
    /// Below a side Dock the marble is over the floor, whatever its x.
    static func shadowGround(floor: CGFloat, dock: CGRect?, centre: CGPoint) -> CGFloat {
        guard let dock, dock.minX < centre.x, centre.x < dock.maxX, centre.y >= dock.maxY else { return floor }
        return max(floor, dock.maxY)
    }

    /// The pull of a hand on a marble moving at `velocity` with the pointer `offset` away: it heads there,
    /// slowing as it nears, and is only so strong. Held against a pile it leans on it; setting the marble's
    /// velocity instead, which no pile can resist, scatters the pile and shakes for as long as it is held.
    static func handAcceleration(offset: CGVector, velocity: CGVector) -> CGVector {
        func limited(_ v: CGVector, to limit: CGFloat) -> CGVector {
            let length = hypot(v.dx, v.dy)
            return length > limit ? CGVector(dx: v.dx / length * limit, dy: v.dy / length * limit) : v
        }
        let wanted = limited(CGVector(dx: offset.dx * 15, dy: offset.dy * 15), to: maximumSpeed)
        // 30 a second: a frame as long as a thirtieth still does not overshoot.
        return limited(CGVector(dx: (wanted.dx - velocity.dx) * 30, dy: (wanted.dy - velocity.dy) * 30), to: handStrength)
    }

    /// How far a pointer dragged from `start` to `end` turns the marble of `radius` around `centre`: an axis as long as the
    /// angle, in radians. A trackball turns the side facing the viewer with the pointer; a dial turns the marble in the
    /// plane of the screen, about its middle.
    static func turn(from start: CGPoint, to end: CGPoint, centre: CGPoint, radius: CGFloat, mode: TurnMode) -> SIMD3<Double> {
        let move = CGVector(dx: end.x - start.x, dy: end.y - start.y)
        switch mode {
        case .trackball:
            return [-move.dy / radius, move.dx / radius, 0]
        case .dial:
            let arm = CGVector(dx: start.x - centre.x, dy: start.y - centre.y)
            // Close to the middle, where the least move is a wild turn, the arm counts as half the radius.
            return [0, 0, (arm.dx * move.dy - arm.dy * move.dx) / max(arm.dx * arm.dx + arm.dy * arm.dy, radius * radius / 4)]
        }
    }

    /// Gravity as the screen has it (x right, y up, z towards the viewer), in g, for a lid open `lid` degrees, from gravity in the Mac's base: x to the
    /// right, y away from the user, z out of the keyboard ((0, 0, -1) on a level desk). True physics: the
    /// screen is a slope, so tilting back only lightens the marbles until the screen itself passes level.
    static func screenGravity(_ base: SIMD3<Double>, lid: Double) -> SIMD3<Double> {
        let angle = lid * .pi / 180
        return [base.x, base.z * sin(angle) - base.y * cos(angle), -base.y * sin(angle) - base.z * cos(angle)]
    }

    /// The spin, in radians a second, of a marble of `radius` rolling on the glass at `velocity`. One that
    /// moves only sideways is rolling along the bottom edge, which the physics turns by itself.
    static func glassRoll(velocity: SIMD2<Double>, radius: Double) -> SIMD2<Double> {
        [-velocity.y / radius, abs(velocity.y) > 0.5 ? velocity.x / radius : 0]
    }
}
