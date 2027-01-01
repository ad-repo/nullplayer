import Foundation

/// SkSL's functions, the type constructors, member access and the engine's `skin.` library
/// (`language.md` § *The engine's functions*).
enum PlexampBuiltins {
    typealias Fn = ([PlexampValue]) -> PlexampValue

    // MARK: - Componentwise helpers

    private static func map1(_ a: PlexampValue, _ f: (Double) -> Double) -> PlexampValue {
        let n = a.width
        if n == 1 { return .float(PlexampValue.clean(f(a.number))) }
        let v = a.components(n)
        var r = SIMD4<Double>.zero
        for k in 0..<n { r[k] = PlexampValue.clean(f(v[k])) }
        return .vector(r, n)
    }

    private static func map2(_ a: PlexampValue, _ b: PlexampValue, _ f: (Double, Double) -> Double) -> PlexampValue {
        let n = max(a.width, b.width)
        if n == 1 { return .float(PlexampValue.clean(f(a.number, b.number))) }
        let x = a.components(n), y = b.components(n)
        var r = SIMD4<Double>.zero
        for k in 0..<n { r[k] = PlexampValue.clean(f(x[k], y[k])) }
        return .vector(r, n)
    }

    private static func map3(_ a: PlexampValue, _ b: PlexampValue, _ c: PlexampValue,
                             _ f: (Double, Double, Double) -> Double) -> PlexampValue {
        let n = max(a.width, b.width, c.width)
        if n == 1 { return .float(PlexampValue.clean(f(a.number, b.number, c.number))) }
        let x = a.components(n), y = b.components(n), z = c.components(n)
        var r = SIMD4<Double>.zero
        for k in 0..<n { r[k] = PlexampValue.clean(f(x[k], y[k], z[k])) }
        return .vector(r, n)
    }

    private static func arg(_ a: [PlexampValue], _ i: Int) -> PlexampValue { i < a.count ? a[i] : .float(0) }

    /// `min` and `max` keep an int an int; with more than two arguments they fold.
    private static func fold(_ a: [PlexampValue], _ pick: @escaping (Double, Double) -> Double) -> PlexampValue {
        guard var result = a.first else { return .float(0) }
        for v in a.dropFirst() {
            if case .int(let x) = result, case .int(let y) = v { result = .int(PlexampValue.whole(pick(Double(x), Double(y)))) } else { result = map2(result, v, pick) }
        }
        return result
    }

    private static func smoothstep(_ e0: Double, _ e1: Double, _ x: Double) -> Double {
        let t = e1 == e0 ? (x < e0 ? 0 : 1) : ((x - e0) / (e1 - e0)).clamped(0, 1)
        return t * t * (3 - 2 * t)
    }

    // MARK: - Functions

    static func function(_ name: String) -> Fn? { table[name] }

