import SQLite
import XCTest
@testable import NullPlayer

/// The tag-save alert says what the library and the files took (#361): nothing when both took the edit.
final class WriteTagsToFileTests: XCTestCase {
    func testNoAlertWhenTheLibraryAndEveryFileTookTheEdit() {
        XCTAssertNil(WriteTagsToFile.alertText(saved: true, failures: [], count: 3))
    }

    func testAFileFailureSaysTheLibraryHasTheEdit() {
        let text = WriteTagsToFile.alertText(saved: true, failures: ["a.mp3: The file is read-only."], count: 1)
        XCTAssertEqual(text?.title, "Tags Not Written to File")
        XCTAssertEqual(text?.detail, "Saved in the library, but not in:\na.mp3: The file is read-only.")
    }

    /// M136: a database that fails the write makes the save report that the library did not take the edit.
    func testAFailedDatabaseWriteIsReportedAsNotSaved() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = MediaLibraryStore.makeForTesting()
        store.open(at: folder.appendingPathComponent("library.sqlite"))
        defer { store.close() }
        let db = try XCTUnwrap(store.testDB)
        for table in ["library_tracks", "library_movies", "library_episodes"] { try db.execute("DROP TABLE \(table)") }
        let url = URL(fileURLWithPath: "/a.mp3")
        XCTAssertFalse(store.upsertMovie(LocalVideo(url: url), sig: nil))
        XCTAssertFalse(store.upsertEpisode(LocalEpisode(url: url, showTitle: "S"), sig: nil))

        let loaded = LibraryTrack(url: url)
        var edited = loaded; edited.title = "New"
        let edit = WriteTagsToFile.Edit(loaded: loaded, edited: edited, find: { _ in loaded },
                                        update: { _, merge in store.upsertTrack(merge(loaded), sig: nil) })
        var saved = true
        let done = expectation(description: "save done")
        WriteTagsToFile.run([edit], writeToFile: false) { result, _ in saved = result; done.fulfill() }
        wait(for: [done], timeout: 10)
        XCTAssertFalse(saved)
        let text = WriteTagsToFile.alertText(saved: saved, failures: [], count: 1)
        XCTAssertEqual(text?.title, "Not Saved in the Library")
        XCTAssertTrue(text?.detail.contains("the library could not be written") ?? false)
    }

    func testARemovedRowIsNeverReportedAsSaved() {
        let text = WriteTagsToFile.alertText(saved: false, failures: [], count: 1)
        XCTAssertEqual(text?.title, "Not Saved in the Library")
        XCTAssertFalse(text?.detail.contains("Saved in the library") ?? true)
    }

    /// An album save stores the tracks the library still has, which may be none, so the alert never claims
    /// that other tracks were saved.
    func testAnAlbumWithARemovedTrackDoesNotClaimTheOthersWereSaved() {
        let text = WriteTagsToFile.alertText(saved: false, failures: ["2.mp3: The file is missing."], count: 4)
        XCTAssertEqual(text?.title, "Not All Saved in the Library")
        XCTAssertFalse(text?.detail.contains("the others were saved") ?? true)
        XCTAssertFalse(text?.detail.contains("still in the library were") ?? true)
        XCTAssertTrue(text?.detail.hasSuffix("The tags were not written to:\n2.mp3: The file is missing.") ?? false)
    }

    func testALongFailureListIsCappedAtFive() {
        let failures = (1...7).map { "\($0).mp3: x" }
        let detail = WriteTagsToFile.alertText(saved: true, failures: failures, count: 7)?.detail ?? ""
        XCTAssertTrue(detail.hasSuffix("5.mp3: x\n…and 2 more"))
        XCTAssertFalse(detail.contains("6.mp3"))
    }
}
