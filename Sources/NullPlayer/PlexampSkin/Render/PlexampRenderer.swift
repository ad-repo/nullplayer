import CoreGraphics
import Foundation
import ImageIO

/// Draws a laid-out scene into a Core Graphics context whose user space is the skin's points, y down
/// (`docs/plexamp/phase-0-decision-record.md` § *Shaders run on Metal; the compositor is Core Graphics*).
final class PlexampRenderer {
    let skin: PlexampSkin
    let shaders: PlexampShaderRuntime?
    /// Device pixels per skin point, for shaders and offscreen layers.
    var pixelScale: Double = 2
    private var shaderCache: [String: (signature: [PlexampValue], image: CGImage)] = [:]
    /// Each `feedback` node's last frame and each warp's program, kept across frames (`PlexampRenderer+Effects`).
    let effects = PlexampEffectsStore()
    private var pictures: [String: CGImage] = [:]
    private(set) var content = PlexampSkinContent()

    /// A control by its tree node and the queue entry it stands for: scene nodes are made afresh each
    /// frame, so the pointer's control is named this way.
    struct ControlKey: Hashable {
        var node: ObjectIdentifier
        var entry: Int
    }

    /// `entry` is the queue index for a node in a repeat's item, -1 outside one.
    static func key(_ n: PlexampSceneNode) -> ControlKey {
        ControlKey(node: ObjectIdentifier(n.node), entry: n.entry.map { Int(PlexampBuiltins.member($0, "queueIndex").number) } ?? -1)
    }

    /// The queue column's scrolling box: its rows drawn moved up by `offset`, clipped to it, and faded
    /// out over `fade` points at its foot (skins.md § `scrolls`, `queueFade`).
    var scrollBox: (node: ObjectIdentifier, frame: CGRect, offset: CGFloat, fade: CGFloat)?
    /// Drawing the backdrop alone: the root's own paint and the children laid over the whole of it that
    /// hold nothing to read or touch (skins.md § `queueBackdrop`).
    private var backdropOnly = false

    /// The control the pointer is over, and the one held down (`hovered`, `pressed`: in a control and
    /// everything inside it).
    var hoveredControl: ControlKey?
    var pressedControl: ControlKey?
    /// The states the node being drawn is in, inherited from the control round it.
    private var hovered = false
    private var pressed = false
    /// What moves from frame to frame (`PlexampMotion`), and how the repeat round the node moves its entries.
    let motion = PlexampMotion()
    private var repeatMove: (seconds: Double, curve: PlexampCurve)?
    /// The node being drawn flat into a picture of itself, for its 3D turn.
    private var flattening: PlexampSceneNode?

    init(skin: PlexampSkin, shaders: PlexampShaderRuntime? = PlexampShaderRuntime()) {
        self.skin = skin
        self.shaders = shaders
    }

    var machine: PlexampMachine { skin.machine }

    /// How far the page is scrolled up into the queue; a `fixed` node stays where it sits on the screen.
    private var scroll: CGFloat = 0

    func draw(_ scene: PlexampScene, content: PlexampSkinContent, in ctx: CGContext, scroll: CGFloat = 0,
              backdropOnly: Bool = false, pull: CGFloat = 0) {
        self.content = content
        self.scroll = scroll
        self.pull = pull
        motion.beginFrame(now: machine.inputs["realTime"].number)
        self.backdropOnly = backdropOnly
        defer { self.backdropOnly = false }
        ctx.saveGState()
        ctx.translateBy(x: 0, y: -scroll + self.pull)
        draw(scene.root, in: ctx)
        ctx.restoreGState()
    }

    /// How far the player is pulled past its top (`PlexampSkinStage.pull`): the skin moves down with it, and
    /// each `bleed` layer grows from its bottom edge to fill the gap (skins.md § `bleed`).
    private var pull: CGFloat = 0

    private static let readOrTouch: Set<String> = ["text", "button", "seek", "seekprint", "volume", "dial", "rating", "icon", "spinner", "repeat"]

    /// Absolute, at or past all four edges, and nothing in it to read or touch.
    private static func isBackdropLayer(_ n: PlexampSceneNode) -> Bool {
        let s = n.node.style
        guard s["position"] as? String == "absolute" else { return false }
        for edge in ["left", "right", "top", "bottom"] {
            guard let v = s[edge] as? NSNumber, v.doubleValue <= 0 else { return false }
        }
        func quiet(_ n: PlexampSceneNode) -> Bool {
            !readOrTouch.contains(n.type) && n.node.properties["role"] == nil && n.children.allSatisfy(quiet)
        }
        return quiet(n)
    }

    // MARK: - A node

    /// Sets what a node's expressions read: its entry and itself.
    private func enter(_ n: PlexampSceneNode) {
        var entry = n.entry ?? .void
        // `item.at`: the entry's place, eased from its old one to its new as the list moves, one track per
        // entry whichever repeat of the list draws it (skins.md § `repeat`).
        if case .record(var fields) = entry, let rel = fields["rel"], let move = repeatMove {
            let key = PlexampMotion.Key(node: ObjectIdentifier(motion), entry: Int(fields["queueIndex"]?.number ?? 0), property: "item.at")
            fields["at"] = motion.ease(key, to: .float(rel.number), seconds: move.seconds, curve: move.curve)
            entry = .record(fields)
        }
        machine.externals["item"] = entry
        guard skin.readsSelf else { return }
        let r = n.frame
        machine.externals["self"] = .record(["rect": .vector(SIMD4(r.minX, r.minY, r.width, r.height), 4),
                                             "size": .vector(SIMD4(r.width, r.height, 0, 0), 2),
                                             "center": .vector(SIMD4(r.midX, r.midY, 0, 0), 2),
                                             "x": .float(r.minX), "y": .float(r.minY), "w": .float(r.width), "h": .float(r.height),
                                             "hovered": .bool(false), "held": .bool(false)])
    }

    /// A property in the node's states: its `current` block in the playing row, then its `hovered`
    /// block under the pointer, over its own (`language.md` § *Hovered and current*). Instant: the
    /// spec's 0.15 s and 0.3 s easing is the transitions row's.
    private func value(_ n: PlexampSceneNode, _ key: String) -> PlexampValue? {
        guard let target = stateValue(n, key) else { return nil }
        guard let timing = PlexampMotionTiming.property(n.node, key) else { return target }
        let k = Self.key(n)
        return motion.ease(PlexampMotion.Key(node: k.node, entry: k.entry, property: key), to: target,
                           seconds: timing.seconds, curve: timing.curve)
    }

    private func stateValue(_ n: PlexampSceneNode, _ key: String) -> PlexampValue? {
        if hovered, let raw = n.node.blocks["hovered"]?[key] { return n.node.value("hovered." + key, raw: raw, machine: machine) }
        if PlexampBuiltins.member(n.entry ?? .void, "current").truth, let raw = n.node.blocks["current"]?[key] {
            return n.node.value("current." + key, raw: raw, machine: machine)
        }
        if machine.inputs["buffering"].truth, let raw = n.node.blocks["buffering"]?[key] {
            return n.node.value("buffering." + key, raw: raw, machine: machine)
        }
        return n.node.value(key, machine: machine)
    }

    func num(_ n: PlexampSceneNode, _ key: String) -> Double? {
        guard let v = value(n, key) else { return nil }
        if case .string = v { return nil }
        if case .void = v { return nil }
        return v.number
    }

    private func color(_ n: PlexampSceneNode, _ key: String) -> UInt32? { value(n, key).flatMap(PlexampNode.color) }

    static func cg(_ c: UInt32) -> CGColor {
        let v = PlexampColor.channels(c)
        return CGColor(srgbRed: v.x, green: v.y, blue: v.z, alpha: v.w)
    }

