import AppKit
import simd
import XCTest
@testable import NullPlayer

/// The `spectrum` node and the `rating` widget (skins.md § *Nodes*), against what Plexamp draws.
@MainActor
final class PlexampNodeDrawingTests: XCTestCase {
    private func skin(_ node: [String: Any]) throws -> PlexampSkin {
        let json: [String: Any] = ["format": 0, "name": "Node", "scale": false, "root": ["type": "box", "style": ["flex": 1], "children": [node]]]
        return try PlexampSkin(package: PlexampSkinPackage(url: URL(fileURLWithPath: "/node.json"), name: "Node", json: json, root: nil))
    }

    /// The rows lit in one column of a frame.
    private func lit(_ image: CGImage, x: Int) throws -> [Int] {
        let rep = NSBitmapImageRep(cgImage: image)
        return (0..<image.height).filter { (rep.colorAt(x: x, y: $0)?.redComponent ?? 0) > 0.5 }
    }

    /// The artist's picture and its colours are the artist's, and the cover's for one without a picture.
    func testAnArtistsPictureIsTheirsAndElseTheCover() throws {
        let stage = PlexampSkinStage(skin: try skin(["type": "art", "image": "artist", "style": ["width": 100, "height": 100]]))
        XCTAssertTrue(stage.skin.readsArtistPicture)
        XCTAssertFalse(try skin(["type": "art"]).readsArtistPicture)
        func plain(_ color: NSColor) throws -> CGImage {
            let c = try XCTUnwrap(CGContext.premultipliedSRGB(width: 20, height: 20))
            c.setFillColor(color.cgColor)
            c.fill(CGRect(x: 0, y: 0, width: 20, height: 20))
            return try XCTUnwrap(c.makeImage())
        }
        func isRed() throws -> Bool { try lit(try XCTUnwrap(stage.frame(window: CGSize(width: 100, height: 100), pixelRatio: 1)), x: 50).contains(50) }
        stage.content.cover = try plain(NSColor(srgbRed: 0, green: 0, blue: 1, alpha: 1))
        XCTAssertEqual(try pixel(try XCTUnwrap(stage.frame(window: CGSize(width: 100, height: 100), pixelRatio: 1)), 50, 50), [0, 0, 255], "the cover until the artist's picture")
        XCTAssertEqual(stage.machine.inputs["artist0"], stage.machine.inputs["art0"])
        stage.content.artistCover = try plain(NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        XCTAssertTrue(try isRed())
        XCTAssertNotEqual(stage.machine.inputs["artist0"], stage.machine.inputs["art0"])
    }

    /// An expression that names the artist's picture reads it too, as a plain `"artist"` does.
    func testAnExpressionNamingTheArtistReadsTheirPicture() throws {
        XCTAssertTrue(try skin(["type": "art", "image": "= \"artist\""]).readsArtistPicture)
    }

    func testASpectrumIsBarsWithTheirPeakCaps() throws {
        let stage = PlexampSkinStage(skin: try skin(["type": "spectrum", "bars": 2, "gap": 20, "color": "#ff0000",
                                                    "style": ["width": 100, "height": 103]]))
        func frame(_ levels: [Double], _ peaks: [Double]) throws -> CGImage {
            stage.machine.inputs["spectrum"] = .array(levels)
            stage.machine.inputs["peaks"] = .array(peaks)
            return try XCTUnwrap(stage.frame(window: CGSize(width: 100, height: 103), pixelRatio: 1))
        }
        let music = try frame([0.5, 0.2], [0.8, 0.2])
        XCTAssertEqual(try lit(music, x: 20), [20, 21] + Array(53..<103), "a bar to its level, its cap over the peak")
        XCTAssertEqual(try lit(music, x: 50), [], "the gap")
        XCTAssertEqual(try lit(music, x: 80), [80, 81] + Array(83..<103), "a cap down on its bar stays clear of it")
        XCTAssertEqual(try lit(try frame([0, 0], [0, 0]), x: 20), [101, 102], "in silence the caps rest on the floor")
    }

    /// Each star is under its own point of the widget, and the row's ends beside them are nobody's.
    func testARatingWidgetsStars() throws {
        let view = PlexampSkinMainView(frame: NSRect(x: 0, y: 0, width: 400, height: 100))
        view.skin = try skin(["type": "widget", "widget": "rating", "style": ["width": "100%", "height": 32]])
        view.drawFrame(waiting: true)
        let hit = try XCTUnwrap(view.hit(NSPoint(x: 200, y: 10))), frame = hit.node.frame
        XCTAssertTrue(PlexampRatingWidget.isOne(hit.node))
        let stars = (1...5).map { PlexampRatingWidget.star(at: CGPoint(x: PlexampRatingWidget.cell($0, in: frame, scale: 1).midX, y: frame.midY), in: frame, scale: 1) }
        XCTAssertEqual(stars, [1, 2, 3, 4, 5])
        XCTAssertEqual(PlexampRatingWidget.star(at: CGPoint(x: frame.midX, y: frame.midY), in: frame, scale: 1), 3)
        XCTAssertNil(PlexampRatingWidget.star(at: CGPoint(x: frame.minX + 4, y: frame.midY), in: frame, scale: 1))
        XCTAssertEqual((view.accessibilityChildren()?.first as? NSAccessibilityElement)?.accessibilityLabel(), "Rating")
    }

    private func pixel(_ image: CGImage, _ x: Int, _ y: Int) throws -> [Int] {
        let c = try XCTUnwrap(NSBitmapImageRep(cgImage: image).colorAt(x: x, y: y))
        return [c.redComponent, c.greenComponent, c.blueComponent].map { Int(($0 * 255).rounded()) }
    }

    /// A shader drawn over a 40 x 20 window, its uniforms given by the node.
    private func shaderStage(_ source: String, _ node: [String: Any], live: Bool = false) throws -> PlexampSkinStage {
        guard let shaders = PlexampShaderRuntime(live: live) else { throw XCTSkip("no Metal device") }
        let fill: [String: Any] = ["position": "absolute", "left": 0, "right": 0, "top": 0, "bottom": 0]
        let json: [String: Any] = ["format": 0, "name": "Node", "scale": false, "shaders": ["s": source],
                                   "root": ["type": "box", "style": ["flex": 1],
                                            "children": [node.merging(["shader": "s", "style": fill]) { $1 }]]]
        _ = PlexampShaderPipelines.shared.lookup(source: source, library: nil, device: shaders.device, background: false)
        let package = PlexampSkinPackage(url: URL(fileURLWithPath: "/node.json"), name: "Node", json: json, root: nil)
        return PlexampSkinStage(skin: try PlexampSkin(package: package), shaders: shaders)
    }
    private let window = CGSize(width: 40, height: 20)

    private func flat(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) throws -> CGImage {
        let c = try XCTUnwrap(CGContext.premultipliedSRGB(width: 8, height: 8))
        c.setFillColor(CGColor(srgbRed: red, green: green, blue: blue, alpha: 1))
        c.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        return try XCTUnwrap(c.makeImage())
    }

    /// `data` hands a shader the arrays by place, a row each, short ones padded with 0 (Starline's analyzer, #1309),
    /// and a backdrop kept from frame to frame is drawn again as a value in them changes.
    func testAShaderReadsItsDataArrays() throws {
        let stage = try shaderStage("""
            uniform shader cells;
            uniform float2 cellsSize;
            half4 main(float2 p) {
              float2 at = float2(floor(p.x / 10.0) + 0.5, floor(p.y / 10.0) + 0.5);
              return half4(cells.eval(at).r, cellsSize.x / 8.0, cellsSize.y / 4.0, 1.0);
            }
            """, ["type": "shader", "data": ["cells": ["spectrum", "peaks"]]])
        stage.machine.inputs["spectrum"] = .array([0, 1, 0, 1])
        stage.machine.inputs["peaks"] = .array([1])
        var image = try XCTUnwrap(stage.frame(window: window, pixelRatio: 1))
        XCTAssertEqual(try (0..<4).map { try pixel(image, $0 * 10 + 5, 5)[0] }, [0, 255, 0, 255], "the first row")
        XCTAssertEqual(try (0..<4).map { try pixel(image, $0 * 10 + 5, 15)[0] }, [255, 0, 0, 0], "the short row, padded")
        XCTAssertEqual(Array(try pixel(image, 5, 5)[1...]), [128, 128], "the longest row's length and the number of rows")
        for _ in 0..<3 { _ = stage.frame(window: window, pixelRatio: 1) }
        stage.machine.inputs["spectrum"] = .array([1, 1, 0, 1])
        image = try XCTUnwrap(stage.frame(window: window, pixelRatio: 1))
        XCTAssertEqual(try pixel(image, 5, 5)[0], 255, "a value changed")
        stage.machine.inputs["spectrum"] = .array(Array(repeating: 1, count: 20_000))
        XCTAssertNotNil(stage.frame(window: window, pixelRatio: 1), "an array too long for a texture draws nothing, rather than abort in Metal")
    }

    /// A cover drawn through a shader whose uniforms stand still follows the track's (#1311), in the window's live
    /// runtime too, a frame late at most.
    func testAShadedCoverFollowsTheTrack() throws {
        for live in [false, true] {
            let stage = try shaderStage("uniform shader image;\nhalf4 main(float2 p) { return image.eval(p); }", ["type": "art"], live: live)
            func shown(_ cover: CGImage) throws -> [Int] {
                stage.content.cover = cover
                var image: CGImage?
                for _ in 0..<(live ? 20 : 1) {
                    image = stage.frame(window: window, pixelRatio: 1)
                    if live { Thread.sleep(forTimeInterval: 0.005) }
                }
                return try pixel(try XCTUnwrap(image), 20, 10)
            }
            XCTAssertEqual(try shown(flat(1, 0, 0)), [255, 0, 0])
            XCTAssertEqual(try shown(flat(0, 0, 1)), [0, 0, 255], "the next track's cover, live: \(live)")
        }
    }

    /// Blades 360 gives its shaders numbers as words: `"metal": "1"` (#1307).
    func testAUniformWrittenAsWordsIsItsNumber() throws {
        let stage = try shaderStage("uniform float metal;\nhalf4 main(float2 p) { return half4(metal, 0.0, 0.0, 1.0); }",
                                    ["type": "shader", "uniforms": ["metal": "1"]])
        XCTAssertEqual(try pixel(XCTUnwrap(stage.frame(window: window, pixelRatio: 1)), 20, 10), [255, 0, 0])
    }

    /// The seek bar and the volume carry a knob centred on the value: 14 points, or the bar's height if that is less.
    func testASliderHasItsKnob() throws {
        for (type, input, height, knob) in [("seek", "progress", 32, 14), ("volume", "volume", 10, 10)] {
            let stage = PlexampSkinStage(skin: try skin(["type": type, "color": "#ff0000", "track": "#0000ff",
                                                        "style": ["width": 100, "height": height]]))
            stage.machine.inputs[input] = .float(0.5)
            let image = try XCTUnwrap(stage.frame(window: CGSize(width: 100, height: height), pixelRatio: 1))
            XCTAssertEqual(try lit(image, x: 50).count, knob, "\(type)'s knob")
            XCTAssertEqual(try lit(image, x: 20).count, 4, "\(type)'s played part")
            XCTAssertEqual(try lit(image, x: 80).count, 0, "\(type)'s track")
        }
    }

    /// A seek bar at the start has its handle past the bar's left end. A blur's and a turn's offscreen pictures are bounded
    /// by the handle too, so it is drawn whole, not cut where the bar's frame ends.
    func testASeekHandleIsNotCutOffByABlurOrATurn() throws {
        guard let shaders = PlexampShaderRuntime(live: false) else { throw XCTSkip("no Metal device") }
        for effect in [["blur": 1], ["rotateY": 0.05]] as [[String: Any]] {
            let node = ["type": "seek", "color": "#ff0000", "track": "#0000ff", "style": ["position": "absolute", "left": 20, "top": 6, "width": 20, "height": 20]]
                .merging(effect) { $1 }
            let json: [String: Any] = ["format": 0, "name": "Node", "scale": false, "root": ["type": "box", "style": ["flex": 1], "children": [node]]]
            let stage = PlexampSkinStage(skin: try PlexampSkin(package: PlexampSkinPackage(url: URL(fileURLWithPath: "/node.json"), name: "Node", json: json, root: nil)), shaders: shaders)
            stage.machine.inputs["progress"] = .float(0)
            let image = try XCTUnwrap(stage.frame(window: CGSize(width: 60, height: 32), pixelRatio: 1))
            XCTAssertGreaterThan(try pixel(image, 15, 16)[0], 200, "the handle's left overhang, drawn with \(effect)")
        }
    }

    /// How many lines a text takes, each with its words, as Plexamp 5.1.0-beta.6 set the same ones at 30 points in a box
    /// 150 wide (#1387: Vice Neon's unlit `88:88`, a word wider than its box, was broken over two lines).
    func testATextBreaksWherePlexampBreaksIt() throws {
        func lines(_ text: String, _ count: Any? = nil) throws -> [String] {
            var node: [String: Any] = ["type": "text", "text": text, "size": 30]
            node["lines"] = count
            let stage = PlexampSkinStage(skin: try skin(["type": "box", "style": ["width": 150, "height": 170], "children": [node]]))
            _ = stage.frame(window: CGSize(width: 150, height: 170), pixelRatio: 1)
            var found: PlexampSceneNode?
            try XCTUnwrap(stage.lastScene).visit { if $0.type == "text" { found = $0 } }
            let n = try XCTUnwrap(found)
            let layout = PlexampText.layout(n.textWords, n.textStyle, maxWidth: 150), whole = PlexampText.attributed(n.textWords, n.textStyle).string as NSString
            return layout.lines.map { line in
                let range = CTLineGetStringRange(line)
                return whole.substring(with: NSRange(location: range.location, length: range.length)).trimmingCharacters(in: .whitespaces)
            }
        }
        for text in ["88:88:88:88", "one two three four", "日本語日本語日本語日本"] {
            XCTAssertEqual(try lines(text).count, 1, "one line unless it asks for more: \(text)")
            XCTAssertEqual(try lines(text, 0).count, 1)
        }
        XCTAssertEqual(try lines("one two three four", "2").count, 1, "a count written as words isn't one")
        XCTAssertEqual(try lines("one\ntwo", 2), ["one two"])
        XCTAssertEqual(try lines("88:88:88:88", 3).count, 1, "a word is never broken")
        XCTAssertEqual(try lines("A/B/C/D/E/F/G/H/I/J/K", 3).count, 1)
        XCTAssertEqual(try lines("well-known semi-detached", 4).count, 2)
        XCTAssertEqual(try lines("two Supercalifragilistic six", 4).count, 3, "a word too wide is cut on a line of its own")
        XCTAssertEqual(try lines("one two three four five six seven", 9), ["one two", "three four", "five six", "seven"])
        XCTAssertEqual(try lines("one two three four five six", 2).count, 2)
        XCTAssertEqual(try lines("日本語日本語日本語日本", 3), ["日本語日本", "語日本語日", "本"])
        // Beside the rarer ones too, never inside one; how many fit is the fallback font's.
        let rare = try lines("𠀀𠀁𠀂𠀃𠀄𠀅𠀆", 3)
        XCTAssertGreaterThan(rare.count, 1)
        XCTAssertEqual(rare.joined(), "𠀀𠀁𠀂𠀃𠀄𠀅𠀆")
    }

    /// Vice Neon's keys take their glyphs' opacities from a part's words, `"o2": "0.0"`: read as no number, the glyph that
    /// isn't shown was drawn over the one that is.
    func testANumberWrittenAsWordsIsItsNumber() throws {
        let stage = PlexampSkinStage(skin: try skin(["type": "box", "fill": "#ff0000", "opacity": "0.0", "style": ["width": 40, "height": 20]]))
        XCTAssertEqual(try pixel(XCTUnwrap(stage.frame(window: window, pixelRatio: 1)), 20, 10)[0], 0)
    }

    /// It eases as that number too, from a 0 as well, which the words themselves compare equal to.
    func testANumberWrittenAsWordsEases() {
        for from in [PlexampValue.float(0), .string("0.0"), .void] {
            let motion = PlexampMotion(), key = PlexampMotion.Key(node: ObjectIdentifier(motion), entry: 0, property: "opacity")
            func at(_ now: Double, _ target: PlexampValue) -> Double {
                motion.beginFrame(now: now)
                return motion.ease(key, to: target, seconds: 1, curve: .linear).number
            }
            XCTAssertEqual(at(0, from), 0)
            XCTAssertEqual(at(1, .string("1.0")), 0, "it starts where it was drawn")
            XCTAssertEqual(at(1.25, .string("1.0")), 0.25, accuracy: 1e-9)
            XCTAssertEqual(at(2, .string("1.0")), 1)
        }
        XCTAssertEqual(PlexampMotion.mix(.string("left"), .string("right"), 0.25), .string("left"))
    }

    /// Hard Bop's title lines are 6000 points wide and turned: at 3x the flat picture is past the 16,384 pixels a side
    /// Metal stops the app at (#1388). It is drawn coarser instead, in its place.
    func testATurnedNodeTooWideForAPictureIsDrawn() throws {
        guard let shaders = PlexampShaderRuntime(live: false) else { throw XCTSkip("no Metal device") }
        let stage = PlexampSkinStage(skin: try skin(["type": "box", "fill": "#ff0000", "rotateX": 0.001,
                                                    "style": ["position": "absolute", "left": 20, "top": 6, "width": 6000, "height": 20]]), shaders: shaders)
        let image = try XCTUnwrap(stage.frame(window: CGSize(width: 60, height: 32), pixelRatio: 3))
        XCTAssertEqual(try pixel(image, 120, 48), [255, 0, 0])
        XCTAssertEqual(try pixel(image, 30, 48)[0], 0, "left of it")
        let huge = try XCTUnwrap(CGContext.premultipliedSRGB(width: 20_000, height: 2)?.makeImage())
        XCTAssertNil(shaders.warp(huge, width: 10, height: 2, map: matrix_identity_float3x3), "refused, not a crash")
    }

    /// A seek bar's handle reaches past either end by its radius, so a press on its visible half is the bar's, and a
    /// shadow's area covers it; a seekprint has no handle and reaches no further than its frame.
    func testASliderHandleReachesPastItsEnds() {
        let seek = PlexampSceneNode(node: PlexampNode(type: "seek", properties: [:], style: [:], children: [], item: nil, blocks: [:], when: []), entry: nil)
        seek.frame = CGRect(x: 10, y: 10, width: 100, height: 32)
        XCTAssertEqual(PlexampSliderHandle.reach(of: seek), CGRect(x: 3, y: 10, width: 114, height: 32))
        let bars = PlexampSceneNode(node: PlexampNode(type: "seekprint", properties: [:], style: [:], children: [], item: nil, blocks: [:], when: []), entry: nil)
        bars.frame = seek.frame
        XCTAssertEqual(PlexampSliderHandle.reach(of: bars), seek.frame)
    }
}
