# AIMP controls with no NullPlayer function

Every button, knob, slider and menu key that AIMP skins in the corpus carry and that NullPlayer did
not answer, or answered only in part, before the maintainer's assignments. **The *Assign to* column
is the maintainer's to fill**; nothing here assigns a function on its own. The rows were taken from
`skills/aimp-skin-guide/reference/function-map.md` (797 skins, rows whose status was not `mapped`)
on 2026-12-11. *Skins* is how many skins carry the control (uses in brackets); it is measured, and
`scripts/aimp_function_map.py` rewrites it whenever it regenerates the map (`reference/harness.md` §
*Corpus measurement*). *Today* and *Note* are what NullPlayer did before the assignments: `nothing`
(drawn but inert or dimmed) or `partly` (see the note). The other columns are the record of the
decision and are edited by hand. Read-outs and visibility gates are left out: they show a value and
take no click.

*Proposed default* is a suggestion only; the maintainer decides. **Assigned 2026-12-11: the
maintainer took every proposed default** ("your proposals work for me"); *Status* is what the wiring
did with each (`feature/aimp-control-defaults`). A row marked **not wired** waits on a decision or a
measurement, as its status says. The four sound effects (Echo, Reverb, Flanger, Chorus), deferred
2026-12-11, were assigned 2026-12-12 (row 69: Apple's delay and reverb units, one flanger/chorus
kernel, one Effects menu gathering the playback processing options) and wired (A73). Recording, deferred as row 67, was assigned 2026-12-12: Record records
whatever NullPlayer plays, after the EQ and effects, and Stop opens the tag dialog (A72). True Bass and Enhancer reuse the existing WOW unit
(`WMPWOWController`: TruBass level and WOW level). A default marked *(new)* needed a small
NullPlayer feature that did not exist yet; every other default uses one that does.

## Buttons and keys (actions) — 74