    private static let table: [String: Fn] = {
        var t: [String: Fn] = [:]
        let unary: [String: (Double) -> Double] = [
            "sin": sin, "cos": cos, "tan": tan, "asin": { asin($0.clamped(-1, 1)) }, "acos": { acos($0.clamped(-1, 1)) },
            "exp": exp, "exp2": exp2, "log": { $0 > 0 ? log($0) : 0 }, "log2": { $0 > 0 ? log2($0) : 0 },
            "sqrt": { $0 > 0 ? sqrt($0) : 0 }, "inversesqrt": { $0 > 0 ? 1 / sqrt($0) : 0 },
            "floor": floor, "ceil": ceil, "fract": { $0 - floor($0) }, "round": { $0.rounded() }, "trunc": trunc,
            "sign": { $0 > 0 ? 1 : $0 < 0 ? -1 : 0 }, "radians": { $0 * .pi / 180 }, "degrees": { $0 * 180 / .pi },
            "sinh": sinh, "cosh": cosh, "tanh": tanh,
        ]
        for (name, f) in unary { t[name] = { a in map1(arg(a, 0), f) } }
        t["abs"] = { a in
            if case .int(let i) = arg(a, 0) { return .int(Int(clamping: i.magnitude)) }
            return map1(arg(a, 0)) { abs($0) }
        }
        t["atan"] = { a in a.count > 1 ? map2(a[0], a[1]) { atan2($0, $1) } : map1(arg(a, 0)) { atan($0) } }
        t["pow"] = { a in map2(arg(a, 0), arg(a, 1)) { x, y in pow(x, y) } }
        t["mod"] = { a in map2(arg(a, 0), arg(a, 1)) { x, y in y == 0 ? 0 : x - y * floor(x / y) } }
        t["min"] = { a in fold(a) { Swift.min($0, $1) } }
        t["max"] = { a in fold(a) { Swift.max($0, $1) } }
        t["clamp"] = { a in
            if case .int(let x) = arg(a, 0), case .int(let lo) = arg(a, 1), case .int(let hi) = arg(a, 2) {
                return .int(Swift.min(Swift.max(x, lo), hi))
            }
            return map3(arg(a, 0), arg(a, 1), arg(a, 2)) { x, lo, hi in Swift.min(Swift.max(x, lo), hi) }
        }
        t["saturate"] = { a in map1(arg(a, 0)) { $0.clamped(0, 1) } }
        t["mix"] = { a in
            if a.count > 2, case .bool(let pickB) = a[2] { return pickB ? a[1] : a[0] }
            if case .color = arg(a, 0), case .color = arg(a, 1) {
                return .color(PlexampColor.pack(map3(a[0], a[1], arg(a, 2)) { x, y, s in x + (y - x) * s }.components(4)))
            }
            return map3(arg(a, 0), arg(a, 1), arg(a, 2)) { x, y, s in x + (y - x) * s }
        }
        t["step"] = { a in map2(arg(a, 0), arg(a, 1)) { e, x in x < e ? 0 : 1 } }
        t["smoothstep"] = { a in map3(arg(a, 0), arg(a, 1), arg(a, 2), smoothstep) }
        t["length"] = { a in
            let v = arg(a, 0)
            let c = v.components(v.width)
            return .float((0..<v.width).reduce(0) { $0 + c[$1] * c[$1] }.squareRoot())
        }
        t["distance"] = { a in t["length"]!([PlexampOperators.binary("-", arg(a, 0), arg(a, 1))]) }
        t["dot"] = { a in
            let n = max(arg(a, 0).width, arg(a, 1).width)
            let x = arg(a, 0).components(n), y = arg(a, 1).components(n)
            return .float((0..<n).reduce(0) { $0 + x[$1] * y[$1] })
        }
        t["normalize"] = { a in
            let v = arg(a, 0)
            let len = t["length"]!([v]).number
            return len == 0 ? v : PlexampOperators.binary("/", v, .float(len))
        }
        t["cross"] = { a in
            let x = arg(a, 0).components(3), y = arg(a, 1).components(3)
            return .vector(SIMD4(x.y * y.z - x.z * y.y, x.z * y.x - x.x * y.z, x.x * y.y - x.y * y.x, 0), 3)
        }
        // Constructors and conversions.
        t["float"] = { a in .float(arg(a, 0).number) }
        t["half"] = t["float"]
        t["int"] = { a in .int(Int(PlexampValue.clean(arg(a, 0).number).clamped(-2e9, 2e9))) }
        t["bool"] = { a in .bool(arg(a, 0).truth) }
        t["color"] = { a in
            if case .color = arg(a, 0) { return a[0] }
            let v = arg(a, 0)
            if v.width >= 3 { return .color(PlexampColor.pack(v.width == 4 ? v.components(4) : SIMD4(v.components(3).x, v.components(3).y, v.components(3).z, 1))) }
            return .color(UInt32(truncatingIfNeeded: v.whole))
        }
        for base in ["float", "half", "int", "bool"] {
            for n in 2...4 { t["\(base)\(n)"] = { a in construct(a, n) } }
        }
        return t
    }()

