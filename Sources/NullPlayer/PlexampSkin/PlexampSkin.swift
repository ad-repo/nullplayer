import Foundation

/// A node property as it is drawn: a value fixed when the skin loads, or an expression worked out
/// each frame (`"=…"`).
enum PlexampProperty {
    case constant(PlexampValue)
    case expression((PlexampMachine) -> PlexampValue)

    func value(_ machine: PlexampMachine) -> PlexampValue {
        switch self {
        case .constant(let v): return v
        case .expression(let e): return e(machine)
        }
    }

    /// A JSON value as a property: `"=…"` compiles against the skin's machine, `#…` is a colour.
    static func compile(_ raw: Any, machine: PlexampMachine) throws -> PlexampProperty {
        switch raw {
        case let s as String:
            if s.hasPrefix("=") {
                return .expression(try PlexampSkinProgram.compileExpression(String(s.dropFirst()), machine: machine))
            }
            if let c = PlexampColorLiteral.parseString(s) { return .constant(.color(c)) }
            return .constant(.string(s))
        case let n as NSNumber:
            if CFGetTypeID(n) == CFBooleanGetTypeID() { return .constant(.bool(n.boolValue)) }
            return .constant(.float(n.doubleValue))
        default:
            return .constant(.void)
        }
    }
}

/// A loaded skin: its package, its machine and the trees its windows wear.
final class PlexampSkin {
    struct Tree {
        var root: PlexampNode
        var below: PlexampNode?
    }

    let package: PlexampSkinPackage
    let machine: PlexampMachine
    /// The choices it gives the listener (skins.md § `settings`).
    let settings: [PlexampSkinSetting]
    /// A window wears the landscape tree once it is this many times wider than tall: a desktop's 1.3 unless the skin says.
    let landscapeAt: Double
    private var trees: [PlexampTreeVariant: Tree] = [:]

