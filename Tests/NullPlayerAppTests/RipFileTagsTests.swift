import XCTest
@testable import NullPlayer

/// The rip and recording tag dialog writes through `FileTags` and keeps a sibling .cue's PERFORMER lines
/// in step with the artist, which the splitter prefers to the file's own tag (#361).
final class RipFileTagsTests: XCTestCase {
    private var directory: URL!
    private var file: URL!
    private var cue: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        file = directory.appendingPathComponent("rip.flac")
        try FileManager.default.copyItem(
            at: URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/Audio/silence.flac"),
            to: file)
        cue = directory.appendingPathComponent("rip.cue")
        try "PERFORMER \"Old\"\nFILE \"rip.flac\" WAVE\n  TRACK 01 AUDIO\n    PERFORMER \"Old\"\n    INDEX 01 00:00:00"
            .write(to: cue, atomically: true, encoding: .utf8)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testTheArtistGoesIntoTheFileAndEveryCuePerformerLine() throws {
        try RipFileTags.write(["ARTIST": "New \"Name\"", "TITLE": "Song"], to: file)
        XCTAssertEqual(FileTags.read(file)?["ARTIST"], "New \"Name\"")
        XCTAssertEqual(FileTags.read(file)?["TITLE"], "Song")
        let text = try String(contentsOf: cue, encoding: .utf8)
        XCTAssertEqual(text, "PERFORMER \"New 'Name'\"\nFILE \"rip.flac\" WAVE\n  TRACK 01 AUDIO\n    PERFORMER \"New 'Name'\"\n    INDEX 01 00:00:00")
    }

    func testAClearedArtistRemovesThePerformerLines() throws {
        try RipFileTags.write(["ARTIST": "Someone"], to: file)
        try RipFileTags.write(["ARTIST": ""], to: file)
        XCTAssertNil(FileTags.read(file)?["ARTIST"])
        XCTAssertFalse(try String(contentsOf: cue, encoding: .utf8).contains("PERFORMER"))
    }

    func testAnEditWithoutTheArtistLeavesTheCueAlone() throws {
        let before = try String(contentsOf: cue, encoding: .utf8)
        try RipFileTags.write(["TITLE": "Only Title"], to: file)
        XCTAssertEqual(try String(contentsOf: cue, encoding: .utf8), before)
    }
}
