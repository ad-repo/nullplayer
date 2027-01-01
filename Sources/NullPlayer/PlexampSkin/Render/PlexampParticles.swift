import CoreGraphics
import Foundation

/// One particle as its item program left it (`skins.md` § `particles`): x and y 0–1 across the node.
struct PlexampParticle: Equatable {
    var x = 0.0, y = 0.0
    var x2: Double?, y2: Double?
    /// Points: a line's width, a circle's diameter, a square's, path's or icon's side.
    var size = 2.0
    var alpha = 1.0
    var color: UInt32?
    /// Turns.
    var rotate = 0.0
}

/// A node's item program — a `particles` node's `void item(int i, int n, out Particle p)`, a text's
/// `glyphs` `void item(int i, int n, out Glyph p)`, a feedback's `warp` `void item(out WarpPoint p)` — compiled
/// once for the node against the skin's machine (it reads the program's names) but kept out of the machine's
/// function table, helpers too, so nothing it defines collides with another node's or the skin's. Its `carry` variables pass from one item to the next and start afresh each
/// frame; with `persist` each item keeps its own across frames (`language.md` § *Items*).
final class PlexampItemProgram {
    private let item: PlexampCompiledFunction
    /// The member names the program uses (`p.alpha` is `alpha`), found once for `unset`.
    private let members: Set<String>
    private let recordIndex: Int
    private let helpers = PlexampFunctionTable()
    /// The carries' slots in the machine and their declared starting values.
    private let carries: [(slot: Int, initial: PlexampValue)]
    /// Each particle's carries as it left them last frame, for `persist`.
    private var kept: [[PlexampValue]] = []

    init(source: String, machine: PlexampMachine) throws {
        var compiler = PlexampCompiler(machine: machine, externals: PlexampSkinProgram.externals)
        compiler.helpers = helpers
        var item: PlexampCompiledFunction?
        var index = 2
        let items = try PlexampParser.program(source)
        for case .function(let f) in items where f.name != "item" { helpers.sources[f.name] = f }
        var carries: [(Int, PlexampValue)] = []
        for top in items {
            switch top {
            case .declaration(var d):
                // A carry never takes over a name the program already keeps (its state stays its own).
                d.variables = d.variables.filter { machine.globalSlots[$0.name].map { machine.globals[$0].qualifier == "carry" } ?? true }
                try compiler.declareGlobals(d)
                for v in d.variables { if let slot = machine.globalSlots[v.name] { carries.append((slot, machine.storage[slot])) } }
            case .function(let f) where f.name == "item":
                index = f.parameters.firstIndex { ["Particle", "Glyph", "WarpPoint", "Word"].contains($0.type) } ?? 2
                item = try compiler.compileFunction(f)
            case .function(let f):
                helpers.compiled[f.name] = try compiler.compileFunction(f)
            }
        }
        guard let item else { throw PlexampSyntaxError(message: "an item program has no item()", position: .init(line: 1, column: 1)) }
        self.item = item
        members = try Self.members(of: source)
        recordIndex = index
        self.carries = carries
    }

    /// The names the program reads after a `.`, from its tokens, so a comment or a space can't add or hide one.
    private static func members(of source: String) throws -> Set<String> {
        var lexer = PlexampLexer(source)
        let tokens = try lexer.tokens().map(\.0)
        var names: Set<String> = []
        for (i, token) in tokens.enumerated() where token == .symbol(".") && i + 1 < tokens.count {
            if case .identifier(let name) = tokens[i + 1] { names.insert(name) }
        }
        return names
    }

    /// What a glyph's or a word's `field` is where the program left it alone: `plain`, or 0 in one that sets it for others
    /// (measured in Plexamp 5.1.0-beta.6).
    func unset(_ field: String, _ plain: Double) -> Double { members.contains(field) ? 0 : plain }

    /// Starts a frame: every carry at its declared value.
    func begin(_ machine: PlexampMachine) {
        for c in carries { machine.storage[c.slot] = c.initial }
    }

    /// `item()` run once, its record starting as `record`, and the record it left.
    func item(_ i: Int, of count: Int, record: [String: PlexampValue] = [:], machine: PlexampMachine) -> [String: PlexampValue] {
        var args = [PlexampValue.int(i), .int(count)] + Array(repeating: PlexampValue.void, count: max(0, recordIndex - 1))
        args[recordIndex] = .record(record)
        let (_, frame) = item.callReturningFrame(machine, args)
        if case .record(let left) = frame.slots[recordIndex] { return left }
        return [:]
    }

