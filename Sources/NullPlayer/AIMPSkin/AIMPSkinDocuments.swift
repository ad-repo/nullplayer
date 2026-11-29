import Foundation

/// A skin's documents as one load reads them: each parsed when asked for, and what does not read
/// kept as a finding, so every reader of the load (`AIMPSkinLoader`, `AIMPSkinDockSites`) reports
/// failures one way. A document that is missing is nil without a finding; one that is there and
/// does not read is nil with one. Whether that is fatal is the caller's to say (`throwing`).
/// A document is parsed once, whoever asks: a form a dock site and the schema both name, or one that
/// does not read, is read (and reported) the first time only.
final class AIMPSkinDocuments {
    let archive: AIMPSkinArchive
    private(set) var findings: [AIMPSkinFinding] = []
    /// Each tree `node` has read, by entry name; nil where it did not read.
    private var parsed: [String: AIMPNode?] = [:]
    /// Why each entry that did not read failed, by entry name: what `throwing` throws for it.
    private var failures: [String: AIMPSkinFinding] = [:]

    init(_ archive: AIMPSkinArchive) {
        self.archive = archive
    }

    /// `name`'s tree; nil when the skin has no such entry or it does not read (a finding).
    func node(_ name: String) -> AIMPNode? {
        guard let entry = archive.entry(name) else { return nil }
        if let known = parsed[entry.name] { return known }
        let node = reading(entry.name) { try AIMPNode.parse(try archive.payload(entry), name: entry.name) }
        parsed[entry.name] = .some(node)
        return node
    }

    /// The `<item>`s of a document with no root element (AIMP 2's `MainLayout.xml`: siblings),
    /// read inside one.
    func items(_ name: String) -> [AIMPNode]? {
        guard let entry = archive.entry(name) else { return nil }
        return reading(entry.name) {
            var text = String(decoding: try archive.payload(entry), as: UTF8.self)
            // Only a leading declaration goes (after a byte-order mark): a `?>` later is the document's.
            let start = text.drop { $0 == "\u{FEFF}" || $0.isWhitespace }
            if start.prefix(5).lowercased() == "<?xml", let declaration = start.range(of: "?>") { text = String(start[declaration.upperBound...]) }
            return try AIMPNode.parse(Data("<layout>\(text)</layout>".utf8), name: entry.name).children("item")
        }
    }

    /// `name`'s tree, or the reason there is none, thrown: the finding its parse left, else
    /// `missing`'s. For a document the skin cannot do without (its main form).
    func throwing<T>(_ name: String, missing: String, _ read: (String) -> T?) throws -> T {
        let before = findings.count
        if let found = read(name) { return found }
        if findings.count > before { throw findings.removeLast() }
        // Read and reported before (`node` reads each entry once): its failure, kept.
        throw archive.entry(name).flatMap { failures[$0.name] } ?? AIMPSkinFinding(.noMainForm, missing)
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
