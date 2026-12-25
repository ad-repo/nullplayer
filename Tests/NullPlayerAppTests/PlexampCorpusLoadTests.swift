import XCTest
@testable import NullPlayer

/// The Phase 1 load gate (P1, P2): every corpus skin, bundles included, loads, expands portrait and
/// landscape, and every node expression in both trees compiles against its machine.
final class PlexampCorpusLoadTests: XCTestCase {
    func testEveryCorpusSkinLoadsAndItsExpressionsCompile() throws {
        let urls = try PlexampCorpus.skinURLs()
        var failures: [String] = []
        var expressions = 0, nodes = 0
        for url in urls {
            let name = url.lastPathComponent
            do {
                let skin = try PlexampSkin(url: url)
                for landscape in [false, true] {
                    let tree = try skin.tree(PlexampTreeVariant(landscape: landscape))
                    for top in [tree.root] + (tree.below.map { [$0] } ?? []) {
                        top.visit { node in
                            nodes += 1
                            Self.forEachExpression(node) { label, source in
                                expressions += 1
                                do {
                                    _ = try PlexampSkinProgram.compileExpression(source, machine: skin.machine)
                                } catch {
                                    failures.append("\(name) \(node.type).\(label): \(error) — \(source.prefix(80))")
                                }
                            }
                        }
                    }
                }
            } catch {
                failures.append("\(name): \(error)")
            }
        }
        for f in failures { print("PLEXAMP_FAIL \(f)") }
        print("PLEXAMP_LOAD skins=\(urls.count) nodes=\(nodes) expressions=\(expressions) failures=\(failures.count)")
        XCTAssert(failures.isEmpty, failures.prefix(30).joined(separator: "\n"))
    }

    /// Each `"=…"` among a node's properties and blocks, each runtime `when`, and each `{=…}` in a text.
    static func forEachExpression(_ node: PlexampNode, _ body: (String, String) -> Void) {
        func walk(_ label: String, _ value: Any) {
            switch value {
            case let s as String:
                if s.hasPrefix("=") { body(label, String(s.dropFirst())) }
                if label.hasSuffix("text") { for e in PlexampTemplate.expressions(in: s) { body(label, e) } }
            case let d as [String: Any]:
                for (k, v) in d where !["particle", "glyphs", "warp"].contains(k) { walk(label + "." + k, v) }
            case let a as [Any]:
                for v in a { walk(label, v) }
            default:
                break
            }
        }
        for (k, v) in node.properties where !["particle", "glyphs", "warp"].contains(k) { walk(k, v) }
        for (k, v) in node.blocks { walk(k, v) }
        for w in node.when { body("when", PlexampTemplate.whenExpression(w)) }
    }
}
