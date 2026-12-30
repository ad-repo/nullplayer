# Plexamp Skins — open backlog

The only live backlog for the Plexamp (`.plexampskin`, `skin.json`) skin family, and a list of open
rows — nothing else. Read `skills/plexamp-skin-guide/SKILL.md` before picking anything up.

- The locked decisions are [`docs/plexamp/phase-0-decision-record.md`](../docs/plexamp/phase-0-decision-record.md).
- Rows are numbered `P1`, `P2`, … in the order filed; a closed row is removed in the change that
  closes it, to [`docs/plexamp/backlog-archive.md`](../docs/plexamp/backlog-archive.md). The next free number is P55.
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
| P42 | **[App] A pending import can overwrite a newer pick's remembered skin.** The Plexamp importer now checks for cancellation before its selection write (`PlexampSkin/PlexampSkinImporter.swift`), so a pick made during a Plexamp import keeps its selection. Left: the other importers' `select` calls (Sonique, WMP, Audion, AIMP) have the same shape and need the same check, each in its own importer: other families, so it waits for the user's permission. Found by CodeRabbit on PR 1270 | Sonique, WMP, Audion, AIMP | a pick made during an import leaves the remembered skin equal to the last pick, in every family's import path |
| P43 | **[App] A completed removal can clear a newer pick.** `removeInstalledSkin` (`App/SkinFileMainWindow+SkinsMenu.swift`) calls `resetToUnskinned()` when the removal finishes, which cancels any load and clears the saved choice whatever is selected by then. Remove skin A, and pick B while the removal runs: B's load is cancelled, the built-in skin shows, and the choice is cleared, though B stays installed. Fix is in the shared function, so it names every family it touches: reset only when the removed skin is the selected one. Found by CodeRabbit on PR 1270 | Audion, Sonique, AIMP, Plexamp | a pick made while a removal runs is still selected after the removal, in every family's removal |
| P44 | **[Tests] `PlexampSkinHostTests.testAFailedCoverIsNotAskedForEveryFrame` fails after `AIMPSkinSurfaceRoutingTests` in one process.** It counts every request for its cover and gets 2, not 1. Measured 2026-12-27: `xcrun xctest -XCTest NullPlayerAppTests.AIMPSkinSurfaceRoutingTests,NullPlayerAppTests.PlexampSkinHostTests` on the built bundle fails; the Plexamp class alone, or after `AIMPSkinAudioEngineHostTests` or `AIMPSkinMiniPlayerTests`, passes. The host itself waits 60 s (`coverRetry`), so the second request is another requester's: probably the library window the AIMP suite opens and only orders out, which fetches the playing track's cover as well (not confirmed). It passed in one full run and failed in a run split by `--filter 'AIMP\|Plexamp'`. Found while testing #1274 | — | the two suites pass in one process, in that order |

## From the oracle (2026-12-25)

Measured against Plexamp desktop's captures (`reference/harness.md` § *The oracle*; captures and sheets in
`~/Library/Application Support/NullPlayer/PlexampOracle/`). Agents were stopped mid-task; what they left is noted.