    /// Runs the program for `count` items over a node of `size` points at `origin` in the skin, each
    /// item's own inputs set by `each` (a glyph's `c`, `w`), and returns the record each left.
    func records(count: Int, size: CGSize, origin: CGPoint, persist: Bool, machine: PlexampMachine,
                 each: (Int) -> Void = { _ in }) -> [[String: PlexampValue]] {
        begin(machine)
        machine.externals["n"] = .int(count)
        machine.externals["nw"] = .float(Double(size.width)); machine.externals["nh"] = .float(Double(size.height))
        machine.externals["nx"] = .float(Double(origin.x)); machine.externals["ny"] = .float(Double(origin.y))
        if persist, kept.count != count {
            kept = Array(repeating: carries.map(\.initial), count: count)
        }
        var out: [[String: PlexampValue]] = []
        out.reserveCapacity(count)
        for i in 0..<count {
            if persist { for (k, c) in carries.enumerated() { machine.storage[c.slot] = kept[i][k] } }
            machine.externals["i"] = .int(i)
            each(i)
            out.append(item(i, of: count, machine: machine))
            if persist { kept[i] = carries.map { machine.storage[$0.slot] } }
        }
        return out
    }

    /// The particles a `particles` node's program places.
    func run(count: Int, size: CGSize, origin: CGPoint, persist: Bool, machine: PlexampMachine) -> [PlexampParticle] {
        records(count: count, size: size, origin: origin, persist: persist, machine: machine).map { f in
            var p = PlexampParticle()
            p.x = f["x"]?.number ?? 0
            p.y = f["y"]?.number ?? 0
            p.x2 = f["x2"]?.number
            p.y2 = f["y2"]?.number
            p.size = f["size"]?.number ?? 2
            p.alpha = f["alpha"]?.number ?? 1
            p.color = f["color"].flatMap(PlexampNode.color)
            p.rotate = f["rotate"]?.number ?? 0
            return p
        }
    }
}

enum PlexampParticles {
    /// The node's particles drawn: `shape` circle, square, line, path (`d`, `viewBox`) or icon; each in
    /// its own colour or the node's `ink`. With a shader as their paint (`paint`) the shapes clip it. `apart`: `ctx`
    /// holds an opacity or a blend for them all, so those that overlap are gathered in a layer.
    static func draw(_ n: PlexampSceneNode, frame: CGRect, machine: PlexampMachine, ink: UInt32, paint: CGImage?,
                     apart: Bool = false, in ctx: CGContext) {
        let node = n.node
        guard let source = node.properties["particle"] as? String,
              let program = node.itemProgram(source, machine: machine) else { return }
        let count = min(2_000, max(0, PlexampValue.whole(countValue(node, machine: machine))))
        guard count > 0 else { return }
        let particles = program.run(count: count, size: frame.size, origin: frame.origin,
                                    persist: node.properties["persist"] as? Bool == true, machine: machine)
        let shape = (node.properties["shape"] as? String) ?? "circle"
        let unit = unitShape(shape, node: node, machine: machine)
        func at(_ x: Double, _ y: Double) -> CGPoint {
            CGPoint(x: frame.minX + CGFloat(x) * frame.width, y: frame.minY + CGFloat(y) * frame.height)
        }
        func outline(_ p: PlexampParticle) -> CGPath? {
            let size = CGFloat(max(p.size, 0))
            let c = at(p.x, p.y)
            if shape == "line" {
                let path = CGMutablePath()
                path.move(to: c)
                path.addLine(to: at(p.x2 ?? p.x, p.y2 ?? p.y))
                return path.copy(strokingWithWidth: max(size, 0.1), lineCap: .round, lineJoin: .round, miterLimit: 4)
            }
            var t = CGAffineTransform(translationX: c.x, y: c.y).rotated(by: CGFloat(p.rotate) * 2 * .pi).scaledBy(x: size, y: size)
            return unit.copy(using: &t)
        }
        if let paint {
            let clip = CGMutablePath()
            for p in particles where p.alpha > 0.002 { if let o = outline(p) { clip.addPath(o) } }
            guard !clip.isEmpty else { return }
            ctx.saveGState()
            ctx.addPath(clip)
            ctx.clip()
            ctx.draw(flipped: paint, in: frame)
            ctx.restoreGState()
            return
        }
        let shapes = particles.filter { $0.alpha > 0.002 }.compactMap { p in outline(p).map { (p, $0) } }
        guard apart else { fill(shapes, ink: ink, in: ctx); return }
        // A point round each, for the pixels its edges are smoothed over.
        for group in overlapping(shapes.map { $0.1.boundingBoxOfPath.insetBy(dx: -1, dy: -1) }) {
            let members = group.members.map { shapes[$0] }
            if members.count == 1 { fill(members, ink: ink, in: ctx); continue }
            ctx.beginTransparencyLayer(in: group.area, auxiliaryInfo: nil)
            fill(members, ink: ink, in: ctx)
            ctx.endTransparencyLayer()
        }
    }

