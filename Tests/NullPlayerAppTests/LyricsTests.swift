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
        XCTAssertEqual(lyrics.lines.map(\.text), ["Chorus", "Verse", "Chorus"])
        // +500 ms shows each line half a second sooner.
        XCTAssertEqual(lyrics.lines.map(\.time), [9.5, 19.75, 30.0])
    }

    func testTextWithNoLineStampIsPlainKeepingStanzaBreaks() {
        let lyrics = Lyrics.parse("\n[Chorus]\nOne\n\nTwo\n\n")
        XCTAssertFalse(lyrics.isSynced)
        XCTAssertEqual(lyrics.lines.map(\.text), ["[Chorus]", "One", "", "Two"])
        XCTAssertNil(lyrics.lineIndex(at: 5))
    }

    func testEnhancedLRCWordStampsLeaveTheTextAndBecomeWords() {
        let line = Lyrics.parse("[00:01.00]<00:01.00> Hello <00:01.50>big <00:02:00>world ").lines[0]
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
        XCTAssertEqual(clipped.lines.map(\.text), ["two", "three"])
        XCTAssertEqual(clipped.lines.map(\.time), [0, 30])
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
        XCTAssertEqual(LyricsProvider.localLyrics(for: file)?.lines.map(\.text), ["From the tag"])

        try "[00:01.00]From the sidecar".write(to: LyricsProvider.sidecarURL(for: file), atomically: true, encoding: .utf8)
        XCTAssertEqual(LyricsProvider.localLyrics(for: file)?.lines.map(\.text), ["From the sidecar"])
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
        XCTAssertEqual(jellyfin.lyrics?.lines.map(\.time), [1.5, 3])
        let subsonic = try JSONDecoder().decode(SubsonicStructuredLyricsResponse.self, from: Data(
            #"{"lyricsList":{"structuredLyrics":[{"synced":false,"line":[{"value":"plain"}]},{"synced":true,"line":[{"start":2500,"value":"x"}]}]}}"#.utf8))
        XCTAssertEqual(subsonic.lyrics?.lines.map(\.time), [2.5])
        XCTAssertEqual(Lyrics(serverLines: [(1, "a"), (nil, "b")])?.isSynced, false)
        XCTAssertNil(Lyrics(serverLines: [(nil, "")]))
    }

    /// Emby has no lyrics API: an item's embedded lyrics are its text Subtitle stream's Extradata (measured on Emby, 2026-12-19).
    func testEmbyLyricsComeFromTheSubtitleStreamsExtradata() throws {
        let item = try JSONDecoder().decode(EmbyLyricsItemDTO.self, from: Data(#"""
        {"MediaStreams":[{"Type":"Audio","Codec":"flac"},{"Type":"EmbeddedImage"},
         {"Type":"Subtitle","Codec":"text","Title":"Lyrics","Extradata":"[Verse 1]\nKarma police"}]}
        """#.utf8))
        XCTAssertEqual(item.lyrics?.lines.map(\.text), ["[Verse 1]", "Karma police"])
        XCTAssertNil(try JSONDecoder().decode(EmbyLyricsItemDTO.self, from: Data(#"{"MediaStreams":[{"Type":"Audio"}]}"#.utf8)).lyrics)
    }
}
