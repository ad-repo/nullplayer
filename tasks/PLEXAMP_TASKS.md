# Plexamp Skins — open backlog

The only live backlog for the Plexamp (`.plexampskin`, `skin.json`) skin family, and a list of open
rows — nothing else. Read `skills/plexamp-skin-guide/SKILL.md` before picking anything up.

- The locked decisions are [`docs/plexamp/phase-0-decision-record.md`](../docs/plexamp/phase-0-decision-record.md).
- Rows are numbered `P1`, `P2`, … in the order filed; a closed row is removed in the change that
  closes it, to `docs/plexamp/backlog-archive.md` once that file exists. The next free number is P38.
- Every row that touches `App/` ends with the other families' sweeps byte-identical to the capture before it.

Ranked by how many of the 47 corpus skins need it (`reference/format.md` § *What the corpus uses*).

## Phase 2 — the window

| ID | Item | Skins | Exit |
|---|---|---|---|

## Parity with the other families

Filed 2026-12-25 from a read-only audit against Sonique, AIMP, Audion, `.wmz` and `.wal`. [App] marks a row
that touches shared code, gated on `.plexamp`.

| ID | Item | Skins | Exit |
|---|---|---|---|

## From the oracle (2026-12-25)

Measured against Plexamp desktop's captures (`reference/harness.md` § *The oracle*; captures and sheets in
`~/Library/Application Support/NullPlayer/PlexampOracle/`). Agents were stopped mid-task; what they left is noted.

