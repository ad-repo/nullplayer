import AppKit

/// ProjectM's own items in the shared menu (`VisualizationContextMenu.addProjectMItems`): its default
/// preset, ratings, favorites and the user's .milk folder. They target the engine view, like every
/// engine's presets, so no host repeats them.
///
/// The folder: no disk access here runs on the main thread: counting a folder, saving its bookmark and
/// resolving it go to a background queue, and the rescan is `ProjectMWrapper.reloadPresets`.
/// A change reaches every view running ProjectM (the Visualizations window, a skin's window, the
/// Viz Cube's faces) through `ProjectMWrapper.presetFoldersDidChangeNotification`.
extension VisualizationGLView {

    // MARK: - Default, ratings and favorites

    /// The playing ProjectM preset as the ratings store keys it.
    private var currentProjectMPreset: (name: String, path: String)? {
        guard isProjectMAvailable else { return nil }
        let path = presetPath(at: projectMPresetIndex)
        return path.isEmpty ? nil : (currentPresetName, path)
    }

    @objc func setCurrentPresetAsDefaultMenuAction(_ sender: NSMenuItem) { setCurrentPresetAsDefault() }

    @objc func setCurrentPresetRatingMenuAction(_ sender: NSMenuItem) {
        guard let preset = currentProjectMPreset else { return }
        ProjectMPresetRatingsStore.shared.setRating(min(5, max(0, sender.tag)),
                                                    forPresetPath: preset.path, presetName: preset.name)
    }

    @objc func toggleCurrentPresetFavoriteMenuAction(_ sender: NSMenuItem) {
        guard let preset = currentProjectMPreset else { return }
        let store = ProjectMPresetRatingsStore.shared
        store.setFavorite(!store.isFavorite(forPresetPath: preset.path),
                          forPresetPath: preset.path, presetName: preset.name)
    }

    /// Through the preset seam, so the host hears it (`enginePresetDidChange`): the windows close
    /// their rating overlay, a skin's slot updates its selection.
    @objc func selectFavoritePresetMenuAction(_ sender: NSMenuItem) {
        guard let path = sender.representedObject as? String else { return }
        let wanted = (path as NSString).standardizingPath
        guard let index = (0..<projectMPresetCount).first(where: {
            (presetPath(at: $0) as NSString).standardizingPath == wanted
        }) else { return }
        selectEnginePreset(at: index)
    }

    // MARK: - The user's preset folder

    func observeProjectMPresetFolders() {
        NotificationCenter.default.addObserver(self, selector: #selector(projectMPresetFoldersDidChange(_:)),
                                               name: ProjectMWrapper.presetFoldersDidChangeNotification, object: nil)
    }

    @objc private func projectMPresetFoldersDidChange(_ note: Notification) {
        guard note.object as AnyObject? !== self else { return }  // the poster rescans itself
        reloadPresets()
    }

    /// Rescans this view now, with `completion` on its result, and every other ProjectM view.
    private func reloadEveryProjectMView(completion: (@MainActor (ProjectMPresetScan) -> Void)? = nil) {
        NotificationCenter.default.post(name: ProjectMWrapper.presetFoldersDidChangeNotification, object: self)
        reloadPresets(completion: completion)
    }

    @objc func chooseProjectMPresetFolder(_ sender: NSMenuItem) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.title = "Select Visualizations Folder"
        panel.message = "Choose a folder containing .milk preset files"
        panel.prompt = "Add Folder"

        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            DispatchQueue.global(qos: .userInitiated).async {
                let milkCount = ProjectMPresetScan.milkFiles(in: url.path).count
                if milkCount > 0 { ProjectMWrapper.customPresetsFolder.set(url) }  // writes a bookmark
                DispatchQueue.main.async { self?.adoptProjectMPresetFolder(url, milkCount: milkCount) }
            }
        }
    }

    private func adoptProjectMPresetFolder(_ url: URL, milkCount: Int) {
        guard milkCount > 0 else {
            let alert = NSAlert()
            alert.messageText = "No Presets Found"
            alert.informativeText = "The selected folder doesn't contain any .milk preset files. Please choose a folder with projectM presets."
            alert.alertStyle = .warning
            alert.runModal()
            return
        }
        reloadEveryProjectMView()
        NSLog("VisualizationGLView: Added custom ProjectM presets folder: %@", url.path)

        let alert = NSAlert()
        alert.messageText = "Presets Added"
        alert.informativeText = "Found \(milkCount) preset files in the selected folder. Presets are being reloaded."
        alert.alertStyle = .informational
        alert.runModal()
    }

    @objc func showProjectMPresetFolder(_ sender: NSMenuItem) {
        DispatchQueue.global(qos: .userInitiated).async {
            guard let path = ProjectMWrapper.customPresetsFolder.path else { return }  // resolves the bookmark
            DispatchQueue.main.async { NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: path) }
        }
    }

    @objc func removeProjectMPresetFolder(_ sender: NSMenuItem) {
        guard ProjectMWrapper.customPresetsFolder.isSet else { return }

        let alert = NSAlert()
        alert.messageText = "Remove Custom Presets Folder?"
        alert.informativeText = "This will remove the custom presets folder from NullPlayer. The folder and its files will not be deleted from disk.\n\nOnly bundled presets will be available after this."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Remove")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        ProjectMWrapper.customPresetsFolder.set(nil)  // defaults only: no bookmark to make
        reloadEveryProjectMView()
        NSLog("VisualizationGLView: Removed custom ProjectM presets folder")
    }

    @objc func rescanProjectMPresets(_ sender: NSMenuItem) {
        reloadEveryProjectMView { scan in
            let alert = NSAlert()
            alert.messageText = "Presets Rescanned"
            alert.informativeText = scan.customPath == nil
                ? "Found \(scan.presets.count) bundled presets"
                : "Found \(scan.presets.count) presets (\(scan.bundledCount) bundled, \(scan.customCount) custom)"
            alert.alertStyle = .informational
            alert.runModal()
            NSLog("VisualizationGLView: Rescanned ProjectM presets - %d total", scan.presets.count)
        }
    }
}
