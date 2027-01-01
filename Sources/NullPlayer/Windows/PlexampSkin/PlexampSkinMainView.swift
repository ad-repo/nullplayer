import AppKit

/// The Plexamp player's one view: it runs the skin a frame at a time (the host's inputs, the program,
/// the layout, the paint) and takes the pointer: a key's action or `onTap`, the seek bar, the volume,
/// a dial. Anywhere else a press drags the window.
///
/// The frames are drawn on a thread of their own (`frames`), so the main thread only sets a frame's inputs
/// and shows its picture. The stage and the skin's machine are the frame thread's while it draws: the main thread
/// reads the last frame's snapshot (`shown`) and leaves what it changes for the frame to be in (`change`). Only a
/// skin switch and a change of size wait for a frame, and a live resize's steps only for one near their size.
@MainActor
final class PlexampSkinMainView: NSView {
    /// Touched only here and in `change`, with no frame in flight.
    private var stage: PlexampSkinStage?
    /// The frame on screen, for the pointer, accessibility and the menus.
    var shown: PlexampFrameSnapshot?
    /// What the main thread changes of the skin while a frame is being drawn, for when it is in.
    private var changes: [(PlexampSkinStage) -> Void] = []
    /// What the skin's program asked for, done by the next tick.
    private var actions: [PlexampAction] = []
    let frames = DispatchQueue(label: "NullPlayer.PlexampFrames", qos: .userInteractive)
    /// What the frame thread is handed and hands back (`PlexampFrameState`).
    private let frameState = PlexampFrameState()
    /// A turned shape's frames between the skin's.
    let turns = PlexampTurns()
    /// Whether a frame is being drawn and not yet shown.
    private var inFlight = false
    let host = PlexampSkinHost()
    let sounds = PlexampSkinSounds()
    lazy var queueMenu = PlexampQueueMenuTarget()
    private var displayLink: CADisplayLink?
    /// What the pointer is doing: a press on a control and how it is moved (`PlexampSkinMainView+Pointer`).
    var gesture: Gesture = .idle
    /// The node two fingers are on, how far apart they are against where they began, and when they last moved.
    var pinch: (hit: Hit, scale: Double, at: TimeInterval)?
    /// A trackpad's swipe with hold of a node: where it began, how many points it has gone, what ends it, and the layout scale the
    /// node was held at, which its points are taken at (as `Hit.skin` keeps it) whatever the scale is by the time they are.
    var swiped: (from: NSPoint, by: CGFloat, rest: Timer?, scale: CGFloat)?
    /// The part of a step a dial has been dragged since its last whole one.
    var dialTurned = 0.0
    /// The control under the pointer.
    private(set) var hovered: PlexampRenderer.ControlKey?
    /// Which of its links the pointer is on.
    private var hoveredLink: Int?
    /// Asked to open the player's menu at a point in the view.
    var onMenu: ((NSPoint) -> Void)?
    /// Told the skin's name and its kept variables (`PlexampMachine.kept`) whenever one of them changes, and whether the user's
    /// change (`change`) made it rather than the program's frame.
    var onKept: ((_ skin: String, _ values: [String: Double], _ byUser: Bool) -> Void)?
    private var lastKept: [String: Double] = [:]

    /// What a press is doing. Each case is one transition's result; `mouseDragged` and `mouseUp` switch on it.
    enum Gesture {
        case idle
        /// A press on a key: a tap, or a drag that becomes a swipe or a hold.
        case key(Hit)
        /// A queue row dragged left and not yet let go: its queue index, how far it is pulled (0 and below) and its width.
        case swipe(index: Int, x: Double, width: Double)
        /// A queue row held and dragged to a new place: its queue index and how far it is moved, in points.
        case hold(index: Int, y: Double)
        /// A list of lyrics or of the library dragged along: where the pointer last was.
        case browse(PlexampSceneNode, last: NSPoint)
        /// A scroll bar held, and how far into its thumb.
        case scrollBar(Hit, grip: CGFloat)
        case seek(Hit)
        case volume(Hit)
        /// A volume with `knob` held: where the pointer last was, and whether it has moved far enough to be a drag.
        case knob(Hit, last: NSPoint, isTurning: Bool)
        /// A dial held: where the pointer last was on it, and whether it has moved far enough to be a drag.
        case dial(Hit, last: NSPoint, isTurning: Bool)
        /// A node with `drag` held (`PlexampSkinMainView+Drag`).
        case drag(PlexampNodeDrag)
        /// A part of the shape held, which goes on from there itself (`PlexampShapeMotion.drag`).
        case shape

