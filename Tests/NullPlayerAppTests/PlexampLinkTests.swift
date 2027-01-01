import AppKit
import XCTest
@testable import NullPlayer

/// A text's `links`, a node's `cursor`, and how a queue's rows are swiped and appear. Numbers are Plexamp 5.1.0-beta.6's, measured
/// with `probes/links.json`, `swiped.json` and `stagger.json`.
@MainActor
final class PlexampLinkTests: XCTestCase {
    private func stage(_ children: [[String: Any]], program: String = "") throws -> PlexampSkinStage {
        var json: [String: Any] = ["format": 0, "name": "Links", "scale": false, "landscape": "root",
                                   "root": ["type": "box", "style": ["width": "100%", "height": "100%"], "children": children]]
        if !program.isEmpty { json["program"] = program }
        let skin = try PlexampSkin(package: PlexampSkinPackage(url: URL(fileURLWithPath: "/links.json"), name: "Links", json: json, root: nil, files: [:]))
        let stage = PlexampSkinStage(skin: skin)
        PlexampFixture.apply(to: stage)
        return stage
    }

    private func text(_ words: String, _ more: [String: Any] = [:]) -> [String: Any] {
        ["type": "text", "text": words, "size": 20, "color": "#ffffff", "style": ["position": "absolute", "left": 10, "top": 10, "width": 380, "height": 30]]
            .merging(more) { $1 }
    }

    @discardableResult
    private func draw(_ stage: PlexampSkinStage) throws -> NSBitmapImageRep {
        NSBitmapImageRep(cgImage: try XCTUnwrap(stage.frame(window: CGSize(width: 400, height: 300), pixelRatio: 1)))
    }

    private func rgb(_ image: NSBitmapImageRep, _ x: CGFloat, _ y: CGFloat) throws -> [Int] {
        let c = try XCTUnwrap(image.colorAt(x: Int(x), y: Int(y)))
        return [c.redComponent, c.greenComponent, c.blueComponent].map { Int(($0 * 255).rounded()) }
    }

    private func firstText(_ stage: PlexampSkinStage) throws -> PlexampSceneNode {
        var found: PlexampSceneNode?
        stage.lastScene?.visit { if found == nil, $0.type == "text" { found = $0 } }
        return try XCTUnwrap(found)
    }

    func testThePlayingTracksNamesAreLinks() throws {
        let stage = try stage([text("{title} by {artist}[ on {albumYear}] {year}", ["links": true, "case": "upper", "action": ""])])
        try draw(stage)
        let n = try firstText(stage)
        XCTAssertEqual(n.textWords, "SLOW WEATHER BY THE TIDEWATER BAND ON COASTLINE (2019) 2019")
        let words = n.textWords as NSString
        XCTAssertEqual(n.links.map { words.substring(with: NSRange($0.range)) }, ["SLOW WEATHER", "THE TIDEWATER BAND", "COASTLINE"], "a year has no page here")
        XCTAssertEqual(n.links.map(\.field.rawValue), [1, 6, 4], "`link`, as Plexamp numbers them")
        XCTAssertEqual(n.links.map(\.action), [.showAlbum, .showArtist, .showAlbum])
        XCTAssertTrue(n.isControl, "for its links, though its words do nothing")
        XCTAssertEqual(n.cursor, "pointer")
    }

    func testOnlyATextThatAsksHasLinks() throws {
        let item: [String: Any] = ["type": "text", "text": "{title}", "size": 12, "links": true]
        for node in [text("{title}"), text("{title}", ["links": false]), ["type": "repeat", "of": "queue", "count": 1, "item": item]] {
            let stage = try stage([node])
            try draw(stage)
            XCTAssertEqual(try firstText(stage).links, [])
        }
        let empty = try stage([text("{album}", ["links": true])])
        empty.content.fields["album"] = ""
        try draw(empty)
        XCTAssertEqual(try firstText(empty).links, [])
    }

