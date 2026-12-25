# Plexamp Skins — open backlog

The only live backlog for the Plexamp (`.plexampskin`, `skin.json`) skin family, and a list of open
rows — nothing else. Read `skills/plexamp-skin-guide/SKILL.md` before picking anything up.

- The locked decisions are [`docs/plexamp/phase-0-decision-record.md`](../docs/plexamp/phase-0-decision-record.md).
- Rows are numbered `P1`, `P2`, … in the order filed; a closed row is removed in the change that
  closes it, to `docs/plexamp/backlog-archive.md` once that file exists. The next free number is P36.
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
| P17 | **Done 2026-12-25, unchecked live** (`PlexampSkinMainView+Access`). Was: **Dropping files on the player does nothing**: no `registerForDraggedTypes`/`PlaylistDrop` (AIMP `AIMPSkinMainView.swift:235-251`) | 47 | audio, folders and playlists dropped on it are queued and play as in the other families |
| P18 | **The cast key's light while casting, live.** Checked 2026-12-25: `cast` opens NullPlayer's output and cast menu, and `speakers` shows with the LAN's Sonos rooms found. Not checked: a skin's cast key lit while casting, which needs a cast to one of the user's TVs or speakers (`cast-testing`) | 47 | a skin's `cast` key lights while casting and goes out when it ends |
| P19 | **Rating keys, live.** `rating` is the track's (-1 unrated, read for every row since P35's fix); `rate`/`rate:n` set it through `TrackRatingService`. Not checked live: a rating key writes to the user's server, so it waits for a track the user is happy to rate (and clear) | 43 | a skin's rating key rates the playing track and the stars follow |

## From the oracle (2026-12-25)

Measured against Plexamp desktop's captures (`reference/harness.md` § *The oracle*; captures and sheets in
`~/Library/Application Support/NullPlayer/PlexampOracle/`). Agents were stopped mid-task; what they left is noted.

| ID | Item | Skins | Exit |
|---|---|---|---|
| P30 | **The cover palette, past one cover.** Measured directly with a probe skin of flat `art0`…`artAccent` boxes worn in Plexamp (`scripts/probes/probed.json`, `probe-scale/probed@960x640.png`): for The Cult's *Love* Plexamp's palette is #4b4044 #670c17 #760416 #761320, accent #880b1e. Ours now skips the cover's black and white ground as Plexamp's does (2026-12-25; all 47 at 960x640 against the oracle 9.94 to 8.89, 24 better, 5 worse: Vinyl, Flow, Shelf, Cassette, Liquid), giving #2c0e13 #6b030f #6b030f #6b030f, accent #8f020e. Left: Plexamp's art0 is a lighter muted tone and its three reds distinct; a smaller spacing (0.04) or filling from the next colours both scored worse. Fitting the rule needs Plexamp's palette for more covers, which means ProbeD worn while Plexamp plays other albums (captured 2026-12-25 for eight more covers from the user's playlist: `PlexampOracle/palette2/`, `track<k>.png` with its plain cover `cover<k>.png`, `palfit.py`'s table). Tried against all nine, none fits Plexamp's order: ours as is 0.202 mean RGB distance (art0 0.30, it takes the most common colour where Plexamp's is sometimes the most vivid), tuned (32-pixel sample, 0.18 floor) 0.180 but art0 worse, Vibrant-style swatches 0.29, region averages 0.30. Plexamp repeats one colour when a cover has few (four the same) and its accent is often one of the four, brightened | 40+ | ProbeD's boxes within 8 levels of Plexamp's for three covers, the corpus mean not worse |
| P31 | **Rendering fidelity, skin by skin.** All 47 against the oracle (`PlexampOracleRenderTests` replaying the capture's timeline, Plexamp's own cover; 2026-12-25): mean 8.88 at 960x640, 8.61 at 1280x800, 8.23 at 640x900. Worst: Raygun 32-36 (its paste-up moves on the skin clock, so paused from the first frame its first piece stays slapped down big and turned where Plexamp's has settled; running the clock through its wind-down as the skin goes on came out worse in 11 skins; a probe printing `time`/`dt`/`changed` as text, to read Plexamp's clock when a skin goes on paused, was refused by Plexamp twice for a reason not found, inconclusive), Swiss 31.3 and Cutout 27.3 at 640x900, Cassette 23.8, Flurry 22.5 (snow particles placed by time; the oracle fixture has no waveform, so its seekprint draws flat where Plexamp's is a filled wave), Wheel 22.0 (its LCD backlight, lit in the oracle by the 5 s after a change, caught by the capture's timing). Skins that move on the wall clock (HUD, Phosphor) land at another moment than the capture | 47 | each skin's remaining difference under 10 at 960x640, or explained |
| P32 | **Glass still draws below 60 fps.** In (2026-12-25): the 60 fps clock, resting, copy-free shader output, transparency layers bounded to what their node paints, images drawn on whole pixels, and the 3D turn and blurs on the GPU (Core Image removed). `PlexampFrameCostTests` (debug build, 780x1520 px; a 960x640 Retina window is about twice the pixels): Wheel 2.3 ms, nano 3.0, Tracer 7.4, Amp 9.4, Flow 14.5, Glass 19.9. Glass's remaining cost is spread: transparency layers, image draws, Core Graphics shadows (blurred by vImage across cores) and a GPU wait per shader. Casting shadows on the GPU instead (the node offscreen, its alpha blurred by MPS and tinted) was tried and measured no faster (20.5 vs 20.4 ms, A/B under load): the offscreen draw, upload and GPU wait cost what the parallel CPU blur did. What's left is the frame as a whole on the GPU (a layer tree composited in one command buffer), a restructuring of the renderer to weigh against Glass alone. Note also: `shadowBlur` is a standard deviation in points (skins.md), Core Graphics reads its blur value otherwise, so our shadows may be narrower than Plexamp's — check against the oracle | 47 | Glass under 16 ms a frame at 960x640 on a Retina window, oracle means not worse |
| P35 | **Done 2026-12-25, unchecked live** (`PlexampSkinHost` reads the rating of every entry it loads a cover for). Was: **Queue rows are never rated**: only the playing track's rating was read (`loadRating`), so every other entry's `item.rating` read -1 and the rating nodes most skins put in their queue rows (45 of 47 draw one) showed it unrated; Plexamp rates every row. The Cult's tracks are unrated in the library, so the live check needs a rated track | 45 | a rated track's stars show in its queue row in Cassette, Unit and Phonautograph |

## Phase 3 — the rest

| ID | Item | Skins | Exit |
|---|---|---|---|
| P27 | **The rest of motion.** In: every `transition` property skins.md lists (Oklab colours, `spring`), eased `hovered`/`current` blocks, an `animate` node's entrance, `item.at` easing, `rotateX`/`rotateY`, text `scroll`, `step`, `baselineGrid`, `glyphs`, a row's swipe and drag, the page's rubber-band both ways. Left, none of it named by a corpus skin, all of it default behaviour during a change: a place's new entry crossfading from the one it showed (`crossfade`, default on; the corpus only turns it off), an `animate` node's exit (a hidden node leaves the scene at once), and `stagger`/`together` among entries waiting on their pictures (each now waits and fades in on its own: `waitFor`, `appear`) | 47 | a queue move crossfades its places in Rose |
