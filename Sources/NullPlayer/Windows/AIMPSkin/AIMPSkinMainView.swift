import AppKit

/// Shows an AIMP skin's main form: blits `AIMPSkinRenderer`'s frame, the same draw path the probe
/// measures, at the UI scale. A control under the pointer draws its hot frame and its pressed frame
/// while held; a press runs on release. Sliders and knobs follow a drag; anywhere else drawn drags
/// the window through `WindowManager`. A transparent pixel is not part of the window. With no skin,
/// an app-authored panel says how to load one.
final class AIMPSkinMainView: NSView {
    /// The window controller showing the skin: the deck's and every form's view answer to it alike.
    weak var delegate: AIMPSkinMainViewDelegate?

    static let unskinnedSize = NSSize(width: 360, height: 96)

    /// The companion form this view shows (a skin's speaker or amplifier window); nil for the main
    /// form. Every view draws and takes clicks; the shared runtime runs the skin's timers and scripts.
    var formName: String?
    /// The skin running, shared with the skin's other windows; nil shows the unskinned panel.
    var runtime: AIMPSkinRuntime? {
        didSet {
            guard runtime !== oldValue else { return }
            oldValue?.detach(self)
            runtime?.attach(self)
            skinDidChange()
        }
    }
    /// The player and the skin's own state (tab pages, counters, lists), the runtime's; a view with
    /// none draws no targets, so nothing reaches these but an empty answer.
    var host: AIMPSkinHostState { runtime?.host ?? AIMPSkinHostState() }
    var skinState: AIMPSkinState {
        get { runtime?.state ?? AIMPSkinState() }
        set { runtime?.state = newValue }
    }
    func skinDidChange() {
        generation.skin += 1
        // A key held across the switch: its hold timer would send the old skin's action to the new one.
        _ = press.end()
        interaction = .init()
        // The new runtime hears its playlist's rows from the first frame, even as many as before.
        playlistRowsShown = nil
        hasContent = false
        search.end()
        sizing.load(runtime?.skin, form: formName, saved: runtime?.records?.size(form: formName))
        // A fixed form opens grown for what the skin shows at once; off the main thread, its first
        // frame waits for that (`refit`).
        refit(pages: false, shown: true, redraws: false)
        window?.invalidateCursorRects(for: self)
        hoverRects = [:]
        // The old skin's controls under the pointer and its tooltip waiting to show are not the new one's.
        pointerOverHandlers = [:]
        hoverTip.point(at: "", screenPoint: .zero)
        if libraryArea != nil {
            libraryArea = nil
            reportLibraryArea()
        }
        contentRect = CGRect(origin: .zero, size: sizing.canvas)
        invalidateContent()
        renderNow()
        runtime?.updateClock()
    }

    /// Something only this window shows changed (a key's hot or pressed frame, the pointer): the
    /// skin's next tick draws it, as its scripts may read it (`IsActive`).
    func requestRender() {
        if let runtime { runtime.scheduleTick() } else { needsDisplay = true }
    }

    /// The library lists' area in the last frame, in skin pixels, and their colours.
    private var libraryArea: (rect: CGRect, colours: AIMPSkinControl.Library)?
    /// The library table's row spacing when the area was last reported (`AIMPSkinLibraryHost.rowPadding`).
    private var libraryRowPadding: CGFloat = 0

