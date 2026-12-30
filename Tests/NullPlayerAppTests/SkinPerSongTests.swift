import AppKit
import XCTest
@testable import NullPlayer

@MainActor
final class SkinPerSongTests: XCTestCase {
    private let suite = "SkinPerSongTests-\(UUID().uuidString)"
    private lazy var perSong = SkinPerSong(defaults: UserDefaults(suiteName: suite)!)

    override func tearDown() async throws {
        perSong.isOn = false
        UserDefaults.standard.removePersistentDomain(forName: suite)
    }

    func testOnlyASongAfterAnotherChangesTheSkin() {
        let first = UUID(), second = UUID()
        perSong.isOn = true
        perSong.songChanged(to: first)
        XCTAssertFalse(perSong.isPending, "the first song of the session")
        perSong.songChanged(to: first)
        XCTAssertFalse(perSong.isPending, "the same song again")
        perSong.songChanged(to: nil)
        XCTAssertFalse(perSong.isPending, "stopped")
        perSong.songChanged(to: second)
        XCTAssertTrue(perSong.isPending)
    }

    func testOffChangesNothingAndTurningItOffDropsAPendingChange() {
        perSong.songChanged(to: UUID())
        perSong.songChanged(to: UUID())
        XCTAssertFalse(perSong.isPending, "off by default")
        perSong.isOn = true
        XCTAssertFalse(perSong.isPending, "turning it on waits for the next song")
        perSong.songChanged(to: UUID())
        XCTAssertTrue(perSong.isPending)
        perSong.isOn = false
        XCTAssertFalse(perSong.isPending)
    }

    func testWhatAChangeWaitsForAndWhatItSkips() {
        func decide(_ blockers: StandInBlockers = [], standsIn: Bool = false, main: Bool = true, busy: Bool = false) -> SkinPerSong.Decision {
            SkinPerSong.decision(blockers: blockers, standsIn: standsIn, mainIsShown: main, isBusy: busy)
        }
        XCTAssertEqual(decide(), .change)
        XCTAssertEqual([decide(busy: true), decide(.modal)], [.wait, .wait])
        XCTAssertEqual([decide(standsIn: true), decide(main: false)], [.skip, .skip])
        for blocker in [.noWindows, .compact, .fullScreen, .hidden, .videoPlaying] as [StandInBlockers] {
            XCTAssertEqual(decide(blocker), .skip, "\(blocker)")
            XCTAssertEqual(decide([blocker, .modal], busy: true), .skip, "\(blocker), whatever else goes on")
        }
    }

    /// Every family ticks its own last skin: one of another family is still a change.
    func testTheNextFavoriteMayBeTickedInItsOwnFamily() {
        func ticked(_ name: String, _ mode: PlayerUIMode) -> SkinCatalog.LocalSkin {
            let row = NSMenuItem(title: name, action: nil, keyEquivalent: "")
            row.state = .on
            return SkinCatalog.LocalSkin(mode: mode, row: row, classicFile: nil)
        }
        let mode = WindowManager.shared.uiMode
        let shown = ticked("Shown", mode), other = ticked("Other", mode == .sonique ? .audion : .sonique)
        XCTAssertEqual(SkinPerSong.next(among: [shown, other])?.name, "Other")
        XCTAssertNil(SkinPerSong.next(among: [shown]), "the only favorite is on screen")
        XCTAssertNil(SkinPerSong.next(among: []))
    }

    /// The loader stays off screen for the whole load, yet still counts as loading (`MCPSkinLoad`, `isBusy`).
    func testTheQuietLoaderHasNoPanel() {
        let before = NSApp?.windows.filter { $0 is NSPanel && $0.isVisible }.count ?? 0
        var hold: SkinLoadingOverlay.Hold?
        SkinLoadingOverlay.shared.withoutPanel { hold = SkinLoadingOverlay.shared.hold() }
        XCTAssertTrue(SkinLoadingOverlay.shared.isShowing)
        SkinLoadingOverlay.shared.run {
            XCTAssertEqual(NSApp?.windows.filter { $0 is NSPanel && $0.isVisible }.count ?? 0, before)
        }
        hold?.release()
        XCTAssertFalse(SkinLoadingOverlay.shared.isShowing)
    }
}
