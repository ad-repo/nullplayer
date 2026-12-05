import AppKit

/// ProjectM's engine-only items in the shared menu (`VisualizationContextMenu`), below its default,
/// ratings and favorites: the user's presets folder. They target the library, which owns the preset
/// list, so no host or view repeats them. No disk access here runs on the main thread.
extension ProjectMWrapper {
    func addMenuItems(to menu: NSMenu) {
        ProjectMPresetLibrary.shared.addPresetItems(to: menu)
    }
}

extension ProjectMPresetLibrary {
    /// Like each skin family's Open Skins Folder...: users add presets by dropping them in the folder.
    func addPresetItems(to menu: NSMenu) {
        menu.addItem(item("Open Presets Folder...", #selector(openPresetsFolder(_:))))
        menu.addItem(item("Rescan Presets", #selector(rescanPresets(_:))))
    }

    private func item(_ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    /// Makes the folder if it isn't there yet, off main, then opens it in Finder.
    @objc private func openPresetsFolder(_ sender: NSMenuItem) {
        let folder = ProjectMWrapper.userPresetsFolder
        DispatchQueue.global(qos: .userInitiated).async {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            DispatchQueue.main.async { NSWorkspace.shared.open(folder) }
        }
    }

    @objc private func rescanPresets(_ sender: NSMenuItem) {
        rescan { scan in
            let alert = NSAlert()
            alert.messageText = "Presets Rescanned"
            alert.informativeText = "Found \(scan.presets.count) presets (\(scan.bundledCount) bundled, \(scan.userCount) yours)"
            alert.alertStyle = .informational
            alert.runModal()
            NSLog("ProjectMPresetLibrary: Rescanned presets - %d total", scan.presets.count)
        }
    }
}
