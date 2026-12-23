import Foundation

/// One element of an AIMP skin document: a form, `Schema.xml`, an image set. AIMP stores these
/// three ways, all decoded here to the same tree:
/// - `SXML` (`.acs5`): a varint-coded node stream with a tag/attribute name table at the end;
/// - `BXML` (`.acs4`): length-prefixed ASCII names and UTF-16LE values;
/// - text XML (`.acs4proj`).
/// Layouts in `reference/format.md` § *Documents*.
struct AIMPNode: Sendable {
    let tag: String
    let attributes: [String: String]
    let children: [AIMPNode]
    let text: String?

    /// It and every node under it: what a load is charged for it (`AIMPSkinPolicy.loadXMLNodes`).
    var nodeCount: Int { children.reduce(1) { $0 + $1.nodeCount } }
    /// The `property` children by `name`, first one winning: a property's nested properties
    /// (`Fonts`' `Normal`, a resource's `ID`).
    let named: [String: AIMPNode]
    /// The `properties/property` children by `name`: what a control, item or provider is set to.
    /// Both are worked out once as the document is read; the renderer reads them every frame.
    let properties: [String: AIMPNode]
    /// The attributes by lower-cased name, first one winning, for a lookup whose spelling misses.
    private let foldedAttributes: [String: String]

    init(tag: String, attributes: [String: String], children: [AIMPNode], text: String?) {
        self.tag = tag
        self.attributes = attributes
        foldedAttributes = Dictionary(attributes.map { ($0.key.lowercased(), $0.value) }, uniquingKeysWith: { first, _ in first })
        self.children = children
        self.text = text
        named = Dictionary(children.lazy.filter { $0.tag == "property" }.map { ($0["name"] ?? "", $0) },
                           uniquingKeysWith: { first, _ in first })
        properties = children.first { $0.tag == "properties" }?.named ?? [:]
    }

    /// An attribute by name; failing an exact match, one whose name differs only in case, as AIMP
    /// reads them: AIMP 3 skins write `PlaceInfo`'s `size` in lower case (AyonPlayer's 43 controls,
    /// which read no size took no room, neither drawn nor clickable), and AIMP 5.40 keeps it so in
    /// the `.acs5` it converts them to.
    subscript(attribute: String) -> String? {
        attributes[attribute] ?? foldedAttributes[attribute.lowercased()]
    }

    func children(_ tag: String) -> [AIMPNode] { children.filter { $0.tag == tag } }

    func child(_ tag: String) -> AIMPNode? { children.first { $0.tag == tag } }

    /// The `reference` of the property `name`, read as a number: nil when it is absent or not one.
    func number(_ name: String) -> Double? { properties[name]?.reference.flatMap(Double.init) }

    /// Every descendant, depth first, self included: one walk, appending into one array.
    func descendants() -> [AIMPNode] {
        var all: [AIMPNode] = []
        appendDescendants(to: &all)
        return all
    }

    private func appendDescendants(to all: inout [AIMPNode]) {
        all.append(self)
        for child in children { child.appendDescendants(to: &all) }
    }

    static func parse(_ data: Data, name: String) throws -> AIMPNode {
        do {
            switch data.prefix(4) {
            case Data("SXML".utf8):
                var reader = SXMLReader(data)
                return try reader.document()
            case Data("BXML".utf8):
                var reader = BXMLReader(data)
                return try reader.document()
            default: return try TextXMLReader.parse(data)
            }
        } catch let finding as AIMPSkinFinding {
            throw AIMPSkinFinding(finding.code, "\(name): \(finding.message)")
        }
    }
}

private func malformed(_ message: String) -> AIMPSkinFinding { AIMPSkinFinding(.xmlMalformed, message) }

/// Shared bounds: depth and total node count, per document.
private struct NodeBudget {
    var nodes = 0

    mutating func enter(depth: Int) throws {
        nodes += 1
        guard depth <= AIMPSkinPolicy.xmlDepth, nodes <= AIMPSkinPolicy.xmlNodes else {
            throw malformed("Nested deeper than \(AIMPSkinPolicy.xmlDepth) or more than \(AIMPSkinPolicy.xmlNodes) nodes.")
        }
    }
}

