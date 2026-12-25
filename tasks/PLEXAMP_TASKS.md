# Plexamp Skins — open backlog

The only live backlog for the Plexamp (`.plexampskin`, `skin.json`) skin family, and a list of open
rows — nothing else. Read `skills/plexamp-skin-guide/SKILL.md` before picking anything up.

- The locked decisions are [`docs/plexamp/phase-0-decision-record.md`](../docs/plexamp/phase-0-decision-record.md).
- Rows are numbered `P1`, `P2`, … in the order filed; a closed row is removed in the change that
  closes it, to `docs/plexamp/backlog-archive.md` once that file exists. The next free number is P35.
- Every row that touches `App/` ends with the other families' sweeps byte-identical to the capture before it.

Ranked by how many of the 47 corpus skins need it (`reference/format.md` § *What the corpus uses*).

## Phase 1 — engine core, headless

| ID | Item | Skins | Exit |
|---|---|---|---|
| P1 | **Load and expand.** Zip, `skin.json` and folder forms; parts, `with`, layout arithmetic, styles, blocks | 47 | every corpus skin expands with no error, under the decision record's limits |
| P2 | **The skin language.** Parser and interpreter for `program`, `library` and `"=…"` expressions | 47 | every corpus program compiles; tests cover types, `state`/`out`, the `skin.` library and the stateful functions |
| P3 | **Layout.** Yoga vendored; styles, `contain`, `safe`, text measure, `scale` | 47 | each corpus skin lays out at 390×844 and 844×390 |
| P4 | **Shaders.** SkSL → Metal for every corpus shader | 46 | every corpus shader compiles on the Metal device |
| P5 | **Render.** box, text, path, icon, art, shader, rating, seek, volume, repeat | 47 | the render sweep writes a PNG per skin per orientation |

## Phase 2 — the window

| ID | Item | Skins | Exit |
|---|---|---|---|
| P6 | **The mode.** `PlayerUIMode.plexamp`, Skins menu, import, persistence, debug gate | 47 | a corpus skin is chosen from the menu and comes back after relaunch |
| P7 | **Live inputs and keys.** player, track, art palette, queue, audio bands; actions; seek and volume | 47 | transport keys, seek and volume drive playback in 5 named skins |
| P9 | **The queue's remaining behaviour.** Drawn under the player and beside it (`queueAt`, `queueWidth`, `queueBackdrop`, `queueFade`, `scrolls`, `follow`, `item.hovered`, the playlist surface router) since 2026-12-25; still missing: the scrim's `queueScrimBlur`, the column's backdrop `bleed`/rubber-band, a row's swipe to remove and drag to move (`item.swipe`, `item.held`), `animate` as the queue moves, `pool` repeats, `fixed` nodes under a scrolled page drawn as one picture, and the live check of all of it | 46 | in 5 named skins live: the wheel scrolls the column and the page, the Playlist toggle and the `queue` key show the queue, a row's `play` key plays it, the playing row stays in view on a track change |
| P10 | **VU meters: the live check.** `PlexampSkinAudio` now feeds `levelL`/`levelR`, `waveL`/`waveR`, `fft`, the bands, beats and `overload` from the tap's full-rate stereo (`PlexampSkinAudioTests`); unchecked on screen | 4 (+10) | Cassette, Delay, HUD and Phonautograph's needles move with the music in the running app and rest at 0 paused (the wave skins, Scope among them, wait on particles, P8) |

## Parity with the other families

Filed 2026-12-25 from a read-only audit against Sonique, AIMP, Audion, `.wmz` and `.wal`. [App] marks a row
that touches shared code, gated on `.plexamp`.

