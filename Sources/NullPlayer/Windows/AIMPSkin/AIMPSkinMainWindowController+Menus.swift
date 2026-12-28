import AppKit

/// The menus a skin's keys pop up that NullPlayer has its own of.
extension AIMPSkinMainWindowController {
    /// NullPlayer's menu like one a skin pops up (`AIMPSkinPopup`): the EQ presets; the playlist's,
    /// through `PlaylistMenuBuilder` over the skin playlist's selection (`playlist`): the whole menu, its
    /// Remove and Misc sections, adding files; and the library window's own (adding to the library,
    /// rescanning it). `clickedRow` is the playlist row a right-click was over. Nil for the menus the
    /// view handles itself: a skin's own (`AIMPSkinMainView.menu`), and one with no stand-in, which
    /// opens nothing. `perform` runs an AIMP action as a key's would (the utilities' tag editor);
    /// `effects` is the clicked window's effects menu (`AIMPSkinMainView.effectsMenu(at:)`).
    @MainActor static func popupMenu(_ popup: AIMPSkinPopup, playlist: AIMPSkinPlaylistMenuTarget, clickedRow: Int?,
                                     effects: NSMenu? = nil, engine: AudioEngine = WindowManager.shared.audioEngine,
                                     perform: @escaping @MainActor (AIMPAction) -> Void) -> NSMenu? {
        let menu = NSMenu()
        // Items honour their own enabled state.
        menu.autoenablesItems = false
        switch popup {
        case .library:
            menu.addItem(ClosureMenuItem(title: "Add Files or Folders to Library…") { AIMPSkinAudioEngineHost.addFilesOrFoldersToLibrary() })
            menu.addItem(ClosureMenuItem(title: "Rescan Library") { MediaLibrary.shared.rescanWatchFolders() })
        case .playlist, .playlistTabs:
            // The playlists to open are what a click on the tabs is about, and on a song only come after its Play.
            let menu = playlist.menu(clickedRow: clickedRow), belowPlay = popup == .playlist
            if let runtime = playlist.runtime, !runtime.host.player.sourcePlaylists.isEmpty {
                PlaylistMenuBuilder.offerPlaylists(playlistItems(runtime), in: menu, belowPlay: belowPlay)
            } else {
                // A skin without tabs has none looked up, and one with them may still be waiting.
                SourcePlaylistMenu.shared.offer(in: menu, belowPlay: belowPlay)
            }
            return menu
        case .playlistList:
            guard let runtime = playlist.runtime, !runtime.host.player.sourcePlaylists.isEmpty else { return playlist.menu(clickedRow: clickedRow) }
            playlistItems(runtime).forEach(menu.addItem)
        case .remove:
            return PlaylistMenuBuilder.removeMenu(target: playlist, hasSelection: !playlist.selection.isEmpty)
        case .sort:
            return PlaylistMenuBuilder.miscMenu(target: playlist, selectedRows: playlist.selection,
                                                canShowFileInfo: playlist.fileInfoTrack != nil)
        case .add:
            menu.addItem(ClosureMenuItem(title: "Add URL…") { _ = PlaylistMenuBuilder.promptAddURL() })
            menu.addItem(addDirectoryItem())
            menu.addItem(addFilesItem())
        case .custom, .unavailable, .jump: return nil
        case .sleepTimer: return ContextMenuBuilder.buildSleepTimerMenu()
        case .visualization: return visualizationMenu(playlist.runtime, effects: effects)
        case .openVariants:
            menu.addItem(addFilesItem())
            menu.addItem(addDirectoryItem())
            menu.addItem(ClosureMenuItem(title: "Open Playlist…") { _ = PlaylistMenuBuilder.promptLoadPlaylist() })
        case .utilities:
            menu.addItem(ClosureMenuItem(title: "Edit Tags…") { perform(.utilsTagEditor) })
            menu.addItem(ClosureMenuItem(title: "Show in Finder") { perform(.playlistOpenFolderWithSelectedFile) })
        case .managePlaylist:
            menu.addItem(ClosureMenuItem(title: "Load Playlist…") { _ = PlaylistMenuBuilder.promptLoadPlaylist() })
            menu.addItem(ClosureMenuItem(title: "Save Playlist…") { PlaylistMenuBuilder.promptSaveQueue() })
        case .equalizer:
            let toggle = ClosureMenuItem(title: "Equalizer On") { engine.setEQEnabled(!engine.isEQEnabled()) }
            toggle.state = engine.isEQEnabled() ? .on : .off
            menu.addItem(toggle)
            menu.addItem(.separator())
            presetItems(engine).forEach(menu.addItem)
        }
        return menu
    }

