import AppKit

extension ContextMenuBuilder {
    /// Playback ▸ **Effects ▸**: every option that processes the playing signal, in every skin
    /// family. Options that shape track changes (gapless, fades) or are not processing stay in the
    /// Playback menu. While casting it still opens: EQ Profiles' cleanups and Volume Normalization
    /// work then; the rows that process local audio grey out.
    static func buildEffectsMenuItem() -> NSMenuItem {
        submenuItem("Effects", buildEffectsMenu())
    }

    /// The Effects menu's rows, for a menu item or a popup of its own.
    static func buildEffectsMenu() -> NSMenu {
        let engine = WindowManager.shared.audioEngine
        let casting = engine.isAnyCastingActive
        let menu = NSMenu()
        menu.autoenablesItems = false
        func local(_ item: NSMenuItem) -> NSMenuItem { greyedWhileCasting(item) }

        MainActor.assumeIsolated { menu.addItem(EQProfileMenu.playbackOptionsItem(castingActive: casting)) }
        menu.addItem(local(submenuItem("SRS", buildSRSMenu())))
        menu.addItem(local(submenuItem("Reference Tuning", buildReferenceTuningMenu())))
        menu.addItem(local(submenuItem("Playback Speed", buildPlaybackSpeedMenu())))
        let normalize = NSMenuItem(title: "Volume Normalization", action: #selector(MenuActions.toggleVolumeNormalization), keyEquivalent: "")
        normalize.target = MenuActions.shared
        normalize.state = engine.volumeNormalizationEnabled ? .on : .off
        menu.addItem(normalize)
        menu.addItem(.separator())
        menu.addItem(local(buildDSPItem(engine.soundEffectsController)))

        return menu
    }

    /// Effects ▸ **DSP ▸**: the four sound effects, each opening its window, and Sound Effects Off;
    /// ticked while any is on.
    private static func buildDSPItem(_ effects: SoundEffectsController) -> NSMenuItem {
        let menu = NSMenu()
        menu.autoenablesItems = false
        for effect in SoundEffect.allCases {
            menu.addItem(soundEffectItem(effect, effects))
        }
        menu.addItem(.separator())
        let anyOn = !effects.settings.on.isEmpty
        let off = ClosureMenuItem(title: "Sound Effects Off") { effects.allOff() }
        off.isEnabled = anyOn
        menu.addItem(off)

        let root = submenuItem("DSP", menu)
        root.state = anyOn ? .on : .off
        return root
    }

    /// Greyed out with its reason while casting: the one rule for the Effects menu's local-audio rows.
    /// Every row beneath a greyed submenu greys too, since MCP's menu walk reads each leaf on its own.
    private static func greyedWhileCasting(_ item: NSMenuItem) -> NSMenuItem {
        guard WindowManager.shared.audioEngine.soundEffectsUnavailable else { return item }
        func grey(_ item: NSMenuItem) {
            item.isEnabled = false
            item.toolTip = "Not available while casting"
            item.submenu?.items.forEach(grey)
        }
        grey(item)
        return item
    }

    /// One effect: opens its window (#1167), where it is switched and shaped. Ticked while it is on.
    private static func soundEffectItem(_ effect: SoundEffect, _ effects: SoundEffectsController) -> NSMenuItem {
        let item = ClosureMenuItem(title: "\(effect.title)…") { SoundEffectWindowController.show(effect) }
        item.state = effects.settings.on.contains(effect) ? .on : .off
        return item
    }
}
