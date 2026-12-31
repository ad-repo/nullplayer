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
        // Black at the top themselves, but for what stands there: a set's dark room, and space.
        let blackAlready: Set<String> = ["trinitron", "odyssey"]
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

/// The track, cover and queue every sweep frame shows, so two sweeps differ only by the engine.
enum PlexampFixture {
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

    static func ensureIcons() throws {
        let url = PlexampIcons.cacheURL
        guard !FileManager.default.fileExists(atPath: url.path) else { return }
        let data = try Data(contentsOf: PlexampIcons.source)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url)
    }

    /// A cover drawn here: a dusk sky, a sun and hills, so palettes and art nodes have colour to work with.
    static let cover: CGImage = {
        let n = 600
        let ctx = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let sky = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [
            CGColor(srgbRed: 0.98, green: 0.62, blue: 0.32, alpha: 1), CGColor(srgbRed: 0.42, green: 0.22, blue: 0.55, alpha: 1),
        ] as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(sky, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: CGFloat(n)), options: [])
        ctx.setFillColor(CGColor(srgbRed: 1, green: 0.9, blue: 0.55, alpha: 1))
        ctx.fillEllipse(in: CGRect(x: 360, y: 300, width: 150, height: 150))
        ctx.setFillColor(CGColor(srgbRed: 0.12, green: 0.24, blue: 0.3, alpha: 1))
        ctx.move(to: CGPoint(x: 0, y: 0)); ctx.addLine(to: CGPoint(x: 0, y: 220)); ctx.addCurve(to: CGPoint(x: 600, y: 160),
            control1: CGPoint(x: 200, y: 360), control2: CGPoint(x: 380, y: 60)); ctx.addLine(to: CGPoint(x: 600, y: 0)); ctx.fillPath()
        return ctx.makeImage()!
    }()

    static func apply(to stage: PlexampSkinStage) {
        var content = PlexampSkinContent()
        content.cover = cover
        let titles = ["Harbour Lights", "Glass Arcade", "Slow Weather", "Northern Line", "Paper Moons", "Low Sun", "Static Bloom", "Night Ferry"]
        content.queue = titles.enumerated().map { i, t in
            .init(title: t, artist: i % 2 == 0 ? "The Tidewater Band" : "Mira Sol", album: "Coastline", duration: Double(180 + i * 17),
                  rating: i == 2 ? 8 : -1, albumID: 1, artistID: Double(i % 2 + 1), cover: cover)
        }
        content.current = 2
        let position = 48.0, duration = 214.0
        content.fields = ["title": "Slow Weather", "artist": "The Tidewater Band", "album": "Coastline", "albumYear": "Coastline (2019)",
                          "year": "2019", "time": "0:48", "end": "-2:46", "duration": "3:34", "remaining": "-2:46",
                          "format": "FLAC 44.1 / 16", "codec": "FLAC", "bitrate": "920 kbps", "sampleRate": "44.1 kHz",
                          "bitDepth": "16-bit", "channels": "Stereo", "bitDepthValue": "16", "sampleRateValue": "44.1",
                          "sampleRateUnit": "kHz", "bitrateValue": "920", "bitrateUnit": "kbps", "quality": "",
                          "queuePosition": "3", "queueLength": "8", "trackNumber": "3", "discNumber": "1",
                          "app": "NullPlayer", "player": "This Mac", "source": "", "label": ""]
        stage.content = content
        let m = stage.machine
        m.inputs["playing"] = .bool(true)
        m.inputs["position"] = .float(position)
        m.inputs["duration"] = .float(duration)
        m.inputs["progress"] = .float(position / duration)
        m.inputs["volume"] = .float(0.7)
        m.inputs["queuePosition"] = .int(3)
        m.inputs["queueLength"] = .int(8)
        m.inputs["queueLoadedAhead"] = .int(5)
        m.inputs["queueLoadedBehind"] = .int(2)
        m.inputs["rating"] = .int(8)
        m.inputs["ratingStyle"] = .int(1)
        m.inputs["stars"] = .bool(true)
        m.inputs["time"] = .float(12)
        m.inputs["realTime"] = .float(12)
        m.inputs["dt"] = .float(1.0 / 60)
        m.inputs["realDt"] = .float(1.0 / 60)
        m.inputs["changed"] = .float(12)
        m.inputs["seed"] = .float(0.37)
        m.inputs["sampleRate"] = .float(44_100)
        m.inputs["bitDepth"] = .int(16)
        m.inputs["lossless"] = .bool(true)
        m.inputs["quality"] = .int(4)
        m.inputs["bass"] = .float(1); m.inputs["mid"] = .float(1); m.inputs["treb"] = .float(1)
        m.inputs["bass_att"] = .float(1); m.inputs["mid_att"] = .float(1); m.inputs["treb_att"] = .float(1)
        m.inputs["vol"] = .float(1); m.inputs["vol_att"] = .float(1)
        m.inputs["artCurrent"] = .bool(true)
        m.inputs["artId"] = .int(1)
        m.inputs["skipBackSecs"] = .float(PlexampSkinHost.skipBackSecs); m.inputs["skipForwardSecs"] = .float(PlexampSkinHost.skipForwardSecs)
        m.inputs["track"] = .record(["title": .string("Slow Weather"), "artist": .string("The Tidewater Band"),
                                     "album": .string("Coastline"), "addedBy": .string(""), "dj": .string(""),
                                     "number": .float(3), "disc": .float(1)])
        m.inputs["spectrum"] = .array((0..<64).map { 0.7 * exp(-Double($0) / 18) + 0.1 })
        m.inputs["seekprint"] = .array((0..<64).map { 0.35 + 0.3 * sin(Double($0) * 0.4) * sin(Double($0) * 0.13) })
        m.queueEntry = { content.record($0) }
    }

    /// The clock at frame `k`: a 60th of a second a frame from the fixture's 12 s.
    static func advance(_ stage: PlexampSkinStage, frame k: Int) {
        let t = 12 + Double(k) / 60
        for name in ["time", "realTime", "changed"] { stage.machine.inputs[name] = .float(t) }
    }

    static func writePNG(_ image: CGImage, to url: URL) throws {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { throw CocoaError(.fileWriteUnknown) }
    }

    /// One colour over the whole frame.
    static func isBlank(_ image: CGImage) -> Bool {
        guard let data = image.dataProvider?.data as Data?, data.count >= 8 else { return true }
        let first = data.prefix(4)
        return stride(from: 0, to: data.count, by: max(4, (data.count / 4096) / 4 * 4)).allSatisfy { data[$0..<$0 + 4].elementsEqual(first) }
    }
}