    /// The playlists the skin's tabs show, by letter once they are many, the open one checked; choosing one opens it. The queue's own,
    /// where it is none of them, stays first and opens nothing: it is what is open.
    private static func playlistItems(_ runtime: AIMPSkinRuntime) -> [NSMenuItem] {
        let items = runtime.host.player.playlistTabs.map { tab -> NSMenuItem in
            let item = ClosureMenuItem(title: tab.name) { [weak runtime] in
                if let id = tab.id { runtime?.openPlaylist(id) }
            }
            item.isEnabled = tab.id != nil
            item.state = tab.lit ? .on : .off
            return item
        }
        let queue = items.prefix { !$0.isEnabled }
        return queue + ContextMenuBuilder.groupedAlphabetically(Array(items.dropFirst(queue.count)), over: PlaylistMenuBuilder.flatPlaylistLimit)
    }

    /// Add Files… and Add Directory…, as the add menus list them.
    private static func addFilesItem() -> NSMenuItem {
        ClosureMenuItem(title: "Add Files…") { _ = PlaylistMenuBuilder.promptAddFiles() }
    }

    private static func addDirectoryItem() -> NSMenuItem {
        ClosureMenuItem(title: "Add Directory…") { PlaylistMenuBuilder.promptAddDirectory {} }
    }

    /// One item per EQ preset: applying it turns the equalizer on.
    private static func presetItems(_ engine: AudioEngine) -> [NSMenuItem] {
        EQPreset.allPresets.map { preset in
            ClosureMenuItem(title: preset.name) {
                preset.apply(to: engine)
                if !engine.isEQEnabled() { engine.setEQEnabled(true) }
            }
        }
    }

    /// A skin's visualization display's right-click menu (`pmDisplay`, `prvVisual.ContextMenu`): what
    /// the display draws, off (the skin's own picture, AIMP 5.40's default, its "(disabled)"), one of
    /// NullPlayer's analysers or one of its visual effects; while one runs, its options (`effects`). Then
    /// NullPlayer's Visualizations menu, a submenu named for the window it acts on, not the display
    /// (ad-repo/nullplayer#1044).
    @MainActor static func visualizationMenu(_ runtime: AIMPSkinRuntime?, effects: NSMenu? = nil) -> NSMenu {
        let menu = NSMenu()
        if let runtime {
            let modes: [(AIMPVisualMode, String)] = [(.off, "Off"), (.spectrum, "Spectrum"), (.scope, "Oscilloscope"), (.vu, "VU Meters")]
            for (mode, title) in modes {
                let item = ClosureMenuItem(title: title) { [weak runtime] in runtime?.setVisual(mode) }
                item.state = runtime.state.script.visualMode == mode ? .on : .off
                menu.addItem(item)
            }
            let running = runtime.state.script.visualMode == .effects, current = SkinEffectSelection.aimp.current
            let choices = NSMenuItem(title: "Effects", action: nil, keyEquivalent: "")
            choices.state = running ? .on : .off
            let list = NSMenu()
            for effect in SkinEffectSelection.catalogue {
                let item = ClosureMenuItem(title: effect.title) { [weak runtime] in runtime?.runEffect(effect.id) }
                item.state = running && effect.id == current.id ? .on : .off
                list.addItem(item)
            }
            choices.submenu = list
            menu.addItem(choices)
            menu.addItem(.separator())
            if running, let effects, !effects.items.isEmpty {
                let options = NSMenuItem(title: "\(current.title) Options", action: nil, keyEquivalent: "")
                options.submenu = effects
                menu.addItem(options)
                menu.addItem(.separator())
            }
        }
        let window = NSMenuItem(title: "Visualizations Window", action: nil, keyEquivalent: "")
        window.submenu = ContextMenuBuilder.buildVisualizationsMenu()
        menu.addItem(window)
        return menu
    }
}
