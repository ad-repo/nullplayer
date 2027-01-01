import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import simd

/// Draws a laid-out scene into a Core Graphics context whose user space is the skin's points, y down
/// (`docs/plexamp/phase-0-decision-record.md` § *Shaders run on Metal; the compositor is Core Graphics*).
final class PlexampRenderer {
    let skin: PlexampSkin
    let shaders: PlexampShaderRuntime?
    /// What the lists drawn last frame looked like, to move them as they change (`+ListMotion`).
    var listMotion = PlexampListMotion()
    private var shaderCache: [String: (signature: PlexampShaderRuntime.Tag, image: CGImage)] = [:]
    /// Shader nodes whose last draw showed the result for their values (a window's may show the frame before's).
    private var shaderCurrent: Set<String> = []
    /// Each `feedback` node's last frame and other pictures, kept across frames (`PlexampRenderer+Effects`).
    let effects = PlexampEffectsStore()
    private var pictures: [String: CGImage] = [:]
    private var compiledShaders: [String: PlexampShaderRuntime.Compiled?] = [:]
    private(set) var content = PlexampSkinContent()

    /// A control by its tree node and the queue entry it stands for: scene nodes are made afresh each
    /// frame, so the pointer's control is named this way.
    struct ControlKey: Hashable {
        var node: ObjectIdentifier
        var entry: Int
    }

    /// `entry` is the queue index for a node in a repeat's item, -1 outside one.
    static func key(_ n: PlexampSceneNode) -> ControlKey {
        ControlKey(node: ObjectIdentifier(n.node), entry: n.entryKey ?? -1)
    }

    /// The control the pointer is over, and the one held down (`hovered`, `pressed`: in a control and
    /// everything inside it).
    var hoveredControl: ControlKey?
    var pressedControl: ControlKey?
    /// Which of its `links` the pointer is on, if that control is a text with some.
    var hoveredLink: Int?
    var linkHolds: [ControlKey: LinkHold] = [:]
    /// The window's points to one of the skin's, for what the app sizes itself (`PlexampRatingWidget`).
    var windowScale: CGFloat = 1
    /// What moves from frame to frame (`PlexampMotion`).
    let motion = PlexampMotion()

    init(skin: PlexampSkin, shaders: PlexampShaderRuntime? = PlexampShaderRuntime()) {
        self.skin = skin
        self.shaders = shaders
    }

    var machine: PlexampMachine { skin.machine }

    func draw(_ scene: PlexampScene, content: PlexampSkinContent, in ctx: CGContext, pixelScale: Double, scroll: CGFloat = 0,
              pull: CGFloat = 0, pass: PlexampPass = .whole,
              scrollBox: (node: ObjectIdentifier, frame: CGRect, offset: CGFloat, fade: CGFloat)? = nil) {
        self.content = content
        motion.beginFrame(now: machine.inputs["realTime"].number)
        ctx.saveGState()
        ctx.translateBy(x: 0, y: -scroll + pull)
        draw(scene.root, in: PlexampDrawContext(cg: ctx, pixelScale: pixelScale, root: scene.root, scroll: scroll, pull: pull,
                                                growing: pull == 0 ? [] : Self.growing(scene.root), pass: pass, scrollBox: scrollBox))
        ctx.restoreGState()
    }

    private static let readOrTouch: Set<String> = ["text", "button", "seek", "seekprint", "volume", "dial", "rating", "icon", "spinner", "repeat", "widget"]

    /// Absolute, at or past all four of its parent's edges: laid out alike whatever stands beside it.
    static func coversParent(_ node: PlexampNode) -> Bool {
        node.style["position"] as? String == "absolute" && ["left", "right", "top", "bottom"].allSatisfy {
            (node.style[$0] as? NSNumber).map { $0.doubleValue <= 0 } ?? false
        }
    }

    /// One that covers its parent, with nothing in it to read or touch.
    static func isBackdropLayer(_ n: PlexampSceneNode) -> Bool {
        coversParent(n.node) && isQuiet(n)
    }

    private static func isQuiet(_ n: PlexampSceneNode) -> Bool {
        !readOrTouch.contains(n.type) && n.node.properties["role"] == nil && n.children.allSatisfy(isQuiet)
    }

    /// The layers under `root` that fill the gap a pull leaves (skins.md § `bleed`): those marked, a box with nothing to
    /// read or touch that clips one or draws it at its own density, or in a skin that marks none its first that cover it.
    private static func growing(_ root: PlexampSceneNode) -> Set<ObjectIdentifier> {
        func isMarked(_ n: PlexampSceneNode) -> Bool { n.node.properties["bleed"] as? Bool == true }
        var found: Set<ObjectIdentifier> = []
        func look(_ n: PlexampSceneNode) -> Bool {
            let inside = n.children.map(look).contains(true)
            let holds = inside && (n.node.properties["clip"] as? Bool == true || n.node.properties["density"] != nil) && isQuiet(n)
            if n !== root, isMarked(n) || holds { found.insert(ObjectIdentifier(n)) }
            return isMarked(n) || inside
        }
        return look(root) ? found : Set(root.children.prefix(while: isBackdropLayer).map(ObjectIdentifier.init))
    }

    /// Stretches what is drawn next over `frame` to fill the gap: pulled down it grows from its bottom edge, pushed up from its top.
    private static func grow(_ ctx: CGContext, _ frame: CGRect, by pull: CGFloat) {
        guard frame.height > 0 else { return }
        let edge = pull > 0 ? frame.maxY : frame.minY
        ctx.translateBy(x: 0, y: edge)
        ctx.scaleBy(x: 1, y: (frame.height + abs(pull)) / frame.height)
        ctx.translateBy(x: 0, y: -edge)
    }

    // MARK: - A node

    /// Sets what a node's expressions read: its entry, eased as the repeat round it moves, and itself.
    private func enter(_ n: PlexampSceneNode, repeatMove: (seconds: Double, curve: PlexampCurve)?) {
        var entry = n.entry ?? .void
        // `item.at`: the entry's place, eased from its old one to its new as the list moves, one track per
        // entry whichever repeat of the list draws it (skins.md § `repeat`). One on a shelf has its own, which moves by itself (no `repeatMove`).
        if case .record(var fields) = entry, let rel = fields["rel"], let move = repeatMove {
            let key = PlexampMotion.Key(node: ObjectIdentifier(motion), entry: n.entryKey ?? 0, property: "item.at")
            fields["at"] = motion.ease(key, to: .float(rel.number), seconds: move.seconds, curve: move.curve)
            entry = .record(fields)
        }
        bind(n, item: entry)
    }

