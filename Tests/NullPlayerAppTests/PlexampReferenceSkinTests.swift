import AppKit
import XCTest
@testable import NullPlayer

/// The reference skins, written from the published spec (`plexamp-skin-guide/reference/harness.md` § *The reference
/// skins*): `l<level>-<area>.json` beside the probes, drawn here as Plexamp is asked to draw them. No corpus needed.
@MainActor
final class PlexampReferenceSkinTests: XCTestCase {
    /// Cells the engine is known to get wrong, each with its row in `tasks/PLEXAMP_TASKS.md`. `compat.py qualify` reads
    /// the level from each key's `l<level>-` prefix.
    private let known: [String: String] = [:]

    private static let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("../../skills/plexamp-skin-guide/scripts/probes").standardized
    private static let cell = [0xd8, 0xd8, 0xd8]
    /// The points the cell name takes at the top of a cell, and the colour distance and points that count as ink.
    private static let nameHeight: CGFloat = 17.5, inkDistance = 24, tolerance = 1.3
    /// The pixels to each of the skin's points in that window.
    private static let ratio: CGFloat = 1.6

    private func skins() throws -> [URL] {
        let all = try FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil)
        let skins = all.filter { $0.lastPathComponent.range(of: #"^l\d+-.*\.json$"#, options: .regularExpression) != nil }
        XCTAssertFalse(skins.isEmpty, "no reference skins in \(Self.folder.path)")
        return skins.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// The skin after three frames (the `as` nodes' geometry is read a frame late) and a second, by when what fades in has, and its cells: the root's children.
    private func draw(_ url: URL, _ size: CGSize, pixelRatio: CGFloat = 1, zoom: Double = 1) throws -> (NSBitmapImageRep, [(name: String, frame: CGRect, checks: Bool)]) {
        var package = try PlexampSkinLoader.load(url)
        package.root = Self.folder   // a bare skin.json has no files of its own; these have `pictures`
        let skin = try PlexampSkin(package: package)
        let stage = PlexampSkinStage(skin: skin, shaders: PlexampShaderRuntime(live: false))
        PlexampFixture.apply(to: stage)
        stage.zoom = zoom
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
        for k in [0, 1, 2, 60] {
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
                    let isBlank = Self.plexampInk[skin]?[cell.name]?.isEmpty == true
                    XCTAssert(good != isBlank, "\(name) at \(Int(size.width))x\(Int(size.height))")
                }
            }
        }
    }

