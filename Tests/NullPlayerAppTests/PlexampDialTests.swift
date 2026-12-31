import AppKit
import XCTest
@testable import NullPlayer

/// Dials dragged with the mouse in the player's own view. The numbers are Plexamp 5.1.0-beta.6's for the same drags.
@MainActor
final class PlexampDialTests: XCTestCase {
    private var view: PlexampSkinMainView!
    private var window: NSWindow!

    override func setUp() async throws {
        PlexampSkinHost.registerDefaults()
        view = PlexampSkinMainView(frame: NSRect(x: 0, y: 0, width: 960, height: 640))
        window = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = view
        func box(_ w: Int, _ h: Int) -> [String: Any] { ["type": "box", "fill": "#808080", "style": ["width": w, "height": h]] }
        func dial(_ name: String, _ x: Int, _ y: Int, _ w: Int, _ h: Int, _ keys: [String: Any], inside: [[String: Any]] = []) -> [String: Any] {
            var d: [String: Any] = ["type": "dial", "as": name, "label": name, "targets": "var:\(name)",
                                    "style": ["position": "absolute", "left": x, "top": y, "width": w, "height": h], "children": [box(w, h)] + inside]
            d.merge(keys) { $1 }
            return d
        }
        let key: [String: Any] = ["type": "button", "action": "none", "label": "key", "children": [box(200, 40)],
                                  "style": ["position": "absolute", "left": 0, "top": 0, "width": 200, "height": 40]]
        let names = ["across", "back", "down", "held", "keyed", "ring", "fine"]
        let skin: [String: Any] = [
            "format": 0, "name": "Dials", "author": ["name": "NullPlayer"], "scale": false, "landscape": "root",
            "program": names.map { "state float \($0);" }.joined() + " state float mode = 1.0; void frame() { \(names.map { "\($0) = \($0);" }.joined()) }",
            "root": ["type": "box", "style": ["width": "100%", "height": "100%"], "children": [
                dial("across", 40, 60, 400, 40, ["motion": "horizontal"]),
                dial("back", 40, 120, 400, 40, ["motion": "horizontal", "reverse": true, "detent": 8]),
                dial("held", 40, 180, 400, 40, ["motion": "horizontal", "min": 0, "max": 3]),
                dial("keyed", 40, 240, 400, 40, ["motion": "horizontal"], inside: [key]),
                dial("down", 880, 60, 60, 400, ["motion": "vertical", "detent": 10]),
                dial("ring", 40, 310, 300, 300, ["detent": 0.05, "inner": 0.5]),
                dial("fine", 500, 310, 300, 300, ["targets": ["var:ring", "var:fine"], "select": "mode", "detent": [0.5, 0.1], "reverse": true]),
            ] as [Any]] as [String: Any],
        ]
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("dials-\(UUID().uuidString).json")
        try JSONSerialization.data(withJSONObject: skin).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        view.skin = try PlexampSkin(url: url)
        view.drawFrame(waiting: true)
        view.drawFrame(waiting: true)
    }

    private func value(_ name: String) throws -> Double {
        view.drawFrame(waiting: true)
        return try XCTUnwrap(view.skin).machine[name].number
    }