    /// Window points per skin pixel.
    /// A change draws the skin again at the new scale (text and meters sharp, not the old frame
    /// enlarged) and ends typing in the search box, whose field was laid out at the old one.
    var uiScale: CGFloat = 1 {
        didSet {
            guard uiScale != oldValue else { return }
            search.end()
            requestRender()
        }
    }
    /// The form's size in skin pixels, and the user's sizing of it.
    var sizing = AIMPSkinSizing()
    /// The refit being measured off the main thread (`refit`).
    var refits = Refits()
    struct Refits {
        /// A measure is out.
        var measuring = false
        /// What was asked while it was, measured once it lands.
        var asked: (pages: Bool, shown: Bool)?
        /// A frame was asked for while it was: drawn once it lands.
        var renderWaits = false
    }
    /// The part of the canvas anything is drawn in, in skin pixels: the window shows only this.
    /// A stacked skin hides units until asked for (Denon Classic Style shows its deck alone at the
    /// bottom of a 1745-pixel frame), and AIMP's window fits what is shown.
    private(set) var contentRect = CGRect(origin: .zero, size: AIMPSkinMainView.unskinnedSize)
    /// Device pixels per skin pixel the frame is drawn at: the UI size times the screen's backing
    /// scale, so text and what NullPlayer draws (the VU meters) are sharp. Capped at 2: a frame's
    /// cost grows with its area, about 3× at 2 and 11× at 4 over the installed skins (A4 3.2, the
    /// heaviest, past a 30 fps frame at 4); above 2 the frame is scaled up as before.
    var renderScale: CGFloat { min(Self.maximumRenderScale, max(1, uiScale * (window?.backingScaleFactor ?? 1))) }
    static let maximumRenderScale: CGFloat = 2

    /// What the window shows, in skin pixels.
    var displaySize: CGSize { contentRect.size }
    /// Whether the form draws anything, found when its layout is measured (a skin, page or panel
    /// change), not at each frame: the companion windows ask on every state change.
    private(set) var hasContent = false
    /// Set when the skin, its state or the form's size changes, so frames measure the content again
    /// until a measured one of the latest content shows.
    private(set) var contentDirty = true
    /// Which skin, and which change of what shows, a frame was asked for: a frame of a skin since
    /// replaced (even by one of the same name, re-imported) is dropped, and only a measured frame
    /// of the latest change settles the content.
    struct Generation: Equatable, Sendable {
        var skin = 0
        var content = 0
    }
    private(set) var generation = Generation()

    /// What shows may have moved: frames measure it until one of this change shows.
    func invalidateContent() {
        contentDirty = true
        generation.content += 1
    }
    /// What a load failure said, shown on the unskinned panel.
    var message: String? { didSet { if runtime == nil { needsDisplay = true } } }

