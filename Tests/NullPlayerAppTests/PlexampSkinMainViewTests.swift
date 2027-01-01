import AppKit
import XCTest
@testable import NullPlayer

/// The player's view against its frame thread: what the main thread reads, changes and does while a frame is drawn.
@MainActor
final class PlexampSkinMainViewTests: XCTestCase {
    /// A view wearing one key over a program.
    private func view(program: String, key: [String: Any]) throws -> PlexampSkinMainView { try view(program: program, keys: [key]) }

    private func view(program: String, keys: [[String: Any]]) throws -> PlexampSkinMainView {
        let json: [String: Any] = ["format": 0, "name": "Keys", "program": program,
                                   "root": ["type": "box", "style": ["flex": 1], "children": keys]]
        let view = PlexampSkinMainView(frame: NSRect(x: 0, y: 0, width: 200, height: 200))
        view.skin = try PlexampSkin(package: PlexampSkinPackage(url: URL(fileURLWithPath: "/keys.json"), name: "Keys", json: json, root: nil))
        return view
    }

    private func key(_ more: [String: Any]) -> [String: Any] {
        ["type": "button", "style": ["width": 100, "height": 100]].merging(more) { $1 }
    }

    /// Runs `body` with a frame started and not yet drawn, then draws it.
    private func whileDrawing(_ view: PlexampSkinMainView, _ body: () throws -> Void) rethrows {
        let gate = DispatchSemaphore(value: 0)
        view.frames.async { gate.wait() }
        view.drawFrame()
        defer { gate.signal(); view.drawFrame(waiting: true) }
        try body()
    }

    /// Hover, clicks and accessibility read the last frame's snapshot, and a change waits its turn: with the frame thread
    /// held in a frame, any of them waiting for it would hang here.
    func testAFrameInFlightIsNeverWaitedFor() throws {
        let view = try view(program: "state float on;",
                            key: key(["action": "flip:on", "label": "=on > 0 ? \"On\" : \"Off\""]))
        let at = NSPoint(x: 20, y: 20)
        var on: Double?
        try whileDrawing(view) {
            let hit = try XCTUnwrap(view.hit(at))
            XCTAssertEqual(hit.node.type, "button")
            XCTAssertEqual(view.accessibilityChildren()?.count, 1)
            XCTAssertEqual((view.accessibilityChildren()?.first as? NSAccessibilityElement)?.accessibilityLabel(), "Off")
            view.activate(hit.node, at: hit.local(at), viewPoint: at)
            view.change { on = $0.machine["on"].number }
            XCTAssertNil(on, "the skin's variables are the frame's while it draws")
        }
        XCTAssertEqual(on, 1, "changed once it was in")
        XCTAssertEqual(view.shown?.text("label", of: try XCTUnwrap(view.hit(at)).node), "On")
    }

