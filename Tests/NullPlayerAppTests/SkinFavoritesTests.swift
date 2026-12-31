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
        XCTAssertEqual(favorites.among([kept, skin("Other"), removed]).map(\.name), ["Kept", "Removed"], "in the installed list's order")
    }

    /// A star is read back by a new store, as after a relaunch, and by a skin reinstalled in another case.
    func testAStarIsReadBackWhateverTheNamesCase() {
        favorites.toggle(skin("Aqua"))
        let relaunched = SkinFavorites(defaults: UserDefaults(suiteName: suite)!)
        XCTAssertTrue(relaunched.contains(skin("Aqua")))
        XCTAssertEqual(relaunched.among([skin("aqua")]).map(\.name), ["aqua"])
        relaunched.toggle(skin("aqua"))
        XCTAssertFalse(favorites.contains(skin("Aqua")))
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
        XCTAssertEqual(empty.items.filter { !$0.isSeparatorItem && $0.isEnabled }.map(\.title),
                       ["This Skin Can’t Be a Favorite", "Next Favorite", "Previous Favorite", "Change Skin with Each Song"],
                       "no favorites to pick; the commands stay enabled, or their keys are dead until the menu is next opened")
        skins.prefix(2).forEach(favorites.toggle)
        let menu = try XCTUnwrap(ContextMenuBuilder.favoriteSkinsMenuItem(skins: skins, favorites: favorites).submenu)
        XCTAssertEqual(menu.items.map { $0.isSeparatorItem ? "---" : $0.title },
                       ["This Skin Can’t Be a Favorite", "---", "Next Favorite", "Previous Favorite", "Change Skin with Each Song",
                        "---", "Aqua (Classic)", "Bento (Modern)"])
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
                    (item.target, item.action) = (recorder, #selector(Recorder.record))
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

    /// The MCP `skin` tool matches loosely: "next" still means Next Skin, and part of the shown skin's name
    /// that skin's own row, not the row that removes its star.
    func testFavoritesLoseTiesToTheSkinRowsInTheMCPTool() throws {
        let menu = ContextMenuBuilder.buildMenuBarUIMenu()
        let shown = skin("Big Zqxbento", WindowManager.shared.uiMode)
        shown.row.state = .on
        favorites.toggle(shown)
        let index = menu.indexOfItem(withTitle: "Favorites")
        menu.removeItem(at: index)
        menu.insertItem(ContextMenuBuilder.favoriteSkinsMenuItem(skins: [shown], favorites: favorites), at: index)
        try XCTUnwrap(menu.items.first { $0.submenu != nil }?.submenu).addItem(shown.row)
        let entries = MCPMenu.entries(menu, includeDisabled: true)
        XCTAssertTrue(entries.contains { $0.path == "Favorites › Remove “Big Zqxbento” from Favorites" })
        let picked = try XCTUnwrap(MCPMenu.match("zqxbento", in: entries))
        XCTAssertTrue(picked.item === shown.row, picked.path)
        // The skins installed on this Mac are left out: one may be called Next.
        let commands = entries.filter { !MCPSkinLoad.isSkinRow($0.item) && $0.item !== shown.row }
        XCTAssertEqual(MCPMenu.match("next", in: commands)?.path, "Next Skin")
        XCTAssertEqual(MCPMenu.match("previous", in: commands)?.path, "Previous Skin")
    }

    /// The MCP `skin` tool fires a step as the skin it lands on, so it waits for that skin and names it.
    func testAStepIsFiredAsTheSkinItLandsOnInTheMCPTool() throws {
        let standard = UserDefaults.standard, saved = standard.stringArray(forKey: SkinFavorites.defaultsKey)
        defer { standard.set(saved, forKey: SkinFavorites.defaultsKey) }
        standard.removeObject(forKey: SkinFavorites.defaultsKey)
        func entry(_ action: Selector) -> MCPMenu.Entry {
            MCPMenu.Entry(path: "Next Favorite", item: NSMenuItem(title: "Next Favorite", action: action, keyEquivalent: ""), isCurrent: false)
        }
        let next = entry(#selector(MenuActions.selectNextFavoriteSkin))
        XCTAssertThrowsError(try MCPSkinLoad.stepped(next), "no favorites")
        let installed = try XCTUnwrap(SkinCatalog.localSkins().first { $0.mode == .metal })
        SkinFavorites().toggle(installed)
        let landed = try MCPSkinLoad.stepped(next)
        XCTAssertEqual(landed.path, "Next Favorite: \(installed.name)")
        XCTAssertTrue(MCPSkinLoad.isSkinRow(landed.item))
        let other = entry(#selector(MenuActions.toggleFavoriteSkin))
        XCTAssertTrue(try MCPSkinLoad.stepped(other).item === other.item)
    }

    private final class SkinPicker: NSObject {
        var picked: [String] = []
        @objc func selectClassicSkin(_ item: NSMenuItem) { picked.append(item.title) }
        @objc func command(_ item: NSMenuItem) { picked.append(item.title) }
    }

    /// A random pick in Favorites is a skin, never the row that removes a star.
    func testARandomPickIsNeverACommandBesideTheSkins() async throws {
        _ = NSApplication.shared
        let picker = SkinPicker()
        let tool = MCPMenu.tool(menu: .init(tool: "skin", settle: { _ in "" }) {
            let menu = NSMenu(), submenu = NSMenu()
            for n in 1...7 { submenu.addItem(ContextMenuBuilder.skinMenuItem("Command \(n)", #selector(SkinPicker.command), target: picker)) }
            submenu.addItem(ContextMenuBuilder.skinMenuItem("Aqua", #selector(MenuActions.selectClassicSkin(_:)), target: picker))
            let item = NSMenuItem(title: "Favorites", action: nil, keyEquivalent: "")
            item.submenu = submenu
            menu.addItem(item)
            return menu
        }, description: "", noun: "skin", toggle: nil)
        for _ in 1...5 { _ = try await tool.run(MCPArgs(["name": "random"])) }
        XCTAssertEqual(picker.picked, Array(repeating: "Aqua", count: 5))
    }
}
