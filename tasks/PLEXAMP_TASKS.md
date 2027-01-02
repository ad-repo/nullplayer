# Plexamp Skins — open backlog

The only live backlog for the Plexamp (`.plexampskin`, `skin.json`) skin family, and a list of open
rows — nothing else. Read `skills/plexamp-skin-guide/SKILL.md` before picking anything up.

- The locked decisions are [`docs/plexamp/phase-0-decision-record.md`](../docs/plexamp/phase-0-decision-record.md).
- Rows are numbered `P1`, `P2`, … in the order filed; a closed row is removed in the change that
  closes it, to [`docs/plexamp/backlog-archive.md`](../docs/plexamp/backlog-archive.md). The next free number is P90.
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
| P44 | **[Tests] `PlexampSkinHostTests.testAFailedCoverIsNotAskedForEveryFrame` fails after `AIMPSkinSurfaceRoutingTests` in one process.** It counts every request for its cover and gets 2, not 1. Measured 2026-12-27: `xcrun xctest -XCTest NullPlayerAppTests.AIMPSkinSurfaceRoutingTests,NullPlayerAppTests.PlexampSkinHostTests` on the built bundle fails; the Plexamp class alone, or after `AIMPSkinAudioEngineHostTests` or `AIMPSkinMiniPlayerTests`, passes. The host itself waits 60 s (`coverRetry`), so the second request is another requester's: probably the library window the AIMP suite opens and only orders out, which fetches the playing track's cover as well (not confirmed). It passed in one full run and failed in a run split by `--filter 'AIMP\|Plexamp'`. Found while testing #1274 | — | the two suites pass in one process, in that order |

## From the oracle (2026-12-25)

Measured against Plexamp desktop's captures (`reference/harness.md` § *The oracle*; captures and sheets in
`~/Library/Application Support/NullPlayer/PlexampOracle/`). Agents were stopped mid-task; what they left is noted.

