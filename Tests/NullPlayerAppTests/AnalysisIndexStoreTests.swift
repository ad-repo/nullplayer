import SQLite
import XCTest
@testable import NullPlayer

/// The Model Analysis Index store: an empty index reads as "not built", and switching a library
/// off leaves its row in place until `dropItems` clears the items.
final class AnalysisIndexStoreTests: XCTestCase {

    private func makeStore() -> AnalysisIndexStore {
        let store = AnalysisIndexStore()
        store.open(at: FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).db"),
                   historyDB: nil)
        return store
    }

    func testSummaryIsNilWhenNothingIndexed() throws {
        XCTAssertNil(try makeStore().summary())
    }

    func testDropItemsClearsItemsAndKeepsTheLibraryRow() throws {
        let store = makeStore()
        let library = AnalysisLibrary(source: "local", serverID: "local", serverName: "This Mac",
                                      libraryID: "music", libraryName: "Music", kind: "music", owned: true)
        XCTAssertTrue(try store.register(library))
        try store.replaceItems(ref: library.ref, with: [
            AnalysisItem(id: "a", kind: "track", title: "Song", artist: "Artist", album: "Album"),
        ])
        try store.setEnabled(false, ref: library.ref)
        XCTAssertFalse(try store.register(library))
        XCTAssertEqual(try store.db?.scalar("SELECT count(*) FROM items") as? Int64, 1)

        try store.dropItems(ref: library.ref)

        XCTAssertEqual(try store.db?.scalar("SELECT count(*) FROM items") as? Int64, 0)
        XCTAssertEqual(store.libraries().map(\.ref), [library.ref])
    }

    private func localLibrary() -> AnalysisLibrary {
        AnalysisLibrary(source: "local", serverID: "local", serverName: "This Mac",
                        libraryID: "music", libraryName: "Music", kind: "music", owned: true)
    }

    func testCompilationAlbumIsOwnedByEveryTrackArtist() throws {
        let store = makeStore()
        let library = localLibrary()
        XCTAssertTrue(try store.register(library))
        try store.replaceItems(ref: library.ref, with: [
            AnalysisItem(id: "1", kind: "track", title: "Dancing Queen", artist: "ABBA", albumArtist: "Various Artists",
                         album: "Hits", trackNumber: 1),
            AnalysisItem(id: "2", kind: "track", title: "Bohemian", artist: "Queen", albumArtist: "Various Artists",
                         album: "Hits", trackNumber: 2),
        ])
        XCTAssertEqual(try store.ownedArtists(["Queen"]).first?.owned?.albums, 1)
        // The unplayed filter finds it by any track artist, and by its album artist.
        for artist in ["Queen", "Various Artists"] {
            XCTAssertEqual(try store.unplayedAlbums(.init(artist: artist)).map(\.album), ["Hits"], artist)
        }
    }

    func testTracksWithSameNormalisedTitleCountSeparately() throws {
        let store = makeStore()
        let library = localLibrary()
        XCTAssertTrue(try store.register(library))
        try store.replaceItems(ref: library.ref, with: [
            AnalysisItem(id: "1", kind: "track", title: "Theme (Part 1)", artist: "X", album: "Parts", trackNumber: 1),
            AnalysisItem(id: "2", kind: "track", title: "Theme (Part 2)", artist: "X", album: "Parts", trackNumber: 2),
        ])
        XCTAssertEqual(try store.unplayedAlbums(.init()).first?.tracks, 2)
    }

    func testReplaceItemsWritesNothingWhenLibrarySwitchedOff() throws {
        let store = makeStore()
        let library = localLibrary()
        XCTAssertTrue(try store.register(library))
        try store.setEnabled(false, ref: library.ref)
        XCTAssertFalse(try store.replaceItems(ref: library.ref, with: [
            AnalysisItem(id: "a", kind: "track", title: "Song", artist: "Artist", album: "Album"),
        ]))
        XCTAssertEqual(try store.db?.scalar("SELECT count(*) FROM items") as? Int64, 0)
    }

    func testEmptyAlbumArtistFallsBackToTrackArtist() throws {
        let store = makeStore()
        let library = localLibrary()
        XCTAssertTrue(try store.register(library))
        try store.replaceItems(ref: library.ref, with: [
            AnalysisItem(id: "1", kind: "track", title: "A", artist: "Alpha", albumArtist: "", album: "Greatest Hits"),
            AnalysisItem(id: "2", kind: "track", title: "B", artist: "Beta", albumArtist: "", album: "Greatest Hits"),
        ])
        XCTAssertEqual(try store.summary()?.albums, 2)
    }

    func testHistoryAttachesWhenLibraryDBAppearsAfterOpen() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let historyURL = dir.appendingPathComponent("library.db")
        let store = AnalysisIndexStore()
        store.open(at: dir.appendingPathComponent("analysis_index.db"), historyDB: historyURL)
        let library = localLibrary()
        XCTAssertTrue(try store.register(library))
        try store.replaceItems(ref: library.ref, with: [
            AnalysisItem(id: "1", kind: "track", title: "Song", artist: "Artist", album: "Album"),
        ])
        do {
            // library.db appears after the index opened, as on a fresh install.
            let history = try Connection(historyURL.path)
            try history.execute("""
                CREATE TABLE play_events (id INTEGER PRIMARY KEY, event_artist TEXT, event_album TEXT, content_type TEXT);
                INSERT INTO play_events (event_artist, event_album) VALUES ('Artist', 'Album');
                """)
        }
        XCTAssertEqual(try store.unplayedAlbums(.init()).count, 0)
    }
}
