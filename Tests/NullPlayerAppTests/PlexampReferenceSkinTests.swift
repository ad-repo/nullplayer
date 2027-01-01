import AppKit
import XCTest
@testable import NullPlayer

/// The reference skins, written from the published spec (`plexamp-skin-guide/reference/harness.md` § *The reference
/// skins*): `l<level>-<area>.json` beside the probes, drawn here as Plexamp is asked to draw them. No corpus needed.
@MainActor
final class PlexampReferenceSkinTests: XCTestCase {
    /// Cells the engine is known to get wrong, each with its row in `tasks/PLEXAMP_TASKS.md`. `compat.py qualify` reads
    /// the level from each key's `l<level>-` prefix.
    private let known = [
        "l35-nodes path_trim": "P55", "l35-nodes text": "P56", "l35-nodes text_mono": "P56",
        "l35-nodes text_format": "P56", "l35-nodes button": "P57", "l35-nodes spinner": "P57",
        "l35-nodes radius_stroke": "P58",
    ]

    private static let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("../../skills/plexamp-skin-guide/scripts/probes").standardized
    private static let cell = [0xd8, 0xd8, 0xd8]
    /// The points the cell name takes at the top of a cell, and the colour distance and points that count as ink.
    private static let nameHeight: CGFloat = 17.5, inkDistance = 24, tolerance = 1.3
    /// The pixels to each point of the window the cells are drawn at.
    private static let ratio: CGFloat = 1.6

    private func skins() throws -> [URL] {
        let all = try FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil)
        let skins = all.filter { $0.lastPathComponent.range(of: #"^l\d+-.*\.json$"#, options: .regularExpression) != nil }
        XCTAssertFalse(skins.isEmpty, "no reference skins in \(Self.folder.path)")
        return skins.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// The skin after three frames (the `as` nodes' geometry is read a frame late), and its cells: the root's children.
    private func draw(_ url: URL, _ size: CGSize, pixelRatio: CGFloat = 1) throws -> (NSBitmapImageRep, [(name: String, frame: CGRect, checks: Bool)]) {
        let skin = try PlexampSkin(url: url)
        let stage = PlexampSkinStage(skin: skin, shaders: PlexampShaderRuntime(live: false))
        PlexampFixture.apply(to: stage)
        let words = try XCTUnwrap(PlexampLyrics(Lyrics.parse("[00:40.00]Lights along the shore\n[00:46.00]<00:46.00>Every <00:47.00>street <00:48.50>is silver\n[00:52.00]And the rain"), duration: 214))
        PlexampSkinLyrics.show(PlexampLyricsMoment(words, at: 48), at: 48, isShown: true, stage.machine, &stage.content)
        stage.content.hasLibrary = true
        for (name, request) in skin.lists where request.when == nil && request.by != ["picked"] {
            let isTag = request.of.contains("genres")
            stage.content.lists[name] = PlexampLibraryList(state: .ready, entries: (0..<9).map {
                .init(kind: isTag ? 4 : 2, title: "Album \($0)", artist: isTag ? "" : "Artist", album: isTag ? "" : "Album \($0)", year: 1990 + $0)
            }, current: 2)
        }
        var image: CGImage?
        for k in 0..<3 {
            PlexampFixture.advance(stage, frame: k)
            image = stage.frame(window: size, pixelRatio: pixelRatio)
        }
        // A skin the reference skins are written for publishes its nodes: without them nothing is drawn, which is a failure.
        guard case .record(let nodes)? = stage.machine.externals["nodes"] else {
            throw NSError(domain: "PlexampReferenceSkinTests", code: 1, userInfo: [NSLocalizedDescriptionKey: "no published nodes in \(url.lastPathComponent)"])
        }
        let children = (skin.json["root"] as? [String: Any])?["children"] as? [[String: Any]] ?? []
        var cells: [(name: String, frame: CGRect, checks: Bool)] = []
        for child in children {
            guard let name = child["as"] as? String else { XCTFail("a child of \(url.lastPathComponent)'s root has no `as`"); continue }
            if name.hasPrefix("f_") { continue }
            guard case .record(let node)? = nodes[name] else { XCTFail("\(name) has no published node"); continue }
            guard let rect = node["rect"]?.components(4) else { XCTFail("\(name) has no published rect"); continue }
            cells.append((name, CGRect(x: rect[0], y: rect[1], width: rect[2], height: rect[3]),
                          (child["fill"] as? String)?.hasPrefix("=t_") ?? false))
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
                    PlexampFixture.forEachExpression(node) { label, source in
                        do { _ = try PlexampSkinProgram.compileExpression(source, machine: skin.machine) } catch {
                            XCTFail("\(url.lastPathComponent) \(node.type).\(label): \(source): \(error)")
                        }
                    }
                }
            }
        }
    }