    func testEachCreditedArtistIsALinkAndTheWordsBetweenAreFainter() throws {
        let white: [String: Any] = ["links": ["color": "#ff0000", "joinOpacity": 0.5], "case": "none"]
        func artists(_ artist: String, _ credits: [String], _ more: [String: Any] = [:]) throws -> (PlexampSkinStage, PlexampSceneNode) {
            let stage = try self.stage([text("by {artist}", white.merging(more) { $1 })])
            stage.content.fields["artist"] = PlexampTextLink.line(artist, credits: credits)
            stage.content.credits = credits
            try draw(stage)
            return (stage, try firstText(stage))
        }
        let (stage, n) = try artists("Simon & Garfunkel feat. Ada", ["Simon & Garfunkel", "Ada"])
        XCTAssertEqual(n.links.map(\.action), [.showCredit("Simon & Garfunkel"), .showCredit("Ada")])
        XCTAssertEqual(n.links.map(\.field.number), [6, 6])
        XCTAssertEqual(n.joins.map { (n.textWords as NSString).substring(with: NSRange($0)) }, [" feat. "])
        XCTAssertEqual(stage.renderer.joinColor(n, ink: 0xFFFF_FFFF), 0x80FF_FFFF)
        XCTAssertEqual(try artists("Ada", ["Ada", "Bo", "Cy"]).1.textWords, "by Ada, Bo & Cy", "a source that names the first alone")
        XCTAssertEqual(try artists("Drake ft. Future", []).1.links.map(\.action), [.showArtist], "Plex has this as one artist")
        XCTAssertEqual(try artists("Simon & Garfunkel", []).1.links.map(\.action), [.showArtist], "no credits: one link")
        XCTAssertEqual(try artists("Another", ["Ada", "Bo"]).1.links.map(\.action), [.showArtist], "another track's credits")
    }

    func testWhatTheQueuePlaysFromIsALinkWhenItHasAPage() throws {
        for opens in [true, false] {
            let stage = try stage([text("from {playingFrom.title}", ["links": true])])
            stage.content.fields["playingFrom.title"] = "Night Drive"
            stage.content.playingFromOpens = opens
            try draw(stage)
            let n = try firstText(stage)
            XCTAssertEqual(n.textWords, "from Night Drive")
            XCTAssertEqual(n.links.map(\.action), opens ? [.showPlayingFrom] : [], "a station stays plain")
        }
    }

    func testTheSpacesAtATextsEndsAreDropped() throws {
        for links in [true, false] {
            let stage = try stage([text("{guestDjName} by  {artist}  ", ["links": links])])
            try draw(stage)
            XCTAssertEqual(try firstText(stage).textWords, "by  The Tidewater Band")
        }
    }

    /// A link's words lose their spaces at the ends too, and the link moves in with them.
    func testALinkLosesTheSpacesAtItsEnds() throws {
        let stage = try stage([text("{artist}", ["links": true])])
        stage.content.fields["artist"] = "  Artist  "
        try draw(stage)
        let n = try firstText(stage)
        XCTAssertEqual(n.textWords, "Artist")
        XCTAssertEqual(n.links.map(\.range), [0..<6])
    }

    func testACutLinkEndsBeforeItsEllipsis() throws {
        let stage = try stage([text("{title}", ["links": true, "style": ["position": "absolute", "left": 0, "top": 0, "width": 70, "height": 30]])])
        try draw(stage)
        let n = try firstText(stage), line = try XCTUnwrap(n.textLayout.lines.first)
        XCTAssertTrue(n.textLayout.isCut)
        XCTAssertLessThan(try XCTUnwrap(stage.renderer.linkPlaces(n).first).rect.maxX, n.textLayout.width(of: line) - 8)
    }

