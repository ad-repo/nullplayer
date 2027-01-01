import CoreGraphics
import Foundation
import simd

/// Draws a skin's frames: the window's size worked out to the skin's, the program run, the tree
/// laid out and painted. The host sets the player's inputs and the content before each frame.
final class PlexampSkinStage {
    let skin: PlexampSkin
    let renderer: PlexampRenderer
    var content = PlexampSkinContent() {
        didSet {
            if content.cover !== oldValue.cover || content.artistCover !== oldValue.artistCover { applyPalette(of: content.cover, artist: content.artistCover) }
        }
    }
    /// Window points per skin point before the skin's scale rules: 1 in the harness, the desktop's 0.8 in
    /// the window (`PlexampSkinMetrics.compute`).
    var zoom = 1.0
    /// Window points at the top kept clear for the window's controls: the desktop's traffic lights
    /// (`desktopTopInset`), 0 without them.
    var topInset: CGFloat = 0
    /// Whether a skin without a `close` key gets the desktop's (`drawHostClose`): not in a shape, which has no window corner.
    var hasHostClose = true
    /// The traffic lights' band in Plexamp's window, measured with a probe skin: 28 points, whatever height the
    /// system's own title bar is (32 points on current macOS).
    static let desktopTopInset: CGFloat = 28
    /// The window is two halves, the player's and the queue's, each one of a shape's faces.
    var isHalved = false
    /// How far the page is pulled past its end, in skin points (a trackpad's rubber-band; 0 at rest): down past
    /// the player's top above 0, up past the below tree's end below 0.
    var pull: CGFloat = 0
    /// Whether the page is scrolled as far as it goes into the queue (a push up past it rubber-bands).
    var atPageEnd: Bool { hasBelow && belowHeight > 0 && scroll >= belowHeight - 0.5 }
    /// The desktop's round close button, in window points, while one is drawn (`drawHostClose`).
    private(set) var hostCloseRect: CGRect?
    private(set) var lastScene: PlexampScene?
    /// The skin's queue as last laid out: under the player (`below`) or in its column beside it; nil
    /// while neither shows.
    private(set) var lastBelow: PlexampScene?
    /// How far the page is scrolled up into the queue below the player, in the skin's points.
    var scroll: CGFloat = 0
    /// The queue's height as last laid out below the player: how far the page can scroll.
    private(set) var belowHeight: CGFloat = 0

    /// How the window was shared by the last frame; nil before the first.
    private(set) var layout: PlexampWindowLayout?
    /// How far the column's scrolling box is scrolled (`scrolls`), in the skin's points, and how far it can go.
    var columnScroll: CGFloat = 0
    private(set) var columnScrollMax: CGFloat = 0
    /// When the listener last scrolled the column: `follow` stays away for a few seconds after.
    var columnScrolledAt: Date?
    /// The column's scrolling box: its tree node, and its frame in the column's skin points.
    private(set) var scrollsBox: (node: PlexampNode, frame: CGRect)?
    /// The lyrics scrolled by the listener, and each list's rows and how far the last frame moved them (`holdLyrics`).
    var browsing: Browsing?
    var lyricRows: [ObjectIdentifier: (rows: PlexampLyricRows, offset: CGFloat)] = [:]
    /// How far each library list is scrolled, and those the last frame's nodes and program read (`noteLists`).
    var listViews: [String: PlexampListView] = [:]
    var askedLists: Set<String> = []
    /// The shelves the last frame had entries for, and those this frame has so far (each scene of a frame places its own).
    var shelvesUp: Set<ObjectIdentifier> = [], shelvesThisFrame: Set<ObjectIdentifier> = []
    /// The entries the last frame drew of each.
    var libraryRows: [String: Range<Int>] = [:]
    private var followTarget: Int?
    private var followGoal: CGFloat?

    init(skin: PlexampSkin, shaders: PlexampShaderRuntime? = PlexampShaderRuntime()) {
        self.skin = skin
        renderer = PlexampRenderer(skin: skin, shaders: shaders)
        applyPalette(of: nil)
    }

    var machine: PlexampMachine { skin.machine }