/// `SXML`: u32 name-table offset (from byte 12), u32, u8 version, root node. A node is a varint
/// name index, flags (1 attributes, 2 children, 4 text), then text, attributes, children.
private struct SXMLReader {
    var bytes: AIMPSkinBytes
    var names: [String] = []
    var budget = NodeBudget()

    init(_ data: Data) { bytes = AIMPSkinBytes(data, code: .xmlMalformed) }

    mutating func document() throws -> AIMPNode {
        guard bytes.end >= 13 else { throw malformed("Truncated header.") }
        bytes.offset = 12 + (try bytes.u32(at: 4))
        // Each name is a string held for the document's life, even an empty one of one byte: held to
        // the node limit (a real document names a few hundred tags and attributes).
        let count = try bytes.varint()
        guard count <= AIMPSkinPolicy.xmlNodes else {
            throw malformed("\(count) names, more than \(AIMPSkinPolicy.xmlNodes).")
        }
        for _ in 0..<count {
            names.append(try bytes.ascii(try bytes.varint()))
        }
        bytes.offset = 13
        return try node(depth: 0)
    }

    mutating func name() throws -> String {
        let index = try bytes.varint()
        guard index < names.count else { throw malformed("Name index \(index) of \(names.count).") }
        return names[index]
    }

    mutating func node(depth: Int) throws -> AIMPNode {
        try budget.enter(depth: depth)
        let tag = try name()
        let flags = try bytes.u8()
        guard flags & ~7 == 0 else { throw malformed("Unknown flags \(flags) at \(bytes.offset - 1).") }
        let text = flags & 4 != 0 ? try bytes.utf16(units: try bytes.varint()) : nil
        var attributes: [String: String] = [:]
        if flags & 1 != 0 {
            for _ in 0..<(try bytes.varint()) {
                let key = try name()
                attributes[key] = try bytes.utf16(units: try bytes.varint())
            }
        }
        var children: [AIMPNode] = []
        if flags & 2 != 0 {
            for _ in 0..<(try bytes.varint()) { children.append(try node(depth: depth + 1)) }
        }
        return AIMPNode(tag: tag, attributes: attributes, children: children, text: text)
    }
}

/// `BXML`: u32 version, root node. A node is a u16 ASCII tag, flags (1 attributes, 2 children,
/// 4 text), then u32 UTF-16LE text, attributes `{ u16 ASCII name, u16 UTF-16LE value }`, children
/// (an `.imgset`'s `<image dpi="96">` holds its picture's name as text).
private struct BXMLReader {
    var bytes: AIMPSkinBytes
    var budget = NodeBudget()

    init(_ data: Data) {
        bytes = AIMPSkinBytes(data, code: .xmlMalformed)
        bytes.offset = 8
    }

    mutating func document() throws -> AIMPNode { try node(depth: 0) }

    mutating func node(depth: Int) throws -> AIMPNode {
        try budget.enter(depth: depth)
        let tag = try bytes.ascii(try bytes.u16())
        let flags = try bytes.u8()
        guard flags & ~7 == 0 else { throw malformed("Unknown flags \(flags) at \(bytes.offset - 1).") }
        let text = flags & 4 != 0 ? try bytes.utf16(units: try bytes.u32()) : nil
        var attributes: [String: String] = [:]
        if flags & 1 != 0 {
            for _ in 0..<(try bytes.u32()) {
                let key = try bytes.ascii(try bytes.u16())
                attributes[key] = try bytes.utf16(units: try bytes.u16())
            }
        }
        var children: [AIMPNode] = []
        if flags & 2 != 0 {
            for _ in 0..<(try bytes.u32()) { children.append(try node(depth: depth + 1)) }
        }
        return AIMPNode(tag: tag, attributes: attributes, children: children, text: text)
    }
}

/// Text XML through Foundation's parser, into the same tree.
private final class TextXMLReader: NSObject, XMLParserDelegate {
    private final class Building {
        let tag: String
        let attributes: [String: String]
        var children: [AIMPNode] = []
        var text = ""

        init(tag: String, attributes: [String: String]) {
            self.tag = tag
            self.attributes = attributes
        }
    }

