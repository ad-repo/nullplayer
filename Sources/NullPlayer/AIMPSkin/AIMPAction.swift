/// One of AIMP's named actions (`acPlayerPlay`, `acMainShowPlaylist`…), read once from the name a
/// key's binding, a timer's link or a script gives it. The names are AIMP's own; NullPlayer carries
/// out the ones it has a counterpart for (`AIMPSkinAudioEngineHost`, the window's own in
/// `AIMPSkinMainView`), and any other, `unknown`, is logged once and dropped.
enum AIMPAction: Hashable, Sendable, CustomStringConvertible {
    case playerPlay, playerPause, playerPlayPause, playerStop, playerPrevTrack, playerNextTrack
    case playerShuffle, playerShuffleMode, playerRepeat, playerRepeatPlaylist, playerRepeatTrack
    case playerSeekForward, playerSeekBackward, playerVolumeUp, playerVolumeDown, playerVolumeMute
    case playerOpenFiles, playerOpen, playerRadioCapture, playerRepeatPartAB
    case mainExit, mainAbout, mainMinimize, mainStayOnTop, mainOpenFiles
    case mainDSPManager, mainDSPManagerEQ, mainShowPlaylist, mainShowMusicLibrary, mainShowEqualizer
    case equalizerSwitch, equalizerShow, visualizationShow, visualNext, visualPrev
    case playlistShow, playlistAddFiles, playlistAddFolder, playlistAddURL, playlistFocusedItemShowQTE, playlistOpenFolderWithSelectedFile
    /// AIMP's playlist manager, a window over the skin that NullPlayer lacks: shows or hides a playlist in a
    /// window of its own, and leaves one in the deck be (`AIMPSkinMainView.perform`).
    case playlistManager
    case musicLibraryShow, musicLibraryAddFiles
    case playableFileShowFileInfoAtCursor, playableFileShowQTE
    case playableFileCopyInfoToClipboard, playableFileCopyFileToClipboard
    case sendToTagEditor, utilsTagEditor
    case options, optionSkins, searchQuick, searchAdvanced
    // The controls NullPlayer had no function for, given the maintainer's choice of one
    // (`docs/aimp/control-assignments.md`).
    case playerStopAtEnd, playerPauseOnNextTrack, playerJumpToTime
    case playlistSave, playlistClear, playlistCrop, playlistReverse, playlistSortByArtist, playlistSortByFileName
    case playlistSelectAll, playlistPlayFocused, playlistDeleteDead, playlistShowPlayable
    case playlistQueueSelected, playlistInsertAfterPlaying, playlistCopySelected, playlistReloadTags
    case playlistShowSelectedFile, playlistFindInLibrary
    case playableFileFindInLibrary, playableFileQueue
    /// AIMP's 0–5 mark of the playing file: NullPlayer's rating, in stars.
    case playableFileSetMark(Int)
    case mainAddPlaylist, mainOpenPlaylist
    /// AIMP's Open Folder in New Playlist: NullPlayer's Open Folder, which replaces the playlist.
    /// Every other AIMP folder key adds (`playlistAddFolder`).
    case mainOpenFolderInNewPlaylist
    /// AIMP's DSP manager's sound effects page: NullPlayer's Playback ▸ Effects menu.
    case soundEffectsMenu
    case volumeNormalization, crossfade, gapless
    case visualFullScreen, visualNormal, optionShutdown, optionPlugins, libraryRefresh
    /// EQ Profiles on or off: AIMP's automatic equalizer, which skins bind as `prvEqualizer.Auto`,
    /// not an `ac…` name (`AIMPSkinControl.Input.playerKey`).
    case equalizerAuto
    /// The Mini Player's children (its floating bar, `TrayControlFlow`) kept shown, not only while the
    /// pointer is over it: AIMP's "Pin floating bar", which skins bind as `TrayControl.PinChildren`.
    case miniPlayerPinChildren
    /// NullPlayer's Lyrics window, which a key bound to the skin's lyrics form's `Visible` opens
    /// (`AIMPFormRole.windowStand`): the form itself is not drawn.
    case lyricsShow
    /// A name NullPlayer has no counterpart for, as the skin wrote it.
    case unknown(String)

