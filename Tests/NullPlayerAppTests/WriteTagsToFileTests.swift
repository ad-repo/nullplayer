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
        XCTAssertTrue(text?.detail.contains("tracks still in the library were") ?? false)
        XCTAssertTrue(text?.detail.hasSuffix("The tags were not written to:\n2.mp3: The file is missing.") ?? false)
    }

    func testALongFailureListIsCappedAtFive() {
        let failures = (1...7).map { "\($0).mp3: x" }
        let detail = WriteTagsToFile.alertText(saved: true, failures: failures, count: 7)?.detail ?? ""
        XCTAssertTrue(detail.hasSuffix("5.mp3: x\n…and 2 more"))
        XCTAssertFalse(detail.contains("6.mp3"))
    }
}
