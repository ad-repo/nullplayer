import XCTest
@testable import NullPlayer

/// What a node hands to its children as it is drawn, and what stays its own.
final class PlexampDrawContextTests: XCTestCase {
    private func stage(_ json: [String: Any]) throws -> PlexampSkinStage {
        PlexampSkinStage(skin: try PlexampSkin(package: PlexampSkinPackage(url: URL(fileURLWithPath: "/draw.json"), name: "Draw", json: json, root: nil)))
    }

    private func pixel(_ image: CGImage, _ x: Int, _ y: Int) throws -> [UInt8] {
        let data = try XCTUnwrap(image.dataProvider?.data as Data?)
        let i = y * image.bytesPerRow + x * 4
        return Array(data[(data.startIndex + i)..<(data.startIndex + i + 3)])
    }

    /// Under the pointer a control and everything in it is `hovered`; the control beside it isn't.
    func testHoverReachesAControlsChildrenAndNoFurther() throws {
        let dot: [String: Any] = ["type": "box", "fill": "#000000", "hovered": ["fill": "#FF0000"], "style": ["width": 20, "height": 20]]
        let key: [String: Any] = ["type": "button", "action": "next", "style": ["width": 50, "height": 50], "children": [dot]]
        let stage = try stage(["format": 0, "name": "Draw", "scale": false,
                               "root": ["type": "box", "style": ["flex": 1, "flexDirection": "row"], "children": [key, key]]])
        let size = CGSize(width: 100, height: 100)
        _ = stage.frame(window: size, pixelRatio: 1)
        stage.renderer.hoveredControl = PlexampRenderer.key(try XCTUnwrap(stage.lastScene).root.children[0])
        // The colour eases in over 0.15 s.
        var image: CGImage?
        for t in [1.0, 2] { stage.machine.inputs["realTime"] = .float(t); image = stage.frame(window: size, pixelRatio: 1) }
        XCTAssertEqual(try pixel(XCTUnwrap(image), 10, 10), [255, 0, 0])
        XCTAssertEqual(try pixel(XCTUnwrap(image), 60, 10), [0, 0, 0])
    }

    private let cover: [String: Any] = ["position": "absolute", "left": 0, "top": 0, "right": 0, "bottom": 0]

    /// Beside its queue a skin's backdrop is the window's, behind the player too, so a mark in its middle is in the window's
    /// (Plexamp's Apollonian, Indra); one whose queue has its own ground keeps it in the player's part.
    func testTheBackdropBesideAQueueIsTheWindows() throws {
        for (backdrop, x) in [("continue", 500), ("scrim", 500), ("own", 310)] {
            let mark: [String: Any] = ["type": "box", "fill": "#ff0000", "style": ["width": 20, "height": 20]]
            let stage = try stage(["format": 0, "name": "Draw", "scale": false, "queueAt": "right", "queueWidth": 380, "queueBackdrop": backdrop,
                                   "root": ["type": "box", "style": ["flex": 1], "children": [
                                       ["type": "box", "as": "ground", "style": cover.merging(["alignItems": "center"]) { $1 }, "children": [mark]]]],
                                   "below": ["type": "box", "style": ["flex": 1]]])
            let image = try XCTUnwrap(stage.frame(window: CGSize(width: 1_000, height: 400), pixelRatio: 1))
            XCTAssertEqual(try pixel(image, x, 10), [255, 0, 0], backdrop)
            XCTAssertEqual(try pixel(image, 810 - x, 10), [0, 0, 0], backdrop)
            XCTAssertEqual(stage.machine["groundW"].number, backdrop == "own" ? 620 : 1_000, "its place is where it is drawn")
        }
    }

