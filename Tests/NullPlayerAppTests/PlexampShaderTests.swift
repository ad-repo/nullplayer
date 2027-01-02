import CoreGraphics
import Metal
import XCTest
@testable import NullPlayer

/// P4: every corpus shader translates to Metal and compiles; a translated shader draws what its SkSL says.
final class PlexampShaderTests: XCTestCase {
    func testEveryCorpusShaderCompilesOnMetal() throws {
        guard let runtime = PlexampShaderRuntime() else { throw XCTSkip("no Metal device") }
        var failures: [String] = []
        var count = 0
        for url in try PlexampCorpus.skinURLs() {
            let package = try PlexampSkinLoader.load(url)
            let library = package.json["library"] as? String
            for (name, source) in package.shaders.sorted(by: { $0.key < $1.key }) {
                count += 1
                do {
                    _ = try runtime.compile(url.lastPathComponent + "/" + name, source: source, library: library)
                } catch {
                    failures.append("\(url.lastPathComponent) \(name): " + "\(error)".components(separatedBy: "\n").filter { $0.contains("error:") }.prefix(2).joined(separator: " | "))
                }
            }
        }
        for f in failures { print("PLEXAMP_SHADER_FAIL \(f)") }
        print("PLEXAMP_SHADERS count=\(count) failures=\(failures.count)")
        XCTAssert(failures.isEmpty, "\(failures.count) of \(count) shaders fail")
    }

    func testATranslatedShaderDrawsItsPixels() throws {
        guard let runtime = PlexampShaderRuntime() else { throw XCTSkip("no Metal device") }
        let source = """
        uniform float2 resolution;
        uniform float3 tint;
        half4 main(float2 p) { return p.x < resolution.x * 0.5 ? half4(tint, 1) : half4(0, 0, 1, 1); }
        """
        let c = try runtime.compile("t", source: source, library: nil)
        let image = try XCTUnwrap(runtime.run(c, pixels: CGSize(width: 8, height: 2), scale: 2, value: { u in
            u.name == "resolution" ? .vector(SIMD4(4, 1, 0, 0), 2) : .color(0xFFFF_0000)
        }, inputs: [:]))
        let data = try XCTUnwrap(image.dataProvider?.data) as Data
        XCTAssertEqual(Array(data[0..<4]), [255, 0, 0, 255], "left half takes the colour uniform")
        XCTAssertEqual(Array(data[28..<32]), [0, 0, 255, 255], "right half is blue")
    }

    /// A live runtime (the window's) never waits on a compile: a new shader is pending until its background
    /// compile is done. And each result carries the values it was run for, so what it shows is never taken
    /// for a later frame's.
    func testALiveRuntimeCompilesAsideAndTagsItsResults() throws {
        guard let runtime = PlexampShaderRuntime(live: true) else { throw XCTSkip("no Metal device") }
        let source = "uniform float3 tint;\nhalf4 main(float2 p) { return half4(tint, 1) + half4(0.0 * \(Int.random(in: 0..<1_000_000)).0); }"
        XCTAssertThrowsError(try runtime.compile("live", source: source, library: nil), "the first ask starts it aside")
        var c: PlexampShaderRuntime.Compiled?
        for _ in 0..<500 where c == nil {
            c = try? runtime.compile("live", source: source, library: nil)
            if c == nil { Thread.sleep(forTimeInterval: 0.01) }
        }
        let compiled = try XCTUnwrap(c, "ready once compiled")
        func run(_ color: UInt32) throws -> (red: UInt8, tag: PlexampShaderRuntime.Tag) {
            let r = try XCTUnwrap(runtime.run(compiled, key: "n", tag: .init(values: [.color(color)]), pixels: CGSize(width: 2, height: 2), scale: 1,
                                              value: { _ in .color(color) }, inputs: [:]))
            return ((try XCTUnwrap(r.image.dataProvider?.data) as Data)[0], r.tag)
        }
        let first = try run(0xFFFF_0000)
        XCTAssertEqual(first.red, 255, "the node's first is waited for")
        for _ in 0..<50 {
            let r = try run(0xFF00_0000 | 0x0000_FF00)
            XCTAssertEqual(r.red == 255, r.tag == .init(values: [.color(0xFFFF_0000)]), "a result is tagged with the values it was run for")
            if r.red == 0 { return }
            Thread.sleep(forTimeInterval: 0.01)
        }
        XCTFail("the new values' result never came")
    }

