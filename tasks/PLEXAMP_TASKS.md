# Plexamp Skins — open backlog

The only live backlog for the Plexamp (`.plexampskin`, `skin.json`) skin family, and a list of open
rows — nothing else. Read `skills/plexamp-skin-guide/SKILL.md` before picking anything up.

- The locked decisions are [`docs/plexamp/phase-0-decision-record.md`](../docs/plexamp/phase-0-decision-record.md).
- Rows are numbered `P1`, `P2`, … in the order filed; a closed row is removed in the change that
  closes it, to `docs/plexamp/backlog-archive.md` once that file exists. The next free number is P13.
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
| P9 | **The skin's own queue.** Its `below` tree drawn under the player and scrolled into; `queueAt` beside the player as a column; `scrolls`, `follow`; the family's `SkinSurfaceRouter` answering the playlist with it | 46 | the `queue` key and the Playlist toggle show the skin's queue in 5 named skins, and a row's `play` key plays it |
| P10 | **VU meters stand still** (the user, 2026-12-25). `PlexampSkinHost` never sets `levelL`/`levelR`, which drive the needles in Cassette, Delay, HUD and Phonautograph (`grep -l levelL` over the corpus), nor `waveL`/`waveR`/`fft`, which 10 skins read; they read 0 every frame | 4 (+10) | the four skins' needles move with the music live, the levels taken per channel before the volume as the spec says (language.md § *Inputs*) |
| P11 | **NullPlayer's windows ignore the skin's colours** (the user, 2026-12-25). Every other family dresses the playlist, EQ and library in the player's palette (`skin-subsystem-blueprint` § *The auxiliary-window policy*); Plexamp's `PlexampSkinPalette.neutral` is one fixed grey for every skin, never derived, and `MetalFinish.match` is never called | 47 | the playlist and EQ take colours drawn from the skin on screen (its root fill and ink, read from a rendered frame), through `SkinnedSurfaceStyle.legible`, and change on a skin switch |

## Phase 3 — the rest

| ID | Item | Skins | Exit |
|---|---|---|---|
| P12 | **The rest of motion.** Transitions, eased `hovered`/`current` blocks, an `animate` node's entrance, `item.at` easing, real `rotateX`/`rotateY`, text `scroll`, `step` and `baselineGrid` are in (`PlexampMotion`, `PlexampBaselines`; `PlexampMotionTests`). Not yet: an `animate` node's exit (a hidden node leaves the scene at once, so nothing is left to fade), a repeat's `enter`/`exit` slides and arrivals from past the end (`item.at` 3.0 to 2.0), `crossfade`, `glyphs` item programs, a `stagger`ed `appear`, and `transition` on a row's layout move | 47 | each fades or slides as `skins.md` § *What a skin costs* says, checked against the oracle in Flow and the nano's Cover Flow |
| P8 | **particles, feedback, post, seekprint, dial** | 18/18/12/7/4 | each draws in the skins that use it, checked against the oracle |
