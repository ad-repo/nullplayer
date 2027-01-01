import XCTest
@testable import NullPlayer

/// `AIMPSkinTemplate`: a text control's template (`%time`, `%IF`, the track's fields, the string
/// functions). Lines marked NullPlayer's are its own decisions where AIMP's are not measured here.
final class AIMPSkinTemplateTests: XCTestCase {
    /// As AIMP 5.40 writes them (a test skin, Lumin's two time displays given each template, at
    /// 11 s and 12 s into a 7,500 s track): every field two digits or more unless `Z` is asked.
    func testTimeTemplatesPadEveryFieldUnlessZeroesAreLeftOut() {
        let host = AIMPSkinHostState()
        XCTAssertEqual(AIMPSkinTemplate.format("%time(HMS;:;)", host: host, value: 11), "00:00:11")
        XCTAssertEqual(AIMPSkinTemplate.format("%time(MS;:;)", host: host, value: 10), "00:10", "Lumin's and GrooveM's times")
        XCTAssertEqual(AIMPSkinTemplate.format("%time(MS;:;)", host: host, value: 7_500), "125:00", "the minutes uncapped")
        XCTAssertEqual(AIMPSkinTemplate.format("%time(HMS;:;Z)", host: host, value: 12), "0:12")
        XCTAssertEqual(AIMPSkinTemplate.format("%time(HMS;:;Z)", host: host, value: 7_500), "2:05:00")
        XCTAssertEqual(AIMPSkinTemplate.format("%time(MS;:;Z)", host: host, value: 12), "0:12")
        XCTAssertEqual(AIMPSkinTemplate.format("%time(MS;:;Z)", host: host, value: 7_500), "125:00")
        XCTAssertEqual(AIMPSkinTemplate.format("%time(HMS;:;Z)", host: host, value: 159), "2:39", "M5's wave-bar times")
        XCTAssertEqual(AIMPSkinTemplate.format("%time(MS;.;)", host: host, value: 159), "02.39")
        XCTAssertEqual(AIMPSkinTemplate.format("%time(MS;:;)", host: host, value: -50), "-00:50", "Ace of Hz's time left")
        XCTAssertEqual(AIMPSkinTemplate.format("%time(HMS;:;Z)", host: host, value: -7_500), "-2:05:00")
    }

    /// A `%` that names no field is itself: AIMP 5.40 writes the volume of Moocie, Platitude and
    /// Analogue, `%v%`, "80%".
    func testAPercentSignNamingNoFieldIsItself() {
        let host = AIMPSkinHostState()
        XCTAssertEqual(AIMPSkinTemplate.format("%v%", host: host, variables: ["v": "80"]), "80%")
        XCTAssertEqual(AIMPSkinTemplate.format("%v %", host: host, variables: ["v": "80"]), "80 %")
        XCTAssertEqual(AIMPSkinTemplate.format("%nosuch.", host: host), ".", "a field it does not know stays empty")
    }

    /// The text limit is bytes, and a cut falls between code points.
    func testTextIsCutToItsByteLimitBetweenCodePoints() {
        let host = AIMPSkinHostState()
        let text = AIMPSkinTemplate.format("%Value1", host: host, variables: ["Value1": String(repeating: "é", count: 4_096)])
        XCTAssertEqual(text.utf8.count, AIMPSkinTemplate.textLimit)
        XCTAssertEqual(text, String(repeating: "é", count: 2_048))
        XCTAssertEqual(AIMPSkinTemplate.clipped("a" + String(repeating: "é", count: 2_048)), "a" + String(repeating: "é", count: 2_047),
                       "a two-byte letter that would pass the limit is left out whole")
    }

    func testIfTakesEmptyAndZeroAsFalse() {
        let host = AIMPSkinHostState()
        // Terran's timer: its counter reads 0 until clicked, and the track's time shows till then.
        XCTAssertEqual(AIMPSkinTemplate.format("%IF(0,sleep,track)", host: host), "track")
        XCTAssertEqual(AIMPSkinTemplate.format("%IF(1,sleep,track)", host: host), "sleep")
        XCTAssertEqual(AIMPSkinTemplate.format("%IF(,a,b)", host: host), "b")
        XCTAssertEqual(AIMPSkinTemplate.format("%IF(Artist,a,b)", host: host), "a")
        XCTAssertEqual(AIMPSkinTemplate.format("%IF(0.00 MB,a,b)", host: host), "a", "text, not a number")
    }

