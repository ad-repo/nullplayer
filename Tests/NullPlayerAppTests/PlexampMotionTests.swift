import CoreGraphics
import simd
import XCTest
@testable import NullPlayer

/// Transitions, entrances, sliding text and the 3D turn (`PlexampMotion`, `PlexampRenderer.drawTurned`).
final class PlexampMotionTests: XCTestCase {
    private let key = PlexampMotion.Key(node: ObjectIdentifier(NSObject()), entry: 0, property: "opacity")

    func testAnEasedPropertyReachesItsTargetAndStops() {
        let m = PlexampMotion()
        m.beginFrame(now: 0)
        XCTAssertEqual(m.ease(key, to: .float(0), seconds: 0.3, curve: .linear), .float(0), "a first value is drawn at once")
        m.beginFrame(now: 0.1)
        XCTAssertEqual(m.ease(key, to: .float(1), seconds: 0.3, curve: .linear), .float(0), "it starts where it was drawn")
        m.beginFrame(now: 0.25)
        XCTAssertEqual(m.ease(key, to: .float(1), seconds: 0.3, curve: .linear).number, 0.5, accuracy: 1e-9)
        m.beginFrame(now: 0.4)
        XCTAssertEqual(m.ease(key, to: .float(1), seconds: 0.3, curve: .linear), .float(1), "it comes to rest exactly")
        m.beginFrame(now: 0.5)
        XCTAssertEqual(m.ease(key, to: .float(1), seconds: 0.3, curve: .linear), .float(1))
    }

    func testAColourEasesThroughOklab() {
        let m = PlexampMotion()
        let k = PlexampMotion.Key(node: key.node, entry: 0, property: "fill")
        m.beginFrame(now: 0)
        _ = m.ease(k, to: .color(0xFF00_0000), seconds: 1, curve: .linear)
        m.beginFrame(now: 0.5)
        _ = m.ease(k, to: .color(0xFFFF_FFFF), seconds: 1, curve: .linear)
        m.beginFrame(now: 1.0)
        XCTAssertEqual(m.ease(k, to: .color(0xFFFF_FFFF), seconds: 1, curve: .linear), .color(PlexampColor.mixOk(0xFF00_0000, 0xFFFF_FFFF, 0.5)))
    }

    func testCurvesStartAndEndExactly() {
        for curve in [PlexampCurve.ease, .inOut, .linear, .spring, .bezier(0.2, 1.4, 0.4, 1)] {
            XCTAssertEqual(curve.at(0), 0)
            XCTAssertEqual(curve.at(1), 1)
        }
        XCTAssertGreaterThan(PlexampCurve.ease.at(0.5), 0.5, "CSS ease is past halfway at half time")
    }

    func testANodeThatTurnsOnComesIn() {
        let m = PlexampMotion()
        let k = PlexampMotion.Key(node: key.node, entry: 0, property: "")
        m.beginFrame(now: 0)
        XCTAssertEqual(m.entrance(k, seconds: 0.3, curve: .linear), 1, "shown on the skin's first frame: no entrance")
        m.beginFrame(now: 0.1)  // not drawn: its `when` turned it off
        m.beginFrame(now: 0.2)
        XCTAssertEqual(m.entrance(k, seconds: 0.3, curve: .linear), 0)
        m.beginFrame(now: 0.35)
        XCTAssertEqual(m.entrance(k, seconds: 0.3, curve: .linear), 0.5, accuracy: 1e-9)
        m.beginFrame(now: 0.6)
        XCTAssertEqual(m.entrance(k, seconds: 0.3, curve: .linear), 1)
    }

    func testSlidingText() {
        func at(_ t: Double, _ mode: String = "bounce") -> Double {
            PlexampTextScroll.offset(mode: mode, elapsed: t, overflow: 50, width: 150, pause: 1.5, speed: 25, gap: 30)
        }
        XCTAssertEqual(at(1), 0, "held at its start")
        XCTAssertEqual(at(2.5), 25, accuracy: 1e-9)
        XCTAssertEqual(at(4), 50, accuracy: 1e-9, "held at its end")
        XCTAssertEqual(at(6.0), 25, accuracy: 1e-9, "on its way back")
        XCTAssertEqual(at(7.0), 0, accuracy: 1e-9, "back at its start")
        XCTAssertEqual(at(1.5 + 190.0 / 25, "loop"), 10, accuracy: 1e-6, "a loop wraps after its width and gap")
        XCTAssertEqual(at(100, "once"), 0, "once rests at its start")
    }