    /// `areas` gathered into groups none of which overlaps another, each with its members in order.
    // ponytail: every area against every group; past 256 they are one group, a sweep along x if that shows in a profile.
    static func overlapping(_ areas: [CGRect]) -> [(area: CGRect, members: [Int])] {
        guard !areas.isEmpty else { return [] }
        guard areas.count <= 256 else { return [(areas.reduce(.null) { $0.union($1) }, Array(areas.indices))] }
        var groups: [(area: CGRect, members: [Int])] = []
        for (i, area) in areas.enumerated() {
            var grown = (area: area, members: [i])
            // Joined to one group, it may now reach another.
            while let k = groups.firstIndex(where: { $0.area.intersects(grown.area) }) {
                let met = groups.remove(at: k)
                grown = (grown.area.union(met.area), met.members + grown.members)
            }
            groups.append(grown)
        }
        return groups.map { ($0.area, $0.members.sorted()) }
    }

    /// Fills the shapes in order; particles of one colour fill as one path (alpha folded into the colour).
    private static func fill(_ shapes: [(PlexampParticle, CGPath)], ink: UInt32, in ctx: CGContext) {
        var runs: [(color: UInt32, path: CGMutablePath)] = []
        for (p, o) in shapes {
            let base = p.color ?? ink
            let a = UInt32((Double(base >> 24) * min(1, p.alpha)).rounded())
            let color = (base & 0x00FF_FFFF) | (a << 24)
            if let last = runs.last, last.color == color { last.path.addPath(o) } else {
                let path = CGMutablePath()
                path.addPath(o)
                runs.append((color, path))
            }
        }
        for run in runs {
            let v = PlexampColor.channels(run.color)
            ctx.addPath(run.path)
            ctx.setFillColor(CGColor(srgbRed: v.x, green: v.y, blue: v.z, alpha: v.w))
            ctx.fillPath()
        }
    }

    /// `count`: a number, an expression, or a bare name the program keeps.
    private static func countValue(_ node: PlexampNode, machine: PlexampMachine) -> Double {
        switch node.properties["count"] {
        case let n as NSNumber: return n.doubleValue
        case let s as String: return node.value("count", raw: s.hasPrefix("=") ? s : "=" + s, machine: machine)?.number ?? 0
        case nil: return 1
        default: return 0
        }
    }

    /// One particle's shape at size 1, centred on the origin.
    private static func unitShape(_ shape: String, node: PlexampNode, machine: PlexampMachine) -> CGPath {
        let unit = CGRect(x: -0.5, y: -0.5, width: 1, height: 1)
        switch shape {
        case "square":
            return CGPath(rect: unit, transform: nil)
        case "path", "icon":
            var raw: CGPath?
            var box = CGRect(x: 0, y: 0, width: 1, height: 1)
            if shape == "icon", let name = node.value("icon", machine: machine)?.text, let icon = PlexampIcons.shared.icon(name) {
                raw = icon.path
                box = icon.box
            } else if let d = node.value("d", machine: machine)?.text {
                raw = PlexampSVGPath.path(d)
                if let v = node.properties["viewBox"] as? [NSNumber], v.count >= 2 {
                    box = v.count == 4 ? CGRect(x: CGFloat(v[0].doubleValue), y: CGFloat(v[1].doubleValue),
                                                width: CGFloat(v[2].doubleValue), height: CGFloat(v[3].doubleValue))
                                       : CGRect(x: 0, y: 0, width: CGFloat(v[0].doubleValue), height: CGFloat(v[1].doubleValue))
                } else {
                    box = raw!.boundingBoxOfPath
                }
            }
            guard let raw, box.width > 0, box.height > 0 else { return CGPath(ellipseIn: unit, transform: nil) }
            // The shape fits a particle `size` across on its longer side, centred.
            let s = 1 / max(box.width, box.height)
            var t = CGAffineTransform(scaleX: s, y: s).translatedBy(x: -box.midX, y: -box.midY)
            return raw.copy(using: &t) ?? raw
        default:
            return CGPath(ellipseIn: unit, transform: nil)
        }
    }
}