    func testFileAndStatisticsFieldsReadThePlayingTrack() {
        var host = AIMPSkinHostState()
        host.player.title = "Song"
        host.player.fileType = "FLAC"
        host.player.sampleRate = 44_100
        host.player.fileDirectory = "/Music/Album"
        host.player.playCount = 3
        host.player.discNumber = 2
        XCTAssertEqual(AIMPSkinTemplate.format("%IF(%FileFormat,%FileFormat%Char(44) ,)%SampleRate", host: host), "FLAC, 44 kHz")
        XCTAssertEqual(AIMPSkinTemplate.format("%FileName.%FileFormat", host: host), "Song.FLAC", "a stream's name is its title")
        host.player.fileName = "01 song"
        XCTAssertEqual(AIMPSkinTemplate.format("%FileName.%FileFormat", host: host), "01 song.FLAC")
        XCTAssertEqual(AIMPSkinTemplate.format("%D----%F|%v", host: host), "/Music/Album----01 song|",
                       "AIMP 5.40's `%D` and `%F` are the folder and the name; `%v` is a lyrics line NullPlayer has not")
        XCTAssertEqual(AIMPSkinTemplate.format("%playcount/%PlayCount %FileDir %FileParentDir %DiskNumber", host: host), "3/3 /Music/Album Album 2")
        XCTAssertEqual(AIMPSkinTemplate.format("%a|%A|%TrackGain", host: host), "||", "short fields keep their case; missing tags read empty")
        XCTAssertEqual(AIMPSkinTemplate.format("%LastPlayDate", host: host), "-", "no statistics, as AIMP 5.40 shows them")
        XCTAssertEqual(AIMPSkinTemplate.format("%Publisher|%BPM|%Composer|%Comment", host: host), "|||", "untagged")
        host.player.tags = .init(composer: "Bach", comment: "live", bpm: 123, publisher: "Label")
        XCTAssertEqual(AIMPSkinTemplate.format("%Publisher|%BPM|%Composer|%Comment", host: host), "Label|123|Bach|live")
        host.player.fileSize = 352_880
        XCTAssertEqual(AIMPSkinTemplate.format("%FileSize", host: host), "344.61 KB")
        host.player.lastPlayed = Date(timeIntervalSince1970: 0)
        XCTAssertFalse(AIMPSkinTemplate.format("%LastPlayDate", host: host).isEmpty)
    }

    /// As AIMP 5.40 shows them (a track tagged 7/12, first of one and of 101 in the list, at
    /// 20:18:20 on 2026-11-27, with no play statistics).
    func testShortFieldsReadAsAIMPShowsThem() {
        var host = AIMPSkinHostState()
        host.player.trackNumber = 7
        host.player.playlistIndex = 0
        host.player.timeOfDay = 20 * 3_600 + 18 * 60 + 20
        host.player.today = DateComponents(calendar: Calendar(identifier: .gregorian), year: 2026, month: 11, day: 27, hour: 12).date
        XCTAssertEqual(AIMPSkinTemplate.format("a[%TN]b[%TC]c[%DC]d[%RT]", host: host), "a[7]b[20:18:20]c[2026.11.27]d[-]")
        XCTAssertEqual(AIMPSkinTemplate.format("e[%TrackNumber]h[%Rating]i[%IN]", host: host), "e[7]h[-]i[01]")
        XCTAssertEqual(AIMPSkinTemplate.format("%in", host: host), "01", "any case: Dark v1.7's playing-track tag")
        host.player.trackNumber = 0
        host.player.playlistIndex = 100
        host.player.today = nil
        XCTAssertEqual(AIMPSkinTemplate.format("a[%TN]i[%IN]c[%DC]", host: host), "a[]i[101]c[]", "untagged reads empty")
    }

    /// `%Index` is the playing row's position unpadded, in any case (Analogue's "1 / 24" under its
    /// cover, AIMP 5.40); nothing playing, it reads empty, as `%IN` does.
    func testIndexIsThePositionUnpadded() {
        var host = AIMPSkinHostState()
        host.player.playlistIndex = 0
        XCTAssertEqual(AIMPSkinTemplate.format("[%Index][%index][%IN]", host: host), "[1][1][01]")
        host.player.playlistIndex = 100
        XCTAssertEqual(AIMPSkinTemplate.format("[%Index]", host: host), "[101]")
        host.player.playlistIndex = -1
        XCTAssertEqual(AIMPSkinTemplate.format("[%Index]", host: host), "[]")
    }

    /// A text showing `%Index` changes with the playing row, so its display follows the next track.
    func testATemplateShowingIndexChangesWithThePlayingRow() {
        var player = AIMPSkinHostState().player
        player.playlistIndex = 0
        let first = player.templateFingerprint("%Index"), firstTitle = player.templateFingerprint("%T")
        player.playlistIndex = 1
        XCTAssertNotEqual(player.templateFingerprint("%Index"), first)
        XCTAssertNotEqual(player.templateFingerprint("%index"), first)
        XCTAssertEqual(player.templateFingerprint("%T"), firstTitle, "a title alone does not follow the row")
    }

    /// The fields a template names, read as the parser reads them: letters and digits, nested too, a
    /// call marked by the `(` after it.
    func testFieldNamesAreReadAsTheParserReadsThem() {
        typealias Field = AIMPSkinTemplate.Field
        XCTAssertEqual(AIMPSkinTemplate.fieldNames(in: "%in. %IF(%TC,%Info,)%IN2 %DC"), [
            Field(name: "in", isCall: false), Field(name: "IF", isCall: true), Field(name: "TC", isCall: false),
            Field(name: "Info", isCall: false), Field(name: "IN2", isCall: false), Field(name: "DC", isCall: false),
        ])
        XCTAssertEqual(AIMPSkinTemplate.fieldNames(in: "no fields"), [])
    }

