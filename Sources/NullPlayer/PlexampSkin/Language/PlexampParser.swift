import Foundation

/// Parses the skin language (SkSL's syntax) into `PlexampSyntax`'s tree: a whole program, shader or
/// item program with `program(_:)`, one node expression with `expression(_:)`.
struct PlexampParser {
    private var tokens: [(PlexampToken, PlexampSourcePosition)]
    private var at = 0
    /// The height of the last expression parsed: a long chain of operators is as deep a tree as brackets in brackets.
    private var height = 0

    init(_ source: String) throws {
        var lexer = PlexampLexer(source)
        tokens = try lexer.tokens()
    }

    static func program(_ source: String) throws -> [PlexampTopLevel] {
        var parser = try PlexampParser(source)
        var items: [PlexampTopLevel] = []
        while parser.current != .end {
            if parser.accept(";") { continue }
            items.append(try parser.topLevel())
        }
        return items
    }

    static func expression(_ source: String) throws -> PlexampExpr {
        var parser = try PlexampParser(source)
        let expr = try parser.expression()
        guard parser.current == .end else { throw parser.error("unexpected text after the expression") }
        return expr
    }

    // MARK: - Tokens

    private var current: PlexampToken { tokens[at].0 }
    private var position: PlexampSourcePosition { tokens[at].1 }
    private func lookahead(_ n: Int) -> PlexampToken { at + n < tokens.count ? tokens[at + n].0 : .end }

    private func error(_ message: String) -> PlexampSyntaxError {
        PlexampSyntaxError(message: message, position: position)
    }

    private mutating func accept(_ symbol: String) -> Bool {
        if current == .symbol(symbol) { at += 1; return true }
        return false
    }

    private mutating func expect(_ symbol: String) throws {
        guard accept(symbol) else { throw error("expected '\(symbol)'") }
    }

    private mutating func identifier() throws -> String {
        guard case .identifier(let name) = current else { throw error("expected a name") }
        at += 1
        return name
    }

    private func isTypeName(_ token: PlexampToken) -> Bool {
        if case .identifier(let name) = token { return PlexampTypeNames.all.contains(name) }
        return false
    }

    private func isQualifier(_ token: PlexampToken) -> Bool {
        if case .identifier(let name) = token { return PlexampTypeNames.qualifiers.contains(name) }
        return false
    }

    /// At a declaration: qualifiers, then a type followed by a name.
    private func atDeclaration() -> Bool {
        var n = 0
        while isQualifier(lookahead(n)) { n += 1 }
        if case .identifier("layout") = lookahead(n) { return true }
        guard isTypeName(lookahead(n)) else { return false }
        if case .identifier = lookahead(n + 1) { return true }
        return false
    }

    // MARK: - Top level

    private mutating func topLevel() throws -> PlexampTopLevel {
        let start = position
        var qualifiers: [String] = []
        while true {
            if current == .identifier("layout") {
                at += 1
                try expect("(")
                var depth = 1
                while depth > 0, current != .end {
                    if accept("(") { depth += 1 } else if accept(")") { depth -= 1 } else { at += 1 }
                }
            } else if isQualifier(current) {
                qualifiers.append(try identifier())
            } else {
                break
            }
        }
        let type = try identifier()
        let name = try identifier()
        if accept("(") {
            var parameters: [PlexampParameter] = []
            if !accept(")") {
                repeat {
                    var qualifier: String?
                    while isQualifier(current) { qualifier = try identifier() }
                    let ptype = try identifier()
                    if ptype == "void", current == .symbol(")") { break }
                    let pname = try identifier()
                    var size: PlexampExpr?
                    if accept("[") { size = try expression(); try expect("]") }
                    parameters.append(PlexampParameter(qualifier: qualifier, type: ptype, name: pname, arraySize: size))
                } while accept(",")
                try expect(")")
            }
            if accept(";") {
                return .function(PlexampFunction(returnType: type, name: name, parameters: parameters, body: [], position: start))
            }
            try expect("{")
            let body = try statements(until: "}")
            return .function(PlexampFunction(returnType: type, name: name, parameters: parameters, body: body, position: start))
        }
        let declaration = try variables(qualifiers: qualifiers, type: type, first: name, start: start)
        try expect(";")
        return .declaration(declaration)
    }

    private mutating func variables(qualifiers: [String], type: String, first: String, start: PlexampSourcePosition) throws -> PlexampDeclaration {
        var vars: [PlexampVariable] = []
        var name = first
        while true {
            var size: PlexampExpr?
            if accept("[") {
                size = current == .symbol("]") ? nil : try expression()
                try expect("]")
            }
            var initial: PlexampExpr?
            if accept("=") { initial = try assignment() }
            vars.append(PlexampVariable(name: name, arraySize: size, initial: initial))
            guard accept(",") else { break }
            name = try identifier()
        }
        return PlexampDeclaration(qualifiers: qualifiers, type: type, variables: vars, position: start)
    }

    /// Asked by everything that parses itself inside itself.
    private func descend() throws {
        guard PlexampLimits.stackHasRoom() else { throw error("nested too deeply") }
    }

    /// The expression just made stands on ones of these heights.
    private mutating func grow(over heights: Int...) throws {
        height = 1 + (heights.max() ?? 0)
        guard height <= PlexampLimits.expressionHeight else { throw error("the expression is too long: split it up") }
    }

    // MARK: - Statements

    private mutating func statements(until close: String) throws -> [PlexampStatement] {
        var out: [PlexampStatement] = []
        while !accept(close) {
            guard current != .end else { throw error("expected '\(close)'") }
            out.append(try statement())
        }
        return out
    }

