#!/usr/bin/env python3
"""The function map's rows from aimp_demand.sh's output.

  scripts/aimp_function_map.py <demand.tsv> <rows.md>

Writes one table row per feature (kind, name, reach, NullPlayer counterpart, status, oracle, note)
for skills/aimp-skin-guide/reference/function-map.md, ordered by kind then reach. Each row's
counterpart, status, oracle and note come from `notes` below, matched by fnmatch on (kind, name),
first match wins: a decision about a feature (wired, checked in AIMP 5.40) is recorded there, then
the map regenerated. Paste the output over the map's rows; aimp_demand.sh --check guards them.
"""
import sys, fnmatch
from collections import defaultdict
demand, out = sys.argv[1], sys.argv[2]
rows = [l.rstrip("\n").split("\t") for l in list(open(demand, encoding="utf-8"))[1:]]
# (kind, feature) -> skins, uses, implemented, skins where answered. A feature answered in some
# skins and not others is listed by the skins where it is not.
reach = {}
for kind, feature, impl, skins, uses, _ in rows:
    r = reach.setdefault((kind, feature), [0, 0, "yes", 0])
    if impl == "yes": r[3] = int(skins)
    if impl == "yes" and r[2] != "yes": continue
    if impl != "yes" and r[2] == "yes": r[0] = r[1] = 0
    r[0] += int(skins); r[1] += int(uses); r[2] = impl

