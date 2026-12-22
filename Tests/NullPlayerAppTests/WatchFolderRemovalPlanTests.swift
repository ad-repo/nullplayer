import XCTest
@testable import NullPlayer

final class WatchFolderRemovalPlanTests: XCTestCase {

    private func plan(removing folder: String, remaining: [String] = [],
                      tracks: [String] = [], playlists: [String] = []) -> WatchFolderRemovalPlan {
        WatchFolderRemovalPlan.make(
            removedFolderPaths: [folder],
            remainingFolderPaths: remaining,
            trackURLs: tracks.map { URL(fileURLWithPath: $0) },
            movieURLs: [],
            episodeURLs: [],
            playlistURLs: playlists.map { URL(fileURLWithPath: $0) }
        )
    }

    /// Entries under the removed folder are planned, unless a remaining watch folder covers them.
    /// A sibling folder that only shares a name prefix is not under the removed folder.
    func testPlanSkipsEntriesCoveredByARemainingFolderAndSiblingPrefixes() {
        let p = plan(
            removing: "/music/a",
            remaining: ["/music/a/keep"],
            tracks: ["/music/a/x.mp3", "/music/a/keep/y.mp3", "/music/ab/z.mp3", "/elsewhere/w.mp3"],
            playlists: ["/music/a/list.m3u", "/music/a/keep/list.m3u8"]
        )

        XCTAssertEqual(p.trackURLs, [URL(fileURLWithPath: "/music/a/x.mp3")])
        XCTAssertEqual(p.playlistURLs, [URL(fileURLWithPath: "/music/a/list.m3u")])
        XCTAssertEqual(p.itemCount, 2)
    }

    /// A plan confirmed before an entry appeared no longer equals the current plan, so the
    /// removal refuses to delete a set the user did not see.
    func testAnEntryAddedAfterConfirmationChangesThePlan() {
        let confirmed = plan(removing: "/music/a", tracks: ["/music/a/x.mp3"])
        let current = plan(removing: "/music/a", tracks: ["/music/a/x.mp3", "/music/a/new.mp3"])

        XCTAssertNotEqual(current, confirmed)
        XCTAssertEqual(plan(removing: "/music/a", tracks: ["/music/a/x.mp3"]), confirmed)
    }

    /// Orphans are the entries under no watch folder, of every kind (M116).
    func testOrphansAreTheEntriesUnderNoWatchFolder() {
        let p = WatchFolderRemovalPlan.orphans(
            watchFolderPaths: ["/music/a", "/private/tmp/w"],
            trackURLs: ["/music/a/x.mp3", "/music/ab/y.mp3", "/private/tmp/w/z.mp3"].map { URL(fileURLWithPath: $0) },
            movieURLs: [URL(fileURLWithPath: "/movies/m.mp4")],
            episodeURLs: [URL(fileURLWithPath: "/music/a/e.mkv")],
            playlistURLs: [URL(fileURLWithPath: "/old/list.m3u")]
        )
        XCTAssertEqual(p.trackURLs, [URL(fileURLWithPath: "/music/ab/y.mp3")])
        XCTAssertEqual(p.movieURLs, [URL(fileURLWithPath: "/movies/m.mp4")])
        XCTAssertTrue(p.episodeURLs.isEmpty)
        XCTAssertEqual(p.playlistURLs, [URL(fileURLWithPath: "/old/list.m3u")])
    }

    /// A watch folder under a `/private` link (`/var` → `/private/var`, `/tmp`) is matched in both
    /// spellings: its normalized form drops `/private`, discovery's rows keep it (M137).
    func testAWatchFolderUnderPrivateHasBothSpellings() throws {
        // Only the default macOS temporary directory resolves under /private; under another TMPDIR this spelling is not reachable.
        try XCTSkipUnless(WatchFolderMonitor.realPath(FileManager.default.temporaryDirectory.path).hasPrefix("/private/"),
                          "the temporary directory does not resolve under /private")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("FormsTest-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let forms = MediaLibrary.watchFolderForms(folder)
        let real = WatchFolderMonitor.realPath(folder.path)

        XCTAssertEqual(Set(forms), [MediaLibrary.normalizedPath(for: folder), real])
        XCTAssertTrue(MediaLibrary.isPath(real + "/a.mp3", insideAnyFolderPaths: forms))
    }
}
