import AppKit

/// The docking group of `WindowManager`: the frames windows dock by, the windows docked below one, and the
/// side windows that dock to the centre stack. The pure arithmetic is `DockingGeometry`.
extension WindowManager {
    /// After a center-stack window is hidden, slide up any visible sub-windows that
    /// were docked below it (directly or transitively). Only windows within
    /// `dockThreshold` of the closing window's bottom edge are moved.
    func slideUpWindowsBelow(closingFrame: NSRect) {
        shiftWindowsDocked(below: closingFrame, among: centerStackSubWindows, by: closingFrame.height)
    }

    /// Keeps what hangs under `window` attached after it changed size in place: every snap target
    /// docked below `oldDockingFrame` (`dockingFrame(of:)` before the change, taken with the insets
    /// then in effect) moves by however far the window's docking bottom edge moved. For a skin window
    /// that grows or shrinks itself with its top-left held (a panel opening in an AIMP skin, a UI
    /// scale change, which scales its insets too). A child window (`updateDockedChildWindows`) is left
    /// out only where AppKit already carried it, its top now nearer the new bottom edge than the old:
    /// a resize that holds the top-left corner does not move it (an AIMP skin replacing the 96-pt
    /// placeholder deck left the window docked under it over the skin's deck, row 140).
    func carryWindowsDockedBelow(_ window: NSWindow, fromDockingFrame oldDockingFrame: NSRect) {
        let newBottom = dockingFrame(of: window).minY
        let deltaY = newBottom - oldDockingFrame.minY
        guard deltaY != 0 else { return }
        let children = window.childWindows ?? []
        let carried = { (child: NSWindow) in
            Self.isCarried(top: self.dockingFrame(of: child).maxY, from: oldDockingFrame.minY, to: newBottom)
        }
        shiftWindowsDocked(below: oldDockingFrame,
                           among: snapTargetWindows().filter { $0 !== window && !(children.contains($0) && carried($0)) },
                           by: deltaY)
    }

    /// Keeps what is docked to the right of `window` attached after its width changed in place: every
    /// snap target docked to the right of `oldDockingFrame` (directly or through one another) moves by
    /// however far the window's docking right edge moved. For a skin window that widens and narrows
    /// itself with its top-left held: Himera's deck, 1261 ↔ 907 as its playlist key docks and undocks
    /// its playlist, with the Library Browser or the Art window snapped beside it.
    func carryWindowsDockedRight(_ window: NSWindow, fromDockingFrame oldDockingFrame: NSRect) {
        let deltaX = dockingFrame(of: window).maxX - oldDockingFrame.maxX
        guard deltaX != 0 else { return }
        let toMove = Self.windowsDocked(rightOf: oldDockingFrame, among: snapTargetWindows().filter { $0 !== window },
                                        threshold: dockThreshold, dockingFrame: dockingFrame(of:))
        guard !toMove.isEmpty else { return }
        isSnappingWindow = true
        defer { isSnappingWindow = false }
        for win in toMove {
            var moved = win.frame
            moved.origin.x += deltaX
            win.setFrame(moved, display: true, animate: false)
        }
        postLayoutChangeNotification()
    }

    /// The visible windows among `windows` docked to the right of `frame`, directly or through one
    /// another: a window's left edge within `threshold` of the frame's right edge, the two overlapping
    /// vertically (`windowsDocked(below:)`'s walk, turned on its side).
    static func windowsDocked(rightOf frame: NSRect, among windows: [NSWindow], threshold: CGFloat,
                              dockingFrame: (NSWindow) -> NSRect = \.frame) -> [NSWindow] {
        var docked: [NSWindow] = []
        var frontier: [NSRect] = [frame]
        while !frontier.isEmpty {
            let reference = frontier.removeFirst()
            for win in windows where win.isVisible && !docked.contains(win) {
                let winFrame = dockingFrame(win)
                let gap = abs(winFrame.minX - reference.maxX)
                let vertOverlap = winFrame.minY < reference.maxY && winFrame.maxY > reference.minY
                if gap <= threshold && vertOverlap {
                    docked.append(win)
                    frontier.append(winFrame)
                }
            }
        }
        return docked
    }

    /// Whether a window whose top edge is at `top` already follows a bottom edge that moved from
    /// `oldBottom` to `newBottom`: nearer the new edge than the old.
    static func isCarried(top: CGFloat, from oldBottom: CGFloat, to newBottom: CGFloat) -> Bool {
        abs(top - newBottom) < abs(top - oldBottom)
    }

    /// Moves the windows of `candidates` docked below `frame` (directly or transitively, within
    /// `dockThreshold`) by `deltaY`, positive up: a programmatic move, so it runs under `isSnappingWindow` and
    /// never starts a group drag.
    func shiftWindowsDocked(below frame: NSRect, among candidates: [NSWindow], by deltaY: CGFloat) {
        let toMove = Self.windowsDocked(below: frame, among: candidates, threshold: dockThreshold, dockingFrame: dockingFrame(of:))
        guard !toMove.isEmpty else { return }

        isSnappingWindow = true
        defer { isSnappingWindow = false }

        for win in toMove {
            var moved = win.frame
            moved.origin.y += deltaY
            win.setFrame(moved, display: true, animate: false)
        }

        postLayoutChangeNotification()
    }

