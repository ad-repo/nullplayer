extension AIMPAction {
    /// What a key running an action says when hovered, built as AIMP 5.40 builds it: its words, a
    /// switch's state, and the key that does it (8-bit v21 under Wine: "Stop playback", "Shuffle [Off]
    /// (S)", "Play/Pause (Space)", "Mute [Off] (V)"). The key is NullPlayer's own for the action in a
    /// skin's window, not AIMP's: NullPlayer's `v` stops, where AIMP's mutes.
    struct Tooltip: Equatable, Sendable {
        let title: String
        /// The skin's name for a switch, whose `State` the caller reads: `[On]` or `[Off]` after the words.
        let switchName: String?
        let key: String?

        func text(on: Bool) -> String {
            title + (switchName == nil ? "" : on ? " [On]" : " [Off]") + (key.map { " (\($0))" } ?? "")
        }
    }

    /// The tooltip of a key running the action the skin names, nil where AIMP shows none (its
    /// `acMainShow…` keys show nothing, as no words are known for them here). The words are
    /// NullPlayer's where the table sets them (the controls the maintainer assigned name what
    /// NullPlayer does), else AIMP 5.40's (`english`), read by the name the skin wrote, so an alias
    /// (`acMainAddFiles`) keeps AIMP's words for it and an action NullPlayer lacks is still named.
    static func tooltip(named name: String) -> Tooltip? {
        let action = AIMPAction(name)
        guard let title = action?.title ?? overrides[name] ?? english[name] else { return nil }
        let switchName = action.flatMap { toggles.contains($0) ? name : nil }
        return Tooltip(title: title, switchName: switchName, key: action.flatMap { keys[$0] })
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

    /// NullPlayer's words for the names AIMP 5.40's own words would misname: each names an action
    /// NullPlayer does something else with (`acUtilsAudioConverter` reveals the playing file in Finder,
    /// `acHelp` shows About), so it is titled before `english`, by the name the skin wrote.
    private static let overrides: [String: String] = [
        "acUtilsAudioConverter": "Show in Finder", "acHelp": "About", "acQueueManager": "Show/Hide Playlist",
        "acMainBookmarksManager": "Music Library", "acPlayableFileShowQTE": "File info",
    ]

    /// AIMP 5.40's own words for its actions, from its `Langs/english.lng`, section `[AIMP]`: the
    /// action's hint (`<name>.h`) where it has one, else its caption. AIMP titles a key with no
    /// `Hint` of its own by these (IZOT's `StopBtn` shows "Stop playback", `harness.md` § *Harness
    /// checks*). Play, Pause and the `acMainShow…` actions have no entry there; AIMP 5.40 shows no
    /// tooltip on a key running an `acMainShow…` action (a test skin, 2026-12-15).
    private static let english: [String: String] = [
        "acFormsTogglePlaylistVisibility": "Show/Hide Playlist",
        "acMLCompressDB": "Compress database", "acMLDeleteAll": "Delete all entries",
        "acMLEditBookmark": "Edit bookmark...", "acMLGroupingTreeDeleteSelected": "Delete",
        "acMLGroupingTreeDeleteSelectedPhysically": "Delete physically", "acMLLabelsDialog": "Labels...",
        "acMLMakeReport": "Report...", "acMLMissedFiles": "Find missed files...", "acMLPlayFiles": "Play all",
        "acMLPlayFilesShuffled": "Play shuffled",
        "acMLReloadTagsForSelectedFiles": "Reload tags for selected entries",
        "acMLResetStats": "Reset the stats for all entries",
        "acMLResetStatsForSelectedFiles": "Reset the stats for selected entries",
        "acMLTableDeleteSelected": "Delete selected entries",
        "acMLTableSendFilesToActivePlaylist": "Add to active playlist", "acMainAddFiles": "Add Files",
        "acMainAddFolder": "Add Folder", "acMainAddURL": "Add URL",
        "acMainDSPManagerDSP": "Sound Effects: DSP/VST",
        "acMainDSPManagerEQ": "Sound Effects: Equalizer",
        "acMainOpenFolder": "Open folder",
        "acMoveTo": "Move to...",
        "acOpenFolder": "Open Folder", "acOptionHotkeys": "Hotkeys settings", "acOptionLangs": "Language settings",
        "acOptionSkins": "Interface settings", "acOptions": "Preferences",
        "acPlayableFileCopyFileToClipboard": "Copy file to clipboard",
        "acPlayableFileCopyInfoToClipboard": "Copy file info to clipboard",
        "acPlayableFileCopyToLastPath": "Copy currently playing file into last selected folder",
        "acPlayableFileDeletePhysically": "Physically delete currently playing file",
        "acPlayableFileNextBookmark": "Next bookmark", "acPlayableFilePrevBookmark": "Previous bookmark",
        "acPlayableFileShowFileInfo": "Current file info",
        "acPlayableFileToggleSwitchInPlaylist": "Playing file (on / off)",
        "acPlayerSpeedDecrease": "Speed: decrease", "acPlayerSpeedIncrease": "Speed: increase",
        "acPlayerSpeedResetToDefaults": "Speed: reset to defaults",
        "acPlayerTempoDecrease": "Tempo: decrease",
        "acPlayerTempoIncrease": "Tempo: increase", "acPlayerTempoResetToDefaults": "Tempo: reset to defaults",
        "acPlayerVolumeDown": "Volume -", "acPlayerVolumeUp": "Volume +",
        "acPlaylistDeleteDuplicates": "Remove duplicates",
        "acPlaylistDeleteSelected": "Remove selected files",
        "acPlaylistDeleteSelectedPhysically": "Physically delete selected files",
        "acPlaylistDeleteSelectedPhysicallyWithFolder": "Physically delete selected files with its folders",
        "acPlaylistDeleteSwitchedOff": "Remove disabled files",
        "acPlaylistDeleteSwitchedOffPhysically": "Physically delete disabled files",
        "acPlaylistFocusedItemShowQTE": "File info",
        "acPlaylistInsertToQueueBeginning": "Add to queue beginning",
        "acPlaylistRedo": "Redo",
        "acPlaylistRemoveSelectedFromQueue": "Remove from queue", "acPlaylistRename": "Rename playlist",
        "acPlaylistSaveFew": "Export multiple playlists",
        "acPlaylistSortByDuration": "Sort by duration",
        "acPlaylistSortByTitle": "Sort by displayed text", "acPlaylistSortRandomize": "Sorting: randomize",
        "acPlaylistUndo": "Undo", "acQueueClear": "Clear queue",
        "acSearchAdvanced": "Advanced search", "acSearchQuick": "Quick Search (start / continue)",
        "acSendToTagEditor": "Send to tag editor",
        "acUtilsAudioLibrary": "Music Library",
        "acUtilsTagEditor": "Tag Editor", "acVisualExitFromFullScreen": "Exit From Fullscreen Visualization Mode",
    ]
}