    /// The frame last drawn, and when and how the next is.
    var drawnFrame: AIMPSkinFrame?
    /// The bounds the sizing band runs along (`resetCursorRects`, `mouseDown`): the view's, less
    /// the margin a skin draws its soft shadow or glow in (mostly transparent: `isSolid`). Clicks pass
    /// through those pixels to the window behind, so a band measured from the view's own edge
    /// showed the sizing cursor where a press could not reach it, and none on the visible border.
    private(set) var sizingBounds = NSRect.zero
    /// The view's size `sizingBounds` was measured at.
    private var sizingBoundsMeasuredAt = NSSize.zero
    /// How far in from each side of what the window shows the skin's visible edge is, in skin pixels
    /// (`AIMPSkinFrame.visibleEdgeInsets`), refreshed when the outline moves.
    private var visibleEdgeInsets = NSEdgeInsets()
    /// How far each side of the window lies outside the skin's visible edge, in window points: the
    /// soft shadow some skins draw around their frame. `WindowManager.dockingFrame(of:)` docks and
    /// snaps the skin's windows by what is left, as AIMP does.
    var dockingInsets: NSEdgeInsets {
        let e = visibleEdgeInsets
        return NSEdgeInsets(top: e.top * uiScale, left: e.left * uiScale, bottom: e.bottom * uiScale, right: e.right * uiScale)
    }
    /// The blur behind the window's translucent pixels (`AIMPSkinWindowContent`); nil for the probe's views.
    weak var glass: AIMPSkinGlassView?
    /// The skin `drawnFrame` was drawn for (`Generation.skin`).
    private var drawnFrameSkin = 0
    /// `drawnFrame`, while it is the current skin's: after a switch the old frame still shows until
    /// the new one is drawn, but a click must not reach the old skin's keys through the new runtime.
    var inputFrame: AIMPSkinFrame? { drawnFrameSkin == generation.skin ? drawnFrame : nil }
    let scheduler = AIMPSkinFrameScheduler()
    var pointerArea: NSTrackingArea?
    let hoverTip = AIMPSkinHoverTip()
    var interaction = AIMPSkinInteraction() { didSet { if interaction != oldValue { requestRender() } } }
    /// The press under way on one of the skin's targets.
    let press = AIMPSkinPress()
    /// The field the skin's quick search box types into.
    private(set) lazy var search = AIMPSkinSearchField(view: self)
    /// The deck and the skin's other windows alike drag through `WindowManager` (docking, snapping).
    var drag = SkinnedWindowDrag()
    /// How many rows the skin's playlist showed in the last frame (`AIMPSkinFrameFeedback.playlistRowsShown`).
    var playlistRowsShown: Int?
    /// The pointer in skin pixels, and the named rects of the last frame, for `IsActive`;
    /// `hoverNames` is what the pointer was last over, to redraw only on a change.
    var pointer = AIMPSkinFrameFeedback.Pointer.outside
    var hoverRects: [String: CGRect] = [:]
    var hoverNames: Set<String> = []
    /// The controls with pointer handlers the pointer is over, each with its `OnMouseLeave` (nil:
    /// none), run when the pointer goes or the control is no longer drawn.
    var pointerOverHandlers: [String: String?] = [:]
    let windowShadow = SkinWindowShadow()
    /// The size of the frame the shadow last followed, and when it was last pulled (`show`).
    private var shadowFrameSize: CGSize?
    private var shadowPulled = -Double.infinity
    var wheelStepper = ScrollWheelStepper()
    /// A trackpad's scroll over the skin's playlist not yet a whole row (`scrollWheel`).
    var playlistWheelRemainder: CGFloat = 0

    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override var acceptsFirstResponder: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        setAccessibilityIdentifier("AIMPSkinMainView")
        setAccessibilityRole(.group)
        registerForDraggedTypes([.fileURL])
    }

    // MARK: - Dropped files

    /// Files, folders, playlists or cue sheets dropped on any of the skin's windows join the
    /// playlist and the first of them plays, as on NullPlayer's classic windows (`PlaylistDrop`). A drop
    /// of nothing playable shows no copy cursor.
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { PlaylistDrop.operation(for: sender) }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        PlaylistDrop.gather(PlaylistDrop.urls(in: sender)) { tracks in
            let engine = WindowManager.shared.audioEngine
            let first = engine.playlist.count
            engine.appendTracks(tracks)
            if first < engine.playlist.count { engine.playTrack(at: first) }
        }
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        runtime?.updateClock()
        window?.makeFirstResponder(self)
        // A form's view gets its window after it measured its lists (`AIMPSkinFormWindowMaterializer`).
        if libraryArea != nil { reportLibraryArea() }
        guard let window else { return windowShadow.detach() }
        windowShadow.attach(to: window, name: formName.map { "aimp-\($0)" } ?? "aimp") { [weak self] in
            guard let self, let frame = self.drawnFrame else { return [] }
            return [frame.image.cropping(to: frame.imageRect(self.contentRect)) ?? frame.image]
        }
    }

    /// Draws now, outside the skin's tick (a resize follows the pointer frame by frame).
    func renderNow() { render(clock: scheduler.now) }

    /// On screen, or drawn for the probe (no window): a closed window's frames are seen by nobody.
    var isOnScreen: Bool { window?.isVisible ?? drawsWithoutWindow }
    /// Seen by the user: its window shown, not in the Dock, and not wholly covered; the probe's
    /// windowless views too. The skin's clock and its timer wakes run only while a window is.
    var isSeen: Bool {
        guard let window else { return drawsWithoutWindow }
        return window.isVisible && !window.isMiniaturized && window.occlusionState.contains(.visible)
    }
    /// Whether, with no window, the view counts as on screen: the probe's views do; a skin form's
    /// view waiting for its window (`AIMPSkinFormWindowMaterializer`) does not.
    var drawsWithoutWindow = true

    /// Draws the window's form at `clock` from the runtime's state; the runtime's tick calls this
    /// for every window once its scripts have run.
    func render(clock: Double) {
        guard let runtime else {
            drawnFrame = nil
            // The last skin's blur goes with it, and a mask still being made for it never shows.
            updateGlass()
            needsDisplay = true
            return
        }
        // A frame of what shows now waits for the size it shows at (`refit`).
        if refits.measuring { return refits.renderWaits = true }
        let drawn = runtime.host(drawnBy: self, clock: scheduler.probeClock ?? clock)
        let input = AIMPSkinFrameScheduler.RenderInput(skin: runtime.skin, size: sizing.canvas, form: formName, host: drawn, state: runtime.state,
                                                       interaction: interaction, scale: renderScale, measures: contentDirty,
                                                       generation: generation)
        scheduler.draw(input) { [weak self] output in
            guard let self, output.generation.skin == self.generation.skin else { return }
            self.show(output, clock: drawn.feedback.clock)
        }
    }

    /// Takes a drawn frame: what it tells the next one, its measured content, then shows it.
    private func show(_ output: AIMPSkinFrameScheduler.RenderOutput, clock: Double) {
        drawnFrame = output.frame
        drawnFrameSkin = output.generation.skin
        let libraryMoved = takeFeedback(output.feedback, clock: clock)
        let outlineMayMove = output.measured != nil || drawnFrameSize != shadowFrameSize
        // Read before `refreshSizingBounds` takes the new size: the glass mask is sized to the view too.
        let viewResized = bounds.size != sizingBoundsMeasuredAt
        shadowFrameSize = drawnFrameSize
        settleContent(output)
        // Against the crop this frame settled: reported against the one before, lists moved with
        // the crop fell outside it, and the browser came down and back up.
        if libraryMoved { reportLibraryArea() }
        // After the crop: the pointer is compared in the frame's skin pixels.
        leaveMouseHandlersNoLongerUnderPointer()
        needsDisplay = true
        // The view resized at the same frame size (a UI scale change on a screen whose frames are
        // already drawn at the cap, `renderScale`) moves the band too: it is in view points.
        if outlineMayMove || sizingBounds.isEmpty || viewResized {
            refreshSizingBounds()
            refreshVisibleEdges()
        }
        if outlineMayMove || viewResized { updateGlass() }
        followShadow(outlineMayMove: outlineMayMove, clock: clock)
    }

    /// The size of the frame drawn, in its pixels; nil with none.
    private var drawnFrameSize: CGSize? { (drawnFrame?.image).map { CGSize(width: $0.width, height: $0.height) } }

    /// What the frame tells the skin and the next frame: what `AutoHide` hid (for the skin's bindings;
    /// a change draws again), the hover rects, the playlist's rows, the library area, the gauges.
    /// True when the library area moved, for the caller to report once the frame's crop settles.
    private func takeFeedback(_ feedback: AIMPSkinFrameScheduler.Feedback?, clock: Double) -> Bool {
        runtime?.noteAutoHidden(drawnFrame?.autoHidden ?? [], by: self)
        if let rects = feedback?.hoverRects, rects != hoverRects { hoverRects = rects }
        notePlaylistRows(feedback?.playlistRows)
        let libraryMoved = noteLibraryArea(feedback?.libraryArea)
        runtime?.easeGauges(drawnFrame?.gauges ?? [:], drawnBy: self, clock: clock)
        return libraryMoved
    }

    /// Settled once a measured frame of the latest change shows (or there is no frame to measure);
    /// the window refits to a measure of the latest content only: an older render finishing after a
    /// resize would refit it to a size already replaced (`contentDirty` keeps the next one measuring).
    private func settleContent(_ output: AIMPSkinFrameScheduler.RenderOutput) {
        let latest = output.generation.content == generation.content
        if latest, output.measured != nil || output.frame == nil { contentDirty = false }
        guard let measured = output.measured, latest else { return }
        // The size first: a form's window opened on the content change is fitted and placed at it.
        let rect = measured.bounds ?? CGRect(origin: .zero, size: measured.size)
        if rect != contentRect {
            let crop = contentRect, viewBounds = bounds
            // The window refits from its docking frame before the crop, to its visible edges after:
            // a window docked below moves by both the frame's change and its inset's.
            let oldDocking = window.map(WindowManager.shared.dockingFrame(of:))
            contentRect = rect
            refreshVisibleEdges()
            delegate?.skinViewDidChangeDisplaySize(self, fromDockingFrame: oldDocking)
            // The pointer, still where it was in the window, is over another skin pixel now.
            repointAfterCropMove(from: crop, bounds: viewBounds)
            // The library browser follows the crop: a crop moved at the same size refits nothing
            // (`setFrameSize`), and lists that did not move are not reported by `show`.
            if libraryArea != nil { reportLibraryArea() }
        }
        if hasContent != (measured.bounds != nil) {
            hasContent = measured.bounds != nil
            // A form's window opened on this change is placed by its visible edges (`dockingInsets`).
            refreshVisibleEdges()
            delegate?.skinViewDidChangeContent(self)
        }
    }

    /// The outline the window's shadow follows moves when the layout does (a panel shown, a resize);
    /// reels, meters and lamps turning inside it do not move it. Worked out from the whole frame's
    /// transparency off the main thread, it was half a playing deck's CPU at 30 frames a second, so
    /// it follows layout changes, and at most once a second besides for anything a skin animates
    /// across its edge.
    private func followShadow(outlineMayMove: Bool, clock: Double) {
        guard outlineMayMove || clock - shadowPulled >= 1 else { return }
        shadowPulled = clock
        windowShadow.invalidateShape("redraw")
    }

    /// The rows the skin's playlist has room for, as just drawn; a change redraws once more, as the
    /// scroll bar's visibility follows it.
    private func notePlaylistRows(_ rows: Int?) {
        guard let rows, rows != playlistRowsShown else { return }
        playlistRowsShown = rows
        runtime?.notePlaylistRows(rows)
        requestRender()
    }

    /// The frame's library lists, kept when they move (a resize, a page turned) or their colours or
    /// the table's row spacing change; true then, for the caller to pass on (`reportLibraryArea`).
    private func noteLibraryArea(_ area: (rect: CGRect, colours: AIMPSkinControl.Library)?) -> Bool {
        // The row spacing a script gives the table moves the browser's rows without moving the area.
        let padding = AIMPSkinLibraryHost.rowPadding(skinState)
        guard area?.rect != libraryArea?.rect || area?.colours != libraryArea?.colours || padding != libraryRowPadding else { return false }
        libraryArea = area
        libraryRowPadding = padding
        return true
    }

    /// Tells the delegate where the library lists are in this view's points now.
    func reportLibraryArea() {
        guard let delegate else { return }
        guard let area = libraryArea, contentRect.width > 0, contentRect.height > 0 else {
            return delegate.skinView(self, didMoveLibraryArea: nil, colours: nil)
        }
        let x = bounds.width / contentRect.width, y = bounds.height / contentRect.height
        let rect = NSRect(x: (area.rect.minX - contentRect.minX) * x, y: (area.rect.minY - contentRect.minY) * y,
                          width: area.rect.width * x, height: area.rect.height * y).intersection(bounds)
        delegate.skinView(self, didMoveLibraryArea: rect.isEmpty ? nil : rect, colours: area.colours)
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        if libraryArea != nil { reportLibraryArea() }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        guard let frame = drawnFrame else { return drawUnskinned() }
        let image = frame.image
        context.saveGState()
        context.translateBy(x: 0, y: bounds.height)
        context.scaleBy(x: 1, y: -1)
        // A frame drawn at the screen's resolution fits as it is; one drawn smaller is scaled up.
        let exact = frame.scale == renderScale && frame.scale > 1
        context.interpolationQuality = exact || uiScale == uiScale.rounded() ? .none : .high
        context.draw(image.cropping(to: frame.imageRect(contentRect)) ?? image, in: bounds)
        context.restoreGState()
    }

    func drawUnskinned() {
        let panel = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 10, yRadius: 10)
        NSColor(white: 0.12, alpha: 1).setFill()
        panel.fill()
        NSColor(white: 0.3, alpha: 1).setStroke()
        panel.stroke()
        let text = message ?? "No AIMP skin selected.\nRight-click › Skins › AIMP › Load Skin…"
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor(white: 0.85, alpha: 1),
                                                         .paragraphStyle: style]
        let box = bounds.insetBy(dx: 16, dy: 0)
        let size = (text as NSString).boundingRect(with: box.size, options: .usesLineFragmentOrigin, attributes: attributes).size
        (text as NSString).draw(with: NSRect(x: box.minX, y: bounds.midY - size.height / 2, width: box.width, height: size.height),
                                options: .usesLineFragmentOrigin, attributes: attributes)
    }

    // MARK: - Hit testing, skin pixels

    func canvasPoint(_ event: NSEvent) -> CGPoint { canvasPoint(convert(event.locationInWindow, from: nil)) }

    func canvasPoint(_ point: NSPoint) -> CGPoint {
        guard bounds.width > 0, bounds.height > 0 else { return .zero }
        return CGPoint(x: contentRect.minX + point.x * contentRect.width / bounds.width,
                       y: contentRect.minY + point.y * contentRect.height / bounds.height)
    }

    /// How far in from the right and bottom edges the skin's visible pixels start, looked for along
    /// three lines across each edge (a notch or a rounded corner on one does not move the band), at
    /// most `farthest` view points in.
    /// Masks the blur to the pixels this frame draws, as it shows them (cropped as `draw` crops), or
    /// hides it when the frame draws nothing partly transparent. Run when the layout moves, as the
    /// window's shadow is (`followShadow`): reels and meters turning inside the outline move neither.
    /// Masks the blur behind the skin to the translucent pixels of the frame as shown. Worked out off
    /// the main thread from the frame's own alpha, and only when that alpha or the view's size
    /// changed: a full scan of the frame on the main thread at every outline change stalled the skin
    /// (ad-repo/nullplayer#848, Gilly Matt&Glossy's playlist scrolling).
    private func updateGlass() {
        guard let glass else { return }
        guard let frame = drawnFrame, let alpha = frame.alpha else {
            glassJob.latest += 1
            glassJob.signature = nil
            glass.isHidden = true
            return
        }
        let crop = frame.imageRect(contentRect), size = bounds.size
        glassJob.latest += 1
        let job = glassJob.latest, last = glassJob.signature
        Self.glassQueue.async {
            guard let plane = alpha.plane(in: crop) else { return }
            let signature = AIMPAlphaMask.signature(plane.bytes, width: plane.width, height: plane.height)
            let key = GlassJob.Key(signature: signature, size: size)
            guard key != last else { return }
            let mask = AIMPSkinGlassView.mask(plane: plane.bytes, width: plane.width, height: plane.height)
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, let glass = self.glass, job == self.glassJob.latest else { return }
                    self.glassJob.signature = key
                    if let mask {
                        glass.maskImage = NSImage(cgImage: mask, size: size)
                        glass.isHidden = false
                    } else {
                        glass.isHidden = true
                    }
                }
            }
        }
    }

    /// The glass mask being worked out (`updateGlass`): the latest asked, and what the shown mask
    /// was made from.
    private var glassJob = GlassJob()
    struct GlassJob {
        struct Key: Equatable, Sendable { let signature: Int; let size: CGSize }
        var latest = 0
        var signature: Key?
    }
    private static let glassQueue = DispatchQueue(label: "com.nullplayer.aimp.glass", qos: .userInitiated)

    func refreshSizingBounds() {
        let farthest = 40 * uiScale
        func inset(_ along: [CGFloat], _ point: (CGFloat, CGFloat) -> NSPoint) -> CGFloat {
            along.map { line in
                var step: CGFloat = 0
                while step < farthest, !isSolid(point(line, step)) { step += 1 }
                return step < farthest ? step : 0
            }.min() ?? 0
        }
        let rows = [0.25, 0.5, 0.75].map { bounds.height * $0 }, columns = [0.25, 0.5, 0.75].map { bounds.width * $0 }
        let right = inset(rows) { y, step in NSPoint(x: bounds.maxX - 0.5 - step, y: y) }
        let bottom = inset(columns) { x, step in NSPoint(x: x, y: bounds.maxY - 0.5 - step) }
        let new = NSRect(x: 0, y: 0, width: bounds.width - right, height: bounds.height - bottom)
        sizingBoundsMeasuredAt = bounds.size
        guard new != sizingBounds else { return }
        sizingBounds = new
        window?.invalidateCursorRects(for: self)
    }

    /// Measured in skin pixels from the frame, not the view's bounds: a form's view measures its
    /// first frames before its window exists, and the window is placed beside the deck by them.
    private func refreshVisibleEdges() {
        visibleEdgeInsets = drawnFrame?.visibleEdgeInsets(of: contentRect, farthest: 40) ?? NSEdgeInsets()
    }

    /// Whether the skin shows a mostly opaque pixel at `point` (view points): where its visible edge is.
    private func isSolid(_ point: NSPoint) -> Bool {
        guard let drawnFrame else { return bounds.contains(point) }
        return drawnFrame.isSolid(at: canvasPoint(point))
    }

    func isInside(_ point: NSPoint) -> Bool {
        guard let drawnFrame else { return bounds.contains(point) }
        return drawnFrame.isOpaque(at: canvasPoint(point))
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let local = superview.map({ convert(point, from: $0) }), bounds.contains(local) else { return super.hitTest(point) }
        // The quick search field while it types takes its own clicks, and the library browser over
        // the lists its clicks, scrolls and drags.
        if search.isTyping(at: local) || subviews.contains(where: { !$0.isHidden && $0.frame.contains(local) }) {
            return super.hitTest(point)
        }
        return isInside(local) ? self : nil
    }

    /// The fraction along a slider or seek bar under the pointer.
    func fraction(_ target: AIMPSkinTarget, at event: NSEvent) -> Double {
        let p = canvasPoint(event)
        if case .slider(_, true) = target.kind {
            return Double(1 - (p.y - target.rect.minY) / max(1, target.rect.height))
        }
        return Double((p.x - target.rect.minX) / max(1, target.rect.width))
    }
}

