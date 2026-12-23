import AppKit
import Carbon.HIToolbox

extension AIMPSkinMainView {
    /// The route a key took (`AIMP_KEY_TRACE` logs its `traceName`): the skin's own playlist, an AIMP
    /// hotkey NullPlayer takes, the keys every main window shares, or nothing here, which the
    /// superclass gets.
    private enum KeyRoute {
        case playlistPlay, playlistRemove, playlistMove
        case hotkey(AIMPAction)
        case mainKeys
        case unhandled

        var traceName: String {
            switch self {
            case .playlistPlay: "playlist.play"
            case .playlistRemove: "playlist.remove"
            case .playlistMove: "playlist.move"
            case .hotkey(let action): action.description
            case .mainKeys: "main-keys"
            case .unhandled: "unhandled"
            }
        }
    }

    override func keyDown(with event: NSEvent) {
        let route = performKey(event)
        if AIMPSkinTrace.keys {
            NSLog("[aimp/key] form=%@ mac=%d chars=%@ mods=%@ -> %@", formName ?? "main", Int(event.keyCode),
                  event.charactersIgnoringModifiers ?? "", tracedModifiers(event.modifierFlags), route.traceName)
        }
        if case .unhandled = route { super.keyDown(with: event) }
    }

    /// Performs a key the skin's windows answer and names the route that took it: the skin's own
    /// playlist, then AIMP's hotkeys NullPlayer takes, then the keys every main window shares.
    private func performKey(_ event: NSEvent) -> KeyRoute {
        let code = Int(event.keyCode)
        let selectionKey = !MainWindowKeys.isChord(event) && [kVK_Delete, kVK_ForwardDelete, kVK_Return].contains(code)
        let rows = shownPlaylistRows
        if let commands = delegate?.playlistCommands, selectionKey || rows != nil {
            // A change to the playlist not yet brought in would clear the selection: read it after.
            commands.refreshRows?()
            let selected = !skinState.lists.playlistSelection.isEmpty
            // Delete takes the selected rows out of the skin's own playlist; Return plays the first.
            // As its menu's Remove and Play do (`AIMPSkinPlaylistMenuTarget`): never a row the search
            // hides. From any of the skin's windows, as AIMP 5.40's do: Kenwood's deck plays and
            // removes its playlist's selection, the playlist window open or closed.
            if selected, selectionKey {
                if code == kVK_Return {
                    commands.playSelected(nil)
                    return .playlistPlay
                }
                commands.removeSelected(nil)
                return .playlistRemove
            }
            if let rows, let move = Self.playlistMove(keyCode: code, modifiers: event.modifierFlags,
                                                      selected: selected, visible: rows.visible) {
                skinState.lists.move(move, extending: event.modifierFlags.contains(.shift),
                                     shown: host.playlistIndices(matching: skinState.lists.playlistSearch),
                                     visible: rows.visible)
                return .playlistMove
            }
        }
        if let action = Self.hotkey(keyCode: code, modifiers: event.modifierFlags) {
            perform(action)
            return .hotkey(action)
        }
        return MainWindowKeys.perform(event) ? .mainKeys : .unhandled
    }

    /// AIMP 5.40's default hotkeys the skin's windows take beside NullPlayer's main-window keys
    /// (`MainWindowKeys`), which keep every key the two share or disagree on (`v` stops, the plain
    /// arrows seek and step the volume): F1 and F2 the previous and next track, F3 and ⌘F (AIMP's
    /// Ctrl+F) the quick search, ⌘↓ and ⌘↑ the visualization display's mode, as the visualization
    /// keys step a mode in Classic and `.wal` (`VisualizationKey`). Its modes have no styles, so ⌘←
    /// and ⌘→ do nothing. Decided by the maintainer (`skills/aimp-skin-guide/SKILL.md`).
    static func hotkey(keyCode: Int, modifiers: NSEvent.ModifierFlags) -> AIMPAction? {
        let chord = modifiers.intersection([.command, .option, .control])
        switch (keyCode, chord) {
        case (kVK_F1, []): return .playerPrevTrack
        case (kVK_F2, []): return .playerNextTrack
        case (kVK_F3, []), (kVK_ANSI_F, .command): return .searchQuick
        case (kVK_DownArrow, .command): return .visualNext
        case (kVK_UpArrow, .command): return .visualPrev
        default: return nil
        }
    }

    /// Where a key moves the selection in the skin's own playlist, as in AIMP 5.40's playlist and
    /// NullPlayer's: Up and Down a row, Page Up and Page Down the `visible` whole rows, Home and End to
    /// the first and last row; Shift extends. Up and Down move it only while a row is selected, and
    /// are otherwise the volume (`MainWindowKeys`); with Command, Option or Control none of them is a
    /// playlist key (⌘-arrows are the visualization keys).
    static func playlistMove(keyCode: Int, modifiers: NSEvent.ModifierFlags, selected: Bool,
                             visible: Int) -> AIMPSkinState.Lists.Move? {
        guard modifiers.intersection([.command, .option, .control]).isEmpty else { return nil }
        let page = max(1, visible)
        switch keyCode {
        case kVK_UpArrow where selected: return .by(-1)
        case kVK_DownArrow where selected: return .by(1)
        case kVK_PageUp: return .by(-page)
        case kVK_PageDown: return .by(page)
        case kVK_Home: return .first
        case kVK_End: return .last
        default: return nil
        }
    }
}

/// A key's modifiers as `AIMP_KEY_TRACE` prints them: `cmd+opt+ctrl+shift`, or `-` for none.
private func tracedModifiers(_ flags: NSEvent.ModifierFlags) -> String {
    let names: [(NSEvent.ModifierFlags, String)] = [(.command, "cmd"), (.option, "opt"), (.control, "ctrl"), (.shift, "shift")]
    let held = names.filter { flags.contains($0.0) }.map(\.1)
    return held.isEmpty ? "-" : held.joined(separator: "+")
}
