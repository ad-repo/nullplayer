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

    /// Keeps what hangs under and beside `window` attached after it changed size in place: every snap
    /// target docked below `oldDockingFrame` (`dockingFrame(of:)` before the change, taken with the insets
    /// then in effect) moves by however far the window's docking bottom edge moved, and every one docked to
    /// its right by however far its docking right edge moved. For a skin window that grows, shrinks, widens
    /// or narrows itself with its top-left held (a panel opening in an AIMP skin, a UI scale change, which
    /// scales its insets too; Himera's deck, 1261 ↔ 907 as its playlist key docks and undocks its playlist,
    /// with the Library Browser or the Art window snapped beside it). A child window (`updateDockedChildWindows`)
    /// is left out of the below set only where AppKit already carried it, its top now nearer the new bottom
    /// edge than the old: a resize that holds the top-left corner does not move it (an AIMP skin replacing the
    /// 96-pt placeholder deck left the window docked under it over the skin's deck, row 140).
    func carryWindowsDocked(_ window: NSWindow, fromDockingFrame oldDockingFrame: NSRect) {
        moveSnapTargets(movesOfWindowsDocked(window, fromDockingFrame: oldDockingFrame))
    }

    private func movesOfWindowsDocked(_ window: NSWindow, fromDockingFrame oldDockingFrame: NSRect) -> [(window: NSWindow, dx: CGFloat, dy: CGFloat)] {
        let newFrame = dockingFrame(of: window)
        let deltaX = newFrame.maxX - oldDockingFrame.maxX
        let deltaY = newFrame.minY - oldDockingFrame.minY
        let children = window.childWindows ?? []
        let carried = { (child: NSWindow) in
            Self.isCarried(top: self.dockingFrame(of: child).maxY, from: oldDockingFrame.minY, to: newFrame.minY)
        }
        let candidates = snapTargetWindows().filter { $0 !== window }
        // Both sets are worked out from the frames before either moves, so a window the one carry moves
        // is not tested again by the other.
        let below = deltaY == 0 ? [] : Self.windowsDocked(below: oldDockingFrame,
                                                          among: candidates.filter { !(children.contains($0) && carried($0)) },
                                                          threshold: dockThreshold, dockingFrame: dockingFrame(of:))
        let right = deltaX == 0 ? [] : Self.windowsDocked(rightOf: oldDockingFrame, among: candidates,
                                                          threshold: dockThreshold, dockingFrame: dockingFrame(of:))
        var moves = below.map { (window: $0, dx: CGFloat(0), dy: deltaY) }
        for win in right {
            if let i = moves.firstIndex(where: { $0.window === win }) { moves[i].dx = deltaX } else { moves.append((win, deltaX, 0)) }
        }
        return moves
    }

    /// What `carryWindowsDocked` would move, and how far, for a player all of whose edges can move with its window in place (a Plexamp
    /// shape): what is docked to its left and top follows too. Once they are there the player's child windows are to be those that touch
    /// it (`relinkDockedChildWindows`). One left a child without touching moves with the player and is still there to snap to, which
    /// holds a drag of the player in place.
    func movesOfWindowsDockedAllRound(_ window: NSWindow, fromDockingFrame old: NSRect) -> [(window: NSWindow, dx: CGFloat, dy: CGFloat)] {
        var moves = movesOfWindowsDocked(window, fromDockingFrame: old)
        let now = dockingFrame(of: window), candidates = snapTargetWindows().filter { $0 !== window }
        // One reached from two sides follows the right or the bottom one.
        func add(_ window: NSWindow, dx: CGFloat, dy: CGFloat) {
            guard let i = moves.firstIndex(where: { $0.window === window }) else { return moves.append((window, dx, dy)) }
            if moves[i].dx == 0 { moves[i].dx = dx }
            if moves[i].dy == 0 { moves[i].dy = dy }
        }
        for win in Self.windowsDocked(leftOf: old, among: candidates, threshold: dockThreshold, dockingFrame: dockingFrame(of:)) { add(win, dx: now.minX - old.minX, dy: 0) }
        for win in Self.windowsDocked(above: old, among: candidates, threshold: dockThreshold, dockingFrame: dockingFrame(of:)) { add(win, dx: 0, dy: now.maxY - old.maxY) }
        return moves
    }

    /// `windowsDocked(rightOf:)` and `(below:)` the other way: the same with the desktop turned half round.
    static func windowsDocked(leftOf frame: NSRect, among windows: [NSWindow], threshold: CGFloat, dockingFrame: (NSWindow) -> NSRect = \.frame) -> [NSWindow] {
        windowsDocked(rightOf: turned(frame), among: windows, threshold: threshold) { turned(dockingFrame($0)) }
    }
    static func windowsDocked(above frame: NSRect, among windows: [NSWindow], threshold: CGFloat, dockingFrame: (NSWindow) -> NSRect = \.frame) -> [NSWindow] {
        windowsDocked(below: turned(frame), among: windows, threshold: threshold) { turned(dockingFrame($0)) }
    }
    private static func turned(_ r: NSRect) -> NSRect { NSRect(x: -r.maxX, y: -r.maxY, width: r.width, height: r.height) }

    /// The visible windows among `windows` docked to the right of `frame`, directly or through one
    /// another: a window's left edge within `threshold` of the frame's right edge, the two overlapping
    /// vertically.
    static func windowsDocked(rightOf frame: NSRect, among windows: [NSWindow], threshold: CGFloat,
                              dockingFrame: (NSWindow) -> NSRect = \.frame) -> [NSWindow] {
        walkDocked(from: frame, among: windows, dockingFrame: dockingFrame) { reference, candidate in
            abs(candidate.minX - reference.maxX) <= threshold && candidate.minY < reference.maxY && candidate.maxY > reference.minY
        }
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
        moveSnapTargets(toMove.map { (window: $0, dx: CGFloat(0), dy: deltaY) })
    }

    /// Moves each window by its offset as a programmatic move: under `isSnappingWindow`, so it never starts
    /// a group drag, then one layout notification.
    func moveSnapTargets(_ moves: [(window: NSWindow, dx: CGFloat, dy: CGFloat)]) {
        guard !moves.isEmpty else { return }
        isSnappingWindow = true
        defer { isSnappingWindow = false }
        for move in moves {
            var moved = move.window.frame
            moved.origin.x += move.dx
            moved.origin.y += move.dy
            move.window.setFrame(moved, display: true, animate: false)
        }
        postLayoutChangeNotification()
    }

    /// The visible windows among `windows` docked below `frame`, directly or through one another, in
    /// the order a breadth-first walk reaches them: a window is docked below a frame when its top edge
    /// is within `threshold` of that frame's bottom edge and the two overlap horizontally. Each
    /// window's edges are `dockingFrame`'s (`dockingFrame(of:)` at run time).
    static func windowsDocked(below frame: NSRect, among windows: [NSWindow], threshold: CGFloat,
                              dockingFrame: (NSWindow) -> NSRect = \.frame) -> [NSWindow] {
        walkDocked(from: frame, among: windows, dockingFrame: dockingFrame) { reference, candidate in
            abs(candidate.maxY - reference.minY) <= threshold && candidate.minX < reference.maxX && candidate.maxX > reference.minX
        }
    }

    /// The breadth-first walk both `windowsDocked` share: from `frame`, each visible window in `windows` that
    /// `isAdjacent` to a frame already reached joins, and its frame is reached in turn.
    private static func walkDocked(from frame: NSRect, among windows: [NSWindow], dockingFrame: (NSWindow) -> NSRect,
                                   isAdjacent: (_ reference: NSRect, _ candidate: NSRect) -> Bool) -> [NSWindow] {
        var docked: [NSWindow] = []
        var frontier: [NSRect] = [frame]
        while !frontier.isEmpty {
            let reference = frontier.removeFirst()
            for win in windows where win.isVisible && !docked.contains(win) {
                let winFrame = dockingFrame(win)
                if isAdjacent(reference, winFrame) {
                    docked.append(win)
                    frontier.append(winFrame)
                }
            }
        }
        return docked
    }

    /// Whether other windows are docked under the player, for a side window to span.
    var centerStackHasMultipleWindows: Bool {
        guard let mainWindow = mainWindowController?.window else { return false }
        // Rolled-up Classic windows make a stack too short to be a side window's height.
        return !hasRolledUpWindow && verticalStackBounds().height > dockingFrame(of: mainWindow).height + 1
    }

    func rightDockedSideFrame(for window: NSWindow, width: CGFloat) -> NSRect? {
        guard let mainWindow = mainWindowController?.window else { return nil }
        let stackBounds = verticalStackBounds()
        guard stackBounds != .zero else { return nil }

        let clusterBounds = windowClusterBounds(excluding: window)
        let mainFrame = dockingFrame(of: mainWindow)
        let rightEdgeX = clusterBounds != .zero ? clusterBounds.maxX : mainFrame.maxX

        if centerStackHasMultipleWindows {
            return NSRect(x: rightEdgeX, y: stackBounds.minY, width: width, height: stackBounds.height)
        }

        // The room below a player low on the screen can be less than the window's minimum.
        let defaultHeight = max(defaultSideWindowHeight(mainFrame: mainFrame), window.minSize.height)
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

        if centerStackHasMultipleWindows {
            return NSRect(x: leftEdgeX - width, y: stackBounds.minY, width: width, height: stackBounds.height)
        }

        let defaultHeight = max(defaultSideWindowHeight(mainFrame: mainFrame), window.minSize.height)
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