    /// A headless render (a sweep, a skin's palette) never comes back empty because the window is still
    /// compiling the same shader aside: it builds it there and then.
    func testAHeadlessRuntimeDoesNotWaitOnALiveOnesCompile() throws {
        guard let live = PlexampShaderRuntime(live: true), let headless = PlexampShaderRuntime() else { throw XCTSkip("no Metal device") }
        let source = "half4 main(float2 p) { return half4(1) * \(Int.random(in: 0..<1_000_000)).0; }"
        XCTAssertThrowsError(try live.compile("aside", source: source, library: nil), "the live runtime starts it aside")
        XCTAssertNoThrow(try headless.compile("aside", source: source, library: nil), "the headless one builds it now")
    }

    /// A resize replaces a node's result instead of keeping one a size, and until the new size's is in, the last
    /// one stands in, stretched.
    func testAResizeKeepsOneResultANode() throws {
        guard let runtime = PlexampShaderRuntime(live: true) else { throw XCTSkip("no Metal device") }
        let source = "half4 main(float2 p) { return half4(1.0, 0.0, 0.0, 1.0); }"
        _ = PlexampShaderPipelines.shared.lookup(source: source, library: nil, device: runtime.device, background: false)
        let shader = try runtime.compile("red", source: source, library: nil)
        for i in 0..<300 {
            XCTAssertNotNil(runtime.run(shader, key: "node", tag: .init(), pixels: CGSize(width: 40 + i, height: 30), scale: 1,
                                        value: { _ in .float(0) }, inputs: [:]))
        }
        XCTAssertLessThanOrEqual(runtime.running.count, 1)
        XCTAssertEqual(runtime.finished.count, 1)
    }

    /// A blur of what is under a node is cut out of the drawing at a place, so one cut from elsewhere never stands in.
    func testABackdropBlurIsOnlyEverItsOwnPlaces() throws {
        guard let runtime = PlexampShaderRuntime(live: true) else { throw XCTSkip("no Metal device") }
        for k in 1...20 {
            let c = try XCTUnwrap(CGContext.premultipliedSRGB(width: 20 + k, height: 20))
            c.setFillColor(CGColor(gray: CGFloat(k) / 20, alpha: 1))
            c.fill(CGRect(x: 0, y: 0, width: 20 + k, height: 20))
            let blurred = try XCTUnwrap(runtime.blur(XCTUnwrap(c.makeImage()), sigma: 2, clamp: true, key: "node",
                                                     place: CGRect(x: 0, y: 0, width: 20 + k, height: 20)))
            XCTAssertEqual(blurred.width, 20 + k)
        }
        XCTAssertEqual(runtime.running.count + runtime.finished.count, 1)
    }

    /// A worn skin's results are its own: node addresses are reused, so one runtime for both could hand a skin the
    /// last one's picture.
    @MainActor
    func testEachWornSkinHasItsOwnRuntime() throws {
        let view = PlexampSkinMainView(frame: NSRect(x: 0, y: 0, width: 200, height: 200))
        var runtimes: [PlexampShaderRuntime] = []
        for _ in 0..<2 {
            view.skin = try PlexampSkinDefault.skin()
            view.change { if let r = $0.renderer.shaders { runtimes.append(r) } }
        }
        XCTAssertEqual(runtimes.map(\.live), [true, true])
        XCTAssertFalse(runtimes[0] === runtimes[1])
    }

