import XCTest
@testable import NullPlayer

/// Shelves, lists that go across and scroll bars (language.md § *Browsing a list*); the numbers are Plexamp 5.1.0-beta.6's.
@MainActor
final class PlexampShelfTests: XCTestCase {
    private func stage(_ nodes: String, entries: Int, current: Int = -1, program: String = "") throws -> PlexampSkinStage {
        let json = #"""
        { "name": "s", "scale": { "fit": [600, 600] }, "lists": { "all": { "of": "albums" } }, "program": "\#(program)",
          "root": { "type": "box", "style": { "flex": 1 }, "children": [\#(nodes)] } }
        """#
        let package = PlexampSkinPackage(url: URL(fileURLWithPath: "/s.json"), name: "s",
                                         json: try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]))
        let stage = PlexampSkinStage(skin: try PlexampSkin(package: package), shaders: nil)
        stage.content.hasLibrary = true
        stage.content.lists["all"] = PlexampLibraryList(state: .ready, entries: (0..<entries).map { .init(title: "Album \($0)") }, current: current)
        return stage
    }

    @discardableResult
    private func draw(_ stage: PlexampSkinStage) throws -> PlexampSceneNode {
        XCTAssertNotNil(stage.frame(window: CGSize(width: 600, height: 600), pixelRatio: 1))
        return try XCTUnwrap(stage.lastScene).root
    }

    private func index(_ n: PlexampSceneNode) -> Int? { if case .album(_, let i, _)? = n.source { return i } else { return nil } }

    private func shelf(_ keys: String = "") -> String {
        #"{ "type": "box", "browse": "lists.all", "step": 60\#(keys), "style": { "width": 600, "height": 70 }, "children": [{ "type": "repeat", "of": "lists.all", "count": 15, "item": { "type": "button", "action": "pick", "translateX": "=item.at * 60.0", "style": { "position": "absolute", "width": 54, "height": 60 } } }] }"#
    }

    /// The view once it has been let be.
    private func settled(_ view: PlexampListView) -> PlexampListView {
        var view = view
        let now = ProcessInfo.processInfo.systemUptime + 1
        for i in 0..<120 { view.advance(now: now + Double(i) / 60) }
        return view
    }

    func testAShelfMovesAnEntryAStepAndRestsOnOne() throws {
        let stage = try stage(shelf(), entries: 100)
        try draw(stage)
        XCTAssertEqual(try draw(stage).children[0].children[0].children.compactMap(index), Array(0...7), "the half of its count that is there")
        stage.browseLibrary(try draw(stage).children[0], by: -240)
        XCTAssertEqual(stage.listViews["all"]?.at ?? 0, 4, accuracy: 0.001)
        stage.browseLibrary(try draw(stage).children[0], by: -12.5)
        XCTAssertEqual(stage.listViews["all"]?.at ?? 0, 4.21, accuracy: 0.01)
        XCTAssertEqual(stage.listViews["all"]?.isMoving, true)
        let rows = try draw(stage).children[0].children[0].children
        let six = try XCTUnwrap(rows.first { index($0) == 6 }?.entry)
        XCTAssertEqual(PlexampBuiltins.member(six, "at").number, 1.79, accuracy: 0.05, "how far it is from where the shelf has got to")
        XCTAssertEqual(rows.first { index($0) == 6 }?.drawnMove?.by.x ?? 0, 1.79 * 60, accuracy: 3, "and it is drawn there")
        XCTAssertEqual(settled(try XCTUnwrap(stage.listViews["all"])).at, 4, accuracy: 0.001)
    }

    /// Plexamp's own bar over a browsed list: 7 points wide at its right, in the window's points, and none when all of it shows.
    func testABrowsedListWithMoreThanShowsHasABar() throws {
        let list = #"{ "type": "repeat", "of": "lists.all", "browse": true, "count": 10, "style": { "width": 300, "height": 200 }, "item": { "type": "box", "style": { "height": 20 } } }"#
        func pixel(_ stage: PlexampSkinStage, _ x: Int, _ y: Int) throws -> UInt8 {
            let image = try XCTUnwrap(stage.frame(window: CGSize(width: 600, height: 600), pixelRatio: 1))
            let cut = try XCTUnwrap(image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)))
            var out = [UInt8](repeating: 0, count: 4)
            let c = try XCTUnwrap(CGContext(data: &out, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            c.draw(cut, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return out[0]
        }
        let long = try stage(list, entries: 40), short = try stage(list, entries: 5)
        for s in [long, short] { try draw(s) }
        let thumb = try pixel(long, 296, 20), track = try pixel(long, 296, 150), beside = try pixel(long, 290, 20)
        XCTAssertGreaterThan(thumb, track)
        XCTAssertGreaterThan(track, beside)
        XCTAssertEqual(try pixel(short, 296, 20), try pixel(short, 290, 20), "no bar")
    }

    func testAShelfThatDoesNotSnapStaysWhereItIsLeft() throws {
        let stage = try stage(shelf(#", "snap": false"#), entries: 100)
        try draw(stage)
        stage.browseLibrary(try draw(stage).children[0], by: -38)
        XCTAssertEqual(settled(try XCTUnwrap(stage.listViews["all"])).at, 0.633, accuracy: 0.001)
    }

    func testAShelfStopsItsInsetShortOfEachEndAndHoldsAShortListAtItsMiddle() throws {
        let long = try stage(shelf(#", "inset": "=5.0""#), entries: 997)
        try draw(long)
        XCTAssertEqual(long.listViews["all"]?.at ?? 0, 5, accuracy: 0.001)
        XCTAssertEqual(long.listViews["all"]?.share ?? 1, 0, accuracy: 0.001)
        long.browseLibrary(try draw(long).children[0], by: -1_000_000)
        XCTAssertEqual(long.listViews["all"]?.at ?? 0, 991, accuracy: 0.001)
        let short = try stage(shelf(#", "inset": "=5.0""#), entries: 7)
        try draw(short)
        XCTAssertEqual(short.listViews["all"]?.at ?? 0, 3, accuracy: 0.001)
    }

    /// A shelf hidden by its `when` keeps its place: with its bounds gone, five entries all fitted, and it came back at the first.
    func testAShelfThatIsHiddenComesBackWhereItWas() throws {
        let stage = try stage(shelf(#", "when": "playing""#), entries: 5)
        stage.machine.inputs["playing"] = .bool(true)
        try draw(stage)
        stage.browseLibrary(try draw(stage).children[0], by: -240)
        XCTAssertEqual(stage.listViews["all"]?.at ?? 0, 4, accuracy: 0.001)
        for shows in [false, true] {
            stage.machine.inputs["playing"] = .bool(shows)
            for _ in 0..<2 { XCTAssertEqual(try draw(stage).children.isEmpty, !shows) }
        }
        XCTAssertEqual(stage.listViews["all"]?.at ?? 0, 4, accuracy: 0.001)
    }

    /// A list up as a shelf and as `browse: true` rows at once has one place: each scrolls it to both its ends, and it stays where it is left.
    func testAListUpAsAShelfAndAsRowsScrollsToItsEndsByEither() throws {
        let rows = #", { "type": "repeat", "of": "lists.all", "browse": true, "style": { "width": 300, "height": 500 }, "item": { "type": "box", "style": { "height": 50 } } }"#
        let stage = try stage(shelf() + rows, entries: 100)
        func at() -> CGFloat { stage.listViews["all"]?.at ?? -1 }
        func shown() throws -> [Int] { try draw(stage).children[1].children.compactMap(index) }
        for _ in 0..<2 { try draw(stage) }
        stage.browseLibrary(try draw(stage).children[0], by: -1_000_000)
        for _ in 0..<3 { try draw(stage) }
        XCTAssertEqual(at(), 99, accuracy: 0.001, "the shelf goes to the last entry")
        XCTAssertEqual(try shown(), Array(90..<100), "where the rows show their last ones")
        stage.browseLibrary(try draw(stage).children[1], by: -50)
        stage.browseLibrary(try draw(stage).children[1], by: 0)
        for _ in 0..<3 { try draw(stage) }
        XCTAssertEqual(at(), 99, accuracy: 0.001, "held at their end, input toward it or none moves nothing")
        stage.browseLibrary(try draw(stage).children[1], by: 100)
        for _ in 0..<3 { try draw(stage) }
        XCTAssertEqual(at(), 88, accuracy: 0.001, "the rows move at once from their end, two of them")
        stage.browseLibrary(try draw(stage).children[1], by: 1_000_000)
        for _ in 0..<3 { try draw(stage) }
        XCTAssertEqual(at(), 0, accuracy: 0.001)
        XCTAssertEqual(try shown().first, 0)
    }

    func testAShelfThatStartsAtTheOnePlayingIsThereWheneverItComesUp() throws {
        let stage = try stage(#"{ "type": "box", "when": "=playing", "children": [\#(shelf(#", "start": "current""#))] }"#, entries: 15, current: 5)
        stage.machine.inputs["playing"] = .bool(true)
        let node = try draw(stage).children[0].children[0]
        XCTAssertEqual(stage.listViews["all"]?.at ?? 0, 5, accuracy: 0.001)
        XCTAssertEqual(stage.listViews["all"]?.share ?? 0, 0.357, accuracy: 0.001)
        XCTAssertEqual(stage.listViews["all"]?.page ?? 0, 0.667, accuracy: 0.001)
        stage.browseLibrary(node, by: -180)
        try draw(stage)
        XCTAssertEqual(stage.listViews["all"]?.at ?? 0, 8, accuracy: 0.001, "it stays where it is put while it shows")
        stage.machine.inputs["playing"] = .bool(false)
        try draw(stage)
        stage.machine.inputs["playing"] = .bool(true)
        try draw(stage)
        XCTAssertEqual(stage.listViews["all"]?.at ?? 0, 5, accuracy: 0.001)
    }

    func testASwipeOverAPickedPagePicksTheEntryItRestsOn() throws {
        let stage = try stage(shelf(#", "picks": true"#), entries: 50)
        stage.content.lists["all"]?.picked = 7
        let node = try draw(stage).children[0]
        XCTAssertEqual(stage.listViews["all"]?.at ?? 0, 7, accuracy: 0.001, "it opens at the picked entry")
        stage.browseLibrary(node, by: -70)
        let view = settled(try XCTUnwrap(stage.listViews["all"]))
        XCTAssertEqual(view.rested, 8)
        XCTAssertEqual(view.at, 8, accuracy: 0.001)
        // Another entry picked: it slides there.
        stage.content.lists["all"]?.picked = 3
        try draw(stage)
        XCTAssertEqual(stage.listViews["all"]?.isMoving, true)
        XCTAssertEqual(settled(try XCTUnwrap(stage.listViews["all"])).at, 3, accuracy: 0.001)
    }

    func testAListGoesAcrossInARow() throws {
        let stage = try stage(#"{ "type": "repeat", "of": "lists.all", "browse": true, "style": { "flexDirection": "row", "height": 80 }, "item": { "type": "button", "action": "open", "style": { "width": 50, "marginRight": 10 } } }"#, entries: 500)
        try draw(stage)
        stage.browseLibrary(try draw(stage).children[0], by: -60 * 100 - 5)
        let rows = try draw(stage).children[0].children
        XCTAssertLessThan(rows.count, 16)
        let row = try XCTUnwrap(rows.first { index($0) == 100 })
        XCTAssertEqual(row.frame, CGRect(x: -5, y: 0, width: 50, height: 80))
    }

    func testAScrollBarPutsItsListAndItsThumbFollows() throws {
        let stage = try stage(#"{ "type": "repeat", "of": "lists.all", "browse": true, "style": { "height": 150 }, "item": { "type": "button", "action": "open", "style": { "height": 30 } } }, { "type": "box", "dragScroll": "lists.all", "style": { "width": 20, "height": 150, "alignItems": "center" }, "children": [{ "type": "box", "thumb": "lists.all", "style": { "width": 6, "height": 44 } }] }"#, entries: 138)
        try draw(stage)
        var track = try draw(stage).children[1]
        XCTAssertTrue(track.isControl)
        XCTAssertEqual(track.children[0].frame.minY, track.frame.minY)
        // Pressed beside the thumb, its middle goes to the pointer; gripped, it keeps its place under it.
        let top = track.frame.minY, grip = track.thumbGrip(at: CGPoint(x: 10, y: top + 100))
        XCTAssertEqual(track.scrollShare(at: CGPoint(x: 10, y: top + 75), grip: grip), 0.5, accuracy: 0.001)
        XCTAssertEqual(track.scrollShare(at: CGPoint(x: 10, y: top + 65), grip: track.thumbGrip(at: CGPoint(x: 10, y: top + 12))), 0.5, accuracy: 0.001)
        stage.browse(track: track, toShare: 0.568)
        track = try draw(stage).children[1]
        XCTAssertEqual(stage.listViews["all"]?.at ?? 0, 75.55, accuracy: 0.02)
        XCTAssertEqual(track.children[0].frame.minY - track.frame.minY, 0.568 * 106, accuracy: 0.1)
    }

    func testAnEntryASwipeRestsOnTakesThePickedOnesPlace() {
        let library = PlexampSkinLibrary()
        func item(_ name: String) -> PlexampSkinLibrary.Item { .group(.artist, name, of: []) }
        library.items["all"] = [item("A"), item("B")]
        library.pick(item("A"), in: "all", isOpening: true)
        library.pick(item("Song"), in: "songs")
        library.rest(on: 1, of: "all")
        XCTAssertEqual(library.picks.map(\.item.title), ["B"])
        XCTAssertTrue(library.picks[0].isOpening, "one step in is still one step out")
        library.picks = []
        library.rest(on: 1, of: "all")
        XCTAssertTrue(library.picks.isEmpty, "a swipe picks nothing with nothing picked")
    }

    func testAPinchHandlerIsTold() throws {
        let stage = try stage(#"{ "type": "box", "pinch": true }"#, entries: 0,
                              program: "state float fan; out float shown; void onPinch(Pinch p) { fan = fan + p.step; } void main() { shown = fan; }")
        XCTAssertTrue(stage.machine.runHandler("onPinch", [.record(["step": .float(1.5)])]))
        try draw(stage)
        XCTAssertEqual(stage.machine["shown"].number, 1.5, accuracy: 0.001)
    }

    func testANodeForTouchIsNotOnTheDesktop() throws {
        let stage = try stage(#"{ "type": "box", "when": "touch" }, { "type": "box", "when": "!touch" }"#, entries: 0)
        XCTAssertEqual(try draw(stage).children.count, 1)
    }

    func testAShelfsEntriesMoveByTheShelfNotByTheRepeatsEase() throws {
        let stage = try stage(shelf(#", "start": "current""#), entries: 15, current: 5)
        try draw(stage)
        stage.content.lists["all"]?.current = 7
        stage.listViews["all"]?.go(to: 7, slides: false)
        let rows = try draw(stage).children[0].children[0].children
        let seven = try XCTUnwrap(rows.first { index($0) == 7 })
        XCTAssertEqual(seven.drawnMove?.by.x ?? 9, 0, accuracy: 0.001, "where the shelf has it, not an ease from where it was when the shelf rested on 5")
    }

    func testAShelfHeldPastItsNewInsetSettlesWithinIt() {
        var view = PlexampListView()
        view.measure(pitch: 60, extent: 70, count: 100, shelf: .init())
        let start = ProcessInfo.processInfo.systemUptime
        view.advance(now: start)
        view.go(to: 90, slides: true)
        view.measure(pitch: 60, extent: 70, count: 100, shelf: .init(inset: 20))
        for i in 1..<240 {
            view.advance(now: start + Double(i) / 60)
            view.measure(pitch: 60, extent: 70, count: 100, shelf: .init(inset: 20))
        }
        XCTAssertEqual(view.at, 79, accuracy: 0.001, "the goal is brought in, not left at 90 to be pulled back each frame")
        XCTAssertFalse(view.isMoving)
    }

    func testAShelfWithOrderReversedDrawsItsWindowReversed() throws {
        let nodes = #"{ "type": "box", "browse": "lists.all", "step": 60, "start": "current", "style": { "width": 600, "height": 70 }, "children": [{ "type": "repeat", "of": "lists.all", "count": 15, "order": "reversed", "item": { "type": "button", "action": "pick", "translateX": "=item.at * 60.0", "style": { "position": "absolute", "width": 54, "height": 60 } } }] }"#
        let stage = try stage(nodes, entries: 15, current: 5)
        try draw(stage)
        let rows = try draw(stage).children[0].children[0].children
        XCTAssertEqual(rows.compactMap(index), Array((0...12).reversed()))
    }

    func testAShelfKnowsItStartsAtTheOnePlayingBeforeItsEntriesCome() throws {
        let stage = try stage(shelf(#", "start": "current""#), entries: 0)
        try draw(stage)
        XCTAssertEqual(stage.listViews["all"]?.startsAtCurrent, true, "read from the tree while the list is still loading")
        stage.content.lists["all"] = PlexampLibraryList(state: .ready, entries: (0..<15).map { .init(title: "Album \($0)") }, current: 5)
        try draw(stage)
        XCTAssertEqual(stage.listViews["all"]?.at ?? 0, 5, accuracy: 0.001, "and it opens there")
    }

    func testAShelfHeldUnderThePointerSettlesOnlyOnceLetGo() {
        var view = PlexampListView()
        view.measure(pitch: 60, extent: 70, count: 15, shelf: .init())
        view.scroll(by: -4.3 * 60)
        view.isHeld = true
        let start = ProcessInfo.processInfo.systemUptime + 1
        for i in 0..<120 { view.advance(now: start + Double(i) / 60) }
        XCTAssertEqual(view.at, 4.3, accuracy: 0.001, "the thumb keeps its grip while it is held")
        view.isHeld = false
        for i in 120..<240 { view.advance(now: start + Double(i) / 60) }
        XCTAssertEqual(view.at, 4, accuracy: 0.001, "and it rests once let go")
    }

    func testAScrollBarInTheQueueMovesItsThumbToo() throws {
        let json: [String: Any] = ["format": 0, "name": "q", "landscape": "root", "queueAt": "below", "lists": ["all": ["of": "albums"]],
                                   "root": ["type": "box", "style": ["flex": 1]],
                                   "below": ["type": "box", "style": ["flex": 1], "children": [
                                       ["type": "repeat", "of": "lists.all", "browse": true, "style": ["height": 150], "item": ["type": "button", "action": "open", "style": ["height": 30]]],
                                       ["type": "box", "dragScroll": "lists.all", "style": ["width": 20, "height": 150, "alignItems": "center"],
                                        "children": [["type": "box", "thumb": "lists.all", "style": ["width": 6, "height": 44]]]]]]]
        let stage = PlexampSkinStage(skin: try PlexampSkin(package: PlexampSkinPackage(url: URL(fileURLWithPath: "/q.json"), name: "q", json: json, root: nil)), shaders: nil)
        stage.content.hasLibrary = true
        stage.content.lists["all"] = PlexampLibraryList(state: .ready, entries: (0..<138).map { .init(title: "Album \($0)") }, current: -1)
        _ = stage.frame(window: CGSize(width: 960, height: 640), pixelRatio: 1)
        let track = try XCTUnwrap(stage.lastBelow?.scrollBars.first)
        // The queue is laid out again only while the page is scrolled into it.
        stage.scroll = 20
        stage.browse(track: track, toShare: 0.5)
        _ = stage.frame(window: CGSize(width: 960, height: 640), pixelRatio: 1)
        let moved = try XCTUnwrap(stage.lastBelow?.scrollBars.first)
        let thumb = try XCTUnwrap(moved.thumb)
        XCTAssertEqual(thumb.frame.minY - moved.frame.minY, 0.5 * (150 - 44), accuracy: 0.5, "the thumb in the queue is where its list has got to")
    }
}