    /// In a box of a set width it was cut to fit, so there was nothing to slide.
    func testATextThatSlidesIsSetWhole() throws {
        func title(_ words: String, _ more: [String: Any]) throws -> PlexampSceneNode {
            let text: [String: Any] = ["type": "text", "text": words, "size": 20, "style": ["width": 100]].merging(more) { $1 }
            let json: [String: Any] = ["format": 0, "name": "Slide", "root": ["type": "box", "children": [text]]]
            let skin = try PlexampSkin(package: PlexampSkinPackage(url: URL(fileURLWithPath: "/slide.json"), name: "Slide", json: json, root: nil))
            return PlexampScene(skin: skin, tree: try skin.tree(PlexampTreeVariant()).root, size: CGSize(width: 300, height: 300),
                                content: PlexampSkinContent(), pixelRatio: 1).root.children[0]
        }
        let words = "A title much too long for its box"
        let slides = try title(words, ["scroll": "bounce"]), cut = try title(words, [:])
        XCTAssertGreaterThan(try XCTUnwrap(slides.text).size.width, 250)
        XCTAssertEqual(slides.frame.width, 100, accuracy: 0.5)
        XCTAssertLessThanOrEqual(try XCTUnwrap(cut.text).size.width, 100)
        XCTAssertFalse(try XCTUnwrap(slides.text).startsAtRight(words))
        let hebrew = "1. \u{5E9}\u{5DC}\u{5D5}\u{5DD} abc"
        XCTAssertTrue(try XCTUnwrap(title(hebrew, ["scroll": "loop"]).text).startsAtRight(hebrew))
    }

    /// A card turned an eighth about y, seen from 400 points: its far (right) edge drawn shorter.
    func testATurnedCardIsNarrowerOnItsFarSide() throws {
        let json: [String: Any] = ["format": 0, "name": "Turn", "root": [
            "type": "box", "fill": "#000000", "style": ["flex": 1, "alignItems": "center", "justifyContent": "center"],
            "children": [["type": "box", "fill": "#ffffff", "rotateY": 0.125, "perspective": 400,
                          "style": ["width": 200, "height": 200]]]]]
        let skin = try PlexampSkin(package: PlexampSkinPackage(url: URL(fileURLWithPath: "/turn.json"), name: "Turn", json: json, root: nil))
        // The turn is warped on the GPU.
        let stage = PlexampSkinStage(skin: skin)
        let image = try XCTUnwrap(stage.frame(window: CGSize(width: 400, height: 400), pixelRatio: 1))
        let data = try XCTUnwrap(image.dataProvider?.data as Data?)
        let row = image.bytesPerRow
        func height(atX x: Int) -> Int { (0..<image.height).filter { data[$0 * row + x * 4] > 128 }.count }
        let lit = (0..<image.width).filter { height(atX: $0) > 0 }
        let left = try XCTUnwrap(lit.first), right = try XCTUnwrap(lit.last)
        XCTAssertLessThan(right - left, 190, "foreshortened")
        XCTAssertGreaterThan(height(atX: left + 2), height(atX: right - 2) + 20, "the right edge is further away")
    }

    /// `step` and `baselineGrid` (skins.md § *A baseline grid*): Liquid's caption rhythm.
    func testSteppedTextsSitOnTheirBaselines() throws {
        let json: [String: Any] = ["format": 0, "name": "Steps", "root": [
            "type": "box", "style": ["flex": 1, "paddingTop": 7], "baselineGrid": 4, "children": [
                ["type": "text", "text": "Title", "size": 34, "lineHeight": 40],
                ["type": "text", "text": "Artist", "size": 17, "lineHeight": 24, "step": 28]]]]
        let skin = try PlexampSkin(package: PlexampSkinPackage(url: URL(fileURLWithPath: "/steps.json"), name: "Steps", json: json, root: nil))
        let tree = try skin.tree(PlexampTreeVariant())
        let scene = PlexampScene(skin: skin, tree: tree.root, size: CGSize(width: 300, height: 300), content: PlexampSkinContent(), pixelRatio: 2)
        let title = scene.root.children[0], artist = scene.root.children[1]
        let titleBase = title.frame.minY + title.text!.firstBaseline
        let artistBase = artist.frame.minY + artist.text!.firstBaseline
        let r = titleBase.truncatingRemainder(dividingBy: 4)
        XCTAssertLessThan(min(r, 4 - r), 0.51, "the first baseline is on the grid (to Yoga's half-point rounding)")
        XCTAssertEqual(artistBase - titleBase, 28, accuracy: 0.51, "the next one step below it")
    }

    private func scene(_ root: [String: Any], topInset: CGFloat = 0) throws -> PlexampSceneNode {
        let skin = try PlexampSkin(package: PlexampSkinPackage(url: URL(fileURLWithPath: "/l.json"), name: "l", json: ["format": 0, "name": "l", "root": root], root: nil))
        return PlexampScene(skin: skin, tree: try skin.tree(PlexampTreeVariant()).root, size: CGSize(width: 400, height: 300), content: PlexampSkinContent(),
                            pixelRatio: 2, topInset: topInset).root
    }

