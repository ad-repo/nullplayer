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
| S25 | **`CougarKW`'s tab cannot close its drawer** (2026-12-31, #1376). While the drawer is open its tab is behind the player, which takes the click, so only **Windows ▸ Equalizer** closes it. Not checked in real Sonique | What real Sonique does there is recorded, and NullPlayer matches it |
| S26 | **The menu screen is hit outside the display** (2027-01-01, review of #1376, from reading the code). `menuEntries` offsets its rects from the display's bounds and is tested before the skin's buttons, so where a display is narrower than the menu, or not a rectangle, an unseen menu item takes the click of the button or blank console there. The audio enhancement screen had the same fault and is gated on the display (`audioScreenControl`) | No menu item is hit outside `/rgn/nav/display` in any corpus skin |
| S27 | **The window balls are a pixel small and their marks thin** (2027-01-01, #1376, beside real Sonique in 42 skins on the audio enhancement screen). Sonique's are 10 px, their top on the display's own, with marks that fill them and a grey rim; NullPlayer's are 9 px (`ballSize`), 1 px lower, with smaller marks. On a skin whose balls match the display (w98) ours lose the rim. Every mode | The balls match a real capture in w98 and shockwave, in each mode |
| S28 | **A `skin.ini` key with no `=` does not count as the first of its name** (2027-01-01, #1376). `alices_eye.sgf` writes `BorderColor` and both `SystemBkColor` bare and again later as black; Sonique keeps the first and draws its defaults (a green tab, a blue slot), NullPlayer takes the later ones | alices_eye's tab matches Sonique's, and the render sweep names every other skin that moved |