    func testTheLinkUnderThePointerWearsItsChip() throws {
        let stage = try stage([text("{title} by {artist}", ["links": ["chip": "#0000ff", "pad": 6, "radius": 0, "color": "#00ff00", "hoverColor": "#ff0000"]])])
        try draw(stage)
        let n = try firstText(stage), places = stage.renderer.linkPlaces(n)
        XCTAssertEqual(places.map(\.link), [0, 1])
        let shown = try XCTUnwrap(PlexampFrameSnapshot(stage)), title = places[0].rect
        XCTAssertEqual(shown.link(at: CGPoint(x: title.midX, y: title.midY), in: n), 0)
        XCTAssertNil(shown.link(at: CGPoint(x: title.maxX + 8, y: title.midY), in: n), "the words between")
        stage.renderer.hoveredControl = PlexampRenderer.key(n)
        stage.renderer.hoveredLink = 0
        let image = try draw(stage)
        XCTAssertEqual(try rgb(image, title.minX - 4, title.midY), [0, 0, 255], "`pad` past the words")
        XCTAssertEqual(try rgb(image, title.maxX + 9, title.minY + 1), [0, 0, 0])
        func inks(_ r: CGRect) throws -> (red: Int, green: Int) {
            var out = (red: 0, green: 0)
            for x in Int(r.minX)..<Int(r.maxX) { for y in Int(r.minY)..<Int(r.maxY) {
                let c = try rgb(image, CGFloat(x), CGFloat(y))
                if c[0] > 200 { out.red += 1 }
                if c[1] > 200 { out.green += 1 }
            } }
            return out
        }
        XCTAssertGreaterThan(try inks(title).red, 20)
        XCTAssertEqual(try inks(title).green, 0)
        XCTAssertGreaterThan(try inks(places[1].rect).green, 20)
    }

    func testAGlyphsProgramReadsItsLink() throws {
        let source = "void item(int i, int n, out Glyph p) { p.dy = linkHovered > 0.5 ? 100.0 : link == 6 ? 200.0 : 0.0; }"
        let stage = try stage([text("{title} by {artist}", ["links": ["chip": "none"], "glyphs": source])], program: "void main() { }")
        try draw(stage)
        let n = try firstText(stage), rects = stage.renderer.linkPlaces(n).map(\.rect)
        stage.renderer.hoveredControl = PlexampRenderer.key(n)
        stage.renderer.hoveredLink = 0
        let image = try draw(stage)
        func inked(_ r: CGRect) throws -> Bool {
            try (Int(r.minX)..<Int(r.maxX)).contains { x in try (Int(r.minY)..<Int(r.maxY)).contains { try rgb(image, CGFloat(x), CGFloat($0))[0] > 128 } }
        }
        XCTAssertFalse(try inked(rects[0]))
        XCTAssertTrue(try inked(rects[0].offsetBy(dx: 0, dy: 100)), "the hovered name")
        XCTAssertTrue(try inked(rects[1].offsetBy(dx: 0, dy: 200)), "the artist's")
        XCTAssertTrue(try inked(CGRect(x: rects[0].maxX, y: rects[0].minY, width: rects[1].minX - rects[0].maxX, height: rects[0].height)), "the plain words")
    }

    /// It stops under the pointer, and let go waits its pause and goes on from there.
    func testASlidingTextHoldsStillUnderThePointer() throws {
        let stage = try stage([text("{title} by {artist} on {album}", ["links": true, "scroll": "loop", "scrollPause": 1, "scrollSpeed": 10,
                                                                     "style": ["position": "absolute", "left": 0, "top": 0, "width": 60, "height": 30]])])
        func x(_ t: Double, held: Bool) throws -> Double {
            stage.machine.inputs["realTime"] = .float(t)
            let n = try stage.lastScene.map { _ in try firstText(stage) }
            stage.renderer.hoveredControl = held ? n.map(PlexampRenderer.key) : nil
            try draw(stage)
            return Double(try XCTUnwrap(stage.renderer.linkPlaces(firstText(stage)).first).rect.minX)
        }
        XCTAssertEqual(try x(20, held: false), 0, accuracy: 0.01)
        XCTAssertEqual(try x(23, held: false), -20, accuracy: 0.01)
        XCTAssertEqual(try x(23.5, held: true), -25, accuracy: 0.01)
        XCTAssertEqual(try x(30, held: true), -25, accuracy: 0.01)
        XCTAssertEqual(try x(30.1, held: false), -25, accuracy: 0.01)
        XCTAssertEqual(try x(31.1, held: false), -25, accuracy: 0.01)
        XCTAssertEqual(try x(32.1, held: false), -35, accuracy: 0.01)
    }

