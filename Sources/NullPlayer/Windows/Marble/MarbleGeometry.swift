import Foundation
import simd

enum MarbleSize: String, CaseIterable {
    case small, medium, large

    var title: String { rawValue.capitalized }
    var scale: CGFloat {
        switch self {
        case .small: 0.7
        case .medium: 1
        case .large: 1.7
        }
    }
}

/// Marble mode's arithmetic, in points in the overlay's space (origin bottom-left).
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

/// What keeps the windows from turning into marbles.
struct MarbleBlockers: OptionSet {
    let rawValue: Int
    /// Rules out a drop from the menu too.
    static let noWindows = MarbleBlockers(rawValue: 1 << 0)
    static let compact = MarbleBlockers(rawValue: 1 << 1)
    static let fullScreen = MarbleBlockers(rawValue: 1 << 2)
    static let modal = MarbleBlockers(rawValue: 1 << 3)
    static let hidden = MarbleBlockers(rawValue: 1 << 4)
    /// Rules out only the idle drop: someone is watching.
    static let videoPlaying = MarbleBlockers(rawValue: 1 << 5)

    var allowsManualDrop: Bool { subtracting(.videoPlaying).isEmpty }

    /// Whether the windows drop on their own: `minutes` is the setting, 0 for off.
    func allowsIdleDrop(idle: TimeInterval, minutes: Int) -> Bool {
        minutes > 0 && idle >= TimeInterval(minutes * 60) && isEmpty
    }
}
