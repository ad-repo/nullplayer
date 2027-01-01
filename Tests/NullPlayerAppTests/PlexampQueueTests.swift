import CoreGraphics
import XCTest
@testable import NullPlayer

/// P9: a skin's own queue (`below`) under the player and beside it (skins.md § `below`, `queueAt`,
/// `queueWidth`, `scrolls`, `follow`), laid out with the fixture's queue.
final class PlexampQueueTests: XCTestCase {
    private func stage(_ name: String, beside: Bool) throws -> PlexampSkinStage {
        let url = PlexampCorpus.folder.appendingPathComponent(name)
        guard FileManager.default.fileExists(atPath: url.path) else { throw XCTSkip("no \(name) in the corpus") }
        let stage = PlexampSkinStage(skin: try PlexampSkin(url: url), shaders: nil)
        PlexampFixture.apply(to: stage)
        stage.machine.inputs["beside"] = .bool(beside)
        return stage
    }

    /// The rows a repeat of the queue laid out, by their entries' queue index.
    private func rows(_ scene: PlexampScene?) -> [PlexampSceneNode] {
        var out: [PlexampSceneNode] = []
        scene?.visit { if $0.type == "repeat" { out += $0.children } }
        return out
    }

    private func index(_ n: PlexampSceneNode) -> Int { n.queueIndex ?? 0 }

    /// The column of ten probe skins at six window sizes, as Plexamp 5.1.0-beta.6 laid them out (0 for the queue below). Its
    /// window is never under 552 points wide.
    func testTheColumnIsAsWideAsPlexampsInAnyWindow() throws {
        let sizes = [(552, 760), (640, 900), (700, 600), (800, 900), (960, 640), (1280, 800)]
        func check(_ skin: [String: Any], _ widths: [Double], line: UInt = #line) throws {
            let json: [String: Any] = skin.merging(["format": 0, "name": "c", "landscape": "root", "root": ["type": "box"], "below": ["type": "box"]]) { a, _ in a }
            let stage = PlexampSkinStage(skin: try PlexampSkin(package: PlexampSkinPackage(url: URL(fileURLWithPath: "/c.json"), name: "c", json: json, root: nil)), shaders: nil)
            stage.zoom = 0.8
            stage.machine.inputs["beside"] = .bool(true)
            for (size, width) in zip(sizes, widths) {
                _ = stage.frame(window: CGSize(width: size.0, height: size.1), pixelRatio: 1)
                XCTAssertEqual(Double(stage.layout?.column?.width ?? 0), width, accuracy: 1, "\(skin) at \(size)", line: line)
            }
        }
        try check([:], [0, 0, 320, 0, 365, 486.5])
        try check(["scale": false], [256, 256, 266, 304, 365, 486.5])
        try check(["queueAt": "right", "queueWidth": "20%"], [110.4, 128, 140, 160, 192, 256])
        try check(["queueWidth": "45%"], [248.4, 288, 315, 360, 432, 576])
        try check(["queueWidth": 250], [230, 266.5, 250, 333.5, 266.5, 333.5])
        try check(["scale": ["reference": 669]], [264, 306, 287, 382.5, 365, 486.5])
        try check(["scale": ["reference": 400, "max": 2]], [0, 0, 0, 0, 0, 512])
        try check(["published": ["requires": 17]], [0, 0, 0, 0, 0, 0])
        try check(["published": ["requires": 18]], [0, 0, 320, 0, 365, 486.5])
    }

    /// As Plexamp 5.1.0-beta.6 answers five probe skins.
    func testTheWindowsCloseButtonIsForASkinWithNoCloseKeyAnywhere() throws {
        func has(_ more: [String: Any]) throws -> Bool {
            let json: [String: Any] = ["format": 0, "name": "c", "landscape": "root", "root": ["type": "box"]].merging(more) { $1 }
            let stage = PlexampSkinStage(skin: try PlexampSkin(package: PlexampSkinPackage(url: URL(fileURLWithPath: "/c.json"), name: "c", json: json, root: nil)), shaders: nil)
            stage.topInset = PlexampSkinStage.desktopTopInset
            _ = stage.frame(window: CGSize(width: 960, height: 640), pixelRatio: 1)
            return stage.hostCloseRect != nil
        }
        func box(_ child: [String: Any]) -> [String: Any] { ["type": "box", "children": [child]] }
        let key: [String: Any] = ["type": "button", "action": "close"]
        XCTAssertTrue(try has([:]))
        XCTAssertTrue(try has(["parts": ["unused": key]]))
        XCTAssertFalse(try has(["root": box(key.merging(["when": "=width < 10.0"]) { $1 })]))
        XCTAssertFalse(try has(["root": box(key.merging(["when": "compact"]) { $1 })]))
        XCTAssertFalse(try has(["below": box(key), "queueAt": "below"]))
    }