    /// The visible windows among `windows` docked below `frame`, directly or through one another, in
    /// the order a breadth-first walk reaches them: a window is docked below a frame when its top edge
    /// is within `threshold` of that frame's bottom edge and the two overlap horizontally. Each
    /// window's edges are `dockingFrame`'s (`dockingFrame(of:)` at run time).
    static func windowsDocked(below frame: NSRect, among windows: [NSWindow], threshold: CGFloat,
                              dockingFrame: (NSWindow) -> NSRect = \.frame) -> [NSWindow] {
        var docked: [NSWindow] = []
        var frontier: [NSRect] = [frame]

        while !frontier.isEmpty {
            let referenceFrame = frontier.removeFirst()
            for win in windows {
                guard win.isVisible, !docked.contains(win) else { continue }
                // win's top (maxY) should be near referenceFrame's bottom (minY)
                let winFrame = dockingFrame(win)
                let vertGap = abs(winFrame.maxY - referenceFrame.minY)
                let horizOverlap = winFrame.minX < referenceFrame.maxX && winFrame.maxX > referenceFrame.minX
                if vertGap <= threshold && horizOverlap {
                    docked.append(win)
                    frontier.append(winFrame)
                }
            }
        }

        return docked
    }

    func rightDockedSideFrame(for window: NSWindow, width: CGFloat) -> NSRect? {
        guard let mainWindow = mainWindowController?.window else { return nil }
        let stackBounds = verticalStackBounds()
        guard stackBounds != .zero else { return nil }

        let clusterBounds = windowClusterBounds(excluding: window)
        let mainFrame = dockingFrame(of: mainWindow)
        let rightEdgeX = clusterBounds != .zero ? clusterBounds.maxX : mainFrame.maxX
        let mainActualHeight = mainFrame.height
        let stackHasMultipleWindows = stackBounds.height > mainActualHeight + 1

        if stackHasMultipleWindows {
            return NSRect(x: rightEdgeX, y: stackBounds.minY, width: width, height: stackBounds.height)
        }

        let defaultHeight = defaultSideWindowHeight(mainFrame: mainFrame)
        return NSRect(
            x: rightEdgeX,
            y: mainFrame.maxY - defaultHeight,
            width: width,
            height: defaultHeight
        )
    }

    func leftDockedSideFrame(for window: NSWindow, width: CGFloat) -> NSRect? {
        guard let mainWindow = mainWindowController?.window else { return nil }
        let stackBounds = verticalStackBounds()
        guard stackBounds != .zero else { return nil }

        let clusterBounds = windowClusterBounds(excluding: window)
        let mainFrame = dockingFrame(of: mainWindow)
        let leftEdgeX = clusterBounds != .zero ? clusterBounds.minX : mainFrame.minX
        let mainActualHeight = mainFrame.height
        let stackHasMultipleWindows = stackBounds.height > mainActualHeight + 1

        if stackHasMultipleWindows {
            return NSRect(x: leftEdgeX - width, y: stackBounds.minY, width: width, height: stackBounds.height)
        }

        let defaultHeight = defaultSideWindowHeight(mainFrame: mainFrame)
        return NSRect(
            x: leftEdgeX - width,
            y: mainFrame.maxY - defaultHeight,
            width: width,
            height: defaultHeight
        )
    }

    func sideFrameIsRightDockedToCurrentStack(_ frame: NSRect) -> Bool {
        let stackBounds = verticalStackBounds()
        guard stackBounds != .zero else { return false }
        let touchesRightEdge = abs(frame.minX - stackBounds.maxX) <= dockThreshold
        let overlapsStackVertically = frame.minY < stackBounds.maxY && frame.maxY > stackBounds.minY
        return touchesRightEdge && overlapsStackVertically
    }

    func sideFrameIsLeftDockedToCurrentStack(_ frame: NSRect) -> Bool {
        let stackBounds = verticalStackBounds()
        guard stackBounds != .zero else { return false }
        let touchesLeftEdge = abs(frame.maxX - stackBounds.minX) <= dockThreshold
        let overlapsStackVertically = frame.minY < stackBounds.maxY && frame.maxY > stackBounds.minY
        return touchesLeftEdge && overlapsStackVertically
    }

    /// The frame `window` docks and snaps by: an AIMP skin window's (the deck's or a form's) visible
    /// edges, inside the soft shadow some skins draw around their frame, so two of them dock with
    /// their frame lines touching and snap to a screen edge with the margin past it, as AIMP does;
    /// every other window's own frame.
    func dockingFrame(of window: NSWindow) -> NSRect {
        DockingGeometry.dockingFrame(window.frame, insets: dockingInsets(of: window))
    }

    /// How far each side of `window` lies outside its docking frame: zero for every window but an
    /// AIMP skin's (`DockingInsetProviding`, in a family that `hasDockingInsets`).
    func dockingInsets(of window: NSWindow) -> NSEdgeInsets {
        guard uiMode.controllerFamily.hasDockingInsets else { return NSEdgeInsets() }
        return (window.contentView as? DockingInsetProviding)?.dockingInsets ?? NSEdgeInsets()
    }

    /// Check if two windows are docked (touching edges)
    func areWindowsDocked(_ window1: NSWindow, _ window2: NSWindow) -> Bool {
        DockingGeometry(threshold: dockThreshold).framesAreDocked(dockingFrame(of: window1), dockingFrame(of: window2))
    }
}