    /// TT Yellow's caption in Plexamp: each step is from the line above as it ends up, not pushed down by that one's own step again.
    func testStepsDownAColumnDontAddUp() throws {
        func text(_ words: String, _ step: Int) -> [String: Any] { ["type": "text", "text": words, "size": 15, "lineHeight": 20, "step": step] }
        let caption: [String: Any] = ["type": "box", "children": [["type": "text", "text": "Title", "size": 22, "lineHeight": 28], text("Artist", 40), text("Album", 30)]]
        let root = try scene(["type": "box", "children": [caption, text("After", 50)]])
        let lines = root.children[0].children + [root.children[1]]
        let bases = lines.map { $0.frame.minY + $0.text!.firstBaseline }
        XCTAssertEqual(bases[1] - bases[0], 40, accuracy: 0.51)
        XCTAssertEqual(bases[2] - bases[1], 30, accuracy: 0.51)
        XCTAssertEqual(bases[3] - bases[2], 50, accuracy: 0.51)
    }

    /// A text after a box of a fixed height: the box keeps its size, so the text after it steps from the box's last line
    /// by its own step, not by the step that went on inside the box.
    func testAFixedBoxDoesNotPushWhatFollowsIt() throws {
        func text(_ words: String, _ step: Int?) -> [String: Any] {
            var t: [String: Any] = ["type": "text", "text": words, "size": 15, "lineHeight": 20]
            if let step { t["step"] = step }
            return t
        }
        let box: [String: Any] = ["type": "box", "style": ["height": 100], "children": [text("A", nil), text("B", 40)]]
        let root = try scene(["type": "box", "children": [box, text("C", 30)]])
        let lines = root.children[0].children + [root.children[1]]
        let bases = lines.map { $0.frame.minY + $0.text!.firstBaseline }
        XCTAssertEqual(bases[1] - bases[0], 40, accuracy: 0.51)
        XCTAssertEqual(bases[2] - bases[1], 30, accuracy: 0.51)
    }

    /// Two boxes of a set height in a row: the second doesn't carry the push that went on inside the first.
    func testTwoFixedBoxesDontPushWhatFollowsThem() throws {
        func text(_ words: String, _ step: Int?) -> [String: Any] {
            var t: [String: Any] = ["type": "text", "text": words, "size": 15, "lineHeight": 20]
            if let step { t["step"] = step }
            return t
        }
        let first: [String: Any] = ["type": "box", "style": ["height": 100], "children": [text("A", nil), text("B", 40)]]
        let second: [String: Any] = ["type": "box", "style": ["height": 100], "children": [text("C", 30)]]
        let root = try scene(["type": "box", "children": [first, second, text("D", 30)]])
        let lines = root.children[0].children + root.children[1].children + [root.children[2]]
        let bases = lines.map { $0.frame.minY + $0.text!.firstBaseline }
        XCTAssertEqual(bases[1] - bases[0], 40, accuracy: 0.51)
        XCTAssertEqual(bases[2] - bases[1], 30, accuracy: 0.51)
        XCTAssertEqual(bases[3] - bases[2], 30, accuracy: 0.51)
    }

    /// As Plexamp 5.1.0-beta.6 lays out a probe skin: no other key without a picture of its own takes room.
    func testAShuffleOrRepeatKeyWithoutChildrenIsAFingertipAcross() throws {
        func key(_ action: String, _ style: [String: Any] = [:]) -> [String: Any] { ["type": "button", "action": action, "size": 18, "style": style] }
        let root = try scene(["type": "box", "style": ["alignItems": "flex-start"],
                              "children": [key("shuffle"), key("repeat"), key("shuffle", ["width": 20]), key("menu")]])
        for (node, size) in zip(root.children, [CGSize(width: 44, height: 44), CGSize(width: 44, height: 44), CGSize(width: 20, height: 44), .zero]) {
            XCTAssertEqual(node.frame.width, size.width, accuracy: 0.5)
            XCTAssertEqual(node.frame.height, size.height, accuracy: 0.5)
        }
    }