    func draw(_ n: PlexampSceneNode, in ctx: CGContext) {
        let outer = (hovered, pressed)
        if hoveredControl != nil || pressedControl != nil {
            let key = Self.key(n)
            if key == hoveredControl { hovered = true }
            if key == pressedControl { pressed = true }
        }
        defer { (hovered, pressed) = outer; machine.inputs["hovered"] = .bool(outer.0); machine.inputs["pressed"] = .bool(outer.1) }
        machine.inputs["hovered"] = .bool(hovered)
        machine.inputs["pressed"] = .bool(pressed)
        let outerMove = repeatMove
        defer { repeatMove = outerMove }
        enter(n)
        if n.type == "repeat" { repeatMove = PlexampMotionTiming.repeatMove(n.node) }
        var entrance = 1.0, fades = false
        if let spec = PlexampMotionTiming.entrance(n.node) {
            let k = Self.key(n)
            entrance = motion.entrance(PlexampMotion.Key(node: k.node, entry: k.entry, property: ""), seconds: spec.seconds, curve: spec.curve)
            fades = spec.fade
        }
        var opacity = (num(n, "opacity") ?? 1) * (fades ? entrance : 1)
        if let wanted = n.node.properties["waitFor"] as? String { opacity *= appearShare(n, waitFor: wanted) }
        guard opacity > 0.002, n.frame.width.isFinite else { return }
        let frame = n.frame
        if flattening !== n, (num(n, "rotateX") ?? 0) != 0 || (num(n, "rotateY") ?? 0) != 0 {
            drawTurned(n, frame: frame, entrance: entrance, ctx)
            return
        }
        ctx.saveGState()
        defer { ctx.restoreGState() }
        if scroll != 0, n.node.properties["fixed"] as? Bool == true { ctx.translateBy(x: 0, y: scroll) }
        if flattening !== n { applyTransform(n, frame: frame, entrance: entrance, ctx) }
        if pull != 0, n.node.properties["bleed"] as? Bool == true, frame.height > 0 {
            // Pulled down it grows from its bottom edge, pushed up from its top (skins.md § `bleed`).
            let edge = pull > 0 ? frame.maxY : frame.minY
            ctx.translateBy(x: 0, y: edge)
            ctx.scaleBy(x: 1, y: (frame.height + abs(pull)) / frame.height)
            ctx.translateBy(x: 0, y: -edge)
        }

        let blend = n.node.properties["blend"] as? String
        let shadow = color(n, "shadow").flatMap { ($0 >> 24) > 0 ? $0 : nil }
        if let blend, let mode = Self.blendModes[blend] { ctx.setBlendMode(mode) }
        if let shadow {
            let s = pixelScale
            ctx.setShadow(offset: CGSize(width: (num(n, "shadowX") ?? 0) * s, height: -(num(n, "shadowY") ?? 0) * s),
                          blur: (num(n, "shadowBlur") ?? 0) * s, color: Self.cg(shadow))
        }
        let layered = opacity < 0.998 || blend != nil || shadow != nil
        if layered {
            ctx.setAlpha(opacity)
            let reach = shadow == nil ? 0 : CGFloat((num(n, "shadowBlur") ?? 0) * 2 + abs(num(n, "shadowX") ?? 0) + abs(num(n, "shadowY") ?? 0))
            if let area = layerArea(n, reach: reach + CGFloat((num(n, "blur") ?? 0) * 3)) {
                ctx.beginTransparencyLayer(in: area, auxiliaryInfo: nil)
            } else {
                ctx.beginTransparencyLayer(auxiliaryInfo: nil)
            }
        }
        let radius = min(num(n, "radius") ?? 0, Double(min(frame.width, frame.height)) / 2)
        if let amount = num(n, "backdropBlur"), amount > 0.01 {
            drawBackdropBlur(frame: frame, radius: CGFloat(radius), amount: amount, ctx)
        }
        let body = { (c: CGContext) in
            self.paint(n, frame: frame, radius: CGFloat(radius), c)
            // A child that just left, animated, is drawn on its way out even when none is left.
            if !self.backdropOnly, n.type != "post", n.type != "feedback", n.type != "repeat" {
                self.drawExits(of: n, n.children, in: c)
            }
            // A `post` and a `feedback` draw their children themselves, into their own surfaces.
            guard !n.children.isEmpty, n.type != "post", n.type != "feedback" else { return }
            c.saveGState()
            if n.node.properties["clip"] as? Bool == true {
                c.addPath(CGPath(roundedRect: frame, cornerWidth: CGFloat(radius), cornerHeight: CGFloat(radius), transform: nil))
                c.clip()
            }
            let backdrop = self.backdropOnly
            self.backdropOnly = false
            if let box = self.scrollBox, box.node == ObjectIdentifier(n.node) {
                self.drawScrolled(n, in: box.frame, offset: box.offset, fade: box.fade, c)
            } else {
                if n.type == "repeat", !backdrop {
                    self.drawRepeat(n, self.ordered(n.children).filter { !backdrop || Self.isBackdropLayer($0) }, in: c)
                } else {
                    for child in self.ordered(n.children) where !backdrop || Self.isBackdropLayer(child) { self.draw(child, in: c) }
                }
            }
            self.backdropOnly = backdrop
            c.restoreGState()
        }
        if let amount = num(n, "blur"), amount > 0.01 {
            drawBlurred(frame: frame, amount: amount, ctx, body)
        } else {
            body(ctx)
        }
        if layered { ctx.endTransparencyLayer() }
    }

    /// What can carry paint outside the frames under a node: a transform, an entrance, a 3D turn, its own
    /// shadow or blur.
    /// Whether `scale` is the only thing that moves a node, in its properties and its state blocks.
    private static func onlyScales(_ node: PlexampNode) -> Bool {
        let keys = node.properties.keys.filter(movers.contains) + node.blocks.values.flatMap { $0.keys.filter(movers.contains) }
        return keys.allSatisfy { $0 == "scale" }
    }

    private static let movers: Set<String> = ["translateX", "translateY", "rotate", "scale", "rotateX", "rotateY", "animate", "shadow", "blur"]

    /// The area a layered node and everything in it paints, `reach` points wider, to bound its transparency
    /// layer: Core Graphics makes a layer as large as the clip, most often the whole window, and composites
    /// all of it when the layer ends (the most of a heavy skin's frame, `PlexampFrameCostTests`). Nil, for
    /// an unbounded layer, when something under it can paint outside its frames (`movers`, particles, the
    /// scrolling queue, a scrolled page).
    private func layerArea(_ n: PlexampSceneNode, reach: CGFloat) -> CGRect? {
        guard scroll == 0, n.type != "particles" else { return nil }
        func moves(_ node: PlexampNode) -> Bool {
            node.properties.keys.contains(where: Self.movers.contains)
                || node.blocks.values.contains { $0.keys.contains(where: Self.movers.contains) }
        }
        /// Where one node paints: its frame, and a text's lines past it either way as aligned, its glyphs past their line.
        func painted(_ m: PlexampSceneNode) -> CGRect {
            guard m.type == "text" else { return m.frame }
            let f = m.frame
            let text = m.text ?? PlexampText.layout(m.textWords, m.textStyle, maxWidth: f.width)
            let em = CGFloat(m.textStyle.size)
            return f.insetBy(dx: -max(0, text.size.width - f.width) - em, dy: -max(0, text.size.height - f.height) - max(em, text.lineHeight))
        }
        /// Where a node and everything in it paint, or nil when that can't be known before drawing. A node
        /// that only scales (a key pressed in) paints its own area grown about its centre by today's scale.
        func extent(_ m: PlexampSceneNode) -> CGRect? {
            guard m.type != "particles", scrollBox?.node != ObjectIdentifier(m.node) else { return nil }
            var area = painted(m)
            for k in m.children {
                guard let e = extent(k) else { return nil }
                area = area.union(e)
            }
            guard moves(m.node) else { return area }
            guard Self.onlyScales(m.node) else { return nil }
            let s = CGFloat(max(1, abs(num(m, "scale") ?? 1)))
            let c = CGPoint(x: m.frame.midX, y: m.frame.midY)
            return CGRect(x: c.x + (area.minX - c.x) * s, y: c.y + (area.minY - c.y) * s,
                          width: area.width * s, height: area.height * s)
        }
        var area = painted(n)
        for k in n.children {
            guard let e = extent(k) else { return nil }
            area = area.union(e)
        }
        guard scrollBox?.node != ObjectIdentifier(n.node), area.width.isFinite, area.height.isFinite else { return nil }
        // A stroke's half and an icon's overhang past its box.
        return area.insetBy(dx: -reach - 4, dy: -reach - 4)
    }