    /// Drags through `points`, in the skin's own points, twenty moves to each.
    private func drag(_ points: [CGPoint]) throws {
        let layout = try XCTUnwrap(view.shown).layout, s = layout.scale
        func event(_ type: NSEvent.EventType, _ p: CGPoint) throws -> NSEvent {
            let at = view.convert(NSPoint(x: layout.player.minX + p.x * s, y: layout.player.minY + p.y * s), to: nil)
            return try XCTUnwrap(NSEvent.mouseEvent(with: type, location: at, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                                    context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        }
        view.mouseDown(with: try event(.leftMouseDown, points[0]))
        for (a, b) in zip(points, points.dropFirst()) {
            for k in 1...20 {
                let t = CGFloat(k) / 20
                view.mouseDragged(with: try event(.leftMouseDragged, CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)))
            }
        }
        view.mouseUp(with: try event(.leftMouseUp, points[points.count - 1]))
    }

    private func across(_ x: CGFloat, _ to: CGFloat, y: CGFloat) -> [CGPoint] { [CGPoint(x: x, y: y), CGPoint(x: to, y: y)] }

    func testAStripStepsAlongItself() throws {
        try drag(across(100, 220, y: 80))
        XCTAssertEqual(try value("across"), 9, "12 points a step")
        XCTAssertEqual(try value("dialTurn"), 9.5, accuracy: 0.01, "a part of a step counts too")
        XCTAssertEqual(try value("dialAt"), 0.45, accuracy: 0.01)
        try drag(across(220, 160, y: 80))
        XCTAssertEqual(try value("across"), 5, "and back")
        try drag([CGPoint(x: 910, y: 100), CGPoint(x: 910, y: 200)])
        XCTAssertEqual(try value("down"), 9, "down steps up")
    }

    func testReverseStepsTheOtherWay() throws {
        try drag(across(100, 180, y: 140))
        XCTAssertEqual(try value("back"), -9)
    }

    func testAVariableStaysWithinItsLimits() throws {
        try drag(across(100, 220, y: 200))
        XCTAssertEqual(try value("held"), 3)
        try drag(across(220, 184, y: 200))
        XCTAssertEqual(try value("held"), 1)
    }

    func testADragFromAKeyOnADialTurnsTheDial() throws {
        try drag(across(60, 120, y: 260))
        XCTAssertEqual(try value("keyed"), 4)
    }

    func testTheWheelTurnsADialFromAKeyOnIt() throws {
        let layout = try XCTUnwrap(view.shown).layout, s = layout.scale
        let wheel = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: 1, wheel2: 0, wheel3: 0))
        let at = window.convertPoint(toScreen: view.convert(NSPoint(x: layout.player.minX + 60 * s, y: layout.player.minY + 260 * s), to: nil))
        wheel.location = CGPoint(x: at.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - at.y)
        let event = try XCTUnwrap(NSEvent(cgEvent: wheel))
        try XCTSkipUnless(event.window == nil, "the event found a window of its own")
        view.scrollWheel(with: event)
        XCTAssertEqual(abs(try value("keyed")), 1)
    }

    func testARingStepsByItsDetentAndNotFromItsHole() throws {
        func quarter(_ cx: CGFloat, _ r: CGFloat) -> [CGPoint] {
            (0...4).map { CGPoint(x: cx + r * sin(CGFloat($0) * .pi / 8), y: 460 - r * cos(CGFloat($0) * .pi / 8)) }
        }
        try drag(quarter(190, 130))
        XCTAssertEqual(try value("ring"), 4, "a quarter turn, 20 steps to a turn")
        try drag(quarter(190, 70))
        XCTAssertEqual(try value("ring"), 4, "inside the hole, half the radius")
        try drag(quarter(650, 130))
        XCTAssertEqual(try value("fine"), -2, "the target `select` picks, by its own detent, reversed")
        XCTAssertEqual(try value("ring"), 4)
    }

    /// A dial turning something no dial can is refused at load, not left to do nothing at each step.
    func testAnUnknownTargetRefusesTheSkin() throws {
        let skin: [String: Any] = [
            "format": 0, "name": "Bad", "author": ["name": "NullPlayer"], "scale": false, "landscape": "root",
            "root": ["type": "box", "style": ["width": "100%", "height": "100%"], "children": [
                ["type": "dial", "targets": "bogus", "style": ["position": "absolute", "left": 0, "top": 0, "width": 100, "height": 100]],
            ] as [Any]] as [String: Any],
        ]
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("dial-bogus-\(UUID().uuidString).json")
        try JSONSerialization.data(withJSONObject: skin).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertThrowsError(try PlexampSkin(url: url))
    }
}
