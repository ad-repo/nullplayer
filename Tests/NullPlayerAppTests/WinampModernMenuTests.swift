import AppKit
import XCTest
@testable import NullPlayer

final class WinampModernMenuTests: XCTestCase {
    override func setUp() {
        super.setUp()
        _ = NSApplication.shared // `NSApp`, which the menus read, is nil until then
    }

    func testWindowsMenuOmitsCompactControlsAndPlacesTextSizeBesideUISize() throws {
        let windowManager = WindowManager.shared
        let originalMode = windowManager.uiMode
        windowManager.uiMode = .winampModern
        defer { windowManager.uiMode = originalMode }

        let titles = ContextMenuBuilder.buildMenuBarWindowsMenu().items.map(\.title)

        XCTAssertFalse(titles.contains("Compact Mode"),
                       "a .wal skin owns its own compact and shade layouts")
        XCTAssertFalse(titles.contains("Compact Window"),
                       "NullPlayer's compact window must not compete with the skin")
        let uiSizeIndex = try XCTUnwrap(titles.firstIndex(of: "UI Size"))
        let textSizeIndex = try XCTUnwrap(titles.firstIndex(of: "Text Size"))
        XCTAssertEqual(textSizeIndex, uiSizeIndex + 1,
                       "Text Size belongs immediately beside UI Size in the Windows menu")
    }

    /// The modes that replace the windows are under Window Toys, set apart in both menus, whether or not the skin has the compact ones.
    func testWindowToysHoldsTheModes() throws {
        let windowManager = WindowManager.shared
        let originalMode = windowManager.uiMode
        defer { windowManager.uiMode = originalMode }
        for mode in [PlayerUIMode.classic, .winampModern] {
            windowManager.uiMode = mode
            for menu in [ContextMenuBuilder.buildMenuBarWindowsMenu(), ContextMenuBuilder.buildMenu()] {
                let items = menu.items
                let toys = try XCTUnwrap(items.firstIndex { $0.title == "Window Toys" })
                XCTAssertTrue(items[toys - 1].isSeparatorItem)
                XCTAssertFalse(items[toys - 2].isSeparatorItem, "two dividers in a row")
                XCTAssertTrue(items[toys + 1].isSeparatorItem)
                XCTAssertEqual(items[toys].state, .off, "nothing stands in for the windows")
                let modes = try XCTUnwrap(items[toys].submenu).items
                XCTAssertEqual(modes.map(\.title), ["Marble Mode", "Balloon Mode", TamagotchiMode.title])
                for (mode, key) in zip(modes, ["m", "b", "t"]) {
                    let drop = try XCTUnwrap(mode.submenu?.items.first)
                    XCTAssertEqual(drop.keyEquivalent, key)
                    XCTAssertEqual(drop.keyEquivalentModifierMask, [.command, .shift])
                }
            }
        }
    }

    /// A toy's right-click menu starts with its own rows, and keeps the player's menu one level down.
    /// The games are for marbles. Their rows are never greyed out for want of marbles: ⇧⌘G would then fail on a menu built before the drop.
    func testOnlyMarblesHaveGames() throws {
        // A window to drop, and no marbles yet: the drop is allowed, so the game rows must be enabled.
        SoundEffectWindowController.show(.flanger)
        defer { SoundEffectWindowController.openWindows.forEach { $0.close() } }
        let rows = MarbleMode.shared.rowsMenu().items
        XCTAssertTrue(try XCTUnwrap(rows.first).isEnabled, "a drop is allowed")
        for title in ["Next Game", "Game"] { XCTAssertTrue(try XCTUnwrap(rows.first { $0.title == title }).isEnabled, title) }
        XCTAssertFalse(MarbleMode.balloons.rowsMenu().items.contains { $0.title.contains("Game") })
    }

    func testAToysContextMenuIsItsOwn() throws {
        for mode in [MarbleMode.shared, .balloons] {
            let titles = WindowToys.contextMenu(for: mode.rowsMenu()).items.map(\.title)
            XCTAssertEqual(titles.first, mode.kind.dropTitle)
            XCTAssertEqual(titles.last, "NullPlayer")
        }
        let pet = WindowToys.contextMenu(for: TamagotchiMode.rowsMenu())
        XCTAssertEqual(pet.items.first?.title, "Turn Into Tamagotchi")
        XCTAssertFalse(try XCTUnwrap(pet.items.last?.submenu).items.isEmpty)
    }

    func testModernSkinsMenuContainsNeitherTextSizeNorSkinWindows() throws {
        let windowManager = WindowManager.shared
        let originalMode = windowManager.uiMode
        windowManager.uiMode = .winampModern
        defer { windowManager.uiMode = originalMode }

        let skinsMenu = ContextMenuBuilder.buildMenuBarUIMenu()
        let modernItem = try XCTUnwrap(
            skinsMenu.items.first { $0.title == PlayerUIMode.winampModern.displayName })
        let modernTitles = try XCTUnwrap(modernItem.submenu).items.map(\.title)

        XCTAssertFalse(modernTitles.contains("Text Size"),
                       "window presentation controls do not belong in skin selection")
        XCTAssertFalse(modernTitles.contains("Skin Windows"),
                       "skin-owned windows are a flat section of the Windows menu")
    }

    func testSkinOwnedWindowsFormASeparatedFlatToggleSection() throws {
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "Debug Console", action: nil, keyEquivalent: ""))

        ContextMenuBuilder.addWinampModernSkinWindowSection(
            to: menu,
            entries: [
                .init(title: "Left Speaker", isOn: true, target: .window("speaker.left")),
                .init(title: "Configurator", isOn: false, target: .window("configurator")),
                .init(title: "Video", isOn: true, isEnabled: false, target: .tab("Video")),
            ])

        XCTAssertEqual(menu.items.map(\.title),
                       ["Debug Console", "", "Left Speaker", "Configurator", "Video"])
        XCTAssertTrue(menu.items[1].isSeparatorItem,
                      "skin windows must be separated from NullPlayer-owned windows")
        XCTAssertNil(menu.items[2].submenu, "skin windows are direct rows, not another submenu")
        guard case .window("speaker.left") = menu.items[2].representedObject as? WinampModernSkinMenuEntry.Target
        else { return XCTFail("the row carries its target") }
        XCTAssertEqual(menu.items[2].state, .on)
        XCTAssertEqual(menu.items[3].state, .off)
        XCTAssertEqual(menu.items[3].action,
                       #selector(MenuActions.toggleWinampModernSkinMenuEntry(_:)))
        XCTAssertFalse(menu.items[4].isEnabled, "the last open tab cannot be closed")
    }

    func testEmptySkinWindowListDoesNotCreateAnEmptySection() {
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "Debug Console", action: nil, keyEquivalent: ""))

        ContextMenuBuilder.addWinampModernSkinWindowSection(to: menu, entries: [])

        XCTAssertEqual(menu.items.map(\.title), ["Debug Console"])
    }
}