    /// Crossbar keeps its queue below and still wears its `beside` caption in Plexamp: the word is the listener's setting,
    /// `styleBeside` where the queue is.
    func testBesideIsTheSettingAndStyleBesideThePlace() throws {
        for (setting, queueAt, shown, width) in [(true, "below", 1, 10.0), (false, "right", 0, 20), (true, "right", 1, 20)] {
            let mark: [String: Any] = ["type": "box", "when": "beside", "style": ["height": 5]]
            let json: [String: Any] = ["format": 0, "name": "b", "landscape": "root", "queueAt": queueAt, "below": ["type": "box"],
                                       "root": ["type": "box", "children": [["type": "box", "style": ["width": 10, "height": 5], "styleBeside": ["width": 20], "children": [mark]]]]]
            let stage = PlexampSkinStage(skin: try PlexampSkin(package: PlexampSkinPackage(url: URL(fileURLWithPath: "/b.json"), name: "b", json: json, root: nil)), shaders: nil)
            stage.machine.inputs["beside"] = .bool(setting)
            _ = stage.frame(window: CGSize(width: 960, height: 640), pixelRatio: 1)
            let node = try XCTUnwrap(stage.lastScene?.root.children.first)
            XCTAssertEqual(node.children.count, shown, "\(setting) \(queueAt)")
            XCTAssertEqual(node.frame.width, width, accuracy: 0.5, "\(setting) \(queueAt)")
        }
    }

    /// The nano beside its queue in Plexamp's 960x640 desktop window (the oracle): the column 460 points,
    /// the player drawn at 0.97 (its rows 53.4 points apart), `belowLong` capping its growth.
    func testTheNanoBesideItsQueueAsPlexampDrawsIt() throws {
        let stage = try stage("ipod-nano-4th-generation.plexampskin", beside: true)
        stage.zoom = 0.8
        _ = stage.frame(window: CGSize(width: 960, height: 640), pixelRatio: 1)
        XCTAssertEqual(try XCTUnwrap(stage.layout?.column).width, 460, accuracy: 1)
        XCTAssertEqual(try XCTUnwrap(stage.layout).scale, 0.97, accuracy: 0.01)
    }

    func testTheNanoQueueGoesBesideAWideWindowAtItsWidth() throws {
        let stage = try stage("ipod-nano-4th-generation.plexampskin", beside: true)
        _ = stage.frame(window: CGSize(width: 1100, height: 700), pixelRatio: 1)
        XCTAssertEqual(stage.layout?.queueAt, .right, "`=… beside ? right : below` with the listener's choice on")
        let column = try XCTUnwrap(stage.layout?.column)
        let whole = PlexampSkinMetrics.compute(stage.skin.json, window: CGSize(width: 1100, height: 700), zoom: stage.zoom).scale
        XCTAssertEqual(column.width, 316 * CGFloat(whole), accuracy: 1, "queueWidth 316 at the whole window's scale, the window landscape")
        XCTAssertEqual(column.maxX, 1100, accuracy: 0.01, "on the right")
        XCTAssertEqual(stage.layout?.player.width ?? 0, 1100 - column.width, accuracy: 0.01)
        // `from: current`: the playing entry (2) and the five after it, each row 55 points, one under another.
        let laid = rows(stage.lastBelow)
        XCTAssertEqual(laid.map(index), [2, 3, 4, 5, 6, 7])
        // Yoga rounds each row to the device's pixels, at the player's scale.
        for (k, row) in laid.enumerated() {
            XCTAssertEqual(row.frame.height, 55, accuracy: 1)
            if k > 0 { XCTAssertEqual(row.frame.minY, laid[k - 1].frame.maxY, accuracy: 1, "row \(k) under the one before") }
        }
        XCTAssertNotNil(stage.scrollsBox, "the box marked `scrolls`")
    }

    /// Lava's scrolling box has `flex: 1` but the box round it doesn't grow, so it lays out with no height; Plexamp
    /// shows its rows to the column's foot, inside the column's padding (the oracle at 960x640).
    func testAScrollingBoxLaidOutEmptyRunsToTheColumnsFoot() throws {
        let stage = try stage("lava.json", beside: true)
        stage.zoom = 0.8
        _ = stage.frame(window: CGSize(width: 960, height: 640), pixelRatio: 1)
        let box = try XCTUnwrap(stage.scrollsBox).frame
        let below = try XCTUnwrap(stage.lastBelow)
        XCTAssertEqual(box.maxY, below.size.height - below.footPadding, accuracy: 1)
        XCTAssertGreaterThan(box.height, 200, "room for its rows")
    }

