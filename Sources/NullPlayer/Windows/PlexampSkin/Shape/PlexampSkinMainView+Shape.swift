import AppKit
import IOSurface

/// The Plexamp player in a shape (`PlexampSkinShape`): how a point of its window becomes one of the flat player, which
/// everything else in this view works in, and back. In Boxed the two are one.
extension PlexampSkinMainView: DockingInsetProviding {
    /// The room round the player, which docking leaves out.
    var dockingInsets: NSEdgeInsets { NSEdgeInsets(top: shape.room, left: shape.room, bottom: shape.room, right: shape.room) }

    /// The flat player's size, in window points.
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
        } else {
            window?.performDrag(with: event)
        }
    }

    func dragShape(_ event: NSEvent) {
        if case .pull(let pointer, let origin) = gesture {
            // The sheet gives as far as it reaches, then the window comes along.
            let now = NSEvent.mouseLocation, by = CGVector(dx: now.x - pointer.x, dy: now.y - pointer.y)
            let share = min(1, PlexampMembrane.reach / max(hypot(by.dx, by.dy), 1))
            (motion as? PlexampMembrane)?.pull(CGVector(dx: by.dx * share, dy: -by.dy * share))
            window?.setFrameOrigin(NSPoint(x: origin.x + by.dx * (1 - share), y: origin.y + by.dy * (1 - share)))
        } else {
            host.scrubPosition = (motion as? PlexampSongRing)?.share(at: convert(event.locationInWindow, from: nil), isHeld: true)
        }
    }

    func releaseShape(_ event: NSEvent) {
        if let share = host.scrubPosition { host.seek(toShare: share) }
        host.scrubPosition = nil
        (motion as? PlexampMembrane)?.letGo()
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
        shapeControls.isOn = !isBoxed
        if !isBoxed, shapeControls.owner == nil { shapeControls.add(to: self) }
        placeShapeControls()
        if !isBoxed, let window {
            shapeShadow.attach(to: window, name: "plexamp") { [weak self] in self?.shownSurface.flatMap(Self.picture).map { [$0] } ?? [] }
        } else {
            shapeShadow.detach()
        }
    }

    func placeShapeControls() {
        guard shape != .boxed else { return }
        shapeControls.place(round: NSRect(origin: NSPoint(x: shape.room, y: shape.room), size: playerSize))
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