| ID | Item | Skins | Exit |
|---|---|---|---|
| P36 | **The Plexamp corpus to the corpus store.** The user wants the corpus (`~/Library/Application Support/NullPlayer/PlexampSkins`, 47 skins) moved out of the one machine. The nearest store is `ad-repo/nullplayer-oracle-data` (private; release tarballs that unpack into `~/Library/Application Support/NullPlayer/`, `scripts/fetch_oracle_data.sh` pins one; AIMP and Sonique so far), which could take a `plexamp-skins.tar` beside a `plexamp-oracle.tar` (`PlexampOracle/run1`, `probe-scale`, `palette`, `palette2`, `cover-oracle.png`). Waits on the user naming the repo (a release is published to it) | 47 | the corpus and the oracle captures fetchable on a fresh checkout |
| P37 | **What the pre-PR review raised that is still to do** (fresh-agent review of the branch, 2026-12-25; the rest was fixed in 7133304d7). (1) Shared files carry Plexamp arms where `PlayerUIControllerFamily.traits` could answer (WindowManager, ContextMenuBuilder, MainWindowView, EqualizerStudioView, SkinnedSurfaceChrome, AuxiliarySurfaceWindow, PlaylistWindowController, VisualizationPreferences, SkinCatalog, MCP; WindowManager.swift:4495 `![.audion, .sonique, .plexamp].contains`) and AppCapabilities' `#if !DEBUG` gate: a shared-code refactor across families, so it waits on the user's permission. (2) The shaders compile on the main thread on a cache miss and wait on the GPU per shader node each frame (`PlexampShaderRuntime`); compiling at load needs a thread-safe handoff of the compile cache. (3) The host rebuilds the queue's content and hashes the playlist every frame, and resting is found by comparing whole frames; both want a profile before a design. (4) Split `PlexampRenderer.swift` (999 lines) by concern (repeat motion, controls, art and shaders) and `PlexampSkinHost.update` into inputs and content. (5) Two palettes (`PlexampSkin/PlexampArtPalette.swift`, `Windows/PlexampSkin/PlexampSkinPalette.swift`) to look at together. (6) `MainActor.assumeIsolated` left in the host's deinit and the track details' main-queue hop. (7) The vendored Yoga sources (about 9k lines) under `Sources/` | 47 | each part done, or decided against with its reason |
| P30 | **The cover palette, past one cover.** Measured directly with a probe skin of flat `art0`…`artAccent` boxes worn in Plexamp (`scripts/probes/probed.json`, `probe-scale/probed@960x640.png`): for The Cult's *Love* Plexamp's palette is #4b4044 #670c17 #760416 #761320, accent #880b1e. Ours now skips the cover's black and white ground as Plexamp's does (2026-12-25; all 47 at 960x640 against the oracle 9.94 to 8.89, 24 better, 5 worse: Vinyl, Flow, Shelf, Cassette, Liquid), giving #2c0e13 #6b030f #6b030f #6b030f, accent #8f020e. Left: Plexamp's art0 is a lighter muted tone and its three reds distinct; a smaller spacing (0.04) or filling from the next colours both scored worse. Fitting the rule needs Plexamp's palette for more covers, which means ProbeD worn while Plexamp plays other albums (captured 2026-12-25 for eight more covers from the user's playlist: `PlexampOracle/palette2/`, `track<k>.png` with its plain cover `cover<k>.png`, `palfit.py`'s table). Tried against all nine, none fits Plexamp's order: ours as is 0.202 mean RGB distance (art0 0.30, it takes the most common colour where Plexamp's is sometimes the most vivid), tuned (32-pixel sample, 0.18 floor) 0.180 but art0 worse, Vibrant-style swatches 0.29, region averages 0.30, median cut by population and volume (the colour-thief quantiser) 0.264 with art0 0.48. Plexamp repeats one colour when a cover has few (four the same) and its accent is often one of the four, brightened | 40+ | ProbeD's boxes within 8 levels of Plexamp's for three covers, the corpus mean not worse |
| P31 | **Rendering fidelity, skin by skin.** All 47 against the oracle (`PlexampOracleRenderTests` replaying the capture's timeline, Plexamp's own cover and, since 2026-12-25, Nirvana's waveform as Plexamp draws it): 114 renders of the 38 seekprint skins average 8.32. Fixed on the way: Trinitron's queue (its CRT tube spans player and queue through `as`, now published in one space; 16.1 to 7.4). What's left, each explained: Raygun 32-34 places its paste-up by `seed` ("the same for a track every time it plays"), which Plexamp derives from the track by its own hash and ours from its URL, so its layout can't match (ProbeG measured its clock inputs as ours: `time`, `dt` 0, `realTime`, `changed` counting, paused); Swiss 31 at 640x900 is its halftone cover's dot grid a few pixels out of phase, the rest of the window within 3-11; Cutout 26 at 640x900 places its torn pieces and confetti by `seed` and draws its title block about 15 points higher; Flurry 20-21 is snow placed by time; Vinyl 15-16 is mostly its ground tinted from the palette (P30); Wheel 22 is its LCD backlight caught lit by the capture's timing. Skins that move on the wall clock (HUD, Phosphor) land at another moment than the capture. Still to look at: Cutout's title block at 640x900, Apollonian 14, Marble 11-13, Rain 12 at 640x900 | 47 | each skin's remaining difference under 10 at 960x640, or explained |
| P32 | **Glass still draws below 60 fps.** In (2026-12-25): the 60 fps clock, resting, copy-free shader output, transparency layers bounded to what their node paints (a key that scales when pressed included), images drawn on whole pixels, and the 3D turn and blurs on the GPU (Core Image removed). `PlexampFrameCostTests` (debug build, 780x1520 px; a 960x640 Retina window is about twice the pixels): Wheel 2.5 ms, nano 3.0, Tracer 7.1, Amp 9.5, Glass 14.4, Flow 14.4. What Glass spends now (`sample`): transparency layers composited (about a third), Core Graphics' shadow blur on its text glows (vImage, about a third), image draws and a GPU wait per shader. Casting shadows on the GPU (the node offscreen, its alpha blurred by MPS and tinted) measured no faster (20.5 vs 20.4 ms, A/B). What's left is the frame as a whole on the GPU: a layer tree composited in one command buffer, the scene walk producing layers (Core Graphics only for text, paths and boxes, into small layers) and a Metal pass presenting them, then the render off the main thread with an input snapshot in and the frame and hit-test data out. Checked: reading `shadowBlur` as a standard deviation (twice the Core Graphics blur) moves none of the ten shadowed corpus skins against Plexamp at 960x640 (12.78 either way), so it stays as is | 47 | Glass and Flow under 16 ms a frame at 960x640 on a Retina window, oracle means not worse |

## Phase 3 — the rest

| ID | Item | Skins | Exit |
|---|---|---|---|
