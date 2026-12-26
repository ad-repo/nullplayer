import CoreGraphics
import Foundation
import simd

/// Draws a skin's frames: the window's size worked out to the skin's, the program run, the tree
/// laid out and painted. The host sets the player's inputs and the content before each frame.
final class PlexampSkinStage {
    let skin: PlexampSkin
    let renderer: PlexampRenderer
    var content = PlexampSkinContent() {
        didSet { if content.cover !== oldValue.cover { applyPalette() } }
    }
    /// A desktop window wears the landscape tree once it is this much wider than tall, unless the skin says.
    var landscapeAt = 1.3
    /// Window points per skin point before the skin's scale rules: 1 in the harness, the desktop's 0.8 in
    /// the window (`PlexampSkinMetrics.compute`).
    var zoom = 1.0
    /// Window points at the top kept clear for the window's controls: the desktop's traffic lights
    /// (`desktopTopInset`), 0 without them.
    var topInset: CGFloat = 0
    /// The traffic lights' band in Plexamp's window, measured with a probe skin: 28 points, whatever height the
    /// system's own title bar is (32 points on current macOS).
    static let desktopTopInset: CGFloat = 28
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
    private(set) var lastMetrics: PlexampSkinMetrics?
    /// How far the page is scrolled up into the queue below the player, in the skin's points.
    var scroll: CGFloat = 0
    /// The queue's height as last laid out below the player: how far the page can scroll.
    private(set) var belowHeight: CGFloat = 0

    /// Where the queue went this frame (skins.md § `queueAt`): 0 below, 1 right, 2 left, -1 none, -2 the
    /// app's own (NullPlayer's playlist).
    private(set) var queueAt = 0
    /// The player's part of the window and the queue's column, in window points; no column below.
    private(set) var playerRect: CGRect = .zero
    private(set) var columnRect: CGRect?
    /// How far the column's scrolling box is scrolled (`scrolls`), in the skin's points, and how far it can go.
    var columnScroll: CGFloat = 0
    private(set) var columnScrollMax: CGFloat = 0
    /// When the listener last scrolled the column: `follow` stays away for a few seconds after.
    var columnScrolledAt: Date?
    /// The column's scrolling box: its tree node, and its frame in the column's skin points.
    private(set) var scrollsBox: (node: PlexampNode, frame: CGRect)?
    private var followTarget: Int?
    private var followGoal: CGFloat?

    init(skin: PlexampSkin, shaders: PlexampShaderRuntime? = PlexampShaderRuntime()) {
        self.skin = skin
        renderer = PlexampRenderer(skin: skin, shaders: shaders)
        applyPalette()
    }

    var machine: PlexampMachine { skin.machine }

    private func applyPalette() {
        machine.cover = PlexampCoverSampler(content.cover)
        let palette = PlexampArtPalette.compute(content.cover)
        for (i, c) in palette.colors.enumerated() { machine.inputs["art\(i)"] = .color(c) }
        machine.inputs["artAccent"] = .color(palette.accent)
        machine.inputs["artAspect"] = .float(palette.aspect)
        for i in 0..<4 { machine.inputs["artist\(i)"] = machine.inputs["art\(i)"] }
        machine.inputs["artistAccent"] = .color(palette.accent)
        machine.inputs["artistAspect"] = .float(palette.aspect)
    }

    func variant(for layoutSize: CGSize) -> PlexampTreeVariant {
        let at = (skin.json["landscapeAt"] as? NSNumber)?.doubleValue ?? landscapeAt
        return PlexampTreeVariant(landscape: Double(layoutSize.width) > Double(layoutSize.height) * at,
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
            nodes[name] = .record(["rect": .vector(SIMD4(r.minX, r.minY, r.width, r.height), 4),
                                   "size": .vector(SIMD4(r.width, r.height, 0, 0), 2),
                                   "center": .vector(SIMD4(r.midX, r.midY, 0, 0), 2),
                                   "x": .float(r.minX), "y": .float(r.minY), "w": .float(r.width), "h": .float(r.height),
                                   "hovered": .bool(false), "held": .bool(false)])
        }
        machine.externals["nodes"] = .record(nodes)
    }

