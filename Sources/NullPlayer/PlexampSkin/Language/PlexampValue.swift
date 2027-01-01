import Foundation
import simd

/// A value in the skin language. Nothing converts by itself (`language.md` § *Types*) except a
/// whole-number literal standing for a float, which `promoted` handles at each operator; a value is
/// coerced to its declared type when it is stored.
enum PlexampValue: Equatable {
    case bool(Bool)
    case int(Int)
    case float(Double)
    /// `float2`…`float4` (and `half…`): its components, and how many.
    case vector(SIMD4<Double>, Int)
    /// A packed colour, ARGB.
    case color(UInt32)
    case string(String)
    case array([Double])
    /// An engine record (`Particle`, `Glyph`, `WarpPoint`, `Tap`, a queue entry…), by field.
    case record([String: PlexampValue])
    /// A node, by its index in the laid-out tree; -1 for none.
    case node(Int)
    case void

    var number: Double {
        switch self {
        case .float(let v): return v
        case .int(let v): return Double(v)
        case .bool(let b): return b ? 1 : 0
        case .vector(let v, _): return v.x
        case .color(let c): return Double(c)
        case .node(let n): return Double(n)
        default: return 0
        }
    }

    /// A property's number: one written as words (Blades 360's `"metal": "1"`, Vice Neon's `"o2": "0.0"`) is the number, and
    /// other words are none.
    var numeral: Double? {
        switch self {
        case .void: return nil
        case .string(let s): return Double(s).flatMap { $0.isFinite ? $0 : nil }
        default: return number
        }
    }

    var truth: Bool {
        switch self {
        case .bool(let b): return b
        case .int(let v): return v != 0
        case .float(let v): return v != 0
        case .string(let s): return !s.isEmpty
        default: return false
        }
    }

    var text: String {
        switch self {
        case .string(let s): return s
        case .int(let v): return String(v)
        case .bool(let b): return b ? "1" : "0"
        case .float(let v): return PlexampValue.format(v)
        default: return ""
        }
    }

    /// A number among words: a whole number as it is, anything else to two places with its
    /// trailing zeros left off (skins.md § `text`).
    static func format(_ v: Double) -> String {
        if v.rounded() == v, abs(v) < 1e15 { return String(Int(v)) }
        var s = String(format: "%.2f", v)
        while s.hasSuffix("0") { s.removeLast() }
        if s.hasSuffix(".") { s.removeLast() }
        return s
    }

    /// The components, for a vector, a colour (0–1 channels, rgba) or a scalar spread over `n`.
    func components(_ n: Int) -> SIMD4<Double> {
        switch self {
        case .vector(let v, let count):
            return count == 1 ? SIMD4(repeating: v.x) : v
        case .color(let c):
            return PlexampColor.channels(c)
        default:
            return SIMD4(repeating: number)
        }
    }

    var width: Int {
        switch self {
        case .vector(_, let n): return n
        case .color: return 4
        default: return 1
        }
    }

    /// A skin's number as a whole one, its fraction dropped: any number is safe, one that isn't finite is 0 and
    /// one out of range is held to the whole numbers a `Double` keeps exactly, clear of `Int`'s own ends.
    static func whole(_ v: Double) -> Int { v.isFinite ? Int(v.clamped(-0x1p53, 0x1p53)) : 0 }

    /// The value as a whole number, for an index, a count or a bit operation (`whole`).
    var whole: Int { Self.whole(number) }

    /// A side of a picture in pixels, from a size a skin gave: never negative, and two of them multiply safely.
    static func pixels(_ v: Double) -> Int { v.isFinite ? Int(v.clamped(0, 1e9)) : 0 }

    /// Whether a picture this many pixels a side can be made: Metal stops the app past 16,384 a side, and 16 million in
    /// all is the most a skin's picture takes.
    static func picture(_ width: Int, _ height: Int) -> Bool {
        width > 0 && height > 0 && max(width, height) <= pictureSide && width * height <= pictureArea
    }
    static let pictureSide = 16_384, pictureArea = 16_000_000

    /// `scale`, or less, at which a `width` x `height` node (in points) makes a picture: one pixel a side and a thousandth of
    /// the area are spared for `offscreen`'s rounding up.
    static func fittingScale(_ scale: Double, width: Double, height: Double) -> Double {
        min(scale, Double(pictureSide - 1) / max(width, height), (Double(pictureArea) / (width * height)).squareRoot() * 0.999)
    }

