import Foundation

/// Which tree a window wears: the spec's per-window choices that change a tree as it loads
/// (`landscape` blocks and `when` words, `styleRegular`, `styleCompact`, `styleTv`, `styleBeside`).
struct PlexampTreeVariant: Hashable {
    var landscape = false
    /// A tablet or desktop window, its shorter side 500 points or more; `compact` otherwise.
    var regular = true
    var tv = false
    /// The queue is beside the player (`styleBeside`).
    var beside = false
    /// The listener would rather have it there (`when: "beside"`), wherever it is.
    var wantsBeside = false
}

/// One node of an expanded tree: parts placed, parameters given, named styles and blocks merged.
/// What is still `"=…"` is worked out per frame.
final class PlexampNode {
    let type: String
    /// Every key but `children`, `item`, `style` and the blocks, as the JSON gave it.
    let properties: [String: Any]
    /// The Yoga layout, merged.
    var style: [String: Any]
    var children: [PlexampNode]
    /// A `repeat`'s item.
    var item: PlexampNode?
    /// `hovered`, `current`, `buffering`: what the node changes in that state.
    var blocks: [String: [String: Any]]
    /// The runtime `when` conditions that must all hold; the static ones are already decided.
    var when: [String]
    /// Properties, conditions and text values compiled against the skin's machine, by key; nil for one that doesn't.
    var compiled: [String: PlexampProperty?] = [:]
    /// The outer nil is not compiled yet, the inner one that it doesn't compile.
    private var compiledItemProgram: PlexampItemProgram??
    /// What of its own, not its children's, mentions a library list (`lists.shelf`), and that of its `when`s alone.
    lazy var listText = Self.listText([properties, blocks]) + when.joined(separator: " ")
    private static func listText(_ v: Any) -> String {
        switch v {
        case let s as String: return s.contains("lists.") ? s + " " : ""
        case let d as [String: Any]: return d.values.map(listText).joined()
        case let a as [Any]: return a.map(listText).joined()
        default: return ""
        }
    }
    /// Whether this node or a child reads `item.at` (a repeat's eased place) or `item.swipe` (a swipe under
    /// way): found once, when the node is built, as the properties never change after that.
    let readsItemAt: Bool
    let readsItemSwipe: Bool
    /// Whether this node or a child reads `disabled`, and so draws that state itself.
    let readsDisabled: Bool
    /// The pictures a node waits for (`waitFor`), a word or a list of them; none when it has no `waitFor`.
    let waitsFor: [String]

    /// Whether an expression, condition or item program under `v` names `word`: a literal label or asset path doesn't.
    private static func mentions(_ word: String, _ v: Any, key: String = "") -> Bool {
        switch v {
        case let s as String:
            // A text's `{=…}` values and the item programs run as expressions; a literal label doesn't.
            let sources: [String]
            if key == "text" { sources = PlexampTemplate.expressions(in: s) }
            else if s.hasPrefix("=") || ["when", "glyphs", "warp", "particle", "eachWord"].contains(key) { sources = [s] }
            else { return false }
            return sources.contains { $0.range(of: "\\b\(word)\\b", options: .regularExpression) != nil }
        case let d as [String: Any]: return d.contains { mentions(word, $0.value, key: $0.key) }
        case let a as [Any]: return a.contains { mentions(word, $0, key: key) }
        default: return false
        }
    }

    init(type: String, properties: [String: Any], style: [String: Any], children: [PlexampNode],
         item: PlexampNode?, blocks: [String: [String: Any]], when: [String]) {
        self.type = type
        self.properties = properties
        self.style = style
        self.children = children
        self.item = item
        self.blocks = blocks
        self.when = when
        func props(_ text: String) -> Bool { properties.values.contains { ($0 as? String)?.contains(text) == true } }
        readsItemAt = props("item.at") || children.contains { $0.readsItemAt }
        readsItemSwipe = props("item.swipe") || children.contains { $0.readsItemSwipe }
        readsDisabled = Self.mentions("disabled", [properties, blocks, ["when": when]]) || children.contains { $0.readsDisabled }
        waitsFor = (properties["waitFor"] as? [String]) ?? (properties["waitFor"] as? String).map { [$0] } ?? []
    }

