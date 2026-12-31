import AppKit
import IOSurface

/// A shaped player is sized by its own edges and corners, as a window is by its: those of what is seen, not the clear window's.
extension PlexampSkinMainView {
    /// Which sides a drag moves: x -1 the left and 1 the right, y -1 the top and 1 the bottom.
    struct Sides: Equatable { var x = 0, y = 0 }

    /// The sides a press here takes hold of. A control or the shape's own part (the page that folds) keeps the press, but
    /// not at a corner. A seek keeps it anywhere: most of a round outline is a corner.
    func sides(under event: NSEvent) -> Sides? {
        guard shape != .boxed, !isShapeTurning, !shapeSeeks(event), pictureSize == bounds.size, let surface = shownSurface,
              let sides = Self.sides(at: convert(event.locationInWindow, from: nil), on: surface, view: bounds.size) else { return nil }
        return sides.x != 0 && sides.y != 0 || !shapeGrabs(event) && hit(viewPoint(event)) == nil ? sides : nil
    }

    /// The outer edges of what a picture shows that a point on it lies at: within 6 points of one, or 18 of two.
    static func sides(at point: CGPoint, on surface: IOSurface, view: CGSize) -> Sides? {
        surface.lock(options: .readOnly, seed: nil)
        defer { surface.unlock(options: .readOnly, seed: nil) }
        let bytes = surface.baseAddress.assumingMemoryBound(to: UInt8.self), ratio = CGFloat(surface.width) / view.width
        func isSeen(_ x: CGFloat, _ y: CGFloat) -> Bool {
            let x = Int(x * ratio), y = Int(y * ratio)
            return x >= 0 && y >= 0 && x < surface.width && y < surface.height && bytes[y * surface.bytesPerRow + x * 4 + 3] > 127
        }
        guard isSeen(point.x, point.y) else { return nil }
        /// Nothing is seen that way from `reach` on.
        func ends(_ dx: CGFloat, _ dy: CGFloat, _ reach: CGFloat) -> Bool {
            !stride(from: reach, to: max(view.width, view.height), by: 1).contains { isSeen(point.x + dx * $0, point.y + dy * $0) }
        }
        func sides(within reach: CGFloat) -> Sides {
            Sides(x: ends(1, 0, reach) ? 1 : ends(-1, 0, reach) ? -1 : 0, y: ends(0, 1, reach) ? 1 : ends(0, -1, reach) ? -1 : 0)
        }
        let corner = sides(within: 18)
        if corner.x != 0, corner.y != 0 { return corner }
        let edge = sides(within: 6)
        return edge == Sides() ? nil : edge
    }

    /// Follows the pointer until it lets go.
    func resize(by sides: Sides, from event: NSEvent) {
        guard let window else { return }
        // Where it was pressed: the pointer may be on its way since.
        let start = window.convertPoint(toScreen: event.locationInWindow)
        shapeControls.hide()
        isDraggingCorner = true
        defer { isDraggingCorner = false }
        let player = DockingGeometry.dockingFrame(window.frame, insets: windowRoom), inside = seenInside, isHalved = shape.isHalved
        while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            let now = NSEvent.mouseLocation
            // A click alone sizes nothing.
            if now != start || next.type == .leftMouseDragged {
                onResize?(Self.resized(player, seenInside: inside, by: sides, CGSize(width: now.x - start.x, height: now.y - start.y), keepsProportions: isHalved))
            }
            if next.type == .leftMouseUp { break }
        }
    }

    /// `player` with the seen edges of `sides` moved by a drag, and those across from them where they are. On the screen, y up.
    static func resized(_ player: NSRect, seenInside inside: NSEdgeInsets, by sides: Sides, _ drag: CGSize, keepsProportions: Bool) -> NSRect {
        let least = PlexampSkinMainWindowController.minimumSize
        let seen = CGSize(width: max(1, player.width - inside.left - inside.right), height: max(1, player.height - inside.top - inside.bottom))
        var x = 1 + CGFloat(sides.x) * drag.width / seen.width, y = 1 - CGFloat(sides.y) * drag.height / seen.height
        if keepsProportions {
            let both = max(abs(x - 1) > abs(y - 1) ? x : y, least.width / player.width, least.height / player.height)
            (x, y) = (both, both)
        }
        let size = CGSize(width: max(least.width, (player.width * x).rounded()), height: max(least.height, (player.height * y).rounded()))
        // How far across and down the player the point is that stays.
        func still(_ side: Int, _ near: CGFloat, _ seen: CGFloat) -> CGFloat { near + seen * CGFloat(1 - side) / 2 }
        let across = still(sides.x, inside.left, seen.width) / player.width, down = still(sides.y, inside.top, seen.height) / player.height
        let top = player.maxY - down * (player.height - size.height)
        return NSRect(x: (player.minX + across * (player.width - size.width)).rounded(), y: (top - size.height).rounded(), width: size.width, height: size.height)
    }

    func cursor(for sides: Sides) -> NSCursor {
        guard #available(macOS 15.0, *) else { return sides.x == 0 ? .resizeUpDown : sides.y == 0 ? .resizeLeftRight : .crosshair }
        let position: NSCursor.FrameResizePosition
        switch (sides.x, sides.y) {
        case (-1, -1): position = .topLeft
        case (1, -1): position = .topRight
        case (-1, 1): position = .bottomLeft
        case (1, 1): position = .bottomRight
        case (-1, _): position = .left
        case (1, _): position = .right
        case (_, -1): position = .top
        default: position = .bottom
        }
        return .frameResize(position: position, directions: .all)
    }
}
