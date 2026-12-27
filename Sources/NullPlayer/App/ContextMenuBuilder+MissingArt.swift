import AppKit

extension ContextMenuBuilder {
    /// **Libraries ▸ Missing Album Art**: what the library's art views draw for an item with no art.
    static func buildMissingArtMenuItem() -> NSMenuItem {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let isCustom = MainActor.assumeIsolated { MissingArtPlaceholder.isCustom }
        for (title, action, isOn) in [
            ("Default CD", #selector(MenuActions.useDefaultMissingArt), !isCustom),
            ("Choose Image...", #selector(MenuActions.chooseMissingArtImage), isCustom),
        ] {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = MenuActions.shared
            item.state = isOn ? .on : .off
            menu.addItem(item)
        }
        let item = NSMenuItem(title: "Missing Album Art", action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }
}
