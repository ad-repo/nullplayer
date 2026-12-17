import AppKit

/// Content that insets the frame a window docks by (`WindowManager.dockingFrame(of:)`): the soft
/// shadow some skins draw outside their visible edges. A window whose content does not conform docks by its frame.
protocol DockingInsetProviding: AnyObject {
    /// How far each side of the window lies outside its docking frame, in window points.
    var dockingInsets: NSEdgeInsets { get }
}

/// The docking arithmetic, free of any window: a window frame less its insets, the frame that
/// fits a docking frame, and whether two docking frames touch.
struct DockingGeometry {
    /// How close two edges must be to dock, in points.
    let threshold: CGFloat

    /// `frame` less `insets` (screen coordinates, y up).
    static func dockingFrame(_ frame: NSRect, insets: NSEdgeInsets) -> NSRect {
        NSRect(x: frame.minX + insets.left, y: frame.minY + insets.bottom,
               width: frame.width - insets.left - insets.right, height: frame.height - insets.top - insets.bottom)
    }

    /// The window frame whose docking frame (`dockingFrame(_:insets:)`) is `docking`.
    static func windowFrame(forDockingFrame docking: NSRect, insets: NSEdgeInsets) -> NSRect {
        NSRect(x: docking.minX - insets.left, y: docking.minY - insets.bottom,
               width: docking.width + insets.left + insets.right, height: docking.height + insets.top + insets.bottom)
    }

    /// Whether two docking frames touch, side by side or stacked, within `threshold`.
    func framesAreDocked(_ frame1: NSRect, _ frame2: NSRect) -> Bool {
        // Check if windows are touching horizontally (side by side)
        let horizontallyAligned = (frame1.minY < frame2.maxY && frame1.maxY > frame2.minY)
        let hGap1 = abs(frame1.maxX - frame2.minX)
        let hGap2 = abs(frame1.minX - frame2.maxX)
        let touchingHorizontally = horizontallyAligned && (hGap1 <= threshold || hGap2 <= threshold)

        // Check if windows are touching vertically (stacked)
        let verticallyAligned = (frame1.minX < frame2.maxX && frame1.maxX > frame2.minX)
        let vGap1 = abs(frame1.maxY - frame2.minY)
        let vGap2 = abs(frame1.minY - frame2.maxY)
        let touchingVertically = verticallyAligned && (vGap1 <= threshold || vGap2 <= threshold)

        return touchingHorizontally || touchingVertically
    }
}
