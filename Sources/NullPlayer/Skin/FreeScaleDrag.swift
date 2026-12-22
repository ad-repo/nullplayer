import AppKit

/// A drag that scales the player freely: the classic main window's resize grip, an Audion
/// face's grip, or ⌥-dragging a face. The window's top-left stays put and its bottom-right follows
/// the mouse, keeping the player's aspect; every change goes through
/// `WindowManager.setFreeUIScale`, as a UI Size change would.
struct FreeScaleDrag {
    /// The scale, mouse location (screen) and window frame the drag started from.
    let scale: CGFloat
    let mouse: NSPoint
    let frame: NSRect

    init(window: NSWindow) {
        scale = WindowManager.shared.classicScaleMultiplier
        mouse = NSEvent.mouseLocation
        frame = window.frame
    }

    static var cursor: NSCursor {
        if #available(macOS 15.0, *) {
            return NSCursor.frameResize(position: .bottomRight, directions: .all)
        }
        return .crosshair
    }

    /// The scale for the mouse at `location` (screen); snaps to a UI Size level within 2% of it.
    func scale(at location: NSPoint) -> CGFloat {
        guard frame.width > 0, frame.height > 0 else { return scale }
        let width = frame.width + (location.x - mouse.x)
        let height = frame.height + (mouse.y - location.y)
        let target = scale * max(width / frame.width, height / frame.height)
        if let level = UIScaleLevel.allCases.first(where: { abs($0.scaleFactor - target) <= $0.scaleFactor * 0.02 }) {
            return level.scaleFactor
        }
        return target
    }

    /// Follows the mouse during the drag.
    func update() {
        WindowManager.shared.setFreeUIScale(scale(at: NSEvent.mouseLocation))
        Self.cursor.set()
    }

    /// Ends the drag: one ending on a UI Size level (it snaps there) becomes that level.
    func finish() {
        let target = scale(at: NSEvent.mouseLocation)
        let wm = WindowManager.shared
        if let level = UIScaleLevel.allCases.first(where: { $0.scaleFactor == target }) {
            wm.setFreeUIScale(target)
            wm.selectUIScaleLevel(level)
        } else {
            wm.setFreeUIScale(target, settle: true)
        }
    }
}
