import CoreGraphics
import Foundation

/// What a Plexamp skin's window is shaped like: the listener's choice for each skin (Skins ▸ Plexamp ▸ Shape).
enum PlexampSkinShape: String, CaseIterable {
    /// The skin fills one opaque, resizable window, as in Plexamp desktop.
    case boxed
    #if DEBUG
    /// The player as Boxed shows it, but through a shape's planes, meshes and clear window: what the machinery is tested with.
    case flat
    #endif

    var title: String {
        switch self {
        case .boxed: return "Boxed"
        #if DEBUG
        case .flat: return "Flat (test)"
        #endif
        }
    }

    /// Clear room the window leaves on each side of the player, in window points, for what a shape puts past its edges.
    var room: CGFloat {
        switch self {
        case .boxed: return 0
        #if DEBUG
        case .flat: return 40
        #endif
        }
    }

    /// Where the shape puts a player of `size`, back to front, in the points of its window (the player and its `room`).
    /// None for Boxed, whose picture is the window's.
    func meshes(player size: CGSize) -> [PlexampShapeMesh] {
        switch self {
        case .boxed: return []
        #if DEBUG
        case .flat:
            return PlexampPlane.Kind.allCases.map { kind in
                PlexampShapeMesh(kind, player: size) { SIMD4(Float($0.x + room), Float($0.y + room), 0, 1) }
            }
        #endif
        }
    }

    // MARK: - Each skin's choice

    private static func key(_ skin: String) -> String { "plexampSkinShape." + skin }

    static func chosen(for skin: String, in defaults: UserDefaults = .standard) -> PlexampSkinShape {
        defaults.string(forKey: key(skin)).flatMap(PlexampSkinShape.init) ?? .boxed
    }

    func choose(for skin: String, in defaults: UserDefaults = .standard) {
        if self == .boxed { defaults.removeObject(forKey: Self.key(skin)) } else { defaults.set(rawValue, forKey: Self.key(skin)) }
    }
}
