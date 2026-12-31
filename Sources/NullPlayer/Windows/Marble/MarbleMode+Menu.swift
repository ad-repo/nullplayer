import AppKit

extension MarbleMode {
    /// **Marble Mode ▸** or **Balloon Mode ▸**, for **Window Toys ▸** in the Windows menu and the player's right-click menu.
    func menuItem() -> NSMenuItem {
        let item = submenuItem("\(kind.title) Mode", rowsMenu())
        item.state = isActive ? .on : .off
        return item
    }

    /// The rows of that submenu, which the right-click menu of a marble or balloon shows too.
    func rowsMenu() -> NSMenu {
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
        if kind == .marble {
            let next = ClosureMenuItem(title: "Next Game") { mode.play(MarbleGameKind.after(mode.game)) }
            next.keyEquivalent = "g"
            next.keyEquivalentModifierMask = [.command, .shift]
            // Not greyed out without marbles: the key is looked up in the menu as last built, which may be from before they dropped.
            next.isEnabled = drop.isEnabled
            menu.addItem(next)
            let games = submenuItem("Game", radioMenu([nil] + MarbleGameKind.allCases, current: mode.game, title: { $0?.title ?? "Off" }) { mode.play($0) })
            games.isEnabled = drop.isEnabled
            menu.addItem(games)
        }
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

        menu.addItem(submenuItem("\(kind.title) Style", radioMenu(kind.styles, current: style, title: { $0.title }) { mode.style = $0 }))
        menu.addItem(submenuItem("\(kind.title) Size", radioMenu(MarbleSize.allCases, current: size, title: { $0.title }) { mode.size = $0 }))
        if kind.physics.rises {
            menu.addItem(submenuItem("Inflation", radioMenu(BalloonInflation.allCases, current: inflation, title: { $0.title }) { mode.inflation = $0 }))
            menu.addItem(submenuItem("Helium Lift", radioMenu(BalloonLift.allCases, current: lift, title: { $0.title }) { mode.lift = $0 }))
        }
        if MarbleTilt.isAvailable {
            let tilt = ClosureMenuItem(title: kind.motionTitle) { mode.followsTilt.toggle() }
            tilt.state = mode.followsTilt ? .on : .off
            menu.addItem(tilt)
        }
        return menu
    }
}

/// A submenu with a row for each value, the one that is `current` ticked; choosing a row calls `choose` with its value.
private func radioMenu<T: Equatable>(_ values: [T], current: T, title: (T) -> String, choose: @escaping (T) -> Void) -> NSMenu {
    let menu = NSMenu()
    for value in values {
        let item = ClosureMenuItem(title: title(value)) { choose(value) }
        item.state = value == current ? .on : .off
        menu.addItem(item)
    }
    return menu
}