    /// An action only a press of the user's may ask for: quitting, writing to the clipboard, taking
    /// tracks out of the playlist or adding them to it, recording (its permission prompt, its tag
    /// dialog), and opening a dialog, a panel or Finder. A skin's frame, timer and load scripts run
    /// unasked, and may not, or a timer could open a panel on every tick; nor may the handlers the
    /// pointer runs passing over a control (entering, moving, leaving).
    var needsUserInput: Bool {
        switch self {
        case .mainExit, .playableFileCopyInfoToClipboard, .playableFileCopyFileToClipboard, .playlistCopySelected,
             .playlistClear, .playlistCrop, .playlistDeleteDead,
             .playlistQueueSelected, .playlistInsertAfterPlaying, .playableFileQueue,
             .playerJumpToTime, .playlistSave, .mainAddPlaylist, .mainOpenPlaylist, .playlistShowSelectedFile,
             .playerOpenFiles, .playerOpen, .mainOpenFiles, .playlistAddFiles, .playlistAddFolder, .mainOpenFolderInNewPlaylist, .playlistAddURL,
             .musicLibraryAddFiles, .playlistOpenFolderWithSelectedFile, .playerRadioCapture: true
        default: false
        }
    }

    /// Where it is done. The player does most (`AIMPSkinAudioEngineHost.perform`); the deck's window
    /// does the ones the skin's playlist selection or the pointer's place decides
    /// (`AIMPSkinMainView.perform`), whatever asks for them: a click, a held key, a script or a
    /// timer (`AIMPSkinRuntime.perform`).
    enum Performer {
        case player
        case window
        /// A menu the window opens at the pointer: only over a window on screen.
        case windowMenu
    }

    var performer: Performer {
        switch self {
        case .options, .optionSkins, .optionShutdown, .optionPlugins, .soundEffectsMenu: .windowMenu
        case .visualNext, .visualPrev, .searchQuick, .searchAdvanced, .playlistManager,
             .playlistCrop, .playlistSelectAll, .playlistPlayFocused, .playlistShowPlayable, .playlistQueueSelected,
             .playlistInsertAfterPlaying, .playlistCopySelected, .playlistReloadTags, .playlistShowSelectedFile: .window
        default: .player
        }
    }

    /// Whether NullPlayer does something for it (`performer`). A key for one it does not do is
    /// dimmed and says so (`AIMPSkinLayout.unavailable`).
    var isHandled: Bool {
        switch self {
        case .unknown: false
        default: true
        }
    }

