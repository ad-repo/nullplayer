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

    /// Effects ▸ **DSP ▸**: the four sound effects and Sound Effects Off, ticked while any is on.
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
        guard WindowManager.shared.audioEngine.isAnyCastingActive else { return item }
        func grey(_ item: NSMenuItem) {
            item.isEnabled = false
            item.toolTip = "Not available while casting"
            item.submenu?.items.forEach(grey)
        }
        grey(item)
        return item
    }

    /// One effect: On, then each of its settings as a labelled group of choices. Its title is ticked
    /// while it is on.
    private static func soundEffectItem(_ effect: SoundEffect, _ effects: SoundEffectsController) -> NSMenuItem {
        let settings = effects.settings
        let menu = NSMenu()
        menu.autoenablesItems = false
        let on = ClosureMenuItem(title: "On") { effects.setOn(effect, !effects.settings.on.contains(effect)) }
        on.state = settings.on.contains(effect) ? .on : .off
        menu.addItem(on)

        func group(_ title: String, _ choices: [(title: String, isCurrent: Bool, pick: @MainActor () -> Void)]) {
            menu.addItem(.sectionHeader(title: title))
            for choice in choices {
                let item = ClosureMenuItem(title: choice.title, run: choice.pick)
                item.state = choice.isCurrent ? .on : .off
                menu.addItem(item)
            }
        }
        func close(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.0005 }
        func sweep(_ path: WritableKeyPath<SoundEffectSettings, SoundEffectSettings.Sweep>, speeds: [Double], depths: [Double],
                   feedbacks: [Double]?) {
            let current = settings[keyPath: path]
            group("Speed", zip(["Slow", "Medium", "Fast"], speeds).map { name, rate in
                (name, close(current.rate, rate), { effects.update { $0[keyPath: path].rate = rate } })
            })
            // Each row's title names its group too: a menu's rows are found by title (`MCPMenu.entries`).
            group("Depth", zip(["Depth Low", "Depth High"], depths).map { name, depth in
                (name, close(current.depth, depth), { effects.update { $0[keyPath: path].depth = depth } })
            })
            if let feedbacks {
                group("Feedback", zip(["Feedback Low", "Feedback High"], feedbacks).map { name, feedback in
                    (name, close(current.feedback, feedback), { effects.update { $0[keyPath: path].feedback = feedback } })
                })
            }
        }

        group("Mix", [0.25, 0.5, 0.75].map { mix in
            ("\(Int(mix * 100))%", close(settings.mix(of: effect), mix), { effects.setMix(effect, mix) })
        })
        switch effect {
        case .echo:
            group("Delay", [0.05, 0.125, 0.25, 0.5].map { delay in
                ("\(Int(delay * 1000)) ms", close(settings.echoDelay, delay), { effects.update { $0.echoDelay = delay } })
            })
            group("Feedback", zip(["Low", "Medium", "High"], [0.2, 0.4, 0.6]).map { name, feedback in
                (name, close(settings.echoFeedback, feedback), { effects.update { $0.echoFeedback = feedback } })
            })
        case .reverb:
            group("Room", ReverbRoom.allCases.map { room in
                (room.title, settings.reverbRoom == room, { effects.update { $0.reverbRoom = room } })
            })
        case .flanger:
            sweep(\.flanger, speeds: [0.15, 0.4, 1.0], depths: [0.003, 0.009], feedbacks: [0.3, 0.7])
        case .chorus:
            sweep(\.chorus, speeds: [0.1, 0.25, 0.6], depths: [0.005, 0.015], feedbacks: nil)
        }

        let root = submenuItem(effect.title, menu)
        root.state = settings.on.contains(effect) ? .on : .off
        return root
    }
}
