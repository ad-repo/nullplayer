import XCTest
@testable import NullPlayer

@MainActor
final class PlexampLyricsTests: XCTestCase {
    /// Two word-timed lines with a seven-second rest between them.
    private static let words = "[00:10.00]<00:10.00>Hello <00:11.00>there\n[00:20.00]<00:20.00>Good <00:21.00>bye"
    /// Nine lines, one every four seconds from 10.
    private static let lines = (0..<9).map { String(format: "[00:%02d.00]Line %d", 10 + $0 * 4, $0) }.joined(separator: "\n")

    private func lyrics(_ text: String, duration: Double = 60) throws -> PlexampLyrics {
        try XCTUnwrap(PlexampLyrics(Lyrics.parse(text), duration: duration))
    }

    func testARestOfFiveSecondsIsALineOfItsOwn() throws {
        let made = try lyrics(Self.words)
        XCTAssertEqual(made.lines.map(\.isRest), [true, false, true, false])
        XCTAssertEqual(made.lines[2].start, 12.5, accuracy: 0.01, "the last word is as long as the others and half again")
        XCTAssertEqual(made.lines[2].end, 20)
        XCTAssertEqual(made.lines[2].words.count, 3)
        XCTAssertFalse(try lyrics(Self.lines).lines.contains(where: \.isRest), "a song timed by the line has none")
        XCTAssertNil(PlexampLyrics(Lyrics.parse("no times"), duration: 60))
    }

    func testAWordIsSungByItsOwnTimesAndALineTimedLineLightsWhole() throws {
        let made = try lyrics(Self.words), moment = PlexampLyricsMoment(made, at: 10.5)
        let sung = moment.sung(made.lines[1], in: "HELLO THERE")
        XCTAssertEqual(sung.map(\.lit), [0.5, 0])
        XCTAssertEqual(sung.map(\.rel), [0, 1])
        XCTAssertEqual(sung[0].letter(2, of: 5).progress, 0.5, accuracy: 0.001, "the third letter of five is half sung")
        let plain = try lyrics(Self.lines), line = PlexampLyricsMoment(plain, at: 11)
        XCTAssertEqual(line.sung(plain.lines[0], in: "Line 0").map(\.lit), [1])
        XCTAssertEqual(line.sung(plain.lines[1], in: "Line 1").map(\.lit), [0])
    }

    private static let song = Track(url: URL(fileURLWithPath: "/song.mp3"), title: "Song", duration: 60)

    /// Follows the song, waits for its lookup, and reads the lyrics line as the skin shows it.
    private func followAndShow(_ lyrics: PlexampSkinLyrics, _ machine: PlexampMachine) async -> Double {
        lyrics.follow(Self.song, duration: 60, onChange: nil)
        _ = await lyrics.lookup?.value
        lyrics.follow(Self.song, duration: 60, onChange: nil)
        var content = PlexampSkinContent()
        lyrics.show(at: 11, machine, &content)
        return machine.inputs["lyrics"].number
    }

    /// Lyrics whose server couldn't be asked are asked again once the retry is due, with the same song still on.
    func testAFailedLookupIsAskedAgainOnceTheRetryIsDue() async throws {
        var asked = 0, answer = LyricsLookup.failed, now = Date()
        let lyrics = PlexampSkinLyrics(ask: { _ in asked += 1; return answer }, clock: { now })
        lyrics.isRead = true
        let machine = PlexampMachine()
        _ = await followAndShow(lyrics, machine)
        now.addTimeInterval(30)
        _ = await followAndShow(lyrics, machine)
        XCTAssertEqual(asked, 1, "not at every frame")
        now.addTimeInterval(31)
        answer = .found(Lyrics.parse(Self.lines))
        let shown = await followAndShow(lyrics, machine)
        XCTAssertEqual(asked, 2)
        XCTAssertEqual(shown, 1)
    }