    /// A uniform named bare binds to the program's variable (Cassette's reels, `"sl": "sl"`, and its needles
    /// through a part's `$level`): read as text it was 0, and the reels and needles never moved.
    func testABareUniformNameBindsToTheVariable() throws {
        let json: [String: Any] = ["format": 0, "name": "Bind", "program": "state float sl;\nvoid main() { sl = 0.25; }",
                                   "root": ["type": "box", "style": ["flex": 1]]]
        let skin = try PlexampSkin(package: PlexampSkinPackage(url: URL(fileURLWithPath: "/bind.json"), name: "Bind", json: json, root: nil))
        let stage = PlexampSkinStage(skin: skin)
        _ = stage.frame(window: CGSize(width: 100, height: 100), pixelRatio: 1)
        XCTAssertEqual(PlexampRenderer.bound("sl", stage.machine)?.number, 0.25)
        XCTAssertEqual(PlexampRenderer.bound("playing", stage.machine)?.truth, false, "an input by name too")
        XCTAssertNil(PlexampRenderer.bound("=sl", stage.machine), "an expression is worked out, not bound")
        XCTAssertNil(PlexampRenderer.bound("#ff0000", stage.machine), "a colour stays a colour")
        XCTAssertNil(PlexampRenderer.bound("nothing", stage.machine), "an unknown name stays text")
    }

