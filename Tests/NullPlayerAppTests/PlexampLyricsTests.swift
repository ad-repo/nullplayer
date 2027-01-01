import XCTest
@testable import NullPlayer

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

    // MARK: - On a stage

    private func stage(_ list: String, at time: Double, text: String = PlexampLyricsTests.lines) throws -> PlexampSkinStage {
        let json = #"{ "name": "l", "scale": { "fit": [400, 400] }, "root": { "type": "box", "style": { "flex": 1 }, "children": [\#(list)] } }"#
        let package = PlexampSkinPackage(url: URL(fileURLWithPath: "/l.json"), name: "l", json: try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]))
        let stage = PlexampSkinStage(skin: try PlexampSkin(package: package), shaders: nil)
        stage.content.lyrics = PlexampLyricsMoment(try lyrics(text), at: time)
        stage.machine.inputs["playing"] = .bool(true)
        return stage
    }

    private func draw(_ stage: PlexampSkinStage, clock: Double = 0) throws -> [PlexampSceneNode] {
        stage.machine.inputs["realTime"] = .float(clock)
        XCTAssertNotNil(stage.frame(window: CGSize(width: 400, height: 400), pixelRatio: 1))
        return try XCTUnwrap(stage.lastScene).root.children[0].children
    }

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

    private static func count(_ image: CGImage, _ matches: (UInt8, UInt8, UInt8) -> Bool) -> Int {
        let ctx = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let p = ctx.data!.assumingMemoryBound(to: UInt8.self)
        return (0..<image.width * image.height).filter { matches(p[$0 * 4], p[$0 * 4 + 1], p[$0 * 4 + 2]) }.count
    }
}
