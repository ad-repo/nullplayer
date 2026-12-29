import SQLite
import XCTest
@testable import NullPlayer

/// The pet's reads of the play history (`PlayHistoryStore`).
final class PetHistoryTests: XCTestCase {
    /// Changed by another connection, the statement prepares and then fails at its first step, which plain iteration
    /// turns into a crash.
    func testAHistoryThatFailsAtTheStepThrows() throws {
        let store = PlayHistoryStore()
        MediaLibraryStore.shared.open()
        let db = try XCTUnwrap(MediaLibraryStore.shared.analyticsConnection)
        let path = try XCTUnwrap(db.prepare("PRAGMA database_list").failableNext()?[2] as? String)
        let reads: [() throws -> Void] = [{ _ = try store.lastEventID() }, { _ = try store.events(after: 0) },
                                          { _ = try store.topArtist(after: 0, through: 1) }]
        for read in reads {
            XCTAssertNoThrow(try read())
            let other = try Connection(path)
            try other.execute("ALTER TABLE play_events RENAME TO play_events_x")
            defer { XCTAssertNoThrow(try other.execute("ALTER TABLE play_events_x RENAME TO play_events")) }
            XCTAssertThrowsError(try read())
        }
        XCTAssertNoThrow(try store.lastEventID())
    }
}