    /// Each parent's children that come in with `animate`, as last drawn, and those on their way out.
    private var lastAnimated: [ControlKey: [ControlKey: PlexampSceneNode]] = [:]
    private var exiting: [ControlKey: [(node: PlexampSceneNode, start: Double)]] = [:]

    /// A node that came in with `animate` as its `when` turned on goes the same way as it turns off: drawn
    /// where it was last, fading out and sliding back to its `from` (skins.md § `animate`: `exit`, on by default).
    private func drawExits(of parent: PlexampSceneNode, _ kids: [PlexampSceneNode], in ctx: CGContext) {
        let pid = Self.key(parent)
        var now: [ControlKey: PlexampSceneNode] = [:]
        for k in kids where PlexampMotionTiming.entrance(k.node) != nil { now[Self.key(k)] = k }
        let before = lastAnimated[pid] ?? [:]
        guard !now.isEmpty || !before.isEmpty || exiting[pid] != nil else { return }
        lastAnimated[pid] = now.isEmpty ? nil : now
        let t = machine.inputs["realTime"].number
        var out = exiting[pid] ?? []
        for (key, old) in before where now[key] == nil && Self.exits(old.node) { out.append((old, t)) }
        out = out.filter { e in PlexampMotionTiming.entrance(e.node.node).map { t - e.start < $0.seconds } ?? false }
        exiting[pid] = out.isEmpty ? nil : out
        for e in out {
            guard let spec = PlexampMotionTiming.entrance(e.node.node) else { continue }
            let p = spec.curve.at(min(1, max(0, (t - e.start) / max(spec.seconds, 0.01))))
            ctx.saveGState()
            ctx.translateBy(x: spec.from.x * CGFloat(p), y: spec.from.y * CGFloat(p))
            ctx.setAlpha(spec.fade ? 1 - p : 1)
            ctx.beginTransparencyLayer(auxiliaryInfo: nil)
            draw(e.node, in: ctx)
            ctx.endTransparencyLayer()
            ctx.restoreGState()
        }
    }

    /// Whether a node with `animate` leaves animated: unless its `exit` is `false`.
    private static func exits(_ node: PlexampNode) -> Bool {
        ((node.properties["animate"] as? [String: Any])?["exit"] as? Bool) != false
    }

    /// Each repeat's rows as last drawn, by queue index, and the rows gliding, arriving and leaving.
    private var lastRows: [ObjectIdentifier: [Int: PlexampSceneNode]] = [:]
    private var gliding: [ObjectIdentifier: [Int: (from: CGPoint, start: Double)]] = [:]
    private var arriving: [ObjectIdentifier: [Int: (from: CGFloat, start: Double)]] = [:]
    private var leaving: [ObjectIdentifier: [(node: PlexampSceneNode, to: CGFloat, start: Double)]] = [:]

    /// A repeat's entries as the list moves (skins.md § `repeat`: `animate`, 0.3 s along `inOut` by default):
    /// one that stays glides from its old place to its new, one that arrives slides in from past the edge the
    /// rest moved away from and fades in, and one that goes slides on out and fades away. A repeat whose item
    /// reads `item.at` places its entries itself, and `"animate": false` turns it off.
    private func drawRepeat(_ n: PlexampSceneNode, _ kids: [PlexampSceneNode], in ctx: CGContext) {
        let id = ObjectIdentifier(n.node)
        func index(_ k: PlexampSceneNode) -> Int { Int(PlexampBuiltins.member(k.entry ?? .void, "queueIndex").number) }
        var rows: [Int: PlexampSceneNode] = [:]
        for k in kids { rows[index(k)] = k }
        let previous = lastRows[id] ?? [:]
        lastRows[id] = rows
        guard let move = PlexampMotionTiming.repeatMove(n.node), let item = n.node.item, !Self.readsAt(item), !previous.isEmpty else {
            kids.forEach { drawSwiped($0, in: ctx) }
            return
        }
        let now = machine.inputs["realTime"].number
        func progress(_ start: Double) -> Double { move.curve.at(min(1, max(0, (now - start) / max(move.seconds, 0.01)))) }
        var glides = gliding[id] ?? [:], arrivals = arriving[id] ?? [:], leavers = leaving[id] ?? []
        // Where the rows that stayed moved, for the edge the others come in from and go out past.
        var shift: CGFloat = 0
        for (q, k) in rows {
            guard let old = previous[q] else { continue }
            let d = CGPoint(x: old.frame.minX - k.frame.minX, y: old.frame.minY - k.frame.minY)
            guard abs(d.x) > 0.5 || abs(d.y) > 0.5 else { continue }
            // From wherever it is drawn now, so a glide caught by another keeps going smoothly.
            let carried = glides[q].map { g in CGPoint(x: g.from.x * (1 - progress(g.start)), y: g.from.y * (1 - progress(g.start))) } ?? .zero
            glides[q] = (CGPoint(x: d.x + carried.x, y: d.y + carried.y), now)
            shift = -d.y
        }
        let step = kids.first?.frame.height ?? 40
        for (q, _) in rows where previous[q] == nil && arrivals[q] == nil { arrivals[q] = (shift < 0 ? step : -step, now) }
        for (q, old) in previous where rows[q] == nil { leavers.append((old, shift < 0 ? -step : step, now)) }
        glides = glides.filter { now - $0.value.start < move.seconds }
        arrivals = arrivals.filter { now - $0.value.start < move.seconds }
        leavers = leavers.filter { now - $0.start < move.seconds }
        gliding[id] = glides; arriving[id] = arrivals; leaving[id] = leavers
        func drawFaded(_ k: PlexampSceneNode, dx: CGFloat, dy: CGFloat, alpha: Double) {
            ctx.saveGState()
            ctx.translateBy(x: dx, y: dy)
            if alpha < 0.998 { ctx.setAlpha(alpha); ctx.beginTransparencyLayer(auxiliaryInfo: nil) }
            drawSwiped(k, in: ctx)
            if alpha < 0.998 { ctx.endTransparencyLayer() }
            ctx.restoreGState()
        }
        // `crossfade: false` (a cover flow): a place's new entry shows at once, and the one it showed doesn't fade.
        let fades = n.node.properties["crossfade"] as? Bool != false
        for l in leavers { let p = progress(l.start); drawFaded(l.node, dx: 0, dy: l.to * CGFloat(p), alpha: fades ? 1 - p : 1) }
        for k in kids {
            let q = index(k)
            if let g = glides[q] {
                let p = progress(g.start)
                drawFaded(k, dx: g.from.x * CGFloat(1 - p), dy: g.from.y * CGFloat(1 - p), alpha: 1)
            } else if let a = arrivals[q] {
                let p = progress(a.start)
                drawFaded(k, dx: 0, dy: a.from * CGFloat(1 - p), alpha: fades ? p : 1)
            } else {
                drawSwiped(k, in: ctx)
            }
        }
    }

