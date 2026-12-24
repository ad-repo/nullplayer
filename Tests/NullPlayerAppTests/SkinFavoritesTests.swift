import AppKit
import XCTest
@testable import NullPlayer

@MainActor
final class SkinFavoritesTests: XCTestCase {
    private let suite = "SkinFavoritesTests-\(UUID().uuidString)"
    private lazy var favorites = SkinFavorites(defaults: UserDefaults(suiteName: suite)!)

    override func tearDown() async throws { UserDefaults.standard.removePersistentDomain(forName: suite) }

    private func skin(_ name: String, _ mode: PlayerUIMode = .classic) -> SkinCatalog.LocalSkin {
        SkinCatalog.LocalSkin(mode: mode, row: NSMenuItem(title: name, action: #selector(MenuActions.selectNextSkin),
                                                          keyEquivalent: ""), classicFile: nil)
    }

    func testAStarIsKeptPerFamilyAndName() {
        let classic = skin("Aqua"), sonique = skin("Aqua", .sonique)
        favorites.toggle(classic)
        XCTAssertTrue(favorites.contains(classic))
        XCTAssertFalse(favorites.contains(sonique))
        favorites.toggle(classic)
        XCTAssertFalse(favorites.contains(classic))
    }

    /// A removed skin leaves the list, and is starred again once it is back.
    func testAStarOutlivesItsSkin() {
        let kept = skin("Kept"), removed = skin("Removed")
        [removed, kept].forEach(favorites.toggle)
        XCTAssertEqual(favorites.among([kept]).map(\.name), ["Kept"])
        XCTAssertEqual(favorites.among([kept, skin("Other"), removed]).map(\.name), ["Kept", "Removed"], "in the menu's order")
    }

    func testSteppingWrapsAndStartsAtAnEndWithoutACurrentSkin() {
        func step(_ by: Int, _ current: Int?, _ count: Int) -> Int? {
            MenuActions.index(steppingBy: by, from: current, count: count)
        }
        XCTAssertEqual([step(1, 0, 3), step(1, 2, 3), step(-1, 0, 3)], [1, 0, 2])
        XCTAssertEqual([step(1, nil, 3), step(-1, nil, 3)], [0, 2])
        XCTAssertNil(step(1, nil, 0))
    }

    func testTheMenuNamesEachStarredSkinsFamily() throws {
        let skins = [skin("Aqua"), skin("Bento", .winampModern), skin("Plain")]
        let empty = try XCTUnwrap(ContextMenuBuilder.favoriteSkinsMenuItem(skins: skins, favorites: favorites).submenu)
        XCTAssertEqual(empty.items.filter(\.isEnabled).filter { !$0.isSeparatorItem }.map(\.title), [], "nothing to add, step to or pick")
        skins.prefix(2).forEach(favorites.toggle)
        let menu = try XCTUnwrap(ContextMenuBuilder.favoriteSkinsMenuItem(skins: skins, favorites: favorites).submenu)
        XCTAssertEqual(menu.items.map { $0.isSeparatorItem ? "---" : $0.title },
                       ["Add to Favorites", "---", "Next Favorite", "Previous Favorite", "---", "Aqua (Classic)", "Bento (Modern)"])
        XCTAssertEqual(menu.items.last?.action, #selector(MenuActions.selectNextSkin), "picks the skin as its family's row does")
    }

    private final class Recorder: NSObject {
        var fired: [String] = []
        @objc func record(_ item: NSMenuItem) { fired.append(item.title) }
    }

    /// The favorites' keys leave Next and Previous Skin theirs.
    func testEachShortcutReachesItsOwnRow() throws {
        _ = NSApplication.shared  // sends the rows' actions
        let recorder = Recorder()
        func wire(_ menu: NSMenu) {
            for item in menu.items {
                if let submenu = item.submenu { wire(submenu) } else if !item.keyEquivalent.isEmpty {
                    (item.target, item.action, item.isEnabled) = (recorder, #selector(Recorder.record), true)
                }
            }
        }
        let menu = ContextMenuBuilder.buildMenuBarUIMenu()
        wire(menu)
        for (character, keyCode, flags) in [("]", 30, .command), ("[", 33, .command), ("}", 30, [.command, .shift]),
                                            ("{", 33, [.command, .shift])] as [(String, UInt16, NSEvent.ModifierFlags)] {
            let event = try XCTUnwrap(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                characters: character, charactersIgnoringModifiers: character, isARepeat: false, keyCode: keyCode))
            XCTAssertTrue(menu.performKeyEquivalent(with: event), character)
        }
        XCTAssertEqual(recorder.fired, ["Next Skin", "Previous Skin", "Next Favorite", "Previous Favorite"])
    }
}
