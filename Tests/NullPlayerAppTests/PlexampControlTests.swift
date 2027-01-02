import AppKit
import XCTest
@testable import NullPlayer

/// What a skin's controls do in the player's own view: the knob, sounds, a sideways scroll, a key that is disabled; and the
/// nodes that hold, crop or slide. Numbers said to be measured are Plexamp 5.1.0-beta.6's.
@MainActor
final class PlexampControlTests: XCTestCase {
    private var view: PlexampSkinMainView!
    private var window: NSWindow!
    private var volume: Float = 1

    override func setUp() async throws {
        PlexampSkinHost.registerDefaults()
        volume = WindowManager.shared.audioEngine.volume
        view = PlexampSkinMainView(frame: NSRect(x: 0, y: 0, width: 960, height: 640))
        window = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = view
    }

    override func tearDown() async throws {
        view.skin = nil
        WindowManager.shared.audioEngine.volume = volume
    }

    private func skin(_ children: [[String: Any]], program: String = "", files: [String: Data] = [:]) throws -> PlexampSkin {
        var json: [String: Any] = ["format": 0, "name": "Controls", "scale": false, "landscape": "root",
                                   "root": ["type": "box", "style": ["width": "100%", "height": "100%"], "children": children]]
        if !program.isEmpty { json["program"] = program + " void main() { }" }
        return try PlexampSkin(package: PlexampSkinPackage(url: URL(fileURLWithPath: "/controls.json"), name: "Controls", json: json, root: nil, files: files))
    }
    private func at(_ x: Int, _ y: Int, _ w: Int, _ h: Int) -> [String: Any] { ["position": "absolute", "left": x, "top": y, "width": w, "height": h] }

    private func wear(_ skin: PlexampSkin) {
        view.skin = skin
        view.drawFrame(waiting: true)
        view.drawFrame(waiting: true)
    }

