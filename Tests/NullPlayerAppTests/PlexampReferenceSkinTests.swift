import AppKit
import XCTest
@testable import NullPlayer

/// The reference skins, written from the published spec (`plexamp-skin-guide/reference/harness.md` § *The reference
/// skins*): `l<level>-<area>.json` beside the probes, drawn here as Plexamp is asked to draw them. No corpus needed.
@MainActor
final class PlexampReferenceSkinTests: XCTestCase {
    /// Cells the engine is known to get wrong, each with its row in `tasks/PLEXAMP_TASKS.md`.
    private let known: [String: String] = [:]

    private static let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("../../skills/plexamp-skin-guide/scripts/probes").standardized
    private static let ground = [0x80, 0x80, 0x80], cell = [0xd8, 0xd8, 0xd8]

    private func skins() throws -> [URL] {
        let all = try FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil)
        let skins = all.filter { $0.lastPathComponent.range(of: #"^l\d+-.*\.json$"#, options: .regularExpression) != nil }
        XCTAssertFalse(skins.isEmpty, "no reference skins in \(Self.folder.path)")
        return skins.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// The skin after three frames (the `as` nodes' geometry is read a frame late), and its cells: the root's children.
    private func draw(_ url: URL, _ size: CGSize) throws -> (NSBitmapImageRep, [(name: String, frame: CGRect, checks: Bool)]) {
        let skin = try PlexampSkin(url: url)
        let stage = PlexampSkinStage(skin: skin, shaders: PlexampShaderRuntime(live: false))
        PlexampFixture.apply(to: stage)
        var image: CGImage?
        for k in 0..<3 {
            PlexampFixture.advance(stage, frame: k)
            image = stage.frame(window: size, pixelRatio: 1)
        }
        guard case .record(let nodes)? = stage.machine.externals["nodes"] else { throw XCTSkip("no published nodes") }
        let children = (skin.json["root"] as? [String: Any])?["children"] as? [[String: Any]] ?? []
        let cells = children.compactMap { child -> (name: String, frame: CGRect, checks: Bool)? in
            guard let name = child["as"] as? String, !name.hasPrefix("f_"), case .record(let node)? = nodes[name],
                  let rect = node["rect"]?.components(4) else { return nil }
            return (name, CGRect(x: rect[0], y: rect[1], width: rect[2], height: rect[3]),
                    (child["fill"] as? String)?.hasPrefix("=t_") ?? false)
        }
        return (NSBitmapImageRep(cgImage: try XCTUnwrap(image)), cells)
    }

    private func pixel(_ rep: NSBitmapImageRep, _ x: CGFloat, _ y: CGFloat) -> [Int] {
        guard let data = rep.bitmapData, x >= 0, y >= 0, Int(x) < rep.pixelsWide, Int(y) < rep.pixelsHigh else { return [] }
        let at = Int(y) * rep.bytesPerRow + Int(x) * rep.bitsPerPixel / 8
        return rep.bitmapFormat.contains(.thirtyTwoBitLittleEndian) ? [2, 1, 0].map { Int(data[at + $0]) } : [0, 1, 2].map { Int(data[at + $0]) }
    }

    func testEveryExpressionCompiles() throws {
        for url in try skins() {
            let skin = try PlexampSkin(url: url)
            for landscape in [false, true] {
                try skin.tree(PlexampTreeVariant(landscape: landscape)).root.visit { node in
                    PlexampCorpusLoadTests.forEachExpression(node) { label, source in
                        do { _ = try PlexampSkinProgram.compileExpression(source, machine: skin.machine) } catch {
                            XCTFail("\(url.lastPathComponent) \(node.type).\(label): \(source): \(error)")
                        }
                    }
                }
            }
        }
    }

    /// A checking cell is green; any other has something drawn in it.
    func testEveryCellIsAsTheSpecSays() throws {
        try PlexampFixture.ensureIcons()
        for url in try skins() {
            let skin = url.deletingPathExtension().lastPathComponent
            for size in [CGSize(width: 700, height: 1200), CGSize(width: 1500, height: 900)] {
                let (rep, cells) = try draw(url, size)
                XCTAssertFalse(cells.isEmpty, skin)
                for cell in cells {
                    let name = "\(skin) \(cell.name)", f = cell.frame
                    guard f.maxX <= size.width, f.maxY <= size.height else { XCTFail("\(name) is off the window"); continue }
                    let good: Bool
                    if cell.checks {
                        good = pixel(rep, f.minX + 2, f.minY + 2) == [0, 255, 0]
                    } else {
                        // Under its name, which every cell has.
                        good = stride(from: f.minY + 22, to: f.maxY, by: 1).contains { y in
                            stride(from: f.minX, to: f.maxX, by: 1).contains { x in
                                zip(pixel(rep, x, y), Self.cell).contains { abs($0 - $1) > 8 }
                            }
                        }
                    }
                    if let row = known[name] { XCTAssertFalse(good, "\(name) passes now: close \(row) and take it out of `known`") }
                    else { XCTAssert(good, "\(name) at \(Int(size.width))x\(Int(size.height))") }
                }
            }
        }
    }
}
