import AppKit
import IOSurface

/// The Plexamp player in a shape (`PlexampSkinShape`): how a point of its window becomes one of the flat player, which
/// everything else in this view works in, and back. In Boxed the two are one.
extension PlexampSkinMainView {
    /// The clear room round the player, which its window has more than it.
    var shapeRoom: NSEdgeInsets { NSEdgeInsets(top: margins.top, left: margins.left, bottom: margins.bottom, right: margins.right) }
    /// What the window has of it: less than none where the player's view reaches past a fitted one.
    var windowRoom: NSEdgeInsets {
        let trim = (superview as? PlexampWindowContent)?.trim ?? NSEdgeInsets(), room = shapeRoom
        return NSEdgeInsets(top: room.top - trim.top, left: room.left - trim.left, bottom: room.bottom - trim.bottom, right: room.right - trim.right)
    }
    private var margins: PlexampShapeMargins { motion?.ownRoom ?? .init(shape.room) }

    /// The size the skin is laid out at, which a shape's halves make another than the player's in the window.
    var flatSize: CGSize { shape.flat(player: playerSize, aspect: skin?.faceAspect ?? PlexampSkin.plainAspect) }

    /// The player's part of the window, less the room round it.
    var playerSize: CGSize { CGSize(width: max(1, bounds.width - margins.left - margins.right), height: max(1, bounds.height - margins.top - margins.bottom)) }

    /// A point on no part of the player, where nothing is.
    private static let nowhere = NSPoint(x: -100_000, y: -100_000)

    /// The point of the flat player under the pointer.
    func viewPoint(_ event: NSEvent) -> NSPoint {
        let point = convert(event.locationInWindow, from: nil)
        guard let meshes = shown?.meshes, !meshes.isEmpty else { return point }
        // A drag that leaves the shape goes on along the part it began on (`takeGrip`).
        let isDrag = event.type == .leftMouseDragged || event.type == .leftMouseUp
        return meshes.flat(at: point, held: isDrag ? grip : nil)?.point ?? Self.nowhere
    }

    /// A press takes hold of the part of the shape under it, which the drag that follows keeps.
    func takeGrip(_ event: NSEvent) {
        grip = shown?.meshes.flat(at: convert(event.locationInWindow, from: nil), held: nil)?.grip
    }

    private func shapePointer(_ event: NSEvent) -> PlexampShapePointer {
        let point = convert(event.locationInWindow, from: nil)
        // Not from the event's place in the window: the window grows as a piece is dragged, and an event queued before that would be off by as much.
        return PlexampShapePointer(point: point, screen: NSEvent.mouseLocation, time: event.timestamp, clicks: event.type == .leftMouseDown ? event.clickCount : 1,
                                   on: shown?.meshes.top(at: point).map { ($0.grip.mesh, $0.point) }, player: playerSize, canSeek: host.canSeek)
    }

    /// Whether the shape takes a press here even over a control.
    func shapeGrabs(_ event: NSEvent) -> Bool { motion?.grabs(shapePointer(event)) ?? false }
    /// Whether a press here seeks the track, on the shape's own outline.
    func shapeSeeks(_ event: NSEvent) -> Bool { motion?.seeks(shapePointer(event)) ?? false }

    /// A press on no control: on a shape's own part, or it drags the window.
    func pressShape(_ event: NSEvent) {
        placePieceClose(nil)
        guard let motion, motion.press(shapePointer(event)) else {
            window?.performDrag(with: event)
            return
        }
        gesture = .shape
        shapeControls.hide()
        host.scrubPosition = motion.scrub
        drawFrame()
    }

    func dragShape(_ event: NSEvent) {
        guard let motion else { return }
        motion.drag(shapePointer(event))
        host.scrubPosition = motion.scrub
        changeRoom { motion.makeRoom(spare: 120) }
    }

    func releaseShape(_ event: NSEvent) {
        if let share = host.scrubPosition { host.seek(toShare: share) }
        host.scrubPosition = nil
        guard let motion else { return }
        motion.release(shapePointer(event))
        isShapeStill = false
        shape.keepSide(of: motion)
        areEdgesStale = true
        changeRoom { motion.makeRoom(spare: 0) }
    }

    /// The pointer moved over the player, or (nil) left it. Returns whether it set a cursor for the shape, which the skin's must then not replace.
    @discardableResult
    func lookAtShape(_ event: NSEvent?) -> Bool {
        placePieceClose(event.map { convert($0.locationInWindow, from: nil) })
        if let sides = event.flatMap(sides) {
            cursor(for: sides).set()
            hasEdgeCursor = true
        } else if hasEdgeCursor {
            hasEdgeCursor = false
            (hovered == nil ? NSCursor.arrow : .pointingHand).set()
        }
        guard let motion else { return hasEdgeCursor }
        let pointer = event.map(shapePointer)
        if !hasEdgeCursor {
            if let pointer, motion.grabs(pointer) { NSCursor.resizeLeftRight.set(); return true }
            if NSCursor.current == .resizeLeftRight { NSCursor.arrow.set() }
        }
        return hasEdgeCursor
    }

