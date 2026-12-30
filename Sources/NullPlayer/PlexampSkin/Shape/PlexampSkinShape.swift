import CoreGraphics
import Foundation

/// What a Plexamp skin's window is shaped like: the listener's choice for each skin (Skins ▸ Plexamp ▸ Shape).
enum PlexampSkinShape: String, CaseIterable {
    /// The skin fills one opaque, resizable window, as in Plexamp desktop.
    case boxed
    /// The skin's objects alone on the desktop: no backdrop, and a halo of it round them.
    case unboxed
    #if DEBUG
    /// The player as Boxed shows it, but through a shape's planes, meshes and clear window: what the machinery is tested with.
    case flat
    #endif

    var title: String {
        switch self {
        case .boxed: return "Boxed"
        case .unboxed: return "Unboxed"
        #if DEBUG
        case .flat: return "Flat (test)"
        #endif
        }
    }

    /// Clear room the window leaves on each side of the player, in window points, for what a shape puts past its edges.
    var room: CGFloat {
        switch self {
        case .boxed: return 0
        case .unboxed: return 32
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
        case .unboxed: return [flat(.player, isHalo: true, size), flat(.queue, isHalo: true, size), flat(.player, size), flat(.queue, size)]
        #if DEBUG
        case .flat: return PlexampPlane.Kind.allCases.map { flat($0, size) }
        #endif
        }
    }

    /// A plane where Boxed has it, inside the room.
    private func flat(_ plane: PlexampPlane.Kind, isHalo: Bool = false, _ size: CGSize) -> PlexampShapeMesh {
        PlexampShapeMesh(plane, isHalo: isHalo, player: size) { SIMD4(Float($0.x + room), Float($0.y + room), 0, 1) }
    }

    /// The skins that are one picture from edge to edge, by name: with no backdrop to part from they have no objects.
    private static let unsplit: Set<String> = ["Bleeding Edge", "Splat"]

    /// Whether the shape makes anything of a skin.
    func suits(_ skin: String) -> Bool { self != .unboxed || !Self.unsplit.contains(skin) }

    // MARK: - Each skin's choice

    private static func key(_ skin: String) -> String { "plexampSkinShape." + skin }

    static func chosen(for skin: String, in defaults: UserDefaults = .standard) -> PlexampSkinShape {
        defaults.string(forKey: key(skin)).flatMap(PlexampSkinShape.init) ?? .boxed
    }

    func choose(for skin: String, in defaults: UserDefaults = .standard) {
        if self == .boxed { defaults.removeObject(forKey: Self.key(skin)) } else { defaults.set(rawValue, forKey: Self.key(skin)) }
    }
}