    private static var readsAtCache: [ObjectIdentifier: Bool] = [:]
    private static func readsAt(_ node: PlexampNode) -> Bool {
        let key = ObjectIdentifier(node)
        if let hit = readsAtCache[key] { return hit }
        func walk(_ n: PlexampNode) -> Bool {
            n.properties.values.contains { ($0 as? String)?.contains("item.at") == true } || n.children.contains(where: walk)
        }
        let reads = walk(node)
        readsAtCache[key] = reads
        return reads
    }

    /// A repeat's item, and the swipe under way on it: an item that reads `item.swipe`/`item.swipeX` draws the
    /// swipe itself; any other slides whole with the pointer over the standard player's look, Up Next's red
    /// with a trash can that fills once letting go takes the row out (skins.md § *A play queue*).
    private func drawSwiped(_ item: PlexampSceneNode, in ctx: CGContext) {
        // A row held and dragged rides with the pointer, over the rest (skins.md § *A play queue*).
        if let held = content.held, Int(PlexampBuiltins.member(item.entry ?? .void, "queueIndex").number) == held.index {
            ctx.saveGState()
            ctx.translateBy(x: 0, y: CGFloat(held.y))
            ctx.setShadow(offset: CGSize(width: 0, height: -4 * pixelScale), blur: 12 * pixelScale, color: CGColor(gray: 0, alpha: 0.35))
            draw(item, in: ctx)
            ctx.restoreGState()
            return
        }
        guard let swipe = content.swipe, swipe.x < 0,
              Int(PlexampBuiltins.member(item.entry ?? .void, "queueIndex").number) == swipe.index,
              !Self.readsSwipe(item.node) else { draw(item, in: ctx); return }
        let row = item.frame
        ctx.saveGState()
        ctx.clip(to: row)
        ctx.setFillColor(CGColor(srgbRed: 0.87, green: 0.22, blue: 0.24, alpha: 1))
        ctx.fill(row)
        let armed = swipe.x / max(swipe.width, 1) <= -PlexampSkinContent.swipeArms
        let side = min(22, row.height * 0.5)
        drawIcon(named: armed ? "trash-filled" : "trash", color: 0xFFFF_FFFF,
                 in: CGRect(x: row.maxX - side - 16, y: row.midY - side / 2, width: side, height: side), ctx)
        ctx.translateBy(x: CGFloat(swipe.x), y: 0)
        draw(item, in: ctx)
        ctx.restoreGState()
    }

    private static var readsSwipeCache: [ObjectIdentifier: Bool] = [:]
    private static func readsSwipe(_ node: PlexampNode) -> Bool {
        let key = ObjectIdentifier(node)
        if let hit = readsSwipeCache[key] { return hit }
        func walk(_ n: PlexampNode) -> Bool {
            n.properties.values.contains { ($0 as? String)?.contains("item.swipe") == true } || n.children.contains(where: walk)
        }
        let reads = walk(node)
        readsSwipeCache[key] = reads
        return reads
    }

    /// When each node that waits (`waitFor`) was first drawn and when its pictures came, by node and entry.
    private var appearing: [ControlKey: (seen: Double, ready: Double?)] = [:]

    /// How far a node that waits for its pictures has appeared, 0 to 1 (skins.md § `waitFor`, `appear`): nothing
    /// until they come or `wait` seconds pass, then a `fade` eased in and out; `"appear": false` shows it at once.
    // ponytail: `stagger` and `together` (entries waiting for each other) aren't kept; each entry appears on its own.
    private func appearShare(_ n: PlexampSceneNode, waitFor: String) -> Double {
        let ready: Bool
        switch waitFor {
        case "item":
            let index = Int(PlexampBuiltins.member(n.entry ?? .void, "queueIndex").number)
            ready = content.queue.indices.contains(index) && content.queue[index].cover != nil
        case "cover": ready = content.cover != nil
        case "artist": ready = content.artistPicture != nil
        default: ready = true
        }
        let spec = n.node.properties["appear"]
        if spec as? Bool == false { return ready ? 1 : 0 }
        let d = spec as? [String: Any] ?? [:]
        let wait = (d["wait"] as? NSNumber)?.doubleValue ?? 6, fade = max(0.01, (d["fade"] as? NSNumber)?.doubleValue ?? 0.3)
        let now = machine.inputs["realTime"].number
        let key = Self.key(n)
        if appearing.count > 512 { appearing.removeAll() }
        var state = appearing[key] ?? (now, nil)
        if state.ready == nil, ready || now - state.seen >= wait { state.ready = now }
        appearing[key] = state
        guard let since = state.ready.map({ now - $0 }) else { return 0 }
        let x = min(1, max(0, since / fade))
        return x * x * (3 - 2 * x)
    }