    private var stack: [Building] = []
    private var root: AIMPNode?
    private var budget = NodeBudget()
    private var failure: AIMPSkinFinding?

    static func parse(_ data: Data) throws -> AIMPNode {
        let reader = TextXMLReader()
        let parser = XMLParser(data: data)
        parser.delegate = reader
        parser.shouldResolveExternalEntities = false
        let ok = parser.parse()
        if let failure = reader.failure { throw failure }
        guard ok, let root = reader.root else {
            throw malformed(parser.parserError?.localizedDescription ?? "Not XML.")
        }
        return root
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String]) {
        do {
            try budget.enter(depth: stack.count)
        } catch {
            failure = error as? AIMPSkinFinding
            parser.abortParsing()
            return
        }
        stack.append(Building(tag: elementName, attributes: attributes))
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        stack.last?.text += string
    }

    /// A `CDATA` section is the element's text too: the parser hands it over apart.
    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        stack.last?.text += String(decoding: CDATABlock, as: UTF8.self)
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                qualifiedName: String?) {
        guard let done = stack.popLast() else { return }
        let text = done.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let node = AIMPNode(tag: done.tag, attributes: done.attributes, children: done.children,
                            text: text.isEmpty ? nil : text)
        if let parent = stack.last { parent.children.append(node) } else { root = node }
    }
}

extension AIMPNode {
    // Building nodes: the forms the loader makes itself (`AIMPSkinDockSites`).

    static func element(_ tag: String, _ attributes: [String: String] = [:], _ children: [AIMPNode] = []) -> AIMPNode {
        AIMPNode(tag: tag, attributes: attributes, children: children, text: nil)
    }

    /// A `properties` node holding `list`.
    static func propertyList(_ list: [AIMPNode]) -> AIMPNode { element("properties", [:], list) }

    static func property(_ name: String, _ value: String) -> AIMPNode { element("property", ["name": name, "value": value]) }

    /// A `Bindings` property holding `links`.
    static func bindings(_ links: AIMPNode...) -> AIMPNode { element("property", ["name": "Bindings"], links) }
}

extension AIMPNode {
    /// This control or item with properties a script set, by dotted path
    /// (`Resources.ItemBackgroundColors.Playing`); a colour held in a nested `Value` is set there.
    func overriding(_ sets: [String: String]) -> AIMPNode {
        guard !sets.isEmpty else { return self }
        var list = children.first { $0.tag == "properties" } ?? .element("properties")
        for (path, value) in sets.sorted(by: { $0.key < $1.key }) {
            list = list.setting(path.split(separator: ".").map(String.init)[...], to: value)
        }
        return AIMPNode(tag: tag, attributes: attributes, children: [list] + children.filter { $0.tag != "properties" }, text: text)
    }

    private func setting(_ path: ArraySlice<String>, to value: String) -> AIMPNode {
        guard let first = path.first else {
            if named["Value"] != nil { return setting(["Value"], to: value) }
            var attributes = self.attributes
            attributes["value"] = value
            // A script's value is ARGB already (its setter converted a Delphi colour), so a flat colour
            // reader must not convert it again (`AIMPSkinColor.delphi(_:)`).
            attributes["argb"] = "True"
            return AIMPNode(tag: tag, attributes: attributes, children: children, text: text)
        }
        var children = self.children
        if let index = children.firstIndex(where: { $0.tag == "property" && $0["name"] == first }) {
            children[index] = children[index].setting(path.dropFirst(), to: value)
        } else {
            children.append(AIMPNode.element("property", ["name": first]).setting(path.dropFirst(), to: value))
        }
        // A script's `ID` re-points what the property's `link` named, which `reference` would read
        // first: Soot's all-in-one mode sets its tab column's `TabsOptions.Skin.ID` to the right-hand tabs.
        var attributes = self.attributes
        if first == "ID", path.count == 1 { attributes["link"] = nil }
        return AIMPNode(tag: tag, attributes: attributes, children: children, text: text)
    }
}

extension AIMPNode {
    /// AIMP 5's own conversion of an older skin: its main form an `<item class="Item">`, a schema no
    /// published skin uses (backlog row 124).
    var isAIMPConversion: Bool { tag == "item" && self["class"] == "Item" }
}