    /// Gives the program the colours of `cover` and of the `artist`'s picture, the cover's without one, whether or not the content draws it (`PlexampSkinPalette` reads a skin by
    /// the first without the second).
    func applyPalette(of cover: CGImage?, artist: CGImage? = nil) {
        machine.cover = PlexampCoverSampler(cover)
        let palette = PlexampArtPalette.compute(cover)
        for (i, c) in palette.colors.enumerated() { machine.inputs["art\(i)"] = .color(c) }
        machine.inputs["artAccent"] = .color(palette.accent)
        machine.inputs["artAspect"] = .float(palette.aspect)
        let theirs = artist.map { PlexampArtPalette.compute($0) } ?? palette
        for (i, c) in theirs.colors.enumerated() { machine.inputs["artist\(i)"] = .color(c) }
        machine.inputs["artistAccent"] = .color(theirs.accent)
        machine.inputs["artistAspect"] = .float(theirs.aspect)
    }

    func variant(for layoutSize: CGSize) -> PlexampTreeVariant {
        PlexampTreeVariant(landscape: Double(layoutSize.width) > Double(layoutSize.height) * skin.landscapeAt,
                                  regular: min(layoutSize.width, layoutSize.height) >= 500)
    }

    /// Where each `as` node was laid out, as `<name>X`… and `nodes.<name>` (`skins.md` § `as`). The
    /// program and the expressions read it from the next frame on, as they read anything a frame lays out.
    /// The player and a queue beside it are laid out apart but published in one space, the window's in skin
    /// points (`origin`, where the scene sits), so a skin can join them (Trinitron's tube across both);
    /// `merging` adds a second scene's to the first's.
    private func publish(_ scene: PlexampScene, origin: CGPoint = .zero, merging: Bool = false) {
        var nodes = merging ? publishedNodes() : [:]
        scene.visit { n in
            guard let name = n.node.properties["as"] as? String else { return }
            let r = n.frame.offsetBy(dx: origin.x, dy: origin.y)
            machine[name + "X"] = .float(Double(r.minX))
            machine[name + "Y"] = .float(Double(r.minY))
            machine[name + "W"] = .float(Double(r.width))
            machine[name + "H"] = .float(Double(r.height))
            nodes[name] = .record(["as": .string(name), "rect": .vector(SIMD4(r.minX, r.minY, r.width, r.height), 4),
                                   "size": .vector(SIMD4(r.width, r.height, 0, 0), 2),
                                   "center": .vector(SIMD4(r.midX, r.midY, 0, 0), 2),
                                   "x": .float(r.minX), "y": .float(r.minY), "w": .float(r.width), "h": .float(r.height),
                                   "hovered": .bool(false), "held": .bool(false)])
        }
        machine.externals["nodes"] = .record(nodes)
    }

    /// The nodes published last, by name: for `merging` to add to, and a tap's own (`t.node`).
    func publishedNodes() -> [String: PlexampValue] {
        guard case .record(let r)? = machine.externals["nodes"] else { return [:] }
        return r
    }

    /// `n` as the program knows it (`nodes.<as>`), or no node where it has no name.
    func published(_ n: PlexampSceneNode) -> PlexampValue {
        (n.node.properties["as"] as? String).flatMap { publishedNodes()[$0] } ?? .node(-1)
    }

    /// Whether the skin's queue goes under the player this frame.
    var hasBelow: Bool { (layout?.queueAt ?? .below) == .below && skin.package.json["below"] != nil }

    /// Whether the skin draws its own queue at all (under the player or beside it).
    var hasQueue: Bool { ![.none, .app].contains(layout?.queueAt ?? .below) && skin.package.json["below"] != nil }

    private lazy var queueAtExpression: ((PlexampMachine) -> PlexampValue)? = {
        guard let s = skin.package.json["queueAt"] as? String, s.hasPrefix("=") else { return nil }
        return try? PlexampSkinProgram.compileExpression(String(s.dropFirst()), machine: machine)
    }()

    /// `queueAt` worked out over the whole window's `width` and `height`, `beside` and `tv`.
    private func resolveQueueAt() -> PlexampQueuePlace {
        guard skin.package.json["below"] != nil else { return .app }
        if let e = queueAtExpression { return PlexampQueuePlace(rawValue: e(machine).whole) ?? .below }
        if let word = skin.package.json["queueAt"] as? String { return PlexampBuiltins.namedConstant(word).flatMap { PlexampQueuePlace(rawValue: $0.whole) } ?? .below }
        // With no `queueAt` a skin follows the listener's Side by side, unless it is stamped for a level before there was one.
        return machine.inputs["beside"].truth && (PlexampSkin.stampedLevel(skin.package.json) ?? 18) >= 18 ? .right : .below
    }