    /// `float3(v.xy, 1.0)`: the arguments' components laid end to end, or one scalar spread.
    static func construct(_ args: [PlexampValue], _ n: Int) -> PlexampValue {
        if args.count == 1, args[0].width == 1 { return .vector(SIMD4(repeating: args[0].number), n) }
        var r = SIMD4<Double>.zero
        var k = 0
        for a in args {
            let w = a.width, c = a.components(w)
            for j in 0..<w where k < n { r[k] = c[j]; k += 1 }
        }
        return .vector(r, n)
    }

    static func namedConstant(_ name: String) -> PlexampValue? {
        switch name {
        // `queueAt`'s words (skins.md § `below`), usable anywhere an expression reads them.
        case "below": return .int(0)
        case "right": return .int(1)
        case "left": return .int(2)
        case "none": return .int(-1)
        case "app": return .int(-2)
        default: return nil
        }
    }

    // MARK: - Members

    private static let swizzleIndex: [Character: Int] = ["x": 0, "y": 1, "z": 2, "w": 3, "r": 0, "g": 1, "b": 2, "a": 3,
                                                         "s": 0, "t": 1, "p": 2, "q": 3]

    static func member(_ base: PlexampValue, _ field: String) -> PlexampValue {
        switch base {
        case .record(let fields):
            return fields[field] ?? .float(0)
        case .string(let s) where field == "length":
            return .int(s.unicodeScalars.count)
        case .array(let a) where field == "length":
            return .int(a.count)
        case .vector, .color, .float, .int:
            let n = base.width, c = base.components(max(n, 1))
            let indices = field.compactMap { swizzleIndex[$0] }
            guard indices.count == field.count, (1...4).contains(indices.count) else { return .float(0) }
            if indices.count == 1 { return .float(c[min(indices[0], 3)]) }
            var r = SIMD4<Double>.zero
            for (k, i) in indices.enumerated() { r[k] = c[min(i, 3)] }
            return .vector(r, indices.count)
        default:
            return .float(0)
        }
    }

    static func setMember(_ base: PlexampValue, _ field: String, _ value: PlexampValue) -> PlexampValue {
        switch base {
        case .record(var fields):
            fields[field] = value
            return .record(fields)
        case .vector(var v, let n):
            let indices = field.compactMap { swizzleIndex[$0] }
            guard indices.count == field.count, indices.count <= 4 else { return base }
            let c = value.components(max(value.width, 1))
            for (k, i) in indices.enumerated() where i < n { v[i] = value.width == 1 ? value.number : c[k] }
            return .vector(v, n)
        case .void:
            return .record([field: value])
        default:
            return base
        }
    }

    /// An array's index is clamped to it.
    static func element(_ base: PlexampValue, _ index: Int) -> PlexampValue {
        switch base {
        case .array(let a):
            guard !a.isEmpty else { return .float(0) }
            return .float(a[min(max(index, 0), a.count - 1)])
        case .vector(let v, let n):
            return .float(v[min(max(index, 0), n - 1)])
        default:
            return .float(0)
        }
    }

    static func setElement(_ base: PlexampValue, _ index: Int, _ value: PlexampValue) -> PlexampValue {
        switch base {
        case .array(var a):
            guard !a.isEmpty else { return base }
            a[min(max(index, 0), a.count - 1)] = PlexampValue.clean(value.number)
            return .array(a)
        case .vector(var v, let n):
            v[min(max(index, 0), n - 1)] = value.number
            return .vector(v, n)
        default:
            return base
        }
    }

    /// A string's members (`language.md` § *Strings*).
    static func method(_ base: PlexampValue, _ name: String, _ args: [PlexampValue]) -> PlexampValue {
        guard case .string(let s) = base else { return .float(0) }
        let other = args.first?.text ?? ""
        switch name {
        case "lower": return .string(s.lowercased())
        case "upper": return .string(s.uppercased())
        case "contains": return .bool(other.isEmpty || s.contains(other))
        case "starts": return .bool(s.hasPrefix(other))
        case "ends": return .bool(s.hasSuffix(other))
        case "code":
            let scalars = Array(s.unicodeScalars), i = args.first?.whole ?? 0
            return .int(i >= 0 && i < scalars.count ? Int(scalars[i].value) : -1)
        case "hash":
            return .float(stableHash(s))
        default:
            return .float(0)
        }
    }

