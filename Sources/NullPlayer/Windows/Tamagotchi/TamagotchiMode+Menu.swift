import AppKit
import UniformTypeIdentifiers

extension TamagotchiMode {
    /// **Tamagotchi Mode ▸**, for **Window Toys ▸** in the Windows menu and the player's right-click menu.
    static func menuItem() -> NSMenuItem {
        let item = submenuItem(title, rowsMenu())
        item.state = shared.isActive ? .on : .off
        return item
    }

    /// The rows of that submenu, which the pet's right-click menu shows too.
    static func rowsMenu() -> NSMenu {
        let mode = shared, keeper = PetKeeper.shared
        let menu = NSMenu()
        menu.autoenablesItems = false

        let turn = ClosureMenuItem(title: mode.isActive ? "Bring Windows Back" : "Turn Into Tamagotchi") {
            mode.isActive ? WindowStandIn.current?.restore() : mode.enter()
        }
        turn.keyEquivalent = "t"
        turn.keyEquivalentModifierMask = [.command, .shift]
        turn.isEnabled = mode.isActive || WindowStandIn.canBegin
        menu.addItem(turn)

        if let life = keeper.life {
            menu.addItem(.separator())
            let about = NSMenuItem(title: summary(life), action: nil, keyEquivalent: "")
            about.isEnabled = false
            menu.addItem(about)
            if life.stage() == .dead {
                menu.addItem(ClosureMenuItem(title: "Start a New Egg") { keeper.newEgg() })
            } else {
                menu.addItem(ClosureMenuItem(title: "Rename…") { mode.rename(life.name) })
                let sitter = ClosureMenuItem(title: "Pet Sitter (Stops Time)") { keeper.setSitter(!life.hasSitter) }
                sitter.state = life.hasSitter ? .on : .off
                sitter.isEnabled = life.hasSitter || keeper.sitterCanStart
                menu.addItem(sitter)
            }
        }
        menu.addItem(.separator())
        menu.addItem(submenuItem("Pet", mode.petMenu()))
        let sizes = NSMenu()
        for size in PetEggSize.allCases {
            let item = ClosureMenuItem(title: size.title) { mode.size = size }
            item.state = mode.size == size ? .on : .off
            sizes.addItem(item)
        }
        menu.addItem(submenuItem("Egg Size", sizes))
        let lcd = ClosureMenuItem(title: "LCD Look") { mode.isLCD.toggle() }
        lcd.state = mode.isLCD ? .on : .off
        menu.addItem(lcd)
        return menu
    }

    private static func summary(_ life: PetLife) -> String {
        switch life.stage() {
        case .egg: "\(life.name): an egg. Play something to hatch it"
        case .dead: "\(life.name) died, aged \(PetScreen.days(life.age))"
        default: "\(life.name): \(life.stage().rawValue), \(PetScreen.days(life.age)) old\(life.isSick() ? ", sick" : life.isHungry() ? ", hungry" : "")"
        }
    }

    private func petMenu() -> NSMenu {
        let menu = NSMenu()
        let added = PetPack.added()
        let chosen = added.contains { $0.folder == pet } ? pet : nil
        let titles = PetPack.menuTitles(added)
        let choices = [(folder: String?.none, title: "NullPlayer’s Own")] + zip(added, titles).map { (folder: Optional($0.0.folder), title: $0.1) }
        for choice in choices {
            let item = ClosureMenuItem(title: choice.title) { self.pet = choice.folder }
            item.state = choice.folder == chosen ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem(title: "Add Pet…") { self.addPet() })
        if !added.isEmpty {
            menu.addItem(ClosureMenuItem(title: "Show Pets in Finder") { NSWorkspace.shared.open(PetPack.userDirectory) })
        }
        return menu
    }

    private func addPet() {
        let panel = NSOpenPanel()
        panel.message = "Choose a pet in the Codex pet format: a folder or a .zip with a pet.json and a sprite sheet"
        panel.canChooseDirectories = true
        panel.allowedContentTypes = [.zip]
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let source = panel.url else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try PetPack.add(source) }
            DispatchQueue.main.async {
                switch result {
                case .success(let folders): self.pet = folders.first
                case .failure(let error):
                    let alert = NSAlert()
                    alert.messageText = "“\(source.lastPathComponent)” could not be added"
                    alert.informativeText = error.localizedDescription.prefix(1).uppercased() + error.localizedDescription.dropFirst() + "."
                    alert.runModal()
                }
            }
        }
    }

    private func rename(_ name: String) {
        let alert = NSAlert()
        alert.messageText = "Rename your pet"
        let field = NSTextField(string: name)
        field.frame = NSRect(x: 0, y: 0, width: 220, height: 24)
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        alert.addButton(withTitle: "Rename")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let new = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if !new.isEmpty { PetKeeper.shared.rename(String(new.prefix(16))) }
    }
}
