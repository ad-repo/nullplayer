import AppKit

// MARK: - Plexamp skins actions

/// The Skins menu's Plexamp entries; all but Get More are `SkinFileMainWindow`'s.
@MainActor
extension MenuActions {
    @objc func setPlexampMode() { PlexampSkinMainWindowController.switchToFamily() }

    @objc func selectPlexampSkin(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String else { return }
        PlexampSkinMainWindowController.chooseSkin(named: name)
    }

    /// Plexamp's light theme in place of its default dark one (the `dark` input).
    @objc func togglePlexampLightTheme() {
        let defaults = UserDefaults.standard
        defaults.set(!defaults.bool(forKey: PlexampSkinHost.lightThemeKey), forKey: PlexampSkinHost.lightThemeKey)
        // The window style is read from a frame drawn in the theme, and that frame is drawn through the skin's own
        // machine, which the live view is drawing with. Recomputing it in place would race that view, so the skin
        // is loaded afresh (off the main thread) instead of only the palette being redone.
        WindowManager.shared.plexampController?.reloadSelectedSkin()
    }

    @objc func loadPlexampSkinFromFile() { PlexampSkinMainWindowController.loadSkinFromFile() }

    /// The listener's choice of the queue beside the player (the `beside` input, skins.md § `below`).
    @objc func togglePlexampQueueBeside() {
        let defaults = UserDefaults.standard
        defaults.set(!defaults.bool(forKey: PlexampSkinHost.besideKey), forKey: PlexampSkinHost.besideKey)
    }

    /// Whether the skin's keys and dials make the sounds it has for them.
    @objc func togglePlexampSkinSounds() {
        let defaults = UserDefaults.standard
        defaults.set(!defaults.bool(forKey: PlexampSkinSounds.key), forKey: PlexampSkinSounds.key)
    }

    /// A Shape row: its `representedObject` is the shape's raw value.
    @objc func setPlexampSkinShape(_ sender: NSMenuItem) {
        guard let shape = (sender.representedObject as? String).flatMap(PlexampSkinShape.init),
              let controller = WindowManager.shared.plexampController else { return }
        controller.chooseShape(shape)
    }

    /// Turn Over, Close the Sleeve: the worn shape's other side.
    @objc func turnPlexampSkinShape() {
        WindowManager.shared.plexampController?.turnShape()
    }

    /// Reset Pieces: the Scatter's, closed ones too, back where they first lay on the worn skin.
    @objc func resetPlexampScatter() {
        WindowManager.shared.plexampController?.resetScatter()
    }

    /// Unbox the Pieces: the Scatter's, with the skin's background or without.
    @objc func togglePlexampScatterUnboxed() {
        WindowManager.shared.plexampController?.toggleScatterUnboxed()
    }

    /// Next Shape and Previous Shape: its `representedObject` is 1 or -1.
    @objc func stepPlexampSkinShape(_ sender: NSMenuItem) {
        guard let step = sender.representedObject as? Int,
              let controller = WindowManager.shared.plexampController,
              let skin = controller.wornSkinName, let worn = controller.chosenShape else { return }
        controller.chooseShape(worn.neighbour(step, for: skin))
    }

    /// Its `representedObject` is the worn skin's name.
    @objc func togglePlexampSameShape(_ sender: NSMenuItem) {
        guard let skin = sender.representedObject as? String else { return }
        PlexampSkinShape.setPerSkin(!PlexampSkinShape.isPerSkin(), wearing: skin)
    }

    /// A Skin Settings row: its `representedObject` is the setting's key and the value it sets.
    @objc func setPlexampSkinSetting(_ sender: NSMenuItem) {
        guard let pick = sender.representedObject as? [String: Double], let (key, value) = pick.first,
              let controller = WindowManager.shared.plexampController else { return }
        controller.setSkinSetting(key, to: value)
    }

    @objc func resetPlexampSkinSettings() {
        WindowManager.shared.plexampController?.resetSkinSettings()
    }

    /// The skins site, where people's skins are shared as `.plexampskin` downloads.
    @objc func getMorePlexampSkins() {
        guard let url = URL(string: "https://caldera.homes/music/skins") else { return }
        NSWorkspace.shared.open(url)
    }

    @objc func openPlexampSkinsFolder() { PlexampSkinMainWindowController.openSkinsFolder() }

    func removePlexampSkin(named name: String) { PlexampSkinMainWindowController.removeInstalledSkin(named: name) }
}