    /// Cuts the player up for Scatter by the frame on screen: at first, for another skin or size, and as its layout changes.
    func cutScatter() {
        guard let scatter = motion as? PlexampScatter, let shown, let skin else { return }
        if scatter.isScrolled != (shown.scroll > 0) {
            scatter.isScrolled.toggle()
            placePieceClose(nil)
            drawFrame()
        }
        guard !scatter.isScrolled, case .idle = gesture else { return }
        let size = playerSize, drawn = shown.layout.column.map(shown.layout.player.union) ?? shown.layout.player
        // The frame on screen may be for the size before.
        guard abs(drawn.width - size.width) < 1, abs(drawn.height - size.height) < 1 else { return }
        let isSame = scatter.cutFor.map { $0 == (skin.name, size) } ?? false, now = ProcessInfo.processInfo.systemUptime
        guard !isSame || now - cutAt > 1 else { return }
        cutAt = now
        let areas = PlexampScatter.areas(of: shown)
        guard !isSame || scatter.differs(from: areas) else { return }
        placePieceClose(nil)
        if !isSame { areEdgesStale = true }
        scatter.cut(areas, skin: skin.name, size: size, left: PlexampScatter.places(for: skin.name))
        // The corner being dragged keeps the window its own way until it is let go.
        if !inLiveResize { changeRoom { scatter.makeRoom(spare: 0) } }
        drawFrame()
    }

    /// Whether the Scatter's pieces have no background; nil in another shape, and for a skin that is all background.
    var scattersUnboxed: Bool? {
        guard let scatter = motion as? PlexampScatter, let skin, PlexampSkinShape.unboxed.suits(skin.name) else { return nil }
        return scatter.isUnboxed
    }
    func toggleScatterUnboxed() {
        guard let scatter = motion as? PlexampScatter else { return }
        scatter.isUnboxed.toggle()
        UserDefaults.standard.set(scatter.isUnboxed, forKey: PlexampScatter.unboxedKey)
        areEdgesStale = true
        drawFrame()
    }

    /// Puts the Scatter's pieces back where they first lay, closed ones too.
    func resetScatter() {
        guard let scatter = motion as? PlexampScatter else { return }
        placePieceClose(nil)
        scatter.reset()
        scatter.keep()
        areEdgesStale = true
        changeRoom { scatter.makeRoom(spare: 0) }
        drawFrame()
    }

    /// Keeps the side the shape is on, for the next time it is worn.
    func keepShapeSide() {
        if let motion { shape.keepSide(of: motion) }
    }

    /// Turns a shape that has another side to it, or back; false where the shape has none.
    func turnShape() -> Bool {
        guard let motion, motion.turnTitle != nil else { return false }
        placePieceClose(nil)
        motion.turnOver()
        isShapeStill = false
        shape.keepSide(of: motion)
        areEdgesStale = true
        drawFrame()
        return true
    }

    /// Where the view shows a point of the flat player.
    func shownPoint(_ flat: NSPoint) -> NSPoint {
        guard let meshes = shown?.meshes, !meshes.isEmpty else { return flat }
        return meshes.shown(flat) ?? NSPoint(x: flat.x + margins.left, y: flat.y + margins.top)
    }

    /// The box round where the view shows a part of the flat player.
    func shownRect(_ flat: NSRect) -> NSRect {
        guard shown?.meshes.isEmpty == false else { return flat }
        let corners = [NSPoint(x: flat.minX, y: flat.minY), NSPoint(x: flat.maxX, y: flat.minY),
                       NSPoint(x: flat.minX, y: flat.maxY), NSPoint(x: flat.maxX, y: flat.maxY)].map(shownPoint)
        let xs = corners.map(\.x), ys = corners.map(\.y)
        return NSRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
    }

    /// The view's own part of a change of shape, or of window.
    func shapeDidChange() {
        let isBoxed = shape == .boxed
        placePieceClose(nil)
        layer?.backgroundColor = isBoxed ? .black : .clear
        toolTip = shape.takesDrags ? "⌘-drag to move the player" : nil
        if shapeControls.owner == nil { shapeControls.add(to: self) }
        shapeControls.isShaped = !isBoxed
        placeShapeControls()
        if !isBoxed, !shape.drawsShadow, let window {
            shapeShadow.attach(to: window, name: "plexamp") { [weak self] in self?.shownSurface.flatMap(Self.picture).map { [$0] } ?? [] }
        } else {
            shapeShadow.detach()
        }
    }

