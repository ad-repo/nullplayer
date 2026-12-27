import AppKit
import XCTest
@testable import NullPlayer

@MainActor
final class TrackVerbTests: XCTestCase {
    func testMenuListsTheFourVerbsInOrder() {
        let menu = NSMenu()
        TrackVerb.addMenuItems(to: menu) { [] }

        XCTAssertEqual(menu.items.map(\.title), ["Play", "Play and Replace Queue", "Play Next", "Add to Queue"])
    }

    /// Each item must reach its own handler. An action named `perform(_:)` once resolved to
    /// NSObject's `performSelector:`, so every click raised "unrecognized selector" and was dropped.
    func testEachMenuItemResolvesItsRowWhenChosen() async {
        _ = NSApplication.shared
        let menu = NSMenu()
        var resolved = 0
        let allResolved = expectation(description: "every item resolved its row")
        allResolved.expectedFulfillmentCount = TrackVerb.allCases.count
        TrackVerb.addMenuItems(to: menu) {
            resolved += 1
            allResolved.fulfill()
            throw CancellationError() // Stop before the verb reaches the audio engine.
        }

        for (index, item) in menu.items.enumerated() {
            let action = try! XCTUnwrap(item.action)
            XCTAssertEqual(NSStringFromSelector(action), "runAction")
            XCTAssertTrue((item.target as AnyObject).responds(to: action))
            menu.performActionForItem(at: index)
        }

        await fulfillment(of: [allResolved], timeout: 2)
        XCTAssertEqual(resolved, TrackVerb.allCases.count)
    }

    /// A play started after a radio generation began supersedes it; the radio's own epoch is still current until then.
    func testALaterPlaySupersedesAPendingOne() {
        let radio = TrackVerb.supersedePendingPlays()
        XCTAssertTrue(TrackVerb.isCurrentPlay(radio))

        TrackVerb.supersedePendingPlays()
        XCTAssertFalse(TrackVerb.isCurrentPlay(radio))
    }

    /// A play that captured the newest epoch before resolving is superseded by a later play, not by its own capture.
    func testACapturedPlayEpochIsSupersededByALaterPlay() {
        let captured = TrackVerb.currentPlayEpoch
        XCTAssertTrue(TrackVerb.isCurrentPlay(captured))

        TrackVerb.supersedePendingPlays()
        XCTAssertFalse(TrackVerb.isCurrentPlay(captured))
    }

    /// Each supersede is announced, so a radio generation's loading screen can end as soon as it is superseded (M151).
    func testASupersedeIsAnnounced() {
        let announced = expectation(forNotification: TrackVerb.playsSupersededNotification, object: nil)
        TrackVerb.supersedePendingPlays()
        wait(for: [announced], timeout: 1)
    }

    private func makeRadioActions() -> (LibraryBrowserModel, LibraryBrowserActions) {
        let model = LibraryBrowserModel(keyPrefix: "TrackVerbSupersedeTests")
        let actions = LibraryBrowserActions(
            model: model,
            host: .init(view: { NSView() }, presentLinkSheet: {}, ratingStarColor: { .yellow }, busyChanged: {}))
        return (model, actions)
    }

    /// A superseded radio ends its own loading screen at once (M151). The generator never returns tracks,
    /// so no station is started and nothing touches the radio stores.
    func testASupersededRadioEndsItsLoadingScreen() {
        let (model, actions) = makeRadioActions()
        actions.playRadio { try? await Task.sleep(nanoseconds: 10_000_000_000); return [] }
        XCTAssertTrue(model.isLoading)

        TrackVerb.supersedePendingPlays()
        XCTAssertFalse(model.isLoading)
    }

    /// A load that took the loading screen over after the radio began keeps it when the radio is superseded.
    func testASupersededRadioLeavesALaterLoadingScreenAlone() {
        let (model, actions) = makeRadioActions()
        actions.playRadio { try? await Task.sleep(nanoseconds: 10_000_000_000); return [] }
        model.loadState = .loading

        TrackVerb.supersedePendingPlays()
        XCTAssertTrue(model.isLoading)
    }

    /// A lone playlist's row names the queue it replaces; several rows, or another kind, do not.
    func testOnlyALonePlaylistsRowIsTheQueuesPlaylist() {
        let (_, actions) = makeRadioActions()
        let rows = ["Mix", "Rock"].map { LibraryPlayable.localPlaylist(URL(fileURLWithPath: "/nullplayer-tests/\($0).m3u")) }
        XCTAssertEqual(actions.queuePlaylist(of: [rows[0]])?.name, "Mix")
        XCTAssertNil(actions.queuePlaylist(of: rows))
        XCTAssertNil(actions.queuePlaylist(of: [.localFolder(URL(fileURLWithPath: "/nullplayer-tests"))]))
        XCTAssertNil(actions.queuePlaylist(of: []))
    }

    /// Re-adding an indexed video file must not re-probe it or replace its row.
    func testAddVideoFilesSkipsAnAlreadyIndexedFile() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("trackverb-\(UUID().uuidString).mp4")
        try Data().write(to: url)
        defer {
            MediaLibrary.shared.removeMovies(urls: [url])
            try? FileManager.default.removeItem(at: url)
        }

        MediaLibrary.shared.addVideoFiles(urls: [url])
        let first = try XCTUnwrap(MediaLibrary.shared.moviesByPath[url.path])
        MediaLibrary.shared.addVideoFiles(urls: [url])

        XCTAssertEqual(MediaLibrary.shared.moviesByPath[url.path]?.id, first.id)
    }
}