| ID | Item | Skins | Exit |
|---|---|---|---|
| P12 | **A resized window comes back at 390×760** [App]. `restoreFrame` was not a `SkinFileMainWindow` requirement, so `AppStateManager.swift:1331` called the extension's top-left-only default, never the controller's size-keeping one (`PlexampSkinMainWindowController.swift:86`). Made a requirement 2026-12-25 (only Plexamp implements it, so the other families' dispatch is unchanged); unverified live | 47 | a window resized to 700×500 comes back 700×500 after a relaunch |
| P13 | **Done 2026-12-25, unchecked live** (`PlexampSkinSettings`, menu in `ContextMenuBuilder+SkinFamilies`). Was: **No Skin Settings menu.** A skin's `settings` exist only as machine variables (`PlexampSkinProgram.settings`) | 5 | Skins › Plexamp › Skin Settings lists each (bool, enum, slider), writes the variable, persists per skin, Reset to Defaults; the nano's finish set to Green survives a relaunch |
| P14 | **Done 2026-12-25, unchecked live** (`PlexampSkinHost` reads the appearance each frame). Was: **`dark` never set** (`PlexampSkinHost.update`); AIMP follows the appearance (`AIMPSkinAudioEngineHost.swift:86`) | 41 | `dark` follows the system appearance live |
| P15 | **Done 2026-12-25, unchecked live** (`WaveformCacheService` resampled to 64). Was: **`seekprint` flat**: never fed; `WaveformCacheService.loadSnapshot(for:)` has the track's loudness | 38 | the playing track's waveform, resampled to 64, feeds `seekprint` once loaded |
| P16 | **Done 2026-12-25, unchecked live** (`PlexampSkinMainView+Access`). Was: **No keyboard keys**: no `keyDown` in `PlexampSkinMainView`; the others route `MainWindowKeys.perform(event)` (`SoniqueSkinMainView.swift:325`) | 47 | Space, arrows and the shared shortcuts work with the Plexamp window key |
| P17 | **Done 2026-12-25, unchecked live** (`PlexampSkinMainView+Access`). Was: **Dropping files on the player does nothing**: no `registerForDraggedTypes`/`PlaylistDrop` (AIMP `AIMPSkinMainView.swift:235-251`) | 47 | audio, folders and playlists dropped on it are queued and play as in the other families |
| P18 | **Done 2026-12-25, unchecked live** (output menu at the key; Sonos shows `speakers`). Was: **Cast and speakers keys hidden**: `castControl`/`speakersControl` forced to 2, `casting` never set, though NullPlayer casts (`engine.isAnyCastingActive`, `ContextMenuBuilder.buildOutputDevicesMenu()`) | 40/39 | `cast` opens NullPlayer's cast menu and lights while casting; `speakers` shows with a Sonos target |
| P19 | **Done 2026-12-25, unchecked live** (`PlexampSkinRating`). Was: **Ratings not read or written**: `rating` reads 0 (unrated is -1); `rate`/`rate:n` return false; `TrackRatingService` has both | 43 | `rating` is the track's (-1 unrated); `rate`/`rate:n` set it where the service can |
| P20 | **Done 2026-12-25, unchecked live** (`MCPSkinLoad` waits for the load). Was: **The MCP server doesn't know the family** [App]: no `selectPlexampSkin` in `MCPSkinLoad.picked` (`MCP/MCPSkinLoad.swift:78`), so `skin` doesn't wait for the load; tool text and `skills/mcp-server` omit Plexamp | — | `mcp-call.sh skin '{"name":"wheel"}'` returns after `PlexampSkin: loaded 'wheel.json'`; the docs list Plexamp |
| P21 | **UI Size does nothing**: `applyUIScale` empty; the spec's desktop zoom (Normal 0.8, which the oracle lays out at) has nowhere to go | 47 | UI Size sets the stage's window points per skin point (default 0.8) |
| P22 | **Track fields left empty**: `{quality}` and `{source}` stay empty (no signal-path grade, no other server to name) and `bitDepth` reads 0, as no NullPlayer model carries a bit depth; `lossless` is guessed from the file extension | 47 | `bitDepth` and `lossless` come from the decoded format |
| P23 | **Done 2026-12-25, unchecked live** (controller `windowDidResize`). Was: **Resizing not reported to the window manager**: no `windowDidResize` (AIMP: `AIMPSkinSizing.swift`) | 47 | windows docked to the player stay docked while it is resized |
| P24 | **Done 2026-12-25, unchecked live** (`-plexampSkinPath`, `launch.sh` absolute paths). Was: **No launch path for a skin file** [App]: `-wmpSkinPath`/`-audionFacePath` exist (`AppDelegate.swift:189-205`); `launch.sh plexamp:` takes installed names only | — | `-plexampSkinPath /abs/x.plexampskin` (DEBUG) wears it and `launch.sh /abs/x.plexampskin` routes there |
| P25 | **Done 2026-12-25, unchecked live** (`PlexampSkinMainView+Access`). Was: **No accessibility**: no identifier or role on the view (AIMP `AIMPSkinMainView.swift:232-233`); keys' `label`/`role` unpublished | 47 | VoiceOver reads each key by its `label` and presses a `role: "button"` node |
| P26 | **Done 2026-12-25, unchecked live** (every family list names Plexamp; CHANGELOG bullet without an issue number). Was: **Docs and scripts that list every family omit Plexamp**: app-control launch table, app-state (`plexampSkinName`), user-guide, `enumerate_skins.sh`, skin-screenshots `capture.sh`, merge-qualification `preflight.sh`/`transport-check.sh`, `finder-open-matrix.sh`, skin-triage Phase 2/3, the blueprint's family list, CHANGELOG | — | each lists Plexamp with a command that has been run |
| P28 | **Accessibility beyond the player's keys**: queue rows, seek/volume/dial as adjustable elements with `onAdjust` | 47 | VoiceOver reads and steps the seek bar and volume, and reads the queue's rows |

## From the oracle (2026-12-25)

Measured against Plexamp desktop's captures (`reference/harness.md` § *The oracle*; captures and sheets in
`~/Library/Application Support/NullPlayer/PlexampOracle/`). Agents were stopped mid-task; what they left is noted.

