import XCTest
@testable import NullPlayer

final class LyricsTests: XCTestCase {
    func testLRCWithSeveralStampsOnALineHeadersAndOffset() {
        let lyrics = Lyrics.parse("""
        [ar:Someone]
        [ti:Song]
        [offset:+500]
        [00:10.00][00:30.50]Chorus
        [00:20.25]Verse
        """)
        XCTAssertTrue(lyrics.isSynced)
        XCTAssertEqual(lyrics.texts, ["Chorus", "Verse", "Chorus"])
        // +500 ms shows each line half a second sooner.
        XCTAssertEqual(lyrics.timedLines.map(\.time), [9.5, 19.75, 30.0])
    }

    func testTextWithNoLineStampIsPlainKeepingStanzaBreaks() {
        let lyrics = Lyrics.parse("\n[Chorus]\nOne\n\nTwo\n\n")
        XCTAssertFalse(lyrics.isSynced)
        XCTAssertEqual(lyrics.texts, ["[Chorus]", "One", "", "Two"])
        XCTAssertNil(lyrics.lineIndex(at: 5))
    }

    func testEnhancedLRCWordStampsLeaveTheTextAndBecomeWords() {
        let line = Lyrics.parse("[00:01.00]<00:01.00> Hello <00:01.50>big <00:02:00>world ").timedLines[0]
        XCTAssertEqual(line.text, "Hello big world")
        XCTAssertEqual(line.words.map(\.text), ["Hello ", "big ", "world"])
        XCTAssertEqual(line.words.map(\.time), [1.0, 1.5, 2.0])
        XCTAssertNil(line.wordIndex(at: 0.9))
        XCTAssertEqual(line.wordIndex(at: 1.6), 1)
        XCTAssertEqual(line.wordIndex(at: 9), 2)
    }

    func testLineIndexAtTheEdges() {
        let lyrics = Lyrics.parse("[00:01.00]a\n[00:02.00]b\n[00:03.00]c")
        XCTAssertNil(lyrics.lineIndex(at: 0.99))
        XCTAssertEqual(lyrics.lineIndex(at: 1), 0)
        XCTAssertEqual(lyrics.lineIndex(at: 2.5), 1)
        XCTAssertEqual(lyrics.lineIndex(at: 3), 2)
        XCTAssertEqual(lyrics.lineIndex(at: 999), 2)
    }

    func testACueTrackGetsItsShareTimedFromItsStart() {
        let lyrics = Lyrics.parse("[00:10.00]one\n[01:00.00]two\n[01:30.00]three\n[02:00.00]four")
        let clipped = lyrics.clipped(from: 60, to: 120)
        XCTAssertEqual(clipped.texts, ["two", "three"])
        XCTAssertEqual(clipped.timedLines.map(\.time), [0, 30])
    }

    func testLRCTextRoundTrips() {
        let lyrics = Lyrics.parse("[00:01.00]<00:01.00>Hi <00:01.50>there\n[01:02.34]Next")
        XCTAssertEqual(lyrics.lrcText, "[00:01.00]<00:01.00>Hi <00:01.50>there\n[01:02.34]Next\n")
        XCTAssertEqual(Lyrics.parse(lyrics.lrcText), lyrics)
    }

    func testTheSidecarBeatsTheTag() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("song.flac")
        try FileManager.default.copyItem(
            at: URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/Audio/silence.flac"),
            to: file)
        try FileTags.write(["LYRICS": "From the tag"], to: file)
        XCTAssertEqual(LyricsProvider.localLyrics(for: file)?.texts, ["From the tag"])

