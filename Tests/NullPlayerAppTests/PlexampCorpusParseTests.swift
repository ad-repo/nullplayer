import XCTest
@testable import NullPlayer

/// Every corpus skin's program, library, shaders, item programs and node expressions parse
/// (`plexamp-skin-guide/reference/harness.md` § *The corpus*). Skipped without the corpus.
final class PlexampCorpusParseTests: XCTestCase {
    func testEveryCorpusSourceParses() throws {
        let skins = try PlexampCorpus.skinJSONs()
        var failures: [String] = []
        var counted = 0
        for (name, json) in skins {
            var sources: [(String, String, Bool)] = []
            if let program = json["program"] as? String { sources.append(("program", program, true)) }
            if let library = json["library"] as? String { sources.append(("library", library, true)) }
            for (key, shader) in (json["shaders"] as? [String: Any]) ?? [:] {
                if let text = shader as? String { sources.append(("shader \(key)", text, true)) }
            }
            PlexampCorpus.walk(json) { key, value in
                guard let text = value as? String else { return }
                if ["particle", "glyphs", "warp"].contains(key) {
                    sources.append((key, text, true))
                } else if text.hasPrefix("="), !text.contains("$") {
                    sources.append((key, String(text.dropFirst()), false))
                }
            }
            for (label, source, isProgram) in sources {
                counted += 1
                do {
                    if isProgram { _ = try PlexampParser.program(source) } else { _ = try PlexampParser.expression(source) }
                } catch {
                    failures.append("\(name) \(label): \(error)")
                }
            }
        }
        print("PLEXAMP_PARSE skins=\(skins.count) sources=\(counted) failures=\(failures.count)")
        XCTAssert(failures.isEmpty, failures.prefix(20).joined(separator: "\n"))
    }
}

/// The corpus folder, as `reference/harness.md` documents it.
enum PlexampCorpus {
    static var folder: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/NullPlayer/PlexampSkins")
    }

    static func skinURLs() throws -> [URL] {
        guard FileManager.default.fileExists(atPath: folder.path) else { throw XCTSkip("no Plexamp corpus") }
        return try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { ["json", "plexampskin"].contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// The bare `skin.json` skins, read straight from disk (the bundles need the loader).
    static func skinJSONs() throws -> [(String, [String: Any])] {
        try skinURLs().filter { $0.pathExtension.lowercased() == "json" }.compactMap { url in
            let data = try Data(contentsOf: url)
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
            return (url.deletingPathExtension().lastPathComponent, json)
        }
    }

    static func walk(_ value: Any, _ visit: (String, Any) -> Void) {
        if let object = value as? [String: Any] {
            for (key, child) in object {
                if key == "program" || key == "shaders" || key == "library" { continue }
                visit(key, child)
                walk(child, visit)
            }
        } else if let list = value as? [Any] {
            for child in list { walk(child, visit) }
        }
    }
}
