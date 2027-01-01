import CoreGraphics
import Foundation

/// What a renderer keeps of its lists between frames, to move them as they change: each parent's children
/// that came in with `animate` and those on their way out, and each repeat's rows by queue index with the
/// rows gliding, arriving and leaving. Dropped with the renderer, which a new skin replaces.
struct PlexampListMotion {
    var lastAnimated: [PlexampRenderer.ControlKey: [PlexampRenderer.ControlKey: PlexampSceneNode]] = [:]
    var exiting: [PlexampRenderer.ControlKey: [(node: PlexampSceneNode, start: Double)]] = [:]
    var lastRows: [ObjectIdentifier: [Int: PlexampSceneNode]] = [:]
    var gliding: [ObjectIdentifier: [Int: (from: CGPoint, start: Double)]] = [:]
    var arriving: [ObjectIdentifier: [Int: (from: CGFloat, start: Double)]] = [:]
    var leaving: [ObjectIdentifier: [(node: PlexampSceneNode, to: CGFloat, start: Double)]] = [:]
}

extension PlexampRenderer {
    /// A node that came in with `animate` as its `when` turned on goes the same way as it turns off: drawn
    /// where it was last, fading out and sliding back to its `from` (skins.md § `animate`: `exit`, on by default).
    func drawExits(of parent: PlexampSceneNode, _ kids: [PlexampSceneNode], in dc: PlexampDrawContext) {
        let ctx = dc.cg
        let pid = Self.key(parent)
        var now: [PlexampRenderer.ControlKey: PlexampSceneNode] = [:]
        for k in kids where PlexampMotionTiming.entrance(k.node) != nil { now[Self.key(k)] = k }
        let before = listMotion.lastAnimated[pid] ?? [:]
        guard !now.isEmpty || !before.isEmpty || listMotion.exiting[pid] != nil else { return }
        listMotion.lastAnimated[pid] = now.isEmpty ? nil : now
        let t = machine.inputs["realTime"].number
        var out = listMotion.exiting[pid] ?? []
        for (key, old) in before where now[key] == nil && Self.exits(old.node) { out.append((old, t)) }
        out = out.filter { e in PlexampMotionTiming.entrance(e.node.node).map { t - e.start < $0.seconds } ?? false }
        listMotion.exiting[pid] = out.isEmpty ? nil : out
        for e in out {
            guard let spec = PlexampMotionTiming.entrance(e.node.node) else { continue }
            let p = spec.curve.at(min(1, max(0, (t - e.start) / max(spec.seconds, 0.01))))
            ctx.saveGState()
            ctx.translateBy(x: spec.from.x * CGFloat(p), y: spec.from.y * CGFloat(p))
            dc.transparencyLayer(opacity: spec.fade ? 1 - p : 1) { draw(e.node, in: $0) }
            ctx.restoreGState()
        }
    }

    /// Whether a node with `animate` leaves animated: unless its `exit` is `false`.
    private static func exits(_ node: PlexampNode) -> Bool {
        ((node.properties["animate"] as? [String: Any])?["exit"] as? Bool) != false
    }

