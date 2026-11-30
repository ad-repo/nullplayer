import AppKit

/// How a `.wal` window gets its pixels: recorded on the main thread, rasterized off it.
///
/// The scene walk reads the live object graph, so it stays on the main thread and records into a
/// `WasabiDrawList` (`record`). Rasterizing that list, which is most of a frame's cost, runs on the
/// window's own serial queue into its `WinampModernCanvas`, at device resolution. The finished picture
/// is the view's layer `contents` (`present`), so showing it costs the main thread nothing: no backing
/// store, no display-list replay, no colour match. The replay of a copied picture measured 15.7% of
/// cPro Bento's main thread in Device RGB, 8.8% in the window's own space.
///
/// - **Every invalidation asks for a frame, at most one per display refresh.** `request(_:)` keeps
///   the rect and wakes the display link, which pumps everything owed since the last frame at up to
///   60 Hz. cPro's beat script, vis, animation clock and playback clock each asked on their own
///   turns, and the window drew 155 frames a second for a panel that shows 60 to 120 (B488). 60 is
///   the fastest step any of them is designed to: a target animation's.
/// - **One frame in flight.** Dirt that arrives while a frame renders waits, and is recorded fresh
///   when that frame lands. A frame never renders from a stale recording, and frames never queue
///   up behind a slow one.
/// - **A new canvas is drawn on the main thread, whole.** A new `target` — a resize, a move to
///   another display, a UI Size change — renders synchronously, so the window never shows a picture
///   of the wrong size. A frame still in flight then lands behind it and is dropped: frames are
///   presented strictly in order. Steady-state repaints (meters, readouts, slides) take the queue.
final class WinampModernFrames {
    /// The canvas a frame is drawn for: the view's bounds in device pixels, in the window's space.
    struct Geometry: Equatable {
        let pixelWidth: Int
        let pixelHeight: Int
        /// Canvas pixels per view point.
        let scale: CGFloat
        let colorSpace: CGColorSpace

