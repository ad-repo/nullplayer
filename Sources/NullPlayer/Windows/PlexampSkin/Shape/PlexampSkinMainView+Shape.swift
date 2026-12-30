import AppKit
import IOSurface

/// The Plexamp player in a shape (`PlexampSkinShape`): how a point of its window becomes one of the flat player, which
/// everything else in this view works in, and back. In Boxed the two are one.
extension PlexampSkinMainView: DockingInsetProviding {
    /// The room round the player, which docking leaves out.
    var dockingInsets: NSEdgeInsets { NSEdgeInsets(top: shape.room, left: shape.room, bottom: shape.room, right: shape.room) }

    /// The size the skin is laid out at, which a shape's halves make another than the player's in the window.
    var flatSize: CGSize { shape.flat(player: playerSize, aspect: skin?.faceAspect ?? PlexampSkin.plainAspect) }

    /// The player's part of the window, less the room round it.
    var playerSize: CGSize { CGSize(width: max(1, bounds.width - shape.room * 2), height: max(1, bounds.height - shape.room * 2)) }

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

    /// A press on no control: on a shape's own part, or it drags the window.
    func pressShape(_ event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let ring = motion as? PlexampSongRing, host.canSeek, let share = ring.share(at: point, isHeld: false) {
            gesture = .outline
            host.scrubPosition = share
        } else if let membrane = motion as? PlexampMembrane, let window, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            membrane.grab(viewPoint(event))
            gesture = .pull(pointer: NSEvent.mouseLocation, origin: window.frame.origin)
        } else if let solid = motion as? PlexampSolid {
            if event.clickCount == 2 { solid.turnOver() } else { gesture = .turn(pointer: NSEvent.mouseLocation, at: event.timestamp) }
        } else if motion is PlexampGatefold {
            gesture = .fold(pointer: NSEvent.mouseLocation)
        } else {
            window?.performDrag(with: event)
        }
    }

    /// The pointer moved over the player, or (nil) left it: a Diorama is looked at from there.
    func lookAtShape(_ event: NSEvent?) {
        guard let diorama = motion as? PlexampDiorama else { return }
        diorama.look(from: event.map {
            let p = convert($0.locationInWindow, from: nil)
            return SIMD2((p.x - bounds.midX) / playerSize.width, (p.y - bounds.midY) / playerSize.height) * 2
        })
        drawFrame()
    }

    /// Turns a shape that has another side to it, or back; false where the shape has none.
    func turnShape() -> Bool {
        guard let motion, motion.turnTitle != nil else { return false }
        motion.turnOver()
        drawFrame()
        return true
    }

    func dragShape(_ event: NSEvent) {
        switch gesture {
        case .turn(let pointer, let at):
            let now = NSEvent.mouseLocation
            (motion as? PlexampSolid)?.turn(CGVector(dx: now.x - pointer.x, dy: pointer.y - now.y), in: event.timestamp - at)
            gesture = .turn(pointer: now, at: event.timestamp)
        case .fold(let pointer):
            guard hypot(NSEvent.mouseLocation.x - pointer.x, NSEvent.mouseLocation.y - pointer.y) > 4 else { return }
            gesture = .idle
            window?.performDrag(with: event)
        case .pull(let pointer, let origin):
            // The sheet gives as far as it reaches, then the window comes along.
            let now = NSEvent.mouseLocation, by = CGVector(dx: now.x - pointer.x, dy: now.y - pointer.y)
            let share = min(1, PlexampMembrane.reach / max(hypot(by.dx, by.dy), 1))
            (motion as? PlexampMembrane)?.pull(CGVector(dx: by.dx * share, dy: -by.dy * share))
            window?.setFrameOrigin(NSPoint(x: origin.x + by.dx * (1 - share), y: origin.y + by.dy * (1 - share)))
        default:
            host.scrubPosition = (motion as? PlexampSongRing)?.share(at: convert(event.locationInWindow, from: nil), isHeld: true)
        }
    }

    func releaseShape(_ event: NSEvent) {
        if let share = host.scrubPosition { host.seek(toShare: share) }
        host.scrubPosition = nil
        (motion as? PlexampMembrane)?.letGo()
        if case .turn(_, let at) = gesture { (motion as? PlexampSolid)?.letGo(after: event.timestamp - at) }
        if case .fold = gesture { _ = turnShape() }
    }

    /// Where the view shows a point of the flat player.
    func shownPoint(_ flat: NSPoint) -> NSPoint {
        guard let meshes = shown?.meshes, !meshes.isEmpty else { return flat }
        return meshes.shown(flat) ?? NSPoint(x: flat.x + shape.room, y: flat.y + shape.room)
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
        layer?.backgroundColor = isBoxed ? .black : .clear
        if shapeControls.owner == nil { shapeControls.add(to: self) }
        shapeControls.isShaped = !isBoxed
        placeShapeControls()
        if !isBoxed, let window {
            shapeShadow.attach(to: window, name: "plexamp") { [weak self] in self?.shownSurface.flatMap(Self.picture).map { [$0] } ?? [] }
        } else {
            shapeShadow.detach()
        }
    }

    func placeShapeControls() {
        let body = shape.body(player: playerSize, aspect: skin?.faceAspect ?? PlexampSkin.plainAspect)
        shapeControls.place(round: NSRect(x: (bounds.width - body.width) / 2, y: (bounds.height - body.height) / 2, width: body.width, height: body.height))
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
