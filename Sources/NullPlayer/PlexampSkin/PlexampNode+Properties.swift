import Foundation

/// Reading a node's properties for a frame. Each `"=…"` compiles once, the first time it is read;
/// one that doesn't compile reads as absent (the load gate, `PlexampCorpusLoadTests`, keeps the
/// corpus at none).
extension PlexampNode {
    func property(_ key: String, machine: PlexampMachine) -> PlexampProperty? {
        if let hit = compiled[key] { return hit }
        guard let raw = properties[key] else { return nil }
        return once(key) { try PlexampProperty.compile(raw, machine: machine) }
    }

    /// What `key` compiles to, made the first time it is asked for, a failure too.
    private func once(_ key: String, _ make: () throws -> PlexampProperty) -> PlexampProperty? {
        if let hit = compiled[key] { return hit }
        let made = try? make()
        compiled[key] = .some(made)
        return made
    }

    func value(_ key: String, machine: PlexampMachine) -> PlexampValue? {
        property(key, machine: machine)?.value(machine)
    }

    /// A value nested in a property (a shader's `uniforms.glow`), compiled under `key`.
    func value(_ key: String, raw: Any, machine: PlexampMachine) -> PlexampValue? {
        once(key) { try PlexampProperty.compile(raw, machine: machine) }?.value(machine)
    }

    func number(_ key: String, machine: PlexampMachine) -> Double? {
        value(key, machine: machine)?.numeral
    }

    /// Half the widest `strokeWidth` the node can draw with: its own, or a state block's (`hovered`, `current`, `buffering`).
    // ponytail: an expression is read once per frame, so a width it grows past its blocks within one is cut by the layer.
    func strokeHalfWidth(machine: PlexampMachine) -> CGFloat {
        var widths = [number("strokeWidth", machine: machine) ?? 1]
        for (key, block) in blocks {
            if let raw = block["strokeWidth"] { widths.append(value("\(key).strokeWidth", raw: raw, machine: machine)?.numeral ?? 1) }
        }
        return CGFloat(max(0, widths.max() ?? 1)) / 2
    }

    /// Whether a text slides: its `scroll` is a mode, a word.
    var scrolls: Bool { properties["scroll"] is String }

    /// How many lines a text may take: one, unless `lines` asks for more. A string `scroll` keeps it to one, and a word-valued
    /// count is ignored unless it is an expression (`"lines": "2"` is one line, as in Plexamp).
    func lineLimit(machine: PlexampMachine) -> Int {
        if scrolls { return 1 }
        guard (properties["lines"] as? String)?.hasPrefix("=") ?? true else { return 1 }
        return max(1, PlexampValue.whole(number("lines", machine: machine) ?? 1))
    }

    func color(_ key: String, machine: PlexampMachine) -> UInt32? {
        value(key, machine: machine).flatMap(Self.color)
    }

    static func color(_ v: PlexampValue) -> UInt32? {
        switch v {
        case .color(let c): return c
        case .vector(let x, 4): return PlexampColor.pack(x)
        case .vector(let x, 3): return PlexampColor.pack(SIMD4(x.x, x.y, x.z, 1))
        case .string(let s): return PlexampColorLiteral.parseString(s)
        default: return nil
        }
    }

    /// One runtime `when`: `"=…"`, or a word that follows the player (`mesh`, `!love`).
    func condition(_ when: String, machine: PlexampMachine) -> Bool {
        once("when:" + when) { .expression(try PlexampSkinProgram.compileExpression(PlexampTemplate.whenExpression(when), machine: machine)) }?
            .value(machine).truth ?? true
    }

    /// A text's template filled for this frame: fields from the content (an item's from its entry),
    /// values worked out, words from the skin's tables.
    func renderText(content: PlexampSkinContent, entry: PlexampValue?, machine: PlexampMachine, words: PlexampSkinWords) -> String {
        guard let source = properties["text"] as? String else { return "" }
        if source.hasPrefix("=") { return value("text", machine: machine)?.text ?? "" }
        return fill(source, content: content, entry: entry, machine: machine, words: words, depth: 0)
    }

    /// A word is a template too, filled the same way (to a bounded depth, so a word naming itself ends).
    private func fill(_ source: String, content: PlexampSkinContent, entry: PlexampValue?, machine: PlexampMachine,
                      words: PlexampSkinWords, depth: Int) -> String {
        PlexampTemplate(source).render(
            field: { name in
                if name.hasPrefix("item.") {
                    guard case .record(let fields)? = entry else { return "" }
                    let field = String(name.dropFirst(5))
                    // A program's number, blank as words in Plexamp.
                    if field == "rel" { return "" }
                    // `{item.lastPlayed}` is words, where a program's is days.
                    return (fields[field + ".words"] ?? fields[field])?.text ?? ""
                }
                return content.fields[name]
            },
            value: { expression in
                once("{=" + expression) { .expression(try PlexampSkinProgram.compileExpression(expression, machine: machine)) }?
                    .value(machine) ?? .string("")
            },
            word: { key, count in
                depth < 4 ? fill(words.word(key, count: count), content: content, entry: entry, machine: machine,
                                 words: words, depth: depth + 1) : ""
            })
    }
}

/// A skin's `words` by language (`language.md` § *Words*): the listener's table, then the skin's own
/// `language`'s. An entry is a template; the caller fills it.
struct PlexampSkinWords {
    let tables: [String: [String: String]]
    let languages: [String]

    init(json: [String: Any], listener: String = Locale.current.language.languageCode?.identifier ?? "en") {
        tables = (json["words"] as? [String: [String: String]]) ?? [:]
        let own = (json["language"] as? String) ?? "en"
        languages = [Locale.current.identifier.replacingOccurrences(of: "_", with: "-"), listener, own]
    }

    /// The raw template for `key`; with a count, the plural entry (`key.one`, `key.other`).
    func word(_ key: String, count: Double?) -> String {
        for lang in languages {
            guard let table = tables[lang] else { continue }
            if let count {
                let plural = count == 1 ? "one" : "other"
                if let s = table["\(key).\(plural)"] ?? table["\(key).other"] { return s }
            }
            if let s = table[key] { return s }
        }
        return ""
    }
}