    /// A `particles` node's or a text's `glyphs` item program, compiled the first time it draws; nil if it doesn't.
    func itemProgram(_ source: String, machine: PlexampMachine) -> PlexampItemProgram? {
        if let compiledItemProgram { return compiledItemProgram }
        var program: PlexampItemProgram?
        do { program = try PlexampItemProgram(source: source, machine: machine) } catch {
            NSLog("PlexampSkin: an item program doesn't compile: %@", "\(error)")
        }
        compiledItemProgram = .some(program)
        return program
    }

    func visit(_ body: (PlexampNode) -> Void) {
        body(self)
        item?.visit(body)
        for child in children { child.visit(body) }
    }
}

/// Places a skin's parts and merges its styles and blocks into the tree a variant wears
/// (`skins.md` § *Parts, blocks and styles*, `language.md` § *Parts*, *Both orientations*).
struct PlexampSkinExpansion {
    static let maxNodes = 20_000
    static let maxDepth = 32
    /// Values given to parts and named styles merged, each a step and a text's bytes: far past any skin's, it ends one
    /// whose parts or styles double at every level.
    static let maxWork = 5_000_000

    let parts: [String: Any]
    let styles: [String: Any]
    let variant: PlexampTreeVariant
    private(set) var count = 0
    private var work = 0
    private(set) var published: [String] = []

    init(json: [String: Any], variant: PlexampTreeVariant) {
        parts = (json["parts"] as? [String: Any]) ?? [:]
        styles = (json["styles"] as? [String: Any]) ?? [:]
        self.variant = variant
    }

    /// The tree for `key` (`root`, `below`), or the landscape tree; nil when the skin has none.
    static func tree(_ json: [String: Any], _ key: String, variant: PlexampTreeVariant) throws -> (PlexampNode, [String])? {
        var expansion = PlexampSkinExpansion(json: json, variant: variant)
        var source = json[key]
        if key == "root", variant.landscape, let landscape = json["landscape"] as? [String: Any] {
            source = landscape
        }
        guard let node = source as? [String: Any] else { return nil }
        let nodes = try expansion.expand(node, depth: 0)
        guard let root = nodes.first else { return nil }
        return (root, expansion.published)
    }

    private static let blockKeys = ["hovered", "current", "buffering"]
    private static let layoutStyleKeys = ["styleRegular", "styleCompact", "styleTv", "styleBeside"]

    private mutating func spend(_ cost: Int) throws {
        work += cost
        guard work <= Self.maxWork else { throw PlexampSkinLoadError(code: "PLX0003", message: "the skin's parts and styles never end") }
    }

    mutating func expand(_ raw: [String: Any], depth: Int) throws -> [PlexampNode] {
        guard depth <= Self.maxDepth else {
            throw PlexampSkinLoadError(code: "PLX0003", message: "parts are placed more than \(Self.maxDepth) deep")
        }
        var node = applyLandscape(raw)
        if let use = node["use"] as? String {
            node.removeValue(forKey: "use")
            return try place(use, by: node, depth: depth)
        }
        guard staticWhenHolds(node["when"]) else { return [] }
        count += 1
        guard count <= Self.maxNodes else {
            throw PlexampSkinLoadError(code: "PLX0003", message: "the tree is over \(Self.maxNodes) nodes")
        }
        let (resolved, layout) = try resolveStyle(node)
        let keys = resolved["type"] as? String == "lyrics" ? PlexampLyricsView.expand(resolved) : resolved
        var style = layout
        for k in Self.layoutStyleKeys where applies(k) {
            if let extra = keys[k] as? [String: Any] { style.merge(extra) { $1 } }
        }
        style = foldArithmetic(style)
        var properties: [String: Any] = [:]
        var blocks: [String: [String: Any]] = [:]
        for (k, v) in keys {
            switch k {
            case "children", "item", "style", "when", "landscape", "with": continue
            case _ where Self.layoutStyleKeys.contains(k): continue
            case _ where Self.blockKeys.contains(k): blocks[k] = v as? [String: Any]
            case "size", "lineHeight", "tracking", "imageSize": properties[k] = foldValue(v)
            default: properties[k] = v
            }
        }
        if let name = properties["as"] as? String { published.append(name) }
        var children: [PlexampNode] = []
        for child in (keys["children"] as? [Any]) ?? [] {
            if let c = child as? [String: Any] { children += try expand(c, depth: depth + 1) }
        }
        var item: PlexampNode?
        if let template = keys["item"] as? [String: Any] { item = try expand(template, depth: depth + 1).first }
        return [PlexampNode(type: (keys["type"] as? String) ?? "box", properties: properties, style: style, children: children,
                            item: item, blocks: blocks, when: runtimeWhen(node["when"]))]
    }

