import Foundation

/// The skin language's syntax: SkSL's, which a skin's program, its node expressions, its item
/// programs and its shaders all share (`plexamp-skin-guide/reference/format.md`). One tree serves the
/// interpreter and the Metal translator.

struct PlexampSourcePosition: Equatable, CustomStringConvertible {
    var line: Int
    var column: Int
    var description: String { "\(line):\(column)" }
}

struct PlexampSyntaxError: Error, CustomStringConvertible {
    var message: String
    var position: PlexampSourcePosition
    var description: String { "\(position): \(message)" }
}

indirect enum PlexampExpr {
    /// A number as written, kept for the translator so a shader's constants survive unchanged.
    case number(Double, isInt: Bool, text: String)
    case bool(Bool)
    /// `#rgb`, `#rrggbb` or `#aarrggbb`, packed as ARGB.
    case color(UInt32)
    case string(String)
    case name(String, PlexampSourcePosition)
    case member(PlexampExpr, String, PlexampSourcePosition)
    case index(PlexampExpr, PlexampExpr, PlexampSourcePosition)
    case call(PlexampExpr, [PlexampExpr], PlexampSourcePosition)
    case unary(String, PlexampExpr, PlexampSourcePosition)
    case binary(String, PlexampExpr, PlexampExpr, PlexampSourcePosition)
    case ternary(PlexampExpr, PlexampExpr, PlexampExpr)
    case assign(String, PlexampExpr, PlexampExpr, PlexampSourcePosition)
    case step(String, PlexampExpr, prefix: Bool, PlexampSourcePosition)

    var position: PlexampSourcePosition {
        switch self {
        case .name(_, let p), .member(_, _, let p), .index(_, _, let p), .call(_, _, let p),
             .unary(_, _, let p), .binary(_, _, _, let p), .assign(_, _, _, let p), .step(_, _, _, let p):
            return p
        case .ternary(let c, _, _):
            return c.position
        case .number, .bool, .color, .string:
            return PlexampSourcePosition(line: 0, column: 0)
        }
    }
}

struct PlexampVariable {
    var name: String
    var arraySize: PlexampExpr?
    var initial: PlexampExpr?
}

struct PlexampDeclaration {
    /// `state`, `out`, `const`, `carry`, `uniform`, `in`, `inout`.
    var qualifiers: [String]
    var type: String
    var variables: [PlexampVariable]
    var position: PlexampSourcePosition
}

indirect enum PlexampStatement {
    case block([PlexampStatement])
    case declaration(PlexampDeclaration)
    case expression(PlexampExpr)
    case branch(PlexampExpr, PlexampStatement, PlexampStatement?)
    case loop(initial: PlexampStatement?, condition: PlexampExpr?, step: PlexampExpr?, body: PlexampStatement, PlexampSourcePosition)
    case breakLoop
    case continueLoop
    case result(PlexampExpr?)
}

struct PlexampParameter {
    var qualifier: String?
    var type: String
    var name: String
    var arraySize: PlexampExpr?
}

struct PlexampFunction {
    var returnType: String
    var name: String
    var parameters: [PlexampParameter]
    var body: [PlexampStatement]
    var position: PlexampSourcePosition
}

enum PlexampTopLevel {
    case declaration(PlexampDeclaration)
    case function(PlexampFunction)
}

/// The type names the language knows: SkSL's, the engine's records, `color` and `string`.
enum PlexampTypeNames {
    static let all: Set<String> = {
        var names: Set<String> = ["void", "bool", "int", "float", "half", "color", "string", "shader",
                                  "Node", "Tap", "Drag", "Pinch", "Particle", "Glyph", "WarpPoint"]
        for base in ["float", "half", "int", "bool"] {
            for n in 2...4 { names.insert("\(base)\(n)") }
        }
        for base in ["float", "half"] {
            for n in 2...4 { names.insert("\(base)\(n)x\(n)") }
        }
        return names
    }()
    static let qualifiers: Set<String> = ["state", "out", "const", "carry", "uniform", "in", "inout",
                                          "highp", "mediump", "lowp"]
}

