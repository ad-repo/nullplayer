import Foundation

/// The language's operators. Two ints stay an int (`/` towards zero, as SkSL's); anything with a
/// float is a float; a vector (or a colour, as its channels) goes component by component, a scalar
/// spread across it. Division by zero is zero and NaN never sticks.
enum PlexampOperators {
    static func negate(_ v: PlexampValue) -> PlexampValue {
        switch v {
        case .int(let i): return .int(0 &- i)
        case .vector(let x, let n): return .vector(-x, n)
        case .color: return .vector(-v.components(4), 4)
        default: return .float(-v.number)
        }
    }

    static func binary(_ op: String, _ a: PlexampValue, _ b: PlexampValue) -> PlexampValue {
        switch op {
        case "==": return .bool(equal(a, b))
        case "!=": return .bool(!equal(a, b))
        case "<": return .bool(a.number < b.number)
        case ">": return .bool(a.number > b.number)
        case "<=": return .bool(a.number <= b.number)
        case ">=": return .bool(a.number >= b.number)
        case "&&": return .bool(a.truth && b.truth)
        case "||": return .bool(a.truth || b.truth)
        case "&", "|", "^":
            if case .bool = a { return .bool(op == "&" ? a.truth && b.truth : op == "|" ? a.truth || b.truth : a.truth != b.truth) }
            let x = a.whole, y = b.whole
            return .int(op == "&" ? x & y : op == "|" ? x | y : x ^ y)
        case "<<": return .int(a.whole << max(0, min(62, b.whole)))
        case ">>": return .int(a.whole >> max(0, min(62, b.whole)))
        default: break
        }
        let n = max(a.width, b.width)
        if n > 1 {
            let x = a.components(n), y = b.components(n)
            var r = SIMD4<Double>.zero
            for k in 0..<n { r[k] = scalar(op, x[k], y[k]) }
            return .vector(r, n)
        }
        if case .int(let x) = a, case .int(let y) = b {
            switch op {
            case "+": return .int(x &+ y)
            case "-": return .int(x &- y)
            case "*": return .int(x &* y)
            case "/": return .int(y == 0 ? 0 : x.dividedReportingOverflow(by: y).partialValue)
            case "%": return .int(y == 0 ? 0 : x.remainderReportingOverflow(dividingBy: y).partialValue)
            default: return .int(0)
            }
        }
        return .float(scalar(op, a.number, b.number))
    }

    static func scalar(_ op: String, _ x: Double, _ y: Double) -> Double {
        let r: Double
        switch op {
        case "+": r = x + y
        case "-": r = x - y
        case "*": r = x * y
        case "/": r = y == 0 ? 0 : x / y
        case "%": r = y == 0 ? 0 : x.truncatingRemainder(dividingBy: y)
        default: r = 0
        }
        return PlexampValue.clean(r)
    }

    static func equal(_ a: PlexampValue, _ b: PlexampValue) -> Bool {
        switch (a, b) {
        case (.string(let x), .string(let y)): return x == y
        case (.color(let x), .color(let y)): return x == y
        case (.node(let x), .node(let y)): return x == y
        // A laid-out node is its record, and is itself by its name (`as`): one not laid out, or without a name, is none.
        case (.record(let x), .record(let y)):
            guard case .string(let name)? = x["as"], case .string(let other)? = y["as"] else { return false }
            return name == other
        case (.record, _), (_, .record): return false
        case (.vector, _), (_, .vector), (.color, _), (_, .color):
            let n = max(a.width, b.width)
            let x = a.components(n), y = b.components(n)
            return (0..<n).allSatisfy { x[$0] == y[$0] }
        default:
            return a.number == b.number
        }
    }
}
