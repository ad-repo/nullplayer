import XCTest
@testable import NullPlayer

/// The watch-folder monitor rescans what changed (#361).
final class WatchFolderMonitorTests: XCTestCase {
    /// The library names a folder under /tmp `/tmp/…` (`resolvingSymlinksInPath`), while FSEvents
    /// and discovery use `/private/tmp/…`: the event must still match, and the rescan gets the real
    /// path, the form the library's rows carry, so its cleanup can find them.
    func testAFileAddedUnderASymlinkedRootRescansItsFolderByItsRealPath() throws {
        let real = URL(fileURLWithPath: "/private/tmp/NullPlayerWatchTest-\(UUID().uuidString)")
        let sub = real.appendingPathComponent("Album")
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: real) }
        let libraryRoot = MediaLibrary.normalizedWatchFolderURL(real)
        XCTAssertTrue(libraryRoot.path.hasPrefix("/tmp/"), "precondition: the library's form drops /private")

        // A burst can rescan more than once; the first call is the one checked.
        let rescanned = expectation(description: "rescan")
        rescanned.assertForOverFulfill = false
        var folders: [URL] = []
        let monitor = WatchFolderMonitor { urls in
            folders = urls
            rescanned.fulfill()
            return true
        }
        monitor.watch([libraryRoot])
        try Data([0]).write(to: sub.appendingPathComponent("new.mp3"))
        wait(for: [rescanned], timeout: 15)
        // The new file's folder, or the root when making "Album" landed in the same burst.
        XCTAssertEqual(folders.count, 1)
        XCTAssertTrue([real.path, sub.path].contains(folders.first?.path ?? ""),
                      "\(folders)")
        monitor.watch([])
    }

    /// A batch queued before a watch folder was removed: the folder under the removed root is dropped,
    /// the other folder in the same batch is still rescanned (its root is still watched).
    func testAQueuedBatchDropsTheRemovedRootAndRescansTheRest() throws {
        let base = URL(fileURLWithPath: "/private/tmp/NullPlayerWatchRoots-\(UUID().uuidString)")
        let kept = base.appendingPathComponent("Kept"), dropped = base.appendingPathComponent("Dropped")
        try FileManager.default.createDirectory(at: kept, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dropped, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }

        // The first call reports a running scan, so the batch is queued for a retry.
        let first = expectation(description: "first rescan")
        first.assertForOverFulfill = false
        let retried = expectation(description: "retried rescan")
        var calls: [[String]] = []
        let monitor = WatchFolderMonitor { urls in
            calls.append(urls.map(\.path))
            if calls.count == 1 { first.fulfill(); return false }
            retried.fulfill()
            return true
        }
        monitor.watch([kept, dropped])
        try Data([0]).write(to: kept.appendingPathComponent("a.mp3"))
        try Data([0]).write(to: dropped.appendingPathComponent("b.mp3"))
        wait(for: [first], timeout: 15)

        monitor.watch([kept])
        wait(for: [retried], timeout: 15)
        monitor.watch([])
        XCTAssertEqual(calls.last, [kept.path])
    }
}
