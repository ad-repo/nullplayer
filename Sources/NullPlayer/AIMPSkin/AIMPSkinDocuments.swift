import Foundation

/// A skin's documents as one load reads them: each parsed when asked for, and what does not read
/// kept as a finding, so every reader of the load (`AIMPSkinLoader`, `AIMPSkinDockSites`) reports
/// failures one way. A document that is missing is nil without a finding; one that is there and
/// does not read is nil with one. Whether that is fatal is the caller's to say (`throwing`).
/// A document is parsed once, whoever asks: a form a dock site and the schema both name, or one that
/// does not read, is read (and reported) the first time only.
/// Each document read is charged to the load's inflation budget (`inflated`, which the pictures and
/// scripts share) from the size its container declares, before it is inflated; one past the budget
/// is not read, and fails the load (`checkBudget`).
final class AIMPSkinDocuments {
    let archive: AIMPSkinArchive
    private(set) var findings: [AIMPSkinFinding] = []
    /// What the load has inflated so far, counted from the sizes the container declares
    /// (`AIMPSkinPolicy.loadInflatedBytes`): the documents read, the pictures and the scripts.
    var inflated = 0
    /// The XML nodes the load has read so far (`AIMPSkinPolicy.loadXMLNodes`): the documents and the scripts.
    var nodes = 0
    /// The document that took the load past its budget, which the loader throws (`checkBudget`).
    private var spent: AIMPSkinFinding?
    /// Each tree `node` has read, by entry name. One that did not read is in `failures` instead.
    private var parsed: [String: AIMPNode] = [:]
    /// Why each entry that did not read failed, by entry name: what `node` answers nil for, and `throwing` throws.
    private var failures: [String: AIMPSkinFinding] = [:]

    /// The budgets `inflated` and `nodes` are held to: the policy's, smaller in a test.
    private let limit: Int
    private let nodeLimit: Int

    init(_ archive: AIMPSkinArchive, limit: Int = AIMPSkinPolicy.loadInflatedBytes, nodeLimit: Int = AIMPSkinPolicy.loadXMLNodes) {
        self.archive = archive
        // Opening the archive already inflated its body, `main.ini` and preview: the budget starts there.
        inflated = archive.opened
        self.limit = limit
        self.nodeLimit = nodeLimit
    }

    /// `name`'s tree; nil when the skin has no such entry or it does not read (a finding).
    func node(_ name: String) -> AIMPNode? {
        guard let entry = archive.entry(name) else { return nil }
        if let known = parsed[entry.name] { return known }
        // Read and failed before: its failure stands, and the entry is not read (or reported) again.
        guard failures[entry.name] == nil else { return nil }
        let node = reading(entry.name) { try charged(AIMPNode.parse(try payload(entry), name: entry.name)) }
        if let node { parsed[entry.name] = node }
        return node
    }

    /// The `<item>`s of a document with no root element (AIMP 2's `MainLayout.xml`: siblings),
    /// read inside one.
    func items(_ name: String) -> [AIMPNode]? {
        guard let entry = archive.entry(name) else { return nil }
        return reading(entry.name) {
            var text = String(decoding: try payload(entry), as: UTF8.self)
            // Only a leading declaration goes (after a byte-order mark): a `?>` later is the document's.
            let start = text.drop { $0 == "\u{FEFF}" || $0.isWhitespace }
            if start.prefix(5).lowercased() == "<?xml", let declaration = start.range(of: "?>") { text = String(start[declaration.upperBound...]) }
            return try charged(AIMPNode.parse(Data("<layout>\(text)</layout>".utf8), name: entry.name)).children("item")
        }
    }

    /// `name`'s tree, or the reason there is none, thrown: the finding its parse left, else
    /// `missing`'s. For a document the skin cannot do without (its main form).
    func throwing<T>(_ name: String, missing: String, _ read: (String) -> T?) throws -> T {
        if let found = read(name) { return found }
        // The entry did not read: its failure, kept when it was read (`reading`); else it is missing.
        throw archive.entry(name).flatMap { failures[$0.name] } ?? AIMPSkinFinding(.noMainForm, missing)
    }

    /// `entry`'s bytes, charged to the load (`charge`) before they are inflated: every document a load
    /// reads goes through here, its forms and its `.lng` files (`AIMPSkinLanguage.strings(in:preferred:)`) alike.
    func payload(_ entry: AIMPSkinArchive.Entry) throws -> Data {
        try charge(entry)
        return try archive.payload(entry)
    }

    /// Charges `entry`'s declared size to the load before it is inflated: past the budget it is not
    /// read, and the load fails once its reader is done (`checkBudget`).
    private func charge(_ entry: AIMPSkinArchive.Entry) throws {
        inflated += entry.declaredSize
        guard inflated <= limit else {
            let finding = AIMPSkinFinding(.inflatedTooLarge, "The documents, pictures and scripts inflate past \(limit) bytes.")
            spent = spent ?? finding
            throw finding
        }
    }

    /// `node`, its nodes charged to the load (`charge(nodes:to:)`): past the limit it is not kept,
    /// and the load fails once its reader is done (`checkBudget`).
    private func charged(_ node: AIMPNode) throws -> AIMPNode {
        do {
            try Self.charge(nodes: node.nodeCount, to: &nodes, limit: nodeLimit)
        } catch let finding as AIMPSkinFinding {
            spent = spent ?? finding
            throw finding
        }
        return node
    }

    /// Adds `count` to a load's node total `nodes`, throwing AM0013 past `limit`.
    static func charge(nodes count: Int, to nodes: inout Int, limit: Int = AIMPSkinPolicy.loadXMLNodes) throws {
        nodes += count
        guard nodes <= limit else {
            throw AIMPSkinFinding(.tooManyNodes, "The documents and scripts hold more than \(limit) XML nodes.")
        }
    }

    /// Charges one more walk of `node` by the layout reader: a frame a dock site names is walked again
    /// for each such site (`AIMPSkinAIMP3.Shape`), so its nodes count to the load's total each time, as a read does.
    func rewalked(_ node: AIMPNode) { _ = try? charged(node) }

    /// Throws the finding of a document read past the load's budget, if one was.
    func checkBudget() throws {
        if let spent { throw spent }
    }

    /// A warning found reading something else (a picture that does not read).
    func record(_ finding: AIMPSkinFinding) { findings.append(finding) }

    /// `body`'s result, or nil with its failure kept as a finding.
    func reading<T>(_ name: String, _ body: () throws -> T) -> T? {
        do {
            return try body()
        } catch {
            let finding = error as? AIMPSkinFinding ?? AIMPSkinFinding(.entryUnreadable, "\(name): \(error)")
            failures[name] = finding
            record(finding)
        }
        return nil
    }
}