    /// A number 0–1 from the words, the same on every run (FNV-1a over UTF-8).
    static func stableHash(_ s: String) -> Double {
        var h: UInt32 = 2_166_136_261
        for byte in s.utf8 { h = (h ^ UInt32(byte)) &* 16_777_619 }
        return Double(h) / Double(UInt32.max)
    }

    // MARK: - skin.

    static func skinConstant(_ name: String) -> Double? {
        switch name {
        case "pi": return .pi
        case "tau": return 2 * .pi
        case "e": return M_E
        default: return nil
        }
    }

    static let statefulSkinFunctions: Set<String> = ["ease", "decay", "changed", "spring", "fling"]

    static func skinAction(_ name: String) -> (([PlexampValue]) -> PlexampAction?)? {
        switch name {
        case "play": return { _ in .play }
        case "pause": return { _ in .pause }
        case "toggle": return { _ in .toggle }
        case "next": return { _ in .next }
        case "previous": return { _ in .previous }
        case "nextAlbum": return { _ in .nextAlbum }
        case "shuffle": return { _ in .shuffle }
        case "repeat": return { _ in .repeatMode }
        case "seek": return { a in .seek(a.first?.number ?? 0) }
        case "setVolume": return { a in .setVolume((a.first?.number ?? 0).clamped(0, 1)) }
        case "show": return { a in a.first.map { .show($0.text) } }
        case "back": return { _ in .back }
        case "haptic": return { a in .haptic(a.first?.text ?? "tick") }
        default: return nil
        }
    }

    private static func color(_ v: PlexampValue) -> SIMD4<Double> { v.components(4) }

    static func skinFunction(_ name: String) -> Fn? {
        switch name {
        case "rgb": return { a in .color(PlexampColor.pack(SIMD4(arg(a, 0).number, arg(a, 1).number, arg(a, 2).number, 1))) }
        case "rgba": return { a in .color(PlexampColor.pack(SIMD4(arg(a, 0).number, arg(a, 1).number, arg(a, 2).number, arg(a, 3).number))) }
        case "hsv":
            return { a in
                let c = PlexampColor.hsv(arg(a, 0).number, arg(a, 1).number, arg(a, 2).number)
                return .color(PlexampColor.pack(SIMD4(c.x, c.y, c.z, 1)))
            }
        case "mixc":
            return { a in
                let x = color(arg(a, 0)), y = color(arg(a, 1)), t = arg(a, 2).number
                return .color(PlexampColor.pack(x + (y - x) * t))
            }
        case "mixOk":
            return { a in
                .color(PlexampColor.mixOk(PlexampColor.pack(color(arg(a, 0))), PlexampColor.pack(color(arg(a, 1))), arg(a, 2).number))
            }
        case "oklch":
            return { a in
                let l = arg(a, 0).number, c = arg(a, 1).number, h = arg(a, 2).number * 2 * .pi
                return .color(PlexampColor.pack(PlexampColor.fromOklab(SIMD3(l, c * cos(h), c * sin(h)), alpha: 1)))
            }
        case "alpha":
            return { a in
                var c = color(arg(a, 0))
                c.w = arg(a, 1).number.clamped(0, 1)
                return .color(PlexampColor.pack(c))
            }
        case "red": return { a in .float(color(arg(a, 0)).x) }
        case "green": return { a in .float(color(arg(a, 0)).y) }
        case "blue": return { a in .float(color(arg(a, 0)).z) }
        case "hue": return { a in .float(PlexampColor.toHSV(color(arg(a, 0))).x) }
        case "sat": return { a in .float(PlexampColor.toHSV(color(arg(a, 0))).y) }
        case "val": return { a in .float(PlexampColor.toHSV(color(arg(a, 0))).z) }
        case "lum":
            return { a in
                let c = color(arg(a, 0))
                return .float(0.2126 * c.x + 0.7152 * c.y + 0.0722 * c.z)
            }
        case "lumLin": return { a in .float(PlexampColor.luminanceLinear(color(arg(a, 0)))) }
        case "contrast":
            return { a in
                let x = PlexampColor.luminanceLinear(color(arg(a, 0))), y = PlexampColor.luminanceLinear(color(arg(a, 1)))
                return .float((max(x, y) + 0.05) / (min(x, y) + 0.05))
            }
        case "hash":
            return { a in
                let x = arg(a, 0).number
                let s = sin(x * 12.9898 + 78.233) * 43758.5453
                return .float(s - floor(s))
            }
        case "noise":
            return { a in
                let x = arg(a, 0).number
                let i = floor(x), f = x - i
                func h(_ n: Double) -> Double { let s = sin(n * 12.9898 + 78.233) * 43758.5453; return s - floor(s) }
                let u = f * f * (3 - 2 * f)
                return .float(h(i) + (h(i + 1) - h(i)) * u)
            }
        case "snap":
            return { a in
                let steps = max(arg(a, 1).number, 2)
                return .float((arg(a, 0).number.clamped(0, 1) * (steps - 1)).rounded() / (steps - 1))
            }
        case "rubber":
            return { a in
                let x = arg(a, 0).number, lo = arg(a, 1).number, hi = arg(a, 2).number
                let span = max(hi - lo, 1)
                func band(_ d: Double) -> Double { (1 - 1 / (d * 0.55 / span + 1)) * span }
                if x < lo { return .float(lo - band(lo - x)) }
                if x > hi { return .float(hi + band(x - hi)) }
                return .float(x)
            }
        default:
            return nil
        }
    }