    /// Sets what a node's expressions read outside its draw too (a press, a drag's release): its `item` (its entry unless
    /// `item` is given) and itself, where the skin reads it.
    func bind(_ n: PlexampSceneNode, item: PlexampValue? = nil) {
        machine.externals["item"] = item ?? n.entry ?? .void
        guard skin.readsSelf else { return }
        let r = n.frame
        machine.externals["self"] = .record(["as": (n.node.properties["as"] as? String).map { .string($0) } ?? .void, "rect": .vector(SIMD4(r.minX, r.minY, r.width, r.height), 4),
                                             "size": .vector(SIMD4(r.width, r.height, 0, 0), 2),
                                             "center": .vector(SIMD4(r.midX, r.midY, 0, 0), 2),
                                             "x": .float(r.minX), "y": .float(r.minY), "w": .float(r.width), "h": .float(r.height),
                                             "hovered": .bool(false), "held": .bool(false)])
    }

    /// A property in the node's states: its `current` block in the playing row, then its `hovered`
    /// block under the pointer, over its own (`language.md` § *Hovered and current*). Instant: the
    /// spec's 0.15 s and 0.3 s easing is the transitions row's.
    func value(_ n: PlexampSceneNode, _ key: String) -> PlexampValue? {
        guard let target = stateValue(n, key) else { return nil }
        guard let timing = PlexampMotionTiming.property(n.node, key) else { return target }
        let k = Self.key(n)
        return motion.ease(PlexampMotion.Key(node: k.node, entry: k.entry, property: key), to: target,
                           seconds: timing.seconds, curve: timing.curve)
    }

    func stateValue(_ n: PlexampSceneNode, _ key: String) -> PlexampValue? {
        if machine.inputs["hovered"].truth, let raw = n.node.blocks["hovered"]?[key] { return n.node.value("hovered." + key, raw: raw, machine: machine) }
        if PlexampBuiltins.member(n.entry ?? .void, "current").truth, let raw = n.node.blocks["current"]?[key] {
            return n.node.value("current." + key, raw: raw, machine: machine)
        }
        if machine.inputs["buffering"].truth, let raw = n.node.blocks["buffering"]?[key] {
            return n.node.value("buffering." + key, raw: raw, machine: machine)
        }
        return n.node.value(key, machine: machine)
    }

    func num(_ n: PlexampSceneNode, _ key: String) -> Double? { value(n, key)?.numeral }

    func color(_ n: PlexampSceneNode, _ key: String) -> UInt32? { value(n, key).flatMap(PlexampNode.color) }

    static func cg(_ c: UInt32) -> CGColor {
        let v = PlexampColor.channels(c)
        return CGColor(srgbRed: v.x, green: v.y, blue: v.z, alpha: v.w)
    }

    func draw(_ n: PlexampSceneNode, in outer: PlexampDrawContext) {
        var dc = outer
        let ctx = dc.cg
        // The states a control is in are those of everything inside it, and the skin's inputs hold them (`hovered`, `pressed`).
        let states = (machine.inputs["hovered"], machine.inputs["pressed"], machine.inputs["disabled"])
        defer { (machine.inputs["hovered"], machine.inputs["pressed"], machine.inputs["disabled"]) = states }
        // An entry's key is inert when disabled, and looks as ever (skins.md § *Transport controls*).
        let isDisabled = n.isDisabled && n.entryKey == nil
        if isDisabled { machine.inputs["disabled"] = .bool(true) }
        if hoveredControl != nil || pressedControl != nil {
            let key = Self.key(n)
            if key == hoveredControl { machine.inputs["hovered"] = .bool(true) }
            if key == pressedControl { machine.inputs["pressed"] = .bool(true) }
        }
        if n.node.shelf != nil { dc.onShelf = true }
        enter(n, repeatMove: dc.onShelf ? nil : outer.repeatMove)
        if n.type == "repeat" { dc.repeatMove = dc.onShelf ? nil : PlexampMotionTiming.repeatMove(n.node) }
        var entrance = 1.0, fades = false
        if let spec = PlexampMotionTiming.entrance(n.node) {
            let k = Self.key(n)
            entrance = motion.entrance(PlexampMotion.Key(node: k.node, entry: k.entry, property: ""), seconds: spec.seconds, curve: spec.curve)
            fades = spec.fade
        }
        var opacity = (num(n, "opacity") ?? 1) * (fades ? entrance : 1)
        if n.node.properties["waitFor"] != nil { opacity *= appearShare(n, waitFor: n.node.waitsFor) }
        if isDisabled, !n.node.readsDisabled { opacity *= 0.35 }
        guard opacity > 0.002, n.frame.width.isFinite else { return }
        let frame = n.frame
        if dc.flattening !== n, (num(n, "rotateX") ?? 0) != 0 || (num(n, "rotateY") ?? 0) != 0 {
            drawTurned(n, frame: frame, entrance: entrance, dc)
            return
        }
        ctx.saveGState()
        defer { ctx.restoreGState() }
        if dc.scroll != 0, n.node.properties["fixed"] as? Bool == true { ctx.translateBy(x: 0, y: dc.scroll) }
        if dc.flattening !== n { applyTransform(n, frame: frame, entrance: entrance, ctx) }
        if dc.growing.contains(ObjectIdentifier(n)) {
            Self.grow(ctx, frame, by: dc.pull)
            // What it holds grows with it, once.
            (dc.pull, dc.growing) = (0, [])
        }

        let blend = n.node.properties["blend"] as? String
        let shadow = color(n, "shadow").flatMap { ($0 >> 24) > 0 ? $0 : nil }.map { ink in
            var (x, y) = (num(n, "shadowX") ?? 0, num(n, "shadowY") ?? 0)
            // What paints with one drawing falls with its shadow, which shows only round it: Plexamp's way, not the spec's.
            if Self.fallsWithShadow(n.node) {
                ctx.translateBy(x: x, y: y)
                (x, y) = (0, 0)
            }
            return PlexampShadow(offset: CGSize(width: x * dc.pixelScale, height: -y * dc.pixelScale),
                   blur: CGFloat((num(n, "shadowBlur") ?? 0) * dc.pixelScale), color: Self.cg(ink))
        }
        let composited = opacity < 0.998 || blend != nil || shadow != nil
        // One drawing takes the opacity and the blend itself, and particles are layered only where they overlap: Core
        // Graphics composites every pixel of a layer, painted or not.
        let apart = composited && shadow == nil && (n.type == "particles" ? Self.onlyParticles(n.node) : Self.paintsOnce(n.node))
        let layered = composited && !apart
        if apart { dc.opacity = opacity }
        let reach = shadow == nil ? 0 : CGFloat((num(n, "shadowBlur") ?? 0) * 2 + abs(num(n, "shadowX") ?? 0) + abs(num(n, "shadowY") ?? 0))
        // What reads the drawing under it needs the window's own pixels: a bounded layer's start at its own corner.
        let area = layered && !n.readsBackdrop ? layerArea(n, reach: reach + CGFloat((num(n, "blur") ?? 0) * 3), dc) : nil
        let radius = min(num(n, "radius") ?? 0, Double(min(frame.width, frame.height)) / 2)
        // The backdrop alone is the root's own paint and its layers, each drawn whole.
        let layersOnly = dc.pass.isBackdrop && n === dc.root
        let objectsOnly = dc.pass == .objects && n === dc.root
        let body = { (dc: PlexampDrawContext) in
            var dc = dc
            let c = dc.cg
            // A `post` or `feedback` root paints its children itself, so its objects pass has the paint too (`paint` splits it).
            if !objectsOnly || n.type == "post" || n.type == "feedback" {
                c.saveGState()
                // The root's own paint always grows, and not what it holds.
                if n === dc.root, dc.pull != 0 { Self.grow(c, frame, by: dc.pull) }
                self.paint(n, frame: frame, radius: CGFloat(radius), dc)
                c.restoreGState()
            }
            // A child that just left, animated, is drawn on its way out even when none is left.
            if !layersOnly, n.type != "post", n.type != "feedback", n.type != "repeat" {
                self.drawExits(of: n, n.children, in: dc)
            }
            // A `post` and a `feedback` draw their children themselves, into their own surfaces.
            guard !n.children.isEmpty, n.type != "post", n.type != "feedback" else { return }
            c.saveGState()
            if n.node.properties["clip"] as? Bool == true {
                c.addPath(CGPath(roundedRect: frame, cornerWidth: CGFloat(radius), cornerHeight: CGFloat(radius), transform: nil))
                c.clip()
                if radius > 0 { dc = dc.covered }
            }
            if let box = dc.scrollBox, box.node == ObjectIdentifier(n.node) {
                self.drawScrolled(n, in: box.frame, offset: box.offset, fade: box.fade, dc)
            } else if n.type == "repeat", !layersOnly {
                self.drawRepeat(n, self.ordered(n.children), in: dc)
            } else {
                var children = self.ordered(n.children)
                if layersOnly { children = children.filter(Self.isBackdropLayer) }
                if objectsOnly { children.removeAll(where: Self.isBackdropLayer) }
                if n === dc.root { children.removeFirst(self.drawBackdropGroup(children, in: dc)) }
                for child in children { self.draw(child, in: dc) }
            }
            c.restoreGState()
        }
        let content = { (dc: PlexampDrawContext) in
            if let amount = self.num(n, "backdropBlur"), amount > 0.01 {
                self.drawBackdropBlur(frame: frame, radius: CGFloat(radius), amount: amount, key: self.slot(n, dc), dc)
            }
            if let amount = self.num(n, "blur"), amount > 0.01 {
                self.drawBlurred(frame: PlexampSliderHandle.subtreeReach(of: n), amount: amount, key: self.slot(n, dc), dc, body)
            } else {
                body(dc)
            }
        }
        // A shadowed group that reads nothing under it is drawn apart and its shadow kept while it looks the same. Not one
        // the scrolled page cuts off: the part past the window's edge casts onto it too.
        if let shadow, blend == nil, let area, dc.scroll == 0 || ctx.boundingBoxOfClipPath.contains(area),
           drawShadowed(key: slot(n, dc), area: area, shadow: shadow, opacity: opacity, dc, content) {
            return
        }
        if let blend, let mode = Self.blendModes[blend] { ctx.setBlendMode(mode) }
        // A blended node and its shadow blend as one picture, the node over its shadow.
        if let shadow, blend != nil {
            dc.transparencyLayer(opacity: opacity, in: area) { dc in
                dc.cg.setShadow(offset: shadow.offset, blur: shadow.blur, color: shadow.color)
                dc.transparencyLayer(in: area, content)
            }
            return
        }
        if let shadow { ctx.setShadow(offset: shadow.offset, blur: shadow.blur, color: shadow.color) }
        if blend != nil || shadow != nil { dc = dc.covered }
        guard layered else { content(dc); return }
        if shadow == nil, let area, drawLayered(area: area, opacity: opacity, dc, content) { return }
        // A layer that reads the backdrop has no `area` (above), so its layer is unbounded: a bounded one would start at its own corner.
        // ponytail: an unbounded layer composites the whole clip; bound it if a heavy backdrop-blur skin measures slow.
        dc.transparencyLayer(opacity: opacity, in: area, content)
    }