    /// What is drawn in a cell lies where Plexamp draws it, to a point. `PLEXAMP_ORACLE_INK=<folder of captures at 960x640>`
    /// prints the tables below as those captures have them, and `PLEXAMP_RENDER_OUT=<folder>` keeps ours.
    func testNodesAreWherePlexampDrawsThem() throws {
        try PlexampFixture.ensureIcons()
        for (skin, table) in Self.plexampInk.sorted(by: { $0.key < $1.key }) {
            // A 960x640 window is 1200x800 of the skin's points; a capture has two pixels to each of the window's.
            let (rep, cells) = try draw(Self.folder.appendingPathComponent(skin + ".json"), CGSize(width: 960, height: 640), pixelRatio: 2, zoom: 0.8)
            if let out = ProcessInfo.processInfo.environment["PLEXAMP_RENDER_OUT"] {
                try PlexampFixture.writePNG(try XCTUnwrap(rep.cgImage), to: URL(fileURLWithPath: out).appendingPathComponent(skin + "@960x640.png"))
            }
            if let folder = ProcessInfo.processInfo.environment["PLEXAMP_ORACLE_INK"] {
                let capture = try XCTUnwrap(NSBitmapImageRep(data: Data(contentsOf: URL(fileURLWithPath: folder).appendingPathComponent(skin + "@960x640.png"))))
                XCTAssertEqual([capture.pixelsWide, capture.pixelsHigh], [rep.pixelsWide, rep.pixelsHigh])
                for cell in cells { print("INK \(skin) \"\(cell.name)\": \(ink(capture, cell.frame)),") }
            }
            XCTAssertEqual(Set(table.keys).subtracting(cells.map(\.name)), [])
            for cell in cells {
                guard let theirs = table[cell.name] else { continue }
                let ours = ink(rep, cell.frame), name = "\(skin) \(cell.name)"
                let good = ours.count == theirs.count && zip(ours, theirs).allSatisfy { abs($0 - $1) <= Self.tolerance }
                if let row = known[name] { XCTAssertFalse(good, "\(name) passes now: take it out of `known`, and close \(row) if it was the last") }
                else { XCTAssert(good, "\(name): \(ours), in Plexamp \(theirs)") }
            }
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

    /// Plexamp 5.0.2 and 5.1.0-beta.6, 2026-12-31 and 2027-01-01. Not the cells that show the track, its rating or the volume.
    private static let plexampInk: [String: [String: [Double]]] = ["l35-nodes": [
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
    ], "l35-fixes": [
        "text_regular": [25.6, 42.5, 80.6, 61.9],
        "text_400": [25.6, 42.5, 80.6, 61.9], "button_bare": [], "text_500": [25.6, 42.5, 80.6, 61.9],
        "text_lineHeight": [25.6, 42.5, 80.6, 61.9],
        "text_two_lines": [25.6, 30.0, 80.6, 73.8],
        "text_short_box": [25.6, 18.1, 80.6, 37.5],
        "text_own_height": [25.6, 24.4, 80.6, 43.8],
        "text_serif": [24.4, 41.9, 62.5, 61.2],
        "text_display": [26.2, 43.1, 71.2, 62.5],
        "mono_12": [25.6, 45.0, 56.2, 56.2],
        "mono_18_own": [30.6, 23.1, 76.9, 38.8],
        "mono_bold": [25.6, 43.1, 71.9, 58.8],
        "fallback_serif": [25.6, 41.2, 78.8, 57.5],
        "fallback_mono": [28.1, 41.2, 61.9, 57.5],
        "fallback_sans": [25.6, 41.2, 78.1, 57.5],
        "stroke_square": [21.9, 17.5, 88.1, 83.1],
        "stroke_only": [21.9, 17.5, 88.1, 83.1],
        "stroke_clip": [21.9, 17.5, 88.1, 83.1],
        "shadow_plain": [33.1, 31.9, 76.9, 76.2],
        "shadow_hard": [42.5, 33.8, 83.1, 74.4],
        "shadow_scaled": [39.4, 33.1, 81.9, 75.6],
        "trim_fill": [40.0, 41.9, 80.0, 72.5],
        "trim_from_start": [53.1, 23.1, 81.9, 50.6],
        "trim_past": [28.1, 23.1, 56.9, 50.6],
        "button_size": [29.4, 20.0, 80.6, 80.0],
        "button_wide": [41.9, 20.0, 68.1, 50.0],
        "spinner_size": [40.6, 23.1, 69.4, 49.4],
        "spinner_style": [28.8, 28.1, 81.2, 76.2],
        "spinner_wide": [41.2, 23.8, 68.8, 48.8],
    ], "l35-prose": [
        "cursor": [25.0, 23.8, 85.0, 83.8], "fixed": [25.0, 23.8, 85.0, 83.8], "swipe": [25.0, 23.8, 85.0, 83.8],
        "appear": [25.0, 23.8, 85.0, 83.8], "spill": [25.0, 23.8, 85.0, 83.8], "baselineGrid": [25.0, 30.6, 46.3, 75.6],
        "step": [25.0, 30.6, 41.3, 70.6], "images": [25.0, 23.8, 85.0, 83.8], "swiped": [25.0, 23.8, 85.0, 63.8], "unmet": [25.0, 23.8, 85.0, 83.8],
    ]]
}