    /// A song known to have no lyrics is not asked about again.
    func testASettledLookupIsNotAskedAgain() async throws {
        var asked = 0, now = Date()
        let lyrics = PlexampSkinLyrics(ask: { _ in asked += 1; return .absent }, clock: { now })
        lyrics.isRead = true
        let machine = PlexampMachine()
        for _ in 0..<3 {
            _ = await followAndShow(lyrics, machine)
            now.addTimeInterval(61)
        }
        XCTAssertEqual(asked, 1)
    }

    // MARK: - On a stage

    private func stage(_ list: String, at time: Double, text: String = PlexampLyricsTests.lines) throws -> PlexampSkinStage {
        let json = #"{ "name": "l", "scale": { "fit": [400, 400] }, "root": { "type": "box", "style": { "flex": 1 }, "children": [\#(list)] } }"#
        let package = PlexampSkinPackage(url: URL(fileURLWithPath: "/l.json"), name: "l", json: try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]))
        let stage = PlexampSkinStage(skin: try PlexampSkin(package: package), shaders: nil)
        Self.show(try lyrics(text), at: time, stage)
        stage.machine.inputs["playing"] = .bool(true)
        return stage
    }

    /// The moment as the app shows it: its lines' fields, for `{line}`, are set with the lyrics.
    @MainActor private static func show(_ lyrics: PlexampLyrics, at time: Double, _ stage: PlexampSkinStage) {
        PlexampSkinLyrics.show(PlexampLyricsMoment(lyrics, at: time), at: time, isShown: false, stage.machine, &stage.content)
    }

    private func draw(_ stage: PlexampSkinStage, clock: Double = 0) throws -> [PlexampSceneNode] {
        stage.machine.inputs["realTime"] = .float(clock)
        XCTAssertNotNil(stage.frame(window: CGSize(width: 400, height: 400), pixelRatio: 1))
        return try XCTUnwrap(stage.lastScene).root.children[0].children
    }

    private static func all(_ n: PlexampSceneNode) -> [PlexampSceneNode] { [n] + n.children.flatMap(all) }

    private static let row = #""item": { "type": "box", "style": { "height": 100 } }"#

    func testAListHoldsTheLineBeingSungAtItsAnchor() throws {
        let list = #"{ "type": "repeat", "of": "lyrics", "from": "start", "anchor": 0.25, "animate": false, "style": { "flex": 1 }, \#(Self.row) }"#
        let rows = try draw(stage(list, at: 27))
        XCTAssertEqual(rows.first { $0.lyric?.index == 4 }?.frame.midY, 100)
        XCTAssertEqual(try draw(stage(list, at: 0)).first?.frame.midY, 100, "before the first line it waits there")
        // With `ends` it starts with its first line at the top and finishes with its last at the bottom.
        for (ends, top, foot) in [("0", CGFloat(0), CGFloat(400)), ("0.1", 40, 360)] {
            let list = list.replacingOccurrences(of: #""animate""#, with: #""ends": \#(ends), "animate""#)
            XCTAssertEqual(try draw(stage(list, at: 0)).first?.frame.minY, top)
            XCTAssertEqual(try draw(stage(list, at: 50)).last?.frame.maxY, foot)
        }
        let next = try draw(stage(list.replacingOccurrences(of: #""from": "start", "#, with: ""), at: 27))
        XCTAssertEqual(next.first?.lyric?.index, 5, "a list begins with the next line unless it says")
        XCTAssertEqual(next.first?.frame.minY, 0)
        let off = list.replacingOccurrences(of: #""animate""#, with: #""ends": false, "animate""#)
        XCTAssertEqual(try draw(stage(off, at: 0)).first?.frame.midY, 100)
    }

    /// `order: "reversed"` lays a held list out from its last line up, the line being sung still at its anchor (measured in
    /// Plexamp 5.1.0-beta.6).
    func testAReversedListHoldsItsLineWithTheNextOnesAbove() throws {
        func lines(_ keys: String) throws -> [Int: CGFloat] {
            let list = #"{ "type": "repeat", "of": "lyrics", "order": "reversed", "anchor": 0.5, "animate": false, \#(keys) "style": { "flex": 1 }, \#(Self.row) }"#
            return Dictionary(uniqueKeysWithValues: try draw(stage(list, at: 27)).map { ($0.lyric?.index ?? -1, $0.frame.midY) })
        }
        XCTAssertEqual(try lines(#""from": -1, "count": 3,"#), [5: 100, 4: 200, 3: 300])
        XCTAssertEqual(try lines(#""from": 0,"#), [8: -200, 7: -100, 6: 0, 5: 100, 4: 200])
        XCTAssertEqual(try lines(""), [8: 50, 7: 150, 6: 250, 5: 350], "without the line being sung it begins with its first row, the song's last line")
    }

    func testAReversedListScrollsTheWayItIsDragged() throws {
        let list = #"{ "type": "repeat", "of": "lyrics", "order": "reversed", "browse": true, "animate": false, "from": "start", "style": { "flex": 1 }, \#(Self.row) }"#
        let stage = try stage(list, at: 27)
        XCTAssertEqual(try draw(stage).first { $0.lyric?.index == 4 }?.frame.midY, 200)
        stage.browse(try XCTUnwrap(stage.lastScene).root.children[0], by: 150)
        XCTAssertEqual(try draw(stage).first { $0.lyric?.index == 4 }?.frame.midY, 350)
    }

    /// `from: "previous"` draws the lines before the one sung, none of them in view of it: such a list begins with its first line.
    func testAHeldListOfThePreviousLinesBeginsWithTheFirst() throws {
        let list = #"{ "type": "repeat", "of": "lyrics", "from": "previous", "anchor": 0.5, "animate": false, "style": { "flex": 1 }, \#(Self.row) }"#
        XCTAssertEqual(Dictionary(uniqueKeysWithValues: try draw(stage(list, at: 27)).map { ($0.lyric?.index ?? -1, $0.frame.midY) }), [0: 50, 1: 150, 2: 250, 3: 350])
    }

    func testAScrolledListStaysUntilFourSecondsAfter() throws {
        let list = #"{ "type": "repeat", "of": "lyrics", "browse": true, "animate": false, "from": -1, "count": 3, "style": { "flex": 1 }, \#(Self.row) }"#
        let stage = try stage(list, at: 27)
        XCTAssertEqual(try draw(stage).compactMap { $0.lyric?.index }, [3, 4, 5])
        stage.browse(try XCTUnwrap(stage.lastScene).root.children[0], by: -150)
        let rows = try draw(stage)
        XCTAssertTrue(stage.machine.inputs["browsing"].truth)
        XCTAssertEqual(rows.count, 9, "every line can be scrolled to")
        XCTAssertEqual(rows[4].frame.midY, 50)
        XCTAssertEqual(rows.filter(\.isControl).count, 4, "a line drawn outside the list takes no press")
        stage.browsing?.at -= PlexampSkinStage.browseRests
        XCTAssertEqual(try draw(stage).first { $0.lyric?.index == 4 }?.frame.midY, 200)
        XCTAssertFalse(stage.machine.inputs["browsing"].truth)
    }

    func testAHeldListNumbersWhatItDraws() throws {
        let list = #"{ "type": "repeat", "of": "lyrics", "anchor": 0.5, "from": -1, "count": 3, "animate": false, "style": { "flex": 1 }, \#(Self.row) }"#
        let rows = try draw(stage(list, at: 27))
        XCTAssertEqual(rows.map { Self.field($0, "index") }, [0, 1, 2])
        XCTAssertEqual(rows.map { Self.field($0, "count") }, [3, 3, 3])
    }

    func testAButtonLineOutsideAScrolledListTakesNoPress() throws {
        let list = #"{ "type": "repeat", "of": "lyrics", "browse": true, "animate": false, "from": -1, "count": 3, "style": { "flex": 1 }, "item": { "type": "button", "style": { "height": 100 } } }"#
        let stage = try stage(list, at: 27)
        _ = try draw(stage)
        stage.browse(try XCTUnwrap(stage.lastScene).root.children[0], by: -150)
        XCTAssertEqual(try draw(stage).filter(\.isControl).count, 4, "only the lines within the list are its controls")
    }

    func testALineOfAScreenThatIsAwayTakesNoPressEvenWhenItsListHoldsIt() throws {
        let list = #"{ "type": "repeat", "of": "lyrics", "browse": true, "animate": false, "from": -1, "count": 3, "style": { "flex": 1 }, "item": { "type": "button", "style": { "height": 100 } } }"#
        let json = #"{ "name": "l", "scale": { "fit": [400, 400] }, "screens": { "page": { "seconds": 0.4 } }, "root": { "type": "box", "style": { "flex": 1 }, "children": [{ "type": "box", "screen": "page", "style": { "flex": 1 }, "children": [\#(list)] }] } }"#
        let skin = try PlexampSkin(package: PlexampSkinPackage(url: URL(fileURLWithPath: "/l.json"), name: "l", json: try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])))
        let stage = PlexampSkinStage(skin: skin, shaders: nil)
        Self.show(try lyrics(Self.lines), at: 27, stage)
        stage.machine.inputs["playing"] = .bool(true)
        // One that is leaving is drawn, and dead; one that is away is left out.
        var screen = PlexampScreen(isUp: true)
        screen.move(1, over: 1)
        screen.isUp = false
        screen.move(0.2, over: 0.4)
        stage.content.screens = ["page": screen]
        _ = stage.frame(window: CGSize(width: 400, height: 400), pixelRatio: 1)
        var buttons: [Bool] = []
        try XCTUnwrap(stage.lastScene).visit { if $0.type == "button" { buttons.append($0.isControl) } }
        XCTAssertFalse(buttons.isEmpty)
        XCTAssertFalse(buttons.contains(true), "the screen that is away holds every press, the list's lines too")
    }

    func testScrollsQueuedBeforeAPaintAddUp() throws {
        func moved(_ deltas: [CGFloat]) throws -> CGFloat {
            let list = #"{ "type": "repeat", "of": "lyrics", "browse": true, "animate": false, "from": -1, "count": 3, "style": { "flex": 1 }, \#(Self.row) }"#
            let stage = try stage(list, at: 27)
            _ = try draw(stage)
            let node = try XCTUnwrap(stage.lastScene).root.children[0]
            deltas.forEach { stage.browse(node, by: $0) }
            return try XCTUnwrap(draw(stage).first { $0.lyric?.index == 4 }).frame.midY
        }
        XCTAssertEqual(try moved([-20, -20]), try moved([-40]), accuracy: 0.001)
    }

    func testAListEasesFromWhereItWasWhenTheLineChanges() throws {
        let list = #"{ "type": "repeat", "of": "lyrics", "from": "start", "anchor": 0.25, "animate": { "seconds": 0.5 }, "style": { "flex": 1 }, \#(Self.row) }"#
        let stage = try stage(list, at: 27)
        XCTAssertEqual(try draw(stage, clock: 0).first { $0.lyric?.index == 5 }?.frame.midY, 200)
        Self.show(try lyrics(Self.lines), at: 31, stage)
        // The ease starts on this frame's clock: the list is still where it was a second ago, not at the line that has come.
        XCTAssertEqual(try draw(stage, clock: 1).first { $0.lyric?.index == 5 }?.frame.midY, 200)
        XCTAssertGreaterThan(try draw(stage, clock: 1.1).first { $0.lyric?.index == 5 }?.frame.midY ?? 0, 110, "a tenth into the ease, not at its end")
        XCTAssertEqual(try draw(stage, clock: 2).first { $0.lyric?.index == 5 }?.frame.midY, 100)
    }

    func testAPressedLineGoesOnlyToItsOwnTrack() throws {
        let line = try lyrics(Self.lines).lines[1], mine = UUID()
        let entry = PlexampLyricEntry(index: 1, isWord: false, line: line, isBrowsed: true, track: mine)
        XCTAssertEqual(entry.seekTime(playing: mine), line.start)
        XCTAssertNil(entry.seekTime(playing: UUID()), "a press that outlives its track goes nowhere")
    }

    func testAWordSweepClipsToTheFaceNotTheLineSpacing() throws {
        let node = ##"{ "type": "text", "text": "{line}", "size": 30, "lineHeight": 1, "color": "#0000ff", "sung": "#ff0000", "style": { "width": 300, "height": 60 } }"##
        let stage = try stage(node, at: 10.5, text: Self.words)
        stage.machine.inputs["realTime"] = .float(0)
        let picture = try XCTUnwrap(stage.frame(window: CGSize(width: 400, height: 400), pixelRatio: 1))
        let red = Self.rows(picture) { $0 > 150 && $2 < 80 }
        XCTAssertGreaterThan(red.rows, 8, "the sung part of the word is as tall as its glyphs, not a band of the line's spacing")
    }

    func testAHebrewWordLightsUpFromItsRight() throws {
        let node = ##"{ "type": "text", "text": "{line}", "size": 30, "color": "#0000ff", "sung": "#ff0000", "style": { "width": 300, "height": 60 } }"##
        let stage = try stage(node, at: 10.5, text: "[00:10.00]<00:10.00>\u{5E9}\u{5DC}\u{5D5}\u{5DD}\u{5E9}\u{5DC}\u{5D5}\u{5DD} <00:11.00>\u{5D0}\u{5D1}\n[00:12.00]<00:12.00>\u{5D0}")
        let picture = NSBitmapImageRep(cgImage: try XCTUnwrap(stage.frame(window: CGSize(width: 400, height: 400), pixelRatio: 1)))
        var (red, blue): ([Int], [Int]) = ([], [])
        for x in 0..<picture.pixelsWide { for y in 0..<60 {
            guard let c = picture.colorAt(x: x, y: y), c.alphaComponent > 0.5 else { continue }
            if c.redComponent > 0.6, c.blueComponent < 0.3 { red.append(x) } else if c.blueComponent > 0.6, c.redComponent < 0.3 { blue.append(x) }
        } }
        XCTAssertGreaterThan(try XCTUnwrap(red.min()), try XCTUnwrap(blue.max()) - 2, "sung from the right, what is still to come left of it")
    }

    func testASpacedLineFieldLightsSungLikeTheTightOne() throws {
        for text in ["{line}", "{ line }"] {
            let node = ##"{ "type": "text", "text": "\##(text)", "sung": "#ff0000", "style": { "width": 300, "height": 60 } }"##
            let stage = try stage(node, at: 10.5, text: Self.words)
            _ = try draw(stage)
            XCTAssertNotNil(Self.all(try XCTUnwrap(stage.lastScene).root).first { $0.type == "text" }?.sung, text)
        }
    }

    func testAScrolledRowOutsideTheListHasNoDrag() throws {
        let list = #"{ "type": "repeat", "of": "lyrics", "browse": true, "animate": false, "from": -1, "count": 3, "style": { "flex": 1 }, "item": { "type": "box", "drag": 1, "style": { "height": 100 } } }"#
        let stage = try stage(list, at: 27)
        _ = try draw(stage)
        stage.browse(try XCTUnwrap(stage.lastScene).root.children[0], by: -150)
        XCTAssertEqual(try draw(stage).filter { $0.dragID != nil }.count, 4, "only the lines within the list can be dragged")
    }

    func testABrowsedListReachesThePaddingAboveItsFirstLine() throws {
        let list = #"{ "type": "repeat", "of": "lyrics", "browse": true, "anchor": 0, "ends": 0, "animate": false, "style": { "flex": 1 }, \#(Self.row) }"#
        let stage = try stage(list, at: 27)
        _ = try draw(stage)
        // Held at the list's end (offset 500), a scroll up to 30 points is within `ends`, the first line's middle at 50 being the floor there.
        stage.browse(try XCTUnwrap(stage.lastScene).root.children[0], by: 470)
        XCTAssertEqual(try XCTUnwrap(draw(stage).first { $0.lyric?.index == 0 }).frame.midY, 20, accuracy: 0.001, "the scroll up past the first line's anchor is not lost")
    }

    func testAHugeSoftEdgeDraws() throws {
        let node = ##"{ "type": "text", "text": "{line}", "size": 30, "color": "#0000ff", "sung": { "color": "#ff0000", "soft": 1e20 }, "style": { "width": 300, "height": 60 } }"##
        XCTAssertNotNil(try stage(node, at: 10.5, text: Self.words).frame(window: CGSize(width: 400, height: 400), pixelRatio: 1))
    }

    func testTheReadyMadeViewAndEveryWayOfLightingDraw() throws {
        let item = ##"{ "type": "repeat", "of": "words", "from": 0, "count": 1, "item": { "type": "text", "text": "{item.text}", "size": 30, "color": "#0000ff", KEY } }"##
        let keys = [##""sung": "#ff0000""##, ##""sung": { "color": "#ff0000", "soft": 10 }"##, ##""sung": { "color": "#ff0000", "by": "word" }"##,
                    ##""sung": "#ff0000", "eachWord": "void item(int i, int n, out Word p) { p.lit = wordProgress; p.dy = -4.0 * wordAge; }""##,
                    ##""sung": "#ff0000", "glyphs": "void item(int i, int n, out Glyph p) { p.scale = 1.0 + letterProgress; }""##]
        for key in keys {
            let stage = try stage(item.replacingOccurrences(of: "KEY", with: key), at: 10.5, text: Self.words)
            stage.machine.inputs["realTime"] = .float(0)
            let picture = try XCTUnwrap(stage.frame(window: CGSize(width: 400, height: 400), pixelRatio: 1))
            let red = Self.count(picture) { $0 > 150 && $2 < 80 }, blue = Self.count(picture) { $2 > 150 && $0 < 80 }
            XCTAssertGreaterThan(red, 20, key)
            if key.contains("word\"") { XCTAssertEqual(blue, 0, key) } else { XCTAssertGreaterThan(blue, 20, key) }
        }
        let view = try stage(#"{ "type": "lyrics", "ends": false, "style": { "flex": 1 } }"#, at: 27)
        let rows = try draw(view)
        XCTAssertEqual(rows.count, 9)
        XCTAssertEqual(try XCTUnwrap(rows.first { $0.lyric?.index == 4 }).frame.midY, 400 * 0.38, accuracy: 0.6)
    }

    func testAWordIsFoundInUpperCase() throws {
        // Upper case spells "ß" as "SS", which is still found as that word.
        let made = try lyrics("[00:10.00]<00:10.00>Straße <00:11.00>ende")
        let sung = PlexampLyricsMoment(made, at: 11.5).sung(made.lines[1], in: "STRASSE ENDE")  // lines[0] is the rest before it
        XCTAssertEqual(sung.count, 2, "each word keeps its slot")
        XCTAssertEqual(sung.map(\.rel), [-1, 0])
        XCTAssertEqual(sung[0].lit, 1)
        XCTAssertEqual(sung[1].lit, 1.0 / 3, accuracy: 0.001)
    }

    func testReadsLyricsOnlyWhereASkinReadsThem() throws {
        func reads(_ json: String) throws -> Bool {
            let package = PlexampSkinPackage(url: URL(fileURLWithPath: "/l.json"), name: "l",
                                             json: try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]))
            return try PlexampSkin(package: package).readsLyrics
        }
        XCTAssertFalse(try reads(#"{ "name": "Lyrics Skin", "description": "Shows the lyrics", "root": { "type": "box" } }"#))
        XCTAssertTrue(try reads(#"{ "name": "l", "program": "out bool t; void main() { t = lyricsOn; }", "root": { "type": "box" } }"#))
        XCTAssertTrue(try reads(#"{ "name": "l", "root": { "type": "text", "text": "{line}" } }"#))
        XCTAssertTrue(try reads(#"{ "name": "l", "root": { "type": "text", "text": "{ line }" } }"#))
        XCTAssertFalse(try reads(#"{ "name": "l", "root": { "type": "particles", "shape": "line" } }"#), "no lookups for a skin that draws lines")
        XCTAssertTrue(try reads(#"{ "name": "l", "root": { "type": "repeat", "of": "words", "item": { "type": "box" } } }"#))
    }

    func testTheLastLineEndsWithTheTrack() throws {
        let text = "[00:10.00]First\n[00:58.00]Last"
        XCTAssertEqual(try lyrics(text, duration: 60).lines.last?.end, 60)
        XCTAssertEqual(try lyrics(text, duration: 0).lines.last?.end, 63, "a length not known gives the line five seconds")
    }

    func testAMinimumSizeBelowOnePointIsOnePoint() {
        var style = PlexampTextStyle()
        style.size = 30; style.lines = 2; style.lineHeight = 30; style.minSize = -1000
        // Too narrow for any size, so the shrinking runs to the least it is given.
        let floored = PlexampText.layout("one two three four", style, maxWidth: 1)
        style.minSize = 1
        XCTAssertEqual(floored.lineHeight, PlexampText.layout("one two three four", style, maxWidth: 1).lineHeight, accuracy: 0.001)
    }

    func testEvenLinesAndASmallestSize() {
        var style = PlexampTextStyle()
        style.size = 30; style.lines = 3
        let words = "one two three four five six seven"
        let plain = PlexampText.layout(words, style, maxWidth: 400)
        style.wrapsEvenly = true
        let even = PlexampText.layout(words, style, maxWidth: 400)
        XCTAssertEqual(even.lines.count, plain.lines.count)
        XCTAssertLessThan(even.size.width, plain.size.width)
        style.lines = 1; style.wrapsEvenly = false
        XCTAssertTrue(PlexampText.layout(words, style, maxWidth: 300).isCut)
        style.minSize = 10
        let fitted = PlexampText.layout(words, style, maxWidth: 300)
        XCTAssertFalse(fitted.isCut)
        XCTAssertEqual(fitted.size.height, 30 * 1.21, accuracy: 0.1, "one line keeps its own size's height")
    }

    private static func field(_ n: PlexampSceneNode, _ name: String) -> Double? {
        guard case .record(let record)? = n.entry else { return nil }
        return record[name]?.number
    }

    private static func bitmap(_ image: CGImage) -> [UInt8] {
        let ctx = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return Array(UnsafeBufferPointer(start: ctx.data!.assumingMemoryBound(to: UInt8.self), count: image.width * image.height * 4))
    }

    /// The pixels that match, as (row, column) pairs.
    private static func rows(_ image: CGImage, _ matches: (UInt8, UInt8, UInt8) -> Bool) -> (count: Int, rows: Int) {
        let p = bitmap(image)
        var hit = Set<Int>(), total = 0
        for i in 0..<image.width * image.height where matches(p[i * 4], p[i * 4 + 1], p[i * 4 + 2]) { hit.insert(i / image.width); total += 1 }
        return (total, hit.count)
    }

    private static func count(_ image: CGImage, _ matches: (UInt8, UInt8, UInt8) -> Bool) -> Int {
        let p = bitmap(image)
        return (0..<image.width * image.height).filter { matches(p[$0 * 4], p[$0 * 4 + 1], p[$0 * 4 + 2]) }.count
    }
}