    /// The area a layered node and everything in it paints, `reach` points wider, to bound its transparency
    /// layer: Core Graphics makes a layer as large as the clip, most often the whole window, and composites
    /// all of it when the layer ends (the most of a heavy skin's frame, `PlexampFrameCostTests`). Nil, for
    /// an unbounded layer, when something under it can paint outside its frames (`movers`, particles, the
    /// scrolling queue, what stays put on a scrolled page or grows on a pulled one).
    func layerArea(_ n: PlexampSceneNode, reach: CGFloat, _ dc: PlexampDrawContext) -> CGRect? {
        guard n.type != "particles" else { return nil }
        func moves(_ node: PlexampNode) -> Bool {
            node.properties.keys.contains(where: Self.movers.contains)
                || node.blocks.values.contains { $0.keys.contains(where: Self.movers.contains) }
        }
        /// Where one node paints: its frame, a text's lines past it either way as aligned, its glyphs past their line,
        /// and a slider's handle past either end.
        func painted(_ m: PlexampSceneNode) -> CGRect {
            guard m.type == "text" else { return PlexampSliderHandle.reach(of: m).insetBy(dx: -m.strokeReach, dy: -m.strokeReach) }
            let f = m.frame
            let text = m.textLayout
            let em = CGFloat(m.textStyle.size)
            return f.insetBy(dx: -max(0, text.size.width - f.width) - em, dy: -max(0, text.size.height - f.height) - max(em, text.lineHeight))
        }
        /// Where a node and everything in it paint, or nil when that can't be known before drawing. A node
        /// that shifts and scales (a key pressed in, an icon nudged) paints its own area moved and grown
        /// about its centre by today's values, never shrunk; one that turns, blurs or casts a shadow, `spread`'s.
        func extent(_ m: PlexampSceneNode) -> CGRect? {
            guard m.type != "particles", dc.scroll == 0 || m.node.properties["fixed"] as? Bool != true,
                  !dc.growing.contains(ObjectIdentifier(m)) else { return nil }
            var area = painted(m)
            if let box = dc.scrollBox, box.node == ObjectIdentifier(m.node) {
                // Its rows show only between its top and its foot, however far they are scrolled (`drawScrolled`).
                let window = Self.scrollWindow(box.frame)
                var rows = CGRect.null
                for k in m.children { rows = extent(k).map { rows.union($0) } ?? window }
                rows = rows.isNull ? .null : CGRect(x: rows.minX, y: window.minY, width: rows.width, height: window.height).intersection(window)
                return moves(m.node) ? nil : area.union(rows)
            }
            for k in m.children {
                guard let e = extent(k) else { return nil }
                area = area.union(e)
            }
            guard moves(m.node) else { return area }
            guard let turned = Self.spread(area, m) else { return nil }
            area = turned
            // As `applyTransform` draws it: scaled about the node's centre, then moved by its translate.
            let s = CGFloat(max(1, abs(num(m, "scale") ?? 1)))
            let c = CGPoint(x: m.frame.midX, y: m.frame.midY)
            let tx = CGFloat(num(m, "translateX") ?? 0), ty = CGFloat(num(m, "translateY") ?? 0)
            return CGRect(x: c.x + (area.minX - c.x) * s + tx, y: c.y + (area.minY - c.y) * s + ty,
                          width: area.width * s, height: area.height * s)
        }
        var area = painted(n)
        // The root's own paint grows past its frame when pulled (`draw`), and its layer must hold that too.
        if n === dc.root, dc.pull != 0 { area = area.union(n.frame.insetBy(dx: 0, dy: -abs(dc.pull))) }
        for k in n.children {
            guard let e = extent(k) else { return nil }
            area = area.union(e)
        }
        guard dc.scrollBox?.node != ObjectIdentifier(n.node), area.width.isFinite, area.height.isFinite else { return nil }
        // A stroke's half and an icon's overhang past its box.
        return area.insetBy(dx: -reach - 4, dy: -reach - 4)
    }