    // MARK: - Parts

    private mutating func place(_ name: String, by placing: [String: Any], depth: Int) throws -> [PlexampNode] {
        guard let part = parts[name] else {
            throw PlexampSkinLoadError(code: "PLX0003", message: "no part '\(name)'")
        }
        var values = (part as? [String: Any])?["with"] as? [String: Any] ?? [:]
        values.merge((placing["with"] as? [String: Any]) ?? [:]) { $1 }
        let given = try substitute(part, values)
        if let list = given as? [Any] {
            var out: [PlexampNode] = []
            for case var element as [String: Any] in list {
                element["when"] = Self.bothWhen(element["when"], placing["when"])
                out += try expand(element, depth: depth + 1)
            }
            return out
        }
        guard var merged = given as? [String: Any] else { return [] }
        merged.removeValue(forKey: "with")
        let (partKeys, partLayout) = try resolveStyle(merged)
        let (placeKeys, placeLayout) = try resolveStyle(placing)
        merged = partKeys
        for (k, v) in placeKeys where k != "with" {
            if Self.blockKeys.contains(k) || Self.layoutStyleKeys.contains(k),
               let a = merged[k] as? [String: Any], let b = v as? [String: Any] {
                merged[k] = a.merging(b) { $1 }
            } else {
                merged[k] = v
            }
        }
        merged["style"] = partLayout.merging(placeLayout) { $1 }
        return try expand(merged, depth: depth + 1)
    }

    private static func bothWhen(_ a: Any?, _ b: Any?) -> Any? {
        func list(_ x: Any?) -> [Any] { (x as? [Any]) ?? (x.map { [$0] } ?? []) }
        let both = list(a) + list(b)
        return both.isEmpty ? nil : both
    }

    /// `$name` given its value: alone, the value as it is; among other text, its text (inside an
    /// expression, an expression's in brackets).
    private mutating func substitute(_ value: Any, _ values: [String: Any]) throws -> Any {
        try spend(1)
        switch value {
        case let s as String:
            guard s.contains("$") else { return s }
            if s.hasPrefix("$"), let v = values[String(s.dropFirst())], Self.isIdentifier(String(s.dropFirst())) { return v }
            let inExpression = s.hasPrefix("=")
            var out = ""
            var i = s.startIndex
            while i < s.endIndex {
                if s[i] == "$" {
                    var j = s.index(after: i)
                    while j < s.endIndex, s[j].isLetter || s[j].isNumber || s[j] == "_" { j = s.index(after: j) }
                    let name = String(s[s.index(after: i)..<j])
                    if let v = values[name] {
                        let given = Self.text(v, inExpression: inExpression)
                        try spend(given.utf8.count)
                        out += given
                        i = j
                        continue
                    }
                }
                out.append(s[i])
                i = s.index(after: i)
            }
            return out
        case let d as [String: Any]:
            // A nested part placed here takes its own `with` defaults; ours reach only what it is given.
            return try d.mapValues { try substitute($0, values) }
        case let a as [Any]:
            return try a.map { try substitute($0, values) }
        default:
            return value
        }
    }

    private static func isIdentifier(_ s: String) -> Bool {
        !s.isEmpty && s.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" }
    }

    private static func text(_ v: Any, inExpression: Bool) -> String {
        switch v {
        case let n as NSNumber:
            if CFGetTypeID(n) == CFBooleanGetTypeID() { return n.boolValue ? (inExpression ? "true" : "1") : (inExpression ? "false" : "0") }
            return PlexampValue.format(n.doubleValue)
        case let s as String:
            if inExpression, s.hasPrefix("=") { return "(" + s.dropFirst() + ")" }
            return s
        default:
            return "\(v)"
        }
    }

    // MARK: - Styles and blocks

