# Plexamp Skins — open backlog

The only live backlog for the Plexamp (`.plexampskin`, `skin.json`) skin family, and a list of open
rows — nothing else. Read `skills/plexamp-skin-guide/SKILL.md` before picking anything up.

- The locked decisions are [`docs/plexamp/phase-0-decision-record.md`](../docs/plexamp/phase-0-decision-record.md).
- Rows are numbered `P1`, `P2`, … in the order filed; a closed row is removed in the change that
  closes it, to [`docs/plexamp/backlog-archive.md`](../docs/plexamp/backlog-archive.md). The next free number is P84.
- A row where the engine departs from the spec or from Plexamp at a level already built says `**Level <n> bug.**` after its title, and
  `**Blocks qualification**` too if it stops the level from qualifying (`skills/plexamp-compatibility/SKILL.md` § *Route 5*).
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
| P70 | **[App] The Equalizer comes back as wide as the player after a relaunch.** Measured 2026-12-31 on `main`'s player code and on `fix/plexamp-dials`, `plexamp:ipod-nano-4th-generation` at 960x640, Save State on: the Equalizer opened from the menu docks under the player at 344x145, and after ⌘Q and a relaunch is 960x145 at the same place. Once at 960 it stays so. `skills/merge-qualification/scripts/ui-flow.sh --restore <outdir>` fails on it only when the Equalizer was closed at the last quit | not tried on other skins or families | the Equalizer's frame is the same after a relaunch, whichever width it had |

## From the oracle (2026-12-25)

Measured against Plexamp desktop's captures (`reference/harness.md` § *The oracle*; captures and sheets in
`~/Library/Application Support/NullPlayer/PlexampOracle/`). Agents were stopped mid-task; what they left is noted.