    /// A field or call the parser reads, a text provider's input, or neither (which reads empty, as
    /// a known field with nothing to show also does). A bare name is a field, not the call of that name.
    func testKnowsTheFieldsAndCallsItReads() {
        typealias Field = AIMPSkinTemplate.Field
        for name in ["T", "TN", "in", "Index", "PlayCount", "Lyricist", "UserTemplate2", "TextValue3", "Value1"] {
            XCTAssertTrue(AIMPSkinTemplate.knows(Field(name: name, isCall: false)), name)
        }
        for name in ["IF", "ifequal", "replace"] {
            XCTAssertTrue(AIMPSkinTemplate.knows(Field(name: name, isCall: true)), name)
        }
        XCTAssertFalse(AIMPSkinTemplate.knows(Field(name: "time", isCall: false)), "time is a call, not a field")
        XCTAssertTrue(AIMPSkinTemplate.knows(Field(name: "time", isCall: true)))
        XCTAssertFalse(AIMPSkinTemplate.knows(Field(name: "Title", isCall: true)), "a field read as a call reads its argument")
        XCTAssertFalse(AIMPSkinTemplate.knows(Field(name: "Chapter", isCall: false)))
        XCTAssertFalse(AIMPSkinTemplate.knows(Field(name: "Info", isCall: false)))
        XCTAssertFalse(AIMPSkinTemplate.knows(Field(name: "t", isCall: false)))
        XCTAssertFalse(AIMPSkinTemplate.knows(Field(name: "Value", isCall: false)))
        let host = AIMPSkinHostState()
        // NullPlayer's decision, not measured in AIMP: unknown fields read empty, unknown calls their first argument.
        XCTAssertEqual(AIMPSkinTemplate.format("[%Chapter][%Nope(x,y)]", host: host), "[][x]")
    }

    func testTextTemplatesSplitAndMeasureAsAIMPCounts() {
        let host = AIMPSkinHostState()
        // Soot's off and on labels, split from one language string. The string functions below
        // (`StrLeft`, `StrRight`, `StrPos`, `Copy`, `Inc`) are NullPlayer's reading, not measured in AIMP.
        XCTAssertEqual(AIMPSkinTemplate.format("%StrLeft(Off|On,%Dec(%StrPos(|,Off|On),1))", host: host), "Off")
        XCTAssertEqual(AIMPSkinTemplate.format("%StrRight(Off|On,%Dec(%Length(Off|On),%StrPos(|,Off|On)))", host: host), "On")
        XCTAssertEqual(AIMPSkinTemplate.format("%StrPos(x,abc)", host: host), "0")
        XCTAssertEqual(AIMPSkinTemplate.format("%Copy(abcdef,2,3)", host: host), "bcd")
        XCTAssertEqual(AIMPSkinTemplate.format("%Inc(4)", host: host), "5")
    }

    /// The tags `Track` does not carry are read from the playing file, as AIMP 5.40 shows them
    /// (`B2Comp`, `123`, `B2Pub`). The tag is written here, ID3v2.3 frame by frame, since ffmpeg
    /// writes a `comment` as a `TXXX` frame, never the `COMM` frame AIMP and the library read.
    @MainActor func testTagsTrackDoesNotCarryAreReadFromTheFile() throws {
        guard let ffmpeg = StreamRipper.resolveTool("ffmpeg") else { throw XCTSkip("ffmpeg not installed") }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("AIMPTags-\(UUID().uuidString).mp3")
        defer { try? FileManager.default.removeItem(at: file) }
        let made = try RipProcess.run(ffmpeg, ["-nostdin", "-v", "error", "-f", "lavfi", "-i", "sine=d=1", "-c:a", "libmp3lame",
                                               "-id3v2_version", "0", file.path])
        XCTAssertEqual(made.status, 0, made.stderr)
        func frame(_ id: String, _ body: [UInt8]) -> [UInt8] {
            Array(id.utf8) + withUnsafeBytes(of: UInt32(body.count).bigEndian, Array.init) + [0, 0] + body
        }
        func text(_ id: String, _ value: String) -> [UInt8] { frame(id, [0] + Array(value.utf8)) }
        let frames = text("TPUB", "B2Pub") + text("TCOM", "B2Comp") + text("TBPM", "123")
            + frame("COMM", [0] + Array("eng".utf8) + [0] + Array("B2Com".utf8))
        let size = frames.count
        let header: [UInt8] = Array("ID3".utf8) + [3, 0, 0] + [21, 14, 7, 0].map { UInt8(size >> $0 & 0x7F) }
        try (Data(header + frames) + Data(contentsOf: file)).write(to: file)
        XCTAssertEqual(AIMPSkinAudioEngineHost.tags(of: file), .init(composer: "B2Comp", comment: "B2Com", bpm: 123, publisher: "B2Pub"))
    }
}
