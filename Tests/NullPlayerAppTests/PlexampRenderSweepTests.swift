import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import NullPlayer

/// P5's render sweep (`plexamp-skin-guide/reference/harness.md` § *The render sweep*): every corpus
/// skin drawn portrait (390×844) and landscape (844×390) at 2x with the fixture track, one PNG each,
/// into `PLEXAMP_RENDER_OUT` (default: a temporary folder, printed).
final class PlexampRenderSweepTests: XCTestCase {
    /// Pulled down past its top and held, a skin fills the gap with its backdrop (skins.md § `bleed`): black only where its
    /// top is. `PLEXAMP_PULL_OUT` writes the pictures.
    func testAPulledSkinLeavesNoBlackBar() throws {
        try PlexampFixture.ensureIcons()
        let env = ProcessInfo.processInfo.environment
        let only = env["PLEXAMP_RENDER_SKINS"].map { Set($0.split(separator: ",").map(String.init)) }
        let shaders = PlexampShaderRuntime(), pull: CGFloat = 100
        /// The share of the points in the top `height` that are all but black.
        func dark(_ image: CGImage, top height: Int) throws -> Double {
            let data = try XCTUnwrap(image.dataProvider?.data as Data?)
            var black = 0, all = 0
            for y in stride(from: 1, to: height, by: 3) {
                for x in stride(from: 1, to: image.width, by: 3) {
                    let at = y * image.bytesPerRow + x * 4
                    all += 1
                    if data[at] < 3, data[at + 1] < 3, data[at + 2] < 3 { black += 1 }
                }
            }
            return Double(black) / Double(all)
        }
        // Black at the top themselves, but for what stands there: a set's dark room, space, and a night sky.
        let blackAlready: Set<String> = ["trinitron", "odyssey", "vice-neon"]
        for url in try PlexampCorpus.skinURLs() where only?.contains(url.deletingPathExtension().lastPathComponent) ?? true {
            let name = url.deletingPathExtension().lastPathComponent
            if blackAlready.contains(name) { continue }
            let stage = PlexampSkinStage(skin: try PlexampSkin(url: url), shaders: shaders)
            PlexampFixture.apply(to: stage)
            for size in [CGSize(width: 390, height: 844), CGSize(width: 844, height: 390)] {
                func frame(_ pull: CGFloat) throws -> CGImage {
                    stage.pull = pull
                    for k in 0..<3 { PlexampFixture.advance(stage, frame: k); _ = stage.frame(window: size, pixelRatio: 1) }
                    return try XCTUnwrap(stage.frame(window: size, pixelRatio: 1))
                }
                let still = try dark(frame(0), top: Int(size.height / 4)), pulled = try frame(pull)
                XCTAssertLessThan(try dark(pulled, top: Int(pull * 0.7)), still + 0.3, "\(name) at \(size)")
                if let out = env["PLEXAMP_PULL_OUT"] {
                    try PlexampFixture.writePNG(pulled, to: URL(fileURLWithPath: out).appendingPathComponent("\(name)-\(Int(size.width)).png"))
                }
            }
        }
    }

    func testEveryCorpusSkinRenders() throws {
        // `PLEXAMP_RENDER_SKINS` (comma-separated names) limits the sweep; `PLEXAMP_RENDER_FRAMES` (2 by
        // default) draws that many frames a size, the clock moving a 60th each, so a feedback trail builds.
        let env = ProcessInfo.processInfo.environment
        let only = env["PLEXAMP_RENDER_SKINS"].map { Set($0.split(separator: ",").map(String.init)) }
        let frames = max(2, Int(env["PLEXAMP_RENDER_FRAMES"] ?? "") ?? 2)
        let urls = try PlexampCorpus.skinURLs().filter { only?.contains($0.deletingPathExtension().lastPathComponent) ?? true }
        let out = ProcessInfo.processInfo.environment["PLEXAMP_RENDER_OUT"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.temporaryDirectory.appendingPathComponent("PlexampRenderSweep")
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        try PlexampFixture.ensureIcons()
        let shaders = PlexampShaderRuntime()
        var failures: [String] = [], operations = 0
        let start = Date()
        for url in urls {
            let name = url.deletingPathExtension().lastPathComponent
            do {
                let skin = try PlexampSkin(url: url)
                let stage = PlexampSkinStage(skin: skin, shaders: shaders)
                PlexampFixture.apply(to: stage)
                for (label, size) in [("portrait", CGSize(width: 390, height: 844)), ("landscape", CGSize(width: 844, height: 390))] {
                    // The first frame publishes the `as` nodes' geometry the second reads.
                    for k in 0..<(frames - 1) {
                        PlexampFixture.advance(stage, frame: k)
                        _ = stage.frame(window: size, pixelRatio: 2)
                    }
                    PlexampFixture.advance(stage, frame: frames - 1)
                    guard let image = stage.frame(window: size, pixelRatio: 2) else {
                        failures.append("\(name) \(label): no frame"); continue
                    }
                    try PlexampFixture.writePNG(image, to: out.appendingPathComponent("\(name)-\(label).png"))
                    if PlexampFixture.isBlank(image) { failures.append("\(name) \(label): blank") }
                }
                // The skin's own queue: scrolled into under the player, and in its column beside a wide one.
                if skin.json["below"] != nil {
                    // `PLEXAMP_RENDER_SCROLL=400` stops the page partway instead of at its end.
                    stage.scroll = ProcessInfo.processInfo.environment["PLEXAMP_RENDER_SCROLL"].flatMap(Double.init).map { CGFloat($0) } ?? 10_000
                    _ = stage.frame(window: CGSize(width: 390, height: 844), pixelRatio: 2)
                    if let image = stage.frame(window: CGSize(width: 390, height: 844), pixelRatio: 2) {
                        try PlexampFixture.writePNG(image, to: out.appendingPathComponent("\(name)-queue.png"))
                    }
                    stage.scroll = 0
                    stage.machine.inputs["beside"] = .bool(true)
                    _ = stage.frame(window: CGSize(width: 1100, height: 700), pixelRatio: 2)
                    if let image = stage.frame(window: CGSize(width: 1100, height: 700), pixelRatio: 2) {
                        try PlexampFixture.writePNG(image, to: out.appendingPathComponent("\(name)-beside.png"))
                    }
                    stage.machine.inputs["beside"] = .bool(false)
                }
                operations = max(operations, stage.machine.mostOperations)
            } catch {
                failures.append("\(name): \(error)")
            }
        }
        for f in failures { print("PLEXAMP_RENDER_FAIL \(f)") }
        print("PLEXAMP_RENDER skins=\(urls.count) out=\(out.path) seconds=\(Int(Date().timeIntervalSince(start))) operations=\(operations) failures=\(failures.count)")
        XCTAssertLessThan(operations, PlexampLimits.operations / 2, "a skin comes near the limit that cuts a frame short")
        XCTAssert(failures.isEmpty, failures.joined(separator: "\n"))
    }
}