| ID | Item | Skins | Exit |
|---|---|---|---|
| P36 | **The Plexamp corpus to the corpus store.** The user wants the corpus (`~/Library/Application Support/NullPlayer/PlexampSkins`, 98 skins on 2026-12-26; the three all-rights-reserved gallery skins, `ipod-classic`, `lucid` and `obsidian-kintsugi`, stay out of any store) moved out of the one machine. The nearest store is `ad-repo/nullplayer-oracle-data` (private; release tarballs that unpack into `~/Library/Application Support/NullPlayer/`, `scripts/fetch_oracle_data.sh` pins one; AIMP and Sonique so far), which could take a `plexamp-skins.tar` beside a `plexamp-oracle.tar` (`PlexampOracle/run1`, `probe-scale`, `palette`, `palette2`, `cover-oracle.png`). Waits on the user naming the repo (a release is published to it) | 47 | the corpus and the oracle captures fetchable on a fresh checkout |
| P30 | **The cover palette, past one cover.** **Level 35 bug.** Measured directly with a probe skin of flat `art0`…`artAccent` boxes worn in Plexamp (`scripts/probes/probed.json`, `probe-scale/probed@960x640.png`): for The Cult's *Love* Plexamp's palette is #4b4044 #670c17 #760416 #761320, accent #880b1e. Ours now skips the cover's black and white ground as Plexamp's does (2026-12-25; all 47 at 960x640 against the oracle 9.94 to 8.89, 24 better, 5 worse: Vinyl, Flow, Shelf, Cassette, Liquid), giving #2c0e13 #6b030f #6b030f #6b030f, accent #8f020e. Left: Plexamp's art0 is a lighter muted tone and its three reds distinct; a smaller spacing (0.04) or filling from the next colours both scored worse. Fitting the rule needs Plexamp's palette for more covers, which means ProbeD worn while Plexamp plays other albums (captured 2026-12-25 for eight more covers from the user's playlist: `PlexampOracle/palette2/`, `track<k>.png` with its plain cover `cover<k>.png`, `palfit.py`'s table). Tried against all nine, none fits Plexamp's order: ours as is 0.202 mean RGB distance (art0 0.30, it takes the most common colour where Plexamp's is sometimes the most vivid), tuned (32-pixel sample, 0.18 floor) 0.180 but art0 worse, Vibrant-style swatches 0.29, region averages 0.30, median cut by population and volume (the colour-thief quantiser) 0.264 with art0 0.48. Plexamp repeats one colour when a cover has few (four the same) and its accent is often one of the four, brightened | 40+ | ProbeD's boxes within 8 levels of Plexamp's for three covers, the corpus mean not worse |
| P31 | **Rendering fidelity, skin by skin.** **Level 35 bug.** All 47 against the oracle (`PlexampOracleRenderTests` replaying the capture's timeline, Plexamp's own cover and, since 2026-12-25, Nirvana's waveform as Plexamp draws it): 114 renders of the 38 seekprint skins average 8.32. Fixed on the way: Trinitron's queue (its CRT tube spans player and queue through `as`, now published in one space; 16.1 to 7.4). What's left, each explained: Raygun 32-34 places its paste-up by `seed` ("the same for a track every time it plays"), which Plexamp derives from the track by its own hash and ours from its URL, so its layout can't match (ProbeG measured its clock inputs as ours: `time`, `dt` 0, `realTime`, `changed` counting, paused); Swiss 31 at 640x900 is its halftone cover's dot grid a few pixels out of phase, the rest of the window within 3-11; Cutout 26 at 640x900 places its torn pieces and confetti by `seed` and draws its title block about 15 points higher; Flurry 20-21 is snow placed by time; Vinyl 15-16 is mostly its ground tinted from the palette (P30); Wheel 22 is its LCD backlight caught lit by the capture's timing. Skins that move on the wall clock (HUD, Phosphor) land at another moment than the capture. After level 35's fixes (2027-01-01, 141 renders) the mean is 6.25 where it was 6.55, over 59 better and 3 worse: Cutout at 640x900 5.8 to 6.6, Scope 5.1 to 5.3 and Lava 1.9 to 2.0. Still to look at: Cutout's title block at 640x900, Apollonian 14, Marble 11-13, Rain 12 at 640x900; Stretch's cover, drawn since `"aspectRatio": "art"` sizes a box (2026-12-26; 640x900 9.1 to 7.3, 960x640 8.5 to 9.1), sits in the middle of its box where Plexamp's is at the box's right | 47 | each skin's remaining difference under 10 at 960x640, or explained |

## Shapes

Approved by the user 2026-12-30 from mockups; the foundation (planes, meshes, picking, the clear window) is
`plexamp-skin-guide/reference/shapes.md`. In order, a branch and a PR each, the finished shape shown to the user beside
its mockup before the next one starts.

| ID | Item | Skins | Exit |
|---|---|---|---|
| P54 | **GBA SP folds in Unboxed.** The mockup's handheld closes and opens on a click, its lid turning on the hinge; the player's only stands on the desktop. Needs the skin's lid and base told apart (a cut at the hinge, for this skin alone) and a place to click that is no control | 1 | the mockup's fold, every key reached when open |

## Phase 3 — the rest

| ID | Item | Skins | Exit |
|---|---|---|---|
| P39 | **A node's properties are read as raw JSON while it draws.** `PlexampNode.properties` is `[String: Any]`, read by string key and cast at each use (about 70 places in `PlexampSkin/` and `Windows/PlexampSkin/`; `grep -rn 'properties\["' Sources/NullPlayer/PlexampSkin Sources/NullPlayer/Windows/PlexampSkin`), and its expressions compile the first time they are read. That let a repeat's `from` skip the compiled cache and lose its state every frame (fixed 2026-12-26 in the review of PR 1254; 18 of 98 skins give `from` an expression). Decode each node once, as the tree is expanded, into typed properties with every expression compiled, so a key read past the cache can't be written | all | no `properties["` read outside expansion; the sweep's pictures byte-identical |
| P45 | **A heavy skin at full screen may draw below 60 fps on a slower Mac: composite on the GPU.** Core Graphics and vImage composite the skin's layers, so a frame costs by the pixel. Measured 2026-12-29 after #1342, optimised, on an M5, playing: Crossbar with its queue beside it draws in 15.8 ms at 1800×1130 points, 2x (57–60 fps), with under 1 ms to spare. The reporter's M1 is slower and was not measured. What is left is spread out: full-window blends, two GPU round trips for the turning cover and its floor, comparing kept layers, particles. Shaders, wide blurs and turns are already on Metal, each read back to the CPU; keeping the whole frame there drops the read-backs too. Measure an M1 first (`PLEXAMP_FRAME_LOG=1`). It reopens the locked decision in `docs/plexamp/phase-0-decision-record.md` § *Shaders run on Metal; the compositor is Core Graphics*, so the design is agreed with the user first | all | Crossbar at full screen on an M1, 2x, playing with its queue, logs 60 fps in `PLEXAMP_LIVE`; the oracle's mean difference is no worse than before; the sweep's differences are explained |

## From the reference skins (2026-12-31)

`scripts/probes/l35-nodes.json` worn in Plexamp 5.0.2 and 5.1.0-beta.6, which draw it alike, and drawn here (`reference/harness.md` § *The reference skins*), 960x640,
each cell's node 60x60 points unless it says otherwise. No cell of them is known to differ.

| ID | Item | Skins | Exit |
|---|---|---|---|
| P76 | **A held list of lyrics ignores `order: "reversed"`.** A `repeat` of `lyrics` or `words` with `anchor` or `browse` is laid out first line first whatever `order` says: `PlexampLyricRows` counts on it. Read from the source (CodeRabbit, #1411); no installed skin does it, and Plexamp wasn't asked | 0 | such a list is drawn as Plexamp draws it |
| P77 | **Lyrics that failed to load stay away until the track changes.** `LyricsProvider.lyrics(for:)` gives nil both for a song with none and for a server that failed, so `PlexampSkinLyrics` can't tell which to ask again. Needs the two told apart in `Lyrics/`, which the Lyrics window shares. Read from the source (CodeRabbit, #1411) | not counted | with the server back, playing the song again shows its lyrics |
| P78 | **One list showing both as a shelf and as `browse: true` rows loses the shelf's bounds each frame.** They share one place, as the spec has it, but `placeLibraryRows` measures the list as rows and clears its `shelf`, then `placeShelves` sets it again, so the place is held to two sets of bounds in turn. Of 100 entries 60 points apart beside rows 600 points long, the shelf can't stay past entry 90 (CodeRabbit, #1417). Read from the source in the review of the shelves, not tried; no installed skin does it. Plexamp with a shelf and a `picks` page of one list up used the first's `step` | 0 | with both up, each scrolls the list to both its ends and it stays where it is left |
| P79 | **An artist's picture is the playing cover.** `image: artist` and `itemArtist`, `artist0`…`artistAccent`, `artistAspect` and `waitFor: artist` all read the cover, as NullPlayer fetches no artist's picture for the player. Plex, Jellyfin, Emby and Subsonic each have one. `focus: face` is then a crop of the cover; compare it with Plexamp's once there is a picture of the artist. Seen 2027-01-01 in `l35-props`'s `art_face` | not counted | `art_face` shows the same picture, cropped alike, in both on one Plex track |
| P80 | **What a library list still lacks.** Measured 2027-01-01 against Plexamp 5.1.0-beta.6 (`probes/list-sorts.json`): a library's songs stop at 200, or 5,000 when browsed, and `length` says so, where Plexamp has all 78,783; Subsonic, Jellyfin and Emby aren't asked for theirs; artists are made from the albums, 989 where Plexamp has 997; `similarTracks`, `relatedTracks` and `discoverTracks` are always empty; a library changed since it was read isn't read again; `onTap` over a shelf still sliding wasn't compared; songs without a title come first by title, where Plexamp has them after "-" and "----"; and a browsed list whose rows are texts with a `height` of 30 has them 9.4 apart in Plexamp, squeezed, and 30 in ours (`probes/axis.json`) | 0 | `list-sorts` shows the same lengths in both |
| P83 | **Artists by credit in a text's `links`.** **Level 35 bug.** **Blocks qualification**. The spec makes each credited artist in `{artist}` a link of its own, with the words between them at `joinOpacity` (0.6), and one link when the host gives no credits. NullPlayer's `Track` has one artist string and no credits, so it is one link and `joinOpacity` never applies. Either the user declines it (`state.json` § `declined`, `prop joinOpacity`), or `Track` carries its credits from the servers and the local library | 71 of 108 have `links`, none sets `joinOpacity` | `compat.py gaps` has nothing missing at level 35 |

## Past level 35

The spec's levels 36 to 41, from `compat.py drift` on 2026-12-31 (live 0.41.0). The skill `plexamp-compatibility` develops them, lowest
first, each with its own reference skin; the names each lacks are `compat.py gaps --status missing`. PS2 Crystal Clock needs 37 and Wii Music Channel 41. An input added here
must not take a name from a skin that already has a variable of that name (0.38.1).

| ID | Item | Skins | Exit |
|---|---|---|---|
| P65 | **Level 41: what is playing from, and a server track's plays.** Done 2027-01-01 (#1392): `player.reducedMotion`, `playingFrom` for a playlist and a radio station, and `plays` and `lastPlayed` on albums from Plex and the local library and on a local file in the queue. Left: `playingFrom` for an album, an artist or a mix, which NullPlayer's queue doesn't remember; `showPlayingFrom`, and `{playingFrom.title}` as a link; the counts of a server's track in the queue (`Track` has none) and of albums from Subsonic, Jellyfin and Emby beyond what their lists give; a play count that moves while the skin is on (a row reads its plays once, `PlexampSkinHost.loadPlays`, and the library is fetched once) | 0 | `l41-inputs.json` reads the same here and in Plexamp on the same queue |