    /// A repeat's item, and the swipe under way on it: an item that reads `item.swipe`/`item.swipeX` draws the
    /// swipe itself; any other slides whole with the pointer over the standard player's look, Up Next's red
    /// with a trash can that fills once letting go takes the row out (skins.md § *A play queue*).
    func drawSwiped(_ item: PlexampSceneNode, in dc: PlexampDrawContext) {
        let ctx = dc.cg
        // A row held and dragged rides with the pointer, over the rest (skins.md § *A play queue*).
        if let held = content.held, item.queueIndex == held.index {
            ctx.saveGState()
            ctx.translateBy(x: 0, y: CGFloat(held.y))
            ctx.setShadow(offset: CGSize(width: 0, height: -4 * dc.pixelScale), blur: 12 * dc.pixelScale, color: CGColor(gray: 0, alpha: 0.35))
            draw(item, in: dc.covered)
            ctx.restoreGState()
            return
        }
        guard let swipe = content.swipe, swipe.x < 0, item.queueIndex == swipe.index,
              !item.node.readsItemSwipe else { draw(item, in: dc); return }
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
        draw(item, in: dc)
        ctx.restoreGState()
    }

    /// When each node that waits (`waitFor`) was first drawn and when its pictures came, by node and entry.
    private var appearing: [ControlKey: (seen: Double, ready: Double?)] = [:]

    /// How far a node that waits for its pictures has appeared, 0 to 1 (skins.md § `waitFor`, `appear`): nothing
    /// until they come or `wait` seconds pass, then a `fade` eased in and out; `"appear": false` shows it at once.
    // ponytail: `stagger` and `together` (entries waiting for each other) aren't kept; each entry appears on its own.
    private func appearShare(_ n: PlexampSceneNode, waitFor: [String]) -> Double {
        let ready = waitFor.allSatisfy {
            switch $0 {
            // NullPlayer has no artist pictures: the cover stands in for one, as in an `art`.
            case "item", "itemArtist": return content.cover(of: n.source) != nil
            case "art", "artist": return content.cover != nil && machine.inputs["artCurrent"].truth
            default: return true
            }
        }
        let spec = n.node.properties["appear"]
        if spec as? Bool == false { return ready ? 1 : 0 }
        let d = spec as? [String: Any] ?? [:]
        let wait = (d["wait"] as? NSNumber)?.doubleValue ?? 6, fade = max(0.01, (d["fade"] as? NSNumber)?.doubleValue ?? 0.3)
        let now = machine.inputs["realTime"].number
        let key = Self.key(n)
        if appearing.count > 512 { appearing.removeAll() }
        var state = appearing[key] ?? (now, nil)
        // Outside a repeat it waits again for each new track's.
        if n.entryKey == nil, now - machine.inputs["changed"].number > state.seen + 0.05 { state = (now, nil) }
        if state.ready == nil, ready || now - state.seen >= wait { state.ready = now }
        appearing[key] = state
        guard let since = state.ready.map({ now - $0 }) else { return 0 }
        let x = min(1, max(0, since / fade))
        return x * x * (3 - 2 * x)
    }

    /// What of a scrolling box's rows shows: all between its top and its foot, and to either side of it.
    private static func scrollWindow(_ frame: CGRect) -> CGRect {
        CGRect(x: frame.minX - 1_000, y: frame.minY, width: frame.width + 2_000, height: frame.height)
    }

    /// The scrolling box's rows: clipped to it, moved up by the scroll, and faded out at its foot.
    private func drawScrolled(_ box: PlexampSceneNode, in frame: CGRect, offset: CGFloat, fade: CGFloat, _ dc: PlexampDrawContext) {
        let ctx = dc.cg, window = Self.scrollWindow(frame)
        let rows = { self.drawRows(box, in: frame, offset: offset, fade: fade, $0) }
        ctx.saveGState()
        ctx.clip(to: window)
        if !drawLayered(area: window, opacity: 1, dc, rows) { dc.transparencyLayer(rows) }
        ctx.restoreGState()
    }

    /// The rows `drawScrolled` clips, and the fade over their foot, into a layer of their own.
    private func drawRows(_ box: PlexampSceneNode, in frame: CGRect, offset: CGFloat, fade: CGFloat, _ dc: PlexampDrawContext) {
        let kids = box.children, ctx = dc.cg
        ctx.saveGState()
        ctx.translateBy(x: 0, y: -offset)
        if box.type == "repeat" { drawRepeat(box, ordered(kids), in: dc) } else { for child in ordered(kids) { draw(child, in: dc) } }
        ctx.restoreGState()
        guard fade > 0 else { return }
        // The strip it fades and no more, and past the foot, where the box's own clip ends it, or a foot between two
        // pixels leaves its last row half faded.
        let strip = Self.scrollWindow(CGRect(x: frame.minX, y: frame.maxY - fade - 1, width: frame.width, height: fade + 5))
        let toDevice = ctx.userSpaceToDeviceSpaceTransform
        guard toDevice.b == 0, toDevice.c == 0, !ctx.reversesAxes else {
            ctx.saveGState()
            ctx.setBlendMode(.destinationOut)
            Self.drawFade(to: frame.maxY, over: fade, in: ctx, strip)
            ctx.restoreGState()
            return
        }
        // Kept: a gradient is worked out for every pixel each time it is drawn. Over whole pixels and not under the box's
        // clip, which would halve that last row twice.
        let device = ctx.shownPixels(of: strip), shown = device.applying(toDevice.inverted())
        // The space's scale is in it too: `shown` is the device's pixels in that space, so the same pixels at another scale differ.
        let place = "\(device.size)/\((frame.maxY - shown.minY) * dc.pixelScale)/\(fade * dc.pixelScale)/\(toDevice.a)/\(toDevice.d)"
        if effects.fade?.place != place {
            effects.fade = offscreen(shown, dc) { Self.drawFade(to: frame.maxY, over: fade, in: $0.cg, strip) }.map { (place, $0) }
        }
        guard let kept = effects.fade?.picture else { return }
        ctx.saveGState()
        ctx.setBlendMode(.destinationOut)
        ctx.draw(flipped: kept, in: shown)
        ctx.restoreGState()
    }

