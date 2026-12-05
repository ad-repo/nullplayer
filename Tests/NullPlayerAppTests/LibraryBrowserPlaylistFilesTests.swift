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

    func testClassifierSkipsAnUnreadableFile() {
        let missing = directory.appendingPathComponent("missing.m3u")
        let result = PlaylistFileClassifier.classify([missing])
        XCTAssertTrue(result.streams.isEmpty)
        XCTAssertTrue(result.localFiles.isEmpty)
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