    /// `linkOfCharacters` has one entry per scalar of the words, and the title's characters hold the title's link.
    func testLinkOfCharactersGivesEachScalarItsLink() throws {
        let stage = try stage([text("x{title}y", ["links": true])])
        try draw(stage)
        let n = try firstText(stage), table = n.linkOfCharacters()
        XCTAssertEqual(table.count, n.textWords.unicodeScalars.count)
        XCTAssertNil(table[0])
        XCTAssertEqual(table[1], 0)
        XCTAssertNil(table[table.count - 1])
    }

    /// Counted by scalar, not by character or UTF-16 unit: a combining mark and an emoji (two UTF-16 units) each take one entry.
    func testLinkOfCharactersCountsScalarsAfterACombiningMarkAndAnEmoji() throws {
        let stage = try stage([text("x{title}y", ["links": true])])
        stage.content.fields["title"] = "e\u{301}\u{1F600}"
        try draw(stage)
        let n = try firstText(stage)
        XCTAssertEqual(n.textWords, "xe\u{301}\u{1F600}y")
        XCTAssertEqual(n.linkOfCharacters(), [nil, 0, 0, 0, nil])
    }

    /// A link on the first of two lines recolours only its own line: the plain word on the line below stays white.
    func testALinkWrappedOntoItsOwnLineDoesNotRecolourTheLineBelow() throws {
        let style: [String: Any] = ["position": "absolute", "left": 10, "top": 10, "width": 80, "height": 60, "lineHeight": 30]
        let stage = try stage([text("{title} tail", ["links": ["color": "#ff0000"], "lines": 2, "style": style])])
        stage.content.fields["title"] = "Alpha"
        let image = try draw(stage)
        func pixels(_ yRange: Range<Int>, _ match: @escaping ([Int]) -> Bool) throws -> Int {
            try yRange.reduce(0) { count, y in try (10..<90).reduce(count) { c, x in
                match(try rgb(image, CGFloat(x), CGFloat(y))) ? c + 1 : c
            } }
        }
        let isRed: ([Int]) -> Bool = { $0[0] > 200 && $0[1] < 100 && $0[2] < 100 }, isWhite: ([Int]) -> Bool = { $0.allSatisfy { $0 > 200 } }
        XCTAssertGreaterThan(try pixels(10..<40, isRed), 0, "the link's own line is red")
        XCTAssertEqual(try pixels(40..<70, isRed), 0, "the line below is not red")
        XCTAssertGreaterThan(try pixels(40..<70, isWhite), 0, "the line below is drawn, in the text's own colour")
    }

    func testANodesOwnCursorComesFirst() throws {
        let stage = try stage([["type": "button", "action": "next", "cursor": "default"], ["type": "box", "drag": true], ["type": "box", "cursor": "grabbing"],
                               ["type": "box"]])
        try draw(stage)
        XCTAssertEqual(stage.lastScene?.root.children.map(\.cursor), ["default", "grab", "grabbing", nil])
    }

    /// The red behind a swiped row is a pill 4 points in from what the row has uncovered; `"swiped": "none"` fades the row.
    func testASwipedRowUncoversThePillOrFades() throws {
        func swiped(_ more: [String: Any], x: Double = -75) throws -> NSBitmapImageRep {
            let list: [String: Any] = ["type": "repeat", "of": "queue", "from": "current", "count": 2, "style": ["position": "absolute", "left": 50, "top": 0, "width": 300],
                                       "item": ["type": "box", "fill": "#ffffff", "style": ["width": 300, "height": 50]]]
            let stage = try stage([list.merging(more) { $1 }])
            stage.content.swipe = (index: 3, x: x, width: 300)
            return try draw(stage)
        }
        let red = try swiped([:])
        XCTAssertEqual(try rgb(red, 285, 90), [233, 91, 67])
        XCTAssertEqual(try rgb(red, 277, 75), [0, 0, 0], "the gap beside the row")
        XCTAssertEqual(try rgb(red, 300, 52), [0, 0, 0], "and over the pill")
        XCTAssertEqual(try rgb(red, 20, 75), [255, 255, 255], "the row isn't cut at its list's edge")
        let pulled = try swiped([:], x: -400)
        XCTAssertEqual(try rgb(pulled, 30, 90), [0, 0, 0], "no red left of the row's own place, however far it is pulled")
        XCTAssertEqual(try rgb(pulled, 60, 90), [233, 91, 67])
        let faded = try swiped(["swiped": "none"])
        XCTAssertEqual(try rgb(faded, 300, 75), [0, 0, 0])
        XCTAssertEqual(try rgb(faded, 200, 75)[0], 204, accuracy: 1)
        XCTAssertEqual(try rgb(faded, 200, 25)[0], 255)
    }