    private mutating func statement() throws -> PlexampStatement {
        try descend()
        if accept("{") { return .block(try statements(until: "}")) }
        if accept(";") { return .block([]) }
        if case .identifier(let word) = current {
            switch word {
            case "if":
                at += 1
                try expect("(")
                let condition = try expression()
                try expect(")")
                let then = try statement()
                var otherwise: PlexampStatement?
                if current == .identifier("else") {
                    at += 1
                    otherwise = try statement()
                }
                return .branch(condition, then, otherwise)
            case "for":
                let start = position
                at += 1
                try expect("(")
                var initial: PlexampStatement?
                if !accept(";") {
                    initial = try simpleStatement()
                    try expect(";")
                }
                let condition = current == .symbol(";") ? nil : try expression()
                try expect(";")
                let step = current == .symbol(")") ? nil : try expression()
                try expect(")")
                return .loop(initial: initial, condition: condition, step: step, body: try statement(), start)
            case "break":
                at += 1; try expect(";"); return .breakLoop
            case "continue":
                at += 1; try expect(";"); return .continueLoop
            case "return":
                at += 1
                if accept(";") { return .result(nil) }
                let value = try expression()
                try expect(";")
                return .result(value)
            default:
                break
            }
        }
        let s = try simpleStatement()
        try expect(";")
        return s
    }

    /// A declaration or an expression, without its `;`.
    private mutating func simpleStatement() throws -> PlexampStatement {
        if atDeclaration() {
            let start = position
            var qualifiers: [String] = []
            while isQualifier(current) { qualifiers.append(try identifier()) }
            let type = try identifier()
            let name = try identifier()
            return .declaration(try variables(qualifiers: qualifiers, type: type, first: name, start: start))
        }
        return .expression(try expression())
    }

    // MARK: - Expressions

    mutating func expression() throws -> PlexampExpr {
        var e = try assignment()
        while accept(",") { e = try assignment() } // the comma operator keeps the last
        return e
    }

    private static let assignOps: Set<String> = ["=", "+=", "-=", "*=", "/=", "%=", "&=", "|=", "^=", "<<=", ">>="]

    private mutating func assignment() throws -> PlexampExpr {
        try descend()
        let start = position
        let lhs = try ternary()
        if case .symbol(let op) = current, Self.assignOps.contains(op) {
            at += 1
            let left = height, value = try assignment()
            try grow(over: left, height)
            return .assign(op, lhs, value, start)
        }
        return lhs
    }

    private mutating func ternary() throws -> PlexampExpr {
        let condition = try binary(0)
        guard accept("?") else { return condition }
        let first = height, a = try assignment()
        try expect(":")
        let second = height, b = try assignment()
        try grow(over: first, second, height)
        return .ternary(condition, a, b)
    }

    private static let precedence: [String: Int] = [
        "||": 1, "&&": 2, "|": 3, "^": 4, "&": 5, "==": 6, "!=": 6,
        "<": 7, ">": 7, "<=": 7, ">=": 7, "<<": 8, ">>": 8, "+": 9, "-": 9, "*": 10, "/": 10, "%": 10,
    ]

    private mutating func binary(_ minimum: Int) throws -> PlexampExpr {
        var lhs = try unary()
        while case .symbol(let op) = current, let p = Self.precedence[op], p > minimum {
            let start = position
            at += 1
            let left = height, rhs = try binary(p)
            try grow(over: left, height)
            lhs = .binary(op, lhs, rhs, start)
        }
        return lhs
    }

    private mutating func unary() throws -> PlexampExpr {
        try descend()
        let start = position
        if case .symbol(let op) = current, ["-", "+", "!", "~", "++", "--"].contains(op) {
            at += 1
            let operand = try unary()
            try grow(over: height)
            if op == "++" || op == "--" { return .step(op, operand, prefix: true, start) }
            return .unary(op, operand, start)
        }
        return try postfix()
    }

    private mutating func postfix() throws -> PlexampExpr {
        var e = try primary()
        while true {
            let start = position
            if accept(".") {
                try grow(over: height)
                e = .member(e, try identifier(), start)
            } else if case .number(_, _, let text) = current, text.hasPrefix("."), text.dropFirst().allSatisfy(\.isNumber) {
                // A row by its number (`relatedTracks.1.length`), which reads as a fraction: nothing else can follow a value so.
                at += 1
                try grow(over: height)
                e = .member(e, String(text.dropFirst()), start)
            } else if accept("[") {
                let left = height, i = try expression()
                try expect("]")
                try grow(over: left, height)
                e = .index(e, i, start)
            } else if accept("(") {
                var args: [PlexampExpr] = [], tallest = height
                if !accept(")") {
                    repeat { args.append(try assignment()); tallest = max(tallest, height) } while accept(",")
                    try expect(")")
                }
                try grow(over: tallest)
                e = .call(e, args, start)
            } else if case .symbol(let op) = current, op == "++" || op == "--" {
                at += 1
                try grow(over: height)
                e = .step(op, e, prefix: false, start)
            } else {
                return e
            }
        }
    }

    private mutating func primary() throws -> PlexampExpr {
        let start = position
        height = 1
        switch current {
        case .number(let v, let isInt, let text):
            at += 1
            return .number(v, isInt: isInt, text: text)
        case .color(let c):
            at += 1
            return .color(c)
        case .string(let s):
            at += 1
            return .string(s)
        case .identifier(let name):
            at += 1
            if name == "true" { return .bool(true) }
            if name == "false" { return .bool(false) }
            return .name(name, start)
        case .symbol("("):
            at += 1
            let e = try expression()
            try expect(")")
            return e
        default:
            throw error("expected a value")
        }
    }
}
