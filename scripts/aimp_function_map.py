#!/usr/bin/env python3
"""The function map's rows from aimp_demand.sh's output.

  scripts/aimp_function_map.py <demand.tsv> <rows.md> [docs/aimp/control-assignments.md]

Writes one table row per feature (kind, name, reach, NullPlayer counterpart, status, oracle, note)
for skills/aimp-skin-guide/reference/function-map.md, ordered by kind then reach. A row's
counterpart, status, oracle and note are the first of `NOTES` below whose (kind, fnmatch pattern)
matches it, whatever the feature's measured state: a decision about a feature (wired, checked in
AIMP 5.40, answered only in part) is recorded there, then the map regenerated. Two exceptions: a
`mapped` note says NullPlayer answers the feature, so it never applies to one the index finds
unanswered; and a feature no note matches takes its kind's default, `HOME` (mapped) when answered,
`UNANSWERED` when not. Paste the output over the map's rows; aimp_demand.sh --check guards them.

Given the control-assignments doc, its measured column (*Skins*, the map's reach) is rewritten in
place from the same input; its other columns are the maintainer's decisions and are left alone.
"""
import fnmatch, sys

S = "seen 5.40"
# Where an answered feature with no note of its own is answered.
HOME = {"action": "`AIMPSkinAudioEngineHost.perform`", "provider": "dataflow (`AIMPSkinSource`)", "menu": "`AIMPSkinPopup`"}
# (counterpart, status, oracle, note); matched by fnmatch on (kind, name), first wins.
NOTES = [
 # Answered, and named by a broader pattern below (an assignment, or its unanswered neighbours): first.
 *[(k, n, (HOME[k], "mapped", "unverified", "")) for k, n in [
   ("action", "acMainDSPManager"), ("action", "acMainDSPManagerEQ"),
   ("action", "acPlaylistAddFiles"), ("action", "acPlaylistAddFolder"), ("action", "acPlaylistAddURL"),
   ("action", "acPlaylistFocusedItemShowQTE"), ("action", "acPlaylistOpenFolderWithSelectedFile"), ("action", "acPlaylistShow"),
   ("action", "acMainOpenFiles"), ("action", "acMLAddFiles"),
   ("provider", "prvMusicLibraryManager.GroupingPresets"), ("provider", "prvMusicLibraryManager.BackgroundTaskCount"),
   ("provider", "prvVisual.LevelL"), ("provider", "prvVisual.LevelR"), ("provider", "prvPlayerState.Progress"),
   ("provider", "prvPlaylistManager.ActivePlaylistName"), ("provider", "prvQFI.FileInfo"), ("provider", "prvCustomVolume.Result")]],
 # Assigned by the maintainer, 2026-12-11 (`docs/aimp/control-assignments.md`): ahead of the notes below, so they win.
 ("action", "acMLReloadTagsForAllFiles", ("library rescan (`MediaLibrary.rescanWatchFolders`)", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`); questioned in review, kept, may change (`SKILL.md` § *Assigned controls*)")),
 ("action", "acPlaylistReloadFromPreimage", ("library rescan (`MediaLibrary.rescanWatchFolders`)", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`); questioned in review, kept, may change (`SKILL.md` § *Assigned controls*)")),
 ("action", "acOptionShutdown", ("Sleep Timer menu (`ContextMenuBuilder.buildSleepTimerMenu`)", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("action", "acPlayerStopAtEnd", ("`SleepTimerManager.startEndOfTrack(action: .stop)`", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`); a second press cancels")),
 ("action", "acPlayerPauseOnNextTrack", ("`SleepTimerManager.startEndOfTrack(action: .pause)`", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`); a second press cancels")),
 ("action", "acPlaylistNext*", ("next track", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`): NullPlayer has one playlist")),
 ("action", "acPlaylistPrev*", ("previous track", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`): NullPlayer has one playlist")),
 ("action", "acPlaylistNew", ("clear playlist (`AudioEngine.clearPlaylist`)", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("action", "acPlaylistPlayPrevious", ("previous track", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("action", "acPlayerRepeatPartAB", ("Repeat (`AudioEngine.repeatEnabled`)", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`): NullPlayer's repeat is the whole playlist; it has no A–B or repeat-one; questioned in review, kept, may change (`SKILL.md` § *Assigned controls*)")),
 ("action", "acFormsToggleTrayControlVisibility", ("the skin's Mini Player (`AIMPSkinMainWindowController.showMiniPlayer`), else Minimize All", "mapped", "unverified", "the maintainer's assignment, 2026-12-11, revised 2026-12-18 for ad-repo/nullplayer#1050 (`docs/aimp/control-assignments.md`): AIMP's Minimize to tray")),
 ("action", "acHelp", ("About nullPlayer (`AppDelegate.showAbout`)", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("action", "acOptionPlugins", ("Visualizations menu", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("action", "acOption[HL]*", ("NullPlayer's player menu", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`); questioned in review, kept, may change (`SKILL.md` § *Assigned controls*)")),
 ("action", "acPlayableFileFind*", ("opens the library (`WindowManager.showMediaLibrary`)", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`); the browser is not yet pointed at the track")),
 ("action", "acPlaylistFindInML", ("opens the library (`WindowManager.showMediaLibrary`)", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`); the browser is not yet pointed at the track")),
 ("action", "acMainDSPManagerSoundEffects", ("Playback ▸ Effects menu", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("action", "acMainDSPManagerCrossMixing", ("Sweet Fades on/off", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("action", "acMainDSPManagerSilenceRemover", ("Gapless Playback on/off", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("action", "acMainDSPManagerVolumeNormalization", ("Volume Normalization on/off", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("action", "acPlayerCrossMixing", ("Sweet Fades on/off", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("action", "acPlayerAutoJumpToNextTrack", ("Gapless Playback on/off", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("action", "acUtilsAudioConverter", ("Show in Finder (playing)", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("action", "acPlayableFileFolder", ("Show in Finder (playing)", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("action", "acSendToAudioConverter", ("Show in Finder (selected)", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`); questioned in review, kept, may change (`SKILL.md` § *Assigned controls*)")),
 ("action", "acCopyTo", ("Show in Finder (selected)", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("action", "*Bookmark*", ("Add to Queue / the library window", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`): NullPlayer has no bookmarks")),
 ("action", "acPlayableFileSetMark*", ("`TrackRatingService`", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`): stars; 0 clears")),
 ("action", "acPlayerJumpToTime", ("a typed time (`AIMPSkinAudioEngineHost.askJumpToTime`)", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("action", "acPlaylistFindNewFiles", ("library rescan (`MediaLibrary.rescanWatchFolders`)", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("action", "acPlaylist*", ("the skin's playlist (`AIMPSkinPlaylistMenuTarget`, `AudioEngine`)", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("action", "acMainOpenPlaylist", ("open playlist (`PlaylistMenuBuilder.promptLoadPlaylist`)", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("action", "acMainOpenFolder", ("the playlist's Add Directory… (`PlaylistMenuBuilder.promptAddDirectory`): adds", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("action", "acMainOpenFolderInNewPlaylist", ("NullPlayer's Open Folder: replaces the playlist", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("action", "acMainAddPlaylist", ("add a playlist (`PlaylistMenuBuilder.promptAddPlaylist`)", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("action", "acQueueManager", ("the playlist window", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`): NullPlayer's queue is the playlist")),
 ("action", "acML*", ("Refresh Library / play selected", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("action", "acVisualFullScreen", ("Visualizations window full screen (`WindowManager.showProjectMFullscreen`)", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("action", "acVisualNormal", ("leaves full screen (`WindowManager.toggleProjectMFullscreen`)", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("provider", "prvTrueBass*", ("WOW effect's TruBass (`WMPWOWController.setMenuLevel`)", "mapped", S, "the maintainer's assignment (`docs/aimp/control-assignments.md`); the wheel over IZOT's TrueBassSlider sets `[AIMPSoundOut.DSP] TrueBass` in AIMP 5.40")),
 ("provider", "prvEnhancer*", ("WOW effect's WOW level (`WMPWOWController.setMenuLevel`)", "mapped", S, "the maintainer's assignment (`docs/aimp/control-assignments.md`); Kenwood KX-800's ENHANCER knob sets `[AIMPSoundOut.DSP] Enhancer` in AIMP 5.40")),
 ("provider", "prvBookmarks*", ("the playlist menu", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("provider", "prvVisual.ContextMenu", ("Visualizations menu", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("provider", "prvVisual.FullScreen", ("Visualizations window full screen", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("provider", "prvVisual", ("Visualizations window", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("provider", "prvPlaylistManager.Action", ("the playlist window", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("provider", "prvEqualizer.Curve", ("opens the Equalizer window", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("provider", "prvEqualizer.Preset", ("EQ presets menu; read as text, the preset the EQ is set to (`AudioEngine.matchingEQPreset`, else \"Custom\")", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`); AIMP 5.40 names its flat default \"General\", NullPlayer \"Flat\"")),
 ("provider", "prvEqualizer.Auto", ("EQ Profiles on/off (`EQProfileStore.isEnabled`)", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("provider", "prvEqualizer.Band*", ("EQ bands, read 0–100 (`AIMPSkinSource.equalizerBand`)", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("provider", "prvSpeed*", ("speed, read 0–100", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("provider", "prvPitch*", ("pitch, read 0–100", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("provider", "prvTempo*", ("tempo, read 0–100", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("provider", "prvEqualizer.Enabled", ("EQ on/off", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("provider", "prvEqualizer.Preamp", ("EQ preamp, read 0–100", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("menu", "pmStopOptions", ("Sleep Timer menu", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("menu", "pmPlaylistList", ("the library source's playlists, the open one checked; the playlist menu where it has none", "mapped", "seen 5.40", "it lists its playlists under W10's key, the open one bold (#1240)")),
 ("menu", "pmPlaylist[TL]*", ("the playlist menu", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`): NullPlayer has one playlist")),
 ("menu", "pmNewPlaylist", ("the playlist menu", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("menu", "pmPlayingFileBookmarks", ("the playlist menu", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("menu", "pmUtilities", ("Edit Tags…, Show in Finder", "mapped", S, "the maintainer's assignment (`docs/aimp/control-assignments.md`); AIMP's: Tag Editor, Audio Converter")),
 ("menu", "pmJump", ("the window's quick search", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("menu", "pmDisplay", ("the visualization display's menu: its modes, then Visualizations", "mapped", S, "the maintainer's assignment (`docs/aimp/control-assignments.md`), 2026-12-11, corrected: the `PopupMenu` of a skin's `VisualDisplay` and level meters, AIMP 5.40's visualization menu on 4X; not offered on a spectrum or level meter, 2026-12-23")),
 ("menu", "pmOpenVariants", ("Add Files…, Add Directory…, Open Playlist…", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("menu", "pmQuickOptions", ("NullPlayer's player menu", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`); questioned in review, kept, may change (`SKILL.md` § *Assigned controls*)")),
 ("action", "acPlayerPlay", ("`AIMPSkinAudioEngineHost.perform`", "mapped", S, "Kenwood KX-800: starts the deck in both")),
 ("action", "acPlayerStop", ("`AIMPSkinAudioEngineHost.perform`", "mapped", S, "Kenwood KX-800: stops in both")),
 ("action", "acEqualizerSwitch", ("EQ on/off (`AudioEngine`)", "mapped", S, "Kenwood KX-800: AIMP latches the switch, opens no window")),
 ("action", "acSearchQuick", ("`AIMPSkinMainView.perform`", "mapped", "unverified", "types into the window's search box, when it has one")),
 ("action", "acSearchAdvanced", ("`AIMPSkinMainView.perform`", "mapped", "unverified", "")),
 ("action", "acOptions", ("`AIMPSkinMainView.perform`", "mapped", "unverified", "opens NullPlayer's menu (`contextMenu()`)")),
 ("action", "acOptionSkins", ("`AIMPSkinMainView.perform`", "mapped", "unverified", "opens the AIMP skins menu (`ContextMenuBuilder.buildAIMPSkinsMenu`)")),
 ("action", "acVisualNext", ("`AIMPSkinMainView.perform`", "mapped", "unverified", "steps the visualization screen (`AIMPSkinRuntime.stepVisual`)")),
 ("action", "acVisualPrev", ("`AIMPSkinMainView.perform`", "mapped", "unverified", "steps the visualization screen (`AIMPSkinRuntime.stepVisual`)")),
 ("action", "acPlayerRadioCapture*", ("`AudioRecorder` (`AIMPSkinAudioEngineHost.perform`)", "mapped", "unverified", "records what NullPlayer plays (`AudioRecorder`, a tap on the app's output at line level); Stop encodes it and opens the tag dialog; the maintainer's assignment, 2026-12-12")),
 ("action", "acOptionShutdown", ("`SleepTimerManager`", "mappable", "unverified", "AIMP's scheduler; NullPlayer's sleep timer pauses or stops (timed, end of track, end of queue), never shuts down")),
 ("action", "acPlayerStopAtEnd", ("`SleepTimerManager.startEndOfTrack(action: .stop)`", "mappable", "unverified", "")),
 ("action", "acPlayerPauseOnNextTrack", ("`SleepTimerManager.startEndOfTrack(action: .pause)`", "mappable", "unverified", "")),
 ("action", "acPlaylist[NP][er]*", ("one playlist", "won't", "unverified", "next/previous playlist tab: NullPlayer has one playlist")),
 ("action", "acPlaylistManager", ("one playlist", "won't", "unverified", "")),
 ("action", "acPlaylistNew", ("one playlist", "won't", "unverified", "")),
 ("action", "acPlaylistClose*", ("one playlist", "won't", "unverified", "")),
 ("action", "acPlaylistRename", ("one playlist", "won't", "unverified", "")),
 ("action", "acPlaylistSave*", ("`PlaylistMenuBuilder` (save playlist)", "mappable", "unverified", "")),
 ("action", "acMainAddPlaylist", ("open playlist (`PlaylistMenuBuilder`)", "mappable", "unverified", "")),
 ("action", "acMainOpenPlaylist", ("open playlist (`PlaylistMenuBuilder`)", "mappable", "unverified", "")),
 ("action", "acPlayerRepeatPartAB", ("—", "gap", "unverified", "A–B repeat: NullPlayer has none")),
 ("action", "acPlaylistShowPlayable", ("playlist window", "mappable", "unverified", "scroll the playlist to the playing track")),
 ("action", "acHelp", ("—", "won't", "unverified", "AIMP's help file")),
 ("action", "acUtilsAudioConverter", ("—", "gap", "unverified", "Utilities ▸ Audio Converter (seen in AIMP 5.40's main menu)")),
 ("action", "acSendToAudioConverter", ("—", "gap", "unverified", "")),
 ("action", "acVisualFullScreen", ("visualization window (`visualizations`)", "mappable", "unverified", "")),
 ("action", "acVisualNormal", ("visualization window (`visualizations`)", "mappable", "unverified", "")),
 ("action", "acOptionPlugins", ("—", "won't", "unverified", "AIMP plugins")),
 ("action", "acOptionHotkeys", ("—", "won't", "unverified", "")),
 ("action", "acOptionLangs", ("—", "won't", "unverified", "")),
 ("action", "acPlayableFileSetMark*", ("library ratings", "mappable", "unverified", "AIMP's 0–5 mark of the playing file")),
 ("action", "acQueue*", ("play queue (`TrackVerb`)", "mappable", "unverified", "")),
 ("action", "acPlaylist*Queue", ("play queue (`TrackVerb`)", "mappable", "unverified", "")),
 ("action", "acMainOpenFolder*", ("add folder (`acMainAddFolder`'s path)", "mappable", "unverified", "")),
 ("action", "acPlayableFileFindInML", ("library browser search", "mappable", "unverified", "")),
 ("action", "acPlaylistFindInML", ("library browser search", "mappable", "unverified", "")),
 ("action", "acMainDSPManagerVolumeNormalization", ("ReplayGain (`AudioEngine+TrackEnd`)", "mappable", "unverified", "")),
 ("action", "acMainDSPManager*", ("—", "gap", "unverified", "DSP manager pages NullPlayer lacks (effects, cross-mixing, silence remover)")),
 ("action", "*Bookmark*", ("—", "gap", "unverified", "AIMP bookmarks")),
 # Where no key acts on it: a key's press or right click is the playlist menu (the assignment above), a read is 0.
 ("provider", "prvBookmarks*", ("—", "gap", "unverified", "read where no key acts on it, which reads 0; on a key it opens the playlist menu (the maintainer's assignment)")),
 ("provider", "prvVisual.DisplayValue", ("the visualization display's mode (`AIMPSkinSource.visualizationOn`)", "mapped", "unverified", "1 while the display runs a mode, 0 while off, AIMP's default (A75)")),
 ("provider", "prvVisual.ContextMenu", ("visualization menu", "partial", "unverified", "a right-click on a skin's visualization opens NullPlayer's player menu")),
 ("provider", "prvVisual*", ("visualization window (`visualizations`)", "mappable", "unverified", "")),
 ("provider", "prvPlayingFileInfo.Source", ("the track's source (file, stream)", "mapped", "unverified", "0 for a file, 1 for a stream (`PlayerPin.stream`); A4 Negative hides its rating for a stream (A112)")),
 ("provider", "prvPlaylistManager*", ("one playlist", "won't", "unverified", "")),
 ("provider", "prvMusicLibraryManager*", ("`LocalFileDiscovery` scanning", "partial", "unverified", "the browser shows its own sources and scan state")),
 ("provider", "prvEnhancer*", ("—", "gap", S, "Kenwood KX-800's ENHANCER knob sets `[AIMPSoundOut.DSP] Enhancer` in AIMP 5.40; NullPlayer draws it locked (`AIMPSkinLayout+Controls.swift`)")),
 ("provider", "prvTrueBass*", ("—", "gap", S, "the wheel over IZOT's TrueBassSlider sets `[AIMPSoundOut.DSP] TrueBass` 0 → 0.1 in AIMP 5.40; NullPlayer draws it locked")),
 # Named one by one: a broad pattern would also catch prvEqualizer.* (E), which the EQ rows below answer.
 *[("provider", f"prv{e}*", (f"{e.lower()} (`SoundEffectsController.setMix`)", "mapped", "unverified", f"NullPlayer's {e.lower()} (Playback ▸ Effects), the knob as its mix, 0 off; the maintainer's assignment, 2026-12-12")) for e in ("Reverb", "Echo", "Chorus", "Flanger")],
 ("provider", "prvEqualizer.Band*", ("EQ bands (`AIMPSkinHostState.eqBand`)", "partial", "unverified", "a band's slider moves the EQ; a band read as a value (a commutator's input) reads 0")),
 ("provider", "prvEqualizer.Preset", ("EQ profiles (`eq-profiles`)", "mappable", "unverified", "")),
 ("provider", "prvEqualizer.Curve", ("EQ bands", "partial", "unverified", "an `EqualizerDisplay` draws NullPlayer's curve; its `Action` link to the curve is not followed")),
 ("provider", "prvEqualizer", ("EQ bands and preamp, through the script bridge (`HostObject.Kind.equalizer`)", "mapped", "unverified", "a script's `FindObject('prvEqualizer')`, its `BandValue<n>` and `PreampValue`")),
 ("provider", "prvSleepTime*", ("`SleepTimerManager`", "mapped", "unverified", "a timed timer's seconds left (`Time`, `DisplayValue`); `State` is the enabled flag and `Flashing` the even-second dark phase of its colons (`PlayerPin.sleepTimer`, `sleepTimerOn`, `sleepTimerFlash`, A111, A114)")),
 ("provider", "prvScheduler.Task", ("`SleepTimerManager`", "mappable", "unverified", "the scheduled task's name, a hint: reads nothing")),
 ("provider", "prvScheduler*", ("`SleepTimerManager`", "mapped", "unverified", "a timed timer's seconds left (`Time`, `DisplayValue`); `State` is the enabled flag and `Flashing` the even-second dark phase of its colons (`PlayerPin.sleepTimer`, `sleepTimerOn`, `sleepTimerFlash`, A111, A114)")),
 ("provider", "prvQueue*", ("play queue (`TrackVerb`)", "mappable", "unverified", "")),
 ("provider", "prvQFI*", ("the QFI form is not opened", "won't", "unverified", "")),
 ("provider", "prv[SPT][a-z]*.Progress", ("speed, pitch, tempo", "partial", "unverified", "the knob moves them; `Progress` read as a value reads 0")),
 ("provider", "prvLocalization*", ("—", "won't", "unverified", "")),
 ("provider", "prvScrobbler*", ("—", "gap", "unverified", "Last.fm")),
 ("menu", "pmMainMenu", ("NullPlayer's player menu (`contextMenu()`)", "partial", S, "AIMP's: About, Help, Open files, Open folder, Scheduler, Sound Effects, Lyrics Box, Music Library, Playlist, Utilities ▸ Tag Editor / Audio Converter, Preferences, Plugins, Skins, Hotkeys, Exit")),
 ("menu", "pmStopOptions", ("sleep timer menu (`ContextMenuBuilder`)", "mappable", "unverified", "opens the player menu today")),
 ("menu", "pmPlaylistList", ("the library source's playlists, the open one checked; the playlist menu where it has none", "mapped", "seen 5.40", "it lists its playlists under W10's key, the open one bold (#1240)")),
 ("menu", "pmPlaylist[TL]*", ("one playlist", "won't", "unverified", "")),
 # Answered by the library menu NullPlayer opens (`AIMPSkinMainWindowController.popupMenu`, `.library`): two of
 # AIMP's items. Before the broad pattern, which marks the library browser's own menus won't.
 ("menu", "pmMLMisc", ("library menu (`AIMPSkinMainWindowController.popupMenu`)", "partial", "unverified", "adds files or folders, and rescans the library; AIMP's menu has more")),
 ("menu", "pmMLMainMenu", ("library menu (`AIMPSkinMainWindowController.popupMenu`)", "partial", "unverified", "adds files or folders, and rescans the library; AIMP's menu has more")),
 ("menu", "pmML*", ("library browser's own", "won't", "unverified", "review round 4, open item 1")),
 ("menu", "pmUtilities", ("tag editor (`EditTagsPanel`)", "mappable", S, "AIMP's: Tag Editor, Audio Converter")),
 ("menu", "*ControlMenu", ("—", "gap", "unverified", "a `PopupMenu` the control's right click never opens: its `ContextMenu` action takes the click (`AIMPSkinControl+Input`)")),
 ("menu", "pmMisc", ("`AIMPSkinPopup`", "partial", "unverified", "not opened where a `ContextMenu` action takes the control's right click")),
 ("menu", "pmJump", ("—", "gap", "unverified", "a dimmed key: it opens nothing (`AIMPSkinPopup.unavailable`), not the player menu in its place")),
 ("menu", "pmQuickOptions", ("NullPlayer's player menu (`contextMenu()`)", "partial", "unverified", "where the key is live it opens NullPlayer's player menu; a dimmed key opens nothing (`AIMPSkinPopup.unavailable`)")),
 ("menu", "unavailable", ("—", "won't", "unverified", "an AIMP 3.0 or AIMP 2 key's menu resolved to one NullPlayer has nothing like")),
 ("menu", "(unnamed)", ("NullPlayer's player menu", "partial", "unverified", "an AIMP 3.0 or AIMP 2 key, or a skin menu's item, whose menu the reader resolved to the player menu")),
 ("field", "*()", ("—", "gap", "unverified", "a call AIMP does not have: it reads as its first argument")),
 ("field", "*", ("—", "gap", "unverified", "reads empty")),
 ("script-member", "copytoclipboard", ("—", "gap", "unverified", "the host bridge drops `CopyToClipboard` (`AIMPSkinScript+HostBridge`): a script's copy does nothing")),
 ("form", "qfi", ("—", "gap", "unverified", "AIMP's quick file info card")),
 ("form", "traycontrol", ("the Mini Player, in the deck's place (`AIMPSkinMainWindowController.showMiniPlayer`)", "mapped", "unverified", "shown by Minimize, the tray toggle and the context menu (ad-repo/nullplayer#1050)")),
 ("form", "traycontrolflow", ("the Mini Player's child, beside it while the pointer is over it or pinned (`AIMPSkinFormWindowMaterializer.update`)", "mapped", "seen 5.40", "Red House's floating bar (ad-repo/nullplayer#1050)")),
 ("form", "traycontrol*", ("—", "gap", "unverified", "the tray mini player")),
 ("form", "dropwheel", ("—", "gap", "unverified", "AIMP's drag-and-drop wheel")),
 ("form", "*lyrics*", ("NullPlayer's Lyrics window (`AIMPFormRole.windowStand`)", "mapped", "unverified", "its key opens and closes the Lyrics window; a form docked in the deck (Telos) is the deck's")),
 ("form", "contextmenu", ("—", "won't", "unverified", "a skinned context menu; NullPlayer's menus are the system's")),
]
UNANSWERED = {
 "menu": ("NullPlayer's player menu", "partial", "unverified", ""),
}
ORDER = ["action", "provider", "menu", "field", "form", "script-member"]


def lookup(kind, name, answered):
    # An unanswered feature takes no `mapped` note: NullPlayer answers only what it has.
    notes = NOTES if answered else [row for row in NOTES if row[2][1] != "mapped"]
    for k, pat, n in notes:
        if k == kind and fnmatch.fnmatchcase(name, pat):
            return n
    return (HOME[kind], "mapped", "unverified", "") if answered else UNANSWERED.get(kind, ("—", "gap", "unverified", ""))


def include(kind, name, answered):
    if kind in ("hint", "load", "host-call"): return False
    if not answered: return True
    return kind in ("action", "provider") or (kind == "menu" and name.startswith("pm"))


demand, out = sys.argv[1], sys.argv[2]
with open(demand, encoding="utf-8") as f:
    rows = [line.rstrip("\n").split("\t") for line in f][1:]
# A feature's rows, one per implemented state (yes, no, player-menu). One answered in some skins and
# not in others is listed by the skins where it is not, with the others counted as answered elsewhere.
states = {}
for kind, name, impl, skins, uses, unanswered, _samples in rows:
    states.setdefault((kind, name), []).append((impl, int(skins), int(uses), int(unanswered)))
features = []  # (kind, name, answered, skins, uses, skins answered elsewhere)
for (kind, name), st in states.items():
    yes = [(s, u) for i, s, u, _ in st if i == "yes"]
    no = [(s, u) for i, s, u, _ in st if i != "yes"]
    if not include(kind, name, not no): continue
    if kind not in ORDER: sys.exit(f"{kind}: a kind of feature the map does not order; add it to ORDER")
    # A skin can leave a feature unanswered in two states (no, player-menu): demand.tsv's union counts it once.
    skins = next((n for i, _, _, n in st if i != "yes"), 0) if no else yes[0][0]
    uses = sum(u for _, u in (no or yes))
    features.append((kind, name, not no, skins, uses, sum(s for s, u in yes) if no else 0))
lines = []
for kind, name, answered, skins, uses, elsewhere in sorted(features, key=lambda f: (ORDER.index(f[0]), -f[3], f[1])):
    cp, st, orc, nt = lookup(kind, name, answered)
    if elsewhere: nt = (nt + "; " if nt else "") + f"answered elsewhere in {elsewhere} skins"
    lines.append(f"| {kind} | `{name}` | {skins} ({uses}) | {cp} | {st} | {orc} | {nt} |")
with open(out, "w", encoding="utf-8") as f:
    f.write("\n".join(lines) + "\n")
print(len(lines), "rows")

if len(sys.argv) > 3:
    reach = {}
    for kind, name, answered, skins, uses, elsewhere in features:
        reach.setdefault(name, f"{skins} ({uses})")
    with open(sys.argv[3], encoding="utf-8") as f:
        doc = f.read().split("\n")
    for i, line in enumerate(doc):
        cells = line.split(" | ")
        if line.startswith("| `") and len(cells) > 2:
            name = cells[0][3:-1]
            if name in reach: cells[1] = reach[name]
            else: print(f"{sys.argv[3]}: `{name}` is no longer in the corpus's demand", file=sys.stderr)
            doc[i] = " | ".join(cells)
    with open(sys.argv[3], "w", encoding="utf-8") as f:
        f.write("\n".join(doc))