| AIMP control | Skins | Today | Note | Proposed default | Assign to | Status |
|---|---|---|---|---|---|---|
| `acPlayerRadioCapture` | 599 (2373) | nothing | records the playing radio stream; the Stream Ripper rips a URL with yt-dlp, not the live stream; reads unavailable (`actionAvailable(false)`) | **deferred** (row 67, recording) | records what NullPlayer plays (2026-12-12) | wired (A72) |
| `acOptionShutdown` | 465 (998) | nothing | AIMP's scheduler; NullPlayer's sleep timer pauses or stops (timed, end of track, end of queue), never shuts down | open the Sleep Timer menu (timed / end of track / end of queue) | default | wired |
| `acPlaylistNext` | 137 (324) | nothing (marked won't) | next/previous playlist tab: NullPlayer has one playlist | next track | default | wired |
| `acPlaylistPrev` | 135 (318) | nothing (marked won't) | next/previous playlist tab: NullPlayer has one playlist | previous track | default | wired |
| `acPlayerRepeatPartAB` | 122 (551) | nothing | A–B repeat: NullPlayer has none | toggle Repeat (one track) | default | wired: toggles Repeat; NullPlayer's repeat is the whole playlist (it has no repeat-one); questioned in review, kept, may change (`SKILL.md` § *Assigned controls*) |
| `acPlaylistShowPlayable` | 85 (142) | nothing | scroll the playlist to the playing track | scroll the playlist to the playing track and select it (new) | default | wired |
| `acPlaylistManager` | 70 (177) | nothing (marked won't) |  | show/hide the Playlist window | default | wired; an already-visible playlist in the main window is left alone, a hidden one is shown (#1299) |
| `acHelp` | 56 (130) | nothing (marked won't) | AIMP's help file | About nullPlayer | default | wired |
| `acPlaylistNew` | 57 (109) | nothing (marked won't) | next/previous playlist tab: NullPlayer has one playlist | Clear playlist | default | wired |
| `acUtilsAudioConverter` | 40 (66) | nothing | Utilities ▸ Audio Converter (seen in AIMP 5.40's main menu) | Show in Finder (the playing file) | default | wired |
| `acVisualFullScreen` | 37 (83) | nothing |  | open the Visualizations window full screen | default | wired |
| `acSendToAudioConverter` | 31 (73) | nothing |  | Show in Finder (the selected file) | default | wired; questioned in review, kept, may change (`SKILL.md` § *Assigned controls*) |
| `acPlayerStopAtEnd` | 29 (242) | nothing |  | Sleep Timer: stop at end of current track (toggle) | default | wired |
| `acOptionPlugins` | 23 (47) | nothing (marked won't) | AIMP plugins | open the Visualizations menu | default | wired |
| `acPlaylistClose` | 21 (33) | nothing (marked won't) |  | Clear playlist | default | wired |
| `acPlaylistSave` | 22 (84) | nothing |  | Save playlist… | default | wired |
| `acOptionHotkeys` | 20 (30) | nothing (marked won't) |  | open NullPlayer's player menu | default | wired; questioned in review, kept, may change (`SKILL.md` § *Assigned controls*) |
| `acOptionLangs` | 19 (29) | nothing (marked won't) |  | open NullPlayer's player menu | default | wired; questioned in review, kept, may change (`SKILL.md` § *Assigned controls*) |
| `acPlaylistAddSelectedToBookmarks` | 17 (58) | nothing | AIMP bookmarks | Add to Queue (selected) | default | wired |
| `acPlaylistSaveAsTrackList` | 18 (21) | nothing |  | Save playlist… | default | wired |
| `acPlayableFileSetMark0` | 18 (35) | nothing | AIMP's 0–5 mark of the playing file | rate the playing track 0 (clear) — `TrackRatingService` | default | wired |
| `acMainAddPlaylist` | 17 (54) | nothing |  | open playlist file (add) | default | wired |
| `acPlayableFileSetMark1` | 17 (33) | nothing | AIMP's 0–5 mark of the playing file | rate the playing track 1 star | default | wired |
| `acPlayableFileSetMark2` | 17 (33) | nothing | AIMP's 0–5 mark of the playing file | rate the playing track 2 stars | default | wired |
| `acPlayableFileSetMark3` | 17 (33) | nothing | AIMP's 0–5 mark of the playing file | rate the playing track 3 stars | default | wired |
| `acPlayableFileSetMark4` | 17 (33) | nothing | AIMP's 0–5 mark of the playing file | rate the playing track 4 stars | default | wired |
| `acPlayableFileSetMark5` | 17 (33) | nothing | AIMP's 0–5 mark of the playing file | rate the playing track 5 stars | default | wired |
| `acPlaylistFindNewFiles` | 17 (43) | nothing |  | Refresh Library | default | wired |
| `acQueueManager` | 13 (34) | nothing |  | show/hide the Playlist window (NullPlayer's queue is the playlist) | default | wired; an already-visible playlist in the main window is left alone, a hidden one is shown (#1299) |
| `acMainOpenFolder` | 9 (15) | nothing |  | Add folder… | default | wired |
| `acPlayableFileFindInML` | 12 (18) | nothing |  | Show in Library Browser (playing) | default | partly: opens the library; the browser cannot yet be pointed at one track |
| `acPlaylistRename` | 11 (24) | nothing (marked won't) |  | no-op (one playlist): leave dimmed | default | left dimmed, as proposed |
| `acPlaylistReverse` | 11 (24) | nothing |  | reverse the playlist order | default | wired |
| `acMainBookmarksManager` | 5 (7) | nothing | AIMP bookmarks | show the Library window | default | wired |
| `acPlaylistInsertAfterPlayingItem` | 10 (20) | nothing |  | Play Next (selected) | default | wired |
| `acMainDSPManagerVolumeNormalization` | 9 (16) | nothing |  | toggle Volume Normalization | default | wired |
| `acPlaylistDeleteAll` | 18 (34) | nothing |  | Clear playlist | default | wired |
| `acMainDSPManagerSoundEffects` | 8 (12) | nothing | DSP manager pages NullPlayer lacks (effects, cross-mixing, silence remover) | open the WOW/TruBass (SRS) settings | the Effects menu (2026-12-12) | wired |
| `acMainOpenFolderInNewPlaylist` | 8 (12) | nothing |  | Add folder… replacing the playlist | default | wired |
| `acPlayableFileFolder` | 7 (22) | nothing |  | Show in Finder (playing) | default | wired |
| `acPlaylistRemoveSelectedFromQueue` | 7 (14) | nothing |  | leave dimmed (no separate queue) | default | left dimmed, as proposed |
| `acMainDSPManagerCrossMixing` | 6 (13) | nothing | DSP manager pages NullPlayer lacks (effects, cross-mixing, silence remover) | toggle Sweet Fades (crossfade) | default | wired |
| `acPlayerJumpToTime` | 6 (6) | nothing |  | seek field: type a time (new) | default | wired |
| `acPlaylistDeleteNonExists` | 6 (7) | nothing |  | Find Missing Files… / remove dead entries | default | wired |
| `acPlaylistNextAndPlay` | 6 (22) | nothing (marked won't) | next/previous playlist tab: NullPlayer has one playlist | next track | default | wired |
| `acQueueClear` | 6 (13) | nothing |  | leave dimmed (no separate queue) | default | left dimmed, as proposed |
| `acMainOpenPlaylist` | 5 (6) | nothing |  | open playlist file (replace) | default | wired |
| `acPlaylistPrevAndPlay` | 5 (18) | nothing (marked won't) | next/previous playlist tab: NullPlayer has one playlist | previous track | default | wired |
| `acPlaylistReloadFromPreimage` | 5 (5) | nothing |  | Refresh Library | default | wired; questioned in review, kept, may change (`SKILL.md` § *Assigned controls*) |
| `acPlayerPauseOnNextTrack` | 4 (32) | nothing |  | Sleep Timer: pause at end of current track (toggle) | default | wired |
| `acPlaylistAddSelectedToQueue` | 6 (10) | nothing |  | Add to Queue (selected) | default | wired |
| `acPlaylistPlayFocusedItem` | 4 (4) | nothing |  | play the selected track | default | wired |
| `acPlayerRadioCaptureSingleTrack` | 3 (5) | nothing | records the playing radio stream; the Stream Ripper rips a URL with yt-dlp, not the live stream; reads unavailable (`actionAvailable(false)`) | **deferred** (row 67, recording) | records what NullPlayer plays (2026-12-12) | wired (A72) |
| `acPlaylistPlayPrevious` | 3 (4) | nothing |  | previous track | default | wired |
| `acFormsToggleTrayControlVisibility` | 2 (2) | nothing |  | Compact Mode toggle | Minimize All (2026-12-11); the skin's Mini Player where it has one (2026-12-18, ad-repo/nullplayer#1050) | wired: an alias of `acMainMinimize` (`AIMPAction`), which shows the skin's `TrayControl` form in the deck's place, else minimizes all; Compact Mode stays off under AIMP skins |
| `acMainDSPManagerSilenceRemover` | 2 (4) | nothing | DSP manager pages NullPlayer lacks (effects, cross-mixing, silence remover) | toggle Gapless Playback | default | wired |
| `acPlayableFileAddBookmark` | 2 (9) | nothing | AIMP bookmarks | Add to Queue (playing) | default | wired |
| `acPlayableFileDeletePhysically` | 2 (2) | nothing |  | no-op: never delete files from a skin key | default | left dimmed, as proposed |
| `acPlaylistCopySelectedToClipboard` | 2 (2) | nothing |  | copy the selected tracks' paths (new) | default | wired |
| `acPlaylistDeleteNonSelected` | 3 (3) | nothing |  | remove all but the selected tracks | default | wired |
| `acPlaylistReloadTags` | 2 (2) | nothing |  | re-read tags of the selected tracks (new) | default | wired |
| `acVisualNormal` | 2 (4) | nothing |  | leave full screen in the Visualizations window | default | wired |
| `acCopyTo` | 1 (1) | nothing |  | Show in Finder (selected) | default | wired |
| `acMLGroupingTreeDeleteSelected` | 1 (1) | nothing |  | no-op: never delete files from a skin key | default | left dimmed, as proposed |
| `acMLPlaySelectedFiles` | 1 (4) | nothing |  | play the selected track | default | wired |
| `acMLReloadTagsForAllFiles` | 1 (1) | nothing |  | Refresh Library | default | wired; questioned in review, kept, may change (`SKILL.md` § *Assigned controls*) |
| `acPlayerAutoJumpToNextTrack` | 1 (1) | nothing |  | toggle Gapless Playback | default | wired |
| `acPlayerCrossMixing` | 1 (1) | nothing |  | toggle Sweet Fades (crossfade) | default | wired |
| `acPlaylistCloseOthers` | 1 (1) | nothing (marked won't) |  | remove all but the selected tracks | default | wired |
| `acPlaylistDeleteSelectedPhysically` | 1 (1) | nothing |  | no-op: never delete files from a skin key | default | left dimmed, as proposed |
| `acPlaylistFindInML` | 1 (2) | nothing |  | Show in Library Browser (selected) | default | partly: opens the library; the browser cannot yet be pointed at one track |
| `acPlaylistSelectAll` | 1 (1) | nothing |  | select all in the playlist | default | wired |
| `acPlaylistSortByArtist` | 1 (1) | nothing |  | sort the playlist by artist | default | wired |
| `acPlaylistSortByFileName` | 1 (1) | nothing |  | sort the playlist by file name | default | wired |

## Knobs, sliders and switches (providers) — 61

| AIMP control | Skins | Today | Note | Proposed default | Assign to | Status |
|---|---|---|---|---|---|---|
| `prvBookmarks.ContextMenu` | 2 (3) | nothing | AIMP bookmarks | playlist menu | default | wired |
| `prvPlaylistManager.Action` | 269 (381) | nothing (marked won't) |  | show/hide the Playlist window | default | wired; an already-visible playlist in the main window is left alone, a hidden one is shown (#1299) |
| `prvVisual.ContextMenu` | 243 (1325) | partly | a right-click on a skin's visualization opens NullPlayer's player menu; answered elsewhere in 3 skins | open the Visualizations menu (engine, presets) | default | wired; not on a spectrum or level meter (2026-12-23, as `pmDisplay`) |
| `prvEcho.Action` | 211 (256) | nothing | sound effects (reverb, echo, chorus, flanger): drawn, locked (`AIMPSkinLayout+Controls.swift`) | **deferred** (row 69, sound effects) | the effect, its knob as Mix (2026-12-12) | wired (A73) |
| `prvReverb.Action` | 208 (256) | nothing | sound effects (reverb, echo, chorus, flanger): drawn, locked (`AIMPSkinLayout+Controls.swift`) | **deferred** (row 69, sound effects) | the effect, its knob as Mix (2026-12-12) | wired (A73) |
| `prvFlanger.Action` | 185 (219) | nothing | sound effects (reverb, echo, chorus, flanger): drawn, locked (`AIMPSkinLayout+Controls.swift`) | **deferred** (row 69, sound effects) | the effect, its knob as Mix (2026-12-12) | wired (A73) |
| `prvEqualizer.Curve` | 174 (285) | nothing | sound effects | open the Equalizer window | default | wired |
| `prvTrueBass.Action` | 160 (220) | nothing | the wheel over IZOT's TrueBassSlider sets `[AIMPSoundOut.DSP] TrueBass` 0 → 0.1 in AIMP 5.40; NullPlayer draws it locked | WOW **TruBass** level (`WMPWOWController.setBassLevel`) | default | wired |
| `prvEnhancer.Action` | 149 (210) | nothing | Kenwood KX-800's ENHANCER knob sets `[AIMPSoundOut.DSP] Enhancer` in AIMP 5.40; NullPlayer draws it locked (`AIMPSkinLayout+Controls.swift`) | WOW level (`WMPWOWController.setLevel`) | default | wired |
| `prvChorus.Action` | 138 (168) | nothing | sound effects (reverb, echo, chorus, flanger): drawn, locked (`AIMPSkinLayout+Controls.swift`) | **deferred** (row 69, sound effects) | the effect, its knob as Mix (2026-12-12) | wired (A73) |
| `prvEqualizer.Preset` | 315 (666) | nothing | sound effects | EQ preset menu | default | wired as a key (the preset menu); a display of the preset's name still reads empty |
| `prvEqualizer` | 53 (112) | nothing | sound effects | EQ on/off | default | no assignment needed (2026-12-11, A63): an index miscount, fixed in A66; scripts' `FindObject('prvEqualizer')` and its `Curve`/`Preset` keys are answered |
| `prvEqualizer.Band1` | 522 (608) | nothing | sound effects; answered elsewhere in 494 skins | NullPlayer EQ band (as the skins that already bind `prvEqualizer.Band1`) | default | wired: read by other providers (0–100) |
| `prvEqualizer.Band8` | 524 (612) | nothing | sound effects; answered elsewhere in 496 skins | NullPlayer EQ band (as the skins that already bind `prvEqualizer.Band8`) | default | wired: read by other providers (0–100) |
| `prvEqualizer.Band2` | 524 (606) | nothing | sound effects; answered elsewhere in 496 skins | NullPlayer EQ band (as the skins that already bind `prvEqualizer.Band2`) | default | wired: read by other providers (0–100) |
| `prvEqualizer.Band3` | 521 (599) | nothing | sound effects; answered elsewhere in 494 skins | NullPlayer EQ band (as the skins that already bind `prvEqualizer.Band3`) | default | wired: read by other providers (0–100) |
| `prvEqualizer.Band4` | 521 (602) | nothing | sound effects; answered elsewhere in 493 skins | NullPlayer EQ band (as the skins that already bind `prvEqualizer.Band4`) | default | wired: read by other providers (0–100) |
| `prvEqualizer.Band5` | 524 (603) | nothing | sound effects; answered elsewhere in 497 skins | NullPlayer EQ band (as the skins that already bind `prvEqualizer.Band5`) | default | wired: read by other providers (0–100) |
| `prvEqualizer.Band10` | 523 (605) | nothing | sound effects; answered elsewhere in 495 skins | NullPlayer EQ band (as the skins that already bind `prvEqualizer.Band10`) | default | wired: read by other providers (0–100) |
| `prvEqualizer.Band11` | 517 (594) | nothing | sound effects; answered elsewhere in 490 skins | NullPlayer EQ band (as the skins that already bind `prvEqualizer.Band11`) | default | wired: read by other providers (0–100) |
| `prvEqualizer.Band12` | 518 (599) | nothing | sound effects; answered elsewhere in 490 skins | NullPlayer EQ band (as the skins that already bind `prvEqualizer.Band12`) | default | wired: read by other providers (0–100) |
| `prvEqualizer.Band13` | 521 (599) | nothing | sound effects; answered elsewhere in 494 skins | NullPlayer EQ band (as the skins that already bind `prvEqualizer.Band13`) | default | wired: read by other providers (0–100) |
| `prvEqualizer.Band14` | 520 (601) | nothing | sound effects; answered elsewhere in 492 skins | NullPlayer EQ band (as the skins that already bind `prvEqualizer.Band14`) | default | wired: read by other providers (0–100) |
| `prvEqualizer.Band15` | 522 (601) | nothing | sound effects; answered elsewhere in 495 skins | NullPlayer EQ band (as the skins that already bind `prvEqualizer.Band15`) | default | wired: read by other providers (0–100) |
| `prvEqualizer.Band16` | 525 (606) | nothing | sound effects; answered elsewhere in 497 skins | NullPlayer EQ band (as the skins that already bind `prvEqualizer.Band16`) | default | wired: read by other providers (0–100) |
| `prvEqualizer.Band17` | 525 (603) | nothing | sound effects; answered elsewhere in 498 skins | NullPlayer EQ band (as the skins that already bind `prvEqualizer.Band17`) | default | wired: read by other providers (0–100) |
| `prvEqualizer.Band18` | 524 (613) | nothing | sound effects; answered elsewhere in 496 skins | NullPlayer EQ band (as the skins that already bind `prvEqualizer.Band18`) | default | wired: read by other providers (0–100) |
| `prvEqualizer.Band6` | 518 (598) | nothing | sound effects; answered elsewhere in 490 skins | NullPlayer EQ band (as the skins that already bind `prvEqualizer.Band6`) | default | wired: read by other providers (0–100) |
| `prvEqualizer.Band7` | 523 (601) | nothing | sound effects; answered elsewhere in 496 skins | NullPlayer EQ band (as the skins that already bind `prvEqualizer.Band7`) | default | wired: read by other providers (0–100) |
| `prvEqualizer.Band9` | 518 (601) | nothing | sound effects; answered elsewhere in 491 skins | NullPlayer EQ band (as the skins that already bind `prvEqualizer.Band9`) | default | wired: read by other providers (0–100) |
| `prvEqualizer.Band0` | 37 (53) | nothing | sound effects; answered elsewhere in 20 skins | NullPlayer EQ band (as the skins that already bind `prvEqualizer.Band0`) | default | wired: read by other providers (0–100) |
| `prvEqualizer.Band19` | 37 (53) | nothing | sound effects; answered elsewhere in 20 skins | NullPlayer EQ band (as the skins that already bind `prvEqualizer.Band19`) | default | wired: read by other providers (0–100) |
| `prvEnhancer.Progress` | 21 (33) | nothing | Kenwood KX-800's ENHANCER knob sets `[AIMPSoundOut.DSP] Enhancer` in AIMP 5.40; NullPlayer draws it locked (`AIMPSkinLayout+Controls.swift`) | WOW level (`WMPWOWController.setLevel`) | default | wired |
| `prvSpeed.Progress` | 21 (29) | partly | the knob moves them; `Progress` read as a value reads 0 | Playback Speed | default | wired |
| `prvTrueBass.Progress` | 21 (31) | nothing | the wheel over IZOT's TrueBassSlider sets `[AIMPSoundOut.DSP] TrueBass` 0 → 0.1 in AIMP 5.40; NullPlayer draws it locked | WOW **TruBass** level (`WMPWOWController.setBassLevel`) | default | wired |
| `prvPlayerState.Action` | 20 (53) | nothing | answered elsewhere in 432 skins | play/pause | default | no assignment needed (2026-12-11, A63): a display's or seek bar's `Visibility`, to be read off AIMP 5.40 (`AIMP_TASKS.md` row 96) |
| `prvTempo.Progress` | 20 (24) | partly | the knob moves them; `Progress` read as a value reads 0 | Playback Speed (tempo) | default | wired |
| `prvEqualizer.Preamp` | 592 (782) | nothing | sound effects; answered elsewhere in 591 skins | EQ preamp | default | wired |
| `prvPitch.Progress` | 19 (23) | partly | the knob moves them; `Progress` read as a value reads 0 | pitch (`PitchTuningController`) | default | wired |
| `prvReverb.Progress` | 19 (30) | nothing | sound effects | **deferred** (row 69, sound effects) | the effect, its knob as Mix (2026-12-12) | wired (A73) |
| `prvChorus.Progress` | 18 (27) | nothing | sound effects | **deferred** (row 69, sound effects) | the effect, its knob as Mix (2026-12-12) | wired (A73) |
| `prvEcho.Progress` | 18 (29) | nothing | sound effects | **deferred** (row 69, sound effects) | the effect, its knob as Mix (2026-12-12) | wired (A73) |
| `prvFlanger.Progress` | 18 (29) | nothing | sound effects | **deferred** (row 69, sound effects) | the effect, its knob as Mix (2026-12-12) | wired (A73) |
| `prvChorus` | 10 (10) | nothing | sound effects | **deferred** (row 69, sound effects) | the effect, its knob as Mix (2026-12-12) | wired (A73) |
| `prvEcho` | 10 (10) | nothing | sound effects | **deferred** (row 69, sound effects) | the effect, its knob as Mix (2026-12-12) | wired (A73) |
| `prvEnhancer` | 10 (10) | nothing | Kenwood KX-800's ENHANCER knob sets `[AIMPSoundOut.DSP] Enhancer` in AIMP 5.40; NullPlayer draws it locked (`AIMPSkinLayout+Controls.swift`) | WOW level (`WMPWOWController.setLevel`) | default | wired |
| `prvFlanger` | 10 (10) | nothing | sound effects | **deferred** (row 69, sound effects) | the effect, its knob as Mix (2026-12-12) | wired (A73) |
| `prvPitch` | 10 (10) | nothing |  | pitch (`PitchTuningController`) | default | wired |
| `prvReverb` | 10 (10) | nothing | sound effects | **deferred** (row 69, sound effects) | the effect, its knob as Mix (2026-12-12) | wired (A73) |
| `prvSpeed` | 10 (10) | nothing |  | Playback Speed | default | wired |
| `prvTempo` | 10 (10) | nothing |  | Playback Speed (tempo) | default | wired |
| `prvTrueBass` | 10 (10) | nothing | the wheel over IZOT's TrueBassSlider sets `[AIMPSoundOut.DSP] TrueBass` 0 → 0.1 in AIMP 5.40; NullPlayer draws it locked | WOW **TruBass** level (`WMPWOWController.setBassLevel`) | default | wired |
| `prvVisual.FullScreen` | 4 (5) | nothing |  | Visualizations window full screen | default | wired |
| `prvEqualizer.Auto` | 3 (26) | nothing | sound effects | EQ Profiles: auto (per-genre) on/off | default | wired |
| `prvPitch.Action` | 169 (205) | nothing | answered elsewhere in 169 skins | pitch (`PitchTuningController`) | default | wired |
| `prvBookmarks` | 2 (2) | nothing | AIMP bookmarks | playlist menu | default | wired |
| `prvQueue.Enabled` | 2 (37) | nothing |  | leave dimmed (no separate queue) | default | left dimmed, as proposed |
| `prvSpeed.Action` | 200 (240) | nothing | answered elsewhere in 200 skins | Playback Speed | default | wired |
| `prvTempo.Action` | 158 (210) | nothing | answered elsewhere in 158 skins | Playback Speed (tempo) | default | wired |
| `prvVisual` | 2 (3) | nothing |  | toggle the Visualizations window | default | wired |
| `prvEqualizer.Enabled` | 1 (2) | nothing | sound effects | EQ on/off | default | wired |

## Menu keys (pm… menus) — 25

| AIMP control | Skins | Today | Note | Proposed default | Assign to | Status |
|---|---|---|---|---|---|---|
| `pmMainMenu` | 429 (852) | partly | AIMP's: About, Help, Open files, Open folder, Scheduler, Sound Effects, Lyrics Box, Music Library, Playlist, Utilities ▸ Tag Editor / Audio Converter, Preferences, Plugins, Skins, Hotkeys, Exit | NullPlayer's player menu (as today) | default | as before: NullPlayer's player or playlist menu |
| `pmPlaylistTabs` | 420 (593) | nothing (marked won't) |  | playlist menu (one playlist) | default | wired; the library source's playlists come first in it, in "Open Playlist", by letter past 25 |
| `pmJump` | 1 (1) | nothing | a dimmed key: it opens nothing (`AIMPSkinPopup.unavailable`), not the player menu in its place | jump to track: the playlist's search field (new) | default | wired |
| `(unnamed)` | 357 (549) | partly | an AIMP 3.0 or AIMP 2 key, or a skin menu's item, whose menu the reader resolved to the player menu | NullPlayer's player menu (as today) | default | as before: NullPlayer's player or playlist menu |
| `pmDisplay` | 355 (2774) | partly |  | time display menu: Elapsed / Remaining (exists in the player menu) | the visualization display's menu (2026-12-11: the proposal misread the name) | wired: `pmDisplay` is the `PopupMenu` of a skin's `VisualDisplay` and level meters (4X, -Flo-4K, Kenwood KX-800), and AIMP 5.40 opens its visualization menu there; it opens the display's modes (NullPlayer's visual effects among them, 2026-12-18, #1041), then NullPlayer's Visualizations menu as a submenu ("Visualizations Window"). On a spectrum or level meter it is not offered (the maintainer's call, 2026-12-23): the modes draw only in a `VisualDisplay`, so a right click there opens NullPlayer's own menu (`AIMPSkinControl.rightClick`) |
| `pmPlaylistList` | 1 (3) | nothing (marked won't) |  | playlist menu (one playlist) | default | wired; it lists the library source's playlists since #1240, as AIMP 5.40's does its own, and is the playlist menu where the source has none |
| `pmQuickOptions` | 313 (597) | nothing | a dimmed key: it opens nothing (`AIMPSkinPopup.unavailable`), not the player menu in its place | NullPlayer's player menu | default | wired; questioned in review, kept, may change (`SKILL.md` § *Assigned controls*) |
| `unavailable` | 287 (532) | nothing (marked won't) | an AIMP 3.0 or AIMP 2 key's menu resolved to one NullPlayer has nothing like | NullPlayer's player menu | default | wired |
| `pmMLGroupingPresets` | 51 (111) | nothing (marked won't) | review round 4, open item 1 | the library browser's own (round-4 item 1) | default | as before: the library browser's own (round-4 item 1) |
| `pmMLGroupingTree` | 52 (54) | nothing (marked won't) | review round 4, open item 1 | the library browser's own (round-4 item 1) | default | as before: the library browser's own (round-4 item 1) |
| `pmMLTable` | 57 (77) | nothing (marked won't) | review round 4, open item 1 | the library browser's own (round-4 item 1) | default | as before: the library browser's own (round-4 item 1) |
| `pmMLDelete` | 50 (55) | nothing (marked won't) | review round 4, open item 1 | the library browser's own (round-4 item 1) | default | as before: the library browser's own (round-4 item 1) |
| `pmMLTableViews` | 33 (46) | nothing (marked won't) | review round 4, open item 1 | the library browser's own (round-4 item 1) | default | as before: the library browser's own (round-4 item 1) |
| `pmUtilities` | 138 (208) | nothing | AIMP's: Tag Editor, Audio Converter | menu: Edit Tags… (`EditTagsPanel`; a local file the library lacks, `RipTagsPanel`), Show in Finder | default | wired |
| `pmStopOptions` | 1 (1) | nothing | opens the player menu today | Sleep Timer menu | default | wired |
| `pmOpenVariants` | 1 (1) | partly |  | menu: Add files… / Add folder… / Open playlist… | default | wired |
| `EqualiserToneControlMenu` | 2 (3) | nothing | a `PopupMenu` the control's right click never opens: its `ContextMenu` action takes the click (`AIMPSkinControl+Input`) | the skin's own menu (open it on right-click) | default | no assignment needed (2026-12-11, A63): the skin's own menu, built and answered; a hinted key's left click now opens it, as in AIMP 5.40 |
| `pmMLTabs` | 2 (4) | nothing (marked won't) | review round 4, open item 1 | the library browser's own (round-4 item 1) | default | as before: the library browser's own (round-4 item 1) |
| `pmNewPlaylist` | 3 (8) | partly |  | playlist menu (one playlist) | default | wired |
| `pmTray` | 3 (4) | partly |  | NullPlayer's player menu | default | as before: NullPlayer's player or playlist menu |
| `EqualiserTone2ControlMenu` | 1 (1) | nothing | a `PopupMenu` the control's right click never opens: its `ContextMenu` action takes the click (`AIMPSkinControl+Input`) | the skin's own menu (open it on right-click) | default | no assignment needed (2026-12-11, A63): the skin's own menu, built and answered; a hinted key's left click now opens it, as in AIMP 5.40 |
| `EqualiserTone5ControlMenu` | 1 (1) | nothing | a `PopupMenu` the control's right click never opens: its `ContextMenu` action takes the click (`AIMPSkinControl+Input`) | the skin's own menu (open it on right-click) | default | no assignment needed (2026-12-11, A63): the skin's own menu, built and answered; a hinted key's left click now opens it, as in AIMP 5.40 |
| `ToneControlMenu` | 1 (2) | nothing | a `PopupMenu` the control's right click never opens: its `ContextMenu` action takes the click (`AIMPSkinControl+Input`); answered elsewhere in 1 skins | the skin's own menu (open it on right-click) | default | no assignment needed (2026-12-11, A63): the skin's own menu, built and answered; a hinted key's left click now opens it, as in AIMP 5.40 |
| `pmMisc` | 1 (1) | partly | not opened where a `ContextMenu` action takes the control's right click; answered elsewhere in 404 skins | the skin's own menu (open it on right-click) | default | as before: NullPlayer's player or playlist menu |
| `pmPlayingFileBookmarks` | 1 (1) | partly |  | playlist menu | default | wired |