    func testANarrowWindowKeepsTheQueueBelow() throws {
        let stage = try stage("ipod-nano-4th-generation.plexampskin", beside: true)
        _ = stage.frame(window: CGSize(width: 600, height: 800), pixelRatio: 1)
        XCTAssertEqual(stage.layout?.queueAt, .below, "600 less a 320-point column leaves the player under 320")
        XCTAssertNil(stage.layout?.column)
        XCTAssertTrue(stage.hasBelow)
        XCTAssertGreaterThan(stage.belowHeight, 0)
        stage.scroll = 10_000
        _ = stage.frame(window: CGSize(width: 600, height: 800), pixelRatio: 1)
        XCTAssertEqual(stage.scroll, stage.belowHeight, "the page scrolls no further than the queue's foot")
    }

    func testFollowKeepsThePlayingRowInTheColumn() throws {
        let stage = try stage("cassette.json", beside: true)
        var content = stage.content
        content.current = 7
        stage.content = content
        stage.machine.queueEntry = { content.record($0) }
        let window = CGSize(width: 1200, height: 420)
        _ = stage.frame(window: window, pixelRatio: 1)
        _ = stage.frame(window: window, pixelRatio: 1)
        let box = try XCTUnwrap(stage.scrollsBox).frame
        let row = try XCTUnwrap(rows(stage.lastBelow).first { index($0) == 7 }, "the playing row is laid out")
        let shown = row.frame.offsetBy(dx: 0, dy: -stage.columnScroll)
        XCTAssertTrue(box.intersects(shown), "row \(shown) scrolled into box \(box) (scroll \(stage.columnScroll) of \(stage.columnScrollMax))")
        XCTAssertLessThanOrEqual(stage.columnScroll, stage.columnScrollMax)
    }

    func testFollowAlignments() {
        let box = CGRect(x: 0, y: 100, width: 300, height: 200)
        let row = CGRect(x: 0, y: 500, width: 300, height: 50)
        XCTAssertEqual(PlexampSkinStage.followScroll(row: row, box: box, scroll: 0, align: "start"), 400)
        XCTAssertEqual(PlexampSkinStage.followScroll(row: row, box: box, scroll: 0, align: "center"), 325)
        XCTAssertEqual(PlexampSkinStage.followScroll(row: row, box: box, scroll: 0, align: "nearest"), 250, "just far enough to show its foot")
        XCTAssertEqual(PlexampSkinStage.followScroll(row: row, box: box, scroll: 300, align: "nearest"), 300, "already in view: stays")
    }

    /// Entries loaded from the middle of a long queue lay out, are followed and keep their places as a whole queue's do.
    func testALoadedWindowIsDrawnByItsPlacesInTheQueue() throws {
        let stage = try stage("cassette.json", beside: true)
        var content = stage.content
        content.queue = (4_970..<5_031).map { .init(title: "T\($0)", artist: "A", album: "B", duration: 200) }
        content.queueStart = 4_970
        content.current = 5_000
        stage.content = content
        stage.machine.queueEntry = { content.record($0) }
        for _ in 0..<2 { _ = stage.frame(window: CGSize(width: 1200, height: 420), pixelRatio: 1) }
        let laid = rows(stage.lastBelow)
        XCTAssertFalse(laid.isEmpty)
        XCTAssertTrue(laid.allSatisfy { content.positions.contains(index($0)) })
        for r in laid { XCTAssertEqual(PlexampBuiltins.member(r.entry ?? .void, "title").text, "T\(index(r))") }
        let row = try XCTUnwrap(laid.first { index($0) == 5_000 }, "the playing row")
        XCTAssertTrue(try XCTUnwrap(stage.scrollsBox).frame.intersects(row.frame.offsetBy(dx: 0, dy: -stage.columnScroll)))
    }

    /// A scrolling box nothing gives a height (Apollonian's, Raygun's) ends at the column's foot, inside its padding, and scrolls:
    /// as tall as its rows, it had none past its end, and the queue stood still.
    func testAScrollingBoxAsTallAsItsRowsEndsAtTheFoot() throws {
        let stage = PlexampSkinStage(skin: try PlexampSkin(package: PlexampSkinPackage(url: URL(fileURLWithPath: "/foot.json"), name: "Foot", json: ["format": 0, "name": "Foot", "scale": false, "queueAt": "right", "root": ["type": "box", "style": ["flex": 1]],
                               "below": ["type": "box", "style": ["paddingBottom": 24], "children": [
                                   ["type": "box", "scrolls": true, "children": [
                                       ["type": "repeat", "of": "queue", "item": ["type": "box", "style": ["height": 40]]]]]]]], root: nil)))
        stage.content.queue = (0..<50).map { .init(title: "\($0)", artist: "", album: "", duration: 60, rating: -1, albumID: 1, artistID: 1, cover: nil) }
        _ = stage.frame(window: CGSize(width: 1_000, height: 400), pixelRatio: 1)
        XCTAssertEqual(try XCTUnwrap(stage.scrollsBox).frame.maxY, 376)
        XCTAssertEqual(stage.columnScrollMax, 49 * 40 - 376, "the songs after the one playing")
    }