    /// A node outside a repeat that waits for a picture that isn't in does not hold back the entries placed with it.
    func testAPictureOutsideARepeatDoesNotHoldItsEntries() throws {
        let item: [String: Any] = ["type": "box", "fill": "#ffffff", "waitFor": "item", "appear": ["fade": 0.01, "stagger": 1], "style": ["width": 20, "height": 20]]
        let art: [String: Any] = ["type": "box", "fill": "#ffffff", "waitFor": "art", "style": ["position": "absolute", "left": 200, "top": 200, "width": 20, "height": 20]]
        let stage = try stage([art, ["type": "repeat", "of": "queue", "from": -1, "count": 3, "item": item]])
        stage.content.cover = nil
        stage.machine.inputs["artCurrent"] = .bool(false)
        func shown(_ t: Double) throws -> [Bool] {
            stage.machine.inputs["realTime"] = .float(t)
            let image = try draw(stage)
            return try [10, 30, 50].map { try rgb(image, 10, $0)[0] > 128 }
        }
        _ = try shown(20)
        XCTAssertEqual(try shown(20.5), [false, true, false])
    }

    /// A skin that has shown hundreds of waiting entries keeps those on screen: only the ones no longer drawn are forgotten.
    func testEntriesOnScreenStayWhenOldOnesAreForgotten() throws {
        let item: [String: Any] = ["type": "box", "fill": "#ffffff", "waitFor": "item", "appear": ["fade": 1], "style": ["width": 20, "height": 20]]
        let stage = try stage([["type": "repeat", "of": "queue", "from": -1, "count": 3, "item": item]])
        func shown(_ t: Double) throws -> [Bool] {
            stage.machine.inputs["realTime"] = .float(t)
            let image = try draw(stage)
            return try [10, 30, 50].map { try rgb(image, 10, $0)[0] > 128 }
        }
        _ = try shown(20)
        XCTAssertEqual(try shown(25), [true, true, true])
        let gone = NSObject()
        for i in 0..<600 { stage.renderer.appearing[.init(node: ObjectIdentifier(gone), entry: i)] = .init(seen: 1, turn: 0, order: 0) }
        XCTAssertEqual(try shown(25.1), [true, true, true])
        // One more entry comes into the list: it waits, they don't, and those gone are let go of.
        let old = try XCTUnwrap(stage.renderer.appearing.keys.first { $0.node != ObjectIdentifier(gone) })
        stage.renderer.appearing[old] = nil
        XCTAssertEqual(try shown(25.2).filter { $0 }.count, 2)
        XCTAssertEqual(stage.renderer.appearing.count, 3)
    }

    /// Entries placed together start `stagger` apart, the playing one first, then the next, then the one before.
    func testEntriesAppearInTurnFromThePlayingOne() throws {
        let item: [String: Any] = ["type": "box", "fill": "#ffffff", "waitFor": "item", "appear": ["fade": 0.01, "stagger": 1], "style": ["width": 20, "height": 20]]
        let stage = try stage([["type": "repeat", "of": "queue", "from": -1, "count": 3, "item": item]])
        func shown(_ t: Double) throws -> [Bool] {
            stage.machine.inputs["realTime"] = .float(t)
            let image = try draw(stage)
            return try [10, 30, 50].map { try rgb(image, 10, $0)[0] > 128 }
        }
        _ = try shown(20)
        XCTAssertEqual(try shown(20.5), [false, true, false])
        XCTAssertEqual(try shown(21.5), [false, true, true])
        XCTAssertEqual(try shown(22.5), [true, true, true])
    }

