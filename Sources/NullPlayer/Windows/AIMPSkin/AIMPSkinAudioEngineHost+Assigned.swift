import AppKit

/// The AIMP actions NullPlayer had no counterpart for, done as the maintainer assigned them
/// (`docs/aimp/control-assignments.md`). The ones the skin's playlist selection or the pointer's
/// place decides are the window's (`AIMPAction.performer`).
extension AIMPSkinAudioEngineHost {
    /// False for an action not assigned here.
    func performAssigned(_ action: AIMPAction) -> Bool {
        let wm = WindowManager.shared
        switch action {
        case .playerStopAtEnd: toggleEndOfTrack(.stop)
        case .playerPauseOnNextTrack: toggleEndOfTrack(.pause)
        case .playerJumpToTime: askJumpToTime()
        case .playlistSave: PlaylistMenuBuilder.promptSaveQueue { error in
            // The panel has closed: say why, so the user can choose another destination.
            let alert = NSAlert(error: error)
            alert.runModal()
        }
        case .playlistClear: engine.clearPlaylist()
        case .playlistReverse: engine.reversePlaylist()
        case .playlistSortByArtist: engine.sortPlaylist(by: .artist)
        case .playlistSortByFileName: engine.sortPlaylist(by: .filename)
        case .playlistDeleteDead: PlaylistMenuBuilder.removeDeadFiles()
        // NullPlayer's browser cannot yet be pointed at one track: the library opens.
        case .playlistFindInLibrary, .playableFileFindInLibrary: wm.showMediaLibrary()
        case .playableFileQueue: if let track = engine.currentTrack { engine.appendTracks([track]) }
        case .playableFileSetMark(let stars): rate(stars)
        case .mainAddPlaylist: _ = PlaylistMenuBuilder.promptAddPlaylist()
        case .mainOpenPlaylist: _ = PlaylistMenuBuilder.promptLoadPlaylist()
        // NullPlayer's Open Folder: the folder's tracks replace the playlist.
        case .mainOpenFolderInNewPlaylist: MenuActions.shared.openFolder()
        case .volumeNormalization: engine.volumeNormalizationEnabled.toggle()
        case .crossfade: engine.sweetFadeEnabled.toggle()
        case .gapless: engine.gaplessPlaybackEnabled.toggle()
        case .visualFullScreen: wm.showProjectMFullscreen()
        case .visualNormal: if wm.isProjectMFullscreen { wm.toggleProjectMFullscreen() }
        // AIMP's reload of tags for all files, and from the playlist's preimage, rescan the library
        // (the maintainer's choice; questioned in review: `SKILL.md` § *Assigned controls*).
        case .libraryRefresh: MediaLibrary.shared.rescanWatchFolders()
        case .equalizerAuto: EQProfileStore.shared.isEnabled.toggle()
        default: return false
        }
        return true
    }

    /// AIMP's stop (or pause) after the current track, as a switch: on, NullPlayer's sleep timer
    /// at the end of the track; again, with that timer running, off. NullPlayer runs one sleep timer,
    /// so turning it on replaces any other running (a timed one), as its Sleep Timer menu does.
    private func toggleEndOfTrack(_ timerAction: SleepTimerManager.Action) {
        let timer = SleepTimerManager.shared
        if let state = timer.state, state.mode == .endOfTrack, state.action == timerAction { return timer.cancel() }
        guard engine.currentTrack != nil else { return }
        timer.startEndOfTrack(action: timerAction)
    }

    /// AIMP's mark of the playing file, 0–5: NullPlayer rates 0–10, two to a star; 0 clears it.
    private func rate(_ stars: Int) {
        guard let track = engine.currentTrack else { return }
        Task {
            do {
                try await TrackRatingService.shared.setRating(stars > 0 ? stars * 2 : nil, for: track)
                // The skin's mark is the library's, read once per track: read it again, if it is still playing.
                if engine.currentTrack?.id == track.id { reloadPlayingDetails() }
            } catch {
                NSLog("AIMPSkin: rating '%@' failed: %@", track.displayTitle, String(describing: error))
            }
        }
    }

    /// AIMP's Jump to Time: a time typed as `m:ss` (or seconds) seeks the playing track there.
    private func askJumpToTime() {
        guard engine.duration.isFinite, engine.duration > 0 else { return }
        let alert = NSAlert()
        alert.messageText = "Jump to Time"
        alert.informativeText = "Minutes and seconds (m:ss) into the track."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 160, height: 24))
        field.stringValue = AIMPSkinFormat.minutes(Int(engine.currentTime))
        alert.accessoryView = field
        alert.addButton(withTitle: "Jump")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn, let seconds = AIMPSkinFormat.seconds(field.stringValue) else { return }
        seek(toSeconds: seconds)
    }
}
