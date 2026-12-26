import AppKit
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
        let stars = (1...5).map { PlexampRatingWidget.star(at: CGPoint(x: PlexampRatingWidget.cell($0, in: frame).midX, y: frame.midY), in: frame) }
        XCTAssertEqual(stars, [1, 2, 3, 4, 5])
        XCTAssertEqual(PlexampRatingWidget.star(at: CGPoint(x: frame.midX, y: frame.midY), in: frame), 3)
        XCTAssertNil(PlexampRatingWidget.star(at: CGPoint(x: frame.minX + 4, y: frame.midY), in: frame))
        XCTAssertEqual((view.accessibilityChildren()?.first as? NSAccessibilityElement)?.accessibilityLabel(), "Rating")
    }
}
