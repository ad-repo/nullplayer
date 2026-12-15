extension AIMPAction {
    /// What a key running an action says when hovered, built as AIMP 5.40 builds it: its words, a
    /// switch's state, and the key that does it (8-bit v21 under Wine: "Stop playback", "Shuffle [Off]
    /// (S)", "Play/Pause (Space)", "Mute [Off] (V)"). The key is NullPlayer's own for the action in a
    /// skin's window, not AIMP's: NullPlayer's `v` stops, where AIMP's mutes.
    struct Tooltip: Equatable, Sendable {
        let title: String
        /// A switch's state, `[On]` or `[Off]` after the words.
        let state: AIMPSkinSource.PlayerPin?
        let key: String?

        func text(on: Bool) -> String {
            title + (state == nil ? "" : on ? " [On]" : " [Off]") + (key.map { " (\($0))" } ?? "")
        }
    }

    /// The tooltip of a key running the action the skin names, nil where AIMP shows none (its
    /// `acMainShow…` keys show nothing, as no words are known for them here). The words are
    /// NullPlayer's where the table sets them (the controls the maintainer assigned name what
    /// NullPlayer does), else AIMP 5.40's (`english`), read by the name the skin wrote, so an alias
    /// (`acMainAddFiles`) keeps AIMP's words for it and an action NullPlayer lacks is still named.
    static func tooltip(named name: String) -> Tooltip? {
        let action = AIMPAction(name)
        guard let title = action?.title ?? english[name] else { return nil }
        let state = action.flatMap { toggles.contains($0) ? AIMPSkinSource.PlayerPin(name, "State") : nil }
        return Tooltip(title: title, state: state, key: action.flatMap { keys[$0] })
    }

    /// The switches AIMP 5.40 shows the state of, its caption then `[On]` or `[Off]` (8-bit v21:
    /// "Track repeat [Off]", "Shuffle [Off]", "Stay on top [Off]", "Mute [Off]"). Play/Pause, which
    /// also has a `State`, shows none.
    private static let toggles: Set<AIMPAction> = [.playerShuffle, .playerRepeat, .mainStayOnTop, .playerVolumeMute]

    /// The key that does each action in a skin's window: the AIMP hotkeys NullPlayer keeps
    /// (`AIMPSkinMainView.hotkey`), then NullPlayer's main-window keys (`MainWindowKeys`).
    static let keys: [AIMPAction: String] = [
        .playerPrevTrack: "F1", .playerNextTrack: "F2", .searchQuick: "F3", .visualNext: "⌘↓", .visualPrev: "⌘↑",
        .playerPlayPause: "Space", .playerPlay: "X", .playerPause: "C", .playerStop: "V",
        .playerShuffle: "S", .playerRepeat: "R",
        .playerSeekBackward: "←", .playerSeekForward: "→", .playerVolumeDown: "↓", .playerVolumeUp: "↑",
    ]

    /// AIMP 5.40's own words for its actions, from its `Langs/english.lng`, section `[AIMP]`: the
    /// action's hint (`<name>.h`) where it has one, else its caption. AIMP titles a key with no
    /// `Hint` of its own by these (IZOT's `StopBtn` shows "Stop playback", `harness.md` § *Harness
    /// checks*). Play, Pause and the `acMainShow…` actions have no entry there; AIMP 5.40 shows no
    /// tooltip on a key running an `acMainShow…` action (a test skin, 2026-12-15).
    private static let english: [String: String] = [
        "acCopyTo": "Copy to...", "acFormsTogglePlaylistVisibility": "Show/Hide Playlist", "acHelp": "Help",
        "acMLCompressDB": "Compress database", "acMLDeleteAll": "Delete all entries",
        "acMLEditBookmark": "Edit bookmark...", "acMLGroupingTreeDeleteSelected": "Delete",
        "acMLGroupingTreeDeleteSelectedPhysically": "Delete physically", "acMLLabelsDialog": "Labels...",
        "acMLMakeReport": "Report...", "acMLMissedFiles": "Find missed files...", "acMLPlayFiles": "Play all",
        "acMLPlayFilesShuffled": "Play shuffled", "acMLPlaySelectedFiles": "Play selected entries",
        "acMLReloadTagsForAllFiles": "Reload tags for all entries",
        "acMLReloadTagsForSelectedFiles": "Reload tags for selected entries",
        "acMLResetStats": "Reset the stats for all entries",
        "acMLResetStatsForSelectedFiles": "Reset the stats for selected entries",
        "acMLTableDeleteSelected": "Delete selected entries",
        "acMLTableSendFilesToActivePlaylist": "Add to active playlist", "acMainAddFiles": "Add Files",
        "acMainAddFolder": "Add Folder", "acMainAddPlaylist": "Add Playlist", "acMainAddURL": "Add URL",
        "acMainBookmarksManager": "Bookmarks Manager", "acMainDSPManager": "Sound Effects",
        "acMainDSPManagerCrossMixing": "Sound Effects: Mixing", "acMainDSPManagerDSP": "Sound Effects: DSP/VST",
        "acMainDSPManagerEQ": "Sound Effects: Equalizer",
        "acMainDSPManagerSilenceRemover": "Sound Effects: Silence Remover",
        "acMainDSPManagerSoundEffects": "Sound Effects: General",
        "acMainDSPManagerVolumeNormalization": "Sound Effects: Volume", "acMainExit": "Close AIMP",
        "acMainMinimize": "Minimize / Restore", "acMainOpenFiles": "Open file(s)", "acMainOpenFolder": "Open folder",
        "acMainOpenPlaylist": "Import playlist", "acMainStayOnTop": "Stay on top", "acMoveTo": "Move to...",
        "acOpenFolder": "Open Folder", "acOptionHotkeys": "Hotkeys settings", "acOptionLangs": "Language settings",
        "acOptionPlugins": "Plugins settings", "acOptionShutdown": "Scheduler settings",
        "acOptionSkins": "Interface settings", "acOptions": "Preferences",
        "acPlayableFileCopyFileToClipboard": "Copy file to clipboard",
        "acPlayableFileCopyInfoToClipboard": "Copy file info to clipboard",
        "acPlayableFileCopyToLastPath": "Copy currently playing file into last selected folder",
        "acPlayableFileDeletePhysically": "Physically delete currently playing file",
        "acPlayableFileNextBookmark": "Next bookmark", "acPlayableFilePrevBookmark": "Previous bookmark",
        "acPlayableFileShowFileInfo": "Current file info", "acPlayableFileShowQTE": "Edit tags",
        "acPlayableFileToggleSwitchInPlaylist": "Playing file (on / off)",
        "acPlayerCrossMixing": "Cross-Mixing: on / off", "acPlayerJumpToTime": "Jump to time",
        "acPlayerNextTrack": "Next track", "acPlayerPauseOnNextTrack": "Suspend playback at beginning of next track",
        "acPlayerPlayPause": "Play/Pause", "acPlayerPrevTrack": "Previous track",
        "acPlayerRadioCapture": "Radio capture",
        "acPlayerRadioCaptureSingleTrack": "Radio capture (single track only)", "acPlayerRepeat": "Track repeat",
        "acPlayerRepeatPartAB": "Repeat part \"А-B\"", "acPlayerSeekBackward": "Seek backward",
        "acPlayerSeekForward": "Seek forward", "acPlayerShuffle": "Shuffle",
        "acPlayerSpeedDecrease": "Speed: decrease", "acPlayerSpeedIncrease": "Speed: increase",
        "acPlayerSpeedResetToDefaults": "Speed: reset to defaults", "acPlayerStop": "Stop playback",
        "acPlayerStopAtEnd": "Stop playback after current file", "acPlayerTempoDecrease": "Tempo: decrease",
        "acPlayerTempoIncrease": "Tempo: increase", "acPlayerTempoResetToDefaults": "Tempo: reset to defaults",
        "acPlayerVolumeDown": "Volume -", "acPlayerVolumeMute": "Mute (On / Off)", "acPlayerVolumeUp": "Volume +",
        "acPlaylistAddSelectedToBookmarks": "Add to bookmarks", "acPlaylistAddSelectedToQueue": "Add to queue",
        "acPlaylistClose": "Close playlist", "acPlaylistCloseOthers": "Close other playlists",
        "acPlaylistCopySelectedToClipboard": "Copy selected files to clipboard", "acPlaylistDeleteAll": "Remove all",
        "acPlaylistDeleteDuplicates": "Remove duplicates", "acPlaylistDeleteNonExists": "Remove missing",
        "acPlaylistDeleteNonSelected": "Remove all files except selected",
        "acPlaylistDeleteSelected": "Remove selected files",
        "acPlaylistDeleteSelectedPhysically": "Physically delete selected files",
        "acPlaylistDeleteSelectedPhysicallyWithFolder": "Physically delete selected files with its folders",
        "acPlaylistDeleteSwitchedOff": "Remove disabled files",
        "acPlaylistDeleteSwitchedOffPhysically": "Physically delete disabled files",
        "acPlaylistFindInML": "Find in Music Library", "acPlaylistFindNewFiles": "Find new files",
        "acPlaylistFocusedItemShowQTE": "File info", "acPlaylistInsertAfterPlayingItem": "Insert after playing",
        "acPlaylistInsertToQueueBeginning": "Add to queue beginning", "acPlaylistNew": "New playlist",
        "acPlaylistNext": "Next playlist", "acPlaylistNextAndPlay": "Play next playlist",
        "acPlaylistPlayFocusedItem": "Play selected file", "acPlaylistPlayPrevious": "Play last playlist",
        "acPlaylistPrev": "Previous playlist", "acPlaylistPrevAndPlay": "Play previous playlist",
        "acPlaylistRedo": "Redo", "acPlaylistReloadFromPreimage": "Reload data from preimage",
        "acPlaylistRemoveSelectedFromQueue": "Remove from queue", "acPlaylistRename": "Rename playlist",
        "acPlaylistReverse": "Sorting: invert", "acPlaylistSave": "Export playlist",
        "acPlaylistSaveFew": "Export multiple playlists", "acPlaylistSortByArtist": "Sort by artist",
        "acPlaylistSortByDuration": "Sort by duration", "acPlaylistSortByFileName": "Sort by folders",
        "acPlaylistSortByTitle": "Sort by displayed text", "acPlaylistSortRandomize": "Sorting: randomize",
        "acPlaylistUndo": "Undo", "acQueueClear": "Clear queue", "acQueueManager": "Queue manager",
        "acSearchAdvanced": "Advanced search", "acSearchQuick": "Quick Search (start / continue)",
        "acSendToAudioConverter": "Send to Audio Converter", "acSendToTagEditor": "Send to tag editor",
        "acUtilsAudioConverter": "Audio Converter", "acUtilsAudioLibrary": "Music Library",
        "acUtilsTagEditor": "Tag Editor", "acVisualExitFromFullScreen": "Exit From Fullscreen Visualization Mode",
        "acVisualFullScreen": "Fullscreen Visualization", "acVisualNext": "Next visualization",
        "acVisualPrev": "Prev visualization"
    ]
}