    /// A node's keys with its named styles' keys under its own, and its layout object.
    private mutating func resolveStyle(_ node: [String: Any], depth: Int = 0) throws -> ([String: Any], [String: Any]) {
        guard depth <= Self.maxDepth else {
            throw PlexampSkinLoadError(code: "PLX0003", message: "styles are named more than \(Self.maxDepth) deep")
        }
        try spend(1)
        var keys: [String: Any] = [:]
        var layout: [String: Any] = [:]
        let entries: [Any]
        switch node["style"] {
        case let list as [Any]: entries = list
        case let one?: entries = [one]
        case nil: entries = []
        }
        for entry in entries {
            if let name = entry as? String, let named = styles[name] as? [String: Any] {
                let (namedKeys, namedLayout) = try resolveStyle(named, depth: depth + 1)
                for (k, v) in namedKeys where k != "style" {
                    if Self.blockKeys.contains(k), let a = keys[k] as? [String: Any], let b = v as? [String: Any] {
                        keys[k] = a.merging(b) { $1 }
                    } else {
                        keys[k] = v
                    }
                }
                layout.merge(namedLayout) { $1 }
            } else if let object = entry as? [String: Any] {
                layout.merge(object) { $1 }
            }
        }
        for (k, v) in node where k != "style" {
            if Self.blockKeys.contains(k), let a = keys[k] as? [String: Any], let b = v as? [String: Any] {
                keys[k] = a.merging(b) { $1 }
            } else {
                keys[k] = v
            }
        }
        return (keys, layout)
    }

    /// A node's `landscape` block, in a landscape tree: each key over its own.
    private func applyLandscape(_ node: [String: Any]) -> [String: Any] {
        guard variant.landscape, let block = node["landscape"] as? [String: Any] else { return node }
        var out = node
        for (k, v) in block {
            if let a = out[k] as? [String: Any], let b = v as? [String: Any], k != "children" {
                out[k] = a.merging(b) { $1 }
            } else {
                out[k] = v
            }
        }
        return out
    }

    private func applies(_ key: String) -> Bool {
        switch key {
        case "styleRegular": return variant.regular
        case "styleCompact": return !variant.regular
        case "styleTv": return variant.tv
        case "styleBeside": return variant.beside
        default: return false
        }
    }

    // MARK: - when

    /// The words decided as the tree loads; `love`, `stars` and `mesh` follow the player, so they stay.
    private func staticWord(_ word: String) -> Bool? {
        let negated = word.hasPrefix("!")
        let w = negated ? String(word.dropFirst()) : word
        let value: Bool
        switch w {
        case "landscape": value = variant.landscape
        case "portrait": value = !variant.landscape
        case "tv": value = variant.tv
        case "touch": value = false
        case "regular": value = variant.regular
        case "compact": value = !variant.regular
        case "beside": value = variant.wantsBeside
        default: return nil
        }
        return negated ? !value : value
    }

    private func whenList(_ when: Any?) -> [String] {
        switch when {
        case let s as String: return [s]
        case let list as [Any]: return list.compactMap { $0 as? String }
        case let b as Bool: return [b ? "=true" : "=false"]
        default: return []
        }
    }

    private func staticWhenHolds(_ when: Any?) -> Bool {
        whenList(when).allSatisfy { staticWord($0) ?? true }
    }

    private func runtimeWhen(_ when: Any?) -> [String] {
        whenList(when).filter { staticWord($0) == nil }
    }

    // MARK: - Layout arithmetic

    /// `"=$size * 1.5 - 4"` in a layout, worked out as the skin loads.
    private func foldArithmetic(_ style: [String: Any]) -> [String: Any] {
        style.mapValues { foldValue($0) }
    }

    private func foldValue(_ v: Any) -> Any {
        guard let s = v as? String, s.hasPrefix("="),
              let expr = try? PlexampParser.expression(String(s.dropFirst())), Self.isArithmetic(expr) else { return v }
        var compiler = PlexampCompiler(machine: Self.arithmetic)
        guard let eval = try? compiler.compileExpression(expr) else { return v }
        return eval(Self.arithmetic).number
    }

    /// Numbers, `+ - * /`, brackets and `min max floor ceil round abs`: nothing that reads a name.
    private static func isArithmetic(_ e: PlexampExpr) -> Bool {
        switch e {
        case .number: return true
        case .unary(_, let a, _): return isArithmetic(a)
        case .binary(let op, let a, let b, _): return ["+", "-", "*", "/"].contains(op) && isArithmetic(a) && isArithmetic(b)
        case .call(.name(let f, _), let args, _):
            return ["min", "max", "floor", "ceil", "round", "abs"].contains(f) && args.allSatisfy(isArithmetic)
        default: return false
        }
    }

    private static let arithmetic = PlexampMachine()
}