    /// The desktop's small round close button in the window's top right corner, for a skin with no `close` key in any of its trees,
    /// showing or not (skins.md § Actions `close`; asked of Plexamp 5.1.0-beta.6), as Plexamp desktop draws it (measured from its
    /// captures: centred 24 points in from the top and the right, a 26-point translucent dark disc in a light ring, a white down
    /// chevron). Only in a window with the traffic lights' band (`topInset`), as on the desktop.
    private func drawHostClose(window: CGSize, _ ctx: CGContext) {
        hostCloseRect = nil
        guard topInset > 0, hasHostClose, !skin.hasCloseKey else { return }
        let c = CGPoint(x: window.width - 24, y: 24)
        hostCloseRect = CGRect(x: c.x - 14, y: c.y - 14, width: 28, height: 28)
        ctx.saveGState()
        ctx.setFillColor(CGColor(srgbRed: 0.75, green: 0.75, blue: 0.76, alpha: 1))
        ctx.fillEllipse(in: CGRect(x: c.x - 14.2, y: c.y - 14.2, width: 28.4, height: 28.4))
        ctx.setFillColor(CGColor(srgbRed: 0.11, green: 0.11, blue: 0.12, alpha: 0.88))
        ctx.setBlendMode(.copy)
        ctx.fillEllipse(in: CGRect(x: c.x - 13, y: c.y - 13, width: 26, height: 26))
        ctx.setBlendMode(.normal)
        ctx.setStrokeColor(CGColor(gray: 1, alpha: 1))
        ctx.setLineWidth(1.8); ctx.setLineCap(.round); ctx.setLineJoin(.round)
        ctx.move(to: CGPoint(x: c.x - 4.6, y: c.y - 2.2))
        ctx.addLine(to: CGPoint(x: c.x, y: c.y + 2.4))
        ctx.addLine(to: CGPoint(x: c.x + 4.6, y: c.y - 2.2))
        ctx.strokePath()
        ctx.restoreGState()
    }

    /// One frame of the player for a window of `window` points at `pixelRatio` device pixels a point.
    func frame(window: CGSize, pixelRatio: Double) -> CGImage? {
        guard let ctx = Self.canvas(window, pixelRatio: pixelRatio),
              paint(window, pixelRatio: pixelRatio, isSplit: false, canvas: { _ in ctx }) else { return nil }
        return PlexampFrameClock.measure("image") { ctx.picture() }
    }

    /// The same frame in planes, for a shape: its backdrop, its player and its queue, each on a clear picture of its own, or
    /// (`isSplit` false) all on the `whole` one. `hasCover`: and the cover, as big as the face it is on. `spineAt`: and a sleeve's
    /// spine as it is at that time, or (`isStill`) with nothing moving.
    func planes(window: CGSize, pixelRatio: Double, isSplit: Bool = true, hasCover: Bool = false, spineAt: TimeInterval? = nil, isStill: Bool = false) -> PlexampPlanes? {
        var planes = PlexampPlanes()
        let (w, h) = Self.pixels(window, pixelRatio)
        var made: Set<PlexampPlane.Kind> = []
        let drawn = paint(window, pixelRatio: pixelRatio, isSplit: isSplit) { part in
            let kind = isSplit ? part : .whole
            guard let ctx = planes.add(kind, width: w, height: h) else { return nil }
            guard made.insert(kind).inserted else { return ctx }
            // The black Boxed's window has where a skin paints nothing (Glass's queue column) is the backdrop's.
            if kind == .backdrop || kind == .whole {
                ctx.setFillColor(CGColor(gray: 0, alpha: 1))
                ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            }
            Self.useWindowPoints(ctx, pixelRatio)
            return ctx
        }
        guard drawn else { return nil }
        padControls(planes)
        if isHalved, layout?.column == nil, let whole = planes[.whole] {
            // No queue to show: the cover is on its face.
            drawCover(in: CGRect(x: window.width / 2, y: 0, width: window.width / 2, height: window.height), whole.context)
        }
        if let spineAt { planes.add(spine.plane(for: window, pixelRatio: pixelRatio, content, at: spineAt, isStill: isStill), as: .spine) }
        if hasCover { planes.add(coverPlane(width: isHalved ? w / 2 : w, height: h), as: .cover) }
        return planes
    }

