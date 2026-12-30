import AppKit

extension MarbleMode {
    /// **Marble Mode ▸** or **Balloon Mode ▸**, for **Window Toys ▸** in the Windows menu and the player's right-click menu.
    func menuItem() -> NSMenuItem {
        let mode = self
        let menu = NSMenu()
        menu.autoenablesItems = false

        let drop = ClosureMenuItem(title: mode.isActive ? "Bring Windows Back" : kind.dropTitle) {
            mode.isActive ? WindowStandIn.current?.restore() : mode.drop()
        }
        drop.keyEquivalent = kind.key
        drop.keyEquivalentModifierMask = [.command, .shift]
        drop.isEnabled = mode.isActive || WindowStandIn.canBegin
        menu.addItem(drop)
        menu.addItem(.separator())

        let idle = NSMenu()
        idle.autoenablesItems = false
        let now = ClosureMenuItem(title: "Now") { mode.drop() }
        now.isEnabled = !mode.isActive && drop.isEnabled
        idle.addItem(now)
        for minutes in [0] + Self.idleChoices {
            let title = minutes == 0 ? "Off" : minutes == 1 ? "After 1 Minute" : "After \(minutes) Minutes"
            let item = ClosureMenuItem(title: title) { mode.idleMinutes = minutes }
            item.state = mode.idleMinutes == minutes ? .on : .off
            idle.addItem(item)
        }
        menu.addItem(submenuItem("When Idle", idle))

        if kind.styles.count > 1 {
            let styles = NSMenu()
            for style in kind.styles {
                let item = ClosureMenuItem(title: style.title) { mode.style = style }
                item.state = mode.style == style ? .on : .off
                styles.addItem(item)
            }
            menu.addItem(submenuItem("\(kind.title) Style", styles))
        }

        let sizes = NSMenu()
        for size in MarbleSize.allCases {
            let item = ClosureMenuItem(title: size.title) { mode.size = size }
            item.state = mode.size == size ? .on : .off
            sizes.addItem(item)
        }
        menu.addItem(submenuItem("\(kind.title) Size", sizes))
        if kind.physics.floats {
            let levels = NSMenu()
            for level in BalloonInflation.allCases {
                let item = ClosureMenuItem(title: level.title) { mode.inflation = level }
                item.state = mode.inflation == level ? .on : .off
                levels.addItem(item)
            }
            menu.addItem(submenuItem("Inflation", levels))
            let lifts = NSMenu()
            for lift in BalloonLift.allCases {
                let item = ClosureMenuItem(title: lift.title) { mode.lift = lift }
                item.state = mode.lift == lift ? .on : .off
                lifts.addItem(item)
            }
            menu.addItem(submenuItem("Helium Lift", lifts))
        }
        if MarbleTilt.isAvailable {
            let tilt = ClosureMenuItem(title: kind.motionTitle) { mode.followsTilt.toggle() }
            tilt.state = mode.followsTilt ? .on : .off
            menu.addItem(tilt)
        }
        let item = submenuItem("\(kind.title) Mode", menu)
        item.state = mode.isActive ? .on : .off
        return item
    }
}
