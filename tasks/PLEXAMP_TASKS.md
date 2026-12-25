# Plexamp Skins — open backlog

The only live backlog for the Plexamp (`.plexampskin`, `skin.json`) skin family, and a list of open
rows — nothing else. Read `skills/plexamp-skin-guide/SKILL.md` before picking anything up.

- The locked decisions are [`docs/plexamp/phase-0-decision-record.md`](../docs/plexamp/phase-0-decision-record.md).
- Rows are numbered `P1`, `P2`, … in the order filed; a closed row is removed in the change that
  closes it, to `docs/plexamp/backlog-archive.md` once that file exists. The next free number is P12.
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
| P10 | **VU meters stand still** (the user, 2026-12-25). `PlexampSkinHost` never sets `levelL`/`levelR`, which drive the needles in Cassette, Delay, HUD and Phonautograph (`grep -l levelL` over the corpus), nor `waveL`/`waveR`/`fft`, which 10 skins read; they read 0 every frame | 4 (+10) | the four skins' needles move with the music live, the levels taken per channel before the volume as the spec says (language.md § *Inputs*) |
| P11 | **NullPlayer's windows ignore the skin's colours** (the user, 2026-12-25). Every other family dresses the playlist, EQ and library in the player's palette (`skin-subsystem-blueprint` § *The auxiliary-window policy*); Plexamp's `PlexampSkinPalette.neutral` is one fixed grey for every skin, never derived, and `MetalFinish.match` is never called | 47 | the playlist and EQ take colours drawn from the skin on screen (its root fill and ink, read from a rendered frame), through `SkinnedSurfaceStyle.legible`, and change on a skin switch |

## Phase 3 — the rest

| ID | Item | Skins | Exit |
|---|---|---|---|
| P8 | **particles, feedback, post, seekprint, dial** | 18/18/12/7/4 | each draws in the skins that use it, checked against the oracle |
