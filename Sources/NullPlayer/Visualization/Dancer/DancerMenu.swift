import AppKit
import UniformTypeIdentifiers

/// One item of a radio menu: a value of a setting, checked when it is the current one.
struct RadioChoice<T> {
    let title: String
    let value: T
    var on = false
    var enabled = true
}

/// Runs its closure when its menu item is chosen. An item's target is weak, so the item keeps this
/// alive through `representedObject`.
private final class MenuAction: NSObject {
    let run: () -> Void

    init(_ run: @escaping () -> Void) { self.run = run }

    @objc func fire() { run() }
}

private func actionItem(_ title: String, on: Bool = false, enabled: Bool = true,
                        _ action: @escaping () -> Void) -> NSMenuItem {
    let handler = MenuAction(action)
    let item = NSMenuItem(title: title, action: enabled ? #selector(MenuAction.fire) : nil, keyEquivalent: "")
    item.target = handler
    item.representedObject = handler
    item.state = on ? .on : .off
    return item
}

private func submenuItem(_ title: String, _ submenu: NSMenu) -> NSMenuItem {
    let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
    item.submenu = submenu
    return item
}

private func radioItem<T>(_ choice: RadioChoice<T>, title: String, apply: @escaping (T) -> Void) -> NSMenuItem {
    actionItem(title, on: choice.on, enabled: choice.enabled) { apply(choice.value) }
}

private func radioItems<T>(_ choices: [RadioChoice<T>], apply: @escaping (T) -> Void) -> [NSMenuItem] {
    choices.map { radioItem($0, title: $0.title, apply: apply) }
}

/// Items grouped by their title's first word (Business, Female, Rocketbox...), each group a submenu
/// whose items drop that word; a group of one stays a plain item.
private func groupedRadioItems<T>(_ choices: [RadioChoice<T>], apply: @escaping (T) -> Void) -> [NSMenuItem] {
    let groups = Dictionary(grouping: choices) { String($0.title.split(separator: " ").first ?? "") }
    return groups.keys.sorted().map { group in
        let members = groups[group] ?? []
        guard members.count > 1 else { return radioItem(members[0], title: members[0].title, apply: apply) }
        let submenu = NSMenu()
        for member in members {
            let rest = member.title.split(separator: " ").dropFirst().joined(separator: " ")
            submenu.addItem(radioItem(member, title: rest.isEmpty ? member.title : rest, apply: apply))
        }
        let groupItem = submenuItem(group, submenu)
        groupItem.state = members.contains { $0.on } ? .mixed : .off
        return groupItem
    }
}

/// The Dancer submenu and the D keys (skills/dancer), on the main thread. Each choice writes its
/// setting to UserDefaults; the render thread applies it (`DancerSession.advance`).
extension DancerSession {
    /// The Dancer submenu of the shared visualization menu (`VisualizationContextMenu`).
    func menuItem() -> NSMenuItem {
        let menu = NSMenu()
        menu.addItem(actionItem("Show Dancer", on: isEnabled) {
            UserDefaults.standard.set(!self.isEnabled, forKey: Self.enabledKey)
        })
        menu.addItem(actionItem("Blend into Visualization", on: isBlended) {
            UserDefaults.standard.set(self.isBlended, forKey: Self.solidKey)
        })
        menu.addItem(.separator())
        menu.addItem(submenuItem("Character", characterMenu()))

        let chosenStyle = UserDefaults.standard.string(forKey: Self.styleKey) ?? ""
        let styles = [("", "Auto")] + self.styles()
        let styleChoices = styles.map { RadioChoice(title: $0.1, value: $0.0, on: $0.0 == chosenStyle) }
        menu.addItem(submenuItem("Style", radioMenu(styleChoices) { self.setStyle($0) }))

        let classic = UserDefaults.standard.bool(forKey: Self.classicKey)
        let modeChoices = [RadioChoice(title: "Flow", value: false, on: !classic),
                           RadioChoice(title: "Classic", value: true, on: classic)]
        menu.addItem(submenuItem("Dance Mode", radioMenu(modeChoices) {
            UserDefaults.standard.set($0, forKey: Self.classicKey)
        }))

        let paintChoices = Self.paints.map { RadioChoice(title: $0.title, value: $0.id, on: $0.id == Self.chosenPaint) }
        menu.addItem(submenuItem("Color", radioMenu(paintChoices) {
            UserDefaults.standard.set($0, forKey: Self.paintKey)
        }))
        return submenuItem("Dancer", menu)
    }

    private func radioMenu<T>(_ choices: [RadioChoice<T>], apply: @escaping (T) -> Void) -> NSMenu {
        let menu = NSMenu()
        radioItems(choices, apply: apply).forEach(menu.addItem)
        return menu
    }

    /// The Character submenu: every character, then Add Character... and the Rocketbox avatars to fetch.
    private func characterMenu() -> NSMenu {
        let chosen = Self.chosenCharacter
        let menu = NSMenu()
        let characters = DancerCharacters.all().map {
            RadioChoice(title: $0.label, value: $0.folder,
                        on: $0.folder.caseInsensitiveCompare(chosen) == .orderedSame)
        }
        groupedRadioItems(characters) { self.select($0) }.forEach(menu.addItem)
        menu.addItem(.separator())
        menu.addItem(actionItem("Add Character…") { self.addCharacter() })
        let avatars = DancerCharacters.rocketboxAvatars.map { path -> RadioChoice<String> in
            let busy = downloading.contains(path)
            return RadioChoice(
                title: DancerCharacters.label((path as NSString).lastPathComponent) + (busy ? " (downloading…)" : ""),
                value: path, on: DancerCharacters.directory(of: DancerCharacters.rocketboxFolder(path)) != nil,
                enabled: !busy)
        }
        let rocketbox = NSMenu()
        groupedRadioItems(avatars) { self.downloadRocketbox($0) }.forEach(rocketbox.addItem)
        menu.addItem(submenuItem("Rocketbox Characters", rocketbox))
        return menu
    }

    func setStyle(_ id: String) {
        UserDefaults.standard.set(id, forKey: Self.styleKey)
    }

    /// Chooses a character; the render thread switches to it (`advance`).
    func select(_ folder: String) {
        guard folder != Self.chosenCharacter else { return }
        UserDefaults.standard.set(folder, forKey: Self.characterKey)
    }

    /// Converts a model the person picks into a character of theirs, and dances it.
    private func addCharacter() {
        let panel = NSOpenPanel()
        panel.message = "Choose a rigged character (.fbx or .glb), such as a Mixamo download"
        panel.allowedContentTypes = ["fbx", "glb"].compactMap { UTType(filenameExtension: $0) }
        guard panel.runModal() == .OK, let file = panel.url else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try DancerCharacters.add(file) }
            DispatchQueue.main.async {
                switch result {
                case .success(let added):
                    self.select(added.folder)
                    if let warning = added.warning { Self.alert("Dancer: \(file.lastPathComponent) was added, but \(warning)") }
                case .failure(let error):
                    Self.alert("Dancer: \(file.lastPathComponent) could not be added: \(error.localizedDescription)")
                }
            }
        }
    }

    /// Dances a Rocketbox avatar, fetching and converting it first when it is not yet here.
    private func downloadRocketbox(_ path: String) {
        let folder = DancerCharacters.rocketboxFolder(path)
        if DancerCharacters.directory(of: folder) != nil { select(folder); return }
        downloading.insert(path)
        Task { @MainActor in
            defer { self.downloading.remove(path) }
            do {
                self.select(try await DancerCharacters.downloadRocketbox(path))
            } catch {
                Self.alert("Dancer: \((path as NSString).lastPathComponent) could not be downloaded: \(error.localizedDescription)")
            }
        }
    }

    static func alert(_ text: String) {
        let alert = NSAlert()
        alert.messageText = text
        alert.runModal()
    }

    // MARK: - Keys

    /// D / ⇧D in the visualization views that ask it first (`ProjectMView`, `ModernProjectMView`,
    /// `WinampModernVisualizationSurfaceView`): the next or previous dance Style (Auto first,
    /// wrapping), its name flashed over `view`. False when the dancer is hidden or the key is another,
    /// so the view's own keys still run. Keys are matched by key code, as the visualization keys are.
    func handleKey(_ event: NSEvent, in view: NSView) -> Bool {
        guard isEnabled, event.keyCode == 2,  // D
              event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return false }
        let all = [("", "Auto")] + styles()
        let current = UserDefaults.standard.string(forKey: Self.styleKey) ?? ""
        let id = all.map(\.0).stepping(from: current, by: event.modifierFlags.contains(.shift) ? -1 : 1)
        setStyle(id)
        Self.flash("Dance: " + (all.first { $0.0 == id }?.1 ?? id), over: view)
        return true
    }

    private static let flashID = NSUserInterfaceItemIdentifier("DancerStyleFlash")

    /// The style's name in the view's lower-left corner for a moment; a newer one replaces it.
    private static func flash(_ text: String, over view: NSView) {
        view.subviews.first { $0.identifier == flashID }?.removeFromSuperview()
        let label = NSTextField(labelWithString: " \(text) ")
        label.identifier = flashID
        label.font = .boldSystemFont(ofSize: 13)
        label.textColor = .white
        label.drawsBackground = true
        label.backgroundColor = NSColor.black.withAlphaComponent(0.6)
        label.sizeToFit()
        label.setFrameOrigin(NSPoint(x: 8, y: 8))
        view.addSubview(label)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak label] in label?.removeFromSuperview() }
    }
}
