import CoreGraphics
import Foundation

/// What a Plexamp skin's window is shaped like: the listener's choice (Skins ▸ Plexamp ▸ Shape).
enum PlexampSkinShape: String, CaseIterable {
    /// The skin fills one opaque, resizable window, as in Plexamp desktop.
    case boxed
    /// The skin's objects alone on the desktop: no backdrop, and a halo of it round them.
    case unboxed
    /// Inside an outline that is the track's loudness (`PlexampSongRing`).
    case songShaped
    /// A slab with the queue on its back (`PlexampSolid`).
    case solid
    /// A record's sleeve that opens and shuts (`PlexampGatefold`).
    case gatefold
    /// Its layers cut out in front of a board, turned by hand (`PlexampDiorama`).
    case diorama
    /// Cut into pieces, each left where it is dragged (`PlexampScatter`).
    case scatter
    #if DEBUG
    /// The player as Boxed shows it, but through a shape's planes, meshes and clear window: what the machinery is tested with.
    case flat
    #endif

    var title: String {
        switch self {
        case .boxed: return "Boxed"
        case .unboxed: return "Unboxed"
        case .songShaped: return "Song-shaped"
        case .solid: return "Solid"
        case .gatefold: return "Gatefold"
        case .diorama: return "Diorama"
        case .scatter: return "Scatter"
        #if DEBUG
        case .flat: return "Flat (test)"
        #endif
        }
    }

    /// Clear room the window leaves on each side of the player, in window points, for what a shape puts past its edges.
    /// Scatter's is only its least (`PlexampScatter.margins`).
    var room: CGFloat {
        switch self {
        case .boxed: return 0
        case .unboxed: return 32
        case .songShaped: return PlexampSongRing.room
        case .solid: return PlexampSolid.room
        case .gatefold: return PlexampGatefold.room
        case .diorama: return PlexampDiorama.room
        case .scatter: return PlexampScatter.room
        #if DEBUG
        case .flat: return 40
        #endif
        }
    }

    /// Whether a plain drag is the shape's own (it turns, folds or moves a piece), so ⌘-drag moves the window, as for the cube.
    var takesDrags: Bool { isHalved || self == .diorama || self == .scatter }

    /// Whether the flat player is two halves side by side, the player and its queue, each to go on a face of its own.
    var isHalved: Bool { self == .solid || self == .gatefold }

    /// The part of a player of `size` the shape's body is in the middle of: what the window's controls go round.
    func body(player size: CGSize, aspect: Double = PlexampSkin.plainAspect) -> CGSize {
        switch self {
        case .solid: return PlexampSolid.body(size, aspect: aspect)
        case .gatefold: return PlexampGatefold.body(size)
        default: return size
        }
    }

    /// The size the skin is laid out at, for a player of `size` in the window.
    func flat(player size: CGSize, aspect: Double = PlexampSkin.plainAspect) -> CGSize {
        let body = body(player: size, aspect: aspect)
        return self == .solid ? CGSize(width: body.width * 2, height: body.height) : body
    }

    /// Where the shape puts a player of `size`, back to front, in the points of its window (the player and its `room`).
    /// None for Boxed, whose picture is the window's. A shape that moves (`motion`) as it is at rest.
    func meshes(player size: CGSize) -> [PlexampShapeMesh] {
        switch self {
        case .boxed: return []
        case .unboxed: return [flat(.player, size, .halo), flat(.queue, size, .halo), flat(.player, size), flat(.queue, size)]
        case .songShaped, .solid, .gatefold, .diorama, .scatter: return motion()?.meshes(player: size, .init()) ?? []
        #if DEBUG
        case .flat: return [PlexampPlane.Kind.backdrop, .player, .queue].map { flat($0, size) }
        #endif
        }
    }

    /// What moves the shape's meshes from frame to frame, one for each window that wears it; nil for one that stands still.
    func motion() -> PlexampShapeMotion? {
        switch self {
        case .songShaped: return PlexampSongRing()
        case .solid: return PlexampSolid()
        case .gatefold: return PlexampGatefold()
        case .diorama: return PlexampDiorama()
        case .scatter: return PlexampScatter()
        default: return nil
        }
    }

    /// Whether its window is no bigger than what is seen while it is still (`PlexampSkinMainView.fitWindow`).
    var fitsWindow: Bool { self == .gatefold || self == .diorama }

