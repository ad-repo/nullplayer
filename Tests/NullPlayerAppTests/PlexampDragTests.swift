import AppKit
import XCTest
@testable import NullPlayer

/// Presses on nodes drawn moved from where layout put them, and nodes with `drag`. The numbers are Plexamp 5.1.0-beta.6's for
/// the same skin and the same presses.
@MainActor
final class PlexampDragTests: XCTestCase {
    private var view: PlexampSkinMainView!
    private var window: NSWindow!

    override func setUp() async throws {
        PlexampSkinHost.registerDefaults()
        view = PlexampSkinMainView(frame: NSRect(x: 0, y: 0, width: 960, height: 640))
        window = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = view
        func box(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ keys: [String: Any], inside: [[String: Any]] = []) -> [String: Any] {
            ["type": "box", "children": inside, "style": ["position": "absolute", "left": x, "top": y, "width": w, "height": h]].merging(keys) { $1 }
        }
        func key(_ name: String) -> [String: Any] { ["as": name, "role": "button", "label": name] }
        let keys = ["small", "moved", "big", "turned", "inTurned", "onDrag", "under", "shifted", "unseen"]
        let skin: [String: Any] = [
            "format": 0, "name": "Drags", "author": ["name": "NullPlayer"], "scale": false, "landscape": "root",
            "program": """
                state float \(keys.map { "\($0)N" }.joined(separator: ", ")), px, py, moves, released, heldId, lastId, u, v, ends, turn, relX;
                void onTap(Tap t) {
                  \(keys.map { "if (t.node == nodes.\($0)) { \($0)N += 1.0; }" }.joined(separator: "\n"))
                  px = t.pos.x; py = t.pos.y;
                }
                void onDrag(Drag d) { if (d.node == nodes.plain || d.node == nodes.tall) { moves += 1.0; } heldId = float(drag.id); }
                void onRelease(Drag d) { released += 1.0; lastId = float(drag.id); u = d.uv.x; v = d.uv.y; relX = d.pos.x; }
                void main() { if (drag.ended) { ends += 1.0; } }
                """,
            "root": ["type": "box", "style": ["width": "100%", "height": "100%"], "children": [
                box(40, 60, 200, 200, ["scale": 0.5], inside: [box(0, 0, 60, 60, key("small"))]),
                box(300, 60, 100, 100, key("moved").merging(["translateX": 150]) { $1 }),
                box(60, 340, 80, 80, key("big").merging(["scale": 2]) { $1 }),
                box(300, 300, 160, 40, key("turned").merging(["rotate": 0.25]) { $1 }),
                box(500, 300, 160, 100, ["rotate": 0.25], inside: [box(0, 0, 40, 100, key("inTurned"))]),
                box(660, 60, 200, 100, ["as": "plain", "drag": 3], inside: [box(0, 0, 60, 60, key("onDrag"))]),
                box(660, 200, 60, 60, key("under")),
                box(640, 200, 120, 40, ["drag": true]),
                box(700, 440, 160, 40, ["as": "tall", "drag": 4, "rotate": 0.25]),
                box(300, 480, 200, 100, ["scale": 0.5], inside: [
                    ["type": "dial", "as": "dial", "label": "dial", "motion": "horizontal", "targets": "var:turn",
                     "style": ["position": "absolute", "left": 0, "top": 0, "width": 200, "height": 100]]]),
                box(660, 500, 100, 40, key("shifted").merging(["translateX": "=self.w - 100"]) { $1 }),
                box(20, 500, 60, 40, ["drag": true, "translateX": 200]),
                box(400, 410, 200, 40, ["drag": 5, "dragSeek": "=self.w / 1000"]),
                box(20, 560, 60, 40, key("unseen").merging(["opacity": 0, "translateX": 120]) { $1 }),
                box(480, 200, 120, 40, ["drag": 6, "axis": "x"]),
                // Rotated, so its frame and its drag reach part: the end of the bar is drawn past its unrotated frame.
                box(150, 590, 120, 30, ["drag": 7, "axis": "x", "rotate": 0.25]),
                // Last drawn, so `self` is this 300-point box for every node drawn before it.
                box(600, 560, 300, 30, [:]),
            ] as [Any]] as [String: Any],
        ]
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("drags-\(UUID().uuidString).json")
        try JSONSerialization.data(withJSONObject: skin).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        view.skin = try PlexampSkin(url: url)
        view.drawFrame(waiting: true)
        view.drawFrame(waiting: true)
    }