    func testShuffleOnIsADotUnderTheKey() throws {
        let json: [String: Any] = ["format": 0, "name": "d", "landscape": "root", "root": ["type": "box", "fill": "#000000", "style": ["flex": 1, "alignItems": "flex-start"],
                                   "children": [["type": "button", "action": "shuffle", "color": "#ffffff", "size": 10]]]]
        for on in [false, true] {
            let stage = PlexampSkinStage(skin: try PlexampSkin(package: PlexampSkinPackage(url: URL(fileURLWithPath: "/d.json"), name: "d", json: json, root: nil)), shaders: nil)
            stage.machine.inputs["shuffled"] = .bool(on)
            let image = try XCTUnwrap(stage.frame(window: CGSize(width: 600, height: 600), pixelRatio: 1))
            let scale = try XCTUnwrap(stage.layout).metrics.scale
            let dot = try XCTUnwrap(image.cropping(to: CGRect(x: 22 * scale - 1, y: 37 * scale - 1, width: 2, height: 2).integral))
            var pixel = [UInt8](repeating: 0, count: 4)
            let context = try XCTUnwrap(CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(dot, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            XCTAssertEqual(pixel[0] > 128, on)
        }
    }

    func testASafeNodeKeepsItsOwnVerticalPadding() throws {
        let root = try scene(["type": "box", "safe": "both", "style": ["flex": 1, "paddingVertical": 40], "children": [["type": "box", "style": ["height": 10]]]], topInset: 28)
        XCTAssertEqual(root.children[0].frame.minY, 68, accuracy: 0.5)
    }

    func testAnAbsoluteChildTakesNoGap() throws {
        let behind: [String: Any] = ["type": "box", "style": ["position": "absolute", "left": 0, "top": 0, "width": 5, "height": 5]]
        let grows: [String: Any] = ["type": "box", "style": ["flex": 1]], fixed: [String: Any] = ["type": "box", "style": ["width": 100]]
        let root = try scene(["type": "box", "style": ["width": 400, "height": 50, "flexDirection": "row", "gap": 40], "children": [behind, grows, fixed, behind]])
        XCTAssertEqual(root.children[1].frame.width, root.frame.width - 140, accuracy: 0.5)
        XCTAssertEqual(root.children[2].frame.maxX, root.frame.width, accuracy: 0.5)
        let shrunk = try scene(["type": "box", "style": ["alignItems": "flex-start"], "children": [
            ["type": "box", "style": ["flexDirection": "row", "gap": 40], "children": [fixed, fixed, behind]]]])
        XCTAssertEqual(shrunk.children[0].frame.width, 240, accuracy: 0.5)
    }

    /// `"aspectRatio": "art"` (skins.md § Inputs) sizes a box by the cover's shape without `contain` too: Lucid's
    /// cover box, `height: 100%` and nothing else across, laid out with no width before.
    func testArtAspectSizesABox() throws {
        let json: [String: Any] = ["format": 0, "name": "Aspect", "root": [
            "type": "box", "style": ["flex": 1, "flexDirection": "row"], "children": [
                ["type": "box", "style": ["height": "100%", "aspectRatio": "art"]]]]]
        let skin = try PlexampSkin(package: PlexampSkinPackage(url: URL(fileURLWithPath: "/aspect.json"), name: "Aspect", json: json, root: nil))
        let tree = try skin.tree(PlexampTreeVariant())
        skin.machine.inputs["artAspect"] = .float(1.5)
        let scene = PlexampScene(skin: skin, tree: tree.root, size: CGSize(width: 400, height: 100), content: PlexampSkinContent(), pixelRatio: 1)
        XCTAssertEqual(scene.root.children[0].frame.width, 150, accuracy: 0.5)
    }

    /// The 3D turn's warp: the map takes each corner to its partner and a point between them where a
    /// projective map puts it.
    func testHomographyMapsCorners() throws {
        let from = [CGPoint(x: 10, y: 20), CGPoint(x: 110, y: 30), CGPoint(x: 100, y: 120), CGPoint(x: 5, y: 100)]
        let to = [CGPoint(x: 0, y: 0), CGPoint(x: 200, y: 0), CGPoint(x: 200, y: 160), CGPoint(x: 0, y: 160)]
        let h = try XCTUnwrap(PlexampPerspective.homography(from: from, to: to))
        func apply(_ p: CGPoint) -> CGPoint {
            let q = h * SIMD3<Float>(Float(p.x), Float(p.y), 1)
            return CGPoint(x: CGFloat(q.x / q.z), y: CGFloat(q.y / q.z))
        }
        for (a, b) in zip(from, to) {
            XCTAssertEqual(apply(a).x, b.x, accuracy: 0.01)
            XCTAssertEqual(apply(a).y, b.y, accuracy: 0.01)
        }
        // A square onto itself shifted: an affine map, so the centre goes to the centre.
        let square = [CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0), CGPoint(x: 10, y: 10), CGPoint(x: 0, y: 10)]
        let moved = try XCTUnwrap(PlexampPerspective.homography(from: square, to: square.map { CGPoint(x: $0.x + 3, y: $0.y - 2) }))
        let c = moved * SIMD3<Float>(5, 5, 1)
        XCTAssertEqual(c.x / c.z, 8, accuracy: 0.001)
        XCTAssertEqual(c.y / c.z, 3, accuracy: 0.001)
        XCTAssertNil(PlexampPerspective.homography(from: Array(repeating: .zero, count: 4), to: to), "degenerate corners")
    }
}
