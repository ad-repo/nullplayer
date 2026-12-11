import AppKit

/// The menus a skin's keys pop up that NullPlayer has its own of.
extension AIMPSkinMainWindowController {
    /// NullPlayer's menu like one a skin pops up (`AIMPSkinPopup`): the EQ presets; the playlist's,
    /// through `PlaylistMenuBuilder` over the skin playlist's selection (`playlist`): the whole menu, its
    /// Remove and Misc sections, adding files; and the library window's own (adding to the library,
    /// rescanning it). `clickedRow` is the playlist row a right-click was over. Nil for the menus the
    /// view handles itself: a skin's own (`AIMPSkinMainView.menu`), and one with no stand-in, which
    /// opens nothing. `perform` runs an AIMP action as a key's would (the utilities' tag editor).
    @MainActor static func popupMenu(_ popup: AIMPSkinPopup, playlist: AIMPSkinPlaylistMenuTarget, clickedRow: Int?,
                                     perform: @escaping @MainActor (AIMPAction) -> Void) -> NSMenu? {
        let engine = WindowManager.shared.audioEngine
        let menu = NSMenu()
        // Items honour their own enabled state.
        menu.autoenablesItems = false
        switch popup {
        case .library:
            menu.addItem(ClosureMenuItem(title: "Add Files or Folders to Library…") { AIMPSkinAudioEngineHost.addFilesOrFoldersToLibrary() })
            menu.addItem(ClosureMenuItem(title: "Rescan Library") { MediaLibrary.shared.rescanWatchFolders() })
        case .playlist:
            return playlist.menu(clickedRow: clickedRow)
        case .remove:
            return PlaylistMenuBuilder.removeMenu(target: playlist, hasSelection: !playlist.selection.isEmpty)
        case .sort:
            return PlaylistMenuBuilder.miscMenu(target: playlist, selectedRows: playlist.selection,
                                                canShowFileInfo: playlist.fileInfoTrack != nil)
        case .add:
            menu.addItem(ClosureMenuItem(title: "Add URL…") { _ = PlaylistMenuBuilder.promptAddURL() })
            menu.addItem(ClosureMenuItem(title: "Add Directory…") { PlaylistMenuBuilder.promptAddDirectory {} })
            menu.addItem(ClosureMenuItem(title: "Add Files…") { _ = PlaylistMenuBuilder.promptAddFiles() })
        case .custom, .unavailable, .jump: return nil
        case .sleepTimer: return ContextMenuBuilder.buildSleepTimerMenu()
        case .visualization: return visualizationMenu(playlist.runtime)
        case .timeDisplay: return ContextMenuBuilder.buildTimerMenu()
        case .openVariants:
            menu.addItem(ClosureMenuItem(title: "Add Files…") { _ = PlaylistMenuBuilder.promptAddFiles() })
            menu.addItem(ClosureMenuItem(title: "Add Directory…") { PlaylistMenuBuilder.promptAddDirectory {} })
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
            for preset in EQPreset.allPresets {
                menu.addItem(ClosureMenuItem(title: preset.name) {
                    preset.apply(to: engine)
                    if !engine.isEQEnabled() { engine.setEQEnabled(true) }
                })
            }
        }
        return menu
    }

    /// A skin's visualization display's right-click menu: what the display draws, off (the skin's
    /// own picture, AIMP 5.40's default, its "(disabled)") or one of NullPlayer's analysers, then
    /// NullPlayer's Visualizations menu (the maintainer's assignment for `prvVisual.ContextMenu`).
    @MainActor private static func visualizationMenu(_ runtime: AIMPSkinRuntime?) -> NSMenu {
        let menu = ContextMenuBuilder.buildVisualizationsMenu()
        guard let runtime else { return menu }
        let modes: [(AIMPVisualMode, String)] = [(.off, "(disabled)"), (.spectrum, "Spectrum"), (.scope, "Oscilloscope"), (.vu, "VU Meters")]
        menu.insertItem(.separator(), at: 0)
        for (mode, title) in modes.reversed() {
            let item = ClosureMenuItem(title: title) { [weak runtime] in runtime?.setVisual(mode) }
            item.state = runtime.state.script.visualMode == mode ? .on : .off
            menu.insertItem(item, at: 0)
        }
        return menu
    }
}
