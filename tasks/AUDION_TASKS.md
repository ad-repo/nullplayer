# Audion Faces — open backlog

The only live backlog for the Audion face subsystem, and a list of open rows — nothing else. Read
`skills/audion-face-guide/SKILL.md` before picking anything up.

- The locked decisions are [`docs/audion-face/phase-0-decision-record.md`](../docs/audion-face/phase-0-decision-record.md).
  The phased plan the rows below were seeded from is `~/.claude/plans/in-a-worktree-only-rippling-kay.md`.
- Closed rows move to [`docs/audion-face/backlog-archive.md`](../docs/audion-face/backlog-archive.md) in
  the change that closes them. That file's § *Issuing a number* holds the next free number.
- `.wmz` work goes in [`WMP_TASKS.md`](WMP_TASKS.md), `.wal` work in [`WINAMP5_TASKS.md`](WINAMP5_TASKS.md).

**Agent-verifiable rows** (marked *autonomous*) are closed by the agent against their exit criteria.
**UI rows** stop for an on-screen check by the user before tests, docs or changelog entries are added.
Every row that touches `App/` ends with Classic, Original, `.wal` and `.wmz` sweeps byte-identical
to the capture before it.

## Engine

| ID | Item | Reach | Notes |
|---|---|---|---|
| A20 | A face that names Osaka makes macOS offer to download it | PP, Bull, Vertical for Audion 2.0 (installed faces whose `index.json` names Osaka); the full `swift test` run | Seen 2026-12-19: after full `swift test` runs, four stacked `com.apple.FontRegistryUIAgent` dialogs read "bin needs to download the font “Osaka”. “Osaka” is 2.1 MB. Download / Skip" ("bin" is the test runner). The targeted AIMP and lyrics tests raise none. `AudionFaceFontSubstitutes` maps no Osaka (A12 lists its bitmaps among the names with no lookalike), so the face's name reaches CoreText, and Osaka is a font macOS downloads on request. **Done when** a face naming Osaka draws in a stand-in that is installed, with no download dialog, under the app and the full test run. |
| A18 | JustApple draws nothing | JustApple (the only face) | Both `base-alpha.png` and `inactive-alpha.png` are wholly clear (alpha 0 everywhere, 211×228) while `base.png` carries the apple's own alpha; Panic's screenshot (`justapple.jpg`) shows the apple on its green streaks. The face renders 100% clear in every state, and since the whole face rectangle takes clicks it is an invisible window. Find what the 2021 conversion did to its mask (its original archive) before choosing between ignoring a wholly clear mask and rebuilding it from `base.png`'s alpha. **Done when** JustApple draws as its screenshot and no other face's render changes. |

## App integration

| ID | Item | Reach | Notes |
|---|---|---|---|
| A22 | Pointer moves over a face can scan its whole outline for the resize grip | Every Audion face | From CodeRabbit's last pass on #1142, 2026-12-22; read from code, not measured. `AudionFaceMainView` asks `AudionFaceCanvas.solidCorner()` before it knows whether the pointer is near the grip. The answer is cached until the outline moves, so an animated outline over a sparse face can scan most of the device-resolution alpha plane again on a pointer move. **Done when** the scan's cost is measured on the corpus's largest animated face, and it is bounded or skipped away from the corner if it shows. |
| A21 | Each batch of smoothed artwork redraws the whole face | Every Audion face with Smooth Pixel Art on | From CodeRabbit's last pass on #1142, 2026-12-22; read from code, not measured. `PixelArtSmoothing.didMagnifyNotification` names no artwork, and `artworkDidMagnify` invalidates the whole canvas, so a new animation frame's first smoothed copy repaints all of it rather than its own rect. Each copy does this once. **Done when** the redraw is measured during a first animation loop, and limited to the artwork that landed if it shows. |
| A19 | The Playlist shows no selected or playing row under Black Bar | `audion:Black Bar`; any face whose album text is white | Measured 2026-11-27 on `fix/misc-m54-unfocused-selection` (debug build, playing): a click on row 2 of the Playlist leaves all six rows the same white, focused and unfocused, so neither the selection nor the playing row can be seen. Read from code: the Playlist's NullPlayer row style draws a selected row in `SkinnedSurfaceStyle.playlistSelectedText` (`legibleText(.white, on: background)` when the family sets no `playlistMarks`) and the playing row in `currentText`, and `AudionFacePalette` takes `text` from the face's album colour, white on Black Bar, with `currentText` white too, so all three match. Give Audion `playlistMarks` (as `.wmz` does) or a selection fill. **Done when** under Black Bar the selected and the playing row each read apart from the others, and M54's unfocused dim shows on the selection. Skills: `audion-face-guide`, `ui-guide` |
| A11 | The Library Browser opens off-screen and 52 pt tall | The Library Browser under every Audion face | Measured on 2026-10-13 under `audion:Black Bar`, on `main` (`5a844a95`) and on `library-browser-model`: Windows ▸ Library Browser opens the classic browser at x = 2340, y ≈ 294, 550×52, with the display 1800 pt wide, so it is out of sight and too short to show its list. Captures: `~/.claude/plans/library-browser-phase0/captures/audion-local-*.png`. Re-measured 2026-12-17 (`feature/aimp-skins` `650390cf`, debug build, `audion:Black Bar`, `winhelper windows`): the browser opens at the same x = 2340, y = 294 on `origin/main` (`51297551`, 550×52) and on the branch (550×580). The off-screen placement is unchanged, the 52 pt height is gone on the branch; the Albums tab (x ≈ 2499) is unclickable in `ui-flow.sh` step 7a. Every other family opens it on screen at 550×580 (`.wal`: 680×440). Find where Audion sizes and places the hosted library (its frame restore or the face's window placement) before changing anything shared, since `.wmz` and `.wal` use the same browser. **Done when** under Audion it opens on screen at the classic default size, a resized and moved browser restores where it was left, and the Classic, `.wal` and `.wmz` library windows open exactly as before. |
