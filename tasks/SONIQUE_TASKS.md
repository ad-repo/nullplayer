# Sonique Skins — open backlog

The only live backlog for the Sonique (`.sgf`) skin family, and a list of open rows — nothing else.
Read `skills/sonique-skin-guide/SKILL.md` before picking anything up.

- The locked decisions are [`docs/sonique/phase-0-decision-record.md`](../docs/sonique/phase-0-decision-record.md).
- Closed rows move to [`docs/sonique/backlog-archive.md`](../docs/sonique/backlog-archive.md) in the
  change that closes them. That file's § *Issuing a number* holds the next free number.
- `.wmz` work goes in [`WMP_TASKS.md`](WMP_TASKS.md), `.wal` work in [`WINAMP5_TASKS.md`](WINAMP5_TASKS.md),
  Audion in [`AUDION_TASKS.md`](AUDION_TASKS.md).

**Agent-verifiable rows** (marked *autonomous*) are closed by the agent against their exit criteria.
**UI rows** stop for an on-screen check by the user before tests, docs or changelog entries are added.
Every row that touches `App/` ends with Classic, Original, `.wal`, `.wmz` and Audion sweeps
byte-identical to the capture before it.

## Phase 2 — the rest of the UI

No open rows. The family shipped with Phase 2 (decision record Amendment 5); new work is filed here
when a skin or a report reproduces it.

## Maintenance

No open rows. S18–S22, filed from the branch's two code reviews, closed 2026-10-18.

| ID | Item | Exit |
|---|---|---|
| S23 | **The oracle no longer starts** (2026-11-09). `scripts/sonique_oracle_capture.sh <dir> vertego.sgf` captured nothing: `Sonique.exe` runs, but Wine shows only three hidden 500×500 windows at 0,669 and every `-loadskin`/`-setvolume` call blocks, so the script waits forever (it worked for the 2026-10-17 corpus run). Blocks any new capture, and a playing oracle, which the mid rings, top-window vis and wrapped title (#729, #731, #732) were measured without: they rest on photos of real Sonique (`format.md` § *Mid mode's song window*). Find what changed (Wine, macOS, the prefix, a dialog off screen) | `scripts/sonique_oracle_capture.sh <dir> sonique.sgf` prints `sonique nav=1 mid=1 small=1` and the three captures show Sonique in those modes (the count takes any Wine window); ideally `-play` with a WAV in the prefix too, so the rings can be captured filling |
| S25 | **An Equalizer asked for before the first skin is up is only a held open** (2026-12-31, second review of #1376's branch, from reading the code). `deferUntilSkinLoads` holds it until the skin says whether its drawer shows the equaliser. Until then: a second press adds another open instead of closing; in mid or small mode, with a skin that has a drawer, the held open does nothing where a toggle would go to the navigator; and quitting or switching mode saves the equaliser as closed. The wait is short: `loadSkin(at:)` over the 535 corpus skins, debug build, took 36 ms median, 77 ms p95 and 423 ms at most (`RedWood_Update.sgf`), and the default skin has none. An Equalizer dragged away keeps its place on a switch into Sonique (`performReloadUI` holds its position behind the open); AIMP holds opens the same way and `restoreDetachedWindowFrames` runs before they open there too, not yet reproduced. The fix belongs in the shared seam: one pending request, the last one winning, reported as open, with its restored frame | Each case behaves as it does once the skin is up, in all three families |
| S26 | **An open Equalizer window stays put when the player mode changes** (2026-12-31, #1376). With a drawerless skin such as `shockwave.sgf`, changing from navigator to a smaller mode leaves the window where it was docked, so there is a gap above it (about 80 px on shockwave) | A docked Equalizer is under the player after every mode change, and one dragged away does not move |
| S27 | **Four drawerless skins open the Equalizer 80–130 px below the player** (2026-12-31, #1376). In `Organique`, `magicear`, `Heavy_Armour` and `notsonice` the drawer has real artwork but no equaliser to use, so the window keeps room for it and the Equalizer docks to the window's edge, not the artwork's | The Equalizer opens against the artwork that is seen, and the drawer still has room to slide |
| S28 | **`CougarKW`'s tab cannot close its drawer** (2026-12-31, #1376). While the drawer is open its tab is behind the player, which takes the click, so only **audio controls** or **Windows ▸ Equalizer** closes it. Not checked in real Sonique | What real Sonique does there is recorded, and NullPlayer matches it |
