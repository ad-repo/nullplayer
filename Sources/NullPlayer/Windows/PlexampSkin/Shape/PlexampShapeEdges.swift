import AppKit
import IOSurface

/// The edges a shaped player is seen to have, which it docks, snaps and stops at the menu bar by: its window's are clear room.
extension PlexampSkinMainView {
    /// How far each side of the window lies outside what is seen; until that is known, outside the player.
    var dockingInsets: NSEdgeInsets {
        let room = windowRoom, inside = seenInside
        return NSEdgeInsets(top: room.top + inside.top, left: room.left + inside.left, bottom: room.bottom + inside.bottom, right: room.right + inside.right)
    }

    /// Reads them off the picture on screen, if that is of the window as it is. Only after the listener changed something,
    /// not with the track: the windows docked to the player follow its edges.
    func takeEdges() {
        readOutline = nil
        // Another skin in the same pose: the window is fitted again a tick on (`fitWindow`), and has its room until then.
        unfitWindow()
        // The song's outline stands out from the player's own edges, here and there and ever less: docked by it, a window would
        // have a gap to the rest of it.
        if shape == .songShaped {
            areEdgesStale = false
            seenInside = NSEdgeInsets()
            onEdges?()
            return
        }
        // One on its way somewhere has no edges yet.
        guard isShapeStill, let surface = shownSurface, let seen = Self.seen(in: surface) else { return }
        areEdgesStale = false
        placeShapeControls()
        let point = CGFloat(surface.width) / bounds.width, room = shapeRoom
        seenInside = NSEdgeInsets(top: (seen.minY / point).rounded() - room.top, left: (seen.minX / point).rounded() - room.left,
                                  bottom: ((CGFloat(surface.height) - seen.maxY) / point).rounded() - room.bottom,
                                  right: ((CGFloat(surface.width) - seen.maxX) / point).rounded() - room.right)
        onEdges?()
    }

    /// The box round a picture's pixels that are more there than not, in pixels from the top left: no shadow is, and little of a halo.
    static func seen(in surface: IOSurface) -> CGRect? {
        surface.lock(options: .readOnly, seed: nil)
        defer { surface.unlock(options: .readOnly, seed: nil) }
        let bytes = surface.baseAddress.assumingMemoryBound(to: UInt8.self), width = surface.width, stride = surface.bytesPerRow
        func isSeen(_ x: Int, _ y: Int) -> Bool { bytes[y * stride + x * 4 + 3] > 127 }
        func hasSeen(_ y: Int) -> Bool { (0..<width).contains { isSeen($0, y) } }
        guard let top = (0..<surface.height).first(where: hasSeen), let bottom = (top..<surface.height).last(where: hasSeen) else { return nil }
        var left = width, right = 0
        for y in top...bottom {
            if let x = (0..<left).first(where: { isSeen($0, y) }) { left = x }
            if let x = (right..<width).last(where: { isSeen($0, y) }) { right = x + 1 }
        }
        return CGRect(x: left, y: top, width: right - left, height: bottom - top + 1)
    }
}