| ID | Item | Skins | Exit |
|---|---|---|---|
| P36 | **The Plexamp corpus to the corpus store.** The user wants the corpus (`~/Library/Application Support/NullPlayer/PlexampSkins`, 98 skins on 2026-12-26; the three all-rights-reserved gallery skins, `ipod-classic`, `lucid` and `obsidian-kintsugi`, stay out of any store) moved out of the one machine. The nearest store is `ad-repo/nullplayer-oracle-data` (private; release tarballs that unpack into `~/Library/Application Support/NullPlayer/`, `scripts/fetch_oracle_data.sh` pins one; AIMP and Sonique so far), which could take a `plexamp-skins.tar` beside a `plexamp-oracle.tar` (`PlexampOracle/run1`, `probe-scale`, `palette`, `palette2`, `cover-oracle.png`). Waits on the user naming the repo (a release is published to it) | 47 | the corpus and the oracle captures fetchable on a fresh checkout |
| P30 | **The cover palette, past one cover.** **Level 35 bug.** Measured directly with a probe skin of flat `art0`…`artAccent` boxes worn in Plexamp (`scripts/probes/probed.json`, `probe-scale/probed@960x640.png`): for The Cult's *Love* Plexamp's palette is #4b4044 #670c17 #760416 #761320, accent #880b1e. Ours now skips the cover's black and white ground as Plexamp's does (2026-12-25; all 47 at 960x640 against the oracle 9.94 to 8.89, 24 better, 5 worse: Vinyl, Flow, Shelf, Cassette, Liquid), giving #2c0e13 #6b030f #6b030f #6b030f, accent #8f020e. Left: Plexamp's art0 is a lighter muted tone and its three reds distinct; a smaller spacing (0.04) or filling from the next colours both scored worse. Fitting the rule needs Plexamp's palette for more covers, which means ProbeD worn while Plexamp plays other albums (captured 2026-12-25 for eight more covers from the user's playlist: `PlexampOracle/palette2/`, `track<k>.png` with its plain cover `cover<k>.png`, `palfit.py`'s table). Tried against all nine, none fits Plexamp's order: ours as is 0.202 mean RGB distance (art0 0.30, it takes the most common colour where Plexamp's is sometimes the most vivid), tuned (32-pixel sample, 0.18 floor) 0.180 but art0 worse, Vibrant-style swatches 0.29, region averages 0.30, median cut by population and volume (the colour-thief quantiser) 0.264 with art0 0.48. Plexamp repeats one colour when a cover has few (four the same) and its accent is often one of the four, brightened. Three more tried 2027-01-01, none near enough to ship (errors are the largest channel's, of 255; `cover<k>.png` has a strip of the grey window along two edges, which must be trimmed first and wasn't before): a histogram merged, scored and spaced, its settings searched at random, 35 in order; clustering weighted by colour, 16 in any order; and the lead: **a median cut into 64** (5-bit, 150 points unsmoothed, lightness 0.12 to 0.92) has all four colours among its 64 averages within 8 levels for 5 of 8 covers, 5.3 on average, where another cover's 64 are 22 to 39 off. What picks four of the 64, and their order, is unknown: not the usual six swatches (vibrant, muted, light and dark) by their usual weights, nor how common they are. A capture's colours are the skin's own unconverted, whatever its profile says. The three are scripts in `PlexampOracle/palette2/tries/`, run as `python3 -I <script> <that folder>`: `fit.py` (histogram) and `km.py` (clustering), each with a seed and seconds after the folder, `mm.py` (median cut) and `sw.py` (the 64 against the usual swatches, and against other covers); `data.py` trims the covers. Start from `sw.py`: what is missing is the choice among the 64. It is most of what still differs: drawn with Plexamp's own five colours (`PLEXAMP_ORACLE_PALETTE`) the corpus mean goes from 5.23 to 4.05, and Rain 10.1 to 1.9 | 40+ | ProbeD's boxes within 8 levels of Plexamp's for three covers, the corpus mean not worse |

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
| P79 | **An artist's picture is known for Plex alone.** With Jellyfin, Emby and Subsonic, which each have one, and with local files, `image: artist`, `itemArtist`, `artist0`…`artistAccent`, `artistAspect` and `waitFor: artist` still read the playing cover (`PlexampSkinTrackDetails.artistThumb`, `PlexampSkinLibrary.Item.artistTrack`). A local artist's picture in the library is one of their albums' covers, so there is nothing better to show for those. Plex was done in #1437, its picture riding on a stand-in track (`Item.artist(_:thumb:server:)`) so it loads and is kept as covers are; the same should do for the others. No other server was tried or looked for then | not counted | `art_face` shows the artist with a Jellyfin song playing |
| P80 | **What a library list still lacks.** **Level 38 bug.** Left 2027-01-01, after lengths, paging, artists and order were matched (`probes/list-sorts.json`): Subsonic, Jellyfin and Emby aren't asked for their songs; `onTap` over a shelf still sliding wasn't compared; and a browsed list whose rows are texts with a `height` of 30 has them 9.4 apart in Plexamp, squeezed, and 30 in ours (`probes/axis.json`), which no installed skin does; a held list of lyrics with `lines: 1` is squeezed the same way (`probes/lyrics-back.json`). Plex was done in #1435 (`plexSongs`, `readOn`); the other three clients already have a `fetchSongsPage` to build on, and none of the three servers was tried. Paging goes by the server's rows, not the songs made of them, as a row with no stream is dropped. Not seen live, and only partly tested: scrolling past the first 5,000 songs, and a library that changes while the skin is on | 0 | a Subsonic library's song list fills |
| P88 | **The Related tab's lists aren't quite Plexamp's.** **Level 35 bug.** Left from P86, measured 2027-01-01 against Plexamp 5.1.0-beta.6 on one song (`probes/related.json`). The four similar artists are the same, in another order, and their five songs are others: ours are the most listened to, Plexamp's look picked at random, the same ones each time it was worn that day. Of three songs by one artist in `similarTracks` Plexamp left out the third. A song of a compilation reads "Various Artists", where Plexamp names its own artist (`PlexMetadataDTO` doesn't read `originalTitle`, for the whole app). `relatedTracks` is asked of the library chosen in the browser, so with another one chosen while a song plays it is empty (read from source in #1433's review, not seen): the song's own is `librarySectionID`, which `PlexTrack` doesn't read | 7 | `related` shows the same songs in both, or why not is known |
| P89 | **Small lyrics differences.** **Level 36 bug.** Measured 2027-01-01 in Plexamp 5.1.0-beta.6 on "Timed by the Word" (the test songs of `skills/lyrics/SKILL.md`) at 59.56 s, with `l36-lyrics` and `probes/lyrics-back.json`. A `sung` text with more than `{line}` lights to another place in Plexamp when `{prev}` or `{artist}` comes first: of `{prev} {line}` "Half the song is still i", of `{artist}: {line}` "NullPlayer Test Band: C", where ours lights all before the line and the line to its "t"; after `A B C D E F G H` both do the same (cells `prev`, `sung_links`, `line_field`, `m8`). `{item.index}`, `{item.rel}` and `{item.count}` in a text are empty there, where ours fills index and count (`item_numbers`). A reversed list with `ends: 0` and an `anchor` is scrolled to its foot there (`rends`). `min_size` is cut with "…" there and fits in ours. Plexamp leaves out the last word of every line of that song, though Plex sends it and ours shows it; an end stamp written after the word made no difference the same minute, which may be a kept copy: nothing to match. Not compared: a `browse` list with `ends` that leaves the line being sung out can rest past its `ends`, so its first drag jumps back within them (nine rows of 100 points in 400, dragged up by 10: 50 to 350 near the song's end, 50 to 250 reversed with `from: "previous"`; CodeRabbit, #1447). Keeping each list's own offset isn't the cure: every list scrolls as one, by line | 0 | each is matched or declined |

## Levels 36 to 41

Left from bringing the engine to level 41, which qualified on 2027-01-01 (`compat.py qualify 41`). A later level starts with `compat.py drift`
(`plexamp-compatibility`). An input must not take a name from a skin that already has a variable of that name (0.38.1).

| ID | Item | Skins | Exit |
|---|---|---|---|
| P85 | **What isn't known of a song's plays.** **Level 41 bug.** Left from P65: `lastPlayed` is -1 for a Subsonic, Jellyfin or Emby track; a queue loaded through the MCP server isn't known as its playlist (`MCPTools+Library`, shared by every family, so it needs the user's permission); the `link` numbers of `{playingFrom.title}` and of a second artist weren't measured, nor how Plexamp writes three artists ("A, B & C" here); a server track's rating and plays are two reads of one record (`TrackRatingService`, shared). Plays that go up when a song ends were done in #1435 (`PlexampSkinHost.loadPlays`); nothing of what is left here was tried | 0 | each is matched or declined |