    /// Every action NullPlayer knows: its AIMP name, and the words a key running it shows when hovered
    /// (`tooltip(named:)`): AIMP 5.40's (Play/Pause, Stop playback, Open file(s), measured under Wine)
    /// where NullPlayer does what AIMP does, NullPlayer's own where it does something else (Repeat,
    /// which repeats the playlist where AIMP's repeats the track; the maintainer's assignments).
    private static let table: [(action: AIMPAction, name: String, title: String?)] = [
        (.playerPlay, "acPlayerPlay", "Play"), (.playerPause, "acPlayerPause", "Pause"),
        (.playerPlayPause, "acPlayerPlayPause", "Play/Pause"), (.playerStop, "acPlayerStop", "Stop playback"),
        (.playerPrevTrack, "acPlayerPrevTrack", "Previous track"), (.playerNextTrack, "acPlayerNextTrack", "Next track"),
        (.playerShuffle, "acPlayerShuffle", "Shuffle"), (.playerShuffleMode, "acPlayerShuffleMode", nil),
        (.playerRepeat, "acPlayerRepeat", "Repeat"), (.playerRepeatPlaylist, "acPlayerRepeatPlaylist", nil),
        (.playerRepeatTrack, "acPlayerRepeatTrack", nil),
        (.playerSeekForward, "acPlayerSeekForward", "Seek forward"), (.playerSeekBackward, "acPlayerSeekBackward", "Seek backward"),
        (.playerVolumeUp, "acPlayerVolumeUp", nil), (.playerVolumeDown, "acPlayerVolumeDown", nil),
        (.playerVolumeMute, "acPlayerVolumeMute", "Mute"),
        (.playerOpenFiles, "acPlayerOpenFiles", nil), (.playerOpen, "acPlayerOpen", nil),
        (.playerRadioCapture, "acPlayerRadioCapture", "Record"), (.playerRepeatPartAB, "acPlayerRepeatPartAB", "Repeat A–B"),
        (.mainExit, "acMainExit", "Exit"), (.mainAbout, "acMainAbout", nil), (.mainMinimize, "acMainMinimize", "Minimize"),
        (.mainStayOnTop, "acMainStayOnTop", "Stay on top"), (.mainOpenFiles, "acMainOpenFiles", "Open file(s)"),
        (.mainDSPManager, "acMainDSPManager", "Sound effects"), (.mainDSPManagerEQ, "acMainDSPManagerEQ", nil),
        (.mainShowPlaylist, "acMainShowPlaylist", nil), (.mainShowMusicLibrary, "acMainShowMusicLibrary", nil),
        (.mainShowEqualizer, "acMainShowEqualizer", nil),
        (.equalizerSwitch, "acEqualizerSwitch", "Equalizer on / off"), (.equalizerShow, "acEqualizerShow", nil),
        (.visualizationShow, "acVisualizationShow", nil),
        (.visualNext, "acVisualNext", "Next visualization"), (.visualPrev, "acVisualPrev", "Previous visualization"),
        (.playlistShow, "acPlaylistShow", nil),
        (.playlistManager, "acPlaylistManager", nil), (.playlistAddFiles, "acPlaylistAddFiles", nil),
        (.playlistAddFolder, "acPlaylistAddFolder", nil), (.playlistAddURL, "acPlaylistAddURL", nil),
        (.playlistFocusedItemShowQTE, "acPlaylistFocusedItemShowQTE", nil),
        (.playlistOpenFolderWithSelectedFile, "acPlaylistOpenFolderWithSelectedFile", nil),
        (.musicLibraryShow, "acMusicLibraryShow", nil), (.musicLibraryAddFiles, "acMLAddFiles", nil),
        (.playableFileShowFileInfoAtCursor, "acPlayableFileShowFileInfoAtCursor", nil),
        (.playableFileShowQTE, "acPlayableFileShowQTE", nil),
        (.playableFileCopyInfoToClipboard, "acPlayableFileCopyInfoToClipboard", nil),
        (.playableFileCopyFileToClipboard, "acPlayableFileCopyFileToClipboard", nil),
        (.sendToTagEditor, "acSendToTagEditor", nil), (.utilsTagEditor, "acUtilsTagEditor", nil),
        (.options, "acOptions", nil), (.optionSkins, "acOptionSkins", nil),
        (.searchQuick, "acSearchQuick", nil), (.searchAdvanced, "acSearchAdvanced", nil),
        (.playerStopAtEnd, "acPlayerStopAtEnd", "Stop after the current track"),
        (.playerPauseOnNextTrack, "acPlayerPauseOnNextTrack", "Pause after the current track"),
        (.playerJumpToTime, "acPlayerJumpToTime", "Jump to time"),
        (.playlistSave, "acPlaylistSave", "Save playlist"), (.playlistClear, "acPlaylistDeleteAll", "Clear playlist"),
        (.playlistCrop, "acPlaylistDeleteNonSelected", "Remove all but selected"),
        (.playlistReverse, "acPlaylistReverse", "Reverse playlist"),
        (.playlistSortByArtist, "acPlaylistSortByArtist", "Sort by artist"),
        (.playlistSortByFileName, "acPlaylistSortByFileName", "Sort by file name"),
        (.playlistSelectAll, "acPlaylistSelectAll", "Select all"), (.playlistPlayFocused, "acPlaylistPlayFocusedItem", "Play"),
        (.playlistDeleteDead, "acPlaylistDeleteNonExists", "Remove missing files"),
        (.playlistShowPlayable, "acPlaylistShowPlayable", "Show the playing track"),
        (.playlistQueueSelected, "acPlaylistAddSelectedToQueue", "Add to queue"),
        (.playlistInsertAfterPlaying, "acPlaylistInsertAfterPlayingItem", "Play next"),
        (.playlistCopySelected, "acPlaylistCopySelectedToClipboard", "Copy"),
        (.playlistReloadTags, "acPlaylistReloadTags", "Reload tags"),
        (.playlistShowSelectedFile, "acSendToAudioConverter", "Show in Finder"),
        (.playlistFindInLibrary, "acPlaylistFindInML", "Find in music library"),
        (.playableFileFindInLibrary, "acPlayableFileFindInML", "Find in music library"),
        (.playableFileQueue, "acPlayableFileAddBookmark", "Add to queue"),
        (.playableFileSetMark(0), "acPlayableFileSetMark0", "Clear rating"),
        (.playableFileSetMark(1), "acPlayableFileSetMark1", "Rate 1"), (.playableFileSetMark(2), "acPlayableFileSetMark2", "Rate 2"),
        (.playableFileSetMark(3), "acPlayableFileSetMark3", "Rate 3"), (.playableFileSetMark(4), "acPlayableFileSetMark4", "Rate 4"),
        (.playableFileSetMark(5), "acPlayableFileSetMark5", "Rate 5"),
        (.mainAddPlaylist, "acMainAddPlaylist", "Add playlist"), (.mainOpenPlaylist, "acMainOpenPlaylist", "Open playlist"),
        (.mainOpenFolderInNewPlaylist, "acMainOpenFolderInNewPlaylist", "Open folder"),
        (.volumeNormalization, "acMainDSPManagerVolumeNormalization", "Volume normalization"),
        (.soundEffectsMenu, "acMainDSPManagerSoundEffects", "Sound effects"),
        (.crossfade, "acMainDSPManagerCrossMixing", "Crossfade"), (.gapless, "acMainDSPManagerSilenceRemover", "Gapless playback"),
        (.visualFullScreen, "acVisualFullScreen", "Full screen visualization"), (.visualNormal, "acVisualNormal", nil),
        (.optionShutdown, "acOptionShutdown", "Sleep timer"), (.optionPlugins, "acOptionPlugins", "Visualizations"),
        (.libraryRefresh, "acPlaylistFindNewFiles", "Refresh library"),
        // Not an action name AIMP has: `init` never reads it (no `ac`), the trace prints it.
        (.equalizerAuto, "prvEqualizer.Auto", "Automatic equalizer"),
        (.miniPlayerPinChildren, "TrayControl.PinChildren", "Pin floating bar"),
        (.lyricsShow, "LyricsFrame.Visible", "Lyrics"),
    ]
    private static let byName = Dictionary(uniqueKeysWithValues: table.map { ($0.name, $0.action) })
    private static let entries = Dictionary(uniqueKeysWithValues: table.map { ($0.action, (name: $0.name, title: $0.title)) })

