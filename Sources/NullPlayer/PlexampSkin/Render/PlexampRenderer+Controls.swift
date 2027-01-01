import CoreGraphics
import Foundation

/// The player's controls as the standard player draws them where a skin leaves that to it, and its icons (skins.md
/// § `button`, `rating`, `seek`, `volume`, `spinner`, `icon`).
extension PlexampRenderer {
    /// A `button` with nothing inside draws its icon, or its action's as the standard player draws the
    /// key, lit while it is on (skins.md § `button`: "an icon; a real button underneath").
    func drawStandardKey(_ n: PlexampSceneNode, frame: CGRect, _ ctx: CGContext) {
        // A button that says nothing of how it looks is a hit area laid over a skin's own drawing (the
        // nano's whole-cover play key): only one giving an icon, a colour or a size draws a key.
        let p = n.node.properties
        guard p["icon"] != nil || p["color"] != nil || p["size"] != nil else { return }
        let action = n.node.value("action", machine: machine)?.text ?? ""
        var name = value(n, "icon")?.text ?? "", isOn = false
        if name.isEmpty {
            switch action {
            case "shuffle": (name, isOn) = ("shuffle", machine.inputs["shuffled"].truth)
            case "repeat":
                let mode = Int(machine.inputs["repeat"].number)
                (name, isOn) = (mode == 1 ? "repeat-one" : "repeat", mode > 0)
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
        let side = CGFloat(num(n, "size") ?? 22)
        let box = CGRect(x: frame.midX - side / 2, y: frame.midY - side / 2, width: side, height: side)
        let ink = color(n, "color") ?? 0xFFFF_FFFF
        drawIcon(named: name, color: ink, in: box, ctx)
        // Shuffle on is a dot 5 points over the key's foot, whatever the icon's size (measured in 5.1.0-beta.6; repeat, which
        // couldn't be turned on there, is taken to be alike).
        if isOn {
            ctx.setFillColor(Self.cg(ink))
            ctx.fillEllipse(in: CGRect(x: frame.midX - 2, y: frame.maxY - 9, width: 4, height: 4))
        }
    }

    /// Path data in place of an icon's name: an M and then a number ("M4 12h16"). A name that only
    /// begins with an M is a name: `more`, `menu`, `music` (Rose's ⋯ key drew nothing).
    static func isPathData(_ name: String) -> Bool {
        guard name.first.map({ "Mm".contains($0) }) == true else { return false }
        let rest = name.dropFirst().drop(while: { $0 == " " || $0 == "," })
        return rest.first.map { $0.isNumber || $0 == "-" || $0 == "." } ?? false
    }

    func drawIcon(_ n: PlexampSceneNode, frame: CGRect, _ ctx: CGContext) {
        guard let name = value(n, "icon")?.text, !name.isEmpty else { return }
        drawIcon(named: name, color: color(n, "color") ?? 0xFFFF_FFFF, in: frame, ctx)
    }

    func drawIcon(named name: String, color ink32: UInt32, in frame: CGRect, _ ctx: CGContext) {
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
        guard let icon = PlexampIcons.shared.icon(name) else { return }
        ctx.addPath(fitted(icon.path, box: icon.box, frame: square, stretch: false))
        ctx.setFillColor(ink)
        ctx.fillPath()
    }

    func drawRating(_ n: PlexampSceneNode, frame: CGRect, _ ctx: CGContext) {
        let rating = n.entry.map { PlexampBuiltins.member($0, "rating").number } ?? machine.inputs["rating"].number
        guard rating > 0 else { return }
        let style = Int(machine.inputs["ratingStyle"].number)
        let lit = color(n, "color") ?? 0xFFFF_FFFF
        let unlit = color(n, "track") ?? ((lit & 0x00FF_FFFF) | (UInt32(Double(lit >> 24) * 0.25) << 24))
        let size = CGFloat(num(n, "size") ?? 9), gap = CGFloat(num(n, "gap") ?? 2)
        if style == 0 {
            guard rating >= 5, let heart = PlexampIcons.shared.icon("heart-filled") else { return }
            ctx.addPath(fitted(heart.path, box: heart.box,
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

    func drawSlider(_ n: PlexampSceneNode, frame: CGRect, _ ctx: CGContext) {
        let lit = color(n, "color") ?? 0xFFFF_FFFF
        let rest = color(n, "track") ?? ((lit & 0x00FF_FFFF) | 0x4D00_0000)
        guard lit >> 24 > 0 || rest >> 24 > 0 else { return }
        let value = n.type == "volume" ? machine.inputs["volume"].number : machine.inputs["progress"].number
        let vertical = n.node.properties["vertical"] as? Bool == true
        if n.type == "seekprint" {
            let print: [Double]
            if case .array(let a) = machine.inputs["seekprint"] { print = a } else { print = [] }
            let bars = max(1, min(4_096, PlexampValue.pixels(frame.width / 3)))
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
        // The knob is centred on the value, past the bar's end at either limit; one shape with the played part, so a
        // see-through colour doesn't show twice (measured in Plexamp: `reference/harness.md` § *Measured from the oracle*).
        let knob = PlexampSliderHandle.diameter(n)
        let at = vertical ? CGPoint(x: track.midX, y: played.minY) : CGPoint(x: played.maxX, y: track.midY)
        let radius = min(thick, played.width, played.height) / 2
        let bar = CGPath(roundedRect: played, cornerWidth: radius, cornerHeight: radius, transform: nil)
        ctx.addPath(bar.union(CGPath(ellipseIn: CGRect(x: at.x - knob / 2, y: at.y - knob / 2, width: knob, height: knob), transform: nil)))
        ctx.setFillColor(Self.cg(lit)); ctx.fillPath()
    }

    func drawSpinner(_ n: PlexampSceneNode, frame: CGRect, _ ctx: CGContext) {
        let size = CGFloat(num(n, "size") ?? 22)
        let ink = color(n, "color") ?? (machine.inputs["dark"].truth ? 0xFFFF_FFFF : 0xFF00_0000)
        let width = CGFloat(num(n, "strokeWidth") ?? max(1.5, Double(size) / 9))
        let turn = CGFloat(machine.inputs["realTime"].number * 1.1) * 2 * .pi
        ctx.addArc(center: CGPoint(x: frame.midX, y: frame.midY), radius: size / 2 - width / 2, startAngle: turn, endAngle: turn + 1.5 * .pi, clockwise: false)
        ctx.setStrokeColor(Self.cg(ink)); ctx.setLineWidth(width); ctx.setLineCap(.round)
        ctx.strokePath()
    }

    /// A `spectrum`'s bars and their peak caps (skins.md § `spectrum`), a bar as tall as its band and a cap two points
    /// thick at its peak, on the floor in silence as in Plexamp's window. A cap down on its bar keeps a point clear of
    /// it, so every band shows one; in Plexamp's own picture of Obsidian it runs into the bar.
    func drawSpectrum(_ n: PlexampSceneNode, frame: CGRect, _ ctx: CGContext) {
        guard case .array(let levels) = machine.inputs["spectrum"], case .array(let peaks) = machine.inputs["peaks"],
              !levels.isEmpty, levels.count == peaks.count, frame.width > 0, frame.height > 0 else { return }
        let bars = max(1, min(levels.count, PlexampValue.pixels(num(n, "bars") ?? 32)))
        let gap = CGFloat(num(n, "gap") ?? 2), width = (frame.width - gap * CGFloat(bars - 1)) / CGFloat(bars)
        guard width > 0, width.isFinite else { return }
        ctx.setFillColor(Self.cg(color(n, "color") ?? 0xFFFF_FFFF))
        let travel = max(0, frame.height - 3)
        func height(_ level: Double) -> CGFloat { travel * CGFloat(min(1, max(0, level))) }
        for b in 0..<bars {
            let band = b * levels.count / bars, x = frame.minX + CGFloat(b) * (width + gap)
            // The cap sits a point above a bar it is down on (less, under a bar shorter than a point).
            let bar = height(levels[band]), clearance = min(1, bar)
            let under = max(bar, height(peaks[band])) + clearance
            ctx.addRect(CGRect(x: x, y: frame.maxY - bar, width: width, height: bar))
            ctx.addRect(CGRect(x: x, y: frame.maxY - under - 2, width: width, height: 2))
        }
        ctx.fillPath()
    }

    /// The `rating` widget. Unlit stars are outlines at 0.6 of white, measured in Plexamp's window.
    // ponytail: a lit star is plain white, unmeasured, as no rated track was playing to capture.
    func drawRatingWidget(in frame: CGRect, _ ctx: CGContext) {
        let rating = machine.inputs["rating"].number
        for star in 1...5 {
            let halves = rating - Double(star - 1) * 2
            let name = halves >= 2 ? "star-full" : halves >= 1 ? "star-half" : "star-empty"
            drawIcon(named: name, color: halves >= 1 ? 0xFFFF_FFFF : 0x99FF_FFFF, in: PlexampRatingWidget.cell(star, in: frame).insetBy(dx: 0.9, dy: 0), ctx)
        }
    }
}

/// The slider handle's shape, one definition for the drawing, the shadow's area and the press: a disc centred on the
/// value, 14 points or the bar's thickness if less, so it overhangs the bar's ends only, never its sides.
enum PlexampSliderHandle {
    /// A `seek` or `volume` carries a handle; a `seekprint` is only bars.
    static func hasHandle(_ n: PlexampSceneNode) -> Bool { n.type == "seek" || n.type == "volume" }

    static func diameter(_ n: PlexampSceneNode) -> CGFloat {
        min(n.node.properties["vertical"] as? Bool == true ? n.frame.width : n.frame.height, 14)
    }

    /// Where a node paints or takes a press: its frame, and for a handle, its overhang past either end.
    static func reach(of n: PlexampSceneNode) -> CGRect {
        guard hasHandle(n) else { return n.frame }
        let vertical = n.node.properties["vertical"] as? Bool == true
        let r = diameter(n) / 2
        return n.frame.insetBy(dx: vertical ? 0 : -r, dy: vertical ? -r : 0)
    }

    /// Where a node and everything in it paint, handles included: the offscreen pictures a blur or a turn makes are
    /// bounded by this, or a handle past its frame is cut off.
    static func subtreeReach(of n: PlexampSceneNode) -> CGRect {
        n.children.reduce(reach(of: n)) { $0.union(subtreeReach(of: $1)) }
    }
}