    /// Whether its shadow is among its meshes, in place of the window's.
    var drawsShadow: Bool { self == .scatter }

    /// How often the outline is to be taken again for the shadow; nil for one that changes only with the window's size, or as
    /// the shape moves, which hides the shadow until it is still (`PlexampSkinMainView.settle`): one taken now and then trails behind.
    var outlineInterval: TimeInterval? {
        switch self {
        case .unboxed, .songShaped: return 1
        default: return nil
        }
    }

    /// A plane where Boxed has it, inside the room.
    private func flat(_ plane: PlexampPlane.Kind, _ size: CGSize, _ paint: PlexampShapeMesh.Paint = .plane) -> PlexampShapeMesh {
        PlexampShapeMesh(plane, paint, player: size) { SIMD4(Float($0.x + room), Float($0.y + room), 0, 1) }
    }

    /// The skins that are one picture from edge to edge, by name: with no backdrop to part from they have no objects.
    private static let unsplit: Set<String> = ["Bleeding Edge", "Splat"]

    /// Whether the shape makes anything of a skin.
    func suits(_ skin: String) -> Bool { !needsObjects || !Self.unsplit.contains(skin) }
    private var needsObjects: Bool { self == .unboxed || self == .diorama }

    /// The shape `step` places on in the menu among those that suit a skin, round to the first again.
    func neighbour(_ step: Int, for skin: String) -> PlexampSkinShape {
        var shapes = Self.allCases.filter { $0.suits(skin) }
        #if DEBUG
        shapes.removeAll { $0 == .flat && self != .flat }
        #endif
        let at = shapes.firstIndex(of: self) ?? 0
        return shapes[(at + step + shapes.count) % shapes.count]
    }

    // MARK: - The side it was left on

    private var turnedKey: String { "plexampShapeTurned." + rawValue }

    /// `motion()` as it was left: the sleeve shut, the slab on its back, the pieces together.
    func motionAsLeft(player size: CGSize, in defaults: UserDefaults = .standard) -> PlexampShapeMotion? {
        guard let motion = motion() else { return nil }
        (motion as? PlexampScatter)?.isUnboxed = defaults.bool(forKey: PlexampScatter.unboxedKey)
        if defaults.bool(forKey: turnedKey), !motion.isTurnedOver {
            motion.turnOver()
            // There at once, not on its way.
            _ = motion.meshes(player: size, PlexampShapeMoment(isStill: true))
        }
        return motion
    }

    func keepSide(of motion: PlexampShapeMotion, in defaults: UserDefaults = .standard) {
        if motion.turnTitle != nil { defaults.set(motion.isTurnedOver, forKey: turnedKey) }
    }

    // MARK: - The listener's choice

    /// One shape for every skin, unless `isPerSkin`: then a skin's own, and the shared one until it has one.
    private static let sharedKey = "plexampSkinShape", perSkinKey = "plexampSkinShapePerSkin"
    private static func key(_ skin: String) -> String { sharedKey + "." + skin }

    static func isPerSkin(in defaults: UserDefaults = .standard) -> Bool { defaults.bool(forKey: perSkinKey) }

    /// The shape a skin wears: Boxed where the chosen one makes nothing of it.
    static func chosen(for skin: String, in defaults: UserDefaults = .standard) -> PlexampSkinShape {
        let shape = stored(for: skin, in: defaults)
        return shape.suits(skin) ? shape : .boxed
    }

    private static func stored(for skin: String, in defaults: UserDefaults) -> PlexampSkinShape {
        let own = isPerSkin(in: defaults) ? defaults.string(forKey: key(skin)) : nil
        return (own ?? defaults.string(forKey: sharedKey)).flatMap(PlexampSkinShape.init) ?? .boxed
    }

    func choose(for skin: String, in defaults: UserDefaults = .standard) {
        defaults.set(rawValue, forKey: Self.isPerSkin(in: defaults) ? Self.key(skin) : Self.sharedKey)
    }

    /// Turns one shape for every skin on or off. The worn skin keeps the shape it has either way.
    static func setPerSkin(_ isPerSkin: Bool, wearing skin: String, in defaults: UserDefaults = .standard) {
        let shape = stored(for: skin, in: defaults)
        defaults.set(isPerSkin, forKey: perSkinKey)
        shape.choose(for: skin, in: defaults)
    }
}
