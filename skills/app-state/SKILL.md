---
name: app-state
description: NullPlayer session-state restoration, AppStateManager, AppPersistence edition scoping, and reset paths. Use when adding a persisted preference, changing launch restoration, or working on custom editions.
---

# App State

## Save State on Quit

`AppStateManager` saves and restores session state (v2) for window visibility and layout, audio and EQ state, and playlist contents. It intentionally does not save or restore the selected or current track, seek position, or playing state, so launch starts paused with no track loaded solely because state was restored.

Save State on Quit is **on by default** (`register(defaults:)`; an explicit menu choice wins). Saving is not
only on quit: power loss, a crash or a force quit never reach `applicationWillTerminate`, so the
launch calls `startAutosave` from the `restoreSettingsState` completion in `AppDelegate`, once both
restores have applied — every 10 s, plus before system sleep and power-off. Never start it earlier: it
would overwrite the saved session with the empty launch state.

`saveState` only *captures* the session on the main thread: the playlist and radio stations are
copied as value-type arrays, so that part costs the same however long the playlist is (~2 ms in a
debug build at 1,000 or 20,000 tracks). Turning tracks into `SavedTrack`s, encoding, comparing and
writing run on the serial `saveQueue` — encoding 20,000 tracks is ~33 ms in debug, which used to run
on the main thread every tick. `SavedTrack.from` therefore takes the radio stations instead of reading
`RadioManager`. Quit, sleep and power-off use `saveStateAndWait`, because the process may not run
again. Its write goes through defaults, so no `UserDefaults.didChangeNotification` observer may use `queue: .main` (`marble-mode`, #1292). The write happens, and is logged, only when the encoded state changed (`.sortedKeys`, or
dictionary order defeats the check), so idle ticks write nothing. `clearSavedState` runs on
`saveQueue` after any queued save, and forgets the last-written copy so the next save writes.

EQ is saved per band layout (`eqBandsByLayout`, the engine's `canonicalGains`: `classic10` for Classic,
`.wal` and `.wmz`, `modern21` for Original and Metal) and restored through
`AudioEngine.restoreEQGains`, so each family keeps its exact curve across a relaunch in the other.
`canonicalGains` is the source of truth for the live node, not a cache: `programEQNode` records the
curve it applies, so the active layout always has an entry, and `setEQBand` writes both. Never read
gains back from `eqNode` to save them. `eqBands` (the active layout only, copied from the same
dictionary) is still written because older builds decode it as required; a state without
`eqBandsByLayout` is upgraded on decode from `eqBands`. The layouts a session can hold are
`EQConfiguration.persistedLayouts`.

Restore state in two phases: settings first with `restoreSettingsState`, then the playlist with `restorePlaylistState`. Load streaming tracks as placeholder `Track` objects, then fill them in with `StreamingTrackResolver.resolveQueue` (every Plex server, in batches of 100, beside the other services) and `engine.fillPlaceholders`. A filled row keeps its placeholder's ID and repaints: a reload drops every playlist's selection and scroll position.

A local row is restored from its saved metadata, never by re-reading the file on main. That
metadata includes the format (`bitrate`, `sampleRate`, `channels`) as well as the duration, because
the engine reads from disk any restored row that still lacks one (`audio-system` § *Track change vs.
format fill-in*): without it, every local row of a restored playlist was read again on every launch.

Restore never overrides a preference that is written on every change: the UI mode (`uiMode`, or a
`-uiMode` launch argument) and each family's skin selection (`modernSkinName`, `metalSkinName`,
`wmpSkinName`/`wmpSkinViewID`, `audionFaceName`; Sonique's `soniqueSkinName`, AIMP's
`aimpSkinName` and Plexamp's `plexampSkinName` are never in the session at all; nor is Plexamp's
`plexampQueueBeside`, the Skins menu's Queue Beside Player, nor `plexampSkinSounds`, its Skin Sounds). Those are always at least as new as the session's
copy, which goes stale after a force quit, a crash inside the autosave interval, or a run under
`-rememberStateEnabled NO`. The session still writes them because older builds restore from them; a
session saved in another mode is applied to the running mode.

