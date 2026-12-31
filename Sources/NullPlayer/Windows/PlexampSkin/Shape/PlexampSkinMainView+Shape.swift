import AppKit
import IOSurface

/// The Plexamp player in a shape (`PlexampSkinShape`): how a point of its window becomes one of the flat player, which
/// everything else in this view works in, and back. In Boxed the two are one.
extension PlexampSkinMainView {
    /// The clear room round the player, which its window has more than it.
    var shapeRoom: NSEdgeInsets { NSEdgeInsets(top: margins.top, left: margins.left, bottom: margins.bottom, right: margins.right) }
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
        // A drag that leaves the shape goes on along the part it began on.
        let isDrag = event.type == .leftMouseDragged || event.type == .leftMouseUp
        let found = meshes.flat(at: point, held: isDrag ? grip : nil)
        if event.type == .leftMouseDown { grip = found?.grip }
        return found?.point ?? Self.nowhere
    }

    private func shapePointer(_ event: NSEvent) -> PlexampShapePointer {
        let point = convert(event.locationInWindow, from: nil)
        return PlexampShapePointer(point: point, screen: NSEvent.mouseLocation, time: event.timestamp, clicks: event.type == .leftMouseDown ? event.clickCount : 1,
                                   on: shown?.meshes.top(at: point).map { ($0.grip.mesh, $0.point) }, player: playerSize, canSeek: host.canSeek)
    }

    /// Whether the shape takes a press here even over a control.
    func shapeGrabs(_ event: NSEvent) -> Bool { motion?.grabs(shapePointer(event)) ?? false }

    /// A press on no control: on a shape's own part, or it drags the window.
    func pressShape(_ event: NSEvent) {
        placePieceClose(nil)
        guard let motion, motion.press(shapePointer(event)) else {
            window?.performDrag(with: event)
            return
        }
        gesture = .shape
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
        shape.keepSide(of: motion)
        areEdgesStale = true
        changeRoom { motion.makeRoom(spare: 0) }
    }

    /// The pointer moved over the player, or (nil) left it.
    func lookAtShape(_ event: NSEvent?) {
        placePieceClose(event.map { convert($0.locationInWindow, from: nil) })
        guard let motion else { return }
        let pointer = event.map(shapePointer)
        if let pointer, motion.grabs(pointer) { NSCursor.resizeLeftRight.set() } else if NSCursor.current == .resizeLeftRight { NSCursor.arrow.set() }
        if motion.look(pointer) { drawFrame() }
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

    /// Turns a shape that has another side to it, or back; false where the shape has none.
    func turnShape() -> Bool {
        guard let motion, motion.turnTitle != nil else { return false }
        placePieceClose(nil)
        motion.turnOver()
        shape.keepSide(of: motion)
        areEdgesStale = true
        // What was closed is back, and may lie further out.
        changeRoom { motion.makeRoom(spare: 0) }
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

    func placeShapeControls() {
        let body = shape.body(player: playerSize, aspect: skin?.faceAspect ?? PlexampSkin.plainAspect)
        shapeControls.place(round: NSRect(x: margins.left + (playerSize.width - body.width) / 2, y: margins.top + (playerSize.height - body.height) / 2, width: body.width, height: body.height))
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
