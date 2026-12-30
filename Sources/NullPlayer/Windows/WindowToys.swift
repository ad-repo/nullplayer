import AppKit

/// **Window Toys ▸**: what the windows can turn into (`WindowStandIn`). One is on at a time, and is ticked.
enum WindowToys {
    static let title = "Window Toys"

    /// For the Windows menu and the player's right-click menu.
    static func menuItem() -> NSMenuItem {
        let toys = NSMenu()
        toys.items = [MarbleMode.shared.menuItem(), MarbleMode.balloons.menuItem(), TamagotchiMode.menuItem()]
        let item = submenuItem(title, toys)
        item.state = toys.items.contains { $0.state == .on } ? .on : .off
        return item
    }

    /// The right-click menu of a toy on the screen: what its row in the menu opens, with the player's own menu one level down.
    static func contextMenu(for toy: NSMenuItem) -> NSMenu {
        let menu = toy.submenu ?? NSMenu()
        toy.submenu = nil
        menu.addItem(.separator())
        menu.addItem(submenuItem("NullPlayer", ContextMenuBuilder.buildMenu()))
        return menu
    }
}
