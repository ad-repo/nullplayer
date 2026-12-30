import AppKit
import XCTest
@testable import NullPlayer

@MainActor
final class SkinPerSongTests: XCTestCase {
    private let suite = "SkinPerSongTests-\(UUID().uuidString)"
    private lazy var perSong = SkinPerSong(defaults: UserDefaults(suiteName: suite)!)

    override func tearDown() async throws {
        perSong.order = .off
        UserDefaults.standard.removePersistentDomain(forName: suite)
    }

    func testOnlyASongAfterAnotherChangesTheSkin() {
        let first = UUID(), second = UUID()
        perSong.order = .inOrder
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
        perSong.order = .random
        XCTAssertFalse(perSong.isPending, "turning it on waits for the next song")
        perSong.songChanged(to: UUID())
        XCTAssertTrue(perSong.isPending)
        perSong.order = .off
        XCTAssertFalse(perSong.isPending)
    }

    func testTheMenuTicksTheChoiceKept() throws {
        for order in SkinPerSong.Order.allCases {
            perSong.order = order
            let menu = try XCTUnwrap(ContextMenuBuilder.skinPerSongMenuItem(order: perSong.order).submenu)
            XCTAssertEqual(menu.items.map(\.title), ["Off", "In Order", "Random"])
            XCTAssertEqual(menu.items.filter { $0.state == .on }.map(\.title), [order.title])
        }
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
        func skin(_ name: String, _ mode: PlayerUIMode) -> SkinCatalog.LocalSkin {
            let row = NSMenuItem(title: name, action: nil, keyEquivalent: "")
            row.state = .on
            return SkinCatalog.LocalSkin(mode: mode, row: row, classicFile: nil)
        }
        let mode = WindowManager.shared.uiMode
        let shown = skin("Shown", mode), other = skin("Other", mode == .sonique ? .audion : .sonique)
        for order in [.inOrder, .random] as [SkinPerSong.Order] {
            XCTAssertEqual(perSong.next(order, among: [shown, other])?.name, "Other", order.title)
            XCTAssertNil(perSong.next(order, among: [shown]), "\(order.title): the only favorite is on screen")
            XCTAssertNil(perSong.next(order, among: []), order.title)
        }
        XCTAssertNil(perSong.next(.off, among: [shown, other]))

        let third = skin("Third", other.mode)
        XCTAssertEqual((1...5).map { _ in perSong.next(.inOrder, among: [shown, other, third])?.name }, Array(repeating: "Other", count: 5))
    }

    /// Every favorite once, in any order, before one comes again, and never the one on screen.
    func testRandomGoesThroughEveryFavoriteBeforeARepeat() {
        let names = ["A", "B", "C", "D", "E", "F"]
        var shown = "A", played = ["A"]
        for _ in 1..<60 {
            let starred = names.map { name in
                let row = NSMenuItem(title: name, action: nil, keyEquivalent: "")
                row.state = name == shown ? .on : .off
                return SkinCatalog.LocalSkin(mode: WindowManager.shared.uiMode, row: row, classicFile: nil)
            }
            guard let next = perSong.next(.random, among: starred)?.name else { return XCTFail("none") }
            XCTAssertNotEqual(next, shown)
            shown = next
            played.append(next)
        }
        for round in stride(from: 0, to: played.count, by: names.count) {
            XCTAssertEqual(played[round..<round + names.count].sorted(), names, "\(played)")
        }
        XCTAssertGreaterThan(Set(stride(from: 0, to: played.count, by: names.count).map { played[$0..<$0 + names.count].joined() }).count, 1,
                             "not one order over and over")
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
