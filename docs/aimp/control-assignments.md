# AIMP controls with no NullPlayer function

Every button, knob, slider and menu key that AIMP skins in the corpus carry and that NullPlayer
does not answer, or answers only in part. **The *Assign to* column is the maintainer's to fill**;
nothing here proposes a mapping. Taken from `skills/aimp-skin-guide/reference/function-map.md`
(797 skins, rows whose status is not `mapped`), 2026-12-11. *Skins* is how many skins carry the
control (uses in brackets); it is measured, and `scripts/aimp_function_map.py` rewrites it whenever
it regenerates the map (`reference/harness.md` § *Corpus measurement*). Every other column is the
record of the decision and is edited by hand. *Today* is what NullPlayer does now: `nothing` (drawn but inert or
dimmed) or `partly` (see the note). Read-outs and visibility gates are left out: they show a
value and take no click.

*Proposed default* is a suggestion only; the maintainer decides. Recording and the four sound
effects (Echo, Reverb, Flanger, Chorus) are deferred as backlog rows 67 and 69. True Bass and
Enhancer reuse the existing WOW unit (`WMPWOWController`: TruBass level and WOW level). A default
marked *(new)* needs a small NullPlayer feature that does not exist yet; every other default uses
one that does.

## Buttons and keys (actions) — 74