    private func place(_ p: CGPoint) throws -> NSPoint {
        let layout = try XCTUnwrap(view.shown).layout
        return view.convert(NSPoint(x: layout.player.minX + p.x * layout.scale, y: layout.player.minY + p.y * layout.scale), to: nil)
    }
    private func mouse(_ type: NSEvent.EventType, _ p: CGPoint) throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(with: type, location: try place(p), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                         context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
    }
    private func drag(_ a: CGPoint, _ b: CGPoint) throws {
        view.mouseDown(with: try mouse(.leftMouseDown, a))
        for k in 1...20 where a != b {
            view.mouseDragged(with: try mouse(.leftMouseDragged, CGPoint(x: a.x + (b.x - a.x) * CGFloat(k) / 20, y: a.y + (b.y - a.y) * CGFloat(k) / 20)))
        }
        view.mouseUp(with: try mouse(.leftMouseUp, b))
        view.drawFrame(waiting: true)
    }
    private func wheel(_ p: CGPoint, up: Int32 = 0, across: Int32 = 0) throws {
        let wheel = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: up, wheel2: across, wheel3: 0))
        let at = window.convertPoint(toScreen: try place(p))
        wheel.location = CGPoint(x: at.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - at.y)
        let event = try XCTUnwrap(NSEvent(cgEvent: wheel))
        try XCTSkipUnless(event.window == nil, "the event found a window of its own")
        view.scrollWheel(with: event)
        view.drawFrame(waiting: true)
    }

    /// Measured: 80 of the window's points down take 0.47 off the volume at any size, 100 of the skin's less the first move.
    func testAKnobTurnsByADragUpAndDown() throws {
        let knobs = [60, 280].enumerated().map { i, side in ["type": "volume", "knob": true, "label": "V", "style": at(40 + i * 200, 200, side, side)] as [String: Any] }
        wear(try skin(knobs))
        for x in [70.0, 380.0] {
            WindowManager.shared.audioEngine.volume = 1
            try drag(CGPoint(x: x, y: 230), CGPoint(x: x, y: 230))
            XCTAssertEqual(WindowManager.shared.audioEngine.volume, 1, "a press alone changes nothing")
            try drag(CGPoint(x: x, y: 230), CGPoint(x: x, y: 330))
            XCTAssertEqual(WindowManager.shared.audioEngine.volume, 0.525, accuracy: 0.01)
        }
    }

    /// Measured: a scroll up is a step up whatever `reverse` says; one sideways is a step down with it.
    func testASidewaysScrollFollowsADialsReverse() throws {
        func dial(_ name: String, _ x: Int, _ reverse: Bool) -> [String: Any] {
            ["type": "dial", "targets": "var:\(name)", "label": name, "reverse": reverse, "style": at(x, 100, 140, 140)]
        }
        let skin = try skin([dial("on", 40, false), dial("back", 240, true)], program: "state float on; state float back;")
        wear(skin)
        for x in [110.0, 310.0] { try wheel(CGPoint(x: x, y: 110), across: 30) }
        XCTAssertEqual([skin.machine["on"].number, skin.machine["back"].number], [1, -1])
        for x in [110.0, 310.0] { try wheel(CGPoint(x: x, y: 110), across: -30) }
        XCTAssertEqual([skin.machine["on"].number, skin.machine["back"].number], [0, 0])
    }

    /// A tenth of a second of silence, as a 16-bit mono WAV.
    private var wav: Data {
        func le<T: FixedWidthInteger>(_ v: T) -> Data { withUnsafeBytes(of: v.littleEndian) { Data($0) } }
        let samples = Data(count: 8_820)
        var made = Data("RIFF".utf8)
        made += le(UInt32(36 + samples.count))
        made += Data("WAVEfmt ".utf8)
        made += le(UInt32(16))
        for v: UInt16 in [1, 1] { made += le(v) }
        for v: UInt32 in [44_100, 88_200] { made += le(v) }
        for v: UInt16 in [2, 16] { made += le(v) }
        made += Data("data".utf8)
        made += le(UInt32(samples.count))
        return made + samples
    }

    func testKeysAndDialsSound() throws {
        let key: [String: Any] = ["type": "button", "action": "none", "label": "K", "sound": "sounds/a.wav", "soundUp": "sounds/b.wav", "style": at(40, 100, 60, 60)]
        let dial: [String: Any] = ["type": "dial", "targets": "var:on", "max": 2, "motion": "horizontal", "label": "D", "sound": "sounds/a.wav",
                                   "soundEnd": "sounds/c.wav", "style": at(200, 100, 200, 60)]
        let broken: [String: Any] = ["type": "button", "action": "none", "label": "B", "sound": "sounds/none.wav", "soundUp": "sounds/text.wav", "style": at(500, 100, 60, 60)]
        let skin = try skin([key, dial, broken], program: "state float on;",
                            files: ["sounds/a.wav": wav, "sounds/b.wav": wav, "sounds/c.wav": wav, "sounds/text.wav": Data("no".utf8)])
        var played: [UInt32] = []
        view.sounds.playSound = { played.append($0) }
        wear(skin)
        try drag(CGPoint(x: 70, y: 130), CGPoint(x: 70, y: 130))
        XCTAssertEqual(Set(played).count, 2, "down and up, a sound each")
        let down = try XCTUnwrap(played.first)
        played = []
        try wheel(CGPoint(x: 250, y: 130), up: 30)
        XCTAssertEqual(played, [down], "a step, the same file as the key's")
        try wheel(CGPoint(x: 250, y: 130), up: 30)
        XCTAssertEqual(played.count, 2)
        XCTAssertNotEqual(played.last, down, "the step that comes to the end")
        played = []
        try drag(CGPoint(x: 530, y: 130), CGPoint(x: 530, y: 130))
        XCTAssertEqual(played, [], "a file missing or that is no sound")
        UserDefaults.standard.set(false, forKey: PlexampSkinSounds.key)
        defer { UserDefaults.standard.removeObject(forKey: PlexampSkinSounds.key) }
        try drag(CGPoint(x: 70, y: 130), CGPoint(x: 70, y: 130))
        XCTAssertEqual(played, [], "turned off")
    }

    private func red(_ image: CGImage?, _ x: Int, _ y: Int) throws -> Int {
        let c = try XCTUnwrap(NSBitmapImageRep(cgImage: try XCTUnwrap(image)).colorAt(x: x, y: y))
        return Int((c.redComponent * 255).rounded())
    }

    func testADisabledKeyIsFaintAndHasNoTap() throws {
        func key(_ x: Int, _ more: [String: Any] = [:]) -> [String: Any] {
            ["type": "button", "action": "next", "label": "N", "fill": "#ff0000", "style": at(x, 0, 20, 20)].merging(more) { $1 }
        }
        let skin = try skin([key(0), key(20, ["opacity": "=disabled ? 0.8 : 1.0"]), key(40, ["keepPlace": true]),
                             ["type": "dial", "targets": "seek", "label": "D", "fill": "#ff0000", "style": at(60, 0, 20, 20)]])
        let stage = PlexampSkinStage(skin: skin), size = CGSize(width: 100, height: 40)
        func shown(_ control: Int) throws -> [Int] {
            stage.machine.inputs["nextControl"] = .int(control)
            stage.machine.inputs["seekControl"] = .int(control)
            let image = stage.frame(window: size, pixelRatio: 1)
            return try [10, 30, 50, 70].map { try red(image, $0, 10) }
        }
        XCTAssertEqual(try shown(0), [255, 255, 255, 255])
        XCTAssertEqual(try shown(1), [89, 204, 89, 89])
        XCTAssertEqual(try shown(2), [0, 0, 89, 0], "hidden, but for the one that keeps its place")
        XCTAssertEqual(skin.machine.inputs["disabled"].truth, false, "only inside the key")
    }

    /// A text's `{=…}` value and an `eachWord` program read `disabled` as an expression does, so the node draws it itself.
    func testANodeReadsDisabledInATextValueOrAWordProgram() {
        func readsDisabled(_ properties: [String: Any]) -> Bool {
            PlexampNode(type: "text", properties: properties, style: [:], children: [], item: nil, blocks: [:], when: []).readsDisabled
        }
        XCTAssertTrue(readsDisabled(["text": "{=disabled ? 1 : 0}"]))
        XCTAssertTrue(readsDisabled(["eachWord": "void item(int i, int n, out Word p) { p.alpha = disabled ? 0.5 : 1.0; }"]))
        XCTAssertFalse(readsDisabled(["text": "disabled"]), "a literal label is not a read")
    }

    /// The queue is empty here, so the player has no next track to go to.
    func testThePlayerDisablesWhatItWouldNotTake() throws {
        try XCTSkipUnless(WindowManager.shared.audioEngine.playlist.isEmpty)
        let skin = try skin([["type": "button", "action": "next", "label": "N", "style": at(40, 40, 60, 60)]])
        wear(skin)
        XCTAssertEqual(["previousControl", "nextControl", "seekControl", "playPauseControl"].map { skin.machine.inputs[$0].whole }, [1, 1, 1, 0])
        XCTAssertEqual(view.hit(NSPoint(x: 60, y: 60))?.node.isDisabled, true, "it keeps the press from what is under it")
        XCTAssertEqual((view.accessibilityChildren()?.first as? NSAccessibilityElement)?.isAccessibilityEnabled(), false)
    }

    /// `settle`: a trail goes on for its seconds after the last change in what it reads, and then holds.
    func testAFeedbackNodeSettles() throws {
        let trail: [String: Any] = ["type": "feedback", "settle": 3, "decay": "=level", "style": at(0, 0, 20, 20),
                                    "children": [["type": "box", "when": "=playing", "fill": "#ff0000", "style": ["width": 20, "height": 20]]]]
        let skin = try skin([trail], program: "state float level = 0.9; float unread() { return time; }")
        let stage = PlexampSkinStage(skin: skin)
        func frame(_ t: Double) throws -> Int {
            stage.machine.inputs["realTime"] = .float(t); stage.machine.inputs["time"] = .float(t)
            stage.machine.inputs["realDt"] = .float(1.0 / 60); stage.machine.inputs["dt"] = .float(1.0 / 60)
            return try red(stage.frame(window: CGSize(width: 40, height: 40), pixelRatio: 1), 10, 10)
        }
        stage.machine.inputs["playing"] = .bool(true)
        XCTAssertEqual(try frame(1), 255)
        stage.machine.inputs["playing"] = .bool(false)
        let first = try frame(1.1), second = try frame(4)
        XCTAssertGreaterThan(first, second, "still fading short of 3 seconds")
        let held = try frame(4.2)
        XCTAssertEqual(try frame(5), held)
        XCTAssertEqual(held, second, "held once they have passed")
        skin.machine["level"] = .float(0.5)
        XCTAssertLessThan(try frame(6), held, "what it reads changed")
    }

    func testAFaceIsCroppedTo() {
        let size = CGSize(width: 400, height: 200), face = CGRect(x: 300, y: 50, width: 40, height: 40)
        func crop(_ zoom: Double, _ margin: Double = 2) -> CGRect { PlexampFace.crop(size, aspect: 1, face: face, zoom: zoom, margin: margin) }
        XCTAssertEqual(crop(0), CGRect(x: 100, y: 0, width: 200, height: 200), "as cropped to fill")
        XCTAssertEqual(crop(1), CGRect(x: 280, y: 30, width: 80, height: 80), "twice the face, round its middle")
        XCTAssertEqual(crop(0.5).width, sqrt(200 * 80), accuracy: 0.01, "a steady zoom")
        XCTAssertEqual(crop(1, 4), CGRect(x: 240, y: 0, width: 160, height: 160), "kept inside the picture")
        XCTAssertEqual(PlexampFace.crop(size, aspect: 1, face: CGRect(x: 280, y: 40, width: 120, height: 120), zoom: 1, margin: 1.8),
                       CGRect(x: 200, y: 0, width: 200, height: 200), "a face too large to zoom on still pulls the crop across")
        XCTAssertNil(PlexampFace.biggest(in: PlexampFixture.cover), "hills have none")
    }

    /// A list in a row slides its entries sideways, not up and down.
    func testASidewaysListSlidesSideways() throws {
        let row: [String: Any] = ["type": "box", "fill": "=item.queueIndex == 2 ? #ff0000 : #202020", "style": ["width": 40, "height": 40]]
        let list: [String: Any] = ["type": "repeat", "of": "queue", "from": "current", "count": 4, "item": row, "style": ["flexDirection": "row"]]
        let stage = PlexampSkinStage(skin: try skin([list]))
        var content = PlexampSkinContent()
        content.queue = (0..<6).map { .init(title: "T\($0)", artist: "A", album: "B", duration: 200, rating: -1, albumID: 1, artistID: 1, cover: nil) }
        func frame(_ t: Double, current: Int) throws -> CGImage {
            content.current = current
            stage.content = content
            stage.machine.inputs["realTime"] = .float(t)
            return try XCTUnwrap(stage.frame(window: CGSize(width: 300, height: 100), pixelRatio: 1))
        }
        _ = try frame(10, current: 0); _ = try frame(10.5, current: 0); _ = try frame(10.6, current: 1)
        let middle = try frame(10.72, current: 1)
        XCTAssertEqual(try (41..<100).filter { try red(middle, 20, $0) > 8 }, [], "nothing leaves or comes from below")
        XCTAssertGreaterThan(try (0..<300).filter { try red(middle, $0, 20) > 200 }.first ?? 0, 41, "the red one is on its way")
    }

    /// A leaf that falls with its shadow moves alone: what is drawn after it stays where it is laid out.
    func testAShadowMovesItsOwnNodeOnly() throws {
        let stage = PlexampSkinStage(skin: try skin([
            ["type": "box", "fill": "#ff0000", "shadow": "#0000ff", "shadowX": 10, "shadowY": 0, "style": at(0, 0, 20, 20)],
            ["type": "box", "fill": "#ff0000", "style": at(50, 0, 20, 20)]]))
        let image = try stage.frame(window: CGSize(width: 100, height: 40), pixelRatio: 1)
        XCTAssertEqual(try [5, 15, 25].map { try red(image, $0, 10) }, [0, 255, 255], "the first is 10 points over")
        XCTAssertEqual(try [45, 55, 65, 75].map { try red(image, $0, 10) }, [0, 255, 255, 0], "the second where it was")
    }

    /// `waitFor`: nothing until the playing track's own cover is in, every time the track changes.
    func testANodeWaitsForTheTracksCover() throws {
        let stage = PlexampSkinStage(skin: try skin([["type": "box", "fill": "#ff0000", "waitFor": ["art", "artist"], "appear": ["wait": 2, "fade": 0.1], "style": at(0, 0, 20, 20)]]))
        func frame(_ t: Double, changed: Double, current: Bool) throws -> Int {
            stage.content.cover = PlexampFixture.cover
            for (name, value) in [("realTime", t), ("changed", changed)] { stage.machine.inputs[name] = .float(value) }
            stage.machine.inputs["artCurrent"] = .bool(current)
            stage.machine.inputs["artistArtCurrent"] = .bool(current)
            return try red(stage.frame(window: CGSize(width: 40, height: 40), pixelRatio: 1), 10, 10)
        }
        XCTAssertEqual(try frame(1, changed: 1, current: false), 0)
        XCTAssertEqual(try frame(1.5, changed: 1.5, current: true), 0, "it has come, and fades in")
        XCTAssertEqual(try frame(1.7, changed: 1.7, current: true), 255)
        XCTAssertEqual(try frame(5, changed: 0, current: false), 0, "the next track's")
        XCTAssertEqual(try frame(7.1, changed: 2.1, current: false), 0)
        XCTAssertEqual(try frame(7.3, changed: 2.3, current: false), 255, "it waits no longer than `wait`")
    }

    /// `{item.rel}` is blank as words in Plexamp; `=item.rel` is its number.
    func testRelIsBlankAsWords() throws {
        let item: [String: Any] = ["type": "text", "text": "<{item.rel}>{item.title}", "color": "#ffffff", "size": 12]
        let stage = PlexampSkinStage(skin: try skin([["type": "repeat", "of": "queue", "count": 1, "item": item]]))
        PlexampFixture.apply(to: stage)
        _ = stage.frame(window: CGSize(width: 300, height: 100), pixelRatio: 1)
        var words: [String] = []
        stage.lastScene?.visit { if $0.type == "text" { words.append($0.textWords) } }
        XCTAssertEqual(words.first?.hasPrefix("<>"), true, "\(words)")
    }

    /// As pressed in Plexamp 5.1.0-beta.6 (`probes/shadow-press.json`): a key drawn away with its shadow keeps its own place for a press.
    func testAShadowedKeyIsPressedWhereLayoutPutIt() throws {
        wear(try skin([["type": "button", "action": "next", "label": "N", "fill": "#ff0000", "shadow": "#0000ff", "shadowX": 30,
                        "style": at(0, 0, 20, 20)]]))
        func hit(_ x: CGFloat) throws -> PlexampSceneNode? {
            view.hit(view.convert(try place(CGPoint(x: x, y: 10)), from: nil))?.node
        }
        XCTAssertNil(try hit(40), "not where it is drawn, fallen with its shadow")
        XCTAssertNotNil(try hit(10))
    }

    /// `settle` on a feedback node that holds a seek bar: the bar's position is something it reads, so it moves on.
    func testASeekBarInASettledTrailMovesOn() throws {
        let trail: [String: Any] = ["type": "feedback", "settle": 3, "decay": 0.9, "style": at(0, 0, 100, 20),
                                    "children": [["type": "seek", "style": at(0, 0, 100, 20)]]]
        let stage = PlexampSkinStage(skin: try skin([trail]))
        func frame(_ t: Double) throws -> Data? {
            stage.machine.inputs["realTime"] = .float(t); stage.machine.inputs["time"] = .float(t)
            stage.machine.inputs["realDt"] = .float(1.0 / 60); stage.machine.inputs["dt"] = .float(1.0 / 60)
            return try XCTUnwrap(stage.frame(window: CGSize(width: 100, height: 20), pixelRatio: 1)).dataProvider?.data as Data?
        }
        stage.machine.inputs["progress"] = .float(0.2)
        _ = try frame(1)
        _ = try frame(2)
        let held = try frame(4.2)
        XCTAssertEqual(try frame(5), held, "held once it has settled")
        stage.machine.inputs["progress"] = .float(0.6)
        XCTAssertNotEqual(try frame(6), held, "the bar has moved")
    }

    /// An entry's key whose `when` and text read `disabled` see the state the renderer gives it, and a key that only names
    /// the word in a label is still dimmed when disabled.
    func testAKeysChildrenReadItsDisabledState() throws {
        let key: [String: Any] = ["type": "button", "action": "next", "fill": "#0000ff", "style": at(0, 0, 20, 20),
                                  "children": [["type": "box", "when": "=disabled", "fill": "#ff0000", "style": at(0, 0, 20, 20)]]]
        let stage = PlexampSkinStage(skin: try skin([key]))
        stage.machine.inputs["nextControl"] = .int(1)
        XCTAssertEqual(try red(stage.frame(window: CGSize(width: 40, height: 40), pixelRatio: 1), 10, 10), 255, "its child is shown")
        let label: [String: Any] = ["type": "button", "action": "next", "label": "disabled", "fill": "#ff0000", "style": at(0, 0, 20, 20)]
        let dimmed = PlexampSkinStage(skin: try skin([label]))
        dimmed.machine.inputs["nextControl"] = .int(1)
        XCTAssertEqual(try red(dimmed.frame(window: CGSize(width: 40, height: 40), pixelRatio: 1), 2, 2), 89, "a label is no input")
    }

    /// A stroke reaches as far as its widest state, for the layer that holds it.
    func testAStrokeReachesItsWidestState() throws {
        let stage = PlexampSkinStage(skin: try skin([["type": "box", "stroke": "#0000ff", "strokeWidth": 2, "hovered": ["strokeWidth": 20],
                                                      "opacity": 0.5, "style": at(20, 20, 40, 40)]]))
        _ = stage.frame(window: CGSize(width: 100, height: 100), pixelRatio: 1)
        XCTAssertEqual(stage.lastScene?.root.children.first?.strokeReach, 10)
    }

    /// A `glyphs` program that moves nothing draws a text where plain drawing does, its leading cell padding included.
    func testAnIdentityGlyphProgramDrawsTextWhereItIs() throws {
        for align in ["left", "center", "right"] {
            func picture(_ more: [String: Any]) throws -> Data? {
                let text: [String: Any] = ["type": "text", "text": "夜の海", "size": 18, "fallback": "mono", "align": align, "style": at(0, 0, 200, 40)]
                let stage = PlexampSkinStage(skin: try skin([text.merging(more) { $1 }]))
                return try XCTUnwrap(stage.frame(window: CGSize(width: 200, height: 40), pixelRatio: 1)).dataProvider?.data as Data?
            }
            XCTAssertEqual(try picture(["glyphs": "void item(int i, int n, out Glyph p) { }"]), try picture([:]), align)
        }
    }
}
