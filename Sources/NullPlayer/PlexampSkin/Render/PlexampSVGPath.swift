import CoreGraphics
import Foundation

/// SVG path data (`d`) as a `CGPath`: every command, absolute and relative, arcs included.
enum PlexampSVGPath {
    private static let cacheLock = NSLock()
    private static var cache: [String: CGPath] = [:]

    static func path(_ d: String) -> CGPath {
        cacheLock.lock()
        if let hit = cache[d] { cacheLock.unlock(); return hit }
        cacheLock.unlock()
        let p = parse(d)
        cacheLock.lock()
        if cache.count > 2_000 { cache.removeAll() }
        cache[d] = p
        cacheLock.unlock()
        return p
    }

    private static func parse(_ d: String) -> CGPath {
        let path = CGMutablePath()
        let chars = Array(d.utf8)
        var i = 0
        var command: UInt8 = 0
        var current = CGPoint.zero, start = CGPoint.zero
        var lastControl: CGPoint?
        var lastCommand: UInt8 = 0

        func skip() { while i < chars.count, chars[i] == 32 || chars[i] == 44 || chars[i] == 10 || chars[i] == 9 || chars[i] == 13 { i += 1 } }
        func number() -> CGFloat? {
            skip()
            let s = i
            if i < chars.count, chars[i] == 45 || chars[i] == 43 { i += 1 }
            var dot = false, digits = false
            while i < chars.count {
                let c = chars[i]
                if c >= 48 && c <= 57 { digits = true; i += 1 } else if c == 46 && !dot { dot = true; i += 1 } else { break }
            }
            if digits, i < chars.count, chars[i] == 101 || chars[i] == 69 {
                i += 1
                if i < chars.count, chars[i] == 45 || chars[i] == 43 { i += 1 }
                while i < chars.count, chars[i] >= 48 && chars[i] <= 57 { i += 1 }
            }
            guard digits, let v = Double(String(decoding: chars[s..<i], as: UTF8.self)) else { i = s; return nil }
            return CGFloat(v)
        }
        func flag() -> Bool? {
            skip()
            guard i < chars.count, chars[i] == 48 || chars[i] == 49 else { return nil }
            defer { i += 1 }
            return chars[i] == 49
        }

        while i < chars.count {
            skip()
            guard i < chars.count else { break }
            let c = chars[i]
            if (c >= 65 && c <= 90) || (c >= 97 && c <= 122) {
                command = c
                i += 1
                if c == 90 || c == 122 {
                    path.closeSubpath()
                    current = start
                    lastControl = nil
                    lastCommand = c
                    continue
                }
            } else if command == 0 {
                break
            }
            let relative = command >= 97
            let base = relative ? current : .zero
            func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: base.x + x, y: base.y + y) }
            switch command | 0x20 {
            case 109: // m
                guard let x = number(), let y = number() else { i = chars.count; break }
                current = pt(x, y); start = current
                path.move(to: current)
                command = relative ? 108 : 76 // further pairs are line-tos
                lastControl = nil
            case 108: // l
                guard let x = number(), let y = number() else { i = chars.count; break }
                current = pt(x, y)
                if path.isEmpty { path.move(to: current) } else { path.addLine(to: current) }
                lastControl = nil
            case 104: // h
                guard let x = number() else { i = chars.count; break }
                current = CGPoint(x: (relative ? current.x : 0) + x, y: current.y)
                path.addLine(to: current)
                lastControl = nil
            case 118: // v
                guard let y = number() else { i = chars.count; break }
                current = CGPoint(x: current.x, y: (relative ? current.y : 0) + y)
                path.addLine(to: current)
                lastControl = nil
            case 99: // c
                guard let x1 = number(), let y1 = number(), let x2 = number(), let y2 = number(), let x = number(), let y = number() else { i = chars.count; break }
                let c2 = pt(x2, y2)
                path.addCurve(to: pt(x, y), control1: pt(x1, y1), control2: c2)
                current = pt(x, y)
                lastControl = c2
            case 115: // s
                guard let x2 = number(), let y2 = number(), let x = number(), let y = number() else { i = chars.count; break }
                let reflect = [99, 115].contains(lastCommand | 0x20) ? lastControl : nil
                let c1 = reflect.map { CGPoint(x: 2 * current.x - $0.x, y: 2 * current.y - $0.y) } ?? current
                let c2 = pt(x2, y2), end = pt(x, y)
                path.addCurve(to: end, control1: c1, control2: c2)
                current = end
                lastControl = c2
            case 113: // q
                guard let x1 = number(), let y1 = number(), let x = number(), let y = number() else { i = chars.count; break }
                let c1 = pt(x1, y1), end = pt(x, y)
                path.addQuadCurve(to: end, control: c1)
                current = end
                lastControl = c1
            case 116: // t
                guard let x = number(), let y = number() else { i = chars.count; break }
                let reflect = [113, 116].contains(lastCommand | 0x20) ? lastControl : nil
                let c1 = reflect.map { CGPoint(x: 2 * current.x - $0.x, y: 2 * current.y - $0.y) } ?? current
                let end = pt(x, y)
                path.addQuadCurve(to: end, control: c1)
                current = end
                lastControl = c1
            case 97: // a
                guard let rx = number(), let ry = number(), let rotation = number(), let large = flag(), let sweep = flag(),
                      let x = number(), let y = number() else { i = chars.count; break }
                let end = pt(x, y)
                arc(path, from: current, to: end, rx: abs(rx), ry: abs(ry), rotation: rotation, large: large, sweep: sweep)
                current = end
                lastControl = nil
            default:
                i = chars.count
            }
            lastCommand = command
        }
        return path
    }

    /// An SVG elliptical arc as Bézier curves (SVG 1.1 appendix F.6).
    private static func arc(_ path: CGMutablePath, from p0: CGPoint, to p1: CGPoint, rx: CGFloat, ry: CGFloat,
                            rotation: CGFloat, large: Bool, sweep: Bool) {
        guard rx > 0, ry > 0, p0 != p1 else { path.addLine(to: p1); return }
        let phi = rotation * .pi / 180, cosP = cos(phi), sinP = sin(phi)
        let dx = (p0.x - p1.x) / 2, dy = (p0.y - p1.y) / 2
        let x1 = cosP * dx + sinP * dy, y1 = -sinP * dx + cosP * dy
        var rx = rx, ry = ry
        let lambda = (x1 * x1) / (rx * rx) + (y1 * y1) / (ry * ry)
        if lambda > 1 { rx *= sqrt(lambda); ry *= sqrt(lambda) }
        let num = rx * rx * ry * ry - rx * rx * y1 * y1 - ry * ry * x1 * x1
        let den = rx * rx * y1 * y1 + ry * ry * x1 * x1
        var coef = sqrt(max(0, num / den))
        if large == sweep { coef = -coef }
        let cx1 = coef * rx * y1 / ry, cy1 = -coef * ry * x1 / rx
        let cx = cosP * cx1 - sinP * cy1 + (p0.x + p1.x) / 2
        let cy = sinP * cx1 + cosP * cy1 + (p0.y + p1.y) / 2
        func angle(_ ux: CGFloat, _ uy: CGFloat, _ vx: CGFloat, _ vy: CGFloat) -> CGFloat {
            let a = atan2(ux * vy - uy * vx, ux * vx + uy * vy)
            return a
        }
        let theta1 = angle(1, 0, (x1 - cx1) / rx, (y1 - cy1) / ry)
        var delta = angle((x1 - cx1) / rx, (y1 - cy1) / ry, (-x1 - cx1) / rx, (-y1 - cy1) / ry)
        if !sweep, delta > 0 { delta -= 2 * .pi } else if sweep, delta < 0 { delta += 2 * .pi }
        let segments = max(1, PlexampValue.pixels(ceil(abs(delta) / (.pi / 2))))
        let step = delta / CGFloat(segments)
        let t = 4.0 / 3.0 * tan(step / 4)
        var theta = theta1
        for _ in 0..<segments {
            let c1 = cos(theta), s1 = sin(theta), c2 = cos(theta + step), s2 = sin(theta + step)
            func map(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: cx + rx * x * cosP - ry * y * sinP, y: cy + rx * x * sinP + ry * y * cosP)
            }
            path.addCurve(to: map(c2, s2), control1: map(c1 - t * s1, s1 + t * c1), control2: map(c2 + t * s2, s2 - t * c2))
            theta += step
        }
    }
}