        var pixelBounds: CGRect { CGRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight) }
    }

    /// Where the window's pixels come from.
    enum Target: Equatable {
        /// Nothing to draw on: the view has no area.
        case idle
        case canvas(Geometry)
        /// Too large for a canvas: the view draws itself (`drawDirectly`).
        case direct

        var geometry: Geometry? {
            if case .canvas(let geometry) = self { return geometry }
            return nil
        }
    }

    private let canvas = WinampModernCanvas()
    /// `WINAMP_MODERN_DAMAGE_CHECK=1` (`WinampModernDamageCheck`); nil otherwise.
    private let damageCheck: WinampModernDamageCheck?
    private let queue = DispatchQueue(label: "NullPlayer.WinampModernCanvas", qos: .userInteractive)
    /// Paces partial frames to the display; paused whenever nothing is owed.
    private var link: CADisplayLink
    /// Makes `link`: asked again by `relink()`, because what it answers can change.
    private let displayLink: (Any, Selector) -> CADisplayLink
    private let clock = FrameClock()
    /// The scene for `rects` (canvas pixels), recorded on the main thread.
    private let record: (Geometry, [CGRect]) -> WinampModernCanvas.Job
    /// Show a frame that landed, with the rects it redrew in view points.
    private let present: (WinampModernCanvas.Frame, [NSRect]) -> Void

    var target: Target = .idle {
        // A frame in flight across a change was drawn for a canvas the window has left.
        didSet { if target != oldValue { generation += 1 } }
    }
    var drawsDirectly: Bool { target == .direct }
    /// The newest outline a frame reported, for the drop shadow (`WinampModernMainView+Shadow`).
    private(set) var outline: CGImage?
    /// The newest outline's enclosed holes, which catch a press (`WinampModernHoles`).
    private(set) var holes: WinampModernHoles?

    /// Whether anyone can see the window, from its occlusion (`WinampModernMainView`).
    ///
    /// A skin's hidden windows kept painting. Their scripts run whether or not anyone can see them —
    /// WMP11-BlueVU's never-opened *VU Meters Small* re-warped both needles ~100 times a second — and
    /// AppKit still displays an ordered-out window that has been invalidated. Measured on a release
    /// build with *VU Meters Large* open and music playing: main-thread busy **81.4% → 48.3%**, and
    /// `CGDisplayListDrawInContextDelegate` 19.0% → 0.0%.
    ///
    /// **Cached** from the occlusion notification rather than asked per call: this is read on every
    /// script notification, thousands of times a second, and a first draft that asked the window
    /// each time cost 40% of the main thread on its own — more than the paint it saved.
    var isOnScreen = false {
        didSet {
            guard !isOnScreen, !pendingDirty.isEmpty else { return }
            pendingDirty = []
            owesWholeFrame = true
        }
    }
    /// Repaints skipped while hidden: the window redraws whole the next time it shows.
    var owesWholeFrame = false
    private var hasShown = false

    /// True exactly once: the first time the window is on screen. The view restarts once-only
    /// self-playing layers then, since the first whole frame is recorded before AppKit shows the
    /// window (`WasabiAnimation.restartAtFirstVisible`, B452).
    func claimFirstShow() -> Bool {
        guard isOnScreen, !hasShown else { return false }
        hasShown = true
        return true
    }

    /// Rects owed a new frame, in view points.
    private var pendingDirty: [NSRect] = []
    private var isHoleSettleScheduled = false
    private var isInFlight = false
    /// The geometry the canvas was last drawn whole at; any other needs a whole frame.
    private var drawnGeometry: Geometry?
    /// Counts the changes of `target`. A frame in flight across one is not presented.
    private var generation = 0

    /// `WINAMP_MODERN_SYNC_FRAMES=1`: render every frame on the main thread. The A/B switch for "did
    /// rendering off the main thread cause this?".
    static let rendersSynchronously = ProcessInfo.processInfo.environment["WINAMP_MODERN_SYNC_FRAMES"] == "1"

    /// `displayLink` is the view's (`NSView.displayLink(target:selector:)`), so it follows the
    /// window's display.
    init(label: String, displayLink: @escaping (Any, Selector) -> CADisplayLink,
         record: @escaping (Geometry, [CGRect]) -> WinampModernCanvas.Job,
         present: @escaping (WinampModernCanvas.Frame, [NSRect]) -> Void) {
        self.record = record
        self.present = present
        damageCheck = WinampModernDamageCheck.isEnabled ? WinampModernDamageCheck(label: label) : nil
        self.displayLink = displayLink
        link = Self.makeLink(displayLink, clock: clock)
        clock.frames = self
    }

    deinit { link.invalidate() }

    /// Make the link again, keeping whether a frame is owed: the view's hosting changed, and a cube
    /// face is paced by the cube's (`WinampModernViewHosting.displayLinkSource`) because AppKit never
    /// fires a hidden view's link, and every face is hidden while the cube turns.
    func relink() {
        let isPaused = link.isPaused
        link.invalidate()
        link = Self.makeLink(displayLink, clock: clock)
        link.isPaused = isPaused
    }

    private static func makeLink(_ displayLink: (Any, Selector) -> CADisplayLink, clock: FrameClock) -> CADisplayLink {
        let link = displayLink(clock, #selector(FrameClock.tick))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        link.isPaused = true
        link.add(to: .main, forMode: .common)
        return link
    }

    /// Ask for `rect` (view points) to be redrawn at the end of this runloop turn. A hidden window
    /// keeps no dirt — a script repainting 30 times a second would otherwise grow the list for as
    /// long as it hides — and owes a whole frame instead.
    func request(_ rect: NSRect) {
        guard isOnScreen else {
            owesWholeFrame = true
            return
        }
        pendingDirty.append(rect)
        link.isPaused = false
    }

    /// The display link's tick: one frame for everything owed since the last.
    fileprivate func tick() {
        link.isPaused = true
        pump()
    }

    /// `layout()`'s pump: a new target's whole frame, before AppKit displays, so it lands in the
    /// transaction that resizes the layer. Partial dirt keeps to the end of the turn.
    func pumpNewCanvas() {
        if target.geometry != drawnGeometry { pump() }
    }

    /// Record a frame for the pending dirt and render it: whole and on the spot for a new canvas,
    /// on the queue otherwise, unless a frame is already there.
    private func pump() {
        guard let geometry = target.geometry else {
            pendingDirty = []
            return
        }
        guard !pendingDirty.isEmpty else { return }
        let isWhole = geometry != drawnGeometry
        // Partial dirt waits for the frame in flight; a new canvas cannot, or the window shows a
        // picture of the wrong size until it lands.
        guard isWhole || !isInFlight else { return }
        let whole = geometry.pixelBounds
        // Snapped out to whole device pixels, so a partial repaint's edges land on the grid the
        // canvas is drawn on. A new canvas is drawn whole: only the dirty rects would be filled.
        let rects = isWhole
            ? [whole]
            : Self.coalesced(pendingDirty.map {
                $0.applying(CGAffineTransform(scaleX: geometry.scale, y: geometry.scale)).integral.intersection(whole)
            }.filter { !$0.isNull && !$0.isEmpty })
        pendingDirty = []
        guard !rects.isEmpty else { return }
        let job = record(geometry, rects)
        // What the damage check compares the window against: the whole scene, recorded now too.
        let truth = damageCheck != nil && !isWhole ? record(geometry, [whole]) : nil
        let viewRects = rects.map { $0.applying(CGAffineTransform(scaleX: 1 / geometry.scale, y: 1 / geometry.scale)) }
        if isWhole || Self.rendersSynchronously {
            let frame = queue.sync {
                let frame = canvas.render(job)
                if let truth, let frame { damageCheck?.verify(truth, partial: frame) }
                if isWhole { damageCheck?.canvasRedrawnWhole() }
                return frame
            }
            if frame != nil { drawnGeometry = geometry }
            land(frame, rects: viewRects)
            return
        }
        isInFlight = true
        queue.async { [weak self, canvas, damageCheck, generation] in
            let frame = canvas.render(job)
            if let truth, let frame { damageCheck?.verify(truth, partial: frame) }
            DispatchQueue.main.async {
                guard let self else { return }
                self.isInFlight = false
                if generation == self.generation { self.land(frame, rects: viewRects) }
                // Dirt that waited for this frame takes the next tick, not this refresh again.
                if !self.pendingDirty.isEmpty { self.link.isPaused = false }
            }
        }
    }

    private func land(_ frame: WinampModernCanvas.Frame?, rects: [NSRect]) {
        guard let frame else { return }
        if let outline = frame.outline {
            self.outline = outline
            holes = frame.holes
            NotificationCenter.default.post(name: .winampModernOutlineDidChange, object: nil)
        }
        if frame.holesOwed { settleHolesLater() }
        present(frame, rects)
    }

    /// One more frame after the hole cache's interval, so holes an animating outline reused are
    /// re-found where it came to rest (`WinampModernCanvas.Frame.holesOwed`).
    private func settleHolesLater() {
        guard !isHoleSettleScheduled else { return }
        isHoleSettleScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + WinampModernCanvas.holesInterval) { [weak self] in
            guard let self else { return }
            self.isHoleSettleScheduled = false
            self.request(NSRect(x: 0, y: 0, width: 1, height: 1))
        }
    }

    /// A turn's dirt without the rects another one already covers: the same meter box invalidated
    /// by every script write in the turn is one rect to draw, not twenty. Past a handful the bounding
    /// box is cheaper than the list.
    static func coalesced(_ rects: [CGRect]) -> [CGRect] {
        var kept: [CGRect] = []
        for rect in rects.sorted(by: { $0.width * $0.height > $1.width * $1.height })
        where !kept.contains(where: { $0.contains(rect) }) {
            kept.append(rect)
        }
        guard kept.count > 8 else { return kept }
        return [kept.dropFirst().reduce(kept[0]) { $0.union($1) }]
    }
}