S = "seen 5.40"
# (counterpart, status, oracle, note); matched by fnmatch on (kind, name), first wins.
notes = [
 # Assigned by the maintainer, 2026-12-11 (`docs/aimp/control-assignments.md`): first, so they win.
 ("action", "acOptionShutdown", ("Sleep Timer menu (`ContextMenuBuilder.buildSleepTimerMenu`)", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("action", "acPlayerStopAtEnd", ("`SleepTimerManager.startEndOfTrack(action: .stop)`", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`); a second press cancels")),
 ("action", "acPlayerPauseOnNextTrack", ("`SleepTimerManager.startEndOfTrack(action: .pause)`", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`); a second press cancels")),
 ("action", "acPlaylist[NP][er]*", ("next / previous track", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`): NullPlayer has one playlist")),
 ("action", "acPlaylistPlayPrevious", ("previous track", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("action", "acPlayerRepeatPartAB", ("Repeat (`AudioEngine.repeatEnabled`)", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`): NullPlayer's repeat is the whole playlist; it has no A–B or repeat-one")),
 ("action", "acHelp", ("the maintainer's assignment (`docs/aimp/control-assignments.md`)bout", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("action", "acOptionPlugins", ("Visualizations menu", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("action", "acOption[HL]*", ("NullPlayer's player menu", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("action", "acPlayableFileFind*", ("opens the library (`WindowManager.showMediaLibrary`)", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`); the browser is not yet pointed at the track")),
 ("action", "acPlaylistFindInML", ("opens the library (`WindowManager.showMediaLibrary`)", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`); the browser is not yet pointed at the track")),
 ("action", "acMainDSPManagerSoundEffects", ("SRS menu (WOW, TruBass)", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("action", "acMainDSPManagerCrossMixing", ("Sweet Fades on/off", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("action", "acMainDSPManagerSilenceRemover", ("Gapless Playback on/off", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("action", "acMainDSPManagerVolumeNormalization", ("Volume Normalization on/off", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("action", "acPlayerCrossMixing", ("Sweet Fades on/off", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("action", "acPlayerAutoJumpToNextTrack", ("Gapless Playback on/off", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("action", "acUtilsAudioConverter", ("Show in Finder (playing)", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("action", "acPlayableFileFolder", ("Show in Finder (playing)", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("action", "acSendToAudioConverter", ("Show in Finder (selected)", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("action", "acCopyTo", ("Show in Finder (selected)", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("action", "*Bookmark*", ("the maintainer's assignment (`docs/aimp/control-assignments.md`)dd to Queue / the library window", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`): NullPlayer has no bookmarks")),
 ("action", "acPlayableFileSetMark*", ("`TrackRatingService`", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`): stars; 0 clears")),
 ("action", "acPlayerJumpToTime", ("a typed time (`AIMPSkinAudioEngineHost.askJumpToTime`)", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("action", "acPlaylist*", ("the skin's playlist (`AIMPSkinPlaylistMenuTarget`, `AudioEngine`)", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("action", "acMainOpen*", ("open playlist or folder (`PlaylistMenuBuilder`)", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("action", "acMainAddPlaylist", ("add a playlist (`PlaylistMenuBuilder.promptLoadPlaylist(replacing: false)`)", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("action", "acQueueManager", ("the playlist window", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`): NullPlayer's queue is the playlist")),
 ("action", "acML*", ("Refresh Library / play selected", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("action", "acVisual[FN]*", ("Visualizations window full screen (`WindowManager.showProjectMFullscreen`)", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("provider", "prvTrueBass*", ("WOW effect's TruBass (`WMPWOWController.setMenuLevel`)", "mapped", S, "the maintainer's assignment (`docs/aimp/control-assignments.md`); the wheel over IZOT's TrueBassSlider sets `[AIMPSoundOut.DSP] TrueBass` in AIMP 5.40")),
 ("provider", "prvEnhancer*", ("WOW effect's WOW level (`WMPWOWController.setMenuLevel`)", "mapped", S, "the maintainer's assignment (`docs/aimp/control-assignments.md`); Kenwood KX-800's ENHANCER knob sets `[AIMPSoundOut.DSP] Enhancer` in AIMP 5.40")),
 ("provider", "prvBookmarks*", ("the playlist menu", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("provider", "prvVisual.ContextMenu", ("Visualizations menu", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("provider", "prvVisual.FullScreen", ("Visualizations window full screen", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("provider", "prvVisual", ("Visualizations window", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("provider", "prvPlaylistManager.Action", ("the playlist window", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("provider", "prvEqualizer.Curve", ("opens the Equalizer window", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("provider", "prvEqualizer.Preset", ("EQ presets menu", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`); a display of the preset's name reads empty")),
 ("provider", "prvEqualizer.Auto", ("EQ Profiles on/off (`EQProfileStore.isEnabled`)", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("provider", "prvEqualizer.Band*", ("EQ bands, read 0–100 (`AIMPSkinSource.equalizerBand`)", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("provider", "prv[SPT][a-z]*", ("speed, pitch, tempo, read 0–100", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("menu", "pmStopOptions", ("Sleep Timer menu", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("menu", "pmPlaylist[TL]*", ("the playlist menu", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`): NullPlayer has one playlist")),
 ("menu", "pmNewPlaylist", ("the playlist menu", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("menu", "pmPlayingFileBookmarks", ("the playlist menu", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("menu", "pmUtilities", ("Edit Tags…, Show in Finder", "mapped", S, "the maintainer's assignment (`docs/aimp/control-assignments.md`); AIMP's: Tag Editor, Audio Converter")),
 ("menu", "pmJump", ("the window's quick search", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("menu", "pmDisplay", ("Elapsed / Remaining (`ContextMenuBuilder.buildTimerMenu`)", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("menu", "pmOpenVariants", ("the maintainer's assignment (`docs/aimp/control-assignments.md`)dd Files…, Add Directory…, Open Playlist…", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("menu", "pmQuickOptions", ("NullPlayer's player menu", "mapped", "unverified", "the maintainer's assignment (`docs/aimp/control-assignments.md`)")),
 ("action", "acPlayerPlay", ("`AIMPSkinAudioEngineHost.perform`", "mapped", S, "Kenwood KX-800: starts the deck in both")),
 ("action", "acPlayerStop", ("`AIMPSkinAudioEngineHost.perform`", "mapped", S, "Kenwood KX-800: stops in both")),
 ("action", "acEqualizerSwitch", ("EQ on/off (`AudioEngine`)", "mapped", S, "Kenwood KX-800: AIMP latches the switch, opens no window")),
 ("action", "acSearchQuick", ("`AIMPSkinMainView.perform`", "mapped", "unverified", "types into the window's search box, when it has one")),
 ("action", "acSearchAdvanced", ("`AIMPSkinMainView.perform`", "mapped", "unverified", "")),
 ("action", "acOptions", ("`AIMPSkinMainView.perform`", "mapped", "unverified", "opens NullPlayer's menu (`contextMenu()`)")),
 ("action", "acOptionSkins", ("`AIMPSkinMainView.perform`", "mapped", "unverified", "opens the AIMP skins menu (`ContextMenuBuilder.buildAIMPSkinsMenu`)")),
 ("action", "acVisualNext", ("`AIMPSkinMainView.perform`", "mapped", "unverified", "steps the visualization screen (`AIMPSkinRuntime.stepVisual`)")),
 ("action", "acVisualPrev", ("`AIMPSkinMainView.perform`", "mapped", "unverified", "steps the visualization screen (`AIMPSkinRuntime.stepVisual`)")),
 ("action", "acPlayerRadioCapture*", ("`StreamRipper/` (the seam)", "gap", "unverified", "records the playing radio stream; the Stream Ripper rips a URL with yt-dlp, not the live stream; reads unavailable (`actionAvailable(false)`)")),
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
 ("action", "*", ("—", "gap", "unverified", "")),
 ("provider", "prvBookmarks*", ("—", "gap", "unverified", "AIMP bookmarks")),
 ("provider", "prvVisual.DisplayValue", ("the visualization's on state", "mappable", "unverified", "a key or display shown by it (`Visibility`) reads 0; the displays it feeds draw NullPlayer's own analyzer")),
 ("provider", "prvVisual.ContextMenu", ("visualization menu", "partial", "unverified", "a right-click on a skin's visualization opens NullPlayer's player menu")),
 ("provider", "prvVisual*", ("visualization window (`visualizations`)", "mappable", "unverified", "")),
 ("provider", "prvPlayingFileInfo.Source", ("the track's source (file, stream)", "mappable", "unverified", "keys and displays shown by it (`Visibility`) read 0")),
 ("provider", "prvPlaylistManager*", ("one playlist", "won't", "unverified", "")),
 ("provider", "prvMusicLibraryManager*", ("`LocalFileDiscovery` scanning", "partial", "unverified", "the browser shows its own sources and scan state")),
 ("provider", "prvEnhancer*", ("—", "gap", S, "Kenwood KX-800's ENHANCER knob sets `[AIMPSoundOut.DSP] Enhancer` in AIMP 5.40; NullPlayer draws it locked (`AIMPSkinLayout+Controls.swift`)")),
 ("provider", "prvTrueBass*", ("—", "gap", S, "the wheel over IZOT's TrueBassSlider sets `[AIMPSoundOut.DSP] TrueBass` 0 → 0.1 in AIMP 5.40; NullPlayer draws it locked")),
 ("provider", "prv[RECF][a-z]*.Action", ("—", "gap", "unverified", "sound effects (reverb, echo, chorus, flanger): drawn, locked (`AIMPSkinLayout+Controls.swift`)")),
 ("provider", "prv[RECF][a-z]*", ("—", "gap", "unverified", "sound effects")),
 ("provider", "prvEqualizer.Band*", ("EQ bands (`AIMPSkinHostState.eqBand`)", "partial", "unverified", "a band's slider moves the EQ; a band read as a value (a commutator's input) reads 0")),
 ("provider", "prvEqualizer.Preset", ("EQ profiles (`eq-profiles`)", "mappable", "unverified", "")),
 ("provider", "prvEqualizer.Curve", ("EQ bands", "partial", "unverified", "an `EqualizerDisplay` draws NullPlayer's curve; its `Action` link to the curve is not followed")),
 ("provider", "prvEqualizer*", ("EQ (`Audio/`)", "partial", "unverified", "preamp, auto and enabled read as values give 0")),
 ("provider", "prvSleepTime*", ("`SleepTimerManager`", "mappable", "unverified", "reads 0:00: the time of NullPlayer's sleep timer is not modelled (`PlayerPin.sleepTimer` reads 0)")),
 ("provider", "prvScheduler*", ("`SleepTimerManager`", "mappable", "unverified", "reads 0:00: not modelled (`PlayerPin.sleepTimer` reads 0)")),
 ("provider", "prvQueue*", ("play queue (`TrackVerb`)", "mappable", "unverified", "")),
 ("provider", "prvQFI*", ("the QFI form is not opened", "won't", "unverified", "")),
 ("provider", "prv[SPT][a-z]*.Progress", ("speed, pitch, tempo", "partial", "unverified", "the knob moves them; `Progress` read as a value reads 0")),
 ("provider", "prvLocalization*", ("—", "won't", "unverified", "")),
 ("provider", "prvScrobbler*", ("—", "gap", "unverified", "Last.fm")),
 ("provider", "*", ("—", "gap", "unverified", "")),
 ("menu", "pmMainMenu", ("NullPlayer's player menu (`contextMenu()`)", "partial", S, "AIMP's: About, Help, Open files, Open folder, Scheduler, Sound Effects, Lyrics Box, Music Library, Playlist, Utilities ▸ Tag Editor / Audio Converter, Preferences, Plugins, Skins, Hotkeys, Exit")),
 ("menu", "pmStopOptions", ("sleep timer menu (`ContextMenuBuilder`)", "mappable", "unverified", "opens the player menu today")),
 ("menu", "pmPlaylist[TL]*", ("one playlist", "won't", "unverified", "")),
 ("menu", "pmML*", ("library browser's own", "won't", "unverified", "review round 4, open item 1")),
 ("menu", "pmUtilities", ("tag editor (`EditTagsPanel`)", "mappable", S, "AIMP's: Tag Editor, Audio Converter")),
 ("menu", "*ControlMenu", ("—", "gap", "unverified", "a `PopupMenu` the control's right click never opens: its `ContextMenu` action takes the click (`AIMPSkinControl+Input`)")),
 ("menu", "pmMisc", ("`AIMPSkinPopup`", "partial", "unverified", "not opened where a `ContextMenu` action takes the control's right click")),
 ("menu", "pmJump", ("—", "gap", "unverified", "a dimmed key: it opens nothing (`AIMPSkinPopup.unavailable`), not the player menu in its place")),
 ("menu", "pmQuickOptions", ("—", "gap", "unverified", "a dimmed key: it opens nothing (`AIMPSkinPopup.unavailable`), not the player menu in its place")),
 ("menu", "unavailable", ("—", "won't", "unverified", "an AIMP 3.0 or AIMP 2 key's menu resolved to one NullPlayer has nothing like")),
 ("menu", "(unnamed)", ("NullPlayer's player menu", "partial", "unverified", "an AIMP 3.0 or AIMP 2 key, or a skin menu's item, whose menu the reader resolved to the player menu")),
 ("menu", "*", ("NullPlayer's player menu", "partial", "unverified", "")),
 ("field", "*()", ("—", "gap", "unverified", "a call AIMP does not have: it reads as its first argument")),
 ("field", "*", ("—", "gap", "unverified", "reads empty")),
 ("script-member", "copytoclipboard", ("—", "gap", "unverified", "the host bridge drops `CopyToClipboard` (`AIMPSkinScript+HostBridge`): a script's copy does nothing")),
 ("form", "qfi", ("—", "gap", "unverified", "AIMP's quick file info card")),
 ("form", "traycontrol*", ("—", "gap", "unverified", "the tray mini player")),
 ("form", "dropwheel", ("—", "gap", "unverified", "AIMP's drag-and-drop wheel")),
 ("form", "*lyrics*", ("—", "gap", "unverified", "lyrics window")),
 ("form", "contextmenu", ("—", "won't", "unverified", "a skinned context menu; NullPlayer's menus are the system's")),
 ("form", "*", ("—", "gap", "unverified", "")),
]
def note(kind, name):
    """An unanswered feature's note: never a `mapped` one, which only an answered feature can be."""
    for k, pat, n in notes:
        if k == kind and n[1] != "mapped" and fnmatch.fnmatchcase(name, pat): return n
    return ("—", "gap", "unverified", "")

def include(kind, name, impl):
    if kind in ("hint", "load", "host-call"): return False
    if impl != "yes": return True
    return kind in ("action", "provider") or (kind == "menu" and name.startswith("pm"))

order = ["action", "provider", "menu", "field", "form", "script-member"]
# A name some skins use and NullPlayer answers, and other skins name without answering: partial.
unanswered_names = {}
for line in open(demand, encoding="utf-8").read().splitlines()[1:]:
    kind, name, impl, skins, _uses, _samples = line.split("\t")
    if impl == "no": unanswered_names[(kind, name)] = int(skins)
items = sorted((k for k in reach if include(k[0], k[1], reach[k][2])), key=lambda k: (order.index(k[0]), -reach[k][0], k[1]))
lines = []
for kind, name in items:
    skins, uses, impl, answered = reach[(kind, name)]
    if impl == "yes" and (kind, name) in unanswered_names:
        home = {"action": "`AIMPSkinAudioEngineHost.perform`", "provider": "dataflow (`AIMPSkinSource`)", "menu": "`AIMPSkinPopup`"}[kind]
        cp, st, orc, nt = home, "partial", "unverified", f"named but not opened in {unanswered_names[(kind, name)]} skins (a `ContextMenu` action takes the right click)"
    elif impl == "yes":
        home = {"action": "`AIMPSkinAudioEngineHost.perform`", "provider": "dataflow (`AIMPSkinSource`)", "menu": "`AIMPSkinPopup`"}[kind]
        cp, st, orc, nt = next((n for k, p, n in notes if k == kind and fnmatch.fnmatchcase(name, p) and n[1] == "mapped"), (home, "mapped", "unverified", ""))
    else:
        cp, st, orc, nt = note(kind, name)
    if impl != "yes" and answered: nt = (nt + "; " if nt else "") + f"answered elsewhere in {answered} skins"
    lines.append(f"| {kind} | `{name}` | {skins} ({uses}) | {cp} | {st} | {orc} | {nt} |")
open(out, "w").write("\n".join(lines) + "\n")
print(len(lines), "rows")
