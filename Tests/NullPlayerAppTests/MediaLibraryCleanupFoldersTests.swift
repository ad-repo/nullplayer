import XCTest
@testable import NullPlayer

/// The scan's cleanup and commit rules, as pure functions: a watch root with nothing discovered in it keeps
/// its rows, and a folder removed mid-scan commits nothing more.
final class MediaLibraryCleanupFoldersTests: XCTestCase {
    func testAnEmptyWatchRootKeepsItsRowsWhileAHealthyRootIsCleaned() {
        let healthy = "/Music/A", unmounted = "/Volumes/Share"
        let folders = MediaLibrary.foldersToClean([healthy, unmounted], watchRoots: [healthy, unmounted],
                                                  discoveredPaths: ["/Music/A/x.mp3"])
        XCTAssertEqual(folders, [healthy])
    }

    func testAnEmptiedSubfolderUnderAPresentRootIsCleaned() {
        let folders = MediaLibrary.foldersToClean(["/Music/A", "/Music/A/Sub"], watchRoots: ["/Music/A"],
                                                  discoveredPaths: ["/Music/A/x.mp3"])
        XCTAssertEqual(Set(folders), ["/Music/A", "/Music/A/Sub"])
    }

    func testAFileUnderAWatchFolderRemovedMidScanIsNotCommitted() {
        XCTAssertFalse(MediaLibrary.mayCommit("/Music/A/x.mp3", watchedAtStart: ["/Music/A"], watchedNow: []))
        XCTAssertTrue(MediaLibrary.mayCommit("/Music/A/x.mp3", watchedAtStart: ["/Music/A"], watchedNow: ["/Music/A"]))
    }

    /// An Add Folder scan of a folder the library never watched is not gated.
    func testAFolderNeverWatchedIsNotGated() {
        XCTAssertTrue(MediaLibrary.mayCommit("/Other/x.mp3", watchedAtStart: ["/Music/A"], watchedNow: []))
    }
}