enum PlexampToken: Equatable {
    case identifier(String)
    case number(Double, isInt: Bool, text: String)
    case color(UInt32)
    case string(String)
    case symbol(String)
    case end
}

struct PlexampLexer {
    private let scalars: [Unicode.Scalar]
    private var index = 0
    private var line = 1
    private var column = 1

    init(_ source: String) {
        scalars = Array(source.unicodeScalars)
    }

    private static let symbols: [String] = [
        "<<=", ">>=", "&&", "||", "==", "!=", "<=", ">=", "+=", "-=", "*=", "/=", "%=", "++", "--", "<<", ">>",
        "&=", "|=", "^=",
        "+", "-", "*", "/", "%", "<", ">", "=", "!", "?", ":", ";", ",", ".", "(", ")", "[", "]", "{", "}", "&", "|", "^", "~",
    ]

    mutating func tokens() throws -> [(PlexampToken, PlexampSourcePosition)] {
        var out: [(PlexampToken, PlexampSourcePosition)] = []
        while true {
            skipSpaceAndComments()
            let position = PlexampSourcePosition(line: line, column: column)
            guard index < scalars.count else {
                out.append((.end, position))
                return out
            }
            out.append((try next(position, after: out.last?.0), position))
        }
    }

    private func peek(_ offset: Int = 0) -> Unicode.Scalar? {
        index + offset < scalars.count ? scalars[index + offset] : nil
    }

    private mutating func advance() {
        if scalars[index] == "\n" { line += 1; column = 1 } else { column += 1 }
        index += 1
    }

    private mutating func skipSpaceAndComments() {
        while let c = peek() {
            if c.properties.isWhitespace {
                advance()
            } else if c == "/", peek(1) == "/" {
                while let d = peek(), d != "\n" { _ = d; advance() }
            } else if c == "/", peek(1) == "*" {
                advance(); advance()
                while index < scalars.count, !(peek() == "*" && peek(1) == "/") { advance() }
                if index < scalars.count { advance(); advance() }
            } else {
                return
            }
        }
    }

    private static func isIdentifierStart(_ c: Unicode.Scalar) -> Bool {
        c == "_" || c == "$" || (c.isASCII && c.properties.isAlphabetic)
    }

    private static func isDigit(_ c: Unicode.Scalar?) -> Bool {
        guard let c else { return false }
        return c >= "0" && c <= "9"
    }

    /// Whether a token ends a value, so a dot after it is member access (`relatedTracks.1`), not the start of a fraction. A `)`
    /// may end an `if` or `for` condition, so a dot after it starts a statement (`if (true) .5, x = 1.0;`).
    private static func endsValue(_ token: PlexampToken?) -> Bool {
        switch token {
        case .identifier(let name)?: return name != "return" && name != "else"
        case .symbol(let symbol)?: return symbol == "]"
        default: return false
        }
    }