    /// The nodes already published this frame, for `merging` to add to.
    private func publishedNodes() -> [String: PlexampValue] {
        guard case .record(let r)? = machine.externals["nodes"] else { return [:] }
        return r
    }

    /// Whether the skin's queue goes under the player this frame.
    var hasBelow: Bool { queueAt == 0 && skin.package.json["below"] != nil }

    /// Whether the skin draws its own queue at all (under the player or beside it).
    var hasQueue: Bool { queueAt >= 0 && skin.package.json["below"] != nil }

    private lazy var queueAtExpression: ((PlexampMachine) -> PlexampValue)? = {
        guard let s = skin.package.json["queueAt"] as? String, s.hasPrefix("=") else { return nil }
        return try? PlexampSkinProgram.compileExpression(String(s.dropFirst()), machine: machine)
    }()

    /// `queueAt` worked out over the whole window's `width` and `height`, `beside` and `tv`.
    private func resolveQueueAt() -> Int {
        guard skin.package.json["below"] != nil else { return -2 }
        if let e = queueAtExpression { return e(machine).whole }
        if let word = skin.package.json["queueAt"] as? String { return PlexampBuiltins.namedConstant(word)?.whole ?? 0 }
        // With no `queueAt`, every skin follows the listener's Side by side: skins.md says only one written for
        // engine level 18 or later does, but Plexamp 5.0.1 puts CD Player and probe skins with none of its
        // markers beside too (the oracle, `reference/harness.md`).
        return machine.inputs["beside"].truth ? 1 : 0
    }

    /// The column's width in window points, as Plexamp's desktop lays it out (measured with probe skins and
    /// the nano at six sizes, `reference/harness.md` § *The oracle*): a share of the window, 38% by default
    /// and never under 320 window points, or `queueWidth` points at the whole window's scale in a landscape
    /// window and at the player's otherwise.
    // ponytail: the points rule is fitted to the measurements; the spec says only "points".
    private func columnWidth(_ window: CGSize, playerScale: CGFloat, wholeScale: CGFloat) -> CGFloat {
        switch skin.package.json["queueWidth"] {
        case let n as NSNumber:
            let at = (skin.json["landscapeAt"] as? NSNumber)?.doubleValue ?? landscapeAt
            let wide = Double(window.width) >= Double(window.height) * at
            return CGFloat(n.doubleValue) * (wide ? wholeScale : playerScale)
        case let s as String where s.hasSuffix("%"): return max(320, window.width * CGFloat(Double(s.dropLast()) ?? 38) / 100)
        default: return max(320, window.width * 0.38)
        }
    }

