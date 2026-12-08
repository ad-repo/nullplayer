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
}
