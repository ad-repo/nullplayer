import Foundation

/// A text node's template (`skins.md` § `text`): `{title}` fields, `{=expression|format}` values,
/// `{@key}` words, and `[optional segments]` dropped whole when a field in them is empty.
struct PlexampTemplate {
    indirect enum Segment: Equatable {
        case literal(String)
        case field(String)
        case value(String, format: String?)
        /// `{@key}`; the key may itself hold values (`{@fmt.{=seekStyle}}`), and `#count` picks a plural.
        case word([Segment], count: String?)
        case optional([Segment])
    }

    let segments: [Segment]

    init(_ text: String) {
        var scanner = Scanner(Array(text))
        segments = scanner.segments(until: nil)
    }

    /// Every expression a template works out, for the compile gate.
    static func expressions(in text: String) -> [String] {
        var out: [String] = []
        func walk(_ s: [Segment]) {
            for seg in s {
                switch seg {
                case .value(let e, _): out.append(e)
                case .word(let key, let count): walk(key); if let c = count { out.append(c) }
                case .optional(let inner): walk(inner)
                default: break
                }
            }
        }
        walk(PlexampTemplate(text).segments)
        return out
    }

    /// A `when` as an expression: `"=…"` as written, a word (`mesh`, `!love`) as the input it names.
    static func whenExpression(_ when: String) -> String {
        when.hasPrefix("=") ? String(when.dropFirst()) : when
    }

    var isConstant: Bool { segments.allSatisfy { if case .literal = $0 { return true } else { return false } } }

    /// Fills the template. `field` answers a field's words (nil for one it doesn't know, which reads as
    /// empty); `value` works an expression out; `word` looks a word up by key.
    func render(field: (String) -> String?, value: (String) -> PlexampValue, word: (String, Double?) -> String) -> String {
        render(segments, field: field, value: value, word: word).text
    }

    private func render(_ list: [Segment], field: (String) -> String?, value: (String) -> PlexampValue,
                        word: (String, Double?) -> String) -> (text: String, missing: Bool) {
        var out = ""
        var missing = false
        for seg in list {
            switch seg {
            case .literal(let s):
                out += s
            case .field(let name):
                let v = field(name) ?? ""
                if v.isEmpty { missing = true }
                out += v
            case .value(let e, let format):
                let v = value(e)
                let s = Self.format(v, format)
                if s.isEmpty { missing = true }
                out += s
            case .word(let key, let count):
                let k = render(key, field: field, value: value, word: word).text
                let s = word(k, count.map { value($0).number })
                if s.isEmpty { missing = true }
                out += s
            case .optional(let inner):
                let r = render(inner, field: field, value: value, word: word)
                if !r.missing { out += r.text }
            }
        }
        return (out, missing)
    }

    /// A value among the words: `time` (3:07), `percent` (72%), `0.0` (fixed places).
    static func format(_ v: PlexampValue, _ format: String?) -> String {
        guard let format else { return v.text }
        let n = v.number
        switch format {
        case "time":
            let total = max(0, PlexampValue.whole(n.rounded(.down)))
            let h = total / 3600, m = (total % 3600) / 60, s = total % 60
            return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
        case "percent":
            return "\(PlexampValue.whole((n * 100).rounded()))%"
        default:
            if let dot = format.firstIndex(of: ".") {
                let places = format.distance(from: dot, to: format.endIndex) - 1
                return String(format: "%.\(places)f", n)
            }
            return String(PlexampValue.whole(n.rounded()))
        }
    }

    private struct Scanner {
        let chars: [Character]
        var at = 0
        init(_ chars: [Character]) { self.chars = chars }

        mutating func segments(until close: Character?) -> [Segment] {
            var out: [Segment] = []
            var literal = ""
            func flush() { if !literal.isEmpty { out.append(.literal(literal)); literal = "" } }
            while at < chars.count {
                let c = chars[at]
                if let close, c == close { at += 1; flush(); return out }
                if c == "[" || c == "]", at + 1 < chars.count, chars[at + 1] == c {
                    literal.append(c); at += 2; continue
                }
                if c == "{" {
                    flush()
                    at += 1
                    out.append(brace())
                    continue
                }
                if c == "[" {
                    flush()
                    let start = at
                    at += 1
                    let inner = segments(until: "]")
                    let holdsField = inner.contains { if case .literal = $0 { return false } else { return true } }
                    if holdsField {
                        out.append(.optional(inner))
                    } else {
                        literal = String(chars[start..<at])
                    }
                    continue
                }
                literal.append(c)
                at += 1
            }
            flush()
            return out
        }

        /// After `{`: a field, a value or a word, up to its matching `}`.
        mutating func brace() -> Segment {
            if at < chars.count, chars[at] == "@" {
                at += 1
                var key: [Segment] = []
                var text = ""
                var count: String?
                while at < chars.count, chars[at] != "}" {
                    if chars[at] == "{" {
                        if !text.isEmpty { key.append(.literal(text)); text = "" }
                        at += 1
                        key.append(brace())
                    } else if chars[at] == "#" {
                        at += 1
                        var c = ""
                        while at < chars.count, chars[at] != "}" { c.append(chars[at]); at += 1 }
                        count = c
                    } else {
                        text.append(chars[at]); at += 1
                    }
                }
                at += 1
                if !text.isEmpty { key.append(.literal(text)) }
                return .word(key, count: count)
            }
            var body = ""
            var depth = 0
            while at < chars.count {
                let c = chars[at]
                if c == "{" { depth += 1 }
                if c == "}" { if depth == 0 { break }; depth -= 1 }
                body.append(c)
                at += 1
            }
            at += 1
            guard body.hasPrefix("=") else { return .field(body.trimmingCharacters(in: .whitespaces)) }
            let expression = String(body.dropFirst())
            if let bar = Self.formatBar(expression) {
                return .value(String(expression[..<bar]), format: String(expression[expression.index(after: bar)...]))
            }
            return .value(expression, format: nil)
        }

        /// The `|` before a format: the last one that isn't half of `||`.
        static func formatBar(_ s: String) -> String.Index? {
            var found: String.Index?
            var i = s.startIndex
            while i < s.endIndex {
                if s[i] == "|" {
                    let next = s.index(after: i)
                    if next < s.endIndex, s[next] == "|" { i = s.index(after: next); continue }
                    found = i
                }
                i = s.index(after: i)
            }
            return found
        }
    }
}
