import AppKit

/// What a click, a key, a held key or a script asks of the window: the window's own actions (`AIMPAction.performer`),
/// the menus a control or the window opens, and the actions the player is sent.
extension AIMPSkinMainView {
    /// What a click on `target` does, once the button comes up over it; a menu opens at `point`.
    /// (The probe's live run clicks through here too.)
    func activate(_ target: AIMPSkinTarget, at point: NSPoint) {
        switch target.kind {
        // Every window the page turn changes refits (`AIMPSkinRuntime.state`).
        case .page(let group, let step): runtime?.turnPage(group, by: step)
        case .handler(let handler): runtime?.runHandler(handler, sender: target.name)
        // A click is one notch of the wheel (`Value + ScrollDelta`: Denon DR-F8's MONITOR).
        case .counter(let name, let step): runtime?.stepCounter(name, by: step)
        // Every window it shows or hides an item in refits (`AIMPSkinRuntime.state`).
        case .toggle(let item): runtime?.toggle(item)
        case .setValue(let provider, let value): runtime?.perform(.set(provider, value))
        // A menu the skin builds (AIMP Modern's menu bar), else the one it names (`pmEqualizer`: the
        // presets), else the player's.
        case .menu(.custom(let name)?):
            guard let skin = runtime?.skin, let menu = skin.index.customMenus[name] else { return }
            self.menu(menu.items, for: target, at: point).popUp(positioning: nil, at: point, in: self)
        case .menu(.unavailable?): break
        case .menu(.jump?): perform(.searchQuick, at: point)
        case .menu(let popup):
            (popup.flatMap { delegate?.menu(for: $0, clickedRow: nil, at: point, from: self) } ?? contextMenu()).popUp(positioning: nil, at: point, in: self)
        case .maximize: toggleMaximized()
        case .action(let action): perform(action, at: point)
        case .playlistStep(let rows, let maxTop): scrollPlaylist(by: rows, maxTop: maxTop)
        case .playlistTabStep(let tabs, let scroll): runtime?.scrollPlaylistTabs(scroll, by: tabs)
        // Held keys act as they go down and come up; drags, lists and the search box take their own events.
        case .hold, .slider, .knob, .pick, .seek, .playlist, .playlistScroll, .playlistTab, .viewScroll, .search, .libraryArea, .face: break
        }
    }

