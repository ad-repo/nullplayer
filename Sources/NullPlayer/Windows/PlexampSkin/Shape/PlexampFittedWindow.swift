import AppKit
import IOSurface

/// A shaped player's window while the shape is still (`PlexampSkinShape.fitsWindow`): no bigger than what is seen, and of its outline.
///
/// The player's view keeps its size and only reaches past the window (`trim`), so nothing is drawn or laid out anew.
/// Before a frame that moves the shape the window has its room back.
extension PlexampSkinMainView {
    /// Fits the window to the picture on screen, and to the shape's controls while they show.
    func fitWindow() {
        guard shape.fitsWindow, isShapeStill, !isDraggingCorner, pictureSize == bounds.size, let shown, let surface = shownSurface else { return }
        fittedMeshes = shown.meshes
        // Read once for as long as the shape is still, not each time its controls come and go.
        if readOutline?.meshes != shown.meshes { readOutline = (shown.meshes, Self.outline(in: surface, width: Int(bounds.width), height: Int(bounds.height))) }
        let outline = (readOutline?.outline ?? []) + shapeControls.shownFrames.map(\.integral)
        guard let first = outline.first else { return unfitWindow() }
        // The window's edges are the outline's own: the window server puts an outline's corner where a moved window's goes,
        // and stretches the picture it finds clicks by over the outline's box.
        let box = outline.dropFirst().reduce(first) { $0.union($1) }.intersection(bounds)
        onTrim?(NSEdgeInsets(top: box.minY, left: box.minX, bottom: bounds.height - box.maxY, right: bounds.width - box.maxX))
        // Once the new size is on screen: an outline is there at once and the size isn't, and a frame of the one in the other flashes.
        outlining?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.fittedMeshes != nil, let window = self.window, window.frame.size == box.size else { return }
            PlexampWindowOutline.cut(window, to: outline.map { $0.intersection(box).offsetBy(dx: -box.minX, dy: -box.minY) })
        }
        outlining = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: work)
        guard shapeShadow.isSuppressed else { return }
        shapeShadow.isSuppressed = false
        let fade = CABasicAnimation(keyPath: "opacity")
        (fade.fromValue, fade.toValue, fade.duration) = (0, 1, 0.25)
        shapeShadow.shadowWindow.contentView?.layer?.add(fade, forKey: "fade")
    }

    /// Gives the window its room back.
    func unfitWindow() {
        guard fittedMeshes != nil else { return }
        fittedMeshes = nil
        outlining?.cancel()
        areEdgesStale = true
        // A window of its own, carried along as this one changes: away until the shape is still and the window fitted again.
        shapeShadow.isSuppressed = true
        onTrim?(NSEdgeInsets())
    }

    /// Where a picture shows anything, in whole points from the top left of a view of that size: a row's runs, equal rows as one.
    /// Every other pixel of a row is looked at on a Retina screen, so a run is a point wider each way.
    static func outline(in surface: IOSurface, width: Int, height: Int) -> [CGRect] {
        surface.lock(options: .readOnly, seed: nil)
        defer { surface.unlock(options: .readOnly, seed: nil) }
        let bytes = surface.baseAddress.assumingMemoryBound(to: UInt8.self), stride = surface.bytesPerRow, ratio = max(1, surface.width / max(1, width))
        var done: [CGRect] = [], open: [Range<Int>] = [], since = 0
        for y in 0...height {
            var runs: [Range<Int>] = []
            if y < height {
                let top = bytes + y * ratio * stride + 3, bottom = bytes + ((y + 1) * ratio - 1) * stride + 3
                var start: Int?
                for x in 0...width {
                    let isSeen = x < width && (top[x * ratio * 4] != 0 || bottom[x * ratio * 4] != 0)
                    if isSeen, start == nil { start = x }
                    guard !isSeen, let from = start else { continue }
                    start = nil
                    let run = max(0, from - 1)..<min(width, x + 1)
                    if let last = runs.last, last.upperBound >= run.lowerBound { runs[runs.count - 1] = last.lowerBound..<run.upperBound } else { runs.append(run) }
                }
            }
            guard runs != open else { continue }
            done += open.map { CGRect(x: $0.lowerBound, y: since, width: $0.count, height: y - since) }
            (open, since) = (runs, y)
        }
        return done
    }
}

/// The window's content: the player's view, which reaches past a fitted window by `trim`.
final class PlexampWindowContent: NSView, DockingInsetProviding {
    let player: PlexampSkinMainView
    var trim = NSEdgeInsets()

    init(_ player: PlexampSkinMainView) {
        self.player = player
        super.init(frame: player.frame)
        addSubview(player)
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    var dockingInsets: NSEdgeInsets { player.dockingInsets }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        placePlayer()
    }

    /// Only moved where its size stays: one that is set is drawn anew.
    func placePlayer() {
        let size = NSSize(width: bounds.width + trim.left + trim.right, height: bounds.height + trim.top + trim.bottom)
        player.setFrameOrigin(NSPoint(x: -trim.left, y: -trim.top))
        if player.frame.size != size { player.setFrameSize(size) }
    }
}

/// Gives a window a real outline, which nothing public does: past it there is no window, for clicks, captures or Mission Control.
/// Without the symbols the window is the outline's box. A change of its size takes the outline off again.
enum PlexampWindowOutline {
    private typealias Connection = @convention(c) () -> Int32
    private typealias NewRegion = @convention(c) (UnsafePointer<CGRect>, Int32, UnsafeMutablePointer<Unmanaged<CFTypeRef>?>) -> Int32
    private typealias SetShape = @convention(c) (Int32, UInt32, Float, Float, CFTypeRef) -> Int32

    private static let calls: (id: Int32, newRegion: NewRegion, setShape: SetShape)? = {
        let all = UnsafeMutableRawPointer(bitPattern: -2)
        guard let connection = dlsym(all, "CGSMainConnectionID"), let region = dlsym(all, "CGSNewRegionWithRectList"),
              let shape = dlsym(all, "SLSSetWindowShape") else { return nil }
        return (unsafeBitCast(connection, to: Connection.self)(), unsafeBitCast(region, to: NewRegion.self), unsafeBitCast(shape, to: SetShape.self))
    }()

    /// `outline` in points from the window's top left.
    @MainActor static func cut(_ window: NSWindow, to outline: [CGRect]) {
        guard let calls, window.windowNumber > 0, let top = NSScreen.screens.first?.frame.maxY else { return }
        var region: Unmanaged<CFTypeRef>?
        guard calls.newRegion(outline, Int32(outline.count), &region) == 0, let region = region?.takeRetainedValue() else { return }
        _ = calls.setShape(calls.id, UInt32(window.windowNumber), Float(window.frame.minX), Float(top - window.frame.maxY), region)
    }
}
