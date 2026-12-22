import AppKit

/// A drag that scales the player freely: the classic main window's resize grip, an Audion
/// face's grip, or ⌥-dragging a face. The window's top-left stays put and its bottom-right follows
/// the mouse, keeping the player's aspect; every change goes through
/// `WindowManager.setFreeUIScale`, and a drag ending on a UI Size level sets that level.
struct FreeScaleDrag {
    /// Where the drag puts the player: a UI Size level it snapped to, or a scale between them.
    enum Target: Equatable {
        case level(UIScaleLevel)
        case free(CGFloat)

        var scale: CGFloat {
            switch self {
            case .level(let level): return level.scaleFactor
            case .free(let scale): return scale
            }
        }
    }

    /// The grip's side, in skin (or face) pixels, at the player's bottom-right.
    static let gripSize: CGFloat = 10

    static var cursor: NSCursor {
        if #available(macOS 15.0, *) {
            return NSCursor.frameResize(position: .bottomRight, directions: .all)
        }
        return .crosshair
    }

    /// The scale, mouse location (screen) and window frame the drag started from, and the family
    /// whose UI Size levels it snaps to.
    let scale: CGFloat
    let mouse: NSPoint
    let frame: NSRect
    let family: PlayerUIControllerFamily

    init(scale: CGFloat, mouse: NSPoint, frame: NSRect, family: PlayerUIControllerFamily) {
        self.scale = scale
        self.mouse = mouse
        self.frame = frame
        self.family = family
    }

    init(window: NSWindow) {
        let wm = WindowManager.shared
        self.init(scale: wm.classicScaleMultiplier, mouse: NSEvent.mouseLocation, frame: window.frame,
                  family: wm.uiMode.controllerFamily)
    }

    /// Where the mouse at `location` (screen) puts the player, within the family's UI Size range;
    /// within 2% of a level the family offers, that level.
    func target(at location: NSPoint) -> Target {
        guard frame.width > 0, frame.height > 0 else { return .free(scale) }
        let width = frame.width + (location.x - mouse.x)
        let height = frame.height + (mouse.y - location.y)
        let range = UIScaleLevel.scaleRange(for: family)
        let factor = min(max(scale * max(width / frame.width, height / frame.height), range.lowerBound),
                         range.upperBound)
        return UIScaleLevel.snapped(factor, in: family).map(Target.level) ?? .free(factor)
    }

    /// Follows the mouse during the drag.
    func update() {
        WindowManager.shared.setFreeUIScale(target(at: NSEvent.mouseLocation).scale)
        Self.cursor.set()
    }

    /// Ends the drag: on a level it becomes that level, else the free scale settles on screen.
    func finish() {
        let wm = WindowManager.shared
        switch target(at: NSEvent.mouseLocation) {
        case .level(let level): wm.uiScaleLevel = level
        case .free(let scale): wm.setFreeUIScale(scale, settle: true)
        }
    }
}
