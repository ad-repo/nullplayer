import AppKit
import UniformTypeIdentifiers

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

extension MenuActions {
    @objc func useDefaultMissingArt() {
        Task { @MainActor in
            guard await MissingArtPlaceholder.set(nil) else {
                return LibraryBrowserActions.warn("Couldn't Restore the Default CD", "Your image could not be deleted.")
            }
        }
    }

    @objc func chooseMissingArtImage() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.image]
        panel.message = "Select an image to show for missing album art"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { @MainActor in
            let data = await Task.detached { try? Data(contentsOf: url) }.value
            guard let data, await MissingArtPlaceholder.set(data) else {
                return LibraryBrowserActions.warn(
                    "Couldn't Set the Missing Album Art Image",
                    "\(url.lastPathComponent) is not an image NullPlayer can read, or could not be saved.")
            }
        }
    }
}