| ID | Item | Skins | Exit |
|---|---|---|---|
| P29 | **Desktop column and chrome.** Plexamp's queue column is about half the window at every size (ours: `queueWidth`/38%); its player beside it is drawn larger; macOS traffic lights over the skin's top left with a `safe` top inset; the host's round close button top right for a skin with no `close` key (Crossbar, Rose); ⋯ menu keys shown in Plexamp and missing in ours (Crossbar, Rose) — the stopped layout agent's lead: our column may be painted over the player's right edge. Measured 2026-12-25 for the nano (`queueWidth: 316` points): Plexamp's column is 0.479 of the window's width at every size (460 pt at 960x640, 613 at 1280x800, 335 at 700x600, 431 at 900x900), ours 432/576/315 (6.5% narrow); Plexamp's player scale works out to its part's width over 344, ours over 390 (`reference`). Skins on the default 38% land within the padding of Plexamp's (Cassette, Unit, Swiss, Amp, Delay, Flow ~345-366 pt at 960x640) | 47 | `oracle_compare.py` on the 960x640 and 1280x800 captures shows the column, player and chrome in place for Wheel, the nano, Crossbar, Rose, Flow |
| P30 | **The cover palette.** `art0`…`art3`/`artAccent` don't match Plexamp's for the oracle's cover (Crossbar's and Rose's tints; Liquid's seekprint and play key are flat `artAccent`, a direct probe). A probe test is on branch `worktree-agent-ab391877043a7992e` | 40+ | the palette fitted so flat palette areas match the oracle within a few levels; a test pins it for `PlexampOracle/cover.png` |
| P31 | **Rendering fidelity.** Rose renders washed grey where Plexamp is dark in the live capture (`cmp-live1`, mean 91.7 at 960x640) but matches headless in the oracle state (mean 17.7, `paper` #0e0b0f as in Plexamp): the live run was taken in a different state (theme or track), so re-capture live before chasing it; shaders, blur, blends and type differ across the corpus (`cmp-live1.tsv`, worst first: the nano, Cassette, Rose, Marble, Wheel, Raygun, Liquid at 640x900/960x640) | 47 | the corpus mean in `oracle_compare.py` falls, each skin's remaining difference explained |
| P32 | **Glass still draws below 60 fps.** In (2026-12-25): the 60 fps clock, resting, copy-free shader output, transparency layers bounded to what their node paints, images drawn on whole pixels, and the 3D turn and blurs on the GPU (Core Image removed). `PlexampFrameCostTests` (debug build, 780x1520 px; a 960x640 Retina window is about twice the pixels): Wheel 2.3 ms, nano 3.0, Tracer 7.4, Amp 9.4, Flow 14.5, Glass 19.9. Glass's remaining cost is spread: transparency layers, image draws, Core Graphics shadows (blurred by vImage across cores) and a GPU wait per shader. Casting shadows on the GPU instead (the node offscreen, its alpha blurred by MPS and tinted) was tried and measured no faster (20.5 vs 20.4 ms, A/B under load): the offscreen draw, upload and GPU wait cost what the parallel CPU blur did. What's left is the frame as a whole on the GPU (a layer tree composited in one command buffer), a restructuring of the renderer to weigh against Glass alone. Note also: `shadowBlur` is a standard deviation in points (skins.md), Core Graphics reads its blur value otherwise, so our shadows may be narrower than Plexamp's — check against the oracle | 47 | Glass under 16 ms a frame at 960x640 on a Retina window, oracle means not worse |
| P34 | **The render sweep isn't deterministic for five skins.** Cassette, Flow, Phonautograph, Qobuz and Shelf flip between two renders from one run of `PlexampRenderSweepTests` to the next on the same code (means 1–10, e.g. Phonautograph's whole wall tint), so a before/after diff can't judge them. Suspects: icons fetched on first use (`PlexampIcons`, async), state shared across skins in one process | 5 | three runs of the five on one build byte-identical |
| P33 | **A multi-disc Plex album shows one disc** (NullPlayer, not the skin): The Cult – Love is 15 tracks in Plexamp and 10 in NullPlayer's `play`/search on the same AD-FLAC library | — | the album's every disc plays in order; filed in `MISC_TASKS.md` once reproduced in the library browser |

## Phase 3 — the rest

| ID | Item | Skins | Exit |
|---|---|---|---|
| P27 | **The rest of motion.** Transitions, eased `hovered`/`current` blocks, an `animate` node's entrance, `item.at` easing, real `rotateX`/`rotateY`, text `scroll`, `step` and `baselineGrid` are in (`PlexampMotion`, `PlexampBaselines`; `PlexampMotionTests`). Not yet: an `animate` node's exit (a hidden node leaves the scene at once, so nothing is left to fade), a repeat's `enter`/`exit` slides and arrivals from past the end (`item.at` 3.0 to 2.0), `crossfade`, `glyphs` (drawn 2026-12-25: `Render/PlexampGlyphs.swift`; Inter pinned to its text cut) item programs, a `stagger`ed `appear`, and `transition` on a row's layout move | 47 | each fades or slides as `skins.md` § *What a skin costs* says, checked against the oracle in Flow and the nano's Cover Flow |
| P8 | **post, seekprint, dial, and the rest of feedback** (particles drawn: `Render/PlexampParticles.swift`; feedback, warp, `blur` and `backdropBlur` drawn: `format.md` § *Feedback, warp and blur*; `settle` and a feedback's `persist` still read as nothing; blur uncached) | 12/7/4 | each draws in the skins that use it, checked against the oracle |