    /// The desktop's small round close button in the window's top right corner, for a skin showing no `close`
    /// key of its own (skins.md § Actions `close`), as Plexamp desktop draws it (measured from its captures:
    /// centred 24 points in from the top and the right, a 26-point translucent dark disc in a light ring, a
    /// white down chevron). Only in a window with the traffic lights' band (`topInset`), as on the desktop.
    private func drawHostClose(_ scene: PlexampScene, window: CGSize, _ ctx: CGContext) {
        hostCloseRect = nil
        guard topInset > 0 else { return }
        var hasClose = false
        scene.visit { if $0.type == "button", $0.node.properties["action"] as? String == "close" { hasClose = true } }
        guard !hasClose else { return }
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
        // `queueAt` alone reads the whole window (skins.md § `below`).
        let whole = PlexampSkinMetrics.compute(skin.json, window: window, zoom: zoom)
        machine.inputs["width"] = .float(Double(whole.layoutSize.width))
        machine.inputs["height"] = .float(Double(whole.layoutSize.height))
        queueAt = resolveQueueAt()
        playerRect = CGRect(origin: .zero, size: window)
        columnRect = nil
        if queueAt > 0 {
            // The player's scale is its part's, and its part is what the column leaves: settle both.
            // Each step swings back most of the last, so it is damped by half; a dozen settle it.
            var s = CGFloat(whole.scale)
            for _ in 0..<12 {
                let part = CGSize(width: max(1, window.width - columnWidth(window, playerScale: s, wholeScale: CGFloat(whole.scale))),
                                  height: window.height)
                s = (s + CGFloat(PlexampSkinMetrics.compute(skin.json, window: part, zoom: zoom).scale)) / 2
            }
            let cw = columnWidth(window, playerScale: s, wholeScale: CGFloat(whole.scale))
            // "A screen that would leave the player under 320 points beside it keeps the queue below."
            if window.width - cw >= 320, (window.width - cw) / s >= 320 {
                let onRight = queueAt == 1
                columnRect = CGRect(x: onRight ? window.width - cw : 0, y: 0, width: cw, height: window.height)
                playerRect = CGRect(x: onRight ? 0 : cw, y: 0, width: window.width - cw, height: window.height)
            } else {
                queueAt = 0
            }
        }
        machine.inputs["queueAt"] = .int(queueAt)
        if columnRect != nil { scroll = 0 }

        let metrics = PlexampSkinMetrics.compute(skin.json, window: playerRect.size, zoom: zoom)
        lastMetrics = metrics
        let size = metrics.layoutSize
        var variant = variant(for: size)
        variant.beside = columnRect != nil
        machine.inputs["width"] = .float(Double(size.width))
        machine.inputs["height"] = .float(Double(size.height))
        machine.inputs["landscape"] = .bool(variant.landscape)
        machine.inputs["portrait"] = .bool(!variant.landscape)
        machine.inputs["regular"] = .bool(variant.regular)
        machine.inputs["compact"] = .bool(!variant.regular)
        machine.inputs["queueScroll"] = .float(Double(columnScroll))
        PlexampFrameClock.measure("program") {
            machine.beginFrame()
            machine.runMain()
        }
        guard let tree = try? skin.tree(variant) else { return nil }
        let pixelScale = pixelRatio * metrics.scale
        let hoveredEntry = renderer.hoveredControl.map(\.entry)
        let scene = PlexampFrameClock.measure("scene") {
            PlexampScene(skin: skin, tree: tree.root, size: size, content: content, pixelRatio: pixelScale, hoveredEntry: hoveredEntry,
                         topInset: topInset / CGFloat(metrics.scale))
        }
        lastScene = scene
        publish(scene, origin: CGPoint(x: playerRect.minX / CGFloat(metrics.scale), y: playerRect.minY / CGFloat(metrics.scale)))
        let w = PlexampValue.pixels((window.width * pixelRatio).rounded()), h = PlexampValue.pixels((window.height * pixelRatio).rounded())
        guard w > 0, h > 0, let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.setFillColor(CGColor(gray: 0, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: CGFloat(pixelRatio), y: -CGFloat(pixelRatio))
        renderer.pixelScale = pixelScale
        let s = CGFloat(metrics.scale)
        func inRegion(_ origin: CGPoint, _ body: () -> Void) {
            ctx.saveGState()
            ctx.translateBy(x: origin.x, y: origin.y)
            ctx.scaleBy(x: s, y: s)
            body()
            ctx.restoreGState()
        }

        if let column = columnRect {
            let backdrop = (skin.package.json["queueBackdrop"] as? String) ?? "continue"
            if backdrop != "own" {
                // The player's backdrop runs on behind the whole window, the column's rows over it.
                let full = PlexampScene(skin: skin, tree: tree.root, size: CGSize(width: window.width / s, height: window.height / s),
                                        content: content, pixelRatio: pixelScale)
                // Only near the column: the player draws its own backdrop over the rest, as Plexamp does (the oracle),
                // so drawing this one under it too cost a window-wide blend a frame. 120 points is measured: this one
                // shows through the player's edge that far (Contact 0.1 worse against Plexamp clipped at the column),
                // and a wider blur's reach is kept whole.
                ctx.saveGState()
                ctx.clip(to: column.insetBy(dx: -max(120, renderer.blurReach(full)), dy: 0))
                inRegion(.zero) { renderer.draw(full, content: content, in: ctx, backdropOnly: true) }
                ctx.restoreGState()
                // The scrim is the below tree's own fill and backdropBlur while it's beside (skins.md § `queueBackdrop`),
                // unless that tree has its own.
                let below = tree.below?.properties
                if backdrop == "scrim", below?["fill"] == nil, below?["backdropBlur"] == nil {
                    let blur = (skin.package.json["queueScrimBlur"] as? NSNumber)?.doubleValue ?? 20
                    if blur > 0.01 { renderer.drawBackdropBlur(frame: column, radius: 0, amount: blur, key: "queue scrim", ctx) }
                    let scrim = (skin.package.json["queueScrim"] as? String).flatMap(PlexampColorLiteral.parseString) ?? 0x8000_0000
                    let c = PlexampColor.channels(scrim)
                    ctx.setFillColor(CGColor(srgbRed: c.x, green: c.y, blue: c.z, alpha: c.w))
                    ctx.fill(column)
                }
            }
            inRegion(playerRect.origin) { renderer.draw(scene, content: content, in: ctx, pull: pull) }
            let below = tree.below.map {
                PlexampScene(skin: skin, tree: $0, size: CGSize(width: column.width / s, height: column.height / s),
                             content: content, pixelRatio: pixelScale, hoveredEntry: hoveredEntry, topInset: topInset / s, padsTop: true)
            }
            if let below {
                scrollColumn(below)
                publish(below, origin: CGPoint(x: column.minX / s, y: column.minY / s), merging: true)
            }
            renderer.scrollBox = scrollsBox.map { (ObjectIdentifier($0.node), $0.frame, columnScroll, Self.fade(skin.package.json)) }
            if let below { inRegion(column.origin) { renderer.draw(below, content: content, in: ctx) } }
            renderer.scrollBox = nil
            belowHeight = 0
            lastBelow = below
            drawHostClose(scene, window: window, ctx)
            return ctx.makeImage()
        }

        // The queue under the player is laid out while it shows, and once to learn how far the page scrolls.
        let needsBelow = hasBelow && (scroll > 0 || belowHeight == 0)
        let below = PlexampFrameClock.measure("below") {
            needsBelow ? tree.below.map { PlexampScene(skin: skin, tree: $0, size: CGSize(width: size.width, height: .nan),
                                                       content: content, pixelRatio: pixelScale, hoveredEntry: hoveredEntry) } : nil
        }
        if let below { belowHeight = below.contentHeight } else if !hasBelow { belowHeight = 0 }
        scroll = min(max(0, scroll), belowHeight)
        scrollsBox = nil
        PlexampFrameClock.measure("draw") {
            inRegion(.zero) {
                renderer.draw(scene, content: content, in: ctx, scroll: scroll, pull: pull)
                if let below, scroll > 0 {
                    renderer.draw(below, content: content, in: ctx, scroll: scroll - size.height, pull: pull)
                }
            }
        }
        lastBelow = below
        drawHostClose(scene, window: window, ctx)
        return PlexampFrameClock.measure("image") { ctx.makeImage() }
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

    /// Bounds the column's scroll by its rows and keeps the row `follow` names in view, gliding there when
    /// it changes, not while the listener scrolls nor for 3 s after (skins.md § `follow`).
    private func scrollColumn(_ below: PlexampScene) {
        guard let box = Self.scrollingBox(below) else {
            scrollsBox = nil
            columnScroll = 0
            return
        }
        var frame = box.frame
        // A list with no scrolling box, or one its parents give no height (Lava's and Liquid's `flex: 1` box in a
        // parent that doesn't grow lays out empty), runs to the column's foot, inside its padding, as Plexamp shows both.
        if box.node.properties["scrolls"] as? Bool != true || frame.height < 1 {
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
            if quiet, let row = rows.first(where: { Int(PlexampBuiltins.member($0.entry ?? .void, "queueIndex").number) == target }) {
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
