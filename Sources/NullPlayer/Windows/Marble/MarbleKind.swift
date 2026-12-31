import AppKit

/// What the windows turn into. Marbles and balloons share everything in this folder but what is here and their styles' looks.
enum MarbleKind: String {
    case marble, balloon

    var title: String { self == .marble ? "Marble" : "Balloon" }
    var dropTitle: String { self == .marble ? "Drop Marbles Now" : "Release Balloons Now" }
    var motionTitle: String { self == .marble ? "Tilt With This Mac" : "Tilt and Breezes From This Mac" }
    /// With ⇧⌘.
    var key: String { self == .marble ? "m" : "b" }
    /// The first is the default.
    var styles: [MarbleStyle] { MarbleStyle.allCases.filter { $0.kind == self } }

    var physics: BallPhysics {
        switch self {
        case .marble: BallPhysics(weight: 1, bounce: 0.93, damping: 0.05, angularDamping: 0.3, radiusScale: 1, rises: false)
        case .balloon: BallPhysics(weight: -0.12, bounce: 0.8, damping: 0.85, angularDamping: 0.9, radiusScale: 1.5, rises: true)
        }
    }
}

/// The helium setting: how fast the balloons rise, as a share of `BallPhysics.weight`. About 120, 370 and 900 points a second.
enum BalloonLift: String, CaseIterable {
    case slow, medium, fast

    var title: String { rawValue.capitalized }
    var scale: CGFloat {
        switch self {
        case .slow: 0.33
        case .medium: 1
        case .fast: 2.5
        }
    }
}

/// How full the balloons are, and so how high they float.
enum BalloonInflation: String, CaseIterable {
    case full, high, half, low, mixed

    var title: String { self == .mixed ? "Mixed Heights" : rawValue.capitalized }

    /// The height the balloon at `index` floats at, from 0 at the lowest it can be to 1 at the highest; nil goes all the way up.
    func height(of index: Int) -> Double? {
        switch self {
        case .full: nil
        case .high: 0.75
        case .half: 0.5
        case .low: 0.25
        // By the golden ratio, however many there are they are spread out.
        case .mixed: 0.2 + 0.7 * (Double(index) * 0.618 + 0.5).truncatingRemainder(dividingBy: 1)
        }
    }
}

struct BallPhysics {
    /// How strongly gravity pulls, a marble being 1. Below 0 it rises.
    let weight: CGFloat
    /// SceneKit multiplies the two surfaces' values: glass on glass keeps 0.86 of its speed, on the floor 0.56.
    let bounce: CGFloat
    /// The share of its speed the air takes in a second.
    let damping: CGFloat
    let angularDamping: CGFloat
    let radiusScale: CGFloat
    /// It rises in a room with depth, where it hangs string down and rights itself, and the air moves it. The others fall and tumble in the plane of the glass.
    let rises: Bool
}
