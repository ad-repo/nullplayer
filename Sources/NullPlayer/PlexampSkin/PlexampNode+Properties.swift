import Foundation

/// Reading a node's properties for a frame. Each `"=…"` compiles once, the first time it is read;
/// one that doesn't compile reads as absent (the load gate, `PlexampCorpusLoadTests`, keeps the
/// corpus at none).
extension PlexampNode {
    func property(_ key: String, machine: PlexampMachine) -> PlexampProperty? {
        if let hit = compiled[key] { return hit }
        guard let raw = properties[key] else { return nil }
        guard let p = try? PlexampProperty.compile(raw, machine: machine) else { return nil }
        compiled[key] = p
        return p
    }

    func value(_ key: String, machine: PlexampMachine) -> PlexampValue? {
        property(key, machine: machine)?.value(machine)
    }

    /// A value nested in a property (a shader's `uniforms.glow`), compiled under `key`.
    func value(_ key: String, raw: Any, machine: PlexampMachine) -> PlexampValue? {
        if compiled[key] == nil {
            guard let p = try? PlexampProperty.compile(raw, machine: machine) else { return nil }
            compiled[key] = p
        }
        return compiled[key]?.value(machine)
    }

    func number(_ key: String, machine: PlexampMachine) -> Double? {
        guard let v = value(key, machine: machine) else { return nil }
        switch v {
        case .void, .string: return nil
        default: return v.number
        }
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
        let key = "when:" + when
        if compiled[key] == nil {
            let source = PlexampTemplate.whenExpression(when)
            compiled[key] = (try? PlexampSkinProgram.compileExpression(source, machine: machine)).map { .expression($0) } ?? .constant(.bool(true))
        }
        return compiled[key]!.value(machine).truth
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
                    return fields[String(name.dropFirst(5))]?.text ?? ""
                }
                return content.fields[name]
            },
            value: { expression in
                let key = "{=" + expression
                if compiled[key] == nil {
                    compiled[key] = (try? PlexampSkinProgram.compileExpression(expression, machine: machine)).map { .expression($0) } ?? .constant(.string(""))
                }
                return compiled[key]!.value(machine)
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