    /// A feedback shader reads its own last frame (`previous`), so the window waits for it as a headless render
    /// does: handed back a frame late, each frame started from the one two before, and the window showed two
    /// chains in turn (Canon's score and waveform jumping back and forth, even paused).
    func testAFeedbackShaderBuildsOnItsLastFrameInTheWindow() throws {
        let shader = "uniform shader previous;\nhalf4 main(float2 p) { half4 c = previous.eval(p); return half4(min(c.r + 0.1, 1.0), 0.0, 0.0, 1.0); }"
        let json: [String: Any] = ["format": 0, "name": "Step", "shaders": ["step": shader],
                                   "root": ["type": "box", "style": ["flex": 1], "children": [
                                       ["type": "feedback", "shader": "step", "style": ["width": 4, "height": 4]]]]]
        let skin = try PlexampSkin(package: PlexampSkinPackage(url: URL(fileURLWithPath: "/step.json"), name: "Step", json: json, root: nil))
        guard let runtime = PlexampShaderRuntime(live: true) else { throw XCTSkip("no Metal device") }
        _ = PlexampShaderPipelines.shared.lookup(source: shader, library: nil, device: runtime.device, background: false)
        let stage = PlexampSkinStage(skin: skin, shaders: runtime)
        var red: [UInt8] = []
        for _ in 0..<5 {
            let image = try XCTUnwrap(stage.frame(window: CGSize(width: 10, height: 10), pixelRatio: 1))
            var px = [UInt8](repeating: 0, count: 4)
            let c = try XCTUnwrap(CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            c.draw(image, in: CGRect(x: -1, y: -(CGFloat(image.height) - 3), width: CGFloat(image.width), height: CGFloat(image.height)))
            red.append(px[0])
        }
        for k in 1..<red.count { XCTAssertGreaterThan(red[k], red[k - 1], "frame \(k) builds on frame \(k - 1): \(red)") }
    }

    /// A persisting shader feedback painted at 2x and drawn at 1x keeps its 2x picture: every iteration reads its last frame at
    /// the density it was painted at, so the red left of the box survives and nothing smears past it.
    func testAPersistingShaderFeedbackKeepsItsDensityThroughALowerOne() throws {
        let shader = "uniform shader previous;\nhalf4 main(float2 p) { return previous.eval(p); }"
        let json: [String: Any] = ["format": 0, "name": "Hold", "scale": false, "shaders": ["hold": shader],
                                   "root": ["type": "box", "style": ["flex": 1], "children": [
                                       ["type": "feedback", "persist": true, "shader": "hold", "iterations": 2, "style": ["flex": 1], "children": [
                                           ["type": "box", "fill": "#ff0000", "opacity": "=time < 1.0 ? 1.0 : 0.0",
                                            "style": ["position": "absolute", "left": 0, "top": 0, "width": 100, "height": 100]]]]]]]
        let skin = try PlexampSkin(package: PlexampSkinPackage(url: URL(fileURLWithPath: "/hold.json"), name: "Hold", json: json, root: nil))
        guard let runtime = PlexampShaderRuntime(live: true) else { throw XCTSkip("no Metal device") }
        _ = PlexampShaderPipelines.shared.lookup(source: shader, library: nil, device: runtime.device, background: false)
        let stage = PlexampSkinStage(skin: skin, shaders: runtime)
        func pixel(_ image: CGImage, _ x: Int, _ y: Int) throws -> [UInt8] {
            let data = try XCTUnwrap(image.dataProvider?.data as Data?)
            let i = y * image.bytesPerRow + x * 4
            return Array(data[(data.startIndex + i)..<(data.startIndex + i + 3)])
        }
        stage.machine.inputs["time"] = .float(0)
        _ = stage.frame(window: CGSize(width: 200, height: 200), pixelRatio: 2)
        stage.machine.inputs["time"] = .float(2)
        var image: CGImage?
        for _ in 0..<2 { image = stage.frame(window: CGSize(width: 200, height: 200), pixelRatio: 1) }
        let drawn = try XCTUnwrap(image)
        XCTAssertEqual(try pixel(drawn, 50, 50), [255, 0, 0], "the painted box is kept")
        XCTAssertEqual(try pixel(drawn, 150, 50), [0, 0, 0], "nothing smears past the box")
    }

    /// An icon's name that begins with an M is a name, not path data: Rose's ⋯ key (`more`) drew nothing.
    func testAnIconNamedWithAnMIsAName() {
        XCTAssertFalse(PlexampRenderer.isPathData("more"))
        XCTAssertFalse(PlexampRenderer.isPathData("menu"))
        XCTAssertFalse(PlexampRenderer.isPathData("music"))
        XCTAssertTrue(PlexampRenderer.isPathData("M4 12h16"))
        XCTAssertTrue(PlexampRenderer.isPathData("m-2,4l3 3"))
        XCTAssertTrue(PlexampRenderer.isPathData("M 4 12"))
    }

    /// A still backdrop is drawn once and put back; one that changes every frame is never made a picture of.
    func testOnlyAStillBackdropIsKept() throws {
        for (opacity, stays) in [("=0.5", true), ("=fract(time)", false)] {
            let json: [String: Any] = ["format": 0, "name": "Paper", "root": ["type": "box", "style": ["flex": 1], "children": [
                ["type": "box", "fill": "#336699", "opacity": opacity,
                 "style": ["position": "absolute", "left": 0, "top": 0, "right": 0, "bottom": 0]]]]]
            let skin = try PlexampSkin(package: PlexampSkinPackage(url: URL(fileURLWithPath: "/paper.json"), name: "Paper", json: json, root: nil))
            let stage = PlexampSkinStage(skin: skin)
            var pictures: [CGImage?] = []
            for k in 0..<5 {
                stage.machine.inputs["time"] = .float(0.1 + Double(k) / 10)
                XCTAssertNotNil(stage.frame(window: CGSize(width: 100, height: 100), pixelRatio: 1))
                XCTAssertEqual(stage.renderer.effects.backdrops.count, 1)
                pictures.append(stage.renderer.effects.backdrops.values.first?.picture?.image)
            }
            XCTAssertNil(pictures[0], "nothing to compare the first frame with")
            XCTAssertEqual(pictures[1] != nil, stays, opacity)
            for p in pictures[2...] { XCTAssertTrue(p === pictures[1], opacity) }
        }
    }

    /// Two textures trading their arrays (one with rows, the other none) make the same rows in the same order; the tag
    /// tells them apart by which texture has them.
    func testTheTagTellsWhichTextureHoldsTheRows() {
        let rows = [[1.0]]
        let a = PlexampShaderRuntime.Tag.rows(of: ["a", "b"], in: ["a": .rows(rows)])
        let b = PlexampShaderRuntime.Tag.rows(of: ["a", "b"], in: ["b": .rows(rows)])
        XCTAssertNotEqual(a, b)
        XCTAssertEqual(a, PlexampShaderRuntime.Tag.rows(of: ["a", "b"], in: ["a": .rows(rows)]))
    }

    /// A skin's own uniforms are the skin's to set, array-named or not; only the ones the translation adds (underscored) are left out.
    func testASkinUniformNamedLikeAGeneratedOneIsStillASkinUniform() {
        let uniform = { (name: String) in PlexampTranslatedShader.Uniform(name: name, type: "float", count: nil, offset: 0) }
        let shader = PlexampTranslatedShader(source: "", uniforms: ["gain_arr", "pic_xf", "pic_size", "pic_arr", "_pic_xf", "_pic_size", "_pic_arr", "_scale"].map(uniform),
                                             textures: ["pic"], bufferSize: 0)
        XCTAssertEqual(shader.skinUniforms.map(\.name), ["gain_arr", "pic_xf", "pic_size", "pic_arr"])
    }

    /// A skin's own `pic_arr` beside a texture `pic` is the skin's uniform, and the texture's array flag is named apart from
    /// it: two fields of one name in the uniform struct would not compile on Metal, so the shader would draw nothing.
    func testATextureFlagIsNamedApartFromASkinUniform() throws {
        let shader = try PlexampShaderTranslator.translate("uniform shader pic;\nuniform float pic_arr;\nhalf4 main(float2 p) { return pic.eval(p) * pic_arr; }")
        XCTAssertEqual(shader.source.components(separatedBy: " pic_arr;").count - 1, 1, "one field named pic_arr")
        XCTAssertEqual(shader.skinUniforms.map(\.name), ["pic_arr"])
    }

    /// Both name clashes compile on Metal: a skin's `pic_arr` beside a texture `pic`, and a texture named with a word Metal keeps.
    func testClashingTextureNamesCompile() throws {
        guard let shaders = PlexampShaderRuntime(live: false) else { throw XCTSkip("no Metal device") }
        for source in ["uniform shader pic;\nuniform float pic_arr;\nhalf4 main(float2 p) { return pic.eval(p) * pic_arr; }",
                       "uniform shader level;\nhalf4 main(float2 p) { return level.eval(p); }"] {
            XCTAssertNoThrow(try shaders.compile("clash", source: source, library: nil), source)
        }
    }

    /// A runtime let go with a job on the GPU, as when the skin changes: the job's picture, whose memory goes back to the
    /// pool with it, stays until the job is done.
    func testAJobsPictureOutlivesItsRuntime() throws {
        var runtime = PlexampShaderRuntime(live: true)
        guard runtime != nil else { throw XCTSkip("no Metal device") }
        let picture = try XCTUnwrap(CGContext.premultipliedSRGB(width: 3000, height: 3000)?.makeImage())
        weak var written: CGImage?
        var commands: MTLCommandBuffer?
        autoreleasepool {
            // The first is waited for, the second left running.
            for _ in 0..<2 { _ = runtime?.blur(picture, sigma: 60, key: "k") }
            written = runtime?.running["blur/k"]?.image
            commands = runtime?.running["blur/k"]?.commands
            runtime = nil
        }
        let kept = written != nil, status = try XCTUnwrap(commands).status
        try XCTSkipIf(status == .completed, "the GPU was done first")
        XCTAssertTrue(kept)
        commands?.waitUntilCompleted()
    }
}
