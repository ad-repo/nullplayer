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
        playlistViewportShown = nil
        hasContent = false
        hasMeasured = false
        settledCanvas = nil
        search.end()
        sizing.load(runtime?.skin, form: formName, saved: runtime?.records?.size(form: formName))
        // A fixed form opens grown for what the skin shows at once; off the main thread, its first
        // frame waits for that (`refit`).
        refit(pages: false, shown: true, redraws: false)
        window?.invalidateCursorRects(for: self)
        hoverRects = [:]
        resizedSizes = [:]
        resizeFlips = [:]
        handlerRanAt = [:]
        // The old skin's controls under the pointer and its tooltip waiting to show are not the new one's.
        pointerOverHandlers = [:]
        hoverTip.point(at: "", screenPoint: .zero)
        if libraryArea != nil {
            libraryArea = nil
            reportLibraryArea()
        }
        contentRect = CGRect(origin: .zero, size: sizing.canvas)
        shownRect = contentRect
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
    /// The effects surfaces over the last frame's visualization displays (`AIMPSkinMainView+Effects`).
    var effects: [SkinEffectsSurfaceView] = []
    /// What the skin draws over them, on top; there only while they are.
    var effectsCover: AIMPSkinEffectsCoverView?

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
        /// Sizes a script set while it was, set once it lands (`place`).
        var placesWaiting: [(side: AIMPSkinFormSide, value: Double)] = []
    }
    /// The part of the canvas anything is drawn in, in skin pixels.
    private(set) var contentRect = CGRect(origin: .zero, size: AIMPSkinMainView.unskinnedSize)
    /// The part of the canvas the window shows, in skin pixels (`AIMPSkinSizing.shownRect`): the part
    /// drawn, or a fixed form's whole canvas.
    private(set) var shownRect = CGRect(origin: .zero, size: AIMPSkinMainView.unskinnedSize)
    /// Device pixels per skin pixel the frame is drawn at: the UI size times the screen's backing
    /// scale, so text and what NullPlayer draws (the VU meters) are sharp. Capped at 2: a frame's
    /// cost grows with its area, about 3× at 2 and 11× at 4 over the installed skins (A4 3.2, the
    /// heaviest, past a 30 fps frame at 4); above 2 the frame is scaled up as before. The decision
    /// is `AIMPSkinPolicy.renderScale`.
    var renderScale: CGFloat {
        AIMPSkinPolicy.renderScale(uiScale * (window?.backingScaleFactor ?? 1), canvas: sizing.canvas,
                                   cap: Self.maximumRenderScale)
    }
    static let maximumRenderScale: CGFloat = 2

    /// What the window shows, in skin pixels.
    var displaySize: CGSize { shownRect.size }

    /// Where the canvas's top-left corner stands on screen (y up) for a window whose top-left is at
    /// `windowTopLeft` showing `shown` of it (by default what it shows now): every place kept or
    /// worked out from the skin's windows is their canvases', as AIMP's windows are canvases.
    func canvasTopLeft(forWindowTopLeft windowTopLeft: NSPoint, showing shown: CGRect? = nil) -> NSPoint {
        let shown = shown ?? shownRect
        return NSPoint(x: windowTopLeft.x - shown.minX * uiScale, y: windowTopLeft.y + shown.minY * uiScale)
    }
    /// Where the window's top-left corner goes for the canvas's to stand at `canvasTopLeft`.
    func windowTopLeft(forCanvasTopLeft canvasTopLeft: NSPoint) -> NSPoint {
        NSPoint(x: canvasTopLeft.x + shownRect.minX * uiScale, y: canvasTopLeft.y - shownRect.minY * uiScale)
    }
    /// Whether the form draws anything, found when its layout is measured (a skin, page or panel
    /// change), not at each frame: the companion windows ask on every state change.
    private(set) var hasContent = false
    /// Whether what the skin shows has been measured since it loaded: its window's corner gives its
    /// canvas only then (`shownRect`). Once on, it stays on until the next skin, whatever it draws.
    private(set) var hasMeasured = false
    /// Set when the skin, its state or the form's size changes, so frames measure the content again
    /// until a measured one of the latest content shows.
    private(set) var contentDirty = true
    /// The canvas size of the measure the window last settled to (`settleContent`): the only size a
    /// frame it shows may be drawn at. A frame drawn at any other describes a layout not on screen,
    /// cropped and scaled to this one's window (stretched shrinking, its right and bottom cut off
    /// growing), so it is dropped whole, feedback and all, as `.wal` drops a frame of an old size.
    private(set) var settledCanvas: CGSize?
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
    /// Told each time a drawn frame shows.
    var onFrameShown: (() -> Void)?
    /// Told when a frame is adopted but none was drawn (`AIMPSkinRenderer.frame` nil): the skin's
    /// form shows nothing, and `onFrameShown`'s first-frame work does not apply.
    var onFrameAbsent: (() -> Void)?
    /// The colour links `drawnFrame` was drawn under.
    private(set) var drawnFrameLinks: [String: String] = [:]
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
    /// The playlist's viewport as the last frame drew it (`AIMPSkinFrameFeedback.playlistRowsShown` takes its rows).
    var playlistViewportShown: AIMPSkinPlaylistViewport?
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

    /// The window's coming to the front or leaving it: its form's `Active` moves (`AIMPSkinRuntime.keyWindowChanged`),
    /// and its playlist's selected rows change their look (`AIMPSkinPainter.listFocus`), as `WMPWidgetViews` redraws its selection.
    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        let center = NotificationCenter.default
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            center.removeObserver(self, name: name, object: window)
            if let newWindow {
                center.addObserver(self, selector: #selector(keyStateDidChange), name: name, object: newWindow)
            }
        }
    }

    @objc private func keyStateDidChange() {
        runtime?.keyWindowChanged()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        runtime?.updateClock()
        window?.makeFirstResponder(self)
        // A form's view gets its window after it measured its lists (`AIMPSkinFormWindowMaterializer`).
        if libraryArea != nil { reportLibraryArea() }
        layoutEffects()
        guard let window else { return windowShadow.detach() }
        windowShadow.attach(to: window, name: formName.map { "aimp-\($0)" } ?? "aimp") { [weak self] in
            guard let self, let frame = self.drawnFrame else { return [] }
            return [frame.image.cropping(to: frame.imageRect(self.shownRect)) ?? frame.image]
        }
    }

    /// Draws now, outside the skin's tick; `inPlace`, on the main thread before returning (`render`).
    func renderNow(inPlace: Bool = false) { render(clock: scheduler.now, inPlace: inPlace) }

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
    /// for every window once its scripts have run. `inPlace`: drawn and shown here, on the main
    /// thread, as `.wal` draws a new canvas in the transaction that sizes its window: a sizing drag's
    /// step (`resize`), so the window is the pointer's size before the next event. A frame then
    /// still on its way, of another size, is dropped as it lands (`show`).
    func render(clock: Double, inPlace: Bool = false) {
        guard let runtime else {
            drawnFrame = nil
            needsDisplay = true
            return
        }
        // A frame of what shows now waits for the size it shows at (`refit`).
        if refits.measuring { return refits.renderWaits = true }
        let drawn = runtime.host(drawnBy: self, clock: scheduler.probeClock ?? clock)
        let input = AIMPSkinFrameScheduler.RenderInput(skin: runtime.skin, size: sizing.canvas, form: formName, host: drawn, state: runtime.state,
                                                       interaction: interaction, windowIsKey: window?.isKeyWindow == true, scale: renderScale, measures: contentDirty,
                                                       presentation: sizing.drag == nil ? .settle : .dragStep, generation: generation)
        if inPlace {
            dispatchPrecondition(condition: .onQueue(.main))
            return deliver(AIMPSkinFrameScheduler.draw(input), clock: drawn.feedback.clock)
        }
        scheduler.draw(input) { [weak self] output in self?.deliver(output, clock: drawn.feedback.clock) }
    }

    /// The one way a drawn frame reaches `show`: a frame of a skin since replaced is dropped.
    private func deliver(_ output: AIMPSkinFrameScheduler.RenderOutput, clock: Double) {
        guard output.generation.skin == generation.skin else { return }
        show(output, clock: clock)
    }

    /// Takes a drawn frame: what it tells the next one, its measured content, then shows it. Internal
    /// so tests can hand it a frame that lands late.
    func show(_ output: AIMPSkinFrameScheduler.RenderOutput, clock: Double) {
        // Decided as it lands: the feedback taken below may change the skin's state.
        let latest = output.generation.content == generation.content
        let settles = settles(output, latest: latest)
        let adopted = output.size == settledCanvas || settles
        defer { traceResize(output, adopted: adopted) }
        guard adopted else { return }
        drawnFrame = output.frame
        drawnFrameLinks = output.links
        drawnFrameSkin = output.generation.skin
        let libraryMoved = takeFeedback(output.feedback, clock: clock)
        let outlineMayMove = output.measured || drawnFrameSize != shadowFrameSize
        // Read before `refreshSizingBounds` takes the new size.
        let viewResized = bounds.size != sizingBoundsMeasuredAt
        shadowFrameSize = drawnFrameSize
        if settles {
            settledCanvas = output.size
            settleContent(output)
        }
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
            refreshVisibleEdges(carryingDocked: true)
        }
        followShadow(outlineMayMove: outlineMayMove, clock: clock)
        layoutEffects()
        if drawnFrame != nil { onFrameShown?() } else { onFrameAbsent?() }
    }

    /// The size of the frame drawn, in its pixels; nil with none.
    private var drawnFrameSize: CGSize? { (drawnFrame?.image).map { CGSize(width: $0.width, height: $0.height) } }

    /// What the frame tells the skin and the next frame: what `AutoHide` hid (for the skin's bindings;
    /// a change draws again), the hover rects, the playlist's rows, the library area, the gauges.
    /// True when the library area moved, for the caller to report once the frame's crop settles.
    private func takeFeedback(_ feedback: AIMPSkinFrameScheduler.Feedback?, clock: Double) -> Bool {
        runtime?.noteAutoHidden(drawnFrame?.autoHidden ?? [], by: self, clock: clock)
        if let rects = feedback?.hoverRects, rects != hoverRects { hoverRects = rects }
        noteResized(feedback?.resizeRects ?? [:], clock: clock)
        notePlaylistViewport(feedback?.playlistViewport)
        let libraryMoved = noteLibraryArea(feedback?.libraryArea)
        runtime?.easeGauges(drawnFrame?.gauges ?? [:], drawnBy: self, clock: clock)
        return libraryMoved
    }

    /// The size each item with an `OnResize` handler was last drawn at, and the size before that.
    private var resizedSizes: [String: (now: CGSize, before: CGSize?)] = [:]
    /// How many times running each item has gone back to the size it had two changes ago, by its own
    /// handler's runs. A handler that sizes its own item back and forth would lay the window out frame
    /// after frame; past `resizeFlipLimit` such flips it no longer runs, until the item settles on a new
    /// size. An animation moves one way and never flips, so each of its steps, the last included, runs it.
    /// A change a user or a script made starts the count again, so repeated maximizes never stop it.
    private var resizeFlips: [String: Int] = [:]
    /// When each item's handler last ran, on the frame clock: a change drawn within
    /// `resizeEchoWindow` of it is the handler's own (a feedback loop flips every frame or two; a user's
    /// maximize and restore come seconds apart).
    private var handlerRanAt: [String: Double] = [:]
    static let resizeEchoWindow = 0.5
    static let resizeFlipLimit = 3

    /// Runs the `OnResize` handler of each item drawn at another size than last time (the first time
    /// it is drawn too), as AIMP runs it whenever the item's size changes: Soot's tree pane sizes its
    /// large cover to its height. An item not drawn keeps the size it had.
    private func noteResized(_ rects: [String: CGRect], clock: Double) {
        guard let runtime else { return }
        for (name, rect) in rects.sorted(by: { $0.key < $1.key }) {
            let last = resizedSizes[name]
            guard last?.now != rect.size else { continue }
            let driven = handlerRanAt[name].map { clock - $0 < Self.resizeEchoWindow } ?? false
            let flips = Self.flips(after: resizeFlips[name] ?? 0, from: last, to: rect.size, driven: driven)
            resizedSizes[name] = (rect.size, last?.now)
            resizeFlips[name] = flips
            guard flips <= Self.resizeFlipLimit, let handler = runtime.skin.index.resizeHandlers[name] else { continue }
            handlerRanAt[name] = clock
            runtime.runHandler(handler, sender: name, byUser: false)
        }
    }

    /// The flips counted once an item drawn at `last` is drawn at `size`: one more when its handler drew
    /// it (`driven`) and it goes back to the size before; none when it moves on to another, or a user or
    /// script drew it.
    nonisolated static func flips(after count: Int, from last: (now: CGSize, before: CGSize?)?, to size: CGSize, driven: Bool) -> Int {
        driven && last?.before == size ? count + 1 : 0
    }

    /// Settled once a measured frame of the latest change shows (or there is no frame to measure).
    /// The window refits to a measure of the latest content, or of an older change's frame drawn at
    /// the size the window has now: shown with the crop of the size before, it would be stretched
    /// over it (Analogue's page turn: its scripts move the layout while the first frames at the
    /// held size draw, and those land out of date). A frame drawn at an older size does not refit
    /// it: it would refit it to a size already replaced (`contentDirty` keeps the next one measuring).
    /// Called by `show` only for a settling frame (`settles`), which is the one decision.
    private func settleContent(_ output: AIMPSkinFrameScheduler.RenderOutput) {
        // Checked again, after the feedback: what it moved (`AutoHide`) invalidates the content.
        if output.generation.content == generation.content, output.measured || output.frame == nil { contentDirty = false }
        guard output.measured else { return }
        // The size first: a form's window opened on the content change is fitted and placed at it.
        let drawn = output.drawnBounds ?? CGRect(origin: .zero, size: output.size)
        let shown = sizing.shownRect(drawn: output.drawnBounds, size: output.size, form: formName != nil)
        if shown != shownRect {
            let crop = shownRect, viewBounds = bounds
            // The window refits from its docking frame before the crop, to its visible edges after:
            // a window docked below moves by both the frame's change and its inset's.
            let oldDocking = window.map(WindowManager.shared.dockingFrame(of:))
            shownRect = shown
            contentRect = drawn
            refreshVisibleEdges()
            let origin = window?.frame.origin
            delegate?.skinViewDidChangeDisplaySize(self, fromDockingFrame: oldDocking, shown: crop)
            if let origin, let now = window?.frame.origin { drag.windowOriginMoved(from: origin, to: now) }
            // The pointer, still where it was in the window, is over another skin pixel now.
            repointAfterCropMove(from: crop, bounds: viewBounds)
            // The library browser follows the crop: a crop moved at the same size refits nothing
            // (`setFrameSize`), and lists that did not move are not reported by `show`.
            if libraryArea != nil { reportLibraryArea() }
        } else if drawn != contentRect {
            // Drawn anew inside a window that holds still (a fixed form's whole canvas): it docks by
            // what it draws now, which the windows docked to it hear as a layout change.
            contentRect = drawn
            let edges = visibleEdgeInsets
            refreshVisibleEdges()
            if window?.isVisible == true, !NSEdgeInsetsEqual(edges, visibleEdgeInsets) {
                WindowManager.shared.postWindowLayoutDidChange()
            }
        }
        let firstMeasure = !hasMeasured
        hasMeasured = true
        // The deck's first measure ran with the main form active (`AIMPSkinRuntime.keyForm`); the key
        // form may now differ, and no window notification says so. Measure again with it.
        if firstMeasure, formName == nil { runtime?.keyWindowChanged() }
        if hasContent != (output.drawnBounds != nil) || firstMeasure {
            hasContent = output.drawnBounds != nil
            // A form's window opened on this change is placed by its visible edges (`dockingInsets`).
            refreshVisibleEdges(carryingDocked: true)
            delegate?.skinViewDidChangeContent(self)
        }
    }

    /// Whether the window settles to `output`'s size (`show`, then `settleContent`): a frame with
    /// nothing to measure, of the latest change; else a measured frame of the latest change, or one
    /// drawn at the size the canvas has now. A frame of a size since replaced would pull the window
    /// back to it.
    private func settles(_ output: AIMPSkinFrameScheduler.RenderOutput, latest: Bool) -> Bool {
        guard output.frame != nil else { return latest }
        return output.measured && (latest || output.size == sizing.canvas)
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

    /// The playlist's rows, room and measures, as just drawn; a change redraws once more, as the
    /// scroll bar's visibility follows it.
    private func notePlaylistViewport(_ viewport: AIMPSkinPlaylistViewport?) {
        guard let viewport, viewport != playlistViewportShown else { return }
        playlistViewportShown = viewport
        runtime?.notePlaylistViewport(viewport)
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
        guard let area = libraryArea, shownRect.width > 0, shownRect.height > 0 else {
            return delegate.skinView(self, didMoveLibraryArea: nil, colours: nil)
        }
        let rect = viewRect(area.rect)
        delegate.skinView(self, didMoveLibraryArea: rect.isEmpty ? nil : rect, colours: area.colours)
    }

    /// `skinRect` (skin pixels of the frame) in this view's points, within its bounds.
    func viewRect(_ skinRect: CGRect) -> NSRect {
        let x = bounds.width / shownRect.width, y = bounds.height / shownRect.height
        return NSRect(x: (skinRect.minX - shownRect.minX) * x, y: (skinRect.minY - shownRect.minY) * y,
                      width: skinRect.width * x, height: skinRect.height * y).intersection(bounds)
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        if libraryArea != nil { reportLibraryArea() }
        layoutEffects()
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        guard let frame = drawnFrame else {
            // With a runtime and no frame yet, nothing is drawn (the loader covers it), not the unskinned panel.
            if runtime == nil { drawUnskinned() }
            return
        }
        paint(frame.image, of: frame, in: context)
    }

    /// One of `frame`'s pictures, cropped and scaled to this view.
    func paint(_ image: CGImage, of frame: AIMPSkinFrame, in context: CGContext) {
        context.saveGState()
        context.translateBy(x: 0, y: bounds.height)
        context.scaleBy(x: 1, y: -1)
        // A frame drawn at the screen's resolution fits as it is; one drawn smaller is scaled up.
        let exact = frame.scale == renderScale && frame.scale > 1
        context.interpolationQuality = exact || uiScale == uiScale.rounded() ? .none : .high
        context.draw(image.cropping(to: frame.imageRect(shownRect)) ?? image, in: bounds)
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
        return CGPoint(x: shownRect.minX + point.x * shownRect.width / bounds.width,
                       y: shownRect.minY + point.y * shownRect.height / bounds.height)
    }

    /// Masks the blur to the pixels this frame draws, as it shows them (cropped as `draw` crops), or
    /// hides it when the frame draws nothing partly transparent. Run when the layout moves, as the
    /// window's shadow is (`followShadow`): reels and meters turning inside the outline move neither.
    func refreshSizingBounds() {
        let farthest = 40 * uiScale
        // How far in from the right and bottom edges the skin's visible pixels start, looked for along
        // three lines across each edge (a notch or a rounded corner on one does not move the band), at
        // most `farthest` view points in. A line that meets none does not count: Analogue's Mini Player is
        // a bar in a tall soft shadow, which the lowest line passes under.
        func inset(_ along: [CGFloat], _ point: (CGFloat, CGFloat) -> NSPoint) -> CGFloat {
            along.compactMap { line in
                var step: CGFloat = 0
                while step < farthest, !isSolid(point(line, step)) { step += 1 }
                return step < farthest ? step : nil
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
    /// first frames before its window exists, and the window is placed beside the deck by them. A
    /// window showing more than it draws (a fixed form's whole canvas) docks by its drawing, as one
    /// cropped to it would: the clear canvas around it is inset too, however wide.
    /// `carryingDocked`: where no refit follows to carry them (a skin's first measured frame finding
    /// its shadow margin, an outline that moved at the same size), the windows docked to the old
    /// visible edges follow the new ones (row 140: placed against the previous edges, they were
    /// left a margin off and no longer docked).
    private func refreshVisibleEdges(carryingDocked: Bool = false) {
        let oldDocking = carryingDocked ? window.map(WindowManager.shared.dockingFrame(of:)) : nil
        if let drawnFrame {
            let edge = drawnFrame.visibleEdgeInsets(of: contentRect, farthest: 40)
            visibleEdgeInsets = NSEdgeInsets(top: contentRect.minY - shownRect.minY + edge.top, left: contentRect.minX - shownRect.minX + edge.left,
                                             bottom: shownRect.maxY - contentRect.maxY + edge.bottom, right: shownRect.maxX - contentRect.maxX + edge.right)
        } else {
            visibleEdgeInsets = NSEdgeInsets()
        }
        if let oldDocking, let window, WindowManager.shared.dockingFrame(of: window) != oldDocking {
            delegate?.skinViewDidChangeDisplaySize(self, fromDockingFrame: oldDocking, shown: shownRect)
        }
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
        // The effects cover spans the whole view and takes no clicks itself, so it is not an interactive subview.
        if search.isTyping(at: local) || subviews.contains(where: { $0 !== effectsCover && !$0.isHidden && $0.frame.contains(local) }) {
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
    /// Items for the top of the context menu: the skin's companion windows, then its credits.
    func skinMenuItems() -> [NSMenuItem]
    /// NullPlayer's menu like the one a key's `PopupMenu` names (`AIMPSkinMainWindowController.popupMenu`);
    /// nil where it has none. `clickedRow` is the playlist row a right-click was over; `point` where it
    /// was, in `view`, which opens the menu (its window, and the effects menu of the display under it).
    func menu(for popup: AIMPSkinPopup, clickedRow: Int?, at point: NSPoint?, from view: AIMPSkinMainView) -> NSMenu?
    /// What the skin playlist's keys do to its selection (Delete, Return): its menus' commands.
    var playlistCommands: AIMPSkinPlaylistMenuTarget { get }
    /// Whether a playlist manager key shows or hides the playlist (`AIMPSkinMainWindowController`): false where
    /// the skin's deck shows it.
    var playlistManagerTogglesPlaylist: Bool { get }
    /// What `view` shows changed: its window refits, carrying what docked against `oldDocking` (the
    /// window's docking frame before the change), its canvas where it stood showing `oldShown`.
    func skinViewDidChangeDisplaySize(_ view: AIMPSkinMainView, fromDockingFrame oldDocking: NSRect?, shown oldShown: CGRect)
    /// Whether `view`'s form draws anything changed (measured with its frame, off the main thread).
    func skinViewDidChangeContent(_ view: AIMPSkinMainView)
    /// The pointer came over `view` or left it: the Mini Player's children show while it is over the
    /// Mini Player or one of them.
    func skinView(_ view: AIMPSkinMainView, pointerIsInside inside: Bool)
}