        /// The control the press is on, for the frame to draw pressed; nil while a row is swiped or held.
        var pressedNode: PlexampSceneNode? {
            switch self {
            case .key(let h): return h.node.isControl ? h.node : nil
            case .scrollBar(let h, _), .seek(let h), .volume(let h), .knob(let h, _, _), .dial(let h, _, _): return h.node
            case .drag(let d): return d.hit.node
            case .idle, .swipe, .hold, .browse, .shape: return nil
            }
        }
    }

    /// A control under the pointer, and how a view point maps into the skin points its frame is in
    /// (the player's part or the queue's, scrolled), kept for the drag that follows.
    struct Hit {
        var node: PlexampSceneNode
        /// The dial `node` sits on, which a drag from it turns, and a view point as over that dial.
        var dial: (node: PlexampSceneNode, local: (NSPoint) -> CGPoint)?
        /// Whether the press takes hold of `node` by its `drag`, rather than press it.
        var isDrag = false
        /// A view point in the skin's own points, and as one over `node` where layout put it.
        var skin: (NSPoint) -> CGPoint
        var local: (NSPoint) -> CGPoint
    }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.contentsGravity = .resize
        layer?.backgroundColor = NSColor.black.cgColor
        host.onContentChange = { [weak self] in self?.needsFrame = true }
        setAccessibilityIdentifier("PlexampSkinMainView")
        setAccessibilityRole(.group)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) { nil }

    /// UI Size, as Plexamp desktop's Font Size: it zooms the skin inside the window, which keeps its size.
    var uiScale: CGFloat = 1 {
        didSet { drawFrame() }
    }
    /// Window points per skin point: Plexamp's Normal Font Size is 0.8 (skins.md § `scale`), at UI Size 100%.
    nonisolated static func zoom(_ uiScale: CGFloat) -> Double { 0.8 * Double(max(0.1, uiScale)) }

    /// Its name and settings are read here; its variables belong to the frame (`change`, `shown`).
    var skin: PlexampSkin? {
        didSet {
            settle()
            // A live runtime of the skin's own: its frames never wait on a shader compiling or running, and no
            // other skin's results are ever in it (pipelines are shared, `PlexampShaderPipelines`).
            areEdgesStale = true
            stage = skin.map { PlexampSkinStage(skin: $0, shaders: PlexampShaderRuntime(live: true)) }
            frameState.stage = stage
            sounds.package = skin?.package
            host.lyrics.isRead = skin?.readsLyrics ?? false
            host.library.requests = skin?.lists ?? [:]
            host.library.screenRequests = skin?.screens ?? [:]
            host.library.readsRecommendations = skin?.readsRecommendations ?? false
            host.readsPlays = skin?.readsPlays ?? false
            (host.readsArtistPicture, host.library.readsArtistPicture) = (skin?.readsArtistPicture ?? false, skin?.readsArtistPicture ?? false)
            host.owners.isRead = skin?.readsOwners ?? false
            turns.changed()
            lastKept = stage?.machine.kept ?? [:]
            shown = nil
            actions = []
            gesture = .idle
            // A swipe held on the last skin is over, and the place it would have sought to with it.
            dropSwipe()
            host.scrubPosition = nil
            pinch = nil
            hovered = nil
            accessibilityElements = [:]
            placeShapeControls()
            // Waited for: whether the skin draws a queue is asked as soon as it is worn (`SkinSurfaceRouter`).
            drawFrame(waiting: true)
            // A screen reader keeps the last skin's elements until told the layout changed.
            NSAccessibility.post(element: self, notification: .layoutChanged)
        }
    }

    /// What the window is shaped like. The window's own part is its controller's (`wearShape`), which sizes it after this.
    var shape = PlexampSkinShape.boxed {
        willSet {
            // A frame still on its way is settled while `shape` and `motion` still belong together: its side is kept for the old shape.
            if newValue != shape { settle() }
        }
        didSet {
            guard shape != oldValue else { return }
            // Still on its way when the shape changes: the side it was on is kept for the old shape, while `motion` is its.
            if let motion { oldValue.keepSide(of: motion) }
            turns.changed()
            seenInside = NSEdgeInsets()
            areEdgesStale = true
            fittedMeshes = nil
            outlining?.cancel()
            shapeShadow.outlineBounds = nil
            motion = shape.motionAsLeft(player: playerSize)
            if case .drag = gesture { change { PlexampNodeDrag.cancel($0.machine) } }
            gesture = .idle
            // A seek the shape change cancelled leaves no scrub behind (its release never comes).
            host.scrubPosition = nil
            // The next frame is another picture, even of a skin at rest.
            frameState.lastPixels = []
            shapeDidChange()
        }
    }
    /// What moves the worn shape by itself, if anything does, and when it last did.
    private(set) var motion: PlexampShapeMotion?
    private var movedAt = 0.0
    /// When the Scatter's pieces were last looked over (`cutScatter`).
    var cutAt = 0.0
    /// Changes the room round the player, where the body says it did, with the window following round a player that stays put.
    var changeRoom: (() -> Bool) -> Void = { _ = $0() }
    /// The bar and the resize corner a shaped window has in place of a title bar.
    let shapeControls = PlexampShapeControls()
    let shapeShadow = SkinWindowShadow()
    /// How far inside the player's own edges what is seen of it ends, and whether that is to be read again (`takeEdges`).
    var seenInside = NSEdgeInsets()
    var areEdgesStale = false
    /// The last frame drawn had the shape where the one before had it.
    var isShapeStill = false {
        didSet { if !isShapeStill || !oldValue { stillSince = ProcessInfo.processInfo.systemUptime } }
    }
    /// One let go of or turned over is still for a frame or two before it goes on: what is docked to it isn't to follow it there.
    private var stillSince: TimeInterval = 0
    private var isAtRest: Bool { isShapeStill && ProcessInfo.processInfo.systemUptime - stillSince > 0.15 }
    /// The seen edges are another's now: the docked windows follow.
    var onEdges: (() -> Void)?
    /// The meshes the window is fitted to, while it is, and what gives it another trim (`fitWindow`).
    var fittedMeshes: [PlexampShapeMesh]?
    /// The still shape's outline as last read (`fitWindow`), and what its controls were last placed for.
    var readOutline: (meshes: [PlexampShapeMesh], outline: [CGRect])?
    var controlsPlaced: (meshes: [PlexampShapeMesh], area: CGRect)?
    /// The outline about to be cut.
    var outlining: DispatchWorkItem?
    var onTrim: ((NSEdgeInsets) -> Void)?
    /// Puts the player at a frame its edges were dragged to, on the screen.
    var onResize: ((NSRect) -> Void)?
    /// The pointer is on an edge the player is sized by.
    var hasEdgeCursor = false
    lazy var pieceClose = PlexampPieceClose(target: self, action: #selector(closePiece))
    private var shadowTaken = Date.distantPast
    /// The picture on screen, which a shaped window's shadow takes its outline from.
    var shownSurface: IOSurface?
    /// The part of the shape the button went down on, for the drag that follows (`viewPoint`).
    var grip: [PlexampShapeMesh].Grip?
    /// An edge or the resize corner is being dragged: a live resize AppKit doesn't know of.
    var isDraggingCorner = false {
        didSet {
            guard !isDraggingCorner else { return unfitWindow() }
            if let motion { changeRoom { motion.makeRoom(spare: 0) } }
            drawFrame()
        }
    }
    override var inLiveResize: Bool { super.inLiveResize || isDraggingCorner }

    private var needsFrame = true
    /// Kept across `accessibilityChildren()` calls, by control, so VoiceOver's focus survives a frame;
    /// a new skin drops them.
    var accessibilityElements: [PlexampRenderer.ControlKey: PlexampSkinAccessibilityElement] = [:]

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        shapeDidChange()
        // The link holds the view until it is invalidated here, as the view leaves its window.
        displayLink?.invalidate()
        displayLink = nil
        NotificationCenter.default.removeObserver(self, name: NSWindow.didChangeOcclusionStateNotification, object: nil)
        windowVisibilityDidChange()
        guard let window else { return }
        NotificationCenter.default.addObserver(self, selector: #selector(windowVisibilityDidChange),
                                               name: NSWindow.didChangeOcclusionStateNotification, object: window)
        // In step with the display, at 60 fps while anything moves; a skin at rest draws a few times a second (`tick`).
        let target = DisplayLinkTarget()
        let link = displayLink(target: target, selector: #selector(DisplayLinkTarget.tick))
        target.view = self
        target.link = link
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    @objc private func windowVisibilityDidChange() {
        host.noteVisibility(window?.occlusionState.contains(.visible) == true)
        needsFrame = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        // Its own only: AppKit's for the tooltip are here too.
        trackingAreas.filter { $0.owner === self }.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self))
    }

    override func mouseMoved(with event: NSEvent) {
        shapeControls.pointerIsOver(true)
        let shapeCursor = lookAtShape(event)
        let v = viewPoint(event), under = hit(v), key = under.map { PlexampRenderer.key($0.node) }
        let link = under.flatMap { shown?.link(at: $0.local(v), in: $0.node) }
        if !shapeCursor { cursor(at: v, over: under, link: link).set() }
        guard key != hovered || link != hoveredLink else { return }
        (hovered, hoveredLink) = (key, link)
        drawFrame()
    }

    /// The cursor the skin gives a point over it, with no shape's cue (a drag's release wears it).
    func pointerCursor(at v: NSPoint) -> NSCursor {
        let under = hit(v)
        return cursor(at: v, over: under, link: under.flatMap { shown?.link(at: $0.local(v), in: $0.node) })
    }

    /// The pointer's look at a view point: what the topmost node there asks for, else `under`'s own.
    private func cursor(at v: NSPoint, over under: Hit?, link: Int?) -> NSCursor {
        let node = hit(v, on: { $0.cursor != nil })?.node ?? under?.node
        // A text whose plain words do nothing is a control for its links.
        if let node, node.type == "text", node.node.properties["cursor"] == nil, link == nil, node.textAction.isEmpty { return .arrow }
        switch node?.cursor {
        case "pointer"?: return .pointingHand
        case "grab"?: return .openHand
        case "grabbing"?: return .closedHand
        default: return .arrow
        }
    }

    override func mouseExited(with event: NSEvent) {
        shapeControls.pointerIsOver(false)
        lookAtShape(nil)
        (hovered, hoveredLink) = (nil, nil)
        NSCursor.arrow.set()
        drawFrame()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        areEdgesStale = true
        placeShapeControls()
        // A resize's steps don't wait for a frame while the last picture is near enough their size, stretched until the
        // next is in; the one being drawn may be. Any other change of size is drawn before it shows.
        // Here `settle` blocks the main thread on the frame thread: when the frame in flight has finished or the picture is
        // off by more than a sixth. A step the picture passes never waits.
        if inLiveResize, frameState.isFinished || !Self.passes(pictureSize, for: newSize) { settle() }
        drawFrame(waiting: !(inLiveResize && Self.passes(pictureSize, for: newSize)))
    }

    /// The window size the frame started last is for, and the one the picture on screen was drawn for.
    private var drawnSize = CGSize.zero
    private(set) var pictureSize = CGSize.zero

    /// Whether a picture drawn for one window size can stand in for another for a frame or two: within a sixth of it.
    nonisolated static func passes(_ picture: CGSize, for size: CGSize) -> Bool {
        abs(picture.width - size.width) <= size.width / 6 && abs(picture.height - size.height) <= size.height / 6
    }

    /// Device pixels a point. While the window is being resized (dragged, zoomed or going full screen) it is drawn at half
    /// a Retina screen's density, a quarter of the pixels, to keep up, and sharp again once it ends.
    nonisolated static func pixelRatio(backing: Double, resizing: Bool) -> Double { resizing ? max(1, backing / 2) : backing }

    override func viewDidEndLiveResize() {
        super.viewDidEndLiveResize()
        drawFrame()
    }

    /// In step with the display: the frame drawn since the last tick is shown now and the next one started. A frame
    /// still being drawn lets this tick pass, and comes in on its own (`showLateFrame`).
    /// What the skin asked for is done here and nowhere else.
    func tick() {
        if inFlight {
            guard frameState.isFinished else { return drawTurn() }
            settle()
        }
        // Here, not in `settle`: that runs in the middle of a change of the window too, which puts the docked windows back.
        if shape != .boxed, !inLiveResize, pictureSize == bounds.size, case .idle = gesture {
            // The window a tick after its edges: one let go of by them is still carried with the window for the rest of that turn.
            if areEdgesStale { if isAtRest || shape == .songShaped { takeEdges() } } else if fittedMeshes == nil { fitWindow() }
        }
        let asked = actions
        actions = []
        for action in asked { perform(action) }
        cutScatter()
        // Let go, a rubber-banded player springs back.
        if let stage, stage.pull != 0, ProcessInfo.processInfo.systemUptime - pulledAt > 0.08 {
            stage.pull = abs(stage.pull) < 0.5 ? 0 : stage.pull * 0.8
            drawFrame()
            return
        }
        // A skin can stop drawing (skins.md § *What a skin costs*): after a second of frames that came out the same,
        // draw a few times a second to notice what changes on its own, at once for anything the host says.
        if restingFrames >= Self.restFrames, !needsFrame, Date().timeIntervalSince(lastDrawn) < Self.restInterval { return }
        drawFrame()
    }

    /// A frame that took longer than a tick is shown, and the next started, as it comes in.
    private func showLateFrame() {
        guard inFlight, frameState.isFinished, window?.occlusionState.contains(.visible) == true else { return }
        tick()
    }

    /// The display link's: 60 frames a second at most.
    nonisolated static let tickInterval: TimeInterval = 1.0 / 60
    static let restInterval: TimeInterval = 0.25
    /// A second of them. Fewer stall a skin in the middle of a song: an analyzer of whole blocks (Starline Terminal's) often comes
    /// out the same a few frames running (#1386).
    nonisolated static let restFrames = 60
    /// The queue row a repeat drew for `index`, in skin points.
    func rowFrame(_ index: Int) -> CGRect? {
        var frame: CGRect?
        for scene in [shown?.below, shown?.scene].compactMap({ $0 }) where frame == nil {
            scene.visit { n in
                guard frame == nil, n.type == "repeat" else { return }
                frame = n.children.first { $0.queueIndex == index }?.frame
            }
        }
        return frame
    }

    /// The queue's row under a view point where no control is: any row of a list laid out as a column is swiped or moved
    /// (skins.md § *A play queue*).
    func queueRow(at v: NSPoint) -> Hit? {
        var rows: Set<ObjectIdentifier> = []
        for scene in [shown?.below, shown?.scene].compactMap({ $0 }) {
            scene.visit { n in
                guard n.type == "repeat", (n.node.style["flexDirection"] as? String ?? "column") == "column" else { return }
                for row in n.children where row.queueIndex != nil && !row.isOutOfReach && row.node.style["position"] as? String != "absolute" { rows.insert(ObjectIdentifier(row)) }
            }
        }
        return rows.isEmpty ? nil : hit(v, on: { rows.contains(ObjectIdentifier($0)) })
    }

    /// Where the pointer went down, and when (`holdToMove` after it).
    var pressedAt: NSPoint?
    var pressedTime: TimeInterval = 0
    /// The queue row being swiped out or held, as the frame draws it (`PlexampSkinContent.swipe`, `.held`).
    var swipe: (index: Int, x: Double, width: Double)? {
        if case .swipe(let index, let x, let width) = gesture { return (index, x, width) }
        return nil
    }
    var held: (index: Int, y: Double)? {
        if case .hold(let index, let y) = gesture { return (index, y) }
        return nil
    }
    /// When the trackpad last pulled the player past its top (`PlexampSkinStage.pull`).
    var pulledAt: TimeInterval = 0
    static let holdToMove: TimeInterval = 0.4
    /// How many frames in a row came out the same as the one before.
    private var restingFrames = 0
    private var lastDrawn = Date.distantPast

    func updateSpectrum(_ levels: [Float]) { host.spectrum = levels }

    /// Starts a frame on the frame thread with this moment's inputs, or, while one is being drawn, asks the next
    /// tick for one. `waiting` draws it before returning.
    func drawFrame(waiting: Bool = false) {
        guard waiting || !inFlight else { needsFrame = true; return }
        settle()
        guard let stage, bounds.width > 1, bounds.height > 1 else { return }
        showDragSeek(stage)
        refreshHeldVelocity(stage)
        let player = playerSize, flat = flatSize
        host.library.asked = stage.askedLists
        host.library.browsed = Set(stage.listViews.keys)
        host.library.drawn = stage.libraryRows
        host.library.startsAtCurrent = Set(stage.listViews.filter(\.value.startsAtCurrent).keys)
        for (name, view) in stage.listViews {
            if let rested = view.rested {
                host.library.rest(on: rested, of: name)
                stage.listViews[name]?.rested = nil
            }
        }
        let heldName = heldList
        for name in stage.listViews.keys { stage.listViews[name]?.isHeld = name == heldName }
        var content = host.update(stage.machine, window: flat, holds: stage.skin.holds)
        let meshes = motion?.meshes(player: player, moment(stage.machine)) ?? shape.meshes(player: player)
        if let fittedMeshes, fittedMeshes != meshes { unfitWindow() }
        // The whole player in one picture, or parted. In halves it is one, though a sleeve's outside shows neither.
        let isSplit = !shape.isHalved && !meshes.contains { $0.plane == .whole && $0.paint.isPlayer }, hasCover = meshes.contains { $0.plane == .cover }
        let spineAt = meshes.contains { $0.plane == .spine } ? ProcessInfo.processInfo.systemUptime : nil, isStill = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        content.swipe = swipe
        content.held = held
        stage.content = content
        stage.zoom = Self.zoom(uiScale)
        stage.isHalved = shape.isHalved
        stage.renderer.hoveredControl = hovered
        stage.renderer.hoveredLink = hoveredLink
        stage.renderer.pressedControl = gesture.pressedNode.map(PlexampRenderer.key)
        if case .dial(let h, let last, _) = gesture {
            stage.machine.inputs["dialTouch"] = .float(1)
            stage.machine.inputs["dialAt"] = .float(PlexampDial(h.node.node).at(h.local(last), in: h.node.frame))
        } else {
            stage.machine.inputs["dialTouch"] = .float(0)
        }
        let pixelRatio = Self.pixelRatio(backing: Double(window?.backingScaleFactor ?? 2), resizing: inLiveResize), size = bounds.size
        // Under a title bar (none in full screen) the skin keeps clear of Plexamp's band, not the system's height.
        let titled = window.map { $0.frame.height > $0.contentLayoutRect.height } ?? false
        // A shape has the band too, or the skin would sit too high on it.
        stage.topInset = titled || shape != .boxed ? PlexampSkinStage.desktopTopInset : 0
        stage.hasHostClose = shape == .boxed
        needsFrame = false
        inFlight = true
        drawnSize = size
        turns.isAhead = false
        let state = frameState
        state.stage = stage
        frames.async { [weak self] in
            guard let stage = state.stage else { return }
            let started = CFAbsoluteTimeGetCurrent()
            let image = meshes.isEmpty ? stage.frame(window: size, pixelRatio: pixelRatio) : nil
            let planes = meshes.isEmpty ? nil : stage.planes(window: flat, pixelRatio: pixelRatio, isSplit: isSplit, hasCover: hasCover, spineAt: spineAt, isStill: isStill)
            let isDrawn = image != nil || planes != nil
            let pixels = (planes?.pictures ?? [image]).map { $0?.dataProvider?.data }
            let same = isDrawn && pixels.count == state.lastPixels.count && zip(pixels, state.lastPixels).allSatisfy(PlexampRenderer.samePixels)
                && meshes == state.lastMeshes
            // One-frame inputs: lit for the frame after their event, then off.
            stage.machine.inputs["dialTick"] = .float(0)
            stage.machine.inputs["seekTap"] = .float(0)
            PlexampNodeDrag.clearEnd(stage.machine)
            let surface = same ? nil : image.flatMap(state.surface)
                ?? planes.flatMap { state.surface($0, on: meshes, player: flat, window: size, pixelRatio: pixelRatio) }
            // The baseline is what was last delivered: a frame that failed to render is drawn again when it comes once more.
            if isDrawn, same || surface != nil { (state.lastPixels, state.lastMeshes) = (pixels, meshes) }
            state.finish((surface, same, PlexampFrameSnapshot(stage, meshes: meshes), planes, stage.machine.takeActions()))
            let spent = CFAbsoluteTimeGetCurrent() - started
            state.log.note(spent, dropped: !same && isDrawn && surface == nil, same: same)
            // One that missed its tick isn't left to wait for the one after, or a frame a hair over a tick runs at half the rate.
            if spent > Self.tickInterval { DispatchQueue.main.async { self?.showLateFrame() } }
        }
        if waiting { settle() }
    }

    /// What a moving shape is told for the frame about to be drawn, from the inputs just set.
    private func moment(_ machine: PlexampMachine) -> PlexampShapeMoment {
        var accent = SIMD4<Double>(repeating: 0.8)
        if case .color(let c) = machine.inputs["artAccent"] { accent = PlexampColor.channels(c) }
        return PlexampShapeMoment(elapsed: sinceMoved(), aspect: skin?.faceAspect ?? PlexampSkin.plainAspect, progress: machine.inputs["progress"].number, loudness: host.loudness,
                                  accent: SIMD3(Float(accent.x), Float(accent.y), Float(accent.z)),
                                  isStill: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }

    /// The seconds since a moving shape was last moved on, and from now.
    func sinceMoved() -> Double {
        let now = ProcessInfo.processInfo.systemUptime
        defer { movedAt = now }
        return now - movedAt
    }

    /// Hides the shadow of a shape on the move, which would trail behind it; the picture with it, or the old outline would show
    /// until the next is in.
    func hideMovingShadow() {
        if !shapeShadow.isSuppressed { shapeShadow.shadowWindow.contentView?.layer?.contents = nil }
        shapeShadow.isSuppressed = true
    }

    /// Changes something of the skin's, for the next frame: now, or once the frame being drawn is in.
    func change(_ body: @escaping (PlexampSkinStage) -> Void) {
        if inFlight { changes.append(body) } else if let stage { body(stage); noteKept(stage, byUser: true) }
    }

    /// With no frame in flight: a key, or the program in the frame just in, may have changed a kept variable.
    private func noteKept(_ stage: PlexampSkinStage, byUser: Bool) {
        let kept = stage.machine.kept
        guard kept != lastKept else { return }
        lastKept = kept
        onKept?(stage.skin.name, kept, byUser)
    }

    /// Waits for the frame being drawn, if any, and shows it: its picture, its snapshot, whether the skin rests.
    func settle() {
        guard inFlight else { return }
        frames.sync {}
        let done = frameState.take()
        inFlight = false
        defer {
            let waited = changes
            changes = []
            if let stage {
                waited.forEach { $0(stage) }
                noteKept(stage, byUser: !waited.isEmpty)
            }
            // After the queued changes, which may have held the press again: a press whose screen is gone is let go last.
            letGoPressOfScreenGone()
        }
        guard var done else { return }
        turns.planes = done.planes
        if turns.isAhead, let meshes = shown?.meshes {
            // The shape has moved on since this one began: its skin goes on the next of the shape's own.
            done.shown?.meshes = meshes
            shown = done.shown
            isShapeStill = false
            restingFrames = 0
            frameState.lastPixels = []
            actions += done.actions
            return
        }
        let wasStill = isShapeStill
        isShapeStill = done.shown?.meshes == shown?.meshes
        // A turn that has run on past its release is kept where it comes to rest, not where it was let go.
        if isShapeStill, !wasStill { keepShapeSide() }
        if let snapshot = done.shown {
            let isMoving = motion != nil && shape.outlineInterval == nil && !shape.drawsShadow && snapshot.meshes != shown?.meshes
            if isMoving { hideMovingShadow() }
            shown = snapshot
            shapeShadow.isSuppressed = isMoving || shape.fitsWindow && fittedMeshes == nil
        }
        // A frame the same as the last is not shown again.
        if done.same {
            restingFrames += 1
            // An outline that has just come to rest: the last one taken was of it moving.
            if restingFrames == 1, shape.outlineInterval != nil { shapeShadow.invalidateShape("rest") }
        } else if let image = done.image {
            restingFrames = 0
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer?.contents = image
            let isNewSize = pictureSize != drawnSize
            pictureSize = drawnSize
            shownSurface = image
            CATransaction.commit()
            // An outline that moves is taken again now and then, not every frame: each is a copy of the picture.
            if isNewSize || shape.outlineInterval.map({ Date().timeIntervalSince(shadowTaken) > $0 }) == true {
                shadowTaken = Date()
                shapeShadow.invalidateShape(isNewSize ? "size" : "outline")
            }
        }
        lastDrawn = Date()
        actions += done.actions
    }

    // MARK: - Hit testing

    /// The list of lyrics, or of the library, under a view point that the listener can scroll.
    func browseList(at v: NSPoint) -> PlexampSceneNode? { hit(v, on: { !$0.isOutOfReach && ($0.node.browsesLyrics || $0.node.browsesLibrary || $0.node.shelf != nil) })?.node }

    /// A press's place over a node: by a tap's rule, and by a drag's (`PlexampFrameSnapshot.placement`).
    private typealias HitPlace = (tap: CGPoint, drag: CGPoint)
    /// The nodes down to the one found, the root first, and the dial it sits on.
    private typealias HitFound = (path: [PlexampSceneNode], dial: (node: PlexampSceneNode, above: [PlexampSceneNode])?)
    /// The topmost node that `takes` a press at its place, under `n`.
    private typealias HitSearch = (PlexampSceneNode, HitPlace, [PlexampSceneNode], (PlexampSceneNode, HitPlace) -> Bool) -> HitFound?

    /// The topmost control under a view point, else the node a press takes hold of: the last drawn wins, a child over its parent;
    /// in the queue's column, or under the player once the page is scrolled into it, the queue's.
    /// `isTarget`: what to look for in place of a control, by its tap frame alone.
    func hit(_ v: NSPoint, on isTarget: ((PlexampSceneNode) -> Bool)? = nil) -> Hit? {
        locate(v) { scene, at, search in
            if let isTarget {
                return search(scene.root, at, []) { isTarget($0) && $0.frame.contains($1.tap) }.map { (hit: $0, isDrag: false) }
            }
            // A slider's handle past its bar's end counts only where no control has the point: a key beside the bar keeps its edge.
            // A control has the press even under a node that drags (measured in Plexamp 5.1.0-beta.6).
            if let control = search(scene.root, at, [], { $0.isControl && $0.frame.contains($1.tap) })
                ?? search(scene.root, at, [], { $0.isControl && PlexampSliderHandle.reach(of: $0).contains($1.tap) }) {
                return (control, false)
            }
            return search(scene.root, at, []) { $0.dragID != nil && $0.dragReach.contains($1.drag) }.map { (hit: $0, isDrag: true) }
        }
    }

    /// The topmost node `isTarget` names that a drag takes hold of under a view point, by its drag reach alone, rotated or not.
    /// It looks for no control: over a button in a swipe strip, the strip is dragged (as a swipe has always done).
    func dragHit(_ v: NSPoint, on isTarget: @escaping (PlexampSceneNode) -> Bool) -> Hit? {
        locate(v) { scene, at, search in
            search(scene.root, at, []) { isTarget($0) && $0.dragID != nil && $0.dragReach.contains($1.drag) }.map { (hit: $0, isDrag: true) }
        }
    }

    /// The node `pick` finds under a view point, in the queue's column or on the page as the point places it.
    private func locate(_ v: NSPoint, _ pick: (PlexampScene, HitPlace, HitSearch) -> (hit: HitFound, isDrag: Bool)?) -> Hit? {
        guard let shown else { return nil }
        let s = shown.layout.scale
        let boxKey = shown.scrollsBox.map { ObjectIdentifier($0.node) }
        func enter(_ n: PlexampSceneNode, _ q: HitPlace) -> HitPlace {
            (q.tap.applying(shown.placement(of: n, turned: false).inverted()), q.drag.applying(shown.placement(of: n, turned: true).inverted()))
        }
        // The scrolled box's children lie further down in it by its scroll.
        func inside(_ n: PlexampSceneNode, _ q: HitPlace) -> HitPlace {
            guard ObjectIdentifier(n.node) == boxKey else { return q }
            return (CGPoint(x: q.tap.x, y: q.tap.y + shown.columnScroll), CGPoint(x: q.drag.x, y: q.drag.y + shown.columnScroll))
        }
        // `path`: the nodes down to the one found, the root first.
        func search(_ n: PlexampSceneNode, _ outside: HitPlace, _ above: [PlexampSceneNode], _ takes: (PlexampSceneNode, HitPlace) -> Bool) -> HitFound? {
            let q = enter(n, outside), path = above + [n]
            if ObjectIdentifier(n.node) == boxKey, shown.scrollsBox?.frame.contains(q.tap) != true { return nil }
            if n.node.browsesLibrary, !n.frame.contains(q.tap) { return nil }
            let isHeld = n.type != "dial" || !n.isDisabled && PlexampDial(n.node).holds(q.tap, in: n.frame)
            for child in n.children.reversed() {
                if let found = search(child, inside(n, q), path, takes) {
                    guard found.dial == nil, n.type == "dial", isHeld else { return found }
                    return (found.path, (node: n, above: above))
                }
            }
            guard isHeld, takes(n, q) else { return nil }
            return (path, nil)
        }
        func found(_ scene: PlexampScene?, origin: CGPoint, scroll: CGFloat) -> Hit? {
            let base = { (v: NSPoint) in CGPoint(x: (v.x - origin.x) / s, y: (v.y - origin.y) / s + scroll) }
            /// A view point over `n`, as its `above` ancestors and it place it: by a drag's rule or a tap's.
            func local(_ n: PlexampSceneNode, above: [PlexampSceneNode], isDrag: Bool) -> (NSPoint) -> CGPoint {
                { v in
                    let p = enter(n, above.reduce((base(v), base(v))) { inside($1, enter($1, $0)) })
                    return isDrag ? p.drag : p.tap
                }
            }
            guard let scene, let picked = pick(scene, (base(v), base(v)), search), let node = picked.hit.path.last else { return nil }
            let hit = picked.hit, isDrag = picked.isDrag
            return Hit(node: node, dial: hit.dial.map { (node: $0.node, local: local($0.node, above: $0.above, isDrag: false)) },
                       isDrag: isDrag, skin: base, local: local(node, above: Array(hit.path.dropLast()), isDrag: isDrag))
        }
        if let column = shown.layout.column {
            return column.contains(v) ? found(shown.below, origin: column.origin, scroll: 0)
                                      : found(shown.scene, origin: shown.layout.player.origin, scroll: 0)
        }
        let page = shown.layout.metrics.layoutSize.height
        if shown.below != nil, shown.scroll > 0, v.y / s >= page - shown.scroll {
            return found(shown.below, origin: .zero, scroll: shown.scroll - page)
        }
        return found(shown.scene, origin: .zero, scroll: shown.scroll)
    }

    /// Scrolls the page up into the queue, or back to the player (the `queue` key, skins.md § Actions);
    /// beside the player the queue already shows; NullPlayer's playlist where the skin draws none.
    func toggleQueue() {
        // The Diorama's queue is on its front.
        if shape != .diorama, turnShape() { return }
        guard shown?.hasQueue == true else {
            WindowManager.shared.togglePlaylist()
            return
        }
        change { stage in
            guard stage.hasBelow else { return }
            stage.scroll = stage.scroll == 0 ? min(stage.belowHeight, stage.layout?.metrics.layoutSize.height ?? 0) : 0
        }
        drawFrame()
    }

    func share(_ p: CGPoint, in n: PlexampSceneNode) -> Double {
        let vertical = n.node.properties["vertical"] as? Bool == true
        let v = vertical ? 1 - (p.y - n.frame.minY) / max(n.frame.height, 1) : (p.x - n.frame.minX) / max(n.frame.width, 1)
        return Double(min(1, max(0, v)))
    }

}

/// The display link's target. The link retains its target until it is invalidated, so the link holds this
/// proxy, which holds the view weakly and invalidates the link itself once the view is gone.
@MainActor
private final class DisplayLinkTarget: NSObject {
    weak var view: PlexampSkinMainView?
    weak var link: CADisplayLink?

    @objc func tick() {
        guard let view else { link?.invalidate(); return }
        if view.window?.occlusionState.contains(.visible) == true { view.tick() }
    }
}