| ID | Item | Skins | Exit |
|---|---|---|---|
| P36 | **The Plexamp corpus to the corpus store.** The user wants the corpus (`~/Library/Application Support/NullPlayer/PlexampSkins`, 98 skins on 2026-12-26; the three all-rights-reserved gallery skins, `ipod-classic`, `lucid` and `obsidian-kintsugi`, stay out of any store) moved out of the one machine. The nearest store is `ad-repo/nullplayer-oracle-data` (private; release tarballs that unpack into `~/Library/Application Support/NullPlayer/`, `scripts/fetch_oracle_data.sh` pins one; AIMP and Sonique so far), which could take a `plexamp-skins.tar` beside a `plexamp-oracle.tar` (`PlexampOracle/run1`, `probe-scale`, `palette`, `palette2`, `cover-oracle.png`). Waits on the user naming the repo (a release is published to it) | 47 | the corpus and the oracle captures fetchable on a fresh checkout |
| P30 | **The cover palette, past one cover.** Measured directly with a probe skin of flat `art0`…`artAccent` boxes worn in Plexamp (`scripts/probes/probed.json`, `probe-scale/probed@960x640.png`): for The Cult's *Love* Plexamp's palette is #4b4044 #670c17 #760416 #761320, accent #880b1e. Ours now skips the cover's black and white ground as Plexamp's does (2026-12-25; all 47 at 960x640 against the oracle 9.94 to 8.89, 24 better, 5 worse: Vinyl, Flow, Shelf, Cassette, Liquid), giving #2c0e13 #6b030f #6b030f #6b030f, accent #8f020e. Left: Plexamp's art0 is a lighter muted tone and its three reds distinct; a smaller spacing (0.04) or filling from the next colours both scored worse. Fitting the rule needs Plexamp's palette for more covers, which means ProbeD worn while Plexamp plays other albums (captured 2026-12-25 for eight more covers from the user's playlist: `PlexampOracle/palette2/`, `track<k>.png` with its plain cover `cover<k>.png`, `palfit.py`'s table). Tried against all nine, none fits Plexamp's order: ours as is 0.202 mean RGB distance (art0 0.30, it takes the most common colour where Plexamp's is sometimes the most vivid), tuned (32-pixel sample, 0.18 floor) 0.180 but art0 worse, Vibrant-style swatches 0.29, region averages 0.30, median cut by population and volume (the colour-thief quantiser) 0.264 with art0 0.48. Plexamp repeats one colour when a cover has few (four the same) and its accent is often one of the four, brightened | 40+ | ProbeD's boxes within 8 levels of Plexamp's for three covers, the corpus mean not worse |
| P31 | **Rendering fidelity, skin by skin.** All 47 against the oracle (`PlexampOracleRenderTests` replaying the capture's timeline, Plexamp's own cover and, since 2026-12-25, Nirvana's waveform as Plexamp draws it): 114 renders of the 38 seekprint skins average 8.32. Fixed on the way: Trinitron's queue (its CRT tube spans player and queue through `as`, now published in one space; 16.1 to 7.4). What's left, each explained: Raygun 32-34 places its paste-up by `seed` ("the same for a track every time it plays"), which Plexamp derives from the track by its own hash and ours from its URL, so its layout can't match (ProbeG measured its clock inputs as ours: `time`, `dt` 0, `realTime`, `changed` counting, paused); Swiss 31 at 640x900 is its halftone cover's dot grid a few pixels out of phase, the rest of the window within 3-11; Cutout 26 at 640x900 places its torn pieces and confetti by `seed` and draws its title block about 15 points higher; Flurry 20-21 is snow placed by time; Vinyl 15-16 is mostly its ground tinted from the palette (P30); Wheel 22 is its LCD backlight caught lit by the capture's timing. Skins that move on the wall clock (HUD, Phosphor) land at another moment than the capture. Still to look at: Cutout's title block at 640x900, Apollonian 14, Marble 11-13, Rain 12 at 640x900; Stretch's cover, drawn since `"aspectRatio": "art"` sizes a box (2026-12-26; 640x900 9.1 to 7.3, 960x640 8.5 to 9.1), sits in the middle of its box where Plexamp's is at the box's right | 47 | each skin's remaining difference under 10 at 960x640, or explained |

## Shapes

Approved by the user 2026-12-30 from mockups; the foundation (planes, meshes, picking, the clear window) is
`plexamp-skin-guide/reference/shapes.md`. In order, a branch and a PR each, the finished shape shown to the user beside
its mockup before the next one starts.

| ID | Item | Skins | Exit |
|---|---|---|---|
| P50 | **Solid and Gatefold.** Front, back (the queue) and thickness, turned by dragging the body; two hinged panels that close to the cover. The renderer has no depth buffer or face culling yet | 101 | the queue used on the back and on the second panel |
| P51 | **Diorama.** Planes at depths following the pointer, optionally the Mac's tilt (`MarbleTilt`). A press has to go on to the plane behind where the front one is clear there | 99 | every control reached at the pointer's extremes |
| P52 | **Spill.** The backdrop drawn past the window and feathered out, by `paintColumnBackdrop`'s wider pass | 99 | the mockup's look on Haight and Flurry (without its settling snow) |
| P53 | **Scatter.** Pieces in windows of their own, places kept for each skin, and Put It Back Together | 99 | pieces moved, kept through a restart and put back |
| P54 | **GBA SP folds in Unboxed.** The mockup's handheld closes and opens on a click, its lid turning on the hinge; the player's only stands on the desktop. Needs the skin's lid and base told apart (a cut at the hinge, for this skin alone) and a place to click that is no control | 1 | the mockup's fold, every key reached when open |

## Phase 3 — the rest

| ID | Item | Skins | Exit |
|---|---|---|---|
| P39 | **A node's properties are read as raw JSON while it draws.** `PlexampNode.properties` is `[String: Any]`, read by string key and cast at each use (about 70 places in `PlexampSkin/` and `Windows/PlexampSkin/`; `grep -rn 'properties\["' Sources/NullPlayer/PlexampSkin Sources/NullPlayer/Windows/PlexampSkin`), and its expressions compile the first time they are read. That let a repeat's `from` skip the compiled cache and lose its state every frame (fixed 2026-12-26 in the review of PR 1254; 18 of 98 skins give `from` an expression). Decode each node once, as the tree is expanded, into typed properties with every expression compiled, so a key read past the cache can't be written | all | no `properties["` read outside expansion; the sweep's pictures byte-identical |
| P41 | **A key's `sound`, `soundUp` and a dial's `sound`, `soundEnd` are silent.** Found 2026-12-26 with the census: nothing in the engine plays a sound (`PlexampSkin` only reports a missing file). skins.md: they play over the music, at the system's volume for sounds, as the listener presses | `elements`, `silverline`, `tape` | each sounds on press and release, and the music goes on |
| P45 | **A heavy skin at full screen may draw below 60 fps on a slower Mac: composite on the GPU.** Core Graphics and vImage composite the skin's layers, so a frame costs by the pixel. Measured 2026-12-29 after #1342, optimised, on an M5, playing: Crossbar with its queue beside it draws in 15.8 ms at 1800×1130 points, 2x (57–60 fps), with under 1 ms to spare. The reporter's M1 is slower and was not measured. What is left is spread out: full-window blends, two GPU round trips for the turning cover and its floor, comparing kept layers, particles. Shaders, wide blurs and turns are already on Metal, each read back to the CPU; keeping the whole frame there drops the read-backs too. Measure an M1 first (`PLEXAMP_FRAME_LOG=1`). It reopens the locked decision in `docs/plexamp/phase-0-decision-record.md` § *Shaders run on Metal; the compositor is Core Graphics*, so the design is agreed with the user first | all | Crossbar at full screen on an M1, 2x, playing with its queue, logs 60 fps in `PLEXAMP_LIVE`; the oracle's mean difference is no worse than before; the sweep's differences are explained |
| P46 | **A list that runs sideways brings its rows in from above or below.** `PlexampRenderer+ListMotion.drawRepeat` moves arriving and leaving rows by a row's height, up or down, whatever the repeat's `flexDirection`. Measured 2026-12-29 in Contact (960×640, Previous): for about 0.3 s the film strip's frames roll vertically across each other, with `queueStep` set or not. Found while testing #1344 | Contact; any `row` repeat that doesn't read `item.at` or turn `animate` off | in Contact, Next and Previous slide the strip sideways only, compared with Plexamp |
| P47 | **`opens` is never set.** The spec has it go up by 1 each time the player comes into view (opened, back from the background, restored), so a skin snaps to its place instead of animating. `PlexampSkinInputs` declares it and nothing writes it: read from the code 2026-12-29, not seen on screen | 9 of the 101 in the corpus read it, and nu-metal | a window restored after a track change shows nu-metal's new cover at once, with no genie |
