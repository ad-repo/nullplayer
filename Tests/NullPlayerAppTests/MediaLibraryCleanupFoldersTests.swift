import XCTest
@testable import NullPlayer

/// The scan's cleanup and commit rules, as pure functions: a watch root with nothing discovered in it keeps
/// its rows, and a folder removed mid-scan commits nothing more.
final class MediaLibraryCleanupFoldersTests: XCTestCase {
    func testAnEmptyWatchRootKeepsItsRowsWhileAHealthyRootIsCleaned() {
        let healthy = "/Music/A", unmounted = "/Volumes/Share"
        let folders = MediaLibrary.foldersToClean([healthy, unmounted], watchRoots: [[healthy], [unmounted]],
                                                  discoveredPaths: ["/Music/A/x.mp3"])
        XCTAssertEqual(folders, [healthy])
    }

    func testAnEmptiedSubfolderUnderAPresentRootIsCleaned() {
        let folders = MediaLibrary.foldersToClean(["/Music/A", "/Music/A/Sub"], watchRoots: [["/Music/A"]],
                                                  discoveredPaths: ["/Music/A/x.mp3"])
        XCTAssertEqual(Set(folders), ["/Music/A", "/Music/A/Sub"])
    }

    /// Nested watch roots: `/Music` is cleaned (it has media), the empty `/Music/Share` root keeps its rows
    /// even though `/Music` reaches them, and an ordinary emptied subfolder of `/Music` is still cleaned.
    func testAnEmptyNestedWatchRootKeepsItsRowsUnderACleanedAncestor() {
        let folders: Set<String> = ["/Music", "/Music/Share", "/Music/Old"]
        let roots = [["/Music"], ["/Music/Share"]]
        let discovered: Set<String> = ["/Music/a.mp3"]
        let cleaned = MediaLibrary.foldersToClean(folders, watchRoots: roots, discoveredPaths: discovered)
        XCTAssertEqual(Set(cleaned), ["/Music", "/Music/Old"])
        let protected = MediaLibrary.protectedWatchRoots(roots, discoveredPaths: discovered)
        XCTAssertEqual(protected, ["/Music/Share"])
        XCTAssertFalse(MediaLibrary.isCleanableRow("/Music/Share/gone.mp3", cleanFolders: cleaned, protectedRoots: protected))
        XCTAssertTrue(MediaLibrary.isCleanableRow("/Music/Old/gone.mp3", cleanFolders: cleaned, protectedRoots: protected))
        XCTAssertTrue(MediaLibrary.isCleanableRow("/Music/gone.mp3", cleanFolders: cleaned, protectedRoots: protected))
    }

    /// A nested root that still has files is not protected: rescanning only its parent (Rescan on `/Music`)
    /// cleans a file deleted inside it.
    func testAPopulatedNestedRootIsCleanedWhenItsParentIsRescanned() {
        let roots = [["/Music"], ["/Music/Share"]]
        let discovered: Set<String> = ["/Music/a.mp3", "/Music/Share/live.mp3"]
        let cleaned = MediaLibrary.foldersToClean(["/Music"], watchRoots: roots, discoveredPaths: discovered)
        let protected = MediaLibrary.protectedWatchRoots(roots, discoveredPaths: discovered)
        XCTAssertEqual(protected, [])
        XCTAssertTrue(MediaLibrary.isCleanableRow("/Music/Share/gone.mp3", cleanFolders: cleaned, protectedRoots: protected))
    }

    /// Both forms of a symlinked root are protected: an ancestor in the alias form (`/tmp`) cannot reach an
    /// empty root's rows in either form.
    func testAnEmptyWatchRootIsProtectedInItsStoredFormToo() {
        let roots = [["/tmp/R", "/private/tmp/R"]]
        let cleaned = MediaLibrary.foldersToClean(["/tmp", "/tmp/R"], watchRoots: roots, discoveredPaths: ["/tmp/x.mp3"])
        XCTAssertEqual(cleaned, ["/tmp"])
        let protected = MediaLibrary.protectedWatchRoots(roots, discoveredPaths: ["/tmp/x.mp3"])
        XCTAssertFalse(MediaLibrary.isCleanableRow("/tmp/R/gone.mp3", cleanFolders: cleaned, protectedRoots: protected))
        XCTAssertTrue(MediaLibrary.isCleanableRow("/tmp/x-gone.mp3", cleanFolders: cleaned, protectedRoots: protected))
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
