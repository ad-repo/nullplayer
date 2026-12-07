import AppKit

/// ProjectM's default, ratings and favorites in the shared menu (`VisualizationContextMenu.addProjectMItems`).
/// They target the engine view, like every engine's presets, so no host repeats them. The preset
/// folder's items are ProjectM's engine-only items (`ProjectMPresetLibrary+Menu.swift`).
extension VisualizationGLView {

    /// The playing ProjectM preset as the ratings store keys it; the windows' rating overlay uses it too.
    var currentProjectMPreset: (name: String, path: String)? {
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
}