    private mutating func next(_ position: PlexampSourcePosition, after previous: PlexampToken?) throws -> PlexampToken {
        let c = scalars[index]
        if Self.isIdentifierStart(c) {
            var text = ""
            while let d = peek(), Self.isIdentifierStart(d) || Self.isDigit(d) {
                text.unicodeScalars.append(d); advance()
            }
            return .identifier(text)
        }
        // A member named by its digits (`relatedTracks.1`): after a dot, digits are a name.
        if Self.isDigit(c), previous == .symbol(".") {
            var text = ""
            while let d = peek(), Self.isDigit(d) { text.unicodeScalars.append(d); advance() }
            return .identifier(text)
        }
        if Self.isDigit(c) || (c == "." && Self.isDigit(peek(1)) && !Self.endsValue(previous)) {
            return try number(position)
        }
        if c == "#" {
            return try colorLiteral(position)
        }
        if c == "\"" {
            advance()
            var text = ""
            while let d = peek(), d != "\"" {
                if d == "\\", let e = peek(1) {
                    advance()
                    text.unicodeScalars.append(e == "n" ? "\n" : e)
                } else {
                    text.unicodeScalars.append(d)
                }
                advance()
            }
            guard peek() == "\"" else { throw PlexampSyntaxError(message: "a string isn't closed", position: position) }
            advance()
            return .string(text)
        }
        if c == "'", let d = peek(1), peek(2) == "'" {
            advance(); advance(); advance()
            return .number(Double(d.value), isInt: true, text: String(d.value))
        }
        for symbol in Self.symbols {
            let u = Array(symbol.unicodeScalars)
            if index + u.count <= scalars.count, Array(scalars[index..<index + u.count]) == u {
                for _ in u { advance() }
                return .symbol(symbol)
            }
        }
        throw PlexampSyntaxError(message: "unexpected '\(Character(c))'", position: position)
    }

    private mutating func number(_ position: PlexampSourcePosition) throws -> PlexampToken {
        var text = ""
        var isInt = true
        if peek() == "0", let x = peek(1), x == "x" || x == "X" {
            advance(); advance()
            var hex = ""
            while let d = peek(), d.properties.isASCIIHexDigit { hex.unicodeScalars.append(d); advance() }
            guard let value = UInt64(hex, radix: 16) else { throw PlexampSyntaxError(message: "a bad number", position: position) }
            return .number(Double(value), isInt: true, text: "0x" + hex)
        }
        while Self.isDigit(peek()) { text.unicodeScalars.append(peek()!); advance() }
        if peek() == "." {
            isInt = false
            text += "."; advance()
            while Self.isDigit(peek()) { text.unicodeScalars.append(peek()!); advance() }
        }
        if let e = peek(), e == "e" || e == "E",
           Self.isDigit(peek(1)) || ((peek(1) == "-" || peek(1) == "+") && Self.isDigit(peek(2))) {
            isInt = false
            text.unicodeScalars.append(e); advance()
            if let sign = peek(), sign == "-" || sign == "+" { text.unicodeScalars.append(sign); advance() }
            while Self.isDigit(peek()) { text.unicodeScalars.append(peek()!); advance() }
        }
        if let suffix = peek(), suffix == "f" || suffix == "F" || suffix == "u" || suffix == "U" { advance() }
        guard let value = Double(text.hasPrefix(".") ? "0" + text : text) else {
            throw PlexampSyntaxError(message: "a bad number", position: position)
        }
        return .number(value, isInt: isInt, text: text)
    }

    private mutating func colorLiteral(_ position: PlexampSourcePosition) throws -> PlexampToken {
        advance()
        var hex = ""
        while let d = peek(), d.properties.isASCIIHexDigit { hex.unicodeScalars.append(d); advance() }
        guard let color = PlexampColorLiteral.parse(hex) else {
            throw PlexampSyntaxError(message: "a colour is #rgb, #rrggbb or #aarrggbb", position: position)
        }
        return .color(color)
    }
}

enum PlexampColorLiteral {
    /// The hex digits after `#`, as ARGB.
    static func parse(_ hex: String) -> UInt32? {
        guard let value = UInt32(hex, radix: 16) else { return nil }
        switch hex.count {
        case 3:
            let r = (value >> 8) & 0xF, g = (value >> 4) & 0xF, b = value & 0xF
            return 0xFF00_0000 | (r * 17) << 16 | (g * 17) << 8 | (b * 17)
        case 6:
            return 0xFF00_0000 | value
        case 8:
            return value
        default:
            return nil
        }
    }

    /// A node's colour written as a string, `#…`, or nil when it isn't one.
    static func parseString(_ text: String) -> UInt32? {
        guard text.hasPrefix("#") else { return nil }
        return parse(String(text.dropFirst()))
    }
}
