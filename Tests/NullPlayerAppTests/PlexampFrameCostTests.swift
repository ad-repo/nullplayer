import CoreGraphics
import XCTest
@testable import NullPlayer

/// What a Plexamp frame costs (`plexamp-skin-guide/reference/harness.md` § *Frame cost*): six skins at
/// 390×760 points, 2x (780×1520 px), the clock and position moving a 30th of a second a frame as they do
/// live. Prints `PLEXAMP_FRAME <skin> ms=<mean> <phase>=<ms>…`; run it on an optimised build to compare.
final class PlexampFrameCostTests: XCTestCase {
    func testFrameCost() throws {
        let names = (ProcessInfo.processInfo.environment["PLEXAMP_FRAME_SKINS"] ?? "ipod-nano-4th-generation,wheel,amp,glass,flow,tracer")
            .split(separator: ",").map(String.init)
        let urls = try PlexampCorpus.skinURLs()
        let shaders = PlexampShaderRuntime()
        let frames = Int(ProcessInfo.processInfo.environment["PLEXAMP_FRAME_COUNT"] ?? "") ?? 30
        // `PLEXAMP_FRAME_SIZE=960x640` measures the live window's size instead.
        let dims = (ProcessInfo.processInfo.environment["PLEXAMP_FRAME_SIZE"] ?? "390x760").split(separator: "x").compactMap { Double($0) }
        let window = dims.count == 2 ? CGSize(width: dims[0], height: dims[1]) : CGSize(width: 390, height: 760)
        // `PLEXAMP_FRAME_RESIZE=1` measures a live resize instead: a window a little larger every frame, at the density
        // the window draws at meanwhile, so nothing kept by its size is of use.
        let resizing = ProcessInfo.processInfo.environment["PLEXAMP_FRAME_RESIZE"] != nil
        let ratio = PlexampSkinMainView.pixelRatio(backing: 2, resizing: resizing)
        func size(_ k: Int) -> CGSize {
            resizing ? CGSize(width: window.width + CGFloat(k % 40) * 4, height: window.height + CGFloat(k % 40) * 2) : window
        }
        // `PLEXAMP_FRAME_PLANES=1` draws each frame in planes, as a shape has it, instead of as one picture.
        let inPlanes = ProcessInfo.processInfo.environment["PLEXAMP_FRAME_PLANES"] != nil
        // `PLEXAMP_FRAME_SCROLL=1` moves the page up into the queue and back, as a swipe does.
        let scrolls = ProcessInfo.processInfo.environment["PLEXAMP_FRAME_SCROLL"] != nil
        var drawn = 0
        func draw(_ stage: PlexampSkinStage, _ size: CGSize) {
            drawn += 1
            if scrolls { stage.scroll = size.height * (0.5 - 0.5 * cos(CGFloat(drawn) / 10)) }
            if inPlanes { _ = stage.planes(window: size, pixelRatio: ratio) } else { _ = stage.frame(window: size, pixelRatio: ratio) }
        }
        for name in names {
            guard let url = urls.first(where: { $0.deletingPathExtension().lastPathComponent == name }) else { continue }
            let skin = try PlexampSkin(url: url)
            let stage = PlexampSkinStage(skin: skin, shaders: shaders)
            PlexampFixture.apply(to: stage)
            let m = stage.machine
            // As the window grants it, for the size of each frame: the queue beside the player in a window at least as wide as tall.
            func step(_ k: Int, _ window: CGSize) {
                let t = 12 + Double(k) / 30
                m.inputs["time"] = .float(t); m.inputs["realTime"] = .float(t)
                m.inputs["dt"] = .float(1.0 / 30); m.inputs["realDt"] = .float(1.0 / 30)
                m.inputs["position"] = .float(48 + Double(k) / 30)
                m.inputs["progress"] = .float((48 + Double(k) / 30) / 214)
                // A column takes the page's scroll away (`paint`), so a swipe is measured below the player, where the page moves.
                m.inputs["beside"] = .bool(!scrolls && PlexampSkinHost.beside(wanted: true, window: window))
            }
            for k in 0..<3 { step(k, size(k)); draw(stage, size(k)) }
            // The best of three rounds: other work on the machine only ever adds time.
            var ms = Double.infinity
            var best: [String: Double] = [:]
            for round in 0..<3 {
                PlexampFrameClock.reset()
                let start = CFAbsoluteTimeGetCurrent()
                for k in 0..<frames { step(3 + round * frames + k, size(round * frames + k)); draw(stage, size(round * frames + k)) }
                let mean = (CFAbsoluteTimeGetCurrent() - start) * 1000 / Double(frames)
                if mean < ms { ms = mean; best = PlexampFrameClock.totals }
            }
            PlexampFrameClock.enabled = false
            let phases = best.sorted { $0.key < $1.key }
                .map { "\($0.key)=\(String(format: "%.2f", $0.value * 1000 / Double(frames)))" }.joined(separator: " ")
            print("PLEXAMP_FRAME \(name) ms=\(String(format: "%.2f", ms)) \(phases)")
        }
    }
}
