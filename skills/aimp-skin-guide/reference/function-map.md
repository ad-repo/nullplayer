# AIMP function map

What the corpus's skins ask of the player, channel by channel, and what NullPlayer answers. Every
row is a feature some skin in `AIMPSkins` uses; *reach* is skins (uses), from the static feature
index (`reference/harness.md` § *Corpus measurement*), taken at `60811a1c` with the form rule of A76 over 797 archives (793 load), with the maintainer's assignments wired
(`docs/aimp/control-assignments.md`). A row names the gap; how a gap control looks (dimmed, the "Not available in NullPlayer" tooltip) is `SKILL.md`'s and stays as it
is.

Two limits on reach. A `form` row counts a window the archive ships, opened or not, so a form's reach
is the archives that carry it, not the skins that open it: it is not observed use. And the index is
incomplete for nine skins whose menu or action names it does not see (a `PopupMenu` on something the
census does not walk: Eclipse, Trident 3, Revoluted, UrbanStyle, Soot's playlist; a menu or action name
passed as a string to a script call other than `ExecuteAction`: Kenwood KX-4520, Technicss, Astra-205-4K,
Denon Classic Style), so the reach of those names is undercounted (`reference/harness.md` § *Harness
checks*).

| `mapped` | answered. An action is traced to its case in `AIMPSkinAudioEngineHost.perform` (or `performAssigned`, the maintainer's assignments) or `AIMPSkinMainView.perform`, as `AIMPAction.performer` routes it |
| `mappable` | NullPlayer has the counterpart; no binding reaches it yet |
| `partial` | answered in part, or by something else (NullPlayer's player menu for AIMP's main menu) |
| `gap` | NullPlayer has nothing to answer it with |
| `won't` | out of scope: NullPlayer's one playlist, AIMP's plugins and languages, a library menu the browser replaces (review round 4) |

*Oracle* is `seen 5.40` where AIMP 5.40 under Wine was observed doing it (`reference/harness.md`
§ *The oracle*), else `unverified`. Channels are the index's kinds: `action` (`ac…`),
`provider` (a `prv…` pin, or a bare `prv…` name a script finds), `menu` (`pm…`), `field`
(a template's `%field`), `form` (a window). Scripts are not listed unless a member is unanswered:
the host calls and members the corpus's scripts make that NullPlayer answers are omitted, and an
unsupported one stays listed (`script-member` `copytoclipboard`, a gap: the host bridge drops it). A
name may end in `*`.

Re-measure, then guard, after a change that answers a feature or adds skins:

```bash
scripts/aimp_feature_index.sh /tmp/aimp-features
scripts/aimp_demand.sh /tmp/aimp-features/features.tsv > /tmp/aimp-demand.tsv
scripts/aimp_function_map.py /tmp/aimp-demand.tsv /tmp/aimp-rows.md docs/aimp/control-assignments.md  # paste the rows over the table below
scripts/aimp_demand.sh /tmp/aimp-features/features.tsv --check skills/aimp-skin-guide/reference/function-map.md
```

| Channel | AIMP name | Reach | NullPlayer counterpart | Status | Oracle | Note |
|---|---|---|---|---|---|---|
| action | `acPlayerNextTrack` | 791 (1713) | `AIMPSkinAudioEngineHost.perform` | mapped | unverified |  |
| action | `acMainExit` | 790 (1489) | `AIMPSkinAudioEngineHost.perform` | mapped | unverified |  |
| action | `acPlayerPrevTrack` | 790 (1669) | `AIMPSkinAudioEngineHost.perform` | mapped | unverified |  |
| action | `acPlayerShuffle` | 762 (1932) | `AIMPSkinAudioEngineHost.perform` | mapped | unverified |  |
| action | `acPlayerRepeat` | 753 (1937) | `AIMPSkinAudioEngineHost.perform` | mapped | unverified |  |
| action | `acPlayerStop` | 702 (2079) | `AIMPSkinAudioEngineHost.perform` | mapped | seen 5.40 | Kenwood KX-800: stops in both |
| action | `acEqualizerSwitch` | 652 (1720) | EQ on/off (`AudioEngine`) | mapped | seen 5.40 | Kenwood KX-800: AIMP latches the switch, opens no window |
| action | `acMainStayOnTop` | 632 (1139) | `AIMPSkinAudioEngineHost.perform` | mapped | unverified |  |
| action | `acPlayerRadioCapture` | 599 (2373) | `AudioRecorder` (`AIMPSkinAudioEngineHost.perform`) | mapped | unverified | records what NullPlayer plays (`AudioRecorder`, a tap on the app's output at line level); Stop encodes it and opens the tag dialog; the maintainer's assignment, 2026-12-12 |
| action | `acPlayerVolumeMute` | 582 (1426) | `AIMPSkinAudioEngineHost.perform` | mapped | unverified |  |
| action | `acPlayerPlayPause` | 517 (1179) | `AIMPSkinAudioEngineHost.perform` | mapped | unverified |  |
| action | `acSearchQuick` | 497 (745) | `AIMPSkinMainView.perform` | mapped | unverified | types into the window's search box, when it has one |
| action | `acSearchAdvanced` | 484 (709) | `AIMPSkinMainView.perform` | mapped | unverified |  |
| action | `acOptionShutdown` | 465 (998) | Sleep Timer menu (`ContextMenuBuilder.buildSleepTimerMenu`) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| action | `acMainMinimize` | 390 (422) | `AIMPSkinAudioEngineHost.perform` | mapped | unverified |  |
| action | `acOptions` | 385 (812) | `AIMPSkinMainView.perform` | mapped | unverified | opens NullPlayer's menu (`contextMenu()`) |
| action | `acMainShowMusicLibrary` | 351 (374) | `AIMPSkinAudioEngineHost.perform` | mapped | unverified |  |
| action | `acPlayerPlay` | 343 (732) | `AIMPSkinAudioEngineHost.perform` | mapped | seen 5.40 | Kenwood KX-800: starts the deck in both |
| action | `acPlayerPause` | 318 (635) | `AIMPSkinAudioEngineHost.perform` | mapped | unverified |  |
| action | `acPlayerSeekForward` | 261 (493) | `AIMPSkinAudioEngineHost.perform` | mapped | unverified |  |
| action | `acPlayerSeekBackward` | 260 (519) | `AIMPSkinAudioEngineHost.perform` | mapped | unverified |  |
| action | `acPlayerOpenFiles` | 254 (254) | `AIMPSkinAudioEngineHost.perform` | mapped | unverified |  |
| action | `acMainOpenFiles` | 219 (488) | `AIMPSkinAudioEngineHost.perform` | mapped | unverified |  |
| action | `acPlayableFileCopyFileToClipboard` | 199 (278) | `AIMPSkinAudioEngineHost.perform` | mapped | unverified |  |
| action | `acVisualNext` | 170 (406) | `AIMPSkinMainView.perform` | mapped | unverified | steps the visualization screen (`AIMPSkinRuntime.stepVisual`) |
| action | `acMainDSPManager` | 163 (324) | `AIMPSkinAudioEngineHost.perform` | mapped | unverified |  |
| action | `acVisualPrev` | 160 (393) | `AIMPSkinMainView.perform` | mapped | unverified | steps the visualization screen (`AIMPSkinRuntime.stepVisual`) |
| action | `acPlaylistShow` | 138 (140) | `AIMPSkinAudioEngineHost.perform` | mapped | unverified |  |
| action | `acPlaylistNext` | 137 (324) | next track | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`): NullPlayer has one playlist |
| action | `acPlaylistPrev` | 135 (318) | previous track | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`): NullPlayer has one playlist |
| action | `acMainDSPManagerEQ` | 132 (227) | `AIMPSkinAudioEngineHost.perform` | mapped | unverified |  |
| action | `acPlayerRepeatPartAB` | 122 (551) | Repeat (`AudioEngine.repeatEnabled`) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`): NullPlayer's repeat is the whole playlist; it has no A–B or repeat-one; questioned in review, kept, may change (`SKILL.md` § *Assigned controls*) |
| action | `acPlayableFileShowFileInfoAtCursor` | 121 (862) | `AIMPSkinAudioEngineHost.perform` | mapped | unverified |  |
| action | `acPlayableFileShowQTE` | 97 (911) | `AIMPSkinAudioEngineHost.perform` | mapped | unverified |  |
| action | `acSendToTagEditor` | 88 (150) | `AIMPSkinAudioEngineHost.perform` | mapped | unverified |  |
| action | `acPlaylistShowPlayable` | 85 (142) | the skin's playlist (`AIMPSkinPlaylistMenuTarget`, `AudioEngine`) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| action | `acPlaylistManager` | 70 (177) | the skin's playlist (`AIMPSkinPlaylistMenuTarget`, `AudioEngine`) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| action | `acOptionSkins` | 62 (168) | `AIMPSkinMainView.perform` | mapped | unverified | opens the AIMP skins menu (`ContextMenuBuilder.buildAIMPSkinsMenu`) |
| action | `acUtilsTagEditor` | 59 (169) | `AIMPSkinAudioEngineHost.perform` | mapped | unverified |  |
| action | `acPlaylistNew` | 57 (109) | clear playlist (`AudioEngine.clearPlaylist`) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| action | `acHelp` | 56 (130) | About nullPlayer (`AppDelegate.showAbout`) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| action | `acMLAddFiles` | 52 (60) | `AIMPSkinAudioEngineHost.perform` | mapped | unverified |  |
| action | `acPlaylistOpenFolderWithSelectedFile` | 51 (82) | `AIMPSkinAudioEngineHost.perform` | mapped | unverified |  |
| action | `acVisualizationShow` | 49 (52) | `AIMPSkinAudioEngineHost.perform` | mapped | unverified |  |
| action | `acPlaylistFocusedItemShowQTE` | 47 (164) | `AIMPSkinAudioEngineHost.perform` | mapped | unverified |  |
| action | `acUtilsAudioLibrary` | 44 (77) | `AIMPSkinAudioEngineHost.perform` | mapped | unverified |  |
| action | `acUtilsAudioConverter` | 40 (66) | Show in Finder (playing) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| action | `acPlayableFileShowFileInfo` | 39 (76) | `AIMPSkinAudioEngineHost.perform` | mapped | unverified |  |
| action | `acVisualFullScreen` | 37 (83) | Visualizations window full screen (`WindowManager.showProjectMFullscreen`) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| action | `acPlayableFileCopyInfoToClipboard` | 34 (58) | `AIMPSkinAudioEngineHost.perform` | mapped | unverified |  |
| action | `acMainAbout` | 32 (242) | `AIMPSkinAudioEngineHost.perform` | mapped | unverified | About nullPlayer, as AIMP's opens AIMP's; the skin's own credits (author, description, preview: AIMP's skin picker shows them) are the context menu's About This Skin… (`AIMPSkinAbout`), where it credits anyone |
| action | `acSendToAudioConverter` | 31 (73) | Show in Finder (selected) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`); questioned in review, kept, may change (`SKILL.md` § *Assigned controls*) |
| action | `acPlayerStopAtEnd` | 29 (242) | `SleepTimerManager.startEndOfTrack(action: .stop)` | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`); a second press cancels |
| action | `acPlayerVolumeUp` | 29 (56) | `AIMPSkinAudioEngineHost.perform` | mapped | unverified |  |
| action | `acPlayerVolumeDown` | 28 (55) | `AIMPSkinAudioEngineHost.perform` | mapped | unverified |  |
| action | `acMainAddURL` | 23 (75) | `AIMPSkinAudioEngineHost.perform` | mapped | unverified |  |
| action | `acOptionPlugins` | 23 (47) | Visualizations menu | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| action | `acMainAddFiles` | 22 (35) | `AIMPSkinAudioEngineHost.perform` | mapped | unverified |  |
| action | `acMainAddFolder` | 22 (33) | `AIMPSkinAudioEngineHost.perform` | mapped | unverified |  |
| action | `acPlaylistAddFolder` | 22 (32) | `AIMPSkinAudioEngineHost.perform` | mapped | unverified |  |
| action | `acPlaylistSave` | 22 (84) | the skin's playlist (`AIMPSkinPlaylistMenuTarget`, `AudioEngine`) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| action | `acPlaylistClose` | 21 (33) | the skin's playlist (`AIMPSkinPlaylistMenuTarget`, `AudioEngine`) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| action | `acOptionHotkeys` | 20 (30) | NullPlayer's player menu | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`); questioned in review, kept, may change (`SKILL.md` § *Assigned controls*) |
| action | `acOptionLangs` | 19 (29) | NullPlayer's player menu | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`); questioned in review, kept, may change (`SKILL.md` § *Assigned controls*) |
| action | `acPlayableFileSetMark0` | 18 (35) | `TrackRatingService` | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`): stars; 0 clears |
| action | `acPlaylistAddFiles` | 18 (28) | `AIMPSkinAudioEngineHost.perform` | mapped | unverified |  |
| action | `acPlaylistDeleteAll` | 18 (34) | the skin's playlist (`AIMPSkinPlaylistMenuTarget`, `AudioEngine`) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| action | `acPlaylistSaveAsTrackList` | 18 (21) | the skin's playlist (`AIMPSkinPlaylistMenuTarget`, `AudioEngine`) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| action | `acMainAddPlaylist` | 17 (54) | add a playlist (`PlaylistMenuBuilder.promptAddPlaylist`) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| action | `acPlayableFileSetMark1` | 17 (33) | `TrackRatingService` | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`): stars; 0 clears |
| action | `acPlayableFileSetMark2` | 17 (33) | `TrackRatingService` | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`): stars; 0 clears |
| action | `acPlayableFileSetMark3` | 17 (33) | `TrackRatingService` | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`): stars; 0 clears |
| action | `acPlayableFileSetMark4` | 17 (33) | `TrackRatingService` | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`): stars; 0 clears |
| action | `acPlayableFileSetMark5` | 17 (33) | `TrackRatingService` | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`): stars; 0 clears |
| action | `acPlaylistAddSelectedToBookmarks` | 17 (58) | Add to Queue / the library window | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`): NullPlayer has no bookmarks |
| action | `acPlaylistAddURL` | 17 (31) | `AIMPSkinAudioEngineHost.perform` | mapped | unverified |  |
| action | `acPlaylistFindNewFiles` | 17 (43) | library rescan (`MediaLibrary.rescanWatchFolders`) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| action | `acMainShowPlaylist` | 15 (22) | `AIMPSkinAudioEngineHost.perform` | mapped | unverified |  |
| action | `acQueueManager` | 13 (34) | the playlist window | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`): NullPlayer's queue is the playlist |
| action | `acPlayableFileFindInML` | 12 (18) | opens the library (`WindowManager.showMediaLibrary`) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`); the browser is not yet pointed at the track |
| action | `acPlaylistRename` | 11 (24) | one playlist | won't | unverified |  |
| action | `acPlaylistReverse` | 11 (24) | the skin's playlist (`AIMPSkinPlaylistMenuTarget`, `AudioEngine`) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| action | `acPlaylistInsertAfterPlayingItem` | 10 (20) | the skin's playlist (`AIMPSkinPlaylistMenuTarget`, `AudioEngine`) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| action | `acFormsTogglePlaylistVisibility` | 9 (20) | `AIMPSkinAudioEngineHost.perform` | mapped | unverified |  |
| action | `acMainDSPManagerVolumeNormalization` | 9 (16) | Volume Normalization on/off | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| action | `acMainOpenFolder` | 9 (15) | the playlist's Add Directory… (`PlaylistMenuBuilder.promptAddDirectory`): adds | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| action | `acMainDSPManagerSoundEffects` | 8 (12) | Playback ▸ Effects menu | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| action | `acMainOpenFolderInNewPlaylist` | 8 (12) | NullPlayer's Open Folder: replaces the playlist | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| action | `acPlayableFileFolder` | 7 (22) | Show in Finder (playing) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| action | `acPlaylistRemoveSelectedFromQueue` | 7 (14) | play queue (`TrackVerb`) | mappable | unverified |  |
| action | `acMainDSPManagerCrossMixing` | 6 (13) | Sweet Fades on/off | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| action | `acPlayerJumpToTime` | 6 (6) | a typed time (`AIMPSkinAudioEngineHost.askJumpToTime`) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| action | `acPlaylistAddSelectedToQueue` | 6 (10) | the skin's playlist (`AIMPSkinPlaylistMenuTarget`, `AudioEngine`) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| action | `acPlaylistDeleteNonExists` | 6 (7) | the skin's playlist (`AIMPSkinPlaylistMenuTarget`, `AudioEngine`) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| action | `acPlaylistNextAndPlay` | 6 (22) | next track | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`): NullPlayer has one playlist |
| action | `acQueueClear` | 6 (13) | play queue (`TrackVerb`) | mappable | unverified |  |
| action | `acMainBookmarksManager` | 5 (7) | Add to Queue / the library window | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`): NullPlayer has no bookmarks |
| action | `acMainOpenPlaylist` | 5 (6) | open playlist (`PlaylistMenuBuilder.promptLoadPlaylist`) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| action | `acPlaylistPrevAndPlay` | 5 (18) | previous track | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`): NullPlayer has one playlist |
| action | `acPlaylistReloadFromPreimage` | 5 (5) | library rescan (`MediaLibrary.rescanWatchFolders`) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`); questioned in review, kept, may change (`SKILL.md` § *Assigned controls*) |
| action | `acPlayerPauseOnNextTrack` | 4 (32) | `SleepTimerManager.startEndOfTrack(action: .pause)` | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`); a second press cancels |
| action | `acPlaylistPlayFocusedItem` | 4 (4) | the skin's playlist (`AIMPSkinPlaylistMenuTarget`, `AudioEngine`) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| action | `acPlayerRadioCaptureSingleTrack` | 3 (5) | `AudioRecorder` (`AIMPSkinAudioEngineHost.perform`) | mapped | unverified | records what NullPlayer plays (`AudioRecorder`, a tap on the app's output at line level); Stop encodes it and opens the tag dialog; the maintainer's assignment, 2026-12-12 |
| action | `acPlaylistDeleteNonSelected` | 3 (3) | the skin's playlist (`AIMPSkinPlaylistMenuTarget`, `AudioEngine`) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| action | `acPlaylistPlayPrevious` | 3 (4) | previous track | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| action | `acMainDSPManagerSilenceRemover` | 2 (4) | Gapless Playback on/off | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| action | `acPlayableFileAddBookmark` | 2 (9) | Add to Queue / the library window | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`): NullPlayer has no bookmarks |
| action | `acPlayableFileDeletePhysically` | 2 (2) | — | gap | unverified |  |
| action | `acPlaylistCopySelectedToClipboard` | 2 (2) | the skin's playlist (`AIMPSkinPlaylistMenuTarget`, `AudioEngine`) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| action | `acPlaylistReloadTags` | 2 (2) | the skin's playlist (`AIMPSkinPlaylistMenuTarget`, `AudioEngine`) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| action | `acVisualNormal` | 2 (4) | leaves full screen (`WindowManager.toggleProjectMFullscreen`) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| action | `acCopyTo` | 1 (1) | Show in Finder (selected) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| action | `acMLGroupingTreeDeleteSelected` | 1 (1) | — | gap | unverified |  |
| action | `acMLPlaySelectedFiles` | 1 (4) | Refresh Library / play selected | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| action | `acMLReloadTagsForAllFiles` | 1 (1) | library rescan (`MediaLibrary.rescanWatchFolders`) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`); questioned in review, kept, may change (`SKILL.md` § *Assigned controls*) |
| action | `acPlayerAutoJumpToNextTrack` | 1 (1) | Gapless Playback on/off | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| action | `acPlayerCrossMixing` | 1 (1) | Sweet Fades on/off | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| action | `acPlaylistDeleteSelectedPhysically` | 1 (1) | — | gap | unverified |  |
| action | `acPlaylistFindInML` | 1 (2) | opens the library (`WindowManager.showMediaLibrary`) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`); the browser is not yet pointed at the track |
| action | `acPlaylistSelectAll` | 1 (1) | the skin's playlist (`AIMPSkinPlaylistMenuTarget`, `AudioEngine`) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| action | `acPlaylistSortByArtist` | 1 (1) | the skin's playlist (`AIMPSkinPlaylistMenuTarget`, `AudioEngine`) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| action | `acPlaylistSortByFileName` | 1 (1) | the skin's playlist (`AIMPSkinPlaylistMenuTarget`, `AudioEngine`) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| provider | `prvVolume.Action` | 764 (1193) | dataflow (`AIMPSkinSource`) | mapped | unverified |  |
| provider | `prvPlayerState.TrackPosition` | 749 (1321) | dataflow (`AIMPSkinSource`) | mapped | unverified |  |
| provider | `prvPlayerState.State` | 632 (4517) | dataflow (`AIMPSkinSource`) | mapped | unverified |  |
| provider | `prvEqualizer.Preamp` | 592 (782) | EQ preamp, read 0–100 | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| provider | `prvEqualizer.Band16` | 525 (606) | EQ bands, read 0–100 (`AIMPSkinSource.equalizerBand`) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| provider | `prvEqualizer.Band17` | 525 (603) | EQ bands, read 0–100 (`AIMPSkinSource.equalizerBand`) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| provider | `prvEqualizer.Band18` | 524 (613) | EQ bands, read 0–100 (`AIMPSkinSource.equalizerBand`) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| provider | `prvEqualizer.Band2` | 524 (606) | EQ bands, read 0–100 (`AIMPSkinSource.equalizerBand`) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| provider | `prvEqualizer.Band5` | 524 (603) | EQ bands, read 0–100 (`AIMPSkinSource.equalizerBand`) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| provider | `prvEqualizer.Band8` | 524 (612) | EQ bands, read 0–100 (`AIMPSkinSource.equalizerBand`) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| provider | `prvEqualizer.Band10` | 523 (605) | EQ bands, read 0–100 (`AIMPSkinSource.equalizerBand`) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| provider | `prvEqualizer.Band7` | 523 (601) | EQ bands, read 0–100 (`AIMPSkinSource.equalizerBand`) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| provider | `prvEqualizer.Band1` | 522 (608) | EQ bands, read 0–100 (`AIMPSkinSource.equalizerBand`) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| provider | `prvEqualizer.Band15` | 522 (601) | EQ bands, read 0–100 (`AIMPSkinSource.equalizerBand`) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| provider | `prvEqualizer.Band13` | 521 (599) | EQ bands, read 0–100 (`AIMPSkinSource.equalizerBand`) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| provider | `prvEqualizer.Band3` | 521 (599) | EQ bands, read 0–100 (`AIMPSkinSource.equalizerBand`) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| provider | `prvEqualizer.Band4` | 521 (602) | EQ bands, read 0–100 (`AIMPSkinSource.equalizerBand`) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| provider | `prvEqualizer.Band14` | 520 (601) | EQ bands, read 0–100 (`AIMPSkinSource.equalizerBand`) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| provider | `prvEqualizer.Band12` | 518 (599) | EQ bands, read 0–100 (`AIMPSkinSource.equalizerBand`) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| provider | `prvEqualizer.Band6` | 518 (598) | EQ bands, read 0–100 (`AIMPSkinSource.equalizerBand`) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| provider | `prvEqualizer.Band9` | 518 (601) | EQ bands, read 0–100 (`AIMPSkinSource.equalizerBand`) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| provider | `prvEqualizer.Band11` | 517 (594) | EQ bands, read 0–100 (`AIMPSkinSource.equalizerBand`) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| provider | `prvBalance.Action` | 430 (601) | dataflow (`AIMPSkinSource`) | mapped | unverified |  |
| provider | `prvPlayingFileInfo.FileInfo` | 425 (4533) | dataflow (`AIMPSkinSource`) | mapped | unverified |  |
| provider | `prvVisual.DisplayValue` | 358 (2254) | the visualization display's mode (`AIMPSkinSource.visualizationOn`) | mapped | unverified | 1 while the display runs a mode, 0 while off, AIMP's default (A75) |
| provider | `prvEqualizer.Preset` | 315 (666) | EQ presets menu; read as text, the preset the EQ is set to (`AudioEngine.matchingEQPreset`, else "Custom") | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`); AIMP 5.40 names its flat default "General", NullPlayer "Flat" |
| provider | `prvPlayingFileInfo.CoverArt` | 298 (1164) | dataflow (`AIMPSkinSource`) | mapped | unverified |  |
| provider | `prvPlaylistManager.Action` | 269 (381) | the playlist window | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| provider | `prvPlayingFileInfo.SampleRate` | 261 (313) | dataflow (`AIMPSkinSource`) | mapped | unverified |  |
| provider | `prvPlayerState.TrackDuration` | 243 (1781) | dataflow (`AIMPSkinSource`) | mapped | unverified |  |
| provider | `prvVisual.ContextMenu` | 243 (1325) | Visualizations menu | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| provider | `prvVisual.LevelL` | 237 (935) | dataflow (`AIMPSkinSource`) | mapped | unverified |  |
| provider | `prvPlayingFileInfo.Mark` | 233 (343) | dataflow (`AIMPSkinSource`) | mapped | unverified |  |
| provider | `prvVisual.LevelR` | 230 (769) | dataflow (`AIMPSkinSource`) | mapped | unverified |  |
| provider | `prvMusicLibraryManager.BackgroundTaskCount` | 229 (453) | dataflow (`AIMPSkinSource`) | mapped | unverified |  |
| provider | `prvEcho.Action` | 211 (256) | echo (`SoundEffectsController.setMix`) | mapped | unverified | NullPlayer's echo (Playback ▸ Effects), the knob as its mix, 0 off; the maintainer's assignment, 2026-12-12 |
| provider | `prvReverb.Action` | 208 (256) | reverb (`SoundEffectsController.setMix`) | mapped | unverified | NullPlayer's reverb (Playback ▸ Effects), the knob as its mix, 0 off; the maintainer's assignment, 2026-12-12 |
| provider | `prvPlayingFileInfo.MarkAvailable` | 203 (539) | dataflow (`AIMPSkinSource`) | mapped | unverified |  |
| provider | `prvSpeed.Action` | 200 (240) | speed, read 0–100 | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| provider | `prvPlayerState.TrackPositionRemaining` | 198 (333) | dataflow (`AIMPSkinSource`) | mapped | unverified |  |
| provider | `prvPlayingFileInfo.Bitrate` | 197 (279) | dataflow (`AIMPSkinSource`) | mapped | unverified |  |
| provider | `prvSleepTime.Time` | 197 (609) | `SleepTimerManager` | mapped | unverified | a timed timer's seconds left (`Time`, `DisplayValue`); `State` is the enabled flag and `Flashing` the even-second dark phase of its colons (`PlayerPin.sleepTimer`, `sleepTimerOn`, `sleepTimerFlash`, A111, A114) |
| provider | `prvFlanger.Action` | 185 (219) | flanger (`SoundEffectsController.setMix`) | mapped | unverified | NullPlayer's flanger (Playback ▸ Effects), the knob as its mix, 0 off; the maintainer's assignment, 2026-12-12 |
| provider | `prvEqualizer.Curve` | 174 (285) | opens the Equalizer window | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| provider | `prvPitch.Action` | 169 (205) | pitch, read 0–100 | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| provider | `prvTrueBass.Action` | 160 (220) | WOW effect's TruBass (`WMPWOWController.setMenuLevel`) | mapped | seen 5.40 | the maintainer's assignment (`docs/aimp/control-assignments.md`); the wheel over IZOT's TrueBassSlider sets `[AIMPSoundOut.DSP] TrueBass` in AIMP 5.40 |
| provider | `prvSleepTime.Flashing` | 158 (224) | `SleepTimerManager` | mapped | unverified | a timed timer's seconds left (`Time`, `DisplayValue`); `State` is the enabled flag and `Flashing` the even-second dark phase of its colons (`PlayerPin.sleepTimer`, `sleepTimerOn`, `sleepTimerFlash`, A111, A114) |
| provider | `prvTempo.Action` | 158 (210) | tempo, read 0–100 | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| provider | `prvEnhancer.Action` | 149 (210) | WOW effect's WOW level (`WMPWOWController.setMenuLevel`) | mapped | seen 5.40 | the maintainer's assignment (`docs/aimp/control-assignments.md`); Kenwood KX-800's ENHANCER knob sets `[AIMPSoundOut.DSP] Enhancer` in AIMP 5.40 |
| provider | `prvChorus.Action` | 138 (168) | chorus (`SoundEffectsController.setMix`) | mapped | unverified | NullPlayer's chorus (Playback ▸ Effects), the knob as its mix, 0 off; the maintainer's assignment, 2026-12-12 |
| provider | `prvVolume.Progress` | 132 (321) | dataflow (`AIMPSkinSource`) | mapped | unverified |  |
| provider | `prvPlayingFileInfo.Source` | 99 (349) | the track's source (file, stream) | mapped | unverified | 0 for a file, 1 for a stream (`PlayerPin.stream`); A4 Negative hides its rating for a stream (A112) |
| provider | `prvSystemTime.Time` | 84 (270) | dataflow (`AIMPSkinSource`) | mapped | unverified |  |
| provider | `prvPlayingFileInfo.BitRate` | 77 (124) | dataflow (`AIMPSkinSource`) | mapped | unverified |  |
| provider | `prvBalance.Progress` | 75 (246) | dataflow (`AIMPSkinSource`) | mapped | unverified |  |
| provider | `prvPlayerState.Progress` | 73 (1746) | dataflow (`AIMPSkinSource`) | mapped | unverified |  |
| provider | `prvPlayingFileInfo.WaveformEnabled` | 71 (111) | dataflow (`AIMPSkinSource`) | mapped | unverified |  |
| provider | `prvEqualizer` | 53 (112) | EQ bands and preamp, through the script bridge (`HostObject.Kind.equalizer`) | mapped | unverified | a script's `FindObject('prvEqualizer')`, its `BandValue<n>` and `PreampValue` |
| provider | `prvMusicLibraryManager.DataSources` | 52 (109) | `LocalFileDiscovery` scanning | partial | unverified | the browser shows its own sources and scan state |
| provider | `prvMusicLibraryManager.GroupingPresets` | 51 (149) | dataflow (`AIMPSkinSource`) | mapped | unverified |  |
| provider | `prvPlaylistManager.ActivePlaylistName` | 43 (68) | dataflow (`AIMPSkinSource`) | mapped | unverified |  |
| provider | `prvMusicLibraryManager.BackgroundTask` | 42 (69) | `LocalFileDiscovery` scanning | partial | unverified | the browser shows its own sources and scan state |
| provider | `prvPlayerState.OnTrackStarted` | 41 (43) | dataflow (`AIMPSkinSource`) | mapped | unverified |  |
| provider | `prvPlaylistManager.SingleMode` | 41 (90) | one playlist | won't | unverified |  |
| provider | `prvMusicLibraryManager.BackgroundTaskCancelAction` | 40 (85) | `LocalFileDiscovery` scanning | partial | unverified | the browser shows its own sources and scan state |
| provider | `prvEqualizer.Band0` | 37 (53) | EQ bands, read 0–100 (`AIMPSkinSource.equalizerBand`) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| provider | `prvEqualizer.Band19` | 37 (53) | EQ bands, read 0–100 (`AIMPSkinSource.equalizerBand`) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| provider | `prvPlayerState.OnTrackFinished` | 36 (38) | dataflow (`AIMPSkinSource`) | mapped | unverified |  |
| provider | `prvPlayerState.TrackBuffering` | 31 (237) | — | gap | unverified |  |
| provider | `prvSystemTime.Flashing` | 27 (36) | dataflow (`AIMPSkinSource`) | mapped | unverified |  |
| provider | `prvPlayingFileInfo.LiveLyrics` | 24 (77) | dataflow (`AIMPSkinSource`) | mapped | unverified |  |
| provider | `prvBalance` | 22 (32) | dataflow (`AIMPSkinSource`) | mapped | unverified |  |
| provider | `prvEnhancer.Progress` | 21 (33) | WOW effect's WOW level (`WMPWOWController.setMenuLevel`) | mapped | seen 5.40 | the maintainer's assignment (`docs/aimp/control-assignments.md`); Kenwood KX-800's ENHANCER knob sets `[AIMPSoundOut.DSP] Enhancer` in AIMP 5.40 |
| provider | `prvSpeed.Progress` | 21 (29) | speed, read 0–100 | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| provider | `prvTrueBass.Progress` | 21 (31) | WOW effect's TruBass (`WMPWOWController.setMenuLevel`) | mapped | seen 5.40 | the maintainer's assignment (`docs/aimp/control-assignments.md`); the wheel over IZOT's TrueBassSlider sets `[AIMPSoundOut.DSP] TrueBass` in AIMP 5.40 |
| provider | `prvPlayerState.Action` | 20 (53) | — | gap | unverified | answered elsewhere in 432 skins |
| provider | `prvTempo.Progress` | 20 (24) | tempo, read 0–100 | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| provider | `prvPitch.Progress` | 19 (23) | pitch, read 0–100 | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| provider | `prvReverb.Progress` | 19 (30) | reverb (`SoundEffectsController.setMix`) | mapped | unverified | NullPlayer's reverb (Playback ▸ Effects), the knob as its mix, 0 off; the maintainer's assignment, 2026-12-12 |
| provider | `prvScrobbler.TrackWiki` | 19 (46) | — | gap | unverified | Last.fm |
| provider | `prvChorus.Progress` | 18 (27) | chorus (`SoundEffectsController.setMix`) | mapped | unverified | NullPlayer's chorus (Playback ▸ Effects), the knob as its mix, 0 off; the maintainer's assignment, 2026-12-12 |
| provider | `prvEcho.Progress` | 18 (29) | echo (`SoundEffectsController.setMix`) | mapped | unverified | NullPlayer's echo (Playback ▸ Effects), the knob as its mix, 0 off; the maintainer's assignment, 2026-12-12 |
| provider | `prvFlanger.Progress` | 18 (29) | flanger (`SoundEffectsController.setMix`) | mapped | unverified | NullPlayer's flanger (Playback ▸ Effects), the knob as its mix, 0 off; the maintainer's assignment, 2026-12-12 |
| provider | `prvVolume` | 18 (26) | dataflow (`AIMPSkinSource`) | mapped | unverified |  |
| provider | `prvPlayingFileInfo.Waveform` | 13 (13) | — | gap | unverified | answered elsewhere in 155 skins |
| provider | `prvPlayerState.TrackSelection` | 12 (68) | — | gap | unverified |  |
| provider | `prvQFI.FileInfo` | 12 (32) | dataflow (`AIMPSkinSource`) | mapped | unverified |  |
| provider | `prvQFI.FileName` | 11 (19) | the QFI form is not opened | won't | unverified |  |
| provider | `prvScheduler.Time` | 11 (41) | `SleepTimerManager` | mapped | unverified | a timed timer's seconds left (`Time`, `DisplayValue`); `State` is the enabled flag and `Flashing` the even-second dark phase of its colons (`PlayerPin.sleepTimer`, `sleepTimerOn`, `sleepTimerFlash`, A111, A114) |
| provider | `prvChorus` | 10 (10) | chorus (`SoundEffectsController.setMix`) | mapped | unverified | NullPlayer's chorus (Playback ▸ Effects), the knob as its mix, 0 off; the maintainer's assignment, 2026-12-12 |
| provider | `prvEcho` | 10 (10) | echo (`SoundEffectsController.setMix`) | mapped | unverified | NullPlayer's echo (Playback ▸ Effects), the knob as its mix, 0 off; the maintainer's assignment, 2026-12-12 |
| provider | `prvEnhancer` | 10 (10) | WOW effect's WOW level (`WMPWOWController.setMenuLevel`) | mapped | seen 5.40 | the maintainer's assignment (`docs/aimp/control-assignments.md`); Kenwood KX-800's ENHANCER knob sets `[AIMPSoundOut.DSP] Enhancer` in AIMP 5.40 |
| provider | `prvFlanger` | 10 (10) | flanger (`SoundEffectsController.setMix`) | mapped | unverified | NullPlayer's flanger (Playback ▸ Effects), the knob as its mix, 0 off; the maintainer's assignment, 2026-12-12 |
| provider | `prvPitch` | 10 (10) | pitch, read 0–100 | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| provider | `prvReverb` | 10 (10) | reverb (`SoundEffectsController.setMix`) | mapped | unverified | NullPlayer's reverb (Playback ▸ Effects), the knob as its mix, 0 off; the maintainer's assignment, 2026-12-12 |
| provider | `prvSpeed` | 10 (10) | speed, read 0–100 | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| provider | `prvTempo` | 10 (10) | tempo, read 0–100 | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| provider | `prvTrueBass` | 10 (10) | WOW effect's TruBass (`WMPWOWController.setMenuLevel`) | mapped | seen 5.40 | the maintainer's assignment (`docs/aimp/control-assignments.md`); the wheel over IZOT's TrueBassSlider sets `[AIMPSoundOut.DSP] TrueBass` in AIMP 5.40 |
| provider | `prvScheduler.Flashing` | 8 (16) | `SleepTimerManager` | mapped | unverified | a timed timer's seconds left (`Time`, `DisplayValue`); `State` is the enabled flag and `Flashing` the even-second dark phase of its colons (`PlayerPin.sleepTimer`, `sleepTimerOn`, `sleepTimerFlash`, A111, A114) |
| provider | `prvQFI.ActionEditInfo` | 7 (8) | the QFI form is not opened | won't | unverified |  |
| provider | `prvQFI.Mark` | 5 (6) | the QFI form is not opened | won't | unverified |  |
| provider | `prvQFI.MarkAvailable` | 5 (12) | the QFI form is not opened | won't | unverified |  |
| provider | `prvLocalization.Name` | 4 (7) | — | won't | unverified |  |
| provider | `prvPlayingFileInfo.LiveLyricsCurrentLine` | 4 (18) | dataflow (`AIMPSkinSource`) | mapped | unverified |  |
| provider | `prvVisual.FullScreen` | 4 (5) | Visualizations window full screen | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| provider | `prvEqualizer.Auto` | 3 (26) | EQ Profiles on/off (`EQProfileStore.isEnabled`) | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| provider | `prvPlayerState` | 3 (3) | — | gap | unverified | answered elsewhere in 100 skins |
| provider | `prvPlaylistFileInfo.FileInfo` | 3 (3) | dataflow (`AIMPSkinSource`) | mapped | unverified |  |
| provider | `prvScheduler.DisplayValue` | 3 (11) | `SleepTimerManager` | mapped | unverified | a timed timer's seconds left (`Time`, `DisplayValue`); `State` is the enabled flag and `Flashing` the even-second dark phase of its colons (`PlayerPin.sleepTimer`, `sleepTimerOn`, `sleepTimerFlash`, A111, A114) |
| provider | `prvScheduler.State` | 3 (24) | `SleepTimerManager` | mapped | unverified | a timed timer's seconds left (`Time`, `DisplayValue`); `State` is the enabled flag and `Flashing` the even-second dark phase of its colons (`PlayerPin.sleepTimer`, `sleepTimerOn`, `sleepTimerFlash`, A111, A114) |
| provider | `prvScrobbler.TrackWikiTags` | 3 (10) | — | gap | unverified | Last.fm |
| provider | `prvBookmarks` | 2 (2) | — | gap | unverified | read where no key acts on it, which reads 0; on a key it opens the playlist menu (the maintainer's assignment) |
| provider | `prvBookmarks.ContextMenu` | 2 (3) | — | gap | unverified | read where no key acts on it, which reads 0; on a key it opens the playlist menu (the maintainer's assignment); answered elsewhere in 365 skins |
| provider | `prvMusicLibraryManager.ActiveDataSource` | 2 (4) | `LocalFileDiscovery` scanning | partial | unverified | the browser shows its own sources and scan state |
| provider | `prvQueue.Enabled` | 2 (37) | play queue (`TrackVerb`) | mappable | unverified |  |
| provider | `prvQueue.Size` | 2 (17) | play queue (`TrackVerb`) | mappable | unverified |  |
| provider | `prvScheduler.Task` | 2 (5) | `SleepTimerManager` | mappable | unverified | the scheduled task's name, a hint: reads nothing |
| provider | `prvVisual` | 2 (3) | visualization window (`visualizations`) | mappable | unverified |  |
| provider | `prvButonSizeVis.Result` | 1 (2) | dataflow (`AIMPSkinSource`) | mapped | unverified |  |
| provider | `prvCS1vis.Result` | 1 (2) | dataflow (`AIMPSkinSource`) | mapped | unverified |  |
| provider | `prvCS2vis.Result` | 1 (2) | dataflow (`AIMPSkinSource`) | mapped | unverified |  |
| provider | `prvCustomVolume.Result` | 1 (1) | dataflow (`AIMPSkinSource`) | mapped | unverified |  |
| provider | `prvEqualizer.Enabled` | 1 (2) | EQ on/off | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| provider | `prvMusicLibraryManager` | 1 (1) | `LocalFileDiscovery` scanning | partial | unverified | the browser shows its own sources and scan state |
| provider | `prvPlayingFileInfo.Duration` | 1 (6) | dataflow (`AIMPSkinSource`) | mapped | unverified |  |
| provider | `prvProgbarVis.Result` | 1 (2) | dataflow (`AIMPSkinSource`) | mapped | unverified |  |
| provider | `prvScrobbler.Settings` | 1 (2) | — | gap | unverified | Last.fm |
| provider | `prvScrobbler.TrackIsLiked` | 1 (15) | — | gap | unverified | Last.fm |
| provider | `prvScrobbler.WikiArtist` | 1 (1) | — | gap | unverified | Last.fm |
| provider | `prvScrobbler.WikiTrack` | 1 (1) | — | gap | unverified | Last.fm |
| provider | `prvSourceLF1.Result` | 1 (2) | dataflow (`AIMPSkinSource`) | mapped | unverified |  |
| provider | `prvSourceLF2.Result` | 1 (2) | dataflow (`AIMPSkinSource`) | mapped | unverified |  |
| provider | `prvSourceLF2p.Result` | 1 (1) | dataflow (`AIMPSkinSource`) | mapped | unverified |  |
| provider | `prvSourceRad1.Result` | 1 (2) | dataflow (`AIMPSkinSource`) | mapped | unverified |  |
| provider | `prvSourceRad2.Result` | 1 (2) | dataflow (`AIMPSkinSource`) | mapped | unverified |  |
| provider | `prvSourseLF1p.Result` | 1 (1) | dataflow (`AIMPSkinSource`) | mapped | unverified |  |
| provider | `prvTCSourceLF2p.Result` | 1 (1) | dataflow (`AIMPSkinSource`) | mapped | unverified |  |
| provider | `prvTCSourseLF1p.Result` | 1 (1) | dataflow (`AIMPSkinSource`) | mapped | unverified |  |
| menu | `pmMainMenu` | 429 (852) | NullPlayer's player menu (`contextMenu()`) | partial | seen 5.40 | AIMP's: About, Help, Open files, Open folder, Scheduler, Sound Effects, Lyrics Box, Music Library, Playlist, Utilities ▸ Tag Editor / Audio Converter, Preferences, Plugins, Skins, Hotkeys, Exit; answered elsewhere in 2 skins |
| menu | `pmPlaylistTabs` | 420 (593) | the playlist menu, the library source's playlists first in it ("Open Playlist") | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| menu | `pmSorting` | 418 (545) | `AIMPSkinPopup` | mapped | unverified |  |
| menu | `pmAdd` | 412 (494) | `AIMPSkinPopup` | mapped | unverified |  |
| menu | `pmDelete` | 408 (476) | `AIMPSkinPopup` | mapped | unverified |  |
| menu | `pmManagePlaylist` | 362 (492) | `AIMPSkinPopup` | mapped | unverified |  |
| menu | `(unnamed)` | 357 (549) | NullPlayer's player menu | partial | unverified | an AIMP 3.0 or AIMP 2 key, or a skin menu's item, whose menu the reader resolved to the player menu |
| menu | `pmDisplay` | 355 (2774) | the visualization display's menu: its modes and effects, then Visualizations as a submenu | mapped | seen 5.40 | the maintainer's assignment (`docs/aimp/control-assignments.md`), 2026-12-11, corrected: the `PopupMenu` of a skin's `VisualDisplay` and level meters, AIMP 5.40's visualization menu on 4X; not offered on a spectrum or level meter, 2026-12-23 |
| menu | `pmPlaylistMain` | 345 (355) | the playlist menu, the library source's playlists below its Play ("Open Playlist") | mapped | unverified |  |
| menu | `pmQuickOptions` | 313 (597) | NullPlayer's player menu (`contextMenu()`) | partial | unverified | where the key is live it opens NullPlayer's player menu; a dimmed key opens nothing (`AIMPSkinPopup.unavailable`); answered elsewhere in 1 skins |
| menu | `pmEqualizer` | 269 (525) | `AIMPSkinPopup` | mapped | unverified |  |
| menu | `pmUtilities` | 138 (208) | Edit Tags… (the library's Edit Tags; for a local file the library lacks, the file's own tag dialog, `RipTagsPanel`), Show in Finder | mapped | seen 5.40 | the maintainer's assignment (`docs/aimp/control-assignments.md`); AIMP's: Tag Editor, Audio Converter |
| menu | `pmEQPresets` | 82 (177) | `AIMPSkinPopup` | mapped | unverified |  |
| menu | `pmMLTable` | 57 (77) | library browser's own | won't | unverified | review round 4, open item 1 |
| menu | `pmMLMisc` | 53 (60) | library menu (`AIMPSkinMainWindowController.popupMenu`) | partial | unverified | adds files or folders, and rescans the library; AIMP's menu has more |
| menu | `pmMLGroupingTree` | 52 (54) | library browser's own | won't | unverified | review round 4, open item 1 |
| menu | `pmMLGroupingPresets` | 51 (111) | library browser's own | won't | unverified | review round 4, open item 1 |
| menu | `pmMLDelete` | 50 (55) | library browser's own | won't | unverified | review round 4, open item 1 |
| menu | `pmMLTableViews` | 33 (46) | library browser's own | won't | unverified | review round 4, open item 1 |
| menu | `pmMLMainMenu` | 32 (47) | library menu (`AIMPSkinMainWindowController.popupMenu`) | partial | unverified | adds files or folders, and rescans the library; AIMP's menu has more |
| menu | `pm_EQMenu` | 7 (11) | `AIMPSkinPopup` | mapped | unverified |  |
| menu | `pmEQMenu` | 6 (6) | `AIMPSkinPopup` | mapped | unverified |  |
| menu | `pmNewPlaylist` | 3 (8) | the playlist menu | mapped | unverified | the maintainer's assignment (`docs/aimp/control-assignments.md`) |
| menu | `pmTray` | 3 (4) | NullPlayer's player menu | partial | unverified |  |
| menu | `EqualiserToneControlMenu` | 2 (3) | — | gap | unverified | a `PopupMenu` the control's right click never opens: its `ContextMenu` action takes the click (`AIMPSkinControl+Input`); answered elsewhere in 5 skins |
| menu | `pmMLTabs` | 2 (4) | library browser's own | won't | unverified | review round 4, open item 1 |
| menu | `pmSkinOptions` | 2 (3) | `AIMPSkinPopup` | mapped | unverified |  |
| menu | `pm_Rewind` | 2 (2) | `AIMPSkinPopup` | mapped | unverified |  |
| menu | `EqualiserTone2ControlMenu` | 1 (1) | — | gap | unverified | a `PopupMenu` the control's right click never opens: its `ContextMenu` action takes the click (`AIMPSkinControl+Input`); answered elsewhere in 1 skins |
| menu | `EqualiserTone5ControlMenu` | 1 (1) | — | gap | unverified | a `PopupMenu` the control's right click never opens: its `ContextMenu` action takes the click (`AIMPSkinControl+Input`); answered elsewhere in 1 skins |
| menu | `ToneControlMenu` | 1 (2) | — | gap | unverified | a `PopupMenu` the control's right click never opens: its `ContextMenu` action takes the click (`AIMPSkinControl+Input`); answered elsewhere in 1 skins |
| menu | `pmBoxesOptions` | 1 (1) | `AIMPSkinPopup` | mapped | unverified |  |
| menu | `pmCoverOption` | 1 (2) | `AIMPSkinPopup` | mapped | unverified |  |
| menu | `pmDisplayMode` | 1 (1) | `AIMPSkinPopup` | mapped | unverified |  |
| menu | `pmJump` | 1 (1) | — | gap | unverified | a dimmed key: it opens nothing (`AIMPSkinPopup.unavailable`), not the player menu in its place; answered elsewhere in 390 skins |
| menu | `pmJump2` | 1 (2) | `AIMPSkinPopup` | mapped | unverified |  |
| menu | `pmLyricMain` | 1 (1) | `AIMPSkinPopup` | mapped | unverified |  |
| menu | `pmLyricNowPlaying` | 1 (1) | `AIMPSkinPopup` | mapped | unverified |  |
| menu | `pmMainVisualizations` | 1 (1) | `AIMPSkinPopup` | mapped | unverified |  |
| menu | `pmMenu` | 1 (1) | `AIMPSkinPopup` | mapped | unverified |  |
| menu | `pmMisc` | 1 (1) | `AIMPSkinPopup` | partial | unverified | not opened where a `ContextMenu` action takes the control's right click; answered elsewhere in 404 skins |
| menu | `pmNowPlaying` | 1 (1) | `AIMPSkinPopup` | mapped | unverified |  |
| menu | `pmNull` | 1 (2) | `AIMPSkinPopup` | mapped | unverified |  |
| menu | `pmOpenVariants` | 1 (1) | NullPlayer's player menu | partial | unverified | answered elsewhere in 18 skins |
| menu | `pmPlaylistList` | 1 (3) | the library source's playlists, the open one checked; the playlist menu where it has none | mapped | seen 5.40 | it lists its playlists under W10's key, the open one bold (#1240); answered elsewhere in 311 skins |
| menu | `pmPowerMode` | 1 (2) | `AIMPSkinPopup` | mapped | unverified |  |
| menu | `pmSource` | 1 (1) | `AIMPSkinPopup` | mapped | unverified |  |
| menu | `pmStopOptions` | 1 (1) | sleep timer menu (`ContextMenuBuilder`) | mappable | unverified | opens the player menu today; answered elsewhere in 112 skins |
| menu | `pm_Rewind_Speed` | 1 (1) | `AIMPSkinPopup` | mapped | unverified |  |
| menu | `pm_SkinMainMenu` | 1 (1) | `AIMPSkinPopup` | mapped | unverified |  |
| menu | `pm_SkinMenu` | 1 (1) | `AIMPSkinPopup` | mapped | unverified |  |
| field | `F` | 42 (85) | — | gap | unverified | reads empty |
| field | `D` | 27 (41) | — | gap | unverified | reads empty |
| field | `v` | 23 (39) | — | gap | unverified | reads empty |
| field | `Publisher` | 8 (13) | — | gap | unverified | reads empty |
| field | `BPM` | 5 (8) | — | gap | unverified | reads empty |
| field | `Comment` | 5 (8) | — | gap | unverified | reads empty |
| field | `Composer` | 5 (9) | — | gap | unverified | reads empty |
| field | `r` | 4 (8) | — | gap | unverified | reads empty |
| field | `M` | 3 (6) | — | gap | unverified | reads empty |
| field | `PD` | 3 (3) | — | gap | unverified | reads empty |
| field | `e` | 3 (4) | — | gap | unverified | reads empty |
| field | `Caps()` | 2 (2) | — | gap | unverified | a call AIMP does not have: it reads as its first argument |
| field | `Link` | 2 (2) | — | gap | unverified | reads empty |
| field | `index` | 2 (2) | — | gap | unverified | reads empty |
| field | `t` | 2 (5) | — | gap | unverified | reads empty |
| field | `Catalog` | 1 (2) | — | gap | unverified | reads empty |
| field | `Copyright` | 1 (2) | — | gap | unverified | reads empty |
| field | `FileDir()` | 1 (1) | — | gap | unverified | a call AIMP does not have: it reads as its first argument |
| field | `ISRC` | 1 (2) | — | gap | unverified | reads empty |
| field | `Index` | 1 (1) | — | gap | unverified | reads empty |
| field | `Lyrics` | 1 (3) | — | gap | unverified | reads empty |
| field | `bpm` | 1 (3) | — | gap | unverified | reads empty |
| field | `comment` | 1 (2) | — | gap | unverified | reads empty |
| field | `composer` | 1 (3) | — | gap | unverified | reads empty |
| field | `h` | 1 (2) | — | gap | unverified | reads empty |
| field | `link` | 1 (1) | — | gap | unverified | reads empty |
| field | `publisher` | 1 (3) | — | gap | unverified | reads empty |
| form | `dropwheel` | 434 (434) | — | gap | unverified | AIMP's drag-and-drop wheel |
| form | `qfi` | 434 (434) | — | gap | unverified | AIMP's quick file info card |
| form | `traycontrol` | 434 (434) | the Mini Player, in the deck's place (`AIMPSkinMainWindowController.showMiniPlayer`) | mapped | unverified | shown by Minimize, the tray toggle and the context menu (ad-repo/nullplayer#1050) |
| form | `traycontrolflow` | 212 (212) | the Mini Player's child, beside it while the pointer is over it or pinned (`AIMPSkinFormWindowMaterializer.update`) | mapped | seen 5.40 | Red House's floating bar (ad-repo/nullplayer#1050) |
| form | `lyricsframe` | 114 (114) | NullPlayer's Lyrics window (`AIMPFormRole.windowStand`) | mapped | unverified | its key opens and closes the Lyrics window; a form docked in the deck (Telos) is the deck's |
| form | `contextmenu` | 60 (60) | — | won't | unverified | a skinned context menu; NullPlayer's menus are the system's |
| form | `infoframe` | 25 (25) | — | gap | unverified |  |
| form | `infoboxwindow` | 19 (19) | — | gap | unverified | answered elsewhere in 1 skins |
| form | `tcfh` | 8 (8) | — | gap | unverified |  |
| form | `tcfv` | 7 (7) | — | gap | unverified |  |
| form | `lyrics` | 5 (5) | NullPlayer's Lyrics window (`AIMPFormRole.windowStand`) | mapped | unverified | its key opens and closes the Lyrics window; a form docked in the deck (Telos) is the deck's |
| form | `lyricswindow` | 2 (2) | NullPlayer's Lyrics window (`AIMPFormRole.windowStand`) | mapped | unverified | its key opens and closes the Lyrics window; a form docked in the deck (Telos) is the deck's |
| form | `menu` | 2 (2) | — | gap | unverified |  |
| form | `newform` | 2 (2) | — | gap | unverified | answered elsewhere in 7 skins |
| form | `newform1` | 2 (2) | — | gap | unverified | answered elsewhere in 3 skins |
| form | `tcctrl1` | 2 (2) | — | gap | unverified |  |
| form | `tcf` | 2 (2) | — | gap | unverified |  |
| form | `af90_infoframe` | 1 (1) | — | gap | unverified |  |
| form | `albumcover02` | 1 (1) | — | gap | unverified |  |
| form | `cart` | 1 (1) | — | gap | unverified |  |
| form | `cov` | 1 (1) | — | gap | unverified |  |
| form | `coverviewtray` | 1 (1) | — | gap | unverified |  |
| form | `customqfi` | 1 (1) | — | gap | unverified |  |
| form | `dual_infoframe` | 1 (1) | — | gap | unverified |  |
| form | `eko` | 1 (1) | — | gap | unverified |  |
| form | `fulllyricswindow` | 1 (1) | NullPlayer's Lyrics window (`AIMPFormRole.windowStand`) | mapped | unverified | its key opens and closes the Lyrics window; a form docked in the deck (Telos) is the deck's |
| form | `info1window` | 1 (1) | — | gap | unverified |  |
| form | `info2window` | 1 (1) | — | gap | unverified |  |
| form | `infobox` | 1 (1) | — | gap | unverified |  |
| form | `lyricstry` | 1 (1) | NullPlayer's Lyrics window (`AIMPFormRole.windowStand`) | mapped | unverified | its key opens and closes the Lyrics window; a form docked in the deck (Telos) is the deck's |
| form | `menegeroftabs` | 1 (1) | — | gap | unverified |  |
| form | `mineqfi` | 1 (1) | — | gap | unverified |  |
| form | `qfi_artwindow` | 1 (1) | — | gap | unverified |  |
| form | `r60_infoframe` | 1 (1) | — | gap | unverified |  |
| form | `rl` | 1 (1) | — | gap | unverified |  |
| form | `rx80_infoframe` | 1 (1) | — | gap | unverified |  |
| form | `skin_info` | 1 (1) | — | gap | unverified | answered elsewhere in 2 skins |
| form | `ta2066_infoframe` | 1 (1) | — | gap | unverified |  |
| form | `ta2250_infoframe` | 1 (1) | — | gap | unverified |  |
| form | `tab` | 1 (1) | — | gap | unverified |  |
| form | `tc2` | 1 (1) | — | gap | unverified |  |
| form | `tc2frame` | 1 (1) | — | gap | unverified |  |
| form | `tcaimp2childwindow` | 1 (1) | — | gap | unverified |  |
| form | `tcartwindow` | 1 (1) | — | gap | unverified |  |
| form | `tcnormalwindow` | 1 (1) | — | gap | unverified |  |
| form | `tcwinampwindow` | 1 (1) | — | gap | unverified |  |
| form | `tcwmprevertwindow` | 1 (1) | — | gap | unverified |  |
| form | `tech2_infoframe` | 1 (1) | — | gap | unverified |  |
| form | `tray_playlist` | 1 (1) | — | gap | unverified |  |
| form | `traycontrol2` | 1 (1) | — | gap | unverified | the tray mini player |
| form | `traycontrol_2_frame` | 1 (1) | — | gap | unverified | the tray mini player |
| form | `traycontrol_flow` | 1 (1) | — | gap | unverified | the tray mini player |
| form | `traycontrolalbumcover` | 1 (1) | — | gap | unverified | the tray mini player |
| form | `traycontroldefault` | 1 (1) | — | gap | unverified | the tray mini player |
| form | `traycontrolflowh` | 1 (1) | — | gap | unverified | the tray mini player |
| form | `traycontrolflowv` | 1 (1) | — | gap | unverified | the tray mini player |
| form | `traycontrolmodern` | 1 (1) | — | gap | unverified | the tray mini player |
| form | `traycontrolvertical` | 1 (1) | — | gap | unverified | the tray mini player |
| form | `traycoverflow` | 1 (1) | — | gap | unverified |  |
| form | `traydisplay` | 1 (1) | — | gap | unverified |  |
| form | `traylyricswindow` | 1 (1) | NullPlayer's Lyrics window (`AIMPFormRole.windowStand`) | mapped | unverified | its key opens and closes the Lyrics window; a form docked in the deck (Telos) is the deck's |
| form | `traypl` | 1 (1) | — | gap | unverified |  |
| form | `traysettingsframe` | 1 (1) | — | gap | unverified |  |
| form | `traysettingspectrum` | 1 (1) | — | gap | unverified |  |
| form | `trayspectrumframe` | 1 (1) | — | gap | unverified |  |
| form | `trayunderframe` | 1 (1) | — | gap | unverified |  |
| form | `trayvisualisator` | 1 (1) | — | gap | unverified |  |
| form | `trayvolume` | 1 (1) | — | gap | unverified |  |
| form | `vis` | 1 (1) | — | gap | unverified | answered elsewhere in 2 skins |
| form | `window_conf` | 1 (1) | — | gap | unverified |  |
| script-member | `copytoclipboard` | 23 (34) | — | gap | unverified | the host bridge drops `CopyToClipboard` (`AIMPSkinScript+HostBridge`): a script's copy does nothing |
