import XCTest
@testable import NullPlayer

final class WatchFolderRemovalPlanTests: XCTestCase {

    private func plan(removing folder: String, remaining: [String] = [],
                      tracks: [String] = [], playlists: [String] = []) -> WatchFolderRemovalPlan {
        WatchFolderRemovalPlan.make(
            removedFolderPath: folder,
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
}