    /// The action an AIMP name (`ac…`) names; nil for anything else a binding reads (a provider, a
    /// counter, a form).
    init?(_ name: String) {
        guard name.hasPrefix("ac") else { return nil }
        self = Self.byName[name] ?? Self.aliases[name] ?? .unknown(name)
    }

    /// Other names AIMP gives the same actions: its forms' playlist toggle, AIMP 3's audio library
    /// (the music library), the playing file's information, the main menu's adding to the playlist
    /// (AIMP Modern v3.63's File menu).
    private static let aliases: [String: AIMPAction] = [
        "acFormsTogglePlaylistVisibility": .mainShowPlaylist, "acUtilsAudioLibrary": .mainShowMusicLibrary,
        "acPlayableFileShowFileInfo": .playableFileShowQTE,
        "acMainAddFiles": .playlistAddFiles, "acMainAddFolder": .playlistAddFolder, "acMainAddURL": .playlistAddURL,
        // The maintainer's choices for AIMP actions NullPlayer has no own counterpart for
        // (`docs/aimp/control-assignments.md`): NullPlayer has one playlist, so AIMP's playlist tabs
        // step the tracks and its playlist manager is the playlist window; it has no separate queue,
        // bookmarks or converter.
        "acPlaylistNext": .playerNextTrack, "acPlaylistNextAndPlay": .playerNextTrack,
        "acPlaylistPrev": .playerPrevTrack, "acPlaylistPrevAndPlay": .playerPrevTrack, "acPlaylistPlayPrevious": .playerPrevTrack,
        "acQueueManager": .playlistManager, "acHelp": .mainAbout,
        "acPlaylistNew": .playlistClear, "acPlaylistClose": .playlistClear,
        "acPlaylistCloseOthers": .playlistCrop, "acPlaylistSaveAsTrackList": .playlistSave,
        "acUtilsAudioConverter": .playlistOpenFolderWithSelectedFile, "acPlayableFileFolder": .playlistOpenFolderWithSelectedFile,
        "acCopyTo": .playlistShowSelectedFile, "acMLPlaySelectedFiles": .playlistPlayFocused,
        "acPlaylistAddSelectedToBookmarks": .playlistQueueSelected, "acMainBookmarksManager": .mainShowMusicLibrary,
        "acMLReloadTagsForAllFiles": .libraryRefresh, "acPlaylistReloadFromPreimage": .libraryRefresh,
        // AIMP's capture of one track is NullPlayer's one recorder (`AudioRecorder`).
        "acPlayerRadioCaptureSingleTrack": .playerRadioCapture,
        "acMainOpenFolder": .playlistAddFolder, "acPlayerCrossMixing": .crossfade, "acPlayerAutoJumpToNextTrack": .gapless,
        "acOptionHotkeys": .options, "acOptionLangs": .options,
        // AIMP's Minimize to tray (GrooveM2's menu item, Soot's key) is Minimize All; rationale in docs/aimp/control-assignments.md.
        "acFormsToggleTrayControlVisibility": .mainMinimize,
    ]

    /// The name as AIMP writes it, which the action trace and the harness print.
    var name: String {
        if case .unknown(let name) = self { return name }
        return Self.entries[self]?.name ?? ""
    }

    /// The words the table gives it, NullPlayer's where it does something other than AIMP's (`Repeat`
    /// for `acPlayerRepeat`); nil where the table has none, and then `tooltip(named:)` takes AIMP 5.40's
    /// from `english`, by the name the skin wrote (an alias's words are under its own name).
    var title: String? { Self.entries[self]?.title }

    var description: String { name }
}