    /// A slider's handle hangs past its bar's ends: a press there is the slider's, but not where a key has the point.
    func testAHandlesOverhangIsPressedOnlyWhereNoKeyIs() throws {
        let row: [String: Any] = ["type": "box", "style": ["flexDirection": "row"], "children": [
            ["type": "button", "style": ["width": 60, "height": 20]], ["type": "volume", "style": ["width": 60, "height": 20]]]]
        let view = try view(program: "", keys: [row])
        view.drawFrame(waiting: true)
        var pressed: [String: [CGFloat]] = [:]
        for x in stride(from: 0.5, to: 200, by: 1) {
            let at = NSPoint(x: x, y: 5)
            if let hit = view.hit(at) { pressed[hit.node.type, default: []].append(hit.local(at).x - hit.node.frame.minX) }
        }
        let key = try XCTUnwrap(pressed["button"]), bar = try XCTUnwrap(pressed["volume"])
        XCTAssertGreaterThan(try XCTUnwrap(key.max()), 58, "the key keeps its edge")
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(bar.min()), 0)
        XCTAssertEqual(try XCTUnwrap(bar.max()), 67, accuracy: 1.5, "7 points past the bar's 60")
    }

    /// What a skin's program asks the player for is done by the display's tick, once, not by whatever next reads the skin.
    func testASkinsActionsAreDoneOnceByTheTick() throws {
        let engine = WindowManager.shared.audioEngine
        let volume = engine.volume
        defer { engine.volume = volume }
        engine.volume = 0.5
        let view = try view(program: "void onTap(Tap t) { skin.setVolume(0.25); }", key: key(["role": "button"]))
        let at = NSPoint(x: 20, y: 20), hit = try XCTUnwrap(view.hit(at))
        view.activate(hit.node, at: hit.local(at), viewPoint: at)
        view.drawFrame(waiting: true)
        _ = view.hit(at)
        XCTAssertEqual(engine.volume, 0.5, accuracy: 1e-6, "not from a frame's end")
        view.tick()
        XCTAssertEqual(engine.volume, 0.25, accuracy: 1e-6)
        engine.volume = 0.5
        view.drawFrame(waiting: true)
        view.tick()
        XCTAssertEqual(engine.volume, 0.5, accuracy: 1e-6, "once")
    }

    /// A screen reader reads a key and presses it when the listener says, many frames later.
    func testAKeyReadByAScreenReaderStillPressesFramesLater() throws {
        let view = try view(program: "state float on;", key: key(["action": "flip:on", "label": "Light"]))
        let element = try XCTUnwrap(view.accessibilityChildren()?.first as? NSAccessibilityElement)
        for _ in 0..<3 { view.drawFrame(waiting: true) }
        XCTAssertTrue(element.accessibilityPerformPress())
        var on = 0.0
        view.change { on = $0.machine["on"].number }
        XCTAssertEqual(on, 1)
    }

    /// `onTap` is told which key was tapped, and a key that isn't laid out is never it (Blades 360's side tabs, which all
    /// opened its last page).
    func testATapNamesTheKeyTapped() throws {
        let program = """
        state float page;
        void onTap(Tap t) {
            page = 0.0;
            if (t.node == nodes.one) page += 1.0;
            if (t.node == nodes.two) page += 10.0;
            if (t.node == nodes.hidden) page += 100.0;
            if (t.node != nodes.one) page += 1000.0;
        }
        """
        let plain: [String: Any] = ["role": "button", "style": ["width": 50, "height": 50]]
        let view = try view(program: program, keys: [key(plain.merging(["as": "one"]) { $1 }), key(plain.merging(["as": "two"]) { $1 }),
                                                     key(plain), key(plain.merging(["as": "hidden", "when": "=false"]) { $1 })])
        var keys: [PlexampSceneNode] = []
        view.shown?.scene.visit { if $0.type == "button" { keys.append($0) } }
        XCTAssertEqual(keys.count, 3)
        for (i, expected) in [(0, 1.0), (1, 1010), (2, 1000), (0, 1)] {
            view.activate(keys[i], at: .zero, viewPoint: .zero)
            var page = -1.0
            view.change { page = $0.machine["page"].number }
            XCTAssertEqual(page, expected, "key \(i)")
            view.drawFrame(waiting: true)
        }
    }

    /// The cursor a point wears over the skin is the node's own, as a drag's release restores it.
    func testThePointerWearsTheCursorOfTheNodeUnderIt() throws {
        let view = try view(program: "", keys: [key(["cursor": "pointer"])])
        view.drawFrame(waiting: true)
        XCTAssertTrue(view.pointerCursor(at: NSPoint(x: 20, y: 20)) === NSCursor.pointingHand)
        XCTAssertTrue(view.pointerCursor(at: NSPoint(x: 180, y: 180)) === NSCursor.arrow)
    }

    /// `opens` goes up each time the player comes into view in its window (shown, restored, uncovered), and follows the view
    /// to another window. A test process gets no occlusion change from the window server, so it is posted here.
    func testOpensCountsEachTimeThePlayerComesIntoItsWindow() throws {
        let view = PlexampSkinMainView(frame: NSRect(x: 0, y: 0, width: 960, height: 640))
        let skin = try PlexampSkinDefault.skin()
        view.skin = skin
        func opens() -> Int {
            view.drawFrame(waiting: true)
            return skin.machine.inputs["opens"].whole
        }
        func window() -> NSWindow {
            let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: true)
            window.isReleasedWhenClosed = false
            return window
        }
        func showAndAwait(_ window: NSWindow) throws {
            window.orderFront(nil)
            let end = Date() + 2
            while !window.occlusionState.contains(.visible), Date() < end { RunLoop.main.run(until: Date() + 0.01) }
            try XCTSkipUnless(window.occlusionState.contains(.visible), "no window server to show a window in this run")
        }
        func occlusionChanged(_ window: NSWindow) {
            NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: window)
        }
        let first = window(), second = window()
        defer { first.orderOut(nil); second.orderOut(nil) }

        first.contentView = view
        XCTAssertEqual(opens(), 0, "hidden in its window yet")
        second.contentView = view
        XCTAssertEqual(opens(), 0, "moved to a window that is not shown")

        // The window it left no longer counts, though it is shown.
        try showAndAwait(first)
        occlusionChanged(first)
        XCTAssertEqual(opens(), 0, "the window it left")

        try showAndAwait(second)
        occlusionChanged(second)
        XCTAssertEqual(opens(), 1)
        occlusionChanged(second)
        XCTAssertEqual(opens(), 1, "still in view")
    }

    /// A skin rests after a second of frames that drew nothing new, not after the two alike a blocky analyzer draws
    /// in the middle of a song (#1386).
    func testASkinRestsAfterASecondOfFramesAlike() throws {
        let view = try view(program: "state float n; void main() { n += 1.0; }", key: key([:]))
        func drawn(ticks: Int) -> Double {
            for _ in 0..<ticks { view.tick(); view.frames.sync {} }
            var n = 0.0
            view.settle()
            view.change { n = $0.machine["n"].number }
            return n
        }
        XCTAssertGreaterThanOrEqual(drawn(ticks: 30), 30, "still at the display's rate")
        // A second at 60 frames a second, written here rather than read from `restFrames`, so a change to that constant fails.
        XCTAssertEqual(drawn(ticks: 200), 60, accuracy: 4, "then it rests")
    }

    func testASkinChangeEndsAPinch() throws {
        let view = PlexampSkinMainView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        view.skin = try PlexampSkinDefault.skin()
        let node = PlexampSceneNode(node: PlexampNode(type: "box", properties: ["pinch": true], style: [:], children: [], item: nil, blocks: [:], when: []), entry: nil)
        view.pinch = (PlexampSkinMainView.Hit(node: node, skin: { $0 }, local: { $0 }), 1, 0)
        view.skin = try PlexampSkinDefault.skin()
        XCTAssertNil(view.pinch, "a pinch of the old skin doesn't go on into the new one")
    }
}
