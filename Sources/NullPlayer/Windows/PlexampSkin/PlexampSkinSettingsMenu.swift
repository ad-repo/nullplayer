import AppKit

/// The Skin Settings submenu of Skins › Plexamp: the worn skin's `settings` (skins.md § `settings`).
enum PlexampSkinSettingsMenu {
    /// Skin Settings: the worn skin's `settings` (skins.md § `settings`), grouped as it groups them — a
    /// bool a checkmark, an enum or a number with a range its values to pick, a row whose `dependsOn`
    /// doesn't hold greyed (or hidden) — then Reset to Defaults. Nil when the skin declares none.
    static func item() -> NSMenuItem? {
        guard let controller = WindowManager.shared.mainWindowController as? PlexampSkinMainWindowController else { return nil }
        let settings = controller.skinSettings
        guard !settings.isEmpty else { return nil }
        let values = controller.skinSettingValues
        let menu = NSMenu()
        // Rows whose `dependsOn` doesn't hold are greyed by hand, not by the target answering.
        menu.autoenablesItems = false
        var group: String?
        for s in settings {
            let met = s.isMet(values)
            if !met, s.dependsOn?.hides == true { continue }
            if s.group != group, let g = s.group {
                if menu.numberOfItems > 0 { menu.addItem(.separator()) }
                let header = NSMenuItem(title: g, action: nil, keyEquivalent: "")
                header.isEnabled = false
                menu.addItem(header)
            }
            group = s.group
            let value = values[s.key] ?? s.initial
            func pick(_ title: String, _ v: Double) -> NSMenuItem {
                let item = ContextMenuBuilder.skinMenuItem(title, #selector(MenuActions.setPlexampSkinSetting(_:)),
                                                           representedObject: [s.key: v] as NSDictionary, isOn: abs(value - v) < 1e-9)
                item.isEnabled = met
                item.toolTip = s.description
                return item
            }
            let choices: [(String, Double)]
            switch s.type {
            case .bool:
                let item = pick(s.label, value > 0.5 ? 0 : 1)
                item.state = value > 0.5 ? .on : .off
                menu.addItem(item)
                continue
            case .enumeration: choices = s.options.map { ($0.label, $0.value) }
            case .int, .number: choices = s.steps.map { (PlexampValue.format($0), $0) }
            }
            let sub = NSMenu()
            sub.autoenablesItems = false
            for (title, v) in choices { sub.addItem(pick(title, v)) }
            let parent = NSMenuItem(title: s.label, action: nil, keyEquivalent: "")
            parent.submenu = sub
            parent.isEnabled = met
            menu.addItem(parent)
        }
        menu.addItem(.separator())
        menu.addItem(ContextMenuBuilder.skinMenuItem("Reset to Defaults", #selector(MenuActions.resetPlexampSkinSettings)))
        let item = NSMenuItem(title: "Skin Settings", action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }
}