    /// The functions that keep their own state; each comes to rest exactly, so a skin can stop drawing.
    static func stateful(_ name: String, site: PlexampMachine.Site, _ a: [PlexampValue], machine: PlexampMachine) -> PlexampValue {
        let dt = machine.inputs["realDt"].number
        let index = site.used
        site.used += 1
        let fresh = index >= site.cells.count
        if fresh { site.cells.append(.zero) }
        var cell = site.cells[index]
        defer { site.cells[index] = cell }
        switch name {
        case "ease":
            let target = arg(a, 0), rate = arg(a, 1).number
            if fresh { cell = target.components(4); cell.w = Double(target.width) }
            let n = target.width, t = target.components(n)
            let k = min(1, max(0, dt * rate))
            var out = SIMD4<Double>.zero
            for j in 0..<n {
                var v = cell[j] + (t[j] - cell[j]) * k
                if abs(t[j] - v) < 1e-4 { v = t[j] }
                out[j] = v
                cell[j] = v
            }
            if case .color = target { return .color(PlexampColor.pack(out)) }
            return n == 1 ? .float(out.x) : .vector(out, n)
        case "decay":
            let x = arg(a, 0).number, factor = arg(a, 1).number.clamped(0, 1)
            var v = max(x, cell.x * pow(factor, dt * 60))
            if v < 1e-4 { v = 0 }
            cell.x = v
            return .float(v)
        case "changed":
            let value = arg(a, 0)
            let key: Double
            if case .string(let s) = value { key = stableHash(s) } else { key = value.number }
            defer { cell.x = key; cell.y = 1 }
            return .bool(!fresh && cell.y == 1 && cell.x != key)
        case "spring":
            let target = arg(a, 0).number, stiffness = arg(a, 1).number, damping = arg(a, 2).number
            if fresh { cell.x = target }
            cell.y += (stiffness * (target - cell.x) - damping * cell.y) * dt
            cell.x += cell.y * dt
            if abs(cell.x - target) < 1e-4, abs(cell.y) < 1e-3 { cell.x = target; cell.y = 0 }
            return .float(cell.x)
        case "fling":
            let velocity = arg(a, 0).number, friction = arg(a, 1).number
            if fresh || velocity != cell.y { cell.y = velocity; cell.x = velocity }
            cell.x *= exp(-max(friction, 0) * dt)
            if abs(cell.x) < 1e-3 { cell.x = 0 }
            return .float(cell.x)
        default:
            return .float(0)
        }
    }
}