    /// A skin's own menu: each item does what its binding would on a key (`activate`), ticked by its
    /// `State`; an action NullPlayer does not do is shown but not available.
    private func menu(_ items: [AIMPSkinCustomMenu.Item], for target: AIMPSkinTarget, at point: NSPoint) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let flow = runtime?.flow
        for item in items {
            if item.isSeparator {
                menu.addItem(.separator())
                continue
            }
            let entry: NSMenuItem
            if let press = item.press, !item.isUnavailable {
                let chosen = AIMPSkinTarget(control: target.control, name: target.name, kind: press, rect: target.rect)
                entry = ClosureMenuItem(title: item.caption) { [weak self] in self?.activate(chosen, at: point) }
            } else {
                entry = NSMenuItem(title: item.caption, action: nil, keyEquivalent: "")
                entry.isEnabled = !item.items.isEmpty
                if item.isUnavailable { entry.toolTip = AIMPSkinLayout.unavailableNote }
            }
            if let state = item.state, let flow, flow.value(of: state) != 0 { entry.state = .on }
            if !item.items.isEmpty { entry.submenu = self.menu(item.items, for: target, at: point) }
            menu.addItem(entry)
        }
        return menu
    }

    /// One of the window's actions (`AIMPAction.performer`) a script, timer or held key asks for:
    /// done as a click does, a menu opening at the pointer.
    func perform(_ action: AIMPAction, byUser: Bool = true) {
        // A menu opens only over a window on screen (the probe's views have none).
        if action.performer == .windowMenu, window?.isVisible != true { return }
        perform(action, at: convert(window?.mouseLocationOutsideOfEventStream ?? .zero, from: nil), byUser: byUser)
    }

    /// An AIMP action a click asks for: the window's own here (`AIMPAction.performer`), any other
    /// the player's. NullPlayer's settings live in its menu, so AIMP's options open it; AIMP's skin
    /// browser is NullPlayer's AIMP skins menu; the quick search key types into the window's search
    /// box, when it has one; the playlist's actions take the skin's playlist selection.
    func perform(_ action: AIMPAction, at point: NSPoint, byUser: Bool = true) {
        let commands = delegate?.playlistCommands
        switch action {
        case .options: contextMenu().popUp(positioning: nil, at: point, in: self)
        case .optionSkins: ContextMenuBuilder.buildAIMPSkinsMenu().popUp(positioning: nil, at: point, in: self)
        case .visualNext, .visualPrev: runtime?.stepVisual(by: action == .visualNext ? 1 : -1, byUser: byUser)
        // With no search box in this window, the playlist's, in whichever window draws the playlist.
        case .searchQuick, .searchAdvanced:
            if !beginSearch() { _ = runtime?.beginPlaylistSearch(except: self) }
        case .optionShutdown: ContextMenuBuilder.buildSleepTimerMenu().popUp(positioning: nil, at: point, in: self)
        case .optionPlugins: ContextMenuBuilder.buildVisualizationsMenu().popUp(positioning: nil, at: point, in: self)
        case .soundEffectsMenu: ContextMenuBuilder.buildEffectsMenu().popUp(positioning: nil, at: point, in: self)
        case .playlistShowPlayable: if !showPlayingRow() { _ = runtime?.showPlayingRow(except: self) }
        // Not a playlist in the deck: PowerPlayer's key would hide the list with the bar the key is on, and
        // nothing brought them back (#1299).
        case .playlistManager:
            guard let flow = runtime?.flow else { return }
            let playlist = AIMPSkinSurfaceSource(.playlist, flow: flow)
            if !playlist.isDeckOnly(flow) || !playlist.isShown(flow) { runtime?.sendToPlayer(.action(.mainShowPlaylist)) }
        case .playlistCrop: commands?.cropSelection(nil)
        case .playlistSelectAll: commands?.selectAll(nil)
        case .playlistPlayFocused: commands?.playSelected(nil)
        case .playlistQueueSelected: commands?.queueSelected(.addToQueue)
        case .playlistInsertAfterPlaying: commands?.queueSelected(.playNext)
        case .playlistCopySelected: commands?.copySelectedPaths()
        case .playlistReloadTags: commands?.reloadSelectedTags()
        case .playlistShowSelectedFile: commands?.showSelectedInFinder()
        default: runtime?.sendToPlayer(.action(action))
        }
    }

    /// Begins the quick search on this window's search box, the playlist's or a library's (`list`
    /// nil: any). False with none.
    func beginSearch(of list: AIMPSkinList? = nil) -> Bool {
        guard let box = inputFrame?.targets.lazy.compactMap({ target -> (list: AIMPSkinList, indent: CGFloat, rect: CGRect)? in
            if case .search(let found, let indent) = target.kind, list == nil || found == list { (found, indent, target.rect) } else { nil }
        }).first else { return false }
        search.begin(box.list, in: box.rect, indent: box.indent)
        return true
    }

    /// AIMP's Show Playing: the skin's playlist selects the playing track and scrolls the least that
    /// shows it, as a key moving the selection there would. False when this window draws no playlist.
    func showPlayingRow() -> Bool {
        guard let rows = shownPlaylistRows else { return false }
        delegate?.playlistCommands.refreshRows?()
        let shown = host.playlistIndices(matching: skinState.lists.playlistSearch)
        if let at = shown.firstIndex(of: host.player.playlistIndex) {
            skinState.lists.reveal(at, shown: shown, visible: rows.visible)
        }
        return true
    }
}