/// The display link's target: a `CADisplayLink` calls an Objective-C selector, and retains its target.
private final class FrameClock: NSObject {
    weak var frames: WinampModernFrames?
    @objc func tick(_ link: CADisplayLink) { frames?.tick() }
}

extension WinampModernMainView {
    /// This view's frames. Unowned: they are the view's alone and never outlive it.
    func makeFrames() -> WinampModernFrames {
        WinampModernFrames(label: renderer.container.xmlID ?? renderer.container.typeName,
                           displayLink: { [unowned self] in frameDisplayLink(target: $0, selector: $1) },
                           record: { [unowned self] geometry, rects in canvasJob(geometry, rects: rects) },
                           present: { [unowned self] frame, rects in present(frame, rects: rects) })
    }

    /// The display link that paces this view's frames: the hosting's when hosted, so a hidden cube
    /// face still paints while it turns into view; the view's own otherwise.
    func frameDisplayLink(target: Any, selector: Selector) -> CADisplayLink {
        (viewHosting?.displayLinkSource ?? self).displayLink(target: target, selector: selector)
    }

    /// Size the canvas to the bounds and the window's backing. Every resize, display move and UI
    /// Size change comes through here; the whole frame it asks for is pumped by `layout()`
    /// (`pumpNewCanvas`), after the turn's other changes and before AppKit displays.
    func canvasGeometryDidChange() {
        guard !isTornDown else { return }
        let scale = window?.backingScaleFactor ?? 1
        let pixelWidth = Int((bounds.width * scale).rounded(.up)), pixelHeight = Int((bounds.height * scale).rounded(.up))
        let target: WinampModernFrames.Target
        if !WasabiSceneRenderer.fitsCanvas(pixelWidth: pixelWidth, pixelHeight: pixelHeight) {
            target = .direct
        } else if pixelWidth > 0, pixelHeight > 0 {
            target = .canvas(.init(pixelWidth: pixelWidth, pixelHeight: pixelHeight, scale: scale,
                                   colorSpace: WinampModernCanvas.colorSpace(matching: window?.colorSpace?.cgColorSpace)))
        } else {
            target = .idle
        }
        if (target == .direct) != frames.drawsDirectly {
            if target == .direct { Self.logOversizedCanvasOnce(pixelWidth: pixelWidth, pixelHeight: pixelHeight) }
            layer?.contents = nil
            super.setNeedsDisplay(bounds)
        }
        frames.target = target
        needsLayout = true
        needsDisplay = true
    }