    /// Each cell is drawn: a checking cell is green, any other has something under its name; where it lies is the next test's.
    func testEveryCellIsDrawn() throws {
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
                    XCTAssert(good, "\(name) at \(Int(size.width))x\(Int(size.height))")
                }
            }
        }
    }

    /// What is drawn in a cell lies where Plexamp draws it, to a point. `PLEXAMP_ORACLE_INK=<capture of l35-nodes at
    /// 960x640>` prints the table below as that capture has it.
    func testNodesAreWherePlexampDrawsThem() throws {
        try PlexampFixture.ensureIcons()
        // Plexamp draws a 960x640 window as 1200x800 of the skin's points; its capture has two pixels to each of its own.
        let (rep, cells) = try draw(Self.folder.appendingPathComponent("l35-nodes.json"), CGSize(width: 1200, height: 800), pixelRatio: Self.ratio)
        if let path = ProcessInfo.processInfo.environment["PLEXAMP_ORACLE_INK"] {
            let capture = try XCTUnwrap(NSBitmapImageRep(data: Data(contentsOf: URL(fileURLWithPath: path))))
            XCTAssertEqual([capture.pixelsWide, capture.pixelsHigh], [rep.pixelsWide, rep.pixelsHigh])
            for cell in cells { print("INK \"\(cell.name)\": \(ink(capture, cell.frame)),") }
        }
        XCTAssertEqual(Set(Self.plexampInk.keys).subtracting(cells.map(\.name)), [])
        for cell in cells {
            guard let theirs = Self.plexampInk[cell.name] else { continue }
            let ours = ink(rep, cell.frame), name = "l35-nodes \(cell.name)"
            let good = ours.count == 4 && zip(ours, theirs).allSatisfy { abs($0 - $1) <= Self.tolerance }
            if let row = known[name] { XCTAssertFalse(good, "\(name) passes now: take it out of `known`, and close \(row) if it was the last") }
            else { XCTAssert(good, "\(name): \(ours), in Plexamp \(theirs)") }
        }
    }

    /// The left, top, right and bottom of what is drawn under a cell's name, in the skin's points from the cell's corner.
    private func ink(_ rep: NSBitmapImageRep, _ cell: CGRect) -> [Double] {
        let k = Self.ratio, left = Int((cell.minX * k).rounded()), top = Int((cell.minY * k).rounded())
        var xs: [Int] = [], ys: [Int] = []
        for y in Int(Self.nameHeight * k)..<Int(cell.height * k) - 2 {
            for x in 2..<Int(cell.width * k) - 2
            where zip(pixel(rep, CGFloat(left + x), CGFloat(top + y)), Self.cell).contains(where: { abs($0 - $1) > Self.inkDistance }) {
                xs.append(x); ys.append(y)
            }
        }
        guard let x0 = xs.min(), let y0 = ys.min(), let x1 = xs.max(), let y1 = ys.max() else { return [] }
        return [x0, y0, x1 + 1, y1 + 1].map { (Double($0) / Double(k) * 10).rounded() / 10 }
    }

    /// Plexamp 5.0.2 and 5.1.0-beta.6, 2026-12-31. Not the cells that show the track, its rating or the volume,
    /// nor `shadow`: its box is off (P58), which the bounds of box and shadow together don't show.
    private static let plexampInk: [String: [Double]] = [
        "box": [25.0, 20.0, 85.0, 80.0], "radius_stroke": [22.5, 17.5, 87.5, 82.5], "opacity": [25.0, 20.0, 85.0, 80.0],
        "rotate": [29.4, 24.4, 80.6, 75.6], "translate": [50.0, 28.8, 80.0, 59.4], "rotateY": [30.6, 17.5, 75.0, 83.8],
        "blur": [33.8, 28.8, 76.3, 71.3], "clip": [25.0, 20.0, 85.0, 80.0],
        "multiply": [25.0, 20.0, 95.0, 90.0], "screen": [25.0, 20.0, 95.0, 90.0], "difference": [25.0, 20.0, 95.0, 90.0],
        "backdropBlur": [25.0, 20.0, 60.6, 80.0], "text": [25.0, 42.5, 81.9, 61.9], "text_mono": [25.6, 43.1, 71.9, 58.8],
        "text_format": [25.6, 45.6, 78.1, 55.0], "icon": [29.4, 20.0, 80.6, 80.0], "path_fill": [30.0, 25.0, 80.0, 72.5],
        "path_trim": [38.1, 40.0, 81.9, 74.4], "shader_uniform": [25.0, 20.0, 85.0, 80.0], "shader_data": [25.0, 20.0, 85.0, 80.0],
        "post": [25.0, 20.0, 85.0, 80.0], "feedback": [25.0, 20.0, 55.0, 50.0], "particles_circle": [25.6, 20.6, 84.4, 79.4],
        "particles_line": [30.0, 23.8, 80.0, 76.3], "button": [28.8, 20.0, 81.3, 80.0], "spinner": [28.1, 28.1, 81.9, 76.9],
        "dial": [25.0, 20.0, 85.0, 80.0], "repeat": [25.0, 20.0, 85.0, 73.8],
    ]
}
