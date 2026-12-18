import AVFoundation
import XCTest
@testable import NullPlayer

/// `FileTags` writes what the library reads back (#361), for MP3, M4A and FLAC, and leaves the
/// tags an edit did not touch.
final class FileTagsTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testM4ARoundTrip() throws {
        try assertRoundTrip(fixture("aac-in-m4a.m4a"))
    }

    func testMP3RoundTrip() throws {
        // Silent MPEG-1 Layer III frames (128 kb/s, 44.1 kHz): 417 bytes each, header then zeros.
        var frame = Data([0xFF, 0xFB, 0x90, 0x64]); frame.append(Data(count: 413))
        let file = directory.appendingPathComponent("song.mp3")
        try Data((0..<40).flatMap { _ in frame }).write(to: file)
        try assertRoundTrip(file)
    }

    func testFLACRoundTrip() throws {
        try assertRoundTrip(fixture("silence.flac"))
    }

    /// A readable file with no tag properties reads as empty, not as a failed read (TagLib returns NULL
    /// for an empty property map), so its Edit Tags panel still opens with Save enabled.
    func testAFileWithNoTagsReadsAsEmpty() throws {
        var frame = Data([0xFF, 0xFB, 0x90, 0x64]); frame.append(Data(count: 413))
        let file = directory.appendingPathComponent("bare.mp3")
        try Data((0..<40).flatMap { _ in frame }).write(to: file)
        XCTAssertEqual(FileTags.read(file), [:])
    }

    /// A batch edit of a file TagLib cannot read is reported as a failure, not written as an empty tag set.
    func testABatchEditOfAFileThatCannotBeReadIsReportedNotSilentlyDropped() {
        // Clearing a tag on a file that went away: no change could be computed, yet it must be reported.
        let file = directory.appendingPathComponent("missing.mp3")
        XCTAssertEqual(batchFailures([(file, ["TITLE": "T"], ["TITLE": ""])]), ["missing.mp3: The file is missing."])
    }

    /// A file that exists but that TagLib cannot open is reported as unreadable, not as missing.
    func testABatchEditOfAnUnreadableFileSaysSo() throws {
        let file = directory.appendingPathComponent("notes.txt")
        try Data("not audio".utf8).write(to: file)
        XCTAssertEqual(batchFailures([(file, [:], ["TITLE": "T"])]), ["notes.txt: NullPlayer can't read this file."])
    }

    private func batchFailures(_ edits: [(url: URL, saved: [String: String], edited: [String: String])]) -> [String] {
        var result: [String] = []
        let done = expectation(description: "batch done")
        FileTags.write(edits, done: { failures in result = failures; done.fulfill() })
        wait(for: [done], timeout: 10)
        return result
    }

    func testTagFieldsReplaceOnlyTheTagsAndKeepTheLibraryRating() {
        var library = LibraryTrack(url: URL(fileURLWithPath: "/x.mp3"))
        library.title = "Old"; library.rating = 8; library.playCount = 3
        var edited = library
        edited.title = "New"; edited.artworkURL = "https://example.invalid/a.jpg"; edited.rating = nil; edited.playCount = 0
        let merged = library.withTagFields(of: edited, changedFrom: library)
        XCTAssertEqual(merged.title, "New")
        XCTAssertEqual(merged.artworkURL, "https://example.invalid/a.jpg")
        XCTAssertEqual(merged.rating, 8)
        XCTAssertEqual(merged.playCount, 3)
    }

    /// A field the edit did not change keeps the row's current value, so a save never undoes another panel's edit.
    func testTagFieldsTheEditLeftAloneKeepTheRowsCurrentValue() {
        var loaded = LibraryTrack(url: URL(fileURLWithPath: "/x.mp3"))
        loaded.title = "Old"; loaded.album = "Album"
        var edited = loaded
        edited.title = "New"
        var current = loaded
        current.album = "Renamed elsewhere"
        let merged = current.withTagFields(of: edited, changedFrom: loaded)
        XCTAssertEqual(merged.title, "New")
        XCTAssertEqual(merged.album, "Renamed elsewhere")
    }

    /// Five saves of one file at once: each reads what the others wrote, so every edit lands.
    func testConcurrentSavesOfOneFileKeepEveryEdit() throws {
        let file = try fixture("silence.flac")
        let edits: [(url: URL, saved: [String: String], edited: [String: String])] = [
            ("TITLE", "T"), ("ARTIST", "A"), ("ALBUM", "L"), ("GENRE", "G"), ("COMMENT", "C"),
        ].map { key, value in (file, [:], [key: value]) }
        let done = expectation(description: "saves done")
        done.expectedFulfillmentCount = edits.count
        for edit in edits {
            FileTags.write([edit], done: { failures in
                XCTAssertEqual(failures, [])
                done.fulfill()
            })
        }
        wait(for: [done], timeout: 30)
        let tags = try XCTUnwrap(FileTags.read(file))
        XCTAssertEqual([tags["TITLE"], tags["ARTIST"], tags["ALBUM"], tags["GENRE"], tags["COMMENT"]],
                       ["T", "A", "L", "G", "C"])
    }

    /// A file another app changed while the copy was being edited is refused, and its newer bytes stay.
    func testAFileChangedOnDiskIsRefusedAndItsNewerBytesStay() throws {
        let file = try fixture("silence.flac")
        let newer = try Data(contentsOf: file) + Data([0])
        XCTAssertThrowsError(try FileTags.write(["TITLE": "Mine"], to: file, beforeCheck: {
            try? newer.write(to: file)
        }))
        XCTAssertEqual(try Data(contentsOf: file), newer)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), [file.lastPathComponent])
    }

    /// A symbolic link is written through: the target gets the tags and the link stays a link.
    func testASymbolicLinkIsWrittenThroughAndStaysALink() throws {
        let target = try fixture("silence.flac")
        let link = directory.appendingPathComponent("linked.flac")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        try FileTags.write(["TITLE": "Linked"], to: link)
        XCTAssertEqual(FileTags.read(target)?["TITLE"], "Linked")
        XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: link.path), target.path)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted(),
                       [link.lastPathComponent, target.lastPathComponent].sorted())
    }

    /// An episode's show, season and episode written to an MP4 are what a library scan reads back, so a
    /// rescan after a tag save does not revert them to what the filename says.
    func testAnEpisodesTVTagsAreReadBackByTheScan() throws {
        let file = try fixture("aac-in-m4a.m4a")
        try FileTags.write(["TVSHOW": "Repro Show", "TVSEASON": "3", "TVEPISODE": "7"], to: file)
        let tv = MediaLibrary.iTunesTVFields(AVAsset(url: file).metadata(forFormat: .iTunesMetadata))
        XCTAssertEqual(tv.show, "Repro Show")
        XCTAssertEqual(tv.season, 3)
        XCTAssertEqual(tv.episode, 7)
    }

    /// A copy of a fixture in the test's own directory.
    private func fixture(_ name: String) throws -> URL {
        let file = directory.appendingPathComponent("song." + (name as NSString).pathExtension)
        try FileManager.default.copyItem(
            at: URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/Audio/\(name)"),
            to: file)
        return file
    }

    func testAReadOnlyFileIsRefusedAndLeftAlone() throws {
        let file = try fixture("silence.flac")
        let before = try Data(contentsOf: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: file.path)
        XCTAssertThrowsError(try FileTags.write(["TITLE": "No"], to: file))
        XCTAssertEqual(try Data(contentsOf: file), before)
    }

    func testChangesBringTheFileInLineWithTheEditAndKeepWhatTheLibraryNeverRead() {
        var saved = LibraryTrack(url: URL(fileURLWithPath: "/x.mp3"))
        saved.title = "A"; saved.artist = "B"; saved.album = "Library Only"; saved.year = 2026; saved.trackNumber = 3
        var edited = saved
        edited.title = "C"; edited.artist = nil
        let file = ["TITLE": "A", "ARTIST": "B", "ALBUM": "Old", "DATE": "2026-03-04", "TRACKNUMBER": "3/9",
                    "COMMENT": "unread by the library"]
        XCTAssertEqual(FileTags.changes(saved: saved.fileTags, edited: edited.fileTags, file: file),
                       ["TITLE": "C", "ARTIST": "", "ALBUM": "Library Only"])
    }

    private func assertRoundTrip(_ file: URL, line: UInt = #line) throws {
        try FileTags.write(["TITLE": "First", "ARTIST": "Someone", "ALBUM": "Kept", "DATE": "1999",
                            "TRACKNUMBER": "1/9", "ALBUMARTIST": "Various"], to: file)
        // A second edit changes three tags and clears one; the rest stay, and the number keeps its total.
        try FileTags.write(["TITLE": "Second", "DATE": "2001", "TRACKNUMBER": "3", "ALBUMARTIST": ""], to: file)

        let tags = try XCTUnwrap(FileTags.read(file), line: line)
        XCTAssertEqual(tags["TITLE"], "Second", line: line)
        XCTAssertEqual(tags["ARTIST"], "Someone", line: line)
        XCTAssertEqual(tags["ALBUM"], "Kept", line: line)
        XCTAssertNil(tags["ALBUMARTIST"], line: line)
        XCTAssertEqual(tags["TRACKNUMBER"], "3/9", line: line)

        // The library's own reader sees the same.
        var track = LibraryTrack(url: file)
        LibraryMetadataReader.parseMetadata(for: &track)
        XCTAssertEqual(track.title, "Second", line: line)
        XCTAssertEqual(track.artist, "Someone", line: line)
        XCTAssertEqual(track.album, "Kept", line: line)
        XCTAssertEqual(track.year, 2001, line: line)
        XCTAssertEqual(track.trackNumber, 3, line: line)

        // No temporary copy is left beside the file.
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), [file.lastPathComponent], line: line)
    }
}