Restore UI scale and window frames only when the saved and running `PlayerUIMode` values match exactly. Modern and Metal do not match. On a mismatch, use 100% scale and default frames while still restoring non-geometry state.

`AppPersistence.key(_:)` scopes only `rememberStateEnabled`, `savedAppState`, and legacy `*WindowFrame` keys for custom editions. Other content preferences remain shared.

When adding state:

- Keep durable preferences in `UserDefaults`.
- Put quit-session state in the `AppState` struct and decode additions with `decodeIfPresent` defaults.
- Do not move every `UserDefaults` key into `AppState`.
- Expose a reset path for any durable preference that can trap users in a hard-to-recover state.

EQ profiles are not session state. Profiles and their assignments live in their own SQLite
database, `~/Library/Application Support/NullPlayer/eq_profiles.db` (`EQProfileStore`; schema in
`eq-profiles`), read whatever Save State on Quit says — an assignment is a standing default. Their
preferences are UserDefaults: `eqProfilesEnabled` (default on), `equalizerStudioFaceplate`,
`equalizerStudioLinked` (default on), `equalizerStudioMode` (`graphic` by default), and EQ Cast's
`eqCastEnabled` (default off) and `eqCastFolder` (a path; the rendered files and their `eqcast.json`
live there, not in Application Support). Only the Equalizer Studio window is in `AppState`
(`isEqualizerStudioVisible`, `equalizerStudioWindowFrame`, `decodeIfPresent`); it is not a
centre-stack window. Its full saved frame is restored (`setFrame`, then grown to the running
family's minimum), but only when the saved UI mode matches, as for every window; otherwise it opens
at its default size, centred. It stays open across a skin-family switch — it is not a
`ModeDependentWindow` — and Compact Mode hides and restores it through the orphan sweep
(`modeDependent: false` in `managedWindowRecords`). A Studio restored open auditions its edit from launch, so assigned profiles
are not heard until it is closed. The reset path for a profile is the Studio's DELETE, which drops
its assignments too.

The sound effect windows (#1167) are in `AppState` as `soundEffectWindowFrames` (effect raw value →
frame, `decodeIfPresent`), written (with the rest of `AppState`, so only under Save State on Quit) from `SoundEffectWindowController.savedFrames` (the windows not
closed by their close button, so a hidden app's still count) and reopened by `SoundEffectWindowController.restore(_:)`. They are plain macOS windows, not the
skin's, so unlike every skinned window they reopen at their saved origin whatever the UI mode,
unless the frame is on no screen, when they open at their default place. Compact Mode, the Mini
Player and skin switches leave them alone. Their settings and presets are UserDefaults
(`soundEffects`, `soundEffectPresets`; `audio-system`), read whatever Save State on Quit says.

`Reset Saved State...` clears only the current edition's saved `AppState` blob. `VisualizationPreferences` owns visualization preference resets.

## A restored main-window *size* the skin cannot render is discarded

Restoration runs several seconds after a `.wal` skin has already sized the player to its own layout,
so it overwrites the skin. `mainFrameForRestore` guards the case where the frame was saved under a
**different** skin — but a frame saved under the *same* skin, in a session where that skin failed to
load, is trusted, and restoring it is what the next save records. It perpetuates itself.

cPro2 Dark Aluminum is the measured case: it graded *did not load* until B93 (2026-09-01), so every
frame it ever persisted is the unskinned 275×116 default, and the player reopened in a 275×200 box
over the skin's own 800×600 on every launch.

The signal is already being computed. If `clampRestoredFrame` has to change the saved **size** to make
it legal for the current skin, that size was never one this skin had — so keep the window's own size
and honour only the saved position. Gated on `uiMode == .winampModern`: the Classic and Original
windows are not sized by a skin's layout, so the signal does not exist there and their behaviour is
untouched. Self-healing — the first good frame saved is used from then on.

When a skin's own layout owns a window's size, treat "the saved value needed correcting" as evidence
the value is stale, not as something to clamp and use.
