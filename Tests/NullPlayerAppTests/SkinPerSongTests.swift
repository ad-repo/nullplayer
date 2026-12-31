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

    private func song() -> Track { Track(url: URL(fileURLWithPath: "/song.mp3"), title: "Song") }

    private func rows(_ names: [String], shown: String?) -> [SkinCatalog.LocalSkin] {
        names.map { name in
            let row = NSMenuItem(title: name, action: nil, keyEquivalent: "")
            row.state = name == shown ? .on : .off
            return SkinCatalog.LocalSkin(mode: WindowManager.shared.uiMode, row: row, classicFile: nil)
        }
    }

    func testOnlyASongAfterAnotherChangesTheSkin() {
        let first = song(), second = song()
        perSong.order = .inOrder
        perSong.songChanged(to: first)
        XCTAssertFalse(perSong.isPending, "the first song of the session")
        perSong.songChanged(to: first)
        XCTAssertFalse(perSong.isPending, "the same song again")
        perSong.songChanged(to: nil)
        XCTAssertFalse(perSong.isPending, "stopped")
        perSong.songChanged(to: second)
        XCTAssertTrue(perSong.isPending)
        perSong.songChanged(to: nil)
        XCTAssertFalse(perSong.isPending, "the queue cleared before the change")
    }

    func testAStationThatReconnectsIsTheSameSong() {
        func station(_ name: String) -> RadioStation { RadioStation(name: name, url: URL(string: "https://example.com/\(name)")!) }
        let one = station("one"), two = station("two")
        perSong.order = .inOrder
        perSong.songChanged(to: one.toTrack())
        perSong.songChanged(to: one.toTrack())
        XCTAssertFalse(perSong.isPending, "one station, two tracks")
        perSong.songChanged(to: two.toTrack())
        XCTAssertTrue(perSong.isPending)
    }

    /// A restored song plays as a placeholder first, then as the track with its stream, under a new id.
    func testARestoredServerSongIsTheSameSongOnceItsStreamIsFound() {
        let services: [(name: String, track: (_ url: String, _ id: String) -> Track)] = [
            ("Plex", { Track(url: URL(string: $0)!, title: "Song", plexRatingKey: $1, plexServerId: "server") }),
            ("Subsonic", { Track(url: URL(string: $0)!, title: "Song", subsonicId: $1, subsonicServerId: "server") }),
            ("Jellyfin", { Track(url: URL(string: $0)!, title: "Song", jellyfinId: $1, jellyfinServerId: "server") }),
            ("Emby", { Track(url: URL(string: $0)!, title: "Song", embyId: $1, embyServerId: "server") }),
        ]
        for (name, track) in services {
            let perSong = SkinPerSong(defaults: UserDefaults(suiteName: suite)!)
            perSong.order = .inOrder
            perSong.songChanged(to: track("about:blank", "1"))
            perSong.songChanged(to: track("https://example.com/1", "1"))
            XCTAssertFalse(perSong.isPending, "\(name): one song, two tracks")
            perSong.songChanged(to: track("about:blank", "2"))
            XCTAssertTrue(perSong.isPending, "\(name): another song")
            perSong.order = .off
        }
    }

    func testOffChangesNothingAndTurningItOffDropsAPendingChange() {
        perSong.songChanged(to: song())
        perSong.songChanged(to: song())
        XCTAssertFalse(perSong.isPending, "off by default")
        perSong.order = .random
        XCTAssertFalse(perSong.isPending, "turning it on waits for the next song")
        perSong.songChanged(to: song())
        XCTAssertTrue(perSong.isPending)
        perSong.order = .off
        XCTAssertFalse(perSong.isPending)
    }

    func testTheMenuTicksTheChoiceKept() throws {
        for order in SkinPerSong.Order.allCases {
            perSong.order = order
            for only in [false, true] {
                perSong.favoritesOnly = only
                let menu = try XCTUnwrap(ContextMenuBuilder.skinPerSongMenuItem(perSong).submenu)
                XCTAssertEqual(menu.items.map { $0.isSeparatorItem ? "---" : $0.title }, ["Off", "In Order", "Random", "---", "Favorites Only"])
                XCTAssertEqual(menu.items.filter { $0.state == .on }.map(\.title), [order.title] + (only ? ["Favorites Only"] : []))
            }
        }
    }

    func testEachOrderRowSetsItsOrder() throws {
        let kept = UserDefaults.standard.object(forKey: SkinPerSong.defaultsKey)
        defer { UserDefaults.standard.set(kept, forKey: SkinPerSong.defaultsKey) }
        let rows = try XCTUnwrap(ContextMenuBuilder.skinPerSongMenuItem(perSong).submenu).items
        for (row, order) in zip(rows, SkinPerSong.Order.allCases).reversed() {
            _ = row.target?.perform(row.action, with: row)
            XCTAssertEqual(SkinPerSong.shared.order, order)
        }
    }

    func testTheFavoritesOnlyRowTurnsTheFilterOnAndOff() throws {
        let kept = UserDefaults.standard.object(forKey: SkinPerSong.favoritesOnlyKey)
        defer { UserDefaults.standard.set(kept, forKey: SkinPerSong.favoritesOnlyKey) }
        let filter = try XCTUnwrap(ContextMenuBuilder.skinPerSongMenuItem(perSong).submenu?.items.last)
        let before = SkinPerSong.shared.favoritesOnly
        for expected in [!before, before] {
            _ = filter.target?.perform(filter.action, with: filter)
            XCTAssertEqual(SkinPerSong.shared.favoritesOnly, expected)
        }
    }

    func testEverySkinTakesPartUnlessOnlyFavoritesDo() {
        let skins = rows(["A", "B", "C"], shown: "A")
        let favorites = SkinFavorites(defaults: UserDefaults(suiteName: suite)!)
        XCTAssertEqual(perSong.candidates(of: skins).map(\.name), ["A", "B", "C"], "by default, with no favorites")
        perSong.favoritesOnly = true
        XCTAssertEqual(perSong.candidates(of: skins).map(\.name), [], "no favorites: the skin stays")
        favorites.toggle(skins[2])
        XCTAssertEqual(perSong.candidates(of: skins).map(\.name), ["C"])
        perSong.favoritesOnly = false
        XCTAssertEqual(perSong.candidates(of: skins).map(\.name), ["A", "B", "C"])
    }

    func testTheMenuIsInTheSkinsMenuAfterFavorites() throws {
        let titles = ContextMenuBuilder.buildMenuBarUIMenu().items.map(\.title)
        let favorites = try XCTUnwrap(titles.firstIndex(of: "Favorites"))
        XCTAssertEqual(titles[favorites + 1], "Change Skin with Each Song")
    }

    func testWhatAChangeWaitsForAndWhatItSkips() {
        func decide(_ blockers: StandInBlockers = [], standsIn: Bool = false, main: Bool = true, space: Bool = true,
                    casting: Bool = false, picked: Bool = false, busy: Bool = false) -> SkinPerSong.Decision {
            SkinPerSong.decision(blockers: blockers, standsIn: standsIn, mainIsShown: main, isOnActiveSpace: space,
                                 castsVisualization: casting, isSkinPicked: picked, isBusy: busy)
        }
        XCTAssertEqual(decide(), .change)
        XCTAssertEqual([decide(busy: true), decide(.modal)], [.wait, .wait])
        XCTAssertEqual([decide(standsIn: true), decide(main: false)], [.skip, .skip])
        XCTAssertEqual([decide(space: false), decide(space: false, busy: true)], [.skip, .skip], "on another Space")
        XCTAssertEqual([decide(casting: true), decide(casting: true, busy: true)], [.skip, .skip], "the Visualizations window is on a TV")
        XCTAssertEqual([decide(picked: true), decide(picked: true, busy: true)], [.skip, .skip], "the user picked a skin meanwhile")
        for blocker in [.noWindows, .compact, .fullScreen, .hidden, .videoPlaying] as [StandInBlockers] {
            XCTAssertEqual(decide(blocker), .skip, "\(blocker)")
            XCTAssertEqual(decide([blocker, .modal], busy: true), .skip, "\(blocker), whatever else goes on")
        }
    }

    func testASkinPickedSinceTheSongStartedIsNoticed() {
        var skin = ["classic", "A"]
        let perSong = SkinPerSong(defaults: UserDefaults(suiteName: suite)!, skinOnShow: { skin })
        perSong.order = .inOrder
        defer { perSong.order = .off }
        perSong.songChanged(to: song())
        skin = ["classic", "B"]
        perSong.songChanged(to: song())
        XCTAssertFalse(perSong.isSkinPicked, "picked before this song")
        skin = ["wmp", "C"]
        XCTAssertTrue(perSong.isSkinPicked)
        perSong.songChanged(to: song())
        XCTAssertFalse(perSong.isSkinPicked, "the next song changes it again")
    }

    /// Every family ticks its own last skin: one of another family is still a change.
    func testTheNextSkinMayBeTickedInItsOwnFamily() {
        func skin(_ name: String, _ mode: PlayerUIMode) -> SkinCatalog.LocalSkin {
            let row = NSMenuItem(title: name, action: nil, keyEquivalent: "")
            row.state = .on
            return SkinCatalog.LocalSkin(mode: mode, row: row, classicFile: nil)
        }
        let mode = WindowManager.shared.uiMode
        let shown = skin("Shown", mode), other = skin("Other", mode == .sonique ? .audion : .sonique)
        for order in [.inOrder, .random] as [SkinPerSong.Order] {
            XCTAssertEqual(perSong.next(order, among: [shown, other])?.name, "Other", order.title)
            XCTAssertNil(perSong.next(order, among: [shown]), "\(order.title): the only skin is on screen")
            XCTAssertNil(perSong.next(order, among: []), order.title)
        }
        XCTAssertNil(perSong.next(.off, among: [shown, other]))

        let third = skin("Third", other.mode)
        XCTAssertEqual((1...5).map { _ in perSong.next(.inOrder, among: [shown, other, third])?.name }, Array(repeating: "Other", count: 5))
    }

    /// The skins shown over `songs` songs in order; one that is `broken` leaves the old one on screen.
    private func play(_ songs: Int, _ names: [String], broken: Set<String>, shown: inout String?) -> [String] {
        (0..<songs).map { _ in
            guard let skin = perSong.next(.inOrder, among: rows(names, shown: shown)) else { return "-" }
            if !broken.contains(skin.name) { shown = skin.name }
            perSong.changed(to: skin, among: rows(names, shown: shown))
            return skin.name
        }
    }

    func testInOrderStepsPastASkinThatDoesNotLoad() {
        var shown: String? = "A"
        XCTAssertEqual(play(5, ["A", "B", "C"], broken: ["B"], shown: &shown), ["B", "C", "A", "B", "C"])
        shown = "A"
        XCTAssertEqual(play(6, ["A", "B", "C", "D"], broken: ["B", "C"], shown: &shown), ["B", "C", "D", "A", "B", "C"], "two in a row")
        shown = "A"
        XCTAssertEqual(play(4, ["A", "B", "C"], broken: ["B", "C"], shown: &shown), ["B", "C", "B", "C"], "nothing else loads")
        shown = nil
        XCTAssertEqual(play(3, ["A", "B", "C"], broken: ["A"], shown: &shown), ["A", "B", "C"], "from a skin without a row")
    }

    func testInOrderStepsFromTheSkinTheUserPickedMeanwhile() {
        let names = ["A", "B", "C", "D"]
        var shown: String? = "A"
        XCTAssertEqual(play(1, names, broken: ["B"], shown: &shown), ["B"])
        shown = "D"
        XCTAssertEqual(play(3, names, broken: ["B"], shown: &shown), ["A", "B", "C"], "after one that did not load")
        shown = "A"
        XCTAssertEqual(play(1, names, broken: [], shown: &shown), ["B"])
        shown = "A"
        XCTAssertEqual(play(1, names, broken: [], shown: &shown), ["B"], "back to the skin before the change")
    }

    func testInOrderKeepsItsPlaceFromASkinTheFilterLeavesOut() {
        let names = ["A", "B", "C", "D", "E"], favorites = SkinFavorites(defaults: UserDefaults(suiteName: suite)!)
        rows(["A", "C", "E"], shown: nil).forEach(favorites.toggle)
        var shown: String? = "B"
        perSong.favoritesOnly = true
        XCTAssertEqual(play(1, names, broken: [], shown: &shown), ["C"], "Favorites Only ticked on a skin without a star")
        rows(["C"], shown: nil).forEach(favorites.toggle)
        XCTAssertEqual(play(3, names, broken: ["E"], shown: &shown), ["E", "A", "E"], "the star taken off the skin on screen")
        perSong.favoritesOnly = false
        XCTAssertEqual(play(1, names, broken: [], shown: &shown), ["B"], "past E, which did not load, and A, on screen")
        XCTAssertEqual(play(1, names, broken: ["C"], shown: &shown), ["C"])
        perSong.favoritesOnly = true
        XCTAssertEqual(play(1, names, broken: [], shown: &shown), ["E"], "on from a last pick without a star")
    }

    func testRandomKeepsItsRoundAcrossTheFilter() {
        let names = "ABCDEFGHIJKLMNOPQRSTUVWXYZ".map(String.init), favorites = SkinFavorites(defaults: UserDefaults(suiteName: suite)!)
        rows(["A", "B"], shown: nil).forEach(favorites.toggle)
        var shown = "A"
        func play(_ songs: Int) -> [String] {
            (0..<songs).compactMap { _ in
                guard let next = perSong.next(.random, among: rows(names, shown: shown))?.name else { return nil }
                shown = next
                return next
            }
        }
        let before = Set(play(14)).subtracting(["A", "B"])
        perSong.favoritesOnly = true
        XCTAssertTrue(Set(play(6)).isSubset(of: ["A", "B"]))
        perSong.favoritesOnly = false
        // The favorites may have started over; the others may not.
        let after = play(names.count - 2 - before.count)
        XCTAssertTrue(before.isDisjoint(with: after), "\(before), then \(after)")
    }

    func testTwoSkinsOfOneNameAreOneStep() {
        var shown: String? = "A"
        XCTAssertEqual(play(4, ["A", "A", "B", "B"], broken: [], shown: &shown), ["B", "A", "B", "A"])
        shown = "A"
        XCTAssertEqual(play(3, ["A", "B", "B", "C"], broken: ["B"], shown: &shown), ["B", "C", "A"], "nor does one that does not load hold it")
        for order in [.inOrder, .random] as [SkinPerSong.Order] {
            XCTAssertNil(perSong.next(order, among: rows(["A", "A"], shown: "A")), order.title)
        }
    }

    /// Every skin once, in any order, before one comes again, and never the one on screen.
    func testRandomGoesThroughEverySkinBeforeARepeat() {
        let names = ["A", "B", "C", "D", "E", "F"]
        var shown = "A", played = ["A"]
        for _ in 1..<60 {
            guard let next = perSong.next(.random, among: rows(names, shown: shown))?.name else { return XCTFail("none") }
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
        SkinLoadingOverlay.shared.withoutPanel {
            hold = SkinLoadingOverlay.shared.hold()
            XCTAssertTrue(SkinLoadingOverlay.shared.hidesPanel)
        }
        XCTAssertFalse(SkinLoadingOverlay.shared.hidesPanel, "a skin the user picks next")
        XCTAssertTrue(SkinLoadingOverlay.shared.isShowing)
        SkinLoadingOverlay.shared.run {
            XCTAssertEqual(NSApp?.windows.filter { $0 is NSPanel && $0.isVisible }.count ?? 0, before)
        }
        hold?.release()
        XCTAssertFalse(SkinLoadingOverlay.shared.isShowing)
    }
}