| AIMP control | Skins | Today | Note | Proposed default | Assign to |
|---|---|---|---|---|---|
| `acPlayerRadioCapture` | 599 (2371) | nothing | records the playing radio stream; the Stream Ripper rips a URL with yt-dlp, not the live stream; reads unavailable (`actionAvailable(false)`) | **deferred** (row 67, recording) |  |
| `acOptionShutdown` | 465 (998) | nothing | AIMP's scheduler; NullPlayer's sleep timer pauses or stops (timed, end of track, end of queue), never shuts down | open the Sleep Timer menu (timed / end of track / end of queue) |  |
| `acPlaylistNext` | 137 (324) | nothing (marked won't) | next/previous playlist tab: NullPlayer has one playlist | next track |  |
| `acPlaylistPrev` | 135 (318) | nothing (marked won't) | next/previous playlist tab: NullPlayer has one playlist | previous track |  |
| `acPlayerRepeatPartAB` | 122 (551) | nothing | A–B repeat: NullPlayer has none | toggle Repeat (one track) |  |
| `acPlaylistShowPlayable` | 85 (142) | nothing | scroll the playlist to the playing track | scroll the playlist to the playing track and select it (new) |  |
| `acPlaylistManager` | 70 (193) | nothing (marked won't) |  | show/hide the Playlist window |  |
| `acHelp` | 58 (163) | nothing (marked won't) | AIMP's help file | About nullPlayer |  |
| `acPlaylistNew` | 58 (123) | nothing (marked won't) | next/previous playlist tab: NullPlayer has one playlist | Clear playlist |  |
| `acUtilsAudioConverter` | 41 (94) | nothing | Utilities ▸ Audio Converter (seen in AIMP 5.40's main menu) | Show in Finder (the playing file) |  |
| `acVisualFullScreen` | 37 (85) | nothing |  | open the Visualizations window full screen |  |
| `acSendToAudioConverter` | 31 (73) | nothing |  | Show in Finder (the selected file) |  |
| `acPlayerStopAtEnd` | 29 (242) | nothing |  | Sleep Timer: stop at end of current track (toggle) |  |
| `acOptionPlugins` | 23 (47) | nothing (marked won't) | AIMP plugins | open the Visualizations menu |  |
| `acPlaylistClose` | 22 (34) | nothing (marked won't) |  | Clear playlist |  |
| `acPlaylistSave` | 22 (63) | nothing |  | Save playlist… |  |
| `acOptionHotkeys` | 21 (52) | nothing (marked won't) |  | open NullPlayer's player menu |  |
| `acOptionLangs` | 19 (50) | nothing (marked won't) |  | open NullPlayer's player menu |  |
| `acPlaylistAddSelectedToBookmarks` | 19 (61) | nothing | AIMP bookmarks | Add to Queue (selected) |  |
| `acPlaylistSaveAsTrackList` | 19 (42) | nothing |  | Save playlist… |  |
| `acPlayableFileSetMark0` | 18 (35) | nothing | AIMP's 0–5 mark of the playing file | rate the playing track 0 (clear) — `TrackRatingService` |  |
| `acMainAddPlaylist` | 17 (54) | nothing |  | open playlist file (add) |  |
| `acPlayableFileSetMark1` | 17 (33) | nothing | AIMP's 0–5 mark of the playing file | rate the playing track 1 star |  |
| `acPlayableFileSetMark2` | 17 (33) | nothing | AIMP's 0–5 mark of the playing file | rate the playing track 2 stars |  |
| `acPlayableFileSetMark3` | 17 (33) | nothing | AIMP's 0–5 mark of the playing file | rate the playing track 3 stars |  |
| `acPlayableFileSetMark4` | 17 (33) | nothing | AIMP's 0–5 mark of the playing file | rate the playing track 4 stars |  |
| `acPlayableFileSetMark5` | 17 (33) | nothing | AIMP's 0–5 mark of the playing file | rate the playing track 5 stars |  |
| `acPlaylistFindNewFiles` | 17 (43) | nothing |  | Refresh Library |  |
| `acQueueManager` | 15 (40) | nothing |  | show/hide the Playlist window (NullPlayer's queue is the playlist) |  |
| `acMainOpenFolder` | 13 (19) | nothing |  | Add folder… |  |
| `acPlayableFileFindInML` | 13 (19) | nothing |  | Show in Library Browser (playing) |  |
| `acPlaylistRename` | 11 (24) | nothing (marked won't) |  | no-op (one playlist): leave dimmed |  |
| `acPlaylistReverse` | 11 (24) | nothing |  | reverse the playlist order |  |
| `acMainBookmarksManager` | 10 (16) | nothing | AIMP bookmarks | show the Library window |  |
| `acPlaylistInsertAfterPlayingItem` | 10 (20) | nothing |  | Play Next (selected) |  |
| `acMainDSPManagerVolumeNormalization` | 9 (16) | nothing |  | toggle Volume Normalization |  |
| `acPlaylistDeleteAll` | 9 (19) | nothing |  | Clear playlist |  |
| `acMainDSPManagerSoundEffects` | 8 (12) | nothing | DSP manager pages NullPlayer lacks (effects, cross-mixing, silence remover) | open the WOW/TruBass (SRS) settings |  |
| `acMainOpenFolderInNewPlaylist` | 8 (12) | nothing |  | Add folder… replacing the playlist |  |
| `acPlayableFileFolder` | 8 (28) | nothing |  | Show in Finder (playing) |  |
| `acPlaylistRemoveSelectedFromQueue` | 7 (14) | nothing |  | leave dimmed (no separate queue) |  |
| `acMainDSPManagerCrossMixing` | 6 (12) | nothing | DSP manager pages NullPlayer lacks (effects, cross-mixing, silence remover) | toggle Sweet Fades (crossfade) |  |
| `acPlayerJumpToTime` | 6 (6) | nothing |  | seek field: type a time (new) |  |
| `acPlaylistDeleteNonExists` | 6 (7) | nothing |  | Find Missing Files… / remove dead entries |  |
| `acPlaylistNextAndPlay` | 6 (24) | nothing (marked won't) | next/previous playlist tab: NullPlayer has one playlist | next track |  |
| `acQueueClear` | 6 (13) | nothing |  | leave dimmed (no separate queue) |  |
| `acMainOpenPlaylist` | 5 (6) | nothing |  | open playlist file (replace) |  |
| `acPlaylistPrevAndPlay` | 5 (20) | nothing (marked won't) | next/previous playlist tab: NullPlayer has one playlist | previous track |  |
| `acPlaylistReloadFromPreimage` | 5 (5) | nothing |  | Refresh Library |  |
| `acPlayerPauseOnNextTrack` | 4 (32) | nothing |  | Sleep Timer: pause at end of current track (toggle) |  |
| `acPlaylistAddSelectedToQueue` | 4 (7) | nothing |  | Add to Queue (selected) |  |
| `acPlaylistPlayFocusedItem` | 4 (4) | nothing |  | play the selected track |  |
| `acPlayerRadioCaptureSingleTrack` | 3 (9) | nothing | records the playing radio stream; the Stream Ripper rips a URL with yt-dlp, not the live stream; reads unavailable (`actionAvailable(false)`) | **deferred** (row 67, recording) |  |
| `acPlaylistPlayPrevious` | 3 (4) | nothing |  | previous track |  |
| `acFormsToggleTrayControlVisibility` | 2 (2) | nothing |  | Compact Mode toggle |  |
| `acMainDSPManagerSilenceRemover` | 2 (4) | nothing | DSP manager pages NullPlayer lacks (effects, cross-mixing, silence remover) | toggle Gapless Playback |  |
| `acPlayableFileAddBookmark` | 2 (10) | nothing | AIMP bookmarks | Add to Queue (playing) |  |
| `acPlayableFileDeletePhysically` | 2 (2) | nothing |  | no-op: never delete files from a skin key |  |
| `acPlaylistCopySelectedToClipboard` | 2 (2) | nothing |  | copy the selected tracks' paths (new) |  |
| `acPlaylistDeleteNonSelected` | 2 (2) | nothing |  | remove all but the selected tracks |  |
| `acPlaylistReloadTags` | 2 (2) | nothing |  | re-read tags of the selected tracks (new) |  |
| `acVisualNormal` | 2 (4) | nothing |  | leave full screen in the Visualizations window |  |
| `acCopyTo` | 1 (1) | nothing |  | Show in Finder (selected) |  |
| `acMLGroupingTreeDeleteSelected` | 1 (1) | nothing |  | no-op: never delete files from a skin key |  |
| `acMLPlaySelectedFiles` | 1 (6) | nothing |  | play the selected track |  |
| `acMLReloadTagsForAllFiles` | 1 (1) | nothing |  | Refresh Library |  |
| `acPlayerAutoJumpToNextTrack` | 1 (1) | nothing |  | toggle Gapless Playback |  |
| `acPlayerCrossMixing` | 1 (2) | nothing |  | toggle Sweet Fades (crossfade) |  |
| `acPlaylistCloseOthers` | 1 (1) | nothing (marked won't) |  | remove all but the selected tracks |  |
| `acPlaylistDeleteSelectedPhysically` | 1 (1) | nothing |  | no-op: never delete files from a skin key |  |
| `acPlaylistFindInML` | 1 (2) | nothing |  | Show in Library Browser (selected) |  |
| `acPlaylistSelectAll` | 1 (1) | nothing |  | select all in the playlist |  |
| `acPlaylistSortByArtist` | 1 (1) | nothing |  | sort the playlist by artist |  |
| `acPlaylistSortByFileName` | 1 (1) | nothing |  | sort the playlist by file name |  |

## Knobs, sliders and switches (providers) — 61

| AIMP control | Skins | Today | Note | Proposed default | Assign to |
|---|---|---|---|---|---|
| `prvBookmarks.ContextMenu` | 366 (427) | nothing | AIMP bookmarks | playlist menu |  |
| `prvPlaylistManager.Action` | 269 (382) | nothing (marked won't) |  | show/hide the Playlist window |  |
| `prvVisual.ContextMenu` | 243 (1304) | partly | a right-click on a skin's visualization opens NullPlayer's player menu; answered elsewhere in 3 skins | open the Visualizations menu (engine, presets) |  |
| `prvEcho.Action` | 211 (256) | nothing | sound effects (reverb, echo, chorus, flanger): drawn, locked (`AIMPSkinLayout+Controls.swift`) | **deferred** (row 69, sound effects) |  |
| `prvReverb.Action` | 208 (256) | nothing | sound effects (reverb, echo, chorus, flanger): drawn, locked (`AIMPSkinLayout+Controls.swift`) | **deferred** (row 69, sound effects) |  |
| `prvFlanger.Action` | 185 (219) | nothing | sound effects (reverb, echo, chorus, flanger): drawn, locked (`AIMPSkinLayout+Controls.swift`) | **deferred** (row 69, sound effects) |  |
| `prvEqualizer.Curve` | 174 (285) | nothing | sound effects | open the Equalizer window |  |
| `prvTrueBass.Action` | 160 (220) | nothing | the wheel over IZOT's TrueBassSlider sets `[AIMPSoundOut.DSP] TrueBass` 0 → 0.1 in AIMP 5.40; NullPlayer draws it locked | WOW **TruBass** level (`WMPWOWController.setBassLevel`) |  |
| `prvEnhancer.Action` | 149 (210) | nothing | Kenwood KX-800's ENHANCER knob sets `[AIMPSoundOut.DSP] Enhancer` in AIMP 5.40; NullPlayer draws it locked (`AIMPSkinLayout+Controls.swift`) | WOW level (`WMPWOWController.setLevel`) |  |
| `prvChorus.Action` | 138 (168) | nothing | sound effects (reverb, echo, chorus, flanger): drawn, locked (`AIMPSkinLayout+Controls.swift`) | **deferred** (row 69, sound effects) |  |
| `prvEqualizer.Preset` | 73 (182) | nothing | sound effects | EQ preset menu |  |
| `prvEqualizer` | 53 (112) | nothing | sound effects | EQ on/off |  |
| `prvEqualizer.Band1` | 47 (67) | nothing | sound effects; answered elsewhere in 494 skins | NullPlayer EQ band (as the skins that already bind `prvEqualizer.Band1`) |  |
| `prvEqualizer.Band8` | 46 (62) | nothing | sound effects; answered elsewhere in 496 skins | NullPlayer EQ band (as the skins that already bind `prvEqualizer.Band8`) |  |
| `prvEqualizer.Band2` | 45 (56) | nothing | sound effects; answered elsewhere in 496 skins | NullPlayer EQ band (as the skins that already bind `prvEqualizer.Band2`) |  |
| `prvEqualizer.Band3` | 45 (56) | nothing | sound effects; answered elsewhere in 494 skins | NullPlayer EQ band (as the skins that already bind `prvEqualizer.Band3`) |  |
| `prvEqualizer.Band4` | 45 (56) | nothing | sound effects; answered elsewhere in 493 skins | NullPlayer EQ band (as the skins that already bind `prvEqualizer.Band4`) |  |
| `prvEqualizer.Band5` | 45 (56) | nothing | sound effects; answered elsewhere in 497 skins | NullPlayer EQ band (as the skins that already bind `prvEqualizer.Band5`) |  |
| `prvEqualizer.Band10` | 44 (55) | nothing | sound effects; answered elsewhere in 495 skins | NullPlayer EQ band (as the skins that already bind `prvEqualizer.Band10`) |  |
| `prvEqualizer.Band11` | 44 (55) | nothing | sound effects; answered elsewhere in 490 skins | NullPlayer EQ band (as the skins that already bind `prvEqualizer.Band11`) |  |
| `prvEqualizer.Band12` | 44 (55) | nothing | sound effects; answered elsewhere in 490 skins | NullPlayer EQ band (as the skins that already bind `prvEqualizer.Band12`) |  |
| `prvEqualizer.Band13` | 44 (55) | nothing | sound effects; answered elsewhere in 494 skins | NullPlayer EQ band (as the skins that already bind `prvEqualizer.Band13`) |  |
| `prvEqualizer.Band14` | 44 (55) | nothing | sound effects; answered elsewhere in 492 skins | NullPlayer EQ band (as the skins that already bind `prvEqualizer.Band14`) |  |
| `prvEqualizer.Band15` | 44 (55) | nothing | sound effects; answered elsewhere in 495 skins | NullPlayer EQ band (as the skins that already bind `prvEqualizer.Band15`) |  |
| `prvEqualizer.Band16` | 44 (55) | nothing | sound effects; answered elsewhere in 497 skins | NullPlayer EQ band (as the skins that already bind `prvEqualizer.Band16`) |  |
| `prvEqualizer.Band17` | 44 (55) | nothing | sound effects; answered elsewhere in 498 skins | NullPlayer EQ band (as the skins that already bind `prvEqualizer.Band17`) |  |
| `prvEqualizer.Band18` | 44 (63) | nothing | sound effects; answered elsewhere in 496 skins | NullPlayer EQ band (as the skins that already bind `prvEqualizer.Band18`) |  |
| `prvEqualizer.Band6` | 44 (55) | nothing | sound effects; answered elsewhere in 490 skins | NullPlayer EQ band (as the skins that already bind `prvEqualizer.Band6`) |  |
| `prvEqualizer.Band7` | 44 (55) | nothing | sound effects; answered elsewhere in 496 skins | NullPlayer EQ band (as the skins that already bind `prvEqualizer.Band7`) |  |
| `prvEqualizer.Band9` | 44 (55) | nothing | sound effects; answered elsewhere in 491 skins | NullPlayer EQ band (as the skins that already bind `prvEqualizer.Band9`) |  |
| `prvEqualizer.Band0` | 25 (29) | nothing | sound effects; answered elsewhere in 20 skins | NullPlayer EQ band (as the skins that already bind `prvEqualizer.Band0`) |  |
| `prvEqualizer.Band19` | 25 (29) | nothing | sound effects; answered elsewhere in 20 skins | NullPlayer EQ band (as the skins that already bind `prvEqualizer.Band19`) |  |
| `prvEnhancer.Progress` | 21 (33) | nothing | Kenwood KX-800's ENHANCER knob sets `[AIMPSoundOut.DSP] Enhancer` in AIMP 5.40; NullPlayer draws it locked (`AIMPSkinLayout+Controls.swift`) | WOW level (`WMPWOWController.setLevel`) |  |
| `prvSpeed.Progress` | 21 (29) | partly | the knob moves them; `Progress` read as a value reads 0 | Playback Speed |  |
| `prvTrueBass.Progress` | 21 (31) | nothing | the wheel over IZOT's TrueBassSlider sets `[AIMPSoundOut.DSP] TrueBass` 0 → 0.1 in AIMP 5.40; NullPlayer draws it locked | WOW **TruBass** level (`WMPWOWController.setBassLevel`) |  |
| `prvPlayerState.Action` | 20 (53) | nothing | answered elsewhere in 432 skins | play/pause |  |
| `prvTempo.Progress` | 20 (24) | partly | the knob moves them; `Progress` read as a value reads 0 | Playback Speed (tempo) |  |
| `prvEqualizer.Preamp` | 19 (85) | nothing | sound effects; answered elsewhere in 591 skins | EQ preamp |  |
| `prvPitch.Progress` | 19 (23) | partly | the knob moves them; `Progress` read as a value reads 0 | pitch (`PitchTuningController`) |  |
| `prvReverb.Progress` | 19 (30) | nothing | sound effects | **deferred** (row 69, sound effects) |  |
| `prvChorus.Progress` | 18 (27) | nothing | sound effects | **deferred** (row 69, sound effects) |  |
| `prvEcho.Progress` | 18 (29) | nothing | sound effects | **deferred** (row 69, sound effects) |  |
| `prvFlanger.Progress` | 18 (29) | nothing | sound effects | **deferred** (row 69, sound effects) |  |
| `prvChorus` | 10 (10) | nothing | sound effects | **deferred** (row 69, sound effects) |  |
| `prvEcho` | 10 (10) | nothing | sound effects | **deferred** (row 69, sound effects) |  |
| `prvEnhancer` | 10 (10) | nothing | Kenwood KX-800's ENHANCER knob sets `[AIMPSoundOut.DSP] Enhancer` in AIMP 5.40; NullPlayer draws it locked (`AIMPSkinLayout+Controls.swift`) | WOW level (`WMPWOWController.setLevel`) |  |
| `prvFlanger` | 10 (10) | nothing | sound effects | **deferred** (row 69, sound effects) |  |
| `prvPitch` | 10 (10) | nothing |  | pitch (`PitchTuningController`) |  |
| `prvReverb` | 10 (10) | nothing | sound effects | **deferred** (row 69, sound effects) |  |
| `prvSpeed` | 10 (10) | nothing |  | Playback Speed |  |
| `prvTempo` | 10 (10) | nothing |  | Playback Speed (tempo) |  |
| `prvTrueBass` | 10 (10) | nothing | the wheel over IZOT's TrueBassSlider sets `[AIMPSoundOut.DSP] TrueBass` 0 → 0.1 in AIMP 5.40; NullPlayer draws it locked | WOW **TruBass** level (`WMPWOWController.setBassLevel`) |  |
| `prvVisual.FullScreen` | 4 (5) | nothing |  | Visualizations window full screen |  |
| `prvEqualizer.Auto` | 3 (26) | nothing | sound effects | EQ Profiles: auto (per-genre) on/off |  |
| `prvPitch.Action` | 3 (4) | nothing | answered elsewhere in 169 skins | pitch (`PitchTuningController`) |  |
| `prvBookmarks` | 2 (2) | nothing | AIMP bookmarks | playlist menu |  |
| `prvQueue.Enabled` | 2 (37) | nothing |  | leave dimmed (no separate queue) |  |
| `prvSpeed.Action` | 2 (3) | nothing | answered elsewhere in 200 skins | Playback Speed |  |
| `prvTempo.Action` | 2 (3) | nothing | answered elsewhere in 158 skins | Playback Speed (tempo) |  |
| `prvVisual` | 2 (3) | nothing |  | toggle the Visualizations window |  |
| `prvEqualizer.Enabled` | 1 (2) | nothing | sound effects | EQ on/off |  |

## Menu keys (pm… menus) — 25

| AIMP control | Skins | Today | Note | Proposed default | Assign to |
|---|---|---|---|---|---|
| `pmMainMenu` | 429 (860) | partly | AIMP's: About, Help, Open files, Open folder, Scheduler, Sound Effects, Lyrics Box, Music Library, Playlist, Utilities ▸ Tag Editor / Audio Converter, Preferences, Plugins, Skins, Hotkeys, Exit | NullPlayer's player menu (as today) |  |
| `pmPlaylistTabs` | 420 (600) | nothing (marked won't) |  | playlist menu (one playlist) |  |
| `pmJump` | 391 (818) | nothing | a dimmed key: it opens nothing (`AIMPSkinPopup.unavailable`), not the player menu in its place | jump to track: the playlist's search field (new) |  |
| `(unnamed)` | 356 (360) | partly | an AIMP 3.0 or AIMP 2 key, or a skin menu's item, whose menu the reader resolved to the player menu | NullPlayer's player menu (as today) |  |
| `pmDisplay` | 355 (2779) | partly |  | time display menu: Elapsed / Remaining (exists in the player menu) |  |
| `pmPlaylistList` | 324 (459) | nothing (marked won't) |  | playlist menu (one playlist) |  |
| `pmQuickOptions` | 313 (598) | nothing | a dimmed key: it opens nothing (`AIMPSkinPopup.unavailable`), not the player menu in its place | NullPlayer's player menu |  |
| `unavailable` | 287 (532) | nothing (marked won't) | an AIMP 3.0 or AIMP 2 key's menu resolved to one NullPlayer has nothing like | NullPlayer's player menu |  |
| `pmMLGroupingPresets` | 266 (559) | nothing (marked won't) | review round 4, open item 1 | the library browser's own (round-4 item 1) |  |
| `pmMLGroupingTree` | 266 (269) | nothing (marked won't) | review round 4, open item 1 | the library browser's own (round-4 item 1) |  |
| `pmMLTable` | 266 (295) | nothing (marked won't) | review round 4, open item 1 | the library browser's own (round-4 item 1) |  |
| `pmMLDelete` | 264 (285) | nothing (marked won't) | review round 4, open item 1 | the library browser's own (round-4 item 1) |  |
| `pmMLTableViews` | 217 (307) | nothing (marked won't) | review round 4, open item 1 | the library browser's own (round-4 item 1) |  |
| `pmUtilities` | 138 (208) | nothing | AIMP's: Tag Editor, Audio Converter | menu: Edit Tags… (`EditTagsPanel`), Show in Finder |  |
| `pmStopOptions` | 113 (186) | nothing | opens the player menu today | Sleep Timer menu |  |
| `pmOpenVariants` | 19 (24) | partly |  | menu: Add files… / Add folder… / Open playlist… |  |
| `EqualiserToneControlMenu` | 5 (9) | nothing | a `PopupMenu` the control's right click never opens: its `ContextMenu` action takes the click (`AIMPSkinControl+Input`) | the skin's own menu (open it on right-click) |  |
| `pmMLTabs` | 3 (8) | nothing (marked won't) | review round 4, open item 1 | the library browser's own (round-4 item 1) |  |
| `pmNewPlaylist` | 3 (8) | partly |  | playlist menu (one playlist) |  |
| `pmTray` | 3 (4) | partly |  | NullPlayer's player menu |  |
| `EqualiserTone2ControlMenu` | 1 (2) | nothing | a `PopupMenu` the control's right click never opens: its `ContextMenu` action takes the click (`AIMPSkinControl+Input`) | the skin's own menu (open it on right-click) |  |
| `EqualiserTone5ControlMenu` | 1 (2) | nothing | a `PopupMenu` the control's right click never opens: its `ContextMenu` action takes the click (`AIMPSkinControl+Input`) | the skin's own menu (open it on right-click) |  |
| `ToneControlMenu` | 1 (2) | nothing | a `PopupMenu` the control's right click never opens: its `ContextMenu` action takes the click (`AIMPSkinControl+Input`); answered elsewhere in 1 skins | the skin's own menu (open it on right-click) |  |
| `pmMisc` | 1 (1) | partly | not opened where a `ContextMenu` action takes the control's right click; answered elsewhere in 404 skins | the skin's own menu (open it on right-click) |  |
| `pmPlayingFileBookmarks` | 1 (1) | partly |  | playlist menu |  |