    private let spine = PlexampSpine()
    /// The cover's plane, kept while the cover and its size stay.
    private var keptCover: (plane: PlexampPlane, cover: CGImage?)?
    private func coverPlane(width: Int, height: Int) -> PlexampPlane? {
        if let kept = keptCover, kept.cover === content.cover, kept.plane.texture.width == width, kept.plane.texture.height == height { return kept.plane }
        guard let plane = PlexampPlane(width: width, height: height) else { return nil }
        Self.useWindowPoints(plane.context, 1)
        drawCover(in: CGRect(x: 0, y: 0, width: width, height: height), plane.context)
        keptCover = (plane, content.cover)
        return plane
    }

    /// Fills `rect` with the cover, its middle where the shapes differ, and the whole of it over that, darkened, where they
    /// differ much; dark with none.
    private func drawCover(in rect: CGRect, _ ctx: CGContext) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.clip(to: rect)
        ctx.setFillColor(CGColor(gray: 0.12, alpha: 1))
        ctx.fill(rect)
        guard let cover = content.cover, cover.width > 0, cover.height > 0 else { return }
        let fills = [rect.width / CGFloat(cover.width), rect.height / CGFloat(cover.height)].sorted()
        ctx.interpolationQuality = .high
        // Core Graphics draws a picture upright only with y up.
        ctx.translateBy(x: rect.midX, y: rect.midY)
        ctx.scaleBy(x: 1, y: -1)
        func draw(_ scale: CGFloat) {
            let size = CGSize(width: CGFloat(cover.width) * scale, height: CGFloat(cover.height) * scale)
            ctx.draw(cover, in: CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height))
        }
        draw(fills[1])
        guard fills[1] > fills[0] * 1.25 else { return }
        ctx.setFillColor(CGColor(gray: 0, alpha: 0.6))
        ctx.fill(CGRect(x: -rect.width / 2, y: -rect.height / 2, width: rect.width, height: rect.height))
        draw(fills[0])
    }

    /// Lays the faintest black there is under every control, all over it: macOS gives a click on a clear pixel to the
    /// window behind, so a queue row would take one on its words alone. Not one over most of the player, which would be a
    /// window again.
    private func padControls(_ planes: PlexampPlanes) {
        guard let layout, let player = lastScene else { return }
        func pad(_ kind: PlexampPlane.Kind, _ scene: PlexampScene, at origin: CGPoint, scroll: CGFloat) {
            guard let ctx = planes[kind]?.context else { return }
            let box = layout.column == nil ? nil : scrollsBox
            func walk(_ n: PlexampSceneNode) {
                ctx.saveGState()
                defer { ctx.restoreGState() }
                // Where it was drawn, which is where a press finds it but for a turned key's corners.
                if let move = n.drawnMove { ctx.concatenate(move.transform(about: n.frame, turned: true)) }
                if let box, box.node === n.node {
                    ctx.clip(to: box.frame)
                    ctx.translateBy(x: 0, y: -columnScroll)
                }
                if n.takesPress, n.frame.width * n.frame.height < scene.size.width * layout.metrics.layoutSize.height / 2 { ctx.fill(n.dragID == nil ? n.frame : n.dragReach) }
                n.children.forEach(walk)
            }
            ctx.saveGState()
            ctx.setBlendMode(.destinationOver)
            ctx.setFillColor(CGColor(gray: 0, alpha: 1.01 / 255))
            ctx.translateBy(x: origin.x, y: origin.y)
            ctx.scaleBy(x: layout.scale, y: layout.scale)
            ctx.translateBy(x: 0, y: -scroll)
            walk(scene.root)
            ctx.restoreGState()
        }
        let page = layout.metrics.layoutSize.height
        pad(.player, player, at: layout.player.origin, scroll: layout.column == nil ? scroll : 0)
        if let below = lastBelow { pad(.queue, below, at: layout.column?.origin ?? .zero, scroll: layout.column == nil ? scroll - page : 0) }
    }

    /// Runs the program, lays the player out and paints it with its queue beside or under it, each part on the canvas it
    /// is given; false where nothing could be drawn. `isSplit`: the backdrop has a canvas of its own.
    private func paint(_ window: CGSize, pixelRatio: Double, isSplit: Bool, canvas: (PlexampPlane.Kind) -> CGContext?) -> Bool {
        let layout = share(window)
        self.layout = layout
        renderer.windowScale = layout.scale
        (shelvesUp, shelvesThisFrame) = (shelvesThisFrame, [])
        if layout.column != nil { scroll = 0 }
        let variant = setWindowInputs(layout)
        PlexampFrameClock.measure("program") {
            updateBrowsing()
            setListInputs()
            machine.beginFrame()
            machine.runMain()
        }
        guard let tree = try? skin.tree(variant) else { return false }
        let pixelScale = pixelRatio * layout.metrics.scale
        let yoga = PlexampYogaConfig(pixelRatio: pixelScale)
        let scene = PlexampFrameClock.measure("scene") {
            PlexampScene(skin: skin, tree: tree.root, size: layout.metrics.layoutSize, content: content, pixelRatio: pixelScale,
                         hoveredEntry: hoveredEntry, topInset: topInset / layout.scale, listViews: listViews, yogaConfig: yoga)
        }
        let ownBackdrop = placeColumnBackdrop(tree, in: scene, layout, window: window, isSplit: isSplit, pixelScale: pixelScale, yoga: yoga)
        // The lists' eases run on this frame's clock, which the draw below starts too late for.
        renderer.motion.beginFrame(now: machine.inputs["realTime"].number)
        holdLyrics(scene)
        placeLists(scene)
        lastScene = scene
        publish(scene, origin: CGPoint(x: layout.player.minX / layout.scale, y: layout.player.minY / layout.scale))
        func surface(_ kind: PlexampPlane.Kind) -> Surface? {
            canvas(kind).map { Surface(cg: $0, window: window, scale: layout.scale, pixelScale: pixelScale) }
        }
        guard let backdrop = surface(.backdrop), let player = surface(.player) else { return false }
        if let column = layout.column {
            if let ownBackdrop { paintOwnBackdrop(ownBackdrop, column: column, on: backdrop) }
            paintPlayer(scene, at: layout.player.origin, backdrop: isSplit ? backdrop : nil, on: player)
            paintScrim(tree, column: column, on: backdrop)
            guard let queue = surface(.queue) else { return false }
            paintColumn(tree, column: column, on: queue)
        } else {
            guard paintBelow(scene, tree, size: layout.metrics.layoutSize, backdrop: isSplit ? backdrop : nil, on: player,
                             queue: { surface(.queue) }) else { return false }
        }
        drawHostClose(window: window, player.cg)
        [scene, lastBelow].compactMap { $0 }.forEach(renderer.placeUndrawn)
        noteLists([scene, lastBelow])
        return true
    }

    /// The player at `origin`; with a `backdrop` surface, that part of it there.
    private func paintPlayer(_ scene: PlexampScene, at origin: CGPoint, backdrop: Surface?, on surface: Surface, scroll: CGFloat = 0) {
        for (surface, pass) in backdrop.map({ [($0, PlexampPass.backdrop), (surface, .objects)] }) ?? [(surface, .whole)] {
            surface.region(at: origin) {
                renderer.draw(scene, content: content, in: surface.cg, pixelScale: surface.pixelScale, scroll: scroll, pull: pull, pass: pass)
            }
        }
    }

    /// What a frame is painted on: the window's context in window points, and the skin's scale on it.
    private struct Surface {
        let cg: CGContext
        let window: CGSize
        let scale: CGFloat
        /// Device pixels a skin point.
        let pixelScale: Double

        /// Draws `body` in the skin's points from `origin`.
        func region(at origin: CGPoint, _ body: () -> Void) {
            cg.saveGState()
            cg.translateBy(x: origin.x, y: origin.y)
            cg.scaleBy(x: scale, y: scale)
            body()
            cg.restoreGState()
        }
    }

    private var hoveredEntry: Int? { renderer.hoveredControl.map(\.entry) }

    /// The window shared between the player and its queue. `queueAt` alone reads the whole window (skins.md § `below`).
    private func share(_ window: CGSize) -> PlexampWindowLayout {
        let whole = PlexampSkinMetrics.compute(skin.json, window: window, zoom: zoom, topInset: topInset)
        machine.inputs["width"] = .float(Double(whole.layoutSize.width))
        machine.inputs["height"] = .float(Double(whole.layoutSize.height))
        if isHalved { machine.inputs["beside"] = .bool(true) }
        var queueAt = resolveQueueAt()
        // Its face is its own whatever the skin would do with one window.
        if isHalved, queueAt == .below { queueAt = .right }
        return PlexampWindowLayout(skin: skin, window: window, zoom: zoom, whole: whole, queueAt: queueAt, isHalved: isHalved, topInset: topInset)
    }

    /// The inputs that say what window the player has, and the tree it wears for it.
    private func setWindowInputs(_ layout: PlexampWindowLayout) -> PlexampTreeVariant {
        let size = layout.metrics.layoutSize
        var variant = variant(for: size)
        variant.beside = layout.column != nil
        variant.wantsBeside = machine.inputs["beside"].truth
        machine.inputs["queueAt"] = .int(max(0, layout.queueAt.rawValue))   // none of its own reads as below
        machine.inputs["width"] = .float(Double(size.width))
        machine.inputs["height"] = .float(Double(size.height))
        machine.inputs["landscape"] = .bool(variant.landscape)
        machine.inputs["portrait"] = .bool(!variant.landscape)
        machine.inputs["regular"] = .bool(variant.regular)
        machine.inputs["compact"] = .bool(!variant.regular)
        machine.inputs["queueScroll"] = .float(Double(columnScroll))
        return variant
    }

    /// The window's picture, black, its user space the window's points, y down.
    private static func canvas(_ window: CGSize, pixelRatio: Double) -> CGContext? {
        let (w, h) = pixels(window, pixelRatio)
        guard w > 0, h > 0, let ctx = CGContext.premultipliedSRGB(width: w, height: h, cleared: false) else { return nil }
        ctx.setFillColor(CGColor(gray: 0, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        useWindowPoints(ctx, pixelRatio)
        return ctx
    }

    private static func pixels(_ window: CGSize, _ pixelRatio: Double) -> (Int, Int) {
        (PlexampValue.pixels((window.width * pixelRatio).rounded()), PlexampValue.pixels((window.height * pixelRatio).rounded()))
    }

    /// Makes a new bitmap's user space the window's points, y down.
    static func useWindowPoints(_ ctx: CGContext, _ pixelRatio: Double) {
        ctx.translateBy(x: 0, y: CGFloat(ctx.height))
        ctx.scaleBy(x: CGFloat(pixelRatio), y: -CGFloat(pixelRatio))
    }

    /// The queue in its column.
    private func paintColumn(_ tree: PlexampSkin.Tree, column: CGRect, on surface: Surface) {
        let s = surface.scale
        lastBelow = tree.below.map {
            PlexampScene(skin: skin, tree: $0, size: CGSize(width: column.width / s, height: column.height / s), content: content,
                         pixelRatio: surface.pixelScale, hoveredEntry: hoveredEntry, topInset: topInset / s, padsTop: true, isOnOwnFace: isHalved, listViews: listViews)
        }
        belowHeight = 0
        guard let below = lastBelow else { return }
        holdLyrics(below)
        placeLists(below)
        scrollColumn(below)
        publish(below, origin: CGPoint(x: column.minX / s, y: column.minY / s), merging: true)
        let box = scrollsBox.map { (ObjectIdentifier($0.node), $0.frame, columnScroll, Self.fade(skin.package.json)) }
        surface.region(at: column.origin) {
            renderer.draw(below, content: content, in: surface.cg, pixelScale: surface.pixelScale, scrollBox: box)
        }
    }

    /// What is behind the queue's column (skins.md § `queueBackdrop`): with `own`, only what its tree draws.
    private var queueBackdrop: String { (skin.package.json["queueBackdrop"] as? String) ?? "continue" }

    /// The player's backdrop alone, laid out for the whole window (`size`, in the skin's points).
    private func windowBackdrop(_ tree: PlexampSkin.Tree, _ size: CGSize, pixelRatio: Double, yoga: PlexampYogaConfig) -> PlexampScene {
        PlexampScene(skin: skin, tree: tree.root, size: size, content: content, pixelRatio: pixelRatio, backdropOnly: true,
                     listViews: listViews, yogaConfig: yoga)
    }

    /// The column's backdrop, built once for the whole window and its library rows placed: taken into `scene` where the column
    /// shows the backdrop (`queueBackdrop` not `own`), else returned to be drawn under the player in planes (`isSplit` or
    /// `isHalved`: a shape can show the backdrop past the column). Nil where there is no column, or nothing to draw.
    private func placeColumnBackdrop(_ tree: PlexampSkin.Tree, in scene: PlexampScene, _ layout: PlexampWindowLayout, window: CGSize,
                                     isSplit: Bool, pixelScale: Double, yoga: PlexampYogaConfig) -> PlexampScene? {
        let takes = queueBackdrop != "own"
        guard layout.column != nil, takes || isSplit || isHalved else { return nil }
        let size = CGSize(width: window.width / layout.scale, height: window.height / layout.scale)
        let whole = windowBackdrop(tree, size, pixelRatio: pixelScale, yoga: yoga)
        placeLibraryRows(whole)
        guard takes else { return whole }
        scene.takeBackdrop(of: whole, at: layout.player.origin.applying(.init(scaleX: -1 / layout.scale, y: -1 / layout.scale)))
        return nil
    }

    /// The backdrop under the column of a queue with no ground of its own to show through it, drawn only near the column: the
    /// player draws its own backdrop over the rest, as Plexamp does (the oracle), so drawing this one under it too cost a
    /// window-wide blend a frame. 120 points is measured: this one shows through the player's edge that far (Contact 0.1
    /// worse against Plexamp clipped at the column), and a wider blur's reach is kept whole.
    private func paintOwnBackdrop(_ whole: PlexampScene, column: CGRect, on surface: Surface) {
        let ctx = surface.cg
        ctx.saveGState()
        ctx.clip(to: column.insetBy(dx: -max(120, renderer.blurReach(whole)), dy: 0))
        surface.region(at: .zero) { renderer.draw(whole, content: content, in: ctx, pixelScale: surface.pixelScale, pass: .columnBackdrop) }
        ctx.restoreGState()
    }

    /// The scrim behind the queue's column: the below tree's own fill and backdropBlur while it's beside, unless that tree has its own.
    private func paintScrim(_ tree: PlexampSkin.Tree, column: CGRect, on surface: Surface) {
        let json = skin.package.json, ctx = surface.cg
        let below = tree.below?.properties
        guard queueBackdrop == "scrim", below?["fill"] == nil, below?["backdropBlur"] == nil else { return }
        // The queue's whole face, past the column's margins.
        let column = isHalved ? CGRect(x: surface.window.width / 2, y: 0, width: surface.window.width / 2, height: surface.window.height) : column
        let blur = (json["queueScrimBlur"] as? NSNumber)?.doubleValue ?? 20
        if blur > 0.01 { renderer.drawBackdropBlur(frame: column, radius: 0, amount: blur, key: "queue scrim", PlexampDrawContext(cg: ctx, pixelScale: surface.pixelScale)) }
        ctx.setFillColor(PlexampRenderer.cg((json["queueScrim"] as? String).flatMap(PlexampColorLiteral.parseString) ?? 0x8000_0000))
        ctx.fill(column)
    }

    /// The player with the queue under it, laid out while it shows, and once to learn how far the page scrolls. False
    /// where the queue shows and there is nothing to draw it on.
    private func paintBelow(_ scene: PlexampScene, _ tree: PlexampSkin.Tree, size: CGSize, backdrop: Surface?, on surface: Surface,
                            queue: () -> Surface?) -> Bool {
        let needsBelow = hasBelow && (scroll > 0 || belowHeight == 0)
        let below = PlexampFrameClock.measure("below") {
            needsBelow ? tree.below.map { PlexampScene(skin: skin, tree: $0, size: CGSize(width: size.width, height: .nan),
                                                       content: content, pixelRatio: surface.pixelScale, hoveredEntry: hoveredEntry, listViews: listViews) } : nil
        }
        if let below {
            holdLyrics(below)
            placeLists(below)
        }
        if let below { belowHeight = below.contentHeight } else if !hasBelow { belowHeight = 0 }
        scroll = min(max(0, scroll), belowHeight)
        scrollsBox = nil
        lastBelow = below
        return PlexampFrameClock.measure("draw") {
            paintPlayer(scene, at: .zero, backdrop: backdrop, on: surface, scroll: scroll)
            guard let below, scroll > 0 else { return true }
            guard let queue = queue() else { return false }
            queue.region(at: .zero) {
                renderer.draw(below, content: content, in: queue.cg, pixelScale: queue.pixelScale, scroll: scroll - size.height, pull: pull)
            }
            return true
        }
    }

    private static func fade(_ json: [String: Any]) -> CGFloat { CGFloat((json["queueFade"] as? NSNumber)?.doubleValue ?? 0) }

    /// The column's scrolling box: the first marked `scrolls` that is laid out, or else the queue's
    /// repeat, its rows clipped to the column (skins.md § `scrolls`).
    private static func scrollingBox(_ scene: PlexampScene) -> PlexampSceneNode? {
        var marked: PlexampSceneNode?, repeatNode: PlexampSceneNode?
        scene.visit { n in
            if marked == nil, n.node.properties["scrolls"] as? Bool == true { marked = n }
            if repeatNode == nil, n.type == "repeat", (n.node.properties["of"] as? String ?? "queue") == "queue" { repeatNode = n }
        }
        return marked ?? repeatNode
    }

    /// Whether a column's scrolling box runs to the column's foot, inside its padding, as Plexamp shows all three cases: a list
    /// with no scrolling box; one its parents give no height (Lava's and Liquid's `flex: 1` box in a parent that doesn't grow
    /// lays out empty); and one whose rows reach past the column's foot (Canon's, with no `flex`, which then had none past its
    /// end to scroll to).
    private static func runsToFoot(_ box: PlexampSceneNode, _ frame: CGRect, in below: PlexampScene) -> Bool {
        box.node.properties["scrolls"] as? Bool != true || frame.height < 1 || frame.maxY > below.size.height
    }

    /// Bounds the column's scroll by its rows and keeps the row `follow` names in view, gliding there when
    /// it changes, not while the listener scrolls nor for 3 s after (skins.md § `follow`).
    private func scrollColumn(_ below: PlexampScene) {
        guard let box = Self.scrollingBox(below) else {
            scrollsBox = nil
            columnScroll = 0
            return
        }
        var frame = box.frame
        if Self.runsToFoot(box, frame, in: below) {
            frame.size.height = max(0, below.size.height - below.footPadding - frame.minY)
        }
        scrollsBox = (box.node, frame)
        var bottom = frame.maxY
        var rows: [PlexampSceneNode] = []
        func walk(_ n: PlexampSceneNode) {
            bottom = max(bottom, n.frame.maxY)
            if n.type == "repeat" { rows += n.children }
            n.children.forEach(walk)
        }
        box.children.forEach(walk)
        if box.type == "repeat" { rows = box.children }
        columnScrollMax = max(0, bottom - frame.maxY)

        var target: Int?
        switch box.node.properties["follow"] {
        case "current" as String: target = content.current
        case let s as String where s.hasPrefix("="): target = box.node.value("follow", machine: machine).map(\.whole)
        case let n as NSNumber: target = n.intValue
        default: break
        }
        if let target, target != followTarget {
            let first = followTarget == nil
            followTarget = target
            let quiet = columnScrolledAt.map { Date().timeIntervalSince($0) > 3 } ?? true
            if quiet, let row = rows.first(where: { $0.queueIndex == target }) {
                let goal = Self.followScroll(row: row.frame, box: frame, scroll: columnScroll,
                                             align: box.node.properties["followAlign"] as? String ?? "center")
                if first { columnScroll = goal } else { followGoal = goal }
            }
        }
        if let goal = followGoal {
            columnScroll += (goal - columnScroll) * 0.25
            if abs(goal - columnScroll) < 0.5 { columnScroll = goal; followGoal = nil }
        }
        if columnScrolledAt.map({ Date().timeIntervalSince($0) < 0.5 }) == true { followGoal = nil }
        columnScroll = min(max(0, columnScroll), columnScrollMax)
    }

    /// The scroll that puts `row` where `align` says in `box` (`center`, `start`, or `nearest`: only as far
    /// as it takes to show it).
    static func followScroll(row: CGRect, box: CGRect, scroll: CGFloat, align: String) -> CGFloat {
        switch align {
        case "start": return row.minY - box.minY
        case "nearest":
            if row.minY - scroll < box.minY { return row.minY - box.minY }
            if row.maxY - scroll > box.maxY { return row.maxY - box.maxY }
            return scroll
        default: return row.midY - box.midY
        }
    }
}
