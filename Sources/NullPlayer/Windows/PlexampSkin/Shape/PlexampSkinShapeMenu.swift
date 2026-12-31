import AppKit

/// Shape, in the player's own menu, the Windows menu and Skins › Plexamp: how the skins' windows are shaped, all alike or each its own way.
enum PlexampSkinShapeMenu {
    static func item() -> NSMenuItem? {
        guard let menu = menu() else { return nil }
        let item = NSMenuItem(title: "Shape", action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }

    /// Nil while no skin is worn, and where Boxed is the only shape there is.
    static func menu() -> NSMenu? {
        guard let controller = WindowManager.shared.plexampController,
              let skin = controller.wornSkinName, let chosen = controller.chosenShape else { return nil }
        let menu = NSMenu()
        for shape in PlexampSkinShape.allCases {
            // With no action it is greyed out.
            menu.addItem(ContextMenuBuilder.skinMenuItem(shape.title, shape.suits(skin) ? #selector(MenuActions.setPlexampSkinShape(_:)) : nil,
                                                         representedObject: shape.rawValue, isOn: shape == chosen))
        }
        menu.addItem(.separator())
        if let title = controller.shapeTurnTitle {
            menu.addItem(ContextMenuBuilder.skinMenuItem(title, #selector(MenuActions.turnPlexampSkinShape)))
            menu.addItem(.separator())
        }
        if controller.isScattered {
            menu.addItem(ContextMenuBuilder.skinMenuItem("Reset Pieces", #selector(MenuActions.resetPlexampScatter)))
            if let isOn = controller.scattersUnboxed {
                menu.addItem(ContextMenuBuilder.skinMenuItem("Unbox the Pieces", #selector(MenuActions.togglePlexampScatterUnboxed), isOn: isOn))
            }
            menu.addItem(.separator())
        }
        // Next Skin's keys with ⌥.
        for (title, step, key) in [("Next Shape", 1, "]"), ("Previous Shape", -1, "[")] {
            let item = ContextMenuBuilder.skinMenuItem(title, #selector(MenuActions.stepPlexampSkinShape(_:)), representedObject: step)
            item.keyEquivalent = key
            item.keyEquivalentModifierMask = [.command, .option]
            menu.addItem(item)
        }
        menu.addItem(.separator())
        menu.addItem(ContextMenuBuilder.skinMenuItem("Same Shape for All Skins", #selector(MenuActions.togglePlexampSameShape),
                                                     representedObject: skin, isOn: !PlexampSkinShape.isPerSkin()))
        return menu
    }
}