        try "[00:01.00]From the sidecar".write(to: LyricsProvider.sidecarURL(for: file), atomically: true, encoding: .utf8)
        XCTAssertEqual(LyricsProvider.localLyrics(for: file)?.texts, ["From the sidecar"])
    }

    /// Save Lyrics to File never replaces a `.lrc` that is already there.
    func testSavingNeverOverwritesAnExistingLRC() throws {
        let target = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).lrc")
        defer { try? FileManager.default.removeItem(at: target) }
        let lyrics = Lyrics.parse("[00:01.00]Saved")
        try LyricsProvider.save(lyrics, to: target)
        XCTAssertEqual(LyricsProvider.localLyrics(for: target.deletingPathExtension().appendingPathExtension("mp3")), lyrics)
        XCTAssertThrowsError(try LyricsProvider.save(Lyrics.parse("Other"), to: target))
        XCTAssertEqual(try String(contentsOf: target, encoding: .utf8), "[00:01.00]Saved\n")
    }

    /// Jellyfin's ticks and OpenSubsonic's milliseconds become seconds; a line without a start makes the lyrics plain.
    func testServerLinesTimedOnlyWhenEveryLineHasAStart() throws {
        let jellyfin = try JSONDecoder().decode(JellyfinLyricsDTO.self, from: Data(#"{"Lyrics":[{"Text":"a","Start":15000000},{"Text":"b","Start":30000000}]}"#.utf8))
        XCTAssertEqual(jellyfin.lyrics?.timedLines.map(\.time), [1.5, 3])
        let subsonic = try JSONDecoder().decode(SubsonicStructuredLyricsResponse.self, from: Data(
            #"{"lyricsList":{"structuredLyrics":[{"synced":false,"line":[{"value":"plain"}]},{"synced":true,"line":[{"start":2500,"value":"x"}]}]}}"#.utf8))
        XCTAssertEqual(subsonic.lyrics?.timedLines.map(\.time), [2.5])
        XCTAssertEqual(Lyrics(serverLines: [(1, "a"), (nil, "b")])?.isSynced, false)
        XCTAssertNil(Lyrics(serverLines: [(nil, "")]))
    }

    /// Emby has no lyrics API: an item's embedded lyrics are its text Subtitle stream's Extradata (measured on Emby, 2026-12-19).
    func testEmbyLyricsComeFromTheSubtitleStreamsExtradata() throws {
        let item = try JSONDecoder().decode(EmbyLyricsItemDTO.self, from: Data(#"""
        {"MediaStreams":[{"Type":"Audio","Codec":"flac"},{"Type":"EmbeddedImage"},
         {"Type":"Subtitle","Codec":"text","Title":"Lyrics","Extradata":"[Verse 1]\nKarma police"}]}
        """#.utf8))
        XCTAssertEqual(item.lyrics?.texts, ["[Verse 1]", "Karma police"])
        XCTAssertNil(try JSONDecoder().decode(EmbyLyricsItemDTO.self, from: Data(#"{"MediaStreams":[{"Type":"Audio"}]}"#.utf8)).lyrics)
    }

    /// A repeated line's word stamps move with the repetition, from the first stamp.
    func testARepeatedLinesWordStampsFollowTheRepetition() {
        let lyrics = Lyrics.parse("[00:01.00][00:10.00]<00:01.00>Hi <00:02.00>there")
        XCTAssertEqual(lyrics.timedLines.map(\.time), [1, 10])
        XCTAssertEqual(lyrics.timedLines[0].words.map(\.time), [1, 2])
        XCTAssertEqual(lyrics.timedLines[1].words.map(\.time), [10, 11])
        XCTAssertEqual(lyrics.lineIndex(at: 10).flatMap { lyrics.timedLines[$0].wordIndex(at: 10) }, 0)
    }

    /// A stamp too large for an integer must not trap Save Lyrics to File.
    func testAHugeStampIsWrittenWithinRange() {
        let text = Lyrics.parse("[99999999999999999999:00.00]Far").lrcText
        XCTAssertTrue(text.hasPrefix("["))
        XCTAssertTrue(text.hasSuffix("]Far\n"))
    }

    /// A cue track whose sidecar has nothing in its span falls through to the file's tag.
    func testACueTrackSkipsASidecarWithNothingInItsSpan() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("album.flac")
        try FileManager.default.copyItem(
            at: URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/Audio/silence.flac"),
            to: file)
        try "[00:10.00]Earlier song".write(to: LyricsProvider.sidecarURL(for: file), atomically: true, encoding: .utf8)
        XCTAssertNil(LyricsProvider.localLyrics(for: file, cue: (60, nil)))
        try FileTags.write(["LYRICS": "[01:10.00]Inside"], to: file)
        let lyrics = LyricsProvider.localLyrics(for: file, cue: (60, nil))
        XCTAssertEqual(lyrics?.texts, ["Inside"])
        XCTAssertEqual(lyrics?.timedLines.map(\.time), [10])
    }

    /// OpenSubsonic's offset (ms, positive sooner) moves every timing; absent means zero.
    func testSubsonicOffsetMovesEveryTiming() throws {
        let response = try JSONDecoder().decode(SubsonicStructuredLyricsResponse.self, from: Data(
            #"{"lyricsList":{"structuredLyrics":[{"synced":true,"offset":500,"line":[{"start":2000,"value":"x"},{"start":100,"value":"y"}]}]}}"#.utf8))
        let lyrics = response.lyrics
        // Chronological order: the clamped "y" at 0 comes first, so playback at 1.5 s finds "x".
        XCTAssertEqual(lyrics?.timedLines.map(\.time), [0, 1.5])
        XCTAssertEqual(lyrics?.texts, ["y", "x"])
        XCTAssertEqual(lyrics?.lineIndex(at: 0.5), 0)
        XCTAssertEqual(lyrics?.lineIndex(at: 1.5), 1)
    }

    /// An empty synced entry must not hide the usable plain entry after it.
    func testSubsonicUsesTheFirstEntryWithText() throws {
        let response = try JSONDecoder().decode(SubsonicStructuredLyricsResponse.self, from: Data(
            #"{"lyricsList":{"structuredLyrics":[{"synced":true,"line":[{"start":0,"value":""}]},{"synced":false,"line":[{"value":"Plain line"}]}]}}"#.utf8))
        XCTAssertEqual(response.lyrics, .plain(["Plain line"]))
    }

    /// An offset near Int.min must not overflow the subtraction from a zero start.
    func testSubsonicHugeNegativeOffsetDoesNotTrap() throws {
        let response = try JSONDecoder().decode(SubsonicStructuredLyricsResponse.self, from: Data(
            #"{"lyricsList":{"structuredLyrics":[{"synced":true,"offset":-9223372036854775808,"line":[{"start":0,"value":"x"}]}]}}"#.utf8))
        XCTAssertEqual(response.lyrics?.texts, ["x"])
        XCTAssertEqual(response.lyrics?.timedLines.count, 1)
    }

    /// Emby's lyrics are the subtitle stream titled Lyrics, not the first subtitle with text.
    func testEmbyLyricsIgnoreOtherSubtitleStreams() throws {
        let item = try JSONDecoder().decode(EmbyLyricsItemDTO.self, from: Data(#"""
        {"MediaStreams":[{"Type":"Subtitle","Codec":"text","Title":"English","Extradata":"Not lyrics"},
         {"Type":"Subtitle","Codec":"text","Title":"Lyrics","Extradata":"The lyrics"}]}
        """#.utf8))
        XCTAssertEqual(item.lyrics?.texts, ["The lyrics"])
    }
}