    /// Division by zero is zero and NaN never sticks (language.md § *What a program can't do*).
    static func clean(_ v: Double) -> Double { v.isFinite ? v : 0 }
}

/// Packed ARGB colours and the conversions the language's colour functions need.
enum PlexampColor {
    static func channels(_ c: UInt32) -> SIMD4<Double> {
        SIMD4(Double((c >> 16) & 0xFF) / 255, Double((c >> 8) & 0xFF) / 255, Double(c & 0xFF) / 255, Double(c >> 24) / 255)
    }

    static func pack(_ v: SIMD4<Double>) -> UInt32 {
        func byte(_ x: Double) -> UInt32 { UInt32((PlexampValue.clean(x).clamped(0, 1) * 255).rounded()) }
        return byte(v.w) << 24 | byte(v.x) << 16 | byte(v.y) << 8 | byte(v.z)
    }

    static func hsv(_ h: Double, _ s: Double, _ v: Double) -> SIMD3<Double> {
        let hue = (h - floor(h)) * 6
        let sat = s.clamped(0, 1), val = v.clamped(0, 1)
        let c = val * sat
        let x = c * (1 - abs(hue.truncatingRemainder(dividingBy: 2) - 1))
        let m = val - c
        let rgb: SIMD3<Double>
        switch Int(hue) {
        case 0: rgb = SIMD3(c, x, 0)
        case 1: rgb = SIMD3(x, c, 0)
        case 2: rgb = SIMD3(0, c, x)
        case 3: rgb = SIMD3(0, x, c)
        case 4: rgb = SIMD3(x, 0, c)
        default: rgb = SIMD3(c, 0, x)
        }
        return rgb + m
    }

    /// Hue in turns, saturation and value, each 0–1.
    static func toHSV(_ c: SIMD4<Double>) -> SIMD3<Double> {
        let mx = max(c.x, c.y, c.z), mn = min(c.x, c.y, c.z)
        let d = mx - mn
        var h = 0.0
        if d > 0 {
            if mx == c.x { h = (c.y - c.z) / d } else if mx == c.y { h = 2 + (c.z - c.x) / d } else { h = 4 + (c.x - c.y) / d }
            h /= 6
            if h < 0 { h += 1 }
        }
        return SIMD3(h, mx > 0 ? d / mx : 0, mx)
    }

    static func linear(_ x: Double) -> Double { x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
    static func encoded(_ x: Double) -> Double { x <= 0.0031308 ? x * 12.92 : 1.055 * pow(max(x, 0), 1 / 2.4) - 0.055 }

    /// WCAG relative luminance.
    static func luminanceLinear(_ c: SIMD4<Double>) -> Double {
        0.2126 * linear(c.x) + 0.7152 * linear(c.y) + 0.0722 * linear(c.z)
    }

    static func toOklab(_ c: SIMD4<Double>) -> SIMD3<Double> {
        let r = linear(c.x), g = linear(c.y), b = linear(c.z)
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        return SIMD3(0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
                     1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
                     0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s)
    }

    static func fromOklab(_ lab: SIMD3<Double>, alpha: Double) -> SIMD4<Double> {
        let l = pow(lab.x + 0.3963377774 * lab.y + 0.2158037573 * lab.z, 3)
        let m = pow(lab.x - 0.1055613458 * lab.y - 0.0638541728 * lab.z, 3)
        let s = pow(lab.x - 0.0894841775 * lab.y - 1.2914855480 * lab.z, 3)
        let r = 4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s
        let g = -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s
        let b = -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s
        return SIMD4(encoded(r).clamped(0, 1), encoded(g).clamped(0, 1), encoded(b).clamped(0, 1), alpha)
    }

    static func mixOk(_ a: UInt32, _ b: UInt32, _ t: Double) -> UInt32 {
        let ca = channels(a), cb = channels(b)
        let lab = toOklab(ca) + (toOklab(cb) - toOklab(ca)) * t
        return pack(fromOklab(lab, alpha: ca.w + (cb.w - ca.w) * t))
    }
}

extension Double {
    func clamped(_ lo: Double, _ hi: Double) -> Double { Swift.min(Swift.max(self, lo), hi) }
}

extension PlexampValue {
    /// A two-point vector, as the drag and tap records give a point.
    static func point(_ x: CGFloat, _ y: CGFloat) -> PlexampValue { .vector(SIMD4(Double(x), Double(y), 0, 0), 2) }
}
