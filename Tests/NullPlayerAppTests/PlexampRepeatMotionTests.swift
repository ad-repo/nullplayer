import CoreGraphics
import XCTest
@testable import NullPlayer

/// P27: a queue's rows move as the list does (skins.md § `repeat`: `animate`, 0.3 s by default).
final class PlexampRepeatMotionTests: XCTestCase {
    /// A queue of boxes 40 points tall from the playing entry on, entry 2 red: when the queue moves on a track
    /// the red row glides up a row, partway there mid-move and exactly there once it's over.
    func testARowGlidesToItsNewPlace() throws {
        let row: [String: Any] = ["type": "box", "fill": "=item.queueIndex == 2 ? #ff0000 : #202020", "style": ["height": 40]]
        let json: [String: Any] = ["format": 0, "name": "Glide", "root": ["type": "box", "style": ["flex": 1]],
                                   "below": ["type": "box", "style": ["flex": 1],
                                             "children": [["type": "repeat", "of": "queue", "from": "current", "count": 4, "item": row]]]]
        let skin = try PlexampSkin(package: PlexampSkinPackage(url: URL(fileURLWithPath: "/glide.json"), name: "Glide", json: json, root: nil))
        let stage = PlexampSkinStage(skin: skin)
        var content = PlexampSkinContent()
        content.queue = (0..<6).map { .init(title: "T\($0)", artist: "A", album: "B", duration: 200, rating: -1, albumID: 1, artistID: 1, cover: nil) }
        content.current = 0
        stage.content = content
        let m = stage.machine
        m.inputs["beside"] = .bool(true)
        let size = CGSize(width: 900, height: 600)
        func redY(at t: Double) throws -> CGFloat {
            m.inputs["realTime"] = .float(t)
            let image = try XCTUnwrap(stage.frame(window: size, pixelRatio: 1))
            let column = try XCTUnwrap(stage.layout?.column)
            let data = try XCTUnwrap(image.dataProvider?.data as Data?)
            let x = Int(column.midX), row = image.bytesPerRow
            let ys = (0..<image.height).filter { y in data[y * row + x * 4] > 200 && data[y * row + x * 4 + 2] < 60 }
            return CGFloat(try XCTUnwrap(ys.first))
        }
        let before = try redY(at: 10)
        _ = try redY(at: 10.5)
        content.current = 1
        stage.content = content
        // The frame the move is seen on starts it from the old place; 0.15 s on it's partway.
        _ = try redY(at: 10.6)
        let mid = try redY(at: 10.75), after = try redY(at: 11.5)
        let step = before - after
        XCTAssertGreaterThan(step, 20, "the red row moved up a row in the end")
        XCTAssertGreaterThan(mid, after + 2, "0.15 s in, it is still on its way")
        XCTAssertLessThan(mid, before - 2, "but already left its old place")
    }

    /// A node that comes in with `animate` as its `when` turns on fades out the same way as it turns off.
    func testAnAnimatedNodeFadesOutAsItsWhenTurnsOff() throws {
        let json: [String: Any] = ["format": 0, "name": "Exit", "root": ["type": "box", "fill": "#000000", "style": ["flex": 1], "children": [
            ["type": "box", "fill": "#ff0000", "when": "=playing", "animate": true, "style": ["width": 100, "height": 100]]]]]
        let skin = try PlexampSkin(package: PlexampSkinPackage(url: URL(fileURLWithPath: "/exit.json"), name: "Exit", json: json, root: nil))
        let stage = PlexampSkinStage(skin: skin)
        let m = stage.machine
        func red(at time: Double) throws -> Int {
            m.inputs["realTime"] = .float(time)
            let image = try XCTUnwrap(stage.frame(window: CGSize(width: 300, height: 300), pixelRatio: 1))
            let data = try XCTUnwrap(image.dataProvider?.data as Data?)
            return Int(data[50 * image.bytesPerRow + 50 * 4])
        }
        m.inputs["playing"] = .bool(true)
        _ = try red(at: 10); XCTAssertGreaterThan(try red(at: 11), 240, "shown")
        m.inputs["playing"] = .bool(false)
        let start = try red(at: 11.05), mid = try red(at: 11.2), gone = try red(at: 11.6)
        XCTAssertGreaterThan(start, 200, "the frame it turns off on still shows it")
        XCTAssertTrue((40...215).contains(mid), "halfway out it is half there: \(mid)")
        XCTAssertLessThan(gone, 10, "and then gone")
    }
}
