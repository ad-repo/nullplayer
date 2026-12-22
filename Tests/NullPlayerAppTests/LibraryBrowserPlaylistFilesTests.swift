import XCTest
@testable import NullPlayer

/// Playlist import routing: each file is classified once as streams, local playlist or empty,
/// and search matches playlist titles.
final class LibraryBrowserPlaylistFilesTests: XCTestCase {

    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("PlaylistFilesTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func write(_ name: String, _ content: String) throws -> URL {
        let url = directory.appendingPathComponent(name)
        try content.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    func testClassifierSplitsStreamsFromLocalPlaylistsAndSkipsEmptyFiles() throws {
        let streams = try write("radio.m3u", "#EXTM3U\n#EXTINF:-1,Jazz\nhttps://example.com/jazz.mp3\n")
        let local = try write("mix.m3u", "#EXTM3U\n/Music/a.mp3\n/Music/b.mp3\n")
        let empty = try write("empty.m3u", "#EXTM3U\n\n")

        let result = PlaylistFileClassifier.classify([streams, local, empty])

        XCTAssertEqual(result.streams.map(\.url.absoluteString), ["https://example.com/jazz.mp3"])
        XCTAssertEqual(result.localFiles, [local])
    }

    func testClassifierSkipsPlsMetadataWithoutFileEntries() throws {
        let metadataOnly = try write("none.pls", "[playlist]\nNumberOfEntries=0\nVersion=2\n")
        let populated = try write("radio.pls", "[playlist]\nFile1=https://example.com/jazz.mp3\nNumberOfEntries=1\nVersion=2\n")

        let result = PlaylistFileClassifier.classify([metadataOnly, populated])

        XCTAssertEqual(result.streams.map(\.url.absoluteString), ["https://example.com/jazz.mp3"])
        XCTAssertTrue(result.localFiles.isEmpty)
    }

    func testClassifierSendsALocalPlsToTheLibraryNotRadio() throws {
        let local = try write("mix.pls", "[playlist]\nFile1=/Music/a.mp3\nTitle1=A\nNumberOfEntries=1\nVersion=2\n")

        let result = PlaylistFileClassifier.classify([local])

        XCTAssertTrue(result.streams.isEmpty)
        XCTAssertEqual(result.localFiles, [local])
    }

    func testClassifierSkipsAnUnreadableFile() {
        let missing = directory.appendingPathComponent("missing.m3u")
        let result = PlaylistFileClassifier.classify([missing])
        XCTAssertTrue(result.streams.isEmpty)
        XCTAssertTrue(result.localFiles.isEmpty)
        XCTAssertEqual(result.unreadable, [missing])
    }

    // MARK: Playlists from Windows players (M100, M101)

    func testABackslashEntryResolvesBesideThePlaylist() {
        XCTAssertEqual(Playlist.resolveEntry("sub\\audio-short.m4a", relativeTo: directory),
                       directory.appendingPathComponent("sub/audio-short.m4a").standardizedFileURL)
        XCTAssertEqual(Playlist.resolveEntry("..\\Other\\b.mp3", relativeTo: directory),
                       directory.deletingLastPathComponent().appendingPathComponent("Other/b.mp3").standardizedFileURL)
    }

    func testAWindows1252PlaylistLoadsEveryEntry() throws {
        let url = directory.appendingPathComponent("latin.m3u")
        try Data("#EXTM3U\nCaf".utf8 + [0xE9] + Data(".m4a\nsub\\audio-short.m4a\n".utf8)).write(to: url)

        let entries = try Playlist.fromM3U(url: url).trackURLs.map(\.lastPathComponent)

        XCTAssertEqual(entries, ["Café.m4a", "audio-short.m4a"])
        XCTAssertEqual(PlaylistFileClassifier.classify([url]).localFiles, [url])
    }

    func testAWindows1252PlsLoadsItsEntry() throws {
        let url = directory.appendingPathComponent("latin.pls")
        try Data("[playlist]\nFile1=Caf".utf8 + [0xE9] + Data(".m4a\nNumberOfEntries=1\n".utf8)).write(to: url)

        XCTAssertEqual(try Playlist.fromPLS(url: url).trackURLs.map(\.lastPathComponent), ["Café.m4a"])
    }

    func testAUTF8ByteOrderMarkIsNotPartOfTheFirstEntry() throws {
        let url = directory.appendingPathComponent("bom.m3u")
        try Data([0xEF, 0xBB, 0xBF] + Array("a.m4a\n".utf8)).write(to: url)

        XCTAssertEqual(try Playlist.fromM3U(url: url).trackURLs.map(\.lastPathComponent), ["a.m4a"])
    }

    @MainActor
    func testSearchMatchesPlaylistTitlesWithoutRegardToCase() {
        func playlist(_ title: String) -> LocalPlaylist {
            LocalPlaylist(id: UUID(), url: directory.appendingPathComponent("\(title).m3u"), title: title,
                          fileSize: 0, dateAdded: Date(), scanFileSize: nil, scanModDate: nil)
        }
        let playlists = [playlist("Road Trip"), playlist("Jazz Night"), playlist("jazz brunch")]

        let matches = LibraryBrowserModel.localPlaylistMatches(playlists, query: "JAZZ")

        XCTAssertEqual(matches.map(\.title), ["Jazz Night", "jazz brunch"])
    }
}