    /// The scrolling box's rows: clipped to it, moved up by the scroll, and faded out at its foot.
    private func drawScrolled(_ box: PlexampSceneNode, in frame: CGRect, offset: CGFloat, fade: CGFloat, _ ctx: CGContext) {
        let kids = box.children
        ctx.saveGState()
        ctx.clip(to: CGRect(x: frame.minX - 1_000, y: frame.minY, width: frame.width + 2_000, height: frame.height))
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        ctx.saveGState()
        ctx.translateBy(x: 0, y: -offset)
        if box.type == "repeat" { drawRepeat(box, ordered(kids), in: ctx) } else { for child in ordered(kids) { draw(child, in: ctx) } }
        ctx.restoreGState()
        if fade > 0, let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                                               colors: [CGColor(gray: 0, alpha: 0), CGColor(gray: 0, alpha: 1)] as CFArray,
                                               locations: [0, 1]) {
            ctx.setBlendMode(.destinationOut)
            ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: frame.maxY - fade), end: CGPoint(x: 0, y: frame.maxY),
                                   options: [.drawsAfterEndLocation])
        }
        ctx.endTransparencyLayer()
        ctx.restoreGState()
    }

    func ordered(_ nodes: [PlexampSceneNode]) -> [PlexampSceneNode] {
        guard nodes.contains(where: { $0.node.style["zIndex"] != nil }) else { return nodes }
        return nodes.enumerated().sorted {
            let a = ($0.element.node.style["zIndex"] as? NSNumber)?.doubleValue ?? 0
            let b = ($1.element.node.style["zIndex"] as? NSNumber)?.doubleValue ?? 0
            return a == b ? $0.offset < $1.offset : a < b
        }.map(\.element)
    }

    /// `translateX`, `translateY`, `rotate` (turns) and `scale` about the node's centre, and the slide an
    /// `animate` node comes in by (`entrance` below 1). The 3D turn is `drawTurned`'s.
    private func applyTransform(_ n: PlexampSceneNode, frame: CGRect, entrance: Double = 1, _ ctx: CGContext) {
        var tx = num(n, "translateX") ?? 0, ty = num(n, "translateY") ?? 0
        if entrance < 1, let from = PlexampMotionTiming.entrance(n.node)?.from {
            tx += Double(from.x) * (1 - entrance)
            ty += Double(from.y) * (1 - entrance)
        }
        let rotate = num(n, "rotate") ?? 0, scale = num(n, "scale") ?? 1
        guard tx != 0 || ty != 0 || rotate != 0 || scale != 1 else { return }
        ctx.translateBy(x: frame.midX + tx, y: frame.midY + ty)
        if rotate != 0 { ctx.rotate(by: rotate * 2 * .pi) }
        if scale != 1 { ctx.scaleBy(x: scale, y: scale) }
        ctx.translateBy(x: -frame.midX, y: -frame.midY)
    }

    /// A node turned in 3D (`rotateX`, `rotateY`, `perspective`): drawn flat into a picture of itself and
    /// everything in it, which is then mapped through the turn about its centre, after its 2D transforms.
    private func drawTurned(_ n: PlexampSceneNode, frame: CGRect, entrance: Double, _ ctx: CGContext) {
        var bounds = frame
        func union(_ m: PlexampSceneNode) { bounds = bounds.union(m.frame); m.children.forEach(union) }
        n.children.forEach(union)
        let outer = flattening
        flattening = n
        let flat = offscreen(bounds) { c in self.draw(n, in: c) }
        flattening = outer
        guard let flat else { return }
        let corners = [CGPoint(x: bounds.minX, y: bounds.minY), CGPoint(x: bounds.maxX, y: bounds.minY),
                       CGPoint(x: bounds.maxX, y: bounds.maxY), CGPoint(x: bounds.minX, y: bounds.maxY)]
        let turned = PlexampPerspective.project(corners, centre: CGPoint(x: frame.midX, y: frame.midY),
                                                rotateX: num(n, "rotateX") ?? 0, rotateY: num(n, "rotateY") ?? 0,
                                                perspective: num(n, "perspective") ?? 800)
        ctx.saveGState()
        defer { ctx.restoreGState() }
        if scroll != 0, n.node.properties["fixed"] as? Bool == true { ctx.translateBy(x: 0, y: scroll) }
        applyTransform(n, frame: frame, entrance: entrance, ctx)
        // The turn is drawn in whole device pixels, its 2D transforms folded into the warp, so the picture
        // the GPU makes is copied into place, never resampled again.
        let toDevice = ctx.userSpaceToDeviceSpaceTransform
        let device = turned.map { $0.applying(toDevice) }
        let xs = device.map(\.x), ys = device.map(\.y)
        let box = CGRect(x: xs.min()!.rounded(.down), y: ys.min()!.rounded(.down),
                         width: xs.max()!.rounded(.up) - xs.min()!.rounded(.down), height: ys.max()!.rounded(.up) - ys.min()!.rounded(.down))
            .intersection(CGRect(x: 0, y: 0, width: ctx.width, height: ctx.height))
        let s = CGFloat(pixelScale)
        // An output pixel (row 0 at the top) is the device's (box.minX + x, box.maxY - y); the flat picture's
        // corners are its pixels' (rows top down).
        let out = device.map { CGPoint(x: $0.x - box.minX, y: box.maxY - $0.y) }
        let flatCorners = [CGPoint(x: 0, y: 0), CGPoint(x: bounds.width * s, y: 0),
                           CGPoint(x: bounds.width * s, y: bounds.height * s), CGPoint(x: 0, y: bounds.height * s)]
        guard !box.isEmpty, let map = PlexampPerspective.homography(from: out, to: flatCorners),
              let picture = shaders?.warp(flat, width: Int(box.width), height: Int(box.height), map: map) else { return }
        ctx.concatenate(toDevice.inverted())
        ctx.draw(picture, in: box)
    }

    // MARK: - Paint

    private func paint(_ n: PlexampSceneNode, frame: CGRect, radius: CGFloat, _ ctx: CGContext) {
        let shape = CGPath(roundedRect: frame, cornerWidth: radius, cornerHeight: radius, transform: nil)
        if n.type != "text", n.type != "path", n.type != "icon", let fill = color(n, "fill"), fill >> 24 > 0 {
            ctx.addPath(shape)
            ctx.setFillColor(Self.cg(fill))
            ctx.fillPath()
        }
        switch n.type {
        case "shader":
            if let image = shaderImage(n, frame: frame, image: content.cover) {
                clipped(ctx, shape, radius) { ctx.draw(flipped: image, in: frame) }
            }
        case "feedback":
            drawFeedback(n, frame: frame, shape: shape, radius: radius, ctx)
        case "post":
            let children = offscreen(frame) { c in for child in self.ordered(n.children) { self.draw(child, in: c) } }
            let extra = children.map { ["content": PlexampShaderRuntime.Input(image: $0, scale: CGSize(width: pixelScale, height: pixelScale),
                                                                             lasting: false)] } ?? [:]
            if let image = shaderImage(n, frame: frame, image: content.cover, extra: extra) ?? children {
                clipped(ctx, shape, radius) { ctx.draw(flipped: image, in: frame) }
            }
        case "art":
            drawArt(n, frame: frame, shape: shape, radius: radius, ctx)
        case "text":
            drawText(n, frame: frame, ctx)
        case "path":
            drawPath(n, frame: frame, ctx)
        case "icon":
            drawIcon(n, frame: frame, ctx)
        case "button" where n.children.isEmpty:
            drawStandardKey(n, frame: frame, ctx)
        case "rating":
            drawRating(n, frame: frame, ctx)
        case "seek", "volume", "seekprint":
            drawSlider(n, frame: frame, ctx)
        case "spinner":
            drawSpinner(n, frame: frame, ctx)
        case "particles":
            PlexampParticles.draw(n, frame: frame, machine: machine, ink: color(n, "color") ?? 0xFFFF_FFFF,
                                  paint: n.node.properties["shader"] == nil ? nil : shaderImage(n, frame: frame, image: content.cover), in: ctx)
        default:
            break
        }
        if let stroke = color(n, "stroke"), stroke >> 24 > 0, n.type != "path" {
            let w = CGFloat(num(n, "strokeWidth") ?? 1)
            let inset = frame.insetBy(dx: w / 2, dy: w / 2)
            ctx.addPath(CGPath(roundedRect: inset, cornerWidth: max(0, radius - w / 2), cornerHeight: max(0, radius - w / 2), transform: nil))
            ctx.setStrokeColor(Self.cg(stroke))
            ctx.setLineWidth(w)
            ctx.strokePath()
        }
    }

    func clipped(_ ctx: CGContext, _ shape: CGPath, _ radius: CGFloat, _ body: () -> Void) {
        guard radius > 0 else { body(); return }
        ctx.saveGState()
        ctx.addPath(shape)
        ctx.clip()
        body()
        ctx.restoreGState()
    }

    /// Draws `body` into a picture of `frame` at `scale` pixels a point (the device's unless given), the
    /// frame's top left its origin.
    func offscreen(_ frame: CGRect, scale: Double? = nil, _ body: (CGContext) -> Void) -> CGImage? {
        let pixelScale = scale ?? self.pixelScale
        let w = Int((frame.width * pixelScale).rounded(.up)), h = Int((frame.height * pixelScale).rounded(.up))
        guard w > 0, h > 0, w * h < 16_000_000,
              let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        c.translateBy(x: 0, y: CGFloat(h))
        c.scaleBy(x: pixelScale, y: -pixelScale)
        c.translateBy(x: -frame.minX, y: -frame.minY)
        body(c)
        return c.makeImage()
    }

    // MARK: - Shaders

    /// A uniform given as a bare name (`"sl": "sl"`, a part's `"level": "$level"` placed as `"vl"`, an
    /// array's `"vals": "row1"`) is bound to the program's variable or the input of that name (skins.md
    /// § *Arrays a shader reads*); nil for an expression, a colour, or a name the machine doesn't know.
    static func bound(_ raw: Any, _ machine: PlexampMachine) -> PlexampValue? {
        guard let name = raw as? String, !name.hasPrefix("="), PlexampColorLiteral.parseString(name) == nil else { return nil }
        let v = machine[name]
        if case .void = v { return nil }
        return v
    }

    /// The node's shader drawn over `frame`. `extra` are textures of the frame's own (a `post`'s `content`,
    /// a `feedback`'s `previous`), which change every frame, so a shader given any is never cached.
    func shaderImage(_ n: PlexampSceneNode, frame: CGRect, image: CGImage?,
                     extra: [String: PlexampShaderRuntime.Input] = [:]) -> CGImage? {
        guard let shaders, let name = n.node.properties["shader"] as? String, let source = skin.package.shaders[name],
              let compiled = try? shaders.compile(name, source: source, library: skin.json["library"] as? String) else { return nil }
        let density = num(n, "density").map { min($0, pixelScale) } ?? pixelScale
        let pixels = CGSize(width: (frame.width * density).rounded(.up), height: (frame.height * density).rounded(.up))
        let uniforms = (n.node.properties["uniforms"] as? [String: Any]) ?? [:]
        var values: [PlexampValue] = []
        func value(_ u: PlexampTranslatedShader.Uniform) -> PlexampValue {
            switch u.name {
            case "resolution": return .vector(SIMD4(frame.width, frame.height, 0, 0), 2)
            case "pixelRatio": return .float(density)
            default:
                if let raw = uniforms[u.name], let v = Self.bound(raw, machine) ?? n.node.value("uniforms." + u.name, raw: raw, machine: machine) {
                    guard let timing = PlexampMotionTiming.uniform(n.node, u.name) else { return v }
                    let k = Self.key(n)
                    return motion.ease(PlexampMotion.Key(node: k.node, entry: k.entry, property: "uniforms." + u.name), to: v,
                                       seconds: timing.seconds, curve: timing.curve)
                }
                return machine[u.name]
            }
        }
        for u in compiled.shader.uniforms where !u.name.hasPrefix("_") && !u.name.hasSuffix("_xf") && !u.name.hasSuffix("_size") {
            values.append(value(u))
        }
        let key = "\(ObjectIdentifier(n.node))/\(n.entry.map { "\(PlexampBuiltins.member($0, "queueIndex").number)" } ?? "")"
        if let hit = shaderCache[key], hit.signature == values, hit.image.width == Int(pixels.width), hit.image.height == Int(pixels.height),
           extra.isEmpty {
            return hit.image
        }
        var inputs: [String: PlexampShaderRuntime.Input] = [:]
        for texture in compiled.shader.textures {
            switch texture {
            case _ where extra[texture] != nil:
                inputs[texture] = extra[texture]
            default:
                let picture = texture == "image" ? image : (n.node.properties["images"] as? [String: String])?[texture].flatMap(picture)
                if let picture {
                    inputs[texture] = texture == "image" ? Self.coverMapping(picture, frame.size) : .init(image: picture)
                }
            }
        }
        guard let result = shaders.run(compiled, pixels: pixels, scale: density, value: value, inputs: inputs) else { return nil }
        if shaderCache.count > 512 { shaderCache.removeAll() }
        shaderCache[key] = (values, result)
        return result
    }

    /// The cover cropped to fill a node of `size` points, as a shader's `image` sees it.
    private static func coverMapping(_ image: CGImage, _ size: CGSize) -> PlexampShaderRuntime.Input {
        let iw = CGFloat(image.width), ih = CGFloat(image.height)
        let s = max(size.width / iw, size.height / ih)
        let offset = CGPoint(x: (size.width - iw * s) / 2, y: (size.height - ih * s) / 2)
        return .init(image: image, scale: CGSize(width: 1 / s, height: 1 / s), offset: CGPoint(x: -offset.x / s, y: -offset.y / s))
    }

    // MARK: - Art

    private func picture(_ path: String) -> CGImage? {
        if let hit = pictures[path] { return hit }
        guard let data = try? skin.package.file(path, limit: 64 * 1_024 * 1_024),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil), image.width * image.height <= 16_000_000 else { return nil }
        pictures[path] = image
        return image
    }

    private func artImage(_ n: PlexampSceneNode) -> CGImage? {
        let key = n.node.value("image", machine: machine)?.text ?? "cover"
        switch key {
        case "cover", "": return content.cover
        case "artist": return content.artistPicture ?? content.cover
        case "item", "itemArtist":
            let index = Int(PlexampBuiltins.member(n.entry ?? .void, "queueIndex").number)
            return content.queue.indices.contains(index) ? content.queue[index].cover : nil
        case "source", "addedBy", "roomHost", "partyQr": return nil
        default:
            if key.hasPrefix("roomListener") { return nil }
            return picture(key)
        }
    }

    private func drawArt(_ n: PlexampSceneNode, frame: CGRect, shape: CGPath, radius: CGFloat, _ ctx: CGContext) {
        guard let image = artImage(n) else { return }
        if n.node.properties["shader"] != nil {
            if let shaded = shaderImage(n, frame: frame, image: image) {
                clipped(ctx, shape, radius) { ctx.draw(flipped: shaded, in: frame) }
            }
            return
        }
        let iw = CGFloat(image.width), ih = CGFloat(image.height)
        let contain = (n.node.properties["fit"] as? String) == "contain"
        let s = contain ? min(frame.width / iw, frame.height / ih) : max(frame.width / iw, frame.height / ih)
        let drawn = CGRect(x: frame.midX - iw * s / 2, y: frame.midY - ih * s / 2, width: iw * s, height: ih * s)
        ctx.saveGState()
        ctx.addPath(contain ? CGPath(roundedRect: drawn, cornerWidth: radius, cornerHeight: radius, transform: nil) : shape)
        ctx.clip()
        ctx.draw(flipped: resampled(image, covering: drawn, in: ctx), in: drawn)
        ctx.restoreGState()
    }

    private struct Resampled: Hashable { let source: ObjectIdentifier; let width: Int; let height: Int }
    /// Pictures scaled once to the pixels they cover, each kept with the source it came from.
    private var resampledPictures: [Resampled: (source: CGImage, image: CGImage)] = [:]

    /// A cover scaled once to the device pixels `rect` covers, in the context's own pixel format, so each
    /// frame copies it (`draw(flipped:in:)`) instead of converting and resampling it; unchanged in a turned space.
    // ponytail: a cover whose size animates misses every frame (one resample, as before, plus a copy); the cache empties past 64.
    private func resampled(_ image: CGImage, covering rect: CGRect, in ctx: CGContext) -> CGImage {
        let t = ctx.userSpaceToDeviceSpaceTransform
        guard t.b == 0, t.c == 0 else { return image }
        let device = rect.applying(t)
        let w = Int(device.width.rounded()), h = Int(device.height.rounded())
        guard w > 0, h > 0, w * h < 16_000_000 else { return image }
        let key = Resampled(source: ObjectIdentifier(image), width: w, height: h)
        if let hit = resampledPictures[key], hit.source === image { return hit.image }
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return image }
        c.interpolationQuality = .high
        c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let scaled = c.makeImage() else { return image }
        if resampledPictures.count >= 64 { resampledPictures.removeAll() }
        resampledPictures[key] = (image, scaled)
        return scaled
    }

    // MARK: - Text, paths, icons

    private func drawText(_ n: PlexampSceneNode, frame: CGRect, _ ctx: CGContext) {
        let layout = n.text ?? PlexampText.layout(n.textWords, n.textStyle, maxWidth: frame.width)
        let ink = color(n, "color") ?? 0xFFFF_FFFF
        ctx.saveGState()
        let overflow = Double(layout.size.width - frame.width)
        if overflow > 0.5 { ctx.clip(to: frame.insetBy(dx: 0, dy: -layout.lineHeight)) }
        ctx.setFillColor(Self.cg(ink))
        if let source = n.node.properties["glyphs"] as? String {
            if n.node.itemProgram == nil { n.node.itemProgram = try? PlexampItemProgram(source: source, machine: machine) }
            if let program = n.node.itemProgram {
                PlexampGlyphs.draw(layout, words: n.textWords, program: program, rect: frame, align: n.textStyle.align,
                                   machine: machine, in: ctx)
                ctx.restoreGState()
                return
            }
        }
        if overflow > 0.5, let mode = n.node.properties["scroll"] as? String {
            // One line too long slides to show its end (skins.md § `text`: `scroll`), on the wall clock.
            let k = Self.key(n)
            let since = motion.since(PlexampMotion.Key(node: k.node, entry: k.entry, property: ""), text: n.textWords)
            let gap = 2 * n.textStyle.size
            let x = PlexampTextScroll.offset(mode: mode, elapsed: since, overflow: overflow, width: Double(layout.size.width),
                                             pause: num(n, "scrollPause") ?? 1.5, speed: num(n, "scrollSpeed") ?? 25, gap: gap)
            let run = CGRect(x: frame.minX - CGFloat(x), y: frame.minY, width: layout.size.width, height: frame.height)
            layout.draw(in: ctx, rect: run, align: "left")
            if mode == "loop" { layout.draw(in: ctx, rect: run.offsetBy(dx: layout.size.width + CGFloat(gap), dy: 0), align: "left") }
        } else {
            layout.draw(in: ctx, rect: frame, align: n.textStyle.align)
        }
        ctx.restoreGState()
    }

    private func viewBox(_ n: PlexampSceneNode, fallback: CGRect) -> CGRect {
        if let v = n.node.properties["viewBox"] as? [NSNumber] {
            if v.count == 2 { return CGRect(x: 0, y: 0, width: CGFloat(v[0].doubleValue), height: CGFloat(v[1].doubleValue)) }
            if v.count == 4 { return CGRect(x: CGFloat(v[0].doubleValue), y: CGFloat(v[1].doubleValue), width: CGFloat(v[2].doubleValue), height: CGFloat(v[3].doubleValue)) }
        }
        return fallback
    }

    /// `path` in `box` fitted to `frame`: `contain` keeps its shape, centred; `stretch` fills.
    private func fitted(_ path: CGPath, box: CGRect, frame: CGRect, stretch: Bool) -> CGPath {
        guard box.width > 0, box.height > 0 else { return path }
        var sx = frame.width / box.width, sy = frame.height / box.height
        if !stretch { sx = min(sx, sy); sy = sx }
        var t = CGAffineTransform(translationX: frame.midX - box.midX * sx, y: frame.midY - box.midY * sy).scaledBy(x: sx, y: sy)
        return path.copy(using: &t) ?? path
    }

    private func drawPath(_ n: PlexampSceneNode, frame: CGRect, _ ctx: CGContext) {
        guard let d = n.node.value("d", machine: machine)?.text, !d.isEmpty else { return }
        let raw = PlexampSVGPath.path(d)
        let path = fitted(raw, box: viewBox(n, fallback: raw.boundingBoxOfPath), frame: frame,
                          stretch: (n.node.properties["fit"] as? String) == "stretch")
        let fill = color(n, "fill"), stroke = color(n, "stroke")
        if let fill, fill >> 24 > 0 {
            ctx.addPath(path); ctx.setFillColor(Self.cg(fill)); ctx.fillPath()
        } else if fill == nil, stroke == nil {
            ctx.addPath(path); ctx.setFillColor(Self.cg(color(n, "color") ?? 0xFF00_0000)); ctx.fillPath()
        }
        if let stroke, stroke >> 24 > 0 {
            ctx.addPath(path)
            ctx.setStrokeColor(Self.cg(stroke))
            ctx.setLineWidth(CGFloat(num(n, "strokeWidth") ?? 1))
            ctx.setLineCap(.round); ctx.setLineJoin(.round)
            ctx.strokePath()
        }
    }

    /// A `button` with nothing inside draws its icon, or its action's as the standard player draws the
    /// key, lit while it is on (skins.md § `button`: "an icon; a real button underneath").
    private func drawStandardKey(_ n: PlexampSceneNode, frame: CGRect, _ ctx: CGContext) {
        // A button that says nothing of how it looks is a hit area laid over a skin's own drawing (the
        // nano's whole-cover play key): only one giving an icon, a colour or a size draws a key.
        let p = n.node.properties
        guard p["icon"] != nil || p["color"] != nil || p["size"] != nil else { return }
        let action = n.node.value("action", machine: machine)?.text ?? ""
        var name = value(n, "icon")?.text ?? ""
        if name.isEmpty {
            switch action {
            case "shuffle": name = machine.inputs["shuffled"].truth ? "button-shuffle-on" : "button-shuffle"
            case "repeat":
                switch Int(machine.inputs["repeat"].number) {
                case 1: name = "button-repeat-one-on"
                case 2: name = "button-repeat-on"
                default: name = "button-repeat"
                }
            case "toggle": name = machine.inputs["playing"].truth ? "pause" : "play"
            case "prev": name = "previous"
            case "next", "nextAlbum": name = "next"
            case "menu": name = "more"
            case "queue": name = "pq"
            case "cast": name = "chromecast"
            case "close": name = "chevron-down"
            case "skipBack": name = "track-skip-back-10"
            case "skipForward": name = "track-skip-forward-30"
            case "mute": name = machine.inputs["muted"].truth ? "volume-mute" : "volume-high"
            default: return
            }
        }
        let side = CGFloat(num(n, "size") ?? 24)
        let box = CGRect(x: frame.midX - side / 2, y: frame.midY - side / 2, width: side, height: side)
        drawIcon(named: name, color: color(n, "color") ?? 0xFFFF_FFFF, in: box, ctx)
    }

    /// Path data in place of an icon's name: an M and then a number ("M4 12h16"). A name that only
    /// begins with an M is a name: `more`, `menu`, `music` (Rose's ⋯ key drew nothing).
    static func isPathData(_ name: String) -> Bool {
        guard name.first.map({ "Mm".contains($0) }) == true else { return false }
        let rest = name.dropFirst().drop(while: { $0 == " " || $0 == "," })
        return rest.first.map { $0.isNumber || $0 == "-" || $0 == "." } ?? false
    }

    private func drawIcon(_ n: PlexampSceneNode, frame: CGRect, _ ctx: CGContext) {
        guard let name = value(n, "icon")?.text, !name.isEmpty else { return }
        drawIcon(named: name, color: color(n, "color") ?? 0xFFFF_FFFF, in: frame, ctx)
    }

    private func drawIcon(named name: String, color ink32: UInt32, in frame: CGRect, _ ctx: CGContext) {
        let ink = Self.cg(ink32)
        let side = min(frame.width, frame.height)
        let square = CGRect(x: frame.midX - side / 2, y: frame.midY - side / 2, width: side, height: side)
        if Self.isPathData(name) {
            // Path data in place of a name: a 24-unit stroked outline.
            let path = fitted(PlexampSVGPath.path(name), box: CGRect(x: 0, y: 0, width: 24, height: 24), frame: square, stretch: false)
            ctx.addPath(path)
            ctx.setStrokeColor(ink)
            ctx.setLineWidth(side / 12)
            ctx.setLineCap(.round); ctx.setLineJoin(.round)
            ctx.strokePath()
            return
        }
        guard let path = PlexampIcons.shared.path(name) else { return }
        let grid = PlexampIcons.shared.grid
        ctx.addPath(fitted(path, box: CGRect(x: 0, y: 0, width: grid, height: grid), frame: square, stretch: false))
        ctx.setFillColor(ink)
        ctx.fillPath()
    }

    // MARK: - Controls

    private func drawRating(_ n: PlexampSceneNode, frame: CGRect, _ ctx: CGContext) {
        let rating = n.entry.map { PlexampBuiltins.member($0, "rating").number } ?? machine.inputs["rating"].number
        guard rating > 0 else { return }
        let style = Int(machine.inputs["ratingStyle"].number)
        let lit = color(n, "color") ?? 0xFFFF_FFFF
        let unlit = color(n, "track") ?? ((lit & 0x00FF_FFFF) | (UInt32(Double(lit >> 24) * 0.25) << 24))
        let size = CGFloat(num(n, "size") ?? 9), gap = CGFloat(num(n, "gap") ?? 2)
        if style == 0 {
            guard rating >= 5, let heart = PlexampIcons.shared.path("heart-filled") else { return }
            let grid = PlexampIcons.shared.grid
            ctx.addPath(fitted(heart, box: CGRect(x: 0, y: 0, width: grid, height: grid),
                               frame: CGRect(x: frame.minX, y: frame.midY - size / 2, width: size, height: size), stretch: false))
            ctx.setFillColor(Self.cg(lit)); ctx.fillPath()
            return
        }
        let stars = rating / 2
        for i in 0..<5 {
            let box = CGRect(x: frame.minX + CGFloat(i) * (size + gap), y: frame.midY - size / 2, width: size, height: size)
            let star = Self.star(in: box)
            ctx.addPath(star); ctx.setFillColor(Self.cg(unlit)); ctx.fillPath()
            let amount = max(0, min(1, stars - Double(i)))
            guard amount > 0 else { continue }
            ctx.saveGState()
            ctx.clip(to: CGRect(x: box.minX, y: box.minY, width: box.width * CGFloat(amount >= 0.75 ? 1 : 0.5), height: box.height))
            ctx.addPath(star); ctx.setFillColor(Self.cg(lit)); ctx.fillPath()
            ctx.restoreGState()
        }
    }

    private static func star(in r: CGRect) -> CGPath {
        let p = CGMutablePath()
        let c = CGPoint(x: r.midX, y: r.midY + r.height * 0.04), outer = r.width / 2, inner = outer * 0.42
        for k in 0..<10 {
            let a = -CGFloat.pi / 2 + CGFloat(k) * .pi / 5
            let rr = k % 2 == 0 ? outer : inner
            let pt = CGPoint(x: c.x + cos(a) * rr, y: c.y + sin(a) * rr)
            if k == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.closeSubpath()
        return p
    }

    private func drawSlider(_ n: PlexampSceneNode, frame: CGRect, _ ctx: CGContext) {
        let lit = color(n, "color") ?? 0xFFFF_FFFF
        let rest = color(n, "track") ?? ((lit & 0x00FF_FFFF) | 0x4D00_0000)
        guard lit >> 24 > 0 || rest >> 24 > 0 else { return }
        let value = n.type == "volume" ? machine.inputs["volume"].number : machine.inputs["progress"].number
        let vertical = n.node.properties["vertical"] as? Bool == true
        if n.type == "seekprint" {
            let print: [Double]
            if case .array(let a) = machine.inputs["seekprint"] { print = a } else { print = [] }
            let bars = max(1, Int(frame.width / 3))
            for b in 0..<bars {
                let u = (Double(b) + 0.5) / Double(bars)
                let level = print.isEmpty ? 0.5 : print[min(print.count - 1, Int(u * Double(print.count)))]
                let h = max(1, frame.height * CGFloat(max(level, 0.04)))
                let x = frame.minX + CGFloat(b) * frame.width / CGFloat(bars)
                ctx.setFillColor(Self.cg(u <= value ? lit : rest))
                ctx.fill(CGRect(x: x, y: frame.midY - h / 2, width: max(1, frame.width / CGFloat(bars) - 1), height: h))
            }
            return
        }
        let thick: CGFloat = min(vertical ? frame.width : frame.height, 4)
        let track = vertical ? CGRect(x: frame.midX - thick / 2, y: frame.minY, width: thick, height: frame.height)
                             : CGRect(x: frame.minX, y: frame.midY - thick / 2, width: frame.width, height: thick)
        ctx.addPath(CGPath(roundedRect: track, cornerWidth: thick / 2, cornerHeight: thick / 2, transform: nil))
        ctx.setFillColor(Self.cg(rest)); ctx.fillPath()
        let played = vertical ? CGRect(x: track.minX, y: track.maxY - track.height * CGFloat(value), width: thick, height: track.height * CGFloat(value))
                              : CGRect(x: track.minX, y: track.minY, width: track.width * CGFloat(value), height: thick)
        ctx.addPath(CGPath(roundedRect: played, cornerWidth: thick / 2, cornerHeight: thick / 2, transform: nil))
        ctx.setFillColor(Self.cg(lit)); ctx.fillPath()
    }

    private func drawSpinner(_ n: PlexampSceneNode, frame: CGRect, _ ctx: CGContext) {
        let size = CGFloat(num(n, "size") ?? 22)
        let ink = color(n, "color") ?? (machine.inputs["dark"].truth ? 0xFFFF_FFFF : 0xFF00_0000)
        let width = CGFloat(num(n, "strokeWidth") ?? max(1.5, Double(size) / 9))
        let turn = CGFloat(machine.inputs["realTime"].number * 1.1) * 2 * .pi
        ctx.addArc(center: CGPoint(x: frame.midX, y: frame.midY), radius: size / 2 - width / 2, startAngle: turn, endAngle: turn + 1.5 * .pi, clockwise: false)
        ctx.setStrokeColor(Self.cg(ink)); ctx.setLineWidth(width); ctx.setLineCap(.round)
        ctx.strokePath()
    }

    static let blendModes: [String: CGBlendMode] = [
        "add": .plusLighter, "screen": .screen, "multiply": .multiply, "overlay": .overlay, "darken": .darken,
        "lighten": .lighten, "dodge": .colorDodge, "burn": .colorBurn, "hardLight": .hardLight, "softLight": .softLight,
        "difference": .difference, "exclusion": .exclusion, "hue": .hue, "saturation": .saturation, "color": .color,
        "luminosity": .luminosity,
    ]
}