    /// A press takes its link's action from the frame that drew the link, so a key kept from the frame before, with fewer links,
    /// still finds the right one.
    func testAPressTakesItsLinkFromTheFrameThatDrewIt() throws {
        let stage = try stage([text("{artist} {album}", ["links": true, "action": ""])])
        stage.content.fields["artist"] = "Mira"
        stage.content.fields["album"] = ""
        try draw(stage)
        let before = try firstText(stage)
        XCTAssertEqual(before.links.map(\.field), [.artist])
        stage.content.fields["album"] = "Beta"
        try draw(stage)
        let after = try firstText(stage)
        XCTAssertEqual(after.links.map(\.field), [.artist, .album])
        let snapshot = try XCTUnwrap(PlexampFrameSnapshot(stage))
        let album = try XCTUnwrap(after.drawnLinks.first { $0.link == 1 }?.rect)
        XCTAssertEqual(snapshot.action(at: CGPoint(x: album.midX, y: album.midY), in: before), .showAlbum)
    }

    /// A text whose picture was kept, so that this frame didn't draw it, is pressed all the same.
    func testALinkThatWasNotDrawnAgainIsStillHit() throws {
        let stage = try stage([text("{artist}", ["links": true])])
        try draw(stage)
        let n = try firstText(stage), place = try XCTUnwrap(n.drawnLinks.first?.rect)
        n.drawnLinks = []
        XCTAssertEqual(try XCTUnwrap(PlexampFrameSnapshot(stage)).action(at: CGPoint(x: place.midX, y: place.midY), in: n), .showArtist)
    }

    /// A linked text that slides under the pointer is hit where the hovered slide drew its link, not where a resting one would put it.
    func testALinkIsHitWhereTheHoveredSlideDrawsIt() throws {
        let style: [String: Any] = ["position": "absolute", "left": 0, "top": 0, "width": 120, "height": 30]
        let stage = try stage([text("{title} plain words that run on past the box", ["links": true, "scroll": "loop", "scrollPause": 1,
                                                                                        "scrollSpeed": "=hovered ? 50 : 25", "style": style])])
        stage.content.fields["title"] = "Ok"
        stage.machine.inputs["realTime"] = .float(3)
        try draw(stage)
        stage.machine.inputs["realTime"] = .float(13)
        try draw(stage)
        let resting = try XCTUnwrap(try firstText(stage).drawnLinks.first { $0.link == 0 }?.rect)
        let key = PlexampRenderer.key(try firstText(stage))
        stage.renderer.hoveredControl = key
        try draw(stage)
        let n = try firstText(stage)
        let drawn = try XCTUnwrap(n.drawnLinks.first { $0.link == 0 }?.rect)
        XCTAssertNotEqual(drawn.midX, resting.midX, "the hovered and resting slides are in different places")
        let snapshot = try XCTUnwrap(PlexampFrameSnapshot(stage))
        XCTAssertEqual(snapshot.link(at: CGPoint(x: drawn.midX, y: drawn.midY), in: n), 0)
    }

    /// A library list's rows rank by their distance from the playing one, as a queue's do: 10 (playing), 11, then 9.
    func testLibraryRowsAppearInTurnFromThePlayingOne() throws {
        let item: [String: Any] = ["type": "box", "fill": "#ffffff", "waitFor": "item", "appear": ["fade": 0.01, "stagger": 1], "style": ["width": 20, "height": 20]]
        let stage = try stage([["type": "repeat", "of": "lists.all", "from": -1, "count": 3, "item": item]])
        stage.content.lists["all"] = PlexampLibraryList(state: .ready, entries: (0..<15).map { .init(title: "Album \($0)", cover: PlexampFixture.cover) }, current: 10)
        func shown(_ t: Double) throws -> [Bool] {
            stage.machine.inputs["realTime"] = .float(t)
            let image = try draw(stage)
            return try [10, 30, 50].map { try rgb(image, 10, $0)[0] > 128 }
        }
        _ = try shown(20)
        XCTAssertEqual(try shown(20.5), [false, true, false])
        XCTAssertEqual(try shown(21.5), [false, true, true])
        XCTAssertEqual(try shown(22.5), [true, true, true])
    }
}