    /// Every skin of the corpus with its queue beside the player can scroll 50 songs.
    func testEverySkinsColumnScrolls() throws {
        var stuck: [String] = [], checked = 0
        for url in try PlexampCorpus.skinURLs() {
            let skin = try PlexampSkin(url: url)
            let stage = PlexampSkinStage(skin: skin, shaders: nil)
            PlexampFixture.apply(to: stage)
            stage.content.queue = (0..<50).map { .init(title: "\($0)", artist: "A", album: "B", duration: 60, rating: -1, albumID: 1, artistID: 1, cover: nil) }
            stage.machine.inputs["beside"] = .bool(true)
            (stage.machine.inputs["queueLength"], stage.machine.inputs["queueLoadedAhead"]) = (.int(50), .int(47))
            // LP counts its album's songs in its program, which the next frame lays out.
            for _ in 0..<3 { _ = stage.frame(window: CGSize(width: 1_280, height: 800), pixelRatio: 0.5) }
            guard stage.layout?.column != nil, stage.scrollsBox != nil else { continue }
            checked += 1
            if stage.columnScrollMax == 0 { stuck.append(skin.name) }
        }
        XCTAssertGreaterThan(checked, 0, "no corpus skin has a queue column with a scrolling box, so nothing was checked")
        XCTAssertEqual(stuck, [])
    }

    /// A design of one fixed size (`"scale": {"fit": [w, h]}`, Wheel's iPod) is drawn as large as fits,
    /// whatever the zoom: it was read at the top level, where no skin puts it, and Wheel came out at the
    /// zoom alone, 600x800 points for a 480x640 part, its iPod squeezed.
    func testFitIsAScaleSetting() {
        let m = PlexampSkinMetrics.compute(["scale": ["fit": [360, 594]]], window: CGSize(width: 480, height: 640), zoom: 0.8)
        XCTAssertEqual(m.scale, 640.0 / 594, accuracy: 1e-9, "as large as fits: the height binds")
        XCTAssertEqual(m.layoutSize.height, 594, accuracy: 1e-6)
        XCTAssertEqual(m.layoutSize.width, 480 / (640.0 / 594), accuracy: 1e-6)
        // Under the title band it is smaller by it, or its foot is cut off (GBA SP at 960x640 in Plexamp).
        let under = PlexampSkinMetrics.compute(["scale": ["fit": [400, 728]]], window: CGSize(width: 960, height: 640), topInset: 28)
        XCTAssertEqual(under.scale, 612.0 / 728, accuracy: 0.001)
    }

    /// UI Size zooms the skin as Plexamp desktop's Font Size does: 100% is Plexamp's Normal, 0.8.
    func testUISizeIsTheDesktopZoom() {
        XCTAssertEqual(PlexampSkinMainView.zoom(1), 0.8, accuracy: 1e-9)
        XCTAssertEqual(PlexampSkinMainView.zoom(1.5), 1.2, accuracy: 1e-9)
    }

    /// A row being swiped reads how far it's pulled, as a share and in points, and armed past 40%.
    func testASwipedRowReadsItsSwipe() {
        var content = PlexampSkinContent()
        content.queue = (0..<3).map { .init(title: "T\($0)", artist: "A", album: "B", duration: 200, rating: -1,
                                              albumID: 1, artistID: 1, cover: nil) }
        content.current = 0
        content.swipe = (index: 2, x: -150, width: 300)
        let row = content.record(2), other = content.record(1)
        XCTAssertEqual(PlexampBuiltins.member(row, "swipe").number, -0.5, accuracy: 1e-9)
        XCTAssertEqual(PlexampBuiltins.member(row, "swipeX").number, -150)
        XCTAssertTrue(PlexampBuiltins.member(row, "swipeArmed").truth)
        XCTAssertEqual(PlexampBuiltins.member(other, "swipe").number, 0, "only the row swiped")
        content.swipe = (index: 2, x: -60, width: 300)
        XCTAssertFalse(PlexampBuiltins.member(content.record(2), "swipeArmed").truth, "a fifth: not yet")
    }

    /// A row carries its plays only for a skin that reads them (`PlexampSkin.readsPlays`), as each row costs a calendar to make.
    func testARowHasItsPlaysOnlyWhenTheSkinReadsThem() {
        var content = PlexampSkinContent()
        content.queue = [PlexampSkinContent.Entry(title: "t", plays: PlexampPlays(count: 3, last: nil))]
        XCTAssertEqual(PlexampBuiltins.member(content.record(0), "plays").whole, 0)
        XCTAssertEqual(PlexampBuiltins.member(content.record(0, plays: true), "plays").whole, 3)
    }
}