    /// Clear to opaque black down to `foot` over `length` points, and on below it, in `strip`.
    private static func drawFade(to foot: CGFloat, over length: CGFloat, in ctx: CGContext, _ strip: CGRect) {
        guard let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                                        colors: [CGColor(gray: 0, alpha: 0), CGColor(gray: 0, alpha: 1)] as CFArray, locations: [0, 1]) else { return }
        ctx.saveGState()
        ctx.clip(to: strip)
        ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: foot - length), end: CGPoint(x: 0, y: foot), options: [.drawsAfterEndLocation])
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

    /// A node the frame skipped (see-through, or in a picture kept from an earlier one) is pressed where its expressions put it.
    /// Read without easing, whose state is the drawing's.
    func placeUndrawn(_ scene: PlexampScene) {
        scene.visit { n in
            guard n.drawnMove == nil, ["translateX", "translateY", "rotate", "scale"].contains(where: { n.node.properties[$0] != nil }) else { return }
            bind(n)
            func number(_ key: String) -> CGFloat? { n.node.number(key, machine: machine).map { CGFloat($0) } }
            n.drawnMove = PlexampDrawnMove(by: CGPoint(x: number("translateX") ?? 0, y: number("translateY") ?? 0),
                                           turns: number("rotate") ?? 0, scale: number("scale") ?? 1)
        }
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
        // Kept for the press that finds this node: it is where the node was drawn, not what its expressions say now.
        n.drawnMove = PlexampDrawnMove(by: CGPoint(x: tx, y: ty), turns: CGFloat(rotate), scale: CGFloat(scale))
        guard tx != 0 || ty != 0 || rotate != 0 || scale != 1 else { return }
        ctx.translateBy(x: frame.midX + tx, y: frame.midY + ty)
        if rotate != 0 { ctx.rotate(by: rotate * 2 * .pi) }
        if scale != 1 { ctx.scaleBy(x: scale, y: scale) }
        ctx.translateBy(x: -frame.midX, y: -frame.midY)
    }

    /// A node turned in 3D (`rotateX`, `rotateY`, `perspective`): drawn flat into a picture of itself and
    /// everything in it, which is then mapped through the turn about its centre, after its 2D transforms.
    private func drawTurned(_ n: PlexampSceneNode, frame: CGRect, entrance: Double, _ dc: PlexampDrawContext) {
        let ctx = dc.cg
        let bounds = PlexampSliderHandle.subtreeReach(of: n)
        var flattened = dc
        flattened.flattening = n
        // One too large for a picture (Hard Bop's 6000-point title line) is drawn coarser, not left out.
        guard bounds.width > 0, bounds.height > 0 else { return }
        flattened.pixelScale = PlexampValue.fittingScale(dc.pixelScale, width: Double(bounds.width), height: Double(bounds.height))
        guard let flat = offscreen(bounds, flattened, { self.draw(n, in: $0) }) else { return }
        let corners = [CGPoint(x: bounds.minX, y: bounds.minY), CGPoint(x: bounds.maxX, y: bounds.minY),
                       CGPoint(x: bounds.maxX, y: bounds.maxY), CGPoint(x: bounds.minX, y: bounds.maxY)]
        // Wider before it turns, for a face seen from off to one side.
        let stretch = CGFloat(num(n, "stretch") ?? 1)
        let turned = PlexampPerspective.project(corners.map { CGPoint(x: frame.midX + ($0.x - frame.midX) * stretch, y: $0.y) }, centre: CGPoint(x: frame.midX, y: frame.midY),
                                                rotateX: num(n, "rotateX") ?? 0, rotateY: num(n, "rotateY") ?? 0,
                                                perspective: num(n, "perspective") ?? PlexampPerspective.defaultEye)
        ctx.saveGState()
        defer { ctx.restoreGState() }
        if dc.scroll != 0, n.node.properties["fixed"] as? Bool == true { ctx.translateBy(x: 0, y: dc.scroll) }
        applyTransform(n, frame: frame, entrance: entrance, ctx)
        // The turn is drawn in whole device pixels, its 2D transforms folded into the warp, so the picture
        // the GPU makes is copied into place, never resampled again.
        let toDevice = ctx.userSpaceToDeviceSpaceTransform
        let device = turned.map { $0.applying(toDevice) }
        let xs = device.map(\.x), ys = device.map(\.y)
        let box = CGRect(x: xs.min()!.rounded(.down), y: ys.min()!.rounded(.down),
                         width: xs.max()!.rounded(.up) - xs.min()!.rounded(.down), height: ys.max()!.rounded(.up) - ys.min()!.rounded(.down))
            .intersection(ctx.boundingBoxOfClipPath.applying(toDevice).integral)
        let s = CGFloat(flattened.pixelScale)
        // A bitmap's device space runs down from its top left, as a picture's rows do: an output pixel is the
        // device's (box.minX + x, box.minY + y), and the flat picture's corners are its pixels'.
        let out = device.map { CGPoint(x: $0.x - box.minX, y: $0.y - box.minY) }
        let flatCorners = [CGPoint(x: 0, y: 0), CGPoint(x: bounds.width * s, y: 0),
                           CGPoint(x: bounds.width * s, y: bounds.height * s), CGPoint(x: 0, y: bounds.height * s)]
        guard !box.isEmpty, let map = PlexampPerspective.homography(from: out, to: flatCorners),
              let picture = turn(flat, key: slot(n, dc), width: Int(box.width), height: Int(box.height), map: map) else { return }
        // Placed in device pixels: from user space in a plain space, where `draw(flipped:)` puts it on whole pixels (concatenating
        // the inverse instead leaves the space a rounding error off the device's, and Core Graphics resamples it all).
        dc.drawDevice(picture, at: box)
    }

    /// `flat` turned on the GPU, or the last picture made of it while it looks the same and is turned alike: a key
    /// that only stands at an angle isn't uploaded and waited for every frame.
    private func turn(_ flat: CGImage, key: String, width: Int, height: Int, map: simd_float3x3) -> CGImage? {
        if let kept = effects.turns[key], kept.map == map, kept.picture.width == width, kept.picture.height == height, kept.flat.looksLike(flat) {
            return kept.picture
        }
        guard let picture = shaders?.warp(flat, width: width, height: height, map: map) else { return nil }
        if effects.turns.count > 32 { effects.turns.removeAll() }
        effects.turns[key] = (flat, map, picture)
        return picture
    }

    // MARK: - Paint

    private func paint(_ n: PlexampSceneNode, frame: CGRect, radius: CGFloat, _ dc: PlexampDrawContext) {
        let ctx = dc.cg
        let shape = CGPath(roundedRect: frame, cornerWidth: radius, cornerHeight: radius, transform: nil)
        // A root that paints its children itself is split by pass: its fill is the backdrop's, its drawing the objects'.
        let splits = n === dc.root && (n.type == "post" || n.type == "feedback") && dc.pass != .whole
        if !(splits && dc.pass == .objects), n.type != "text", n.type != "path", n.type != "icon", let fill = color(n, "fill"), fill >> 24 > 0 {
            ctx.saveGState()
            ctx.setAlpha(dc.opacity)
            ctx.setFillColor(Self.cg(fill))
            // A path is filled through a mask, even a plain rectangle's: three times a fill's cost for a whole window.
            if radius > 0 { ctx.addPath(shape); ctx.fillPath() } else { ctx.fill(frame) }
            ctx.restoreGState()
        }
        if !(splits && dc.pass.isBackdrop) {
            switch n.type {
            case "shader":
                if let image = shaderImage(n, frame: frame, image: content.cover, dc) {
                    clipped(dc, shape, radius) { $0.draw(image, in: frame, opacity: dc.opacity) }
                }
            case "feedback":
                drawFeedback(n, frame: frame, shape: shape, radius: radius, dc)
            case "post":
                // Its children are drawn at the density its shader reads them at: a quarter of the pixels at 1 on a 2x screen.
                var dense = dc
                dense.pixelScale = density(n, dc)
                let density = dense.pixelScale
                let children = offscreen(frame, dense) { c in for child in self.ordered(n.children) { self.draw(child, in: c) } }
                let extra = children.map { ["content": PlexampShaderRuntime.Input.picture(.init(image: $0, scale: CGSize(width: density, height: density),
                                                                                        lasting: false))] } ?? [:]
                if let image = shaderImage(n, frame: frame, image: content.cover, dc, extra: extra) ?? children {
                    clipped(dc, shape, radius) { $0.draw(image, in: frame) }
                }
            case "art":
                drawArt(n, frame: frame, shape: shape, radius: radius, dc)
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
            case "spectrum":
                drawSpectrum(n, frame: frame, ctx)
            case "widget" where PlexampRatingWidget.isOne(n):
                drawRatingWidget(in: frame, ctx)
            case "particles":
                ctx.setAlpha(dc.opacity)
                PlexampParticles.draw(n, frame: frame, machine: machine, ink: color(n, "color") ?? 0xFFFF_FFFF,
                                      paint: n.node.properties["shader"] == nil ? nil : shaderImage(n, frame: frame, image: content.cover, dc),
                                      apart: dc.opacity < 0.998 || n.node.properties["blend"] != nil, in: ctx)
            default:
                break
            }
        }
        if let stroke = color(n, "stroke"), stroke >> 24 > 0, n.type != "path" {
            let w = CGFloat(num(n, "strokeWidth") ?? 1)
            // Centred on the edge (measured in Plexamp 5.1.0-beta.6).
            ctx.addPath(shape)
            ctx.setStrokeColor(Self.cg(stroke))
            ctx.setLineWidth(w)
            ctx.strokePath()
        }
    }

    func clipped(_ dc: PlexampDrawContext, _ shape: CGPath, _ radius: CGFloat, _ body: (PlexampDrawContext) -> Void) {
        guard radius > 0 else { body(dc); return }
        let ctx = dc.cg
        ctx.saveGState()
        ctx.addPath(shape)
        ctx.clip()
        body(dc.covered)
        ctx.restoreGState()
    }

    /// Draws `body` into a picture of `frame` at `scale` pixels a point (the device's unless given), the
    /// frame's top left its origin.
    func offscreen(_ frame: CGRect, _ dc: PlexampDrawContext, scale: Double? = nil, _ body: (PlexampDrawContext) -> Void) -> CGImage? {
        let scale = scale ?? dc.pixelScale
        let w = PlexampValue.pixels((frame.width * scale).rounded(.up)), h = PlexampValue.pixels((frame.height * scale).rounded(.up))
        guard PlexampValue.picture(w, h), let c = CGContext.premultipliedSRGB(width: w, height: h) else { return nil }
        c.translateBy(x: 0, y: CGFloat(h))
        c.scaleBy(x: scale, y: -scale)
        c.translateBy(x: -frame.minX, y: -frame.minY)
        body(dc.onto(c))
        return c.picture()
    }

    /// The pixels a point a node's shader is run at: its `density`, never more than the device's.
    func density(_ n: PlexampSceneNode, _ dc: PlexampDrawContext) -> Double {
        num(n, "density").map { min($0, dc.pixelScale) } ?? dc.pixelScale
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

    /// A uniform's value now, before any easing: what the node gives it, else the program's variable or the input of
    /// its name. Every reader of a shader's uniforms asks here, so a kept picture goes by what is drawn.
    func uniform(_ n: PlexampSceneNode, _ name: String) -> (value: PlexampValue, given: Bool) {
        if let raw = (n.node.properties["uniforms"] as? [String: Any])?[name],
           let v = Self.bound(raw, machine) ?? n.node.value("uniforms." + name, raw: raw, machine: machine) {
            if case .string = v, let number = v.numeral { return (.float(number), true) }
            return (v, true)
        }
        return (machine[name], false)
    }

    /// The arrays a node hands its shader as the picture `texture` (its `data`: one array's name, or a list, a row
    /// each), each the program's or an input's; nil when it names none. A name that isn't an array is an empty row
    /// (zeros), so the rows after it keep their place.
    func arrays(_ n: PlexampSceneNode, _ texture: String) -> [[Double]]? {
        guard let raw = (n.node.properties["data"] as? [String: Any])?[texture] else { return nil }
        return ((raw as? [String]) ?? (raw as? String).map { [$0] } ?? []).map {
            if case .array(let values) = machine[$0] { return values }
            return []
        }
    }

    /// The node's shader, looked up once a skin by its name; nil while it is still compiling, or if it can't be.
    func compiledShader(_ n: PlexampSceneNode) -> PlexampShaderRuntime.Compiled? {
        guard let shaders, let name = n.node.properties["shader"] as? String else { return nil }
        if let known = compiledShaders[name] { return known }
        guard let source = skin.package.shaders[name] else { return nil }
        do {
            let compiled = try shaders.compile(name, source: source, library: skin.json["library"] as? String)
            compiledShaders[name] = .some(compiled)
            return compiled
        } catch {
            if error as? PlexampShaderError != .pending { compiledShaders[name] = .some(nil) }
            return nil
        }
    }

    /// The node's shader drawn over `frame`, its picture at the device's pixels (`atDensity`: at the node's
    /// `density`, as a `feedback` keeps its frames). `extra` are textures of the frame's own (a `post`'s
    /// `content`, a `feedback`'s `previous`), which change every frame, so a shader given any is never cached.
    func shaderImage(_ n: PlexampSceneNode, frame: CGRect, image: CGImage?, _ dc: PlexampDrawContext,
                     extra: [String: PlexampShaderRuntime.Input] = [:], atDensity: Bool = false) -> CGImage? {
        guard let shaders, let compiled = compiledShader(n) else { return nil }
        let density = density(n, dc)
        let pixels = CGSize(width: (frame.width * density).rounded(.up), height: (frame.height * density).rounded(.up))
        let output = atDensity ? pixels : CGSize(width: (frame.width * dc.pixelScale).rounded(.up), height: (frame.height * dc.pixelScale).rounded(.up))
        var inputs: [String: PlexampShaderRuntime.Input] = [:]
        for texture in compiled.shader.textures {
            if let given = extra[texture] {
                inputs[texture] = given
            } else if let rows = arrays(n, texture) {
                // Past what a texture holds the array is refused: its texture is blank and it has no size either.
                inputs[texture] = PlexampShaderRuntime.Input.array(rows)
            } else {
                let picture = texture == "image" ? image : (n.node.properties["images"] as? [String: String])?[texture].flatMap(picture)
                if let picture {
                    inputs[texture] = texture == "image" ? Self.coverMapping(picture, frame.size) : .picture(.init(image: picture))
                }
            }
        }
        func value(_ u: PlexampTranslatedShader.Uniform) -> PlexampValue {
            switch u.name {
            case "resolution": return .vector(SIMD4(frame.width, frame.height, 0, 0), 2)
            case "pixelRatio": return .float(density)
            default:
                if u.name.hasSuffix("Size"), let size = inputs[String(u.name.dropLast(4))]?.size {
                    return .vector(SIMD4(Double(size.width), Double(size.height), 0, 0), 2)
                }
                let now = uniform(n, u.name)
                guard now.given, let timing = PlexampMotionTiming.uniform(n.node, u.name) else { return now.value }
                let k = Self.key(n)
                return motion.ease(PlexampMotion.Key(node: k.node, entry: k.entry, property: "uniforms." + u.name), to: now.value,
                                   seconds: timing.seconds, curve: timing.curve)
            }
        }
        let tag = PlexampShaderRuntime.Tag(
            values: compiled.shader.skinUniforms.map(value) + PlexampShaderRuntime.Tag.rows(of: compiled.shader.textures, in: inputs),
            pictures: compiled.shader.textures.map { inputs[$0]?.image })
        let key = slot(n, dc)
        if let hit = shaderCache[key], hit.signature == tag, hit.image.width == PlexampValue.pixels(output.width), hit.image.height == PlexampValue.pixels(output.height),
           extra.isEmpty {
            shaderCurrent.insert(key)
            return hit.image
        }
        shaderCurrent.remove(key)
        // A `feedback` shader reads its own last frame, so its result is waited for, even in the window: one handed
        // back a frame late would start each frame from the one two before, two chains drawn in turn.
        if n.type == "feedback" { return shaders.run(compiled, pixels: pixels, output: output, scale: density, value: value, inputs: inputs) }
        guard let result = shaders.run(compiled, key: key, tag: tag, pixels: pixels, output: output, scale: density, value: value, inputs: inputs)
        else { return nil }
        if shaderCache.count > 512 { shaderCache.removeAll() }
        // Kept for what it was run for: a live runtime's may be the frame before's.
        shaderCache[key] = (result.tag, result.image)
        if result.tag == tag { shaderCurrent.insert(key) }
        return result.image
    }

    /// Whether a shader node's last draw showed its own values' result (`drawBackdropGroup` keeps only such a picture).
    func shaderDrawnCurrent(_ n: PlexampSceneNode, _ dc: PlexampDrawContext) -> Bool {
        shaderCurrent.contains(slot(n, dc))
    }

    /// What a node's kept pictures go by: its tree node, the queue entry it draws for, and the pass, as a frame
    /// draws a backdrop's nodes twice, behind the queue's column at the window's size and in the player at its own.
    func slot(_ n: PlexampSceneNode, _ dc: PlexampDrawContext) -> String {
        let key = Self.key(n)
        return "\(key.node)/\(key.entry)\(dc.pass == .columnBackdrop ? "/backdrop" : "")"
    }

    /// The cover cropped to fill a node of `size` points, as a shader's `image` sees it.
    private static func coverMapping(_ image: CGImage, _ size: CGSize) -> PlexampShaderRuntime.Input {
        let iw = CGFloat(image.width), ih = CGFloat(image.height)
        let s = max(size.width / iw, size.height / ih)
        let offset = CGPoint(x: (size.width - iw * s) / 2, y: (size.height - ih * s) / 2)
        return .picture(.init(image: image, scale: CGSize(width: 1 / s, height: 1 / s), offset: CGPoint(x: -offset.x / s, y: -offset.y / s)))
    }

    // MARK: - Art

    private func picture(_ path: String) -> CGImage? {
        if let hit = pictures[path] { return hit }
        guard let data = try? skin.package.file(path, limit: 64 * 1_024 * 1_024),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil), PlexampValue.picture(image.width, image.height) else { return nil }
        pictures[path] = image
        return image
    }

    func artImage(_ n: PlexampSceneNode) -> CGImage? {
        let key = n.node.value("image", machine: machine)?.text ?? "cover"
        switch key {
        case "cover", "", "artist": return content.cover
        case "item", "itemArtist":
            return content.cover(of: n.source)
        case "picked": return content.picked.cover
        case "source", "addedBy", "roomHost", "partyQr": return nil
        default:
            if key.hasPrefix("roomListener") { return nil }
            return picture(key)
        }
    }

    private func drawArt(_ n: PlexampSceneNode, frame: CGRect, shape: CGPath, radius: CGFloat, _ dc: PlexampDrawContext) {
        let ctx = dc.cg
        guard let image = artImage(n) else { return }
        if n.node.properties["shader"] != nil {
            if let shaded = shaderImage(n, frame: frame, image: image, dc) {
                clipped(dc, shape, radius) { $0.draw(shaded, in: frame, opacity: dc.opacity) }
            }
            return
        }
        if let crop = faceCrop(n, image, frame) {
            let s = frame.width / crop.width
            let whole = CGRect(x: frame.minX - crop.minX * s, y: frame.minY - crop.minY * s, width: CGFloat(image.width) * s, height: CGFloat(image.height) * s)
            ctx.saveGState()
            defer { ctx.restoreGState() }
            ctx.addPath(shape)
            ctx.clip()
            return ctx.draw(flipped: image, in: whole, opacity: dc.opacity)
        }
        let iw = CGFloat(image.width), ih = CGFloat(image.height)
        let contain = (n.node.properties["fit"] as? String) == "contain"
        let s = contain ? min(frame.width / iw, frame.height / ih) : max(frame.width / iw, frame.height / ih)
        let drawn = CGRect(x: frame.midX - iw * s / 2, y: frame.midY - ih * s / 2, width: iw * s, height: ih * s)
        ctx.saveGState()
        ctx.addPath(contain ? CGPath(roundedRect: drawn, cornerWidth: radius, cornerHeight: radius, transform: nil) : shape)
        ctx.clip()
        ctx.draw(flipped: resampled(image, covering: drawn, in: ctx), in: drawn, opacity: dc.opacity)
        ctx.restoreGState()
    }

    /// The part of the artist's picture an `art` with `focus: face` shows; nil for any other, and for a picture without a face.
    private func faceCrop(_ n: PlexampSceneNode, _ image: CGImage, _ frame: CGRect) -> CGRect? {
        guard n.node.properties["focus"] as? String == "face", n.node.value("image", machine: machine)?.text == "artist",
              frame.width > 0, frame.height > 0 else { return nil }
        let key = ObjectIdentifier(image)
        // ponytail: cleared when more than 8 pictures are kept; a cover that has left the screen is found again if it comes back.
        if effects.faces[key] == nil {
            if effects.faces.count >= 8 { effects.faces = [:] }
            effects.faces[key] = (image, PlexampFace.biggest(in: image))
        }
        guard let face = effects.faces[key]?.found else { return nil }
        return PlexampFace.crop(CGSize(width: image.width, height: image.height), aspect: frame.width / frame.height, face: face,
                                zoom: num(n, "zoom") ?? 1, margin: num(n, "margin") ?? 1.8)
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
        let w = PlexampValue.pixels(device.width.rounded()), h = PlexampValue.pixels(device.height.rounded())
        guard PlexampValue.picture(w, h) else { return image }
        let key = Resampled(source: ObjectIdentifier(image), width: w, height: h)
        if let hit = resampledPictures[key], hit.source === image { return hit.image }
        guard let c = CGContext.premultipliedSRGB(width: w, height: h) else { return image }
        c.interpolationQuality = .high
        c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let scaled = c.picture() else { return image }
        if resampledPictures.count >= 64 { resampledPictures.removeAll() }
        resampledPictures[key] = (image, scaled)
        return scaled
    }

    // MARK: - Text, paths

    private func drawText(_ n: PlexampSceneNode, frame: CGRect, _ ctx: CGContext) {
        let layout = n.textLayout
        let ink = color(n, "color") ?? 0xFFFF_FFFF
        ctx.saveGState()
        let overflow = Double(layout.size.width - frame.width)
        if overflow > 0.5 { ctx.clip(to: frame.insetBy(dx: 0, dy: -layout.lineHeight)) }
        if !n.links.isEmpty { drawLinkChip(n, ink: ink, ctx) }
        ctx.setFillColor(Self.cg(ink))
        if let sung = n.sung {
            let sweep = PlexampSungText(n, sung, ink: ink, sungInk: color(n, "sung"), machine: machine)
            for run in textRuns(n, layout, frame: frame) { sweep.draw(layout, in: run.rect, align: run.align, ctx) }
            ctx.restoreGState()
            return
        }
        if let source = n.node.properties["glyphs"] as? String, let program = n.node.itemProgram(source, machine: machine) {
            let hovered = hoveredLink(in: n)
            PlexampGlyphs.draw(layout, words: n.textWords, program: program, rect: frame, align: n.textStyle.align,
                               machine: machine, in: ctx, each: { [machine] in n.readLink($0, hovered: hovered, machine) },
                               color: { i in n.link(ofCharacter: i).flatMap { self.linkColor(n, $0) } })
            ctx.restoreGState()
            return
        }
        let runs = textRuns(n, layout, frame: frame)
        if n.links.isEmpty { for run in runs { layout.draw(in: ctx, rect: run.rect, align: run.align) } } else { drawLinked(n, layout, runs, ctx) }
        ctx.restoreGState()
    }

    /// Where a text's layout is drawn: its frame, or one line too long slid to show its end (skins.md § `text`: `scroll`), on the
    /// wall clock, and a `loop` with a copy after it.
    func textRuns(_ n: PlexampSceneNode, _ layout: PlexampTextLayout, frame: CGRect) -> [(rect: CGRect, align: String)] {
        let overflow = Double(layout.size.width - frame.width)
        guard overflow > 0.5, let mode = n.node.properties["scroll"] as? String else { return [(frame, n.textStyle.align)] }
        let k = Self.key(n)
        var since = motion.since(PlexampMotion.Key(node: k.node, entry: k.entry, property: ""), text: n.textWords)
        let pause = num(n, "scrollPause") ?? 1.5
        if !n.links.isEmpty { since = linkedSlide(n, elapsed: since, pause: pause) }
        let gap = 2 * n.textStyle.size
        let x = PlexampTextScroll.offset(mode: mode, elapsed: since, overflow: overflow, width: Double(layout.size.width),
                                         pause: pause, speed: num(n, "scrollSpeed") ?? 25, gap: gap)
        // Hebrew and Arabic start at their right and slide the other way.
        let isMirrored = layout.startsAtRight(n.textWords)
        let run = CGRect(x: isMirrored ? frame.maxX - layout.size.width + CGFloat(x) : frame.minX - CGFloat(x), y: frame.minY,
                         width: layout.size.width, height: frame.height)
        guard mode == "loop" else { return [(run, "left")] }
        return [(run, "left"), (run.offsetBy(dx: (isMirrored ? -1 : 1) * (layout.size.width + CGFloat(gap)), dy: 0), "left")]
    }

    private func viewBox(_ n: PlexampSceneNode, fallback: CGRect) -> CGRect {
        if let v = n.node.properties["viewBox"] as? [NSNumber] {
            if v.count == 2 { return CGRect(x: 0, y: 0, width: CGFloat(v[0].doubleValue), height: CGFloat(v[1].doubleValue)) }
            if v.count == 4 { return CGRect(x: CGFloat(v[0].doubleValue), y: CGFloat(v[1].doubleValue), width: CGFloat(v[2].doubleValue), height: CGFloat(v[3].doubleValue)) }
        }
        return fallback
    }

    /// `path` in `box` fitted to `frame`: `contain` keeps its shape, centred; `stretch` fills.
    func fitted(_ path: CGPath, box: CGRect, frame: CGRect, stretch: Bool) -> CGPath {
        guard box.width > 0, box.height > 0 else { return path }
        var sx = frame.width / box.width, sy = frame.height / box.height
        if !stretch { sx = min(sx, sy); sy = sx }
        var t = CGAffineTransform(translationX: frame.midX - box.midX * sx, y: frame.midY - box.midY * sy).scaledBy(x: sx, y: sy)
        return path.copy(using: &t) ?? path
    }

    private func drawPath(_ n: PlexampSceneNode, frame: CGRect, _ ctx: CGContext) {
        guard let d = n.node.value("d", machine: machine)?.text, !d.isEmpty else { return }
        let raw = PlexampSVGPath.path(d)
        var path = fitted(raw, box: viewBox(n, fallback: raw.boundingBoxOfPath), frame: frame,
                          stretch: (n.node.properties["fit"] as? String) == "stretch")
        if n.node.properties["trimStart"] != nil || n.node.properties["trimEnd"] != nil {
            let from = min(1, max(0, num(n, "trimStart") ?? 0)), to = min(1, max(0, num(n, "trimEnd") ?? 1))
            guard from < to else { return }
            path = Path(path).trimmedPath(from: from, to: to).cgPath
        }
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

    static let blendModes: [String: CGBlendMode] = [
        "add": .plusLighter, "screen": .screen, "multiply": .multiply, "overlay": .overlay, "darken": .darken,
        "lighten": .lighten, "dodge": .colorDodge, "burn": .colorBurn, "hardLight": .hardLight, "softLight": .softLight,
        "difference": .difference, "exclusion": .exclusion, "hue": .hue, "saturation": .saturation, "color": .color,
        "luminosity": .luminosity,
    ]
}