    /// A shape that is turned or taken apart by hand is on its way somewhere.
    var isShapeTurning: Bool {
        guard shape.takesDrags else { return false }
        if case .shape = gesture { return true }
        return !isShapeStill
    }

    /// Puts the bar and the resize corner on the skin: beside it they would give away that the shape is in a window. `onlyIfMoved`:
    /// where they were last put, unless the shape or the screen's edges have moved since.
    func placeShapeControls(onlyIfMoved: Bool = false) {
        let body = shape.body(player: playerSize, aspect: skin?.faceAspect ?? PlexampSkin.plainAspect)
        var end = NSPoint(x: margins.left + (playerSize.width + body.width) / 2, y: margins.top + (playerSize.height + body.height) / 2)
        if shape != .boxed, pictureSize == bounds.size, let surface = shownSurface {
            var area = bounds
            if let window, let screen = window.screen { area = area.intersection(convert(window.convertFromScreen(screen.visibleFrame), from: nil)) }
            if onlyIfMoved, let controlsPlaced, controlsPlaced.meshes == shown?.meshes, controlsPlaced.area == area { return }
            controlsPlaced = (shown?.meshes ?? [], area)
            end = Self.spot(for: shapeControls.stripSize, on: surface, view: bounds.size, in: area) ?? end
        }
        shapeControls.place(endingAt: end)
    }

    /// Where in `area` of a view something of `size` is most on what a picture of the view shows, and of such places the nearest to the
    /// bottom right of what it shows: its bottom right corner. To 4 points.
    static func spot(for size: CGSize, on surface: IOSurface, view: CGSize, in area: CGRect) -> CGPoint? {
        guard let seen = seen(in: surface) else { return nil }
        surface.lock(options: .readOnly, seed: nil)
        defer { surface.unlock(options: .readOnly, seed: nil) }
        let bytes = surface.baseAddress.assumingMemoryBound(to: UInt8.self), stride = surface.bytesPerRow
        let step: CGFloat = 4, ratio = CGFloat(surface.width) / view.width, columns = Int(view.width / step), rows = Int(view.height / step)
        // How many cells are shown above and left of each.
        var sums = [Int](repeating: 0, count: (columns + 1) * (rows + 1))
        for r in 0..<rows {
            var row = 0
            for c in 0..<columns {
                let x = Int((CGFloat(c) + 0.5) * step * ratio), y = Int((CGFloat(r) + 0.5) * step * ratio)
                row += bytes[y * stride + x * 4 + 3] > 127 ? 1 : 0
                sums[(r + 1) * (columns + 1) + c + 1] = sums[r * (columns + 1) + c + 1] + row
            }
        }
        // A cell more on each side: well inside the edge.
        let w = Int((size.width / step).rounded(.up)) + 2, h = Int((size.height / step).rounded(.up)) + 2
        let area = area.intersection(CGRect(x: seen.minX / ratio, y: seen.minY / ratio, width: seen.width / ratio, height: seen.height / ratio).insetBy(dx: -step, dy: -step))
        // Null where the window's opaque part is off the screen: its infinite corners would trap converting to Int.
        guard !area.isEmpty else { return nil }
        let left = max(0, Int((area.minX / step).rounded(.up))), top = max(0, Int((area.minY / step).rounded(.up)))
        let right = min(columns, Int(area.maxX / step)) - w, bottom = min(rows, Int(area.maxY / step)) - h
        guard left <= right, top <= bottom else { return nil }
        var best: (on: Int, off: CGFloat, end: CGPoint)?
        for r in top...bottom {
            for c in left...right {
                let on = sums[(r + h) * (columns + 1) + c + w] - sums[r * (columns + 1) + c + w] - sums[(r + h) * (columns + 1) + c] + sums[r * (columns + 1) + c]
                let end = CGPoint(x: CGFloat(c + w - 1) * step, y: CGFloat(r + h - 1) * step)
                let off = hypot(seen.maxX / ratio - end.x, seen.maxY / ratio - end.y)
                if best.map({ on > $0.on || on == $0.on && off < $0.off }) ?? true { best = (on, off, end) }
            }
        }
        return best?.end
    }

    /// A copy of a surface's pixels, for the shadow's outline.
    static func picture(_ surface: IOSurface) -> CGImage? {
        surface.lock(options: .readOnly, seed: nil)
        defer { surface.unlock(options: .readOnly, seed: nil) }
        return CGContext(data: surface.baseAddress, width: surface.width, height: surface.height, bitsPerComponent: 8,
                         bytesPerRow: surface.bytesPerRow, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                         bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)?.makeImage()
    }
}