    lazy var words = PlexampSkinWords(json: package.json)
    /// The lists of the listener's library it asks for, by name (language.md § *The library*).
    private(set) lazy var lists = (package.json["lists"] as? [String: Any] ?? [:]).compactMapValues(PlexampListRequest.init)
    private(set) lazy var screens = (package.json["screens"] as? [String: Any] ?? [:]).compactMapValues(PlexampScreenRequest.init)
    private(set) lazy var listsReadByProgram = listsRead(in: ["program", "library"].compactMap { package.json[$0] as? String }.joined(separator: " "))
    private var listConditions: [String: PlexampProperty?] = [:]
    /// Whether a list's `when` holds now.
    func holds(_ when: String) -> Bool {
        let made = listConditions[when] ?? (try? .expression(PlexampSkinProgram.compileExpression(PlexampTemplate.whenExpression(when), machine: machine)))
        listConditions[when] = .some(made)
        return made?.value(machine).truth ?? false
    }
    /// Whether any of its trees has a key that closes the player, showing or not.
    lazy var hasCloseKey = anyNode { $0.properties["action"] as? String == "close" }
    /// Whether any of its trees' nodes passes `test`, in any variant of the layout.
    private func anyNode(_ test: (PlexampNode) -> Bool) -> Bool {
        (0..<8).contains { bits in
            guard let tree = try? tree(PlexampTreeVariant(landscape: bits & 1 > 0, regular: bits & 2 > 0, wantsBeside: bits & 4 > 0)) else { return false }
            var found = false
            for root in [tree.root, tree.below].compactMap({ $0 }) { root.visit { if test($0) { found = true } } }
            return found
        }
    }
    /// Whether any expression reads `self` (no corpus skin does), so a frame builds the record only then.
    lazy var readsSelf = mentions(#"\bself\b"#)
    /// Whether it shows the lyrics or asks about them: for no other are they looked up. Its name and notes don't count, nor does
    /// the input `line` alone: half the corpus has a variable, a comment or a particle shape of that name.
    lazy var readsLyrics = mentions(#"[lL]yrics|\{\s*(line|next|prev)\b|"of"\s*:\s*"words"|\bline(p|Age)\b"#, skipping: ["name", "author", "description"])
    /// Whether its queue's rows say how often or when they were last played.
    lazy var readsPlays = mentions(#"\.(plays|lastPlayed)\b"#)
    /// Whether it shows what the Related tab finds: for no other is the server asked.
    lazy var readsRecommendations = mentions(Self.recommendationsPattern, skipping: ["name", "author", "description"]) || anyNode { node in
        Self.matches(Self.recommendationsPattern, [node.properties, node.blocks, node.style, node.when])
    }
    private static let recommendationsPattern = #"\b(similar|related)Tracks\b"#
    /// Whether it shows an artist's picture or its colours: for no other is one loaded.
    lazy var readsArtistPicture = mentions(#"\\?"artist\\?"|\bitemArtist\b|\bartist([0-3]|Accent|Aspect|Art|Face)"#)
    /// Whether it asks about the playing album or artist, or rates one: in its text, and in its expanded nodes, where a `$name` is
    /// filled in (`"for": "$who"` with `"with": {"who": "album"}`), in any of their values, `when` conditions included.
    lazy var readsOwners = mentions(Self.ownersPattern) || anyNode { node in
        Self.matches(Self.ownersPattern, [node.properties, node.blocks, node.style, node.when])
    }
    private static let ownersPattern = #"\b(album|artist)\s*\.\s*(discs|tracks|duration|year|rating|albums)\b|\brate(Album|Artist)\b|"for"\s*:\s*"(album|artist)""#
    private func mentions(_ pattern: String, skipping: Set<String> = []) -> Bool {
        Self.matches(pattern, package.json.filter { !skipping.contains($0.key) })
    }
    private static func matches(_ pattern: String, _ json: Any) -> Bool {
        let text = String(decoding: (try? JSONSerialization.data(withJSONObject: json)) ?? Data(), as: UTF8.self)
        return text.range(of: pattern, options: .regularExpression) != nil
    }
    var name: String { package.name }
    var json: [String: Any] { package.json }

    /// Loads, expands and compiles the skin (off the main thread): a program that doesn't compile,
    /// or a tree that doesn't expand, fails the load naming why.
    init(package: PlexampSkinPackage) throws {
        self.package = package
        settings = PlexampSkinSetting.parse(package.json["settings"])
        landscapeAt = (package.json["landscapeAt"] as? NSNumber)?.doubleValue ?? 1.3
        // A node can publish its geometry in a tree no variant here wears (`when: "tv"`), and another
        // tree still reads it: every literal `as` counts, as well as those parameters give.
        var published = Self.literalNames(package.json)
        for landscape in [false, true] {
            let variant = PlexampTreeVariant(landscape: landscape)
            let tree = try Self.expand(package.json, variant: variant, published: &published)
            trees[variant] = tree
        }
        Self.registerFonts(package)
        do {
            machine = try PlexampSkinProgram.makeMachine(program: package.json["program"] as? String,
                                                         library: package.json["library"] as? String,
                                                         settings: settings,
                                                         published: published.sorted())
        } catch let error as PlexampSyntaxError {
            throw PlexampSkinLoadError(code: "PLX0004", message: "the program doesn't compile: \(error)")
        }
    }

    convenience init(url: URL) throws {
        let package = try PlexampSkinLoader.load(url)
        do {
            try self.init(package: package)
        } catch {
            guard let need = Self.laterLevel(package.json) else { throw error }
            throw PlexampSkinLoadError(code: "PLX0007", message: "\(need) (\(error))")
        }
    }

    /// The engine level this engine is written to (`plexamp-skin-guide`).
    static let engineLevel = 41

    /// The level the skins site stamped a published skin for; nil for one being made.
    static func stampedLevel(_ json: [String: Any]) -> Int? { ((json["published"] as? [String: Any])?["requires"] as? NSNumber)?.intValue }

    /// What a skin published for a later level says it needs; nil for one this engine should know, or that states no level.
    static func laterLevel(_ json: [String: Any]) -> String? {
        guard let level = stampedLevel(json), level > engineLevel else { return nil }
        return "The skin may need Plexamp engine level \(level). NullPlayer supports level \(engineLevel)."
    }

    func tree(_ variant: PlexampTreeVariant) throws -> Tree {
        if let cached = trees[variant] { return cached }
        var published: Set<String> = []
        let tree = try Self.expand(package.json, variant: variant, published: &published)
        trees[variant] = tree
        return tree
    }

    /// A text's `font` as `PlexampFonts` knows it: a skin's own file under its skin, as two skins may
    /// each ship a different `fonts/lcd.ttf`.
    func fontKey(_ font: String) -> String {
        font.hasPrefix("fonts/") ? package.url.path + "|" + font : font
    }

    /// Registers each `fonts/…` file a text names; one missing, too big or not a font is drawn in Inter.
    private static func registerFonts(_ package: PlexampSkinPackage) {
        var paths: Set<String> = []
        func walk(_ v: Any) {
            if let d = v as? [String: Any] {
                if let f = d["font"] as? String, f.hasPrefix("fonts/") { paths.insert(f) }
                for (k, child) in d where k != "program" && k != "shaders" { walk(child) }
            } else if let a = v as? [Any] {
                a.forEach(walk)
            }
        }
        walk(package.json)
        for path in paths {
            guard let data = try? package.file(path, limit: 1_024 * 1_024) else { continue }
            PlexampFonts.register(data, key: package.url.path + "|" + path)
        }
    }

    /// A skin with no `landscape` of either kind is laid out for a tall window only.
    var isPortraitOnly: Bool { json["landscape"] == nil }

    /// Its width by its height as one thing in the hand: a device's own (`scale.fit`: Wheel, GBA SP), any other's `plainAspect`.
    var faceAspect: Double {
        guard let fit = (json["scale"] as? [String: Any])?["fit"] as? [NSNumber], fit.count == 2, fit[0].doubleValue > 0, fit[1].doubleValue > 0 else { return Self.plainAspect }
        return min(1, max(0.4, fit[0].doubleValue / fit[1].doubleValue))
    }
    static let plainAspect = 0.75

    /// What is wrong with the skin's own files, for the log: it is worn all the same, with whatever they would draw
    /// left out. A bare `skin.json` brings no files, so each picture, font and sound it names is missing.
    func fileProblems() -> [String] {
        var paths: Set<String> = []
        func walk(_ v: Any) {
            if let s = v as? String {
                if ["pictures/", "fonts/", "sounds/"].contains(where: s.hasPrefix), !s.contains("$") { paths.insert(s) }
            } else if let d = v as? [String: Any] {
                for (k, child) in d where k != "program" && k != "library" && k != "shaders" { walk(child) }
            } else if let a = v as? [Any] {
                a.forEach(walk)
            }
        }
        walk(json)
        return paths.sorted().compactMap { path in
            do { return try package.file(path, limit: 64 * 1_024 * 1_024) == nil ? "'\(path)' is missing" : nil } catch { return "\(error)" }
        }
    }

    private static func literalNames(_ value: Any) -> Set<String> {
        var names: Set<String> = []
        func walk(_ v: Any) {
            if let d = v as? [String: Any] {
                if let name = d["as"] as? String, !name.contains("$") { names.insert(name) }
                for (k, child) in d where k != "program" && k != "shaders" { walk(child) }
            } else if let a = v as? [Any] {
                a.forEach(walk)
            }
        }
        walk(value)
        return names
    }

    private static func expand(_ json: [String: Any], variant: PlexampTreeVariant, published: inout Set<String>) throws -> Tree {
        guard let (root, rootNames) = try PlexampSkinExpansion.tree(json, "root", variant: variant) else {
            throw PlexampSkinLoadError(code: "PLX0002", message: "the skin has no root")
        }
        let below = try PlexampSkinExpansion.tree(json, "below", variant: variant)
        try checkDials(root)
        if let below { try checkDials(below.0) }
        published.formUnion(rootNames)
        published.formUnion(below?.1 ?? [])
        return Tree(root: root, below: below?.0)
    }

    /// A dial that turns something no `dial` can: the skin is refused, not left to do nothing at each step.
    private static func checkDials(_ root: PlexampNode) throws {
        var bad: String?
        root.visit { n in if bad == nil, n.type == "dial" { bad = PlexampDial(n).unknownTarget } }
        if let bad {
            throw PlexampSkinLoadError(code: "PLX0002", message: "a dial turns '\(bad)', which is none of volume, rate, seek or var:<name>")
        }
    }
}