    private func present(_ frame: WinampModernCanvas.Frame, rects: [NSRect]) {
        guard let layer else { return }
        if frame.outline != nil { windowShadow.invalidateShape("draw") }
        if Self.paintRateProbe { recordPaint(rects) }
        // The picture is whole device pixels, so it can overhang the bounds by a fraction of one at
        // the top; pinned to the bottom-left it is never stretched.
        let scale = window?.backingScaleFactor ?? 1
        if layer.contentsScale != scale { layer.contentsScale = scale }
        if layer.contentsGravity != .bottomLeft { layer.contentsGravity = .bottomLeft }
        layer.contents = frame.picture
        onFramePresented?(frame.picture)
        if frame.outline != nil { presentHoleBacking(frame.holes?.backing, in: layer, scale: scale) }
    }

    /// The near-invisible fill that keeps a press in a hole of the window (`WinampModernHoles`). The
    /// lowest sublayer, so it sits over the picture — where it has pixels the picture has none — and
    /// under every hosted surface.
    private static let holeBackingName = "wal.holes"

    /// Whether the hole backing is on screen: the intake smoke's check that holes catch a press.
    var showsHoleBacking: Bool {
        layer?.sublayers?.contains { $0.name == Self.holeBackingName && $0.contents != nil } == true
    }

    private func presentHoleBacking(_ backing: CGImage?, in layer: CALayer, scale: CGFloat) {
        let name = Self.holeBackingName
        guard let backing else {
            layer.sublayers?.first { $0.name == name }?.removeFromSuperlayer()
            return
        }
        let holes = layer.sublayers?.first { $0.name == name } ?? {
            let holes = CALayer()
            holes.name = name
            holes.contentsGravity = .bottomLeft
            holes.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull()]
            layer.insertSublayer(holes, at: 0)
            return holes
        }()
        holes.frame = layer.bounds
        holes.contentsScale = scale
        holes.contents = backing
    }

    /// The scene recorded for `rects` (canvas pixels).
    private func canvasJob(_ geometry: WinampModernFrames.Geometry, rects: [CGRect]) -> WinampModernCanvas.Job {
        // Which of `activealpha`/`inactivealpha` every object paints at. Read here rather than
        // cached on the notification: a window can lose key without either notification reaching us
        // (the app deactivating, a sheet), and the read is one Boolean.
        renderer.isWindowActive = windowIsActive
        return renderer.canvasJob(pixelWidth: geometry.pixelWidth, pixelHeight: geometry.pixelHeight,
                                  scale: geometry.scale, rects: rects, colorSpace: geometry.colorSpace,
                                  skinScale: skinScale,
                                  pressed: pressedObject?.stableID, hovered: hoveredObject?.stableID,
                                  chrome: hostChrome)
    }

    /// A window too large for a canvas draws straight into AppKit's context, as a translucent layout
    /// once did. Its shadow keeps its last shape.
    func drawDirectly(in context: CGContext) {
        renderer.isWindowActive = windowIsActive
        // A display-list context arrives at CTM 1.0 and is replayed at the backing scale, a bitmap
        // one already carries it (B80).
        let contextScale = abs(context.ctm.a)
        let pixelsPerUnit = contextScale > 0 ? max(1, (window?.backingScaleFactor ?? 1) / contextScale) : 1
        renderer.drawDirectly(in: context, pressed: pressedObject?.stableID, hovered: hoveredObject?.stableID,
                              skinScale: skinScale, devicePixelsPerUnit: pixelsPerUnit,
                              chrome: hostChrome)
    }

    private static var oversizedCanvasLogged = false

    private static func logOversizedCanvasOnce(pixelWidth: Int, pixelHeight: Int) {
        guard !oversizedCanvasLogged else { return }
        oversizedCanvasLogged = true
        NSLog("[wal] canvas %dx%d is over the pixel limit; drawing the window directly", pixelWidth, pixelHeight)
    }
}