extension CGContext {
    /// Draws an image upright in a context whose user space is y-down. A picture within a pixel of `rect`'s
    /// size in device pixels (an offscreen layer or a shader's output, made at whole pixels; a cover scaled
    /// by `resampled`) lands on whole pixels at exactly its own size: Core Graphics copies such a draw
    /// (0.23 ms for 1560x1520) where a fraction of a pixel's offset or scale resamples it all (7.5 ms).
    func draw(flipped image: CGImage, in rect: CGRect) {
        let rect = pixelAligned(rect, for: image) ?? rect
        saveGState()
        translateBy(x: rect.minX, y: rect.maxY)
        scaleBy(x: 1, y: -1)
        draw(image, in: CGRect(origin: .zero, size: rect.size))
        restoreGState()
    }

    /// `rect` moved to whole device pixels and sized to `image`'s own, in an unturned space where the
    /// picture is within a pixel of it; nil otherwise. The picture moves at most half a pixel.
    func pixelAligned(_ rect: CGRect, for image: CGImage) -> CGRect? {
        let t = userSpaceToDeviceSpaceTransform
        guard t.b == 0, t.c == 0 else { return nil }
        let device = rect.applying(t)
        let w = CGFloat(image.width), h = CGFloat(image.height)
        guard abs(device.width - w) < 1.01, abs(device.height - h) < 1.01 else { return nil }
        return CGRect(x: device.minX.rounded(), y: device.minY.rounded(), width: w, height: h).applying(t.inverted())
    }
}