/// What an AIMP skin's view asks of the window controller showing the skin. The deck's view and every
/// form window's (`AIMPSkinFormWindowMaterializer`) have the same one.
@MainActor
protocol AIMPSkinMainViewDelegate: AnyObject {
    /// `view`'s library lists moved, in its points (nil: it shows none), in the skin's colours:
    /// NullPlayer's library browser goes over them (`AIMPSkinLibraryHost`).
    func skinView(_ view: AIMPSkinMainView, didMoveLibraryArea rect: NSRect?, colours: AIMPSkinControl.Library?)
    /// Items for the top of the context menu (the skin's companion windows).
    func companionMenuItems() -> [NSMenuItem]
    /// NullPlayer's menu like the one a key's `PopupMenu` names (`AIMPSkinMainWindowController.popupMenu`);
    /// nil where it has none. `clickedRow` is the playlist row a right-click was over; `window` the
    /// one the menu opens on.
    func menu(for popup: AIMPSkinPopup, clickedRow: Int?, in window: NSWindow?) -> NSMenu?
    /// What the skin playlist's keys do to its selection (Delete, Return): its menus' commands.
    var playlistCommands: AIMPSkinPlaylistMenuTarget { get }
    /// What `view` shows changed size: its window refits, carrying what docked against
    /// `oldDocking` (the window's docking frame before the change).
    func skinViewDidChangeDisplaySize(_ view: AIMPSkinMainView, fromDockingFrame oldDocking: NSRect?)
    /// Whether `view`'s form draws anything changed (measured with its frame, off the main thread).
    func skinViewDidChangeContent(_ view: AIMPSkinMainView)
}
