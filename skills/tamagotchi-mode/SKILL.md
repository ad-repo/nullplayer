---
name: tamagotchi-mode
description: Tamagotchi mode — every NullPlayer window gives way to one egg on the desktop holding a virtual pet that eats what is played, grows, sickens and dies. Covers the pet's rules and clock, how it eats out of the play history, its file, the LCD, the Codex pet format users add their own pets in, the art script, and testing with a fast clock. Use when changing anything in `Windows/Tamagotchi/` or `Resources/Pets`, or when a pet starves, dies or fails to eat unexpectedly.
---

# Tamagotchi mode

**Windows ▸ Window Toys ▸ Tamagotchi Mode ▸ Turn Into Tamagotchi** (⇧⌘T), and the player's right-click menu, in every skin family. It knows
no family; keep it so. Tamagotchi is Bandai's trademark: every user-facing use of the name is `TamagotchiMode.title` or the
menu item beside it, so it can be changed in one go.

| File (`Windows/Tamagotchi/`) | What it owns |
|---|---|
| `PetLife.swift` | `PetRules`, every number; `PetLife`, the pure life: hunger, mood, sickness, death, stages |
| `PetKeeper.swift` | The pet's file, its clock, its meals, the graveyard. Its reads of `play_events` are `PlayHistoryStore`'s (`lastEventID`, `events(after:)`, `topArtist`), not its own SQL |
| `PetPack.swift` | Pets as folders: reading, checking and adding them |
| `PetScreen.swift` | The LCD: what the pet is seen doing (`PetActivity`), meters, stats. Its VoiceOver label is the activity, or the stats page's lines |
| `PetOverlay.swift` | The panel, the shell, the buttons |
| `TamagotchiMode.swift`, `+Menu` | Entering and leaving, settings (`tamagotchiPet`, `tamagotchiLCDLook`, `tamagotchiSize`, `tamagotchiOrigin`), the menu; `rowsMenu()` is the rows the pet's right-click menu shows too |

The windows are hidden and brought back by `Windows/WindowStandIn.swift`, shared with `marble-mode`, whose skill has its traps.

## The life

- **Time moves only by `advance(to:)`**, which gives the same answer in one step or a thousand. So the file is written only when
  something happens, and a launch lives through the time since.
- It lives whether or not the mode is on or the app is running. There is no pet until the mode is first entered,
  and an egg does not age, so nobody finds a dead pet they never asked for.
- Hunger and mood fall only awake (07:00–23:00). Starving counts around the clock: sick at 4 days, dead at 7.
- The sitter stops time; it is not caught up on after. It can only be turned on while the history is readable (its menu row is
  greyed otherwise), so the time before it is never held with it. A clock set back costs nothing.
- Time waits for the play history: while it cannot be read (`lastEventID` is nil), the clock does not move, so no meal is
  guessed at and no death is final on a guess. Listening meanwhile feeds the pet without moving the clock, except an egg's
  (it owes no meals), so an egg that hatches while the history is unreadable is not charged the gap.
- Its reads step with `failableNext()`, never by iterating the statement: SQLite.swift's plain iteration traps on a failed step, so
  an unreadable history crashed the app instead of reaching the wait above (2026-12-28).
- A death is recorded where it happens: in the catch-up or while listening (`bury`), so the stone is saved either way.
- A file that cannot be read or decoded is moved aside (`life.unreadable-<time>.json`) and a new egg starts. If it cannot be
  moved either, the new pet is not saved (`blocked`), so nothing is written over the old one.

## Eating

It eats second by second while the player plays (`PetKeeper.listen`), in the mode or out of it: the player's state must be
playing *and* its position moving, so a stalled stream feeds nobody. An egg hatches after 30 seconds of that.

`play_events` gives it the rest: the rows past `lastPlay`, whenever `playHistoryDidChangeNotification` comes. Videos, and anything
from before this launch (another build's plays too), are eaten whole. **A track or radio session it heard is not eaten again**
(`hearsSince`): its row only counts a meal and lifts the mood. A row is written when a track finishes, so a skipped
track feeds it what was heard and is no meal.

## Pets

A folder in the Codex pet format: `pet.json` (`displayName`, `spritesheetPath`) and a WebP or PNG sheet of 8 columns by 9 rows
(11 in version 2; the last two are not used) of 192x208 cells, or scaled whole. The rows are `PetAnimation`, in order. Blank
cells at a row's end are dropped. Added pets are copied to `Application Support/NullPlayer/Pets`, only the two files; a zip
may hold several. They come from strangers: the sheet's size is checked before it is decoded, and its path may not leave the folder.
A pet that will not load is tried once per selection (`failedLook`), and its own pet stands in meanwhile; a failed import leaves no folder behind.

Two added pets with one name are told apart in the menu by their folder (`PetPack.menuTitles`), so each row is its own; a title
that would still repeat gets a counter (`Boba (boba) 2`).
A folder import (not a zip) is limited to 50 pets and the zip's 256 MB, since each sheet is decoded and held until it is copied.
A new folder is reserved with `createDirectory` that does not make parents (`reserveFolder`), so two imports never share one.

NullPlayer's own (`Resources/Pets`) are drawn by `scripts/make_pets.py`; edit that, never the PNGs. Every colour must
survive the LCD's three shades (`PetScreen.lcd`): a pale mark on a pale body disappears.

## Testing

- `swift test --filter 'Pet(Life|Pack)Tests'`.
- **`-petSpeed 20000`** (debug builds) runs the pet's clock that much faster, on a file of its own (`Pets/life-debug.json`): a day in
  4 seconds. `-petSpeed 1` is the plain clock on that same file, so a test never touches the user's pet.
- A finished track is written to the user's real play history. To keep test tones out of it, launch the debug binary with
  `CFFIXED_USER_HOME=<empty folder>`; the bundled Original skins still load.
- **One copy at a time.** With two running, System Events resolves the second's pid to the first, so a menu script
  clicks the wrong pet (2026-12-28: read as the mode not starting, and as the windows restoring themselves).
- The Windows menu is filled on opening, so a script opens it before looking for the item.
- Reduce Motion: the pet is still. `petChanged` sets the pose of the activity (`wanted`'s first), and a greeting or a meal
  shows its one-shot pose until the next change, at most a minute.

- An unreadable history: in that throwaway home, `ALTER TABLE play_events RENAME TO x` with `sqlite3` while the app runs, and back.

## Debugging a live defect

Read `skills/live-ui-testing` first. The log has `Tamagotchi: …` on entering, leaving and dying, and `StandIn: …` with the reason
whenever the windows come back by themselves.