    /// Beside its queue a feedback in the backdrop is drawn once a frame, the window's size, and keeps its trail; a new size
    /// starts it afresh, unless it persists (Marble's sheet, poured once a track).
    func testAFeedbackKeepsItsFrameThroughAResizeOnlyIfItPersists() throws {
        for persists in [false, true] {
            let stage = try stage(["format": 0, "name": "Draw", "scale": false, "queueAt": "right", "program": "state float on; void main() { on = time < 1.0 ? 1.0 : 0.0; }",
                                   "root": ["type": "box", "style": ["flex": 1], "children": [
                                       ["type": "feedback", "decay": 1, "persist": persists, "style": cover, "children": [
                                           ["type": "box", "fill": "#ff0000", "opacity": "=on", "style": cover]]]]],
                                   "below": ["type": "box", "style": ["flex": 1]]])
            stage.machine.inputs["time"] = .float(0)
            _ = stage.frame(window: CGSize(width: 1_000, height: 400), pixelRatio: 1)
            XCTAssertEqual(stage.renderer.effects.frames.values.map(\.image.width), [1_000])
            stage.machine.inputs["time"] = .float(2)
            XCTAssertEqual(try pixel(XCTUnwrap(stage.frame(window: CGSize(width: 1_000, height: 400), pixelRatio: 1)), 10, 10), [255, 0, 0])
            XCTAssertEqual(try pixel(XCTUnwrap(stage.frame(window: CGSize(width: 1_100, height: 450), pixelRatio: 1)), 10, 10), persists ? [255, 0, 0] : [0, 0, 0])
        }
    }

    /// A live resize draws at 1x on a 2x screen. What a persisting feedback painted before is as sharp after it, and what it painted
    /// meanwhile stays; one that doesn't persist goes on as well, or its trail would be gone on a 1x screen.
    func testAFeedbackDrawnAtALowerDensityGoesOnAndKeepsItsDetail() throws {
        func box(_ left: Double, _ width: Double, from: Int) -> [String: Any] {
            ["type": "box", "fill": "#ff0000", "opacity": "=time >= \(from).0 && time < \(from + 1).0 ? 1.0 : 0.0", "style": ["position": "absolute", "left": left, "top": 0, "width": width, "height": 4]]
        }
        for persists in [true, false] {
            let stage = try stage(["format": 0, "name": "Draw", "scale": false, "root": ["type": "box", "style": ["flex": 1], "children": [
                ["type": "feedback", "decay": 1, "persist": persists, "style": cover, "children": [box(0, 0.5, from: 0), box(20, 4, from: 2)]]]]])
            func draw(at time: Double, _ ratio: Double) throws -> CGImage {
                stage.machine.inputs["time"] = .float(time)
                return try XCTUnwrap(stage.frame(window: CGSize(width: 400, height: 400), pixelRatio: ratio))
            }
            XCTAssertEqual(try pixel(draw(at: 0, 2), 0, 0), [255, 0, 0])
            _ = try draw(at: 2, 1)
            XCTAssertEqual(try pixel(draw(at: 4, 1), 21, 1), [255, 0, 0], "painted at 1x, and there in the next frame")
            XCTAssertEqual(try pixel(draw(at: 4, 2), 0, 0), persists ? [255, 0, 0] : [0, 0, 0])
        }
    }

    /// A persisting feedback painted at 2x on a full window keeps its picture when the window grows to 4K at 1x: its density is
    /// bounded to the image-size limit rather than dropping the picture.
    func testAPersistingFeedbackKeepsItsPictureWhenItsDensityWouldBreakTheLimit() throws {
        let stage = try stage(["format": 0, "name": "Draw", "scale": false, "root": ["type": "box", "style": ["flex": 1], "children": [
            ["type": "feedback", "decay": 1, "persist": true, "style": ["flex": 1], "children": [
                ["type": "box", "fill": "#ff0000", "opacity": "=time < 1.0 ? 1.0 : 0.0", "style": ["flex": 1]]]]]]])
        func pixel(_ image: CGImage, _ x: Int, _ y: Int) throws -> [UInt8] {
            let data = try XCTUnwrap(image.dataProvider?.data as Data?)
            let i = y * image.bytesPerRow + x * 4
            return Array(data[(data.startIndex + i)..<(data.startIndex + i + 3)])
        }
        stage.machine.inputs["time"] = .float(0)
        _ = stage.frame(window: CGSize(width: 1_920, height: 1_080), pixelRatio: 2)
        stage.machine.inputs["time"] = .float(2)
        let image = try XCTUnwrap(stage.frame(window: CGSize(width: 3_840, height: 2_160), pixelRatio: 1))
        XCTAssertEqual(try pixel(image, 10, 10), [255, 0, 0], "the picture painted at 2x is kept through the resize")
    }
}