    private func value(_ name: String) throws -> Double { try XCTUnwrap(view.skin).machine[name].number }

    /// A mouse event at `p`, in the skin's points of the player as it is laid out now.
    private func mouse(_ type: NSEvent.EventType, _ p: CGPoint) throws -> NSEvent {
        let layout = try XCTUnwrap(view.shown).layout, s = layout.scale
        let at = view.convert(NSPoint(x: layout.player.minX + p.x * s, y: layout.player.minY + p.y * s), to: nil)
        return try XCTUnwrap(NSEvent.mouseEvent(with: type, location: at, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                                context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
    }

    /// A press at the first point, twenty moves to the second if there is one, and the release, all in the skin's points.
    private func press(_ a: CGPoint, to b: CGPoint? = nil) throws {
        view.mouseDown(with: try mouse(.leftMouseDown, a))
        if let b {
            for k in 1...20 {
                let t = CGFloat(k) / 20
                view.mouseDragged(with: try mouse(.leftMouseDragged, CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)))
            }
        }
        view.mouseUp(with: try mouse(.leftMouseUp, b ?? a))
        view.drawFrame(waiting: true)
        view.drawFrame(waiting: true)
    }

    func testATapFollowsAScaleAndAMoveButNoTurn() throws {
        for (x, y, key, count) in [(55, 75, "small", 0), (100, 120, "small", 1), (350, 110, "moved", 0), (500, 110, "moved", 1), (170, 450, "big", 1),
                                   (315, 320, "turned", 1), (380, 380, "turned", 1), (510, 390, "inTurned", 1), (600, 280, "inTurned", 1)] {
            try press(CGPoint(x: x, y: y))
            XCTAssertEqual(try value(key + "N"), Double(count), "\(key) pressed at \(x), \(y)")
        }
        try press(CGPoint(x: 100, y: 120))
        XCTAssertEqual([try value("px"), try value("py")], [70, 90], "`t.pos` is the key's middle, where layout put it")
    }

    func testADragIsTheProgramsUntilLetGo() throws {
        try press(CGPoint(x: 800, y: 130))
        XCTAssertEqual([try value("moves"), try value("released"), try value("ends")], [0, 1, 1], "a press alone is let go too, and ends in one frame")
        XCTAssertEqual([try value("u"), try value("v")], [0.7, 0.7])
        try press(CGPoint(x: 655, y: 130), to: CGPoint(x: 640, y: 130))
        XCTAssertEqual([try value("moves"), try value("heldId"), try value("lastId")], [20, 3, 0], "taken hold of 5 points off its edge")
        XCTAssertEqual(try value("u"), -0.1, accuracy: 0.001)
        try press(CGPoint(x: 780, y: 390), to: CGPoint(x: 780, y: 520))
        XCTAssertEqual(try value("heldId"), 4)
        XCTAssertEqual(try value("u"), 0.875, accuracy: 0.001, "along a turned node")
        XCTAssertEqual(try value("v"), 0.5, accuracy: 0.001)
    }

    func testAKeyOnADragNodeKeepsItsPress() throws {
        try press(CGPoint(x: 680, y: 80))
        XCTAssertEqual([try value("onDragN"), try value("released")], [1, 0])
        try press(CGPoint(x: 680, y: 80), to: CGPoint(x: 780, y: 120))
        XCTAssertEqual([try value("onDragN"), try value("moves"), try value("released")], [1, 0, 0])
        try press(CGPoint(x: 670, y: 220))
        XCTAssertEqual([try value("underN"), try value("released")], [1, 0], "a key under a drag node has it too")
    }

    func testAKeyWithASelfExpressionIsPressedWhereItIsDrawn() throws {
        // `translateX` is `=self.w - 100`: 0 on this 100-point key, where a 300-point box drawn after it would give 200.
        try press(CGPoint(x: 700, y: 520))
        XCTAssertEqual(try value("shiftedN"), 1)
    }

    /// A scroll wheel event at a skin point, as a trackpad's sideways swipe sends it.
    private func scroll(_ p: CGPoint, across: Int32, up: Int32 = 0) throws {
        let layout = try XCTUnwrap(view.shown).layout, s = layout.scale
        let wheel = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: up, wheel2: across, wheel3: 0))
        let at = window.convertPoint(toScreen: view.convert(NSPoint(x: layout.player.minX + p.x * s, y: layout.player.minY + p.y * s), to: nil))
        wheel.location = CGPoint(x: at.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - at.y)
        let event = try XCTUnwrap(NSEvent(cgEvent: wheel))
        try XCTSkipUnless(event.window == nil, "the event found a window of its own")
        view.scrollWheel(with: event)
        view.drawFrame(waiting: true)
    }

    /// A node with `axis` is held across as a drag holds it, rotated or not: the press that defers to it finds it, so must a swipe.
    func testAnAxisNodeIsFoundAcrossAsADragHoldsIt() throws {
        let layout = try XCTUnwrap(view.shown).layout, s = layout.scale
        func at(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: layout.player.minX + x * s, y: layout.player.minY + y * s) }
        // The bar's unrotated frame is x 150-270, y 590-620: a point past it that the rotated bar, or its drag reach, still holds.
        var beyond: [CGPoint] = []
        for x in stride(from: CGFloat(150), through: 290, by: 2) {
            for y in stride(from: CGFloat(580), through: 636, by: 2) where !(150...270 ~= x && 590...620 ~= y) {
                if view.acrossDrag(at: at(x, y)) != nil { beyond.append(CGPoint(x: x, y: y)) }
            }
        }
        XCTAssertFalse(beyond.isEmpty, "the rotated bar is found past its unrotated frame")
        XCTAssertNil(view.acrossDrag(at: at(100, 100)))
        // Inside its unrotated frame too, the bar is held as a drag, so its `uv` is read where it is drawn, not where the tap frame puts it.
        XCTAssertEqual(view.acrossDrag(at: at(200, 605))?.isDrag, true)
        // Its unrotated frame alone holds nothing: the turned bar and its 8 points are x 187-233 there.
        XCTAssertNil(view.acrossDrag(at: at(155, 605)))
    }

    /// Another skin worn in the middle of a swipe starts with the player's own position, not the last skin's preview.
    func testASkinChangeEndsASwipeAndItsPreview() throws {
        let strip: [String: Any] = ["type": "box", "drag": 1, "axis": "x", "dragSeek": 0.5,
                                    "style": ["position": "absolute", "left": 40, "top": 40, "width": 200, "height": 60]]
        func skin() throws -> PlexampSkin {
            let json: [String: Any] = ["format": 0, "name": "Strip", "landscape": "root",
                                       "root": ["type": "box", "style": ["width": "100%", "height": "100%"], "children": [strip]]]
            return try PlexampSkin(package: PlexampSkinPackage(url: URL(fileURLWithPath: "/strip.json"), name: "Strip", json: json, root: nil))
        }
        view.skin = try skin()
        view.drawFrame(waiting: true)
        try scroll(CGPoint(x: 100, y: 70), across: 6)
        try scroll(CGPoint(x: 100, y: 70), across: 20)
        view.drawFrame(waiting: true)
        XCTAssertEqual(view.host.scrubPosition, 0.5, "the swipe previews where it would seek")
        let rest = try XCTUnwrap(view.swiped?.rest)
        view.skin = try skin()
        XCTAssertNil(view.swiped)
        XCTAssertFalse(rest.isValid, "nothing is left to let go of it later")
        XCTAssertNil(view.host.scrubPosition)
    }

    /// A swipe releases where its points put the node, though UI Size changed while it was held: the scale it began at.
    func testASwipeReleasesAtTheScaleItBeganAt() throws {
        try scroll(CGPoint(x: 540, y: 220), across: 6)
        try scroll(CGPoint(x: 540, y: 220), across: 6)
        let began = try XCTUnwrap(view.shown).layout.scale
        view.uiScale = 2
        view.drawFrame(waiting: true)
        XCTAssertNotEqual(try XCTUnwrap(view.shown).layout.scale, began, "UI Size changes the scale")
        try scroll(CGPoint(x: 540, y: 220), across: 6)
        let swiped = try XCTUnwrap(view.swiped)
        view.endSwipe()
        view.drawFrame(waiting: true)
        XCTAssertEqual(try value("relX"), swiped.from.x / began + swiped.by, accuracy: 0.01, "the skin point it was taken at, moved by the points it went")
    }

    /// A sideways swipe holds a node with `axis` from its second event until it rests; no other scroll does, nor another node's.
    func testASidewaysSwipeDragsANodeWithAnAxis() throws {
        try scroll(CGPoint(x: 540, y: 220), across: 2, up: 20)
        try scroll(CGPoint(x: 800, y: 130), across: 20)
        XCTAssertNil(view.swiped, "one that goes up, and a node without an axis")
        try scroll(CGPoint(x: 540, y: 220), across: 6)
        XCTAssertEqual(try value("heldId"), 0, "the first only takes hold")
        try scroll(CGPoint(x: 540, y: 220), across: 18)
        XCTAssertEqual(try value("heldId"), 6)
        view.endSwipe()
        view.drawFrame(waiting: true)
        XCTAssertEqual(try value("u"), 0.7, accuracy: 0.001, "24 points along its 120")
        XCTAssertEqual(try value("released"), 1)
        try press(CGPoint(x: 540, y: 220), to: CGPoint(x: 564, y: 220))
        XCTAssertEqual(try value("released"), 2, "the mouse drags it too")
        XCTAssertEqual(try value("u"), 0.7, accuracy: 0.001)
    }

    func testAKeyTooFaintToDrawIsPressedWhereItWouldBe() throws {
        try press(CGPoint(x: 170, y: 580))
        XCTAssertEqual(try value("unseenN"), 1)
    }

    func testADragSeekReadsItsOwnWidth() throws {
        // `dragSeek` is `=self.w / 1000`: 0.2 for this 200-point node, not the 0.3 of the box drawn after it.
        view.mouseDown(with: try mouse(.leftMouseDown, CGPoint(x: 500, y: 430)))
        view.mouseDragged(with: try mouse(.leftMouseDragged, CGPoint(x: 510, y: 430)))
        view.drawFrame(waiting: true)
        view.drawFrame(waiting: true)
        XCTAssertEqual(try XCTUnwrap(view.host.scrubPosition), 0.2, accuracy: 0.001)
        view.mouseUp(with: try mouse(.leftMouseUp, CGPoint(x: 510, y: 430)))
    }

    func testAHeldControlIsLetGoWhenItsScreenLeaves() throws {
        // Escape's step back takes the screen away under a press held on its key; the release must then do nothing.
        let key: [String: Any] = ["type": "button", "action": "next", "screen": "page",
                                  "style": ["position": "absolute", "left": 40, "top": 40, "width": 60, "height": 60]]
        let skin: [String: Any] = ["format": 0, "name": "Held", "landscape": "root", "screens": ["page": ["seconds": 0.4]],
                                   "root": ["type": "box", "style": ["width": "100%", "height": "100%"], "children": [key]]]
        view.skin = try PlexampSkin(package: PlexampSkinPackage(url: URL(fileURLWithPath: "/held.json"), name: "Held", json: skin, root: nil))
        view.host.library.showScreen("page")
        view.drawFrame(waiting: true)
        view.drawFrame(waiting: true)
        view.mouseDown(with: try mouse(.leftMouseDown, CGPoint(x: 70, y: 70)))
        guard case .key = view.gesture else { return XCTFail("the press is on the key") }
        XCTAssertTrue(view.host.library.back())
        view.drawFrame(waiting: true)
        view.drawFrame(waiting: true)
        guard case .idle = view.gesture else { return XCTFail("a press whose screen has left is let go") }
        view.mouseUp(with: try mouse(.leftMouseUp, CGPoint(x: 70, y: 70)))
    }

    func testAQueuedDragUpdateDoesNotHoldAFreedDrag() throws {
        // A drag update queued behind the frame that takes its screen away runs after the press is let go: it must not hold the node.
        let node: [String: Any] = ["type": "box", "drag": true, "screen": "page", "style": ["position": "absolute", "left": 40, "top": 40, "width": 60, "height": 60]]
        let skin: [String: Any] = ["format": 0, "name": "Held", "landscape": "root", "screens": ["page": ["seconds": 0.4]],
                                   "root": ["type": "box", "style": ["width": "100%", "height": "100%"], "children": [node]]]
        view.skin = try PlexampSkin(package: PlexampSkinPackage(url: URL(fileURLWithPath: "/held.json"), name: "Held", json: skin, root: nil))
        view.host.library.showScreen("page")
        view.drawFrame(waiting: true)
        view.drawFrame(waiting: true)
        view.mouseDown(with: try mouse(.leftMouseDown, CGPoint(x: 70, y: 70)))
        view.mouseDragged(with: try mouse(.leftMouseDragged, CGPoint(x: 75, y: 70)))
        view.drawFrame(waiting: true)
        XCTAssertTrue(view.host.library.back())
        view.drawFrame()
        view.mouseDragged(with: try mouse(.leftMouseDragged, CGPoint(x: 80, y: 70)))
        view.drawFrame(waiting: true)
        view.drawFrame(waiting: true)
        guard case .record(let r) = try XCTUnwrap(view.skin).machine.inputs["drag"] else { return XCTFail("no drag record") }
        XCTAssertEqual(r["held"]?.truth, false, "a drag whose screen has left is no longer held, queued update or not")
        view.mouseUp(with: try mouse(.leftMouseUp, CGPoint(x: 80, y: 70)))
    }

    func testADraggableNodeIsOnAPieceWhereItIsDrawn() throws {
        // The unpainted drag box is laid out at x 20 and drawn 200 points right: its piece must cover where it is drawn.
        let shown = try XCTUnwrap(view.shown), layout = shown.layout, s = layout.scale
        let point = CGPoint(x: layout.player.minX + 250 * s, y: layout.player.minY + 520 * s)
        XCTAssertTrue(PlexampScatter.areas(of: shown).contains { $0.contains(point) })
    }

    func testAShapeChangeEndsAHeldDrag() throws {
        view.mouseDown(with: try mouse(.leftMouseDown, CGPoint(x: 800, y: 130)))
        view.mouseDragged(with: try mouse(.leftMouseDragged, CGPoint(x: 820, y: 130)))
        view.drawFrame(waiting: true)
        let up = try mouse(.leftMouseUp, CGPoint(x: 820, y: 130))
        view.shape = .unboxed
        view.drawFrame(waiting: true)
        view.drawFrame(waiting: true)
        guard case .record(let r) = try XCTUnwrap(view.skin).machine.inputs["drag"] else { return XCTFail("no drag record") }
        XCTAssertEqual(r["held"]?.truth, false, "a drag the shape change cancels is no longer held")
        view.mouseUp(with: up)
        XCTAssertEqual(try value("released"), 0, "and its release never comes, so onRelease does not run")
    }

    func testAHeldDragStoppedHasNoVelocity() throws {
        view.mouseDown(with: try mouse(.leftMouseDown, CGPoint(x: 800, y: 130)))
        for k in 1...20 {
            view.mouseDragged(with: try mouse(.leftMouseDragged, CGPoint(x: 800 + CGFloat(k), y: 130)))
        }
        view.drawFrame(waiting: true)
        func velocityX() throws -> Double {
            guard case .record(let r) = try XCTUnwrap(view.skin).machine.inputs["drag"], case .vector(let v, _)? = r["velocity"] else {
                XCTFail("no drag velocity")
                return -1
            }
            return v.x
        }
        XCTAssertGreaterThan(try velocityX(), 0, "a moving finger has a speed")
        Thread.sleep(forTimeInterval: 0.15)
        view.drawFrame(waiting: true)
        XCTAssertEqual(try velocityX(), 0, "a finger held still, not yet let go, has none")
        view.mouseUp(with: try mouse(.leftMouseUp, CGPoint(x: 820, y: 130)))
    }

    func testAScaledStripStepsInTheSkinsPoints() throws {
        try press(CGPoint(x: 360, y: 530), to: CGPoint(x: 420, y: 530))
        XCTAssertEqual(try value("turn"), 4)
        XCTAssertEqual(try value("dialTurn"), 4.5, accuracy: 0.3)
    }
}