    /// A repeat's entries as the list moves (skins.md § `repeat`: `animate`, 0.3 s along `inOut` by default):
    /// one that stays glides from its old place to its new, one that arrives slides in from past the edge the
    /// rest moved away from and fades in, and one that goes slides on out and fades away. A repeat whose item
    /// reads `item.at` places its entries itself, and `"animate": false` turns it off.
    func drawRepeat(_ n: PlexampSceneNode, _ kids: [PlexampSceneNode], in dc: PlexampDrawContext) {
        // The stage moves a list that holds its line, as one (`holdLyrics`).
        if n.node.holdsLyrics { return kids.forEach { draw($0, in: dc) } }
        let ctx = dc.cg
        if n.node.browsesLibrary {
            ctx.saveGState()
            ctx.clip(to: n.frame)
            kids.forEach { draw($0, in: dc) }
            drawScrollBar(n, ctx)
            return ctx.restoreGState()
        }
        let id = ObjectIdentifier(n.node)
        var rows: [Int: PlexampSceneNode] = [:]
        for k in kids { rows[k.entryKey ?? 0] = k }
        let previous = listMotion.lastRows[id] ?? [:]
        listMotion.lastRows[id] = rows
        guard let move = PlexampMotionTiming.repeatMove(n.node), let item = n.node.item, !item.readsItemAt, !previous.isEmpty else {
            kids.forEach { drawSwiped($0, of: n, in: dc) }
            return
        }
        let now = machine.inputs["realTime"].number
        func progress(_ start: Double) -> Double { move.curve.at(min(1, max(0, (now - start) / max(move.seconds, 0.01)))) }
        var glides = listMotion.gliding[id] ?? [:], arrivals = listMotion.arriving[id] ?? [:], leavers = listMotion.leaving[id] ?? []
        // A list that runs sideways moves its entries that way.
        let isAcross = (n.node.style["flexDirection"] as? String)?.hasPrefix("row") == true
        // Where the rows that stayed moved, for the edge the others come in from and go out past.
        var shift: CGFloat = 0
        for (q, k) in rows {
            guard let old = previous[q] else { continue }
            let d = CGPoint(x: old.frame.minX - k.frame.minX, y: old.frame.minY - k.frame.minY)
            guard abs(d.x) > 0.5 || abs(d.y) > 0.5 else { continue }
            // From wherever it is drawn now, so a glide caught by another keeps going smoothly.
            let carried = glides[q].map { g in CGPoint(x: g.from.x * (1 - progress(g.start)), y: g.from.y * (1 - progress(g.start))) } ?? .zero
            glides[q] = (CGPoint(x: d.x + carried.x, y: d.y + carried.y), now)
            shift = isAcross ? -d.x : -d.y
        }
        let step = kids.first.map { isAcross ? $0.frame.width : $0.frame.height } ?? 40
        for (q, _) in rows where previous[q] == nil && arrivals[q] == nil { arrivals[q] = (shift < 0 ? step : -step, now) }
        for (q, old) in previous where rows[q] == nil { leavers.append((old, shift < 0 ? -step : step, now)) }
        glides = glides.filter { now - $0.value.start < move.seconds }
        arrivals = arrivals.filter { now - $0.value.start < move.seconds }
        leavers = leavers.filter { now - $0.start < move.seconds }
        listMotion.gliding[id] = glides; listMotion.arriving[id] = arrivals; listMotion.leaving[id] = leavers
        func drawFaded(_ k: PlexampSceneNode, by offset: CGVector, alpha: Double) {
            ctx.saveGState()
            ctx.translateBy(x: offset.dx, y: offset.dy)
            if alpha < 0.998 { dc.transparencyLayer(opacity: alpha) { drawSwiped(k, of: n, in: $0) } } else { drawSwiped(k, of: n, in: dc) }
            ctx.restoreGState()
        }
        /// A shift of `along` points, across the list or down it.
        func axis(_ along: CGFloat) -> CGVector { isAcross ? CGVector(dx: along, dy: 0) : CGVector(dx: 0, dy: along) }
        // `crossfade: false` (a cover flow): a place's new entry shows at once, and the one it showed doesn't fade.
        let fades = n.node.properties["crossfade"] as? Bool != false
        for l in leavers { let p = progress(l.start); drawFaded(l.node, by: axis(l.to * CGFloat(p)), alpha: fades ? 1 - p : 1) }
        for k in kids {
            let q = k.entryKey ?? 0
            if let g = glides[q] {
                let p = progress(g.start)
                drawFaded(k, by: CGVector(dx: g.from.x * CGFloat(1 - p), dy: g.from.y * CGFloat(1 - p)), alpha: 1)
            } else if let a = arrivals[q] {
                let p = progress(a.start)
                drawFaded(k, by: axis(a.from * CGFloat(1 - p)), alpha: fades ? p : 1)
            } else {
                drawSwiped(k, of: n, in: dc)
            }
        }
    }
}
