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
}
