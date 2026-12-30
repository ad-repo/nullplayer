import AppKit

extension MarbleMode {
    /// **Marble Mode ▸**, for the Windows menu and the player's right-click menu.
    static func menuItem() -> NSMenuItem {
        let mode = shared
        let menu = NSMenu()
        menu.autoenablesItems = false

        let drop = ClosureMenuItem(title: mode.isActive ? "Bring Windows Back" : "Drop Marbles Now") {
            mode.isActive ? WindowStandIn.current?.restore() : mode.drop()
        }
        drop.keyEquivalent = "m"
        drop.keyEquivalentModifierMask = [.command, .shift]
        drop.isEnabled = mode.isActive || WindowStandIn.canBegin
        menu.addItem(drop)
        menu.addItem(.separator())

        let idle = NSMenu()
        idle.autoenablesItems = false
        let now = ClosureMenuItem(title: "Now") { mode.drop() }
        now.isEnabled = !mode.isActive && drop.isEnabled
        idle.addItem(now)
        for minutes in [0] + idleChoices {
            let title = minutes == 0 ? "Off" : minutes == 1 ? "After 1 Minute" : "After \(minutes) Minutes"
            let item = ClosureMenuItem(title: title) { mode.idleMinutes = minutes }
            item.state = mode.idleMinutes == minutes ? .on : .off
            idle.addItem(item)
        }
        menu.addItem(submenuItem("When Idle", idle))

        let styles = NSMenu()
        for style in MarbleStyle.allCases {
            let item = ClosureMenuItem(title: style.title) { mode.style = style }
            item.state = mode.style == style ? .on : .off
            styles.addItem(item)
        }
        menu.addItem(submenuItem("Marble Style", styles))

        let sizes = NSMenu()
        for size in MarbleSize.allCases {
            let item = ClosureMenuItem(title: size.title) { mode.size = size }
            item.state = mode.size == size ? .on : .off
            sizes.addItem(item)
        }
        menu.addItem(submenuItem("Marble Size", sizes))
        if MarbleTilt.isAvailable {
            let tilt = ClosureMenuItem(title: "Tilt With This Mac") { mode.followsTilt.toggle() }
            tilt.state = mode.followsTilt ? .on : .off
            menu.addItem(tilt)
        }
        return submenuItem("Marble Mode", menu)
    }
}
