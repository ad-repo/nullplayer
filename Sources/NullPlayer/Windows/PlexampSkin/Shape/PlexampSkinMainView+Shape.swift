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
    private static func picture(_ surface: IOSurface) -> CGImage? {
        surface.lock(options: .readOnly, seed: nil)
        defer { surface.unlock(options: .readOnly, seed: nil) }
        return CGContext(data: surface.baseAddress, width: surface.width, height: surface.height, bitsPerComponent: 8,
                         bytesPerRow: surface.bytesPerRow, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                         bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)?.makeImage()
    }
}
