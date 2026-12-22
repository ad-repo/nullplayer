import XCTest
@testable import NullPlayer

/// A video file is one kind of row: storing it as one kind removes its row of the other, in one transaction.
final class MediaLibraryVideoKindTests: XCTestCase {
    private var folder: URL!
    private var store: MediaLibraryStore!

    override func setUpWithError() throws {
        try super.setUpWithError()
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        store = MediaLibraryStore.makeForTesting()
        store.open(at: folder.appendingPathComponent("library.sqlite"))
    }

    override func tearDownWithError() throws {
        store?.close()
        store = nil
        try? FileManager.default.removeItem(at: folder)
        try super.tearDownWithError()
    }

    func testReclassifyingAMovieAsAnEpisodeLeavesOnlyTheEpisode() {
        let url = folder.appendingPathComponent("show.mkv")
        XCTAssertTrue(store.upsertMovie(LocalVideo(url: url), sig: nil))
        XCTAssertTrue(store.upsertEpisode(LocalEpisode(url: url, showTitle: "Show"), sig: nil))

        XCTAssertEqual(store.allMovies().count, 0)
        XCTAssertEqual(store.allEpisodes().map(\.showTitle), ["Show"])
    }

    func testReclassifyingAnEpisodeAsAMovieLeavesOnlyTheMovie() {
        let url = folder.appendingPathComponent("film.mkv")
        XCTAssertTrue(store.upsertEpisode(LocalEpisode(url: url, showTitle: "Show"), sig: nil))
        XCTAssertTrue(store.upsertMovie(LocalVideo(url: url), sig: nil))

        XCTAssertEqual(store.allEpisodes().count, 0)
        XCTAssertEqual(store.allMovies().count, 1)
    }

    /// The other kind's delete fails after the new row is written: the new row must roll back, so the old
    /// classification stays the only durable one.
    func testAFailedOtherKindDeleteRollsBackTheNewRow() throws {
        let url = folder.appendingPathComponent("show.mkv")
        XCTAssertTrue(store.upsertMovie(LocalVideo(url: url), sig: nil))
        let db = try XCTUnwrap(store.testDB)
        try db.execute("DROP TABLE library_movies")

        XCTAssertFalse(store.upsertEpisode(LocalEpisode(url: url, showTitle: "Show"), sig: nil))
        XCTAssertEqual(store.allEpisodes().count, 0)
    }
}
