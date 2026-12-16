# PR #1027 review: S2 (high) findings

From the thermo-nuclear review of PR #1027, each checked against the code by a fresh agent on
2026-12-16 at `71256c64`. S2 means a real bug a user or developer will hit: wrong behaviour, a
leak, a test that cannot fail, a script that touches the wrong app. See `HANDOFF.md` for where the
reviewers' own text is.

Part A is open work (14 items). Part B lists the S2 findings the maintainer has already decided,
which need no change.

Only one Part A item was already logged: item 13 overlaps `tasks/AIMP_TASKS.md` row 116.

---

## Part A: to fix

### Scripts that touch the user's installed app

**1. `launch.sh` kills the installed NullPlayer.app (`testB#1`).** Confirmed.
`skills/app-control/scripts/launch.sh:106-107` runs `pkill -x NullPlayer` and waits on `pgrep -x
NullPlayer`; :150 picks the PID the same way. The installed `/Applications/NullPlayer.app`'s
executable is also `NullPlayer`, so every launch quits the user's installed app, against CLAUDE.md
rule zero and against `finder-open-matrix.sh:31`. The other scripts already match the debug build
path (`window-census.sh:86-90`: `'\.build/.*/debug/NullPlayer'`). Fix: match the debug build's
path, never a bare name. Also bound the wait loop at :107 (`testB#19`). One shared helper for the
quit/backup/restore logic copied across five scripts would stop this drifting again (`testB#14`).

**2. The screenshot scripts can drive the installed app (`testB#2`).** Partly confirmed.
`skills/skin-screenshots/scripts/capture.sh:32` and `enumerate_skins.sh:9` take `pgrep -x
NullPlayer | head -1`; with only the installed app open they switch its skins and close its
windows over MCP (the port check passes, because that PID is the listener).
`window-interaction-matrix.sh:39` inherits the risk only through item 1. Fix: match the debug
build path, or require `NULLPLAYER_PID`.

**3. A window title is spliced into AppleScript source (`testB#3`).** Confirmed, narrow reach.
`skills/app-control/scripts/window-interaction-matrix.sh:58-60` (`ax`, `minimized`,
`unminimize`) builds AppleScript from `$1`, a window title that carries track and skin text; used
on the `close_search` fallback (:126). A quote breaks it; a crafted title runs AppleScript as the
user. Fix: pass the title as `argv` to an `on run argv` script, as `aimp_oracle.sh:68-70` does.

### Skin input

**4. A 2 GiB transient copy before any load budget (`load#8`).** Confirmed.
`AIMPSkinArchive.swift:218-220` (`readZlibBody`) copies the body with `subdata`, XORs the copy,
then inflates up to 1 GiB (`AIMPSkinBytes.swift:113-125`); `main.ini` and `preview.bmp` inflate
uncharged when the archive opens (:85, :92); the ACSP body inflates with no expected size
(`AIMPSkinArchive+ACSP.swift:21`). Fix: charge these to the load budget, and XOR into the inflated
output in place.

**5. Pictures are decoded before the memory budget is checked (`paint#1`).** Confirmed.
`AIMPSkinPixels.swift` `residentStrip()` decodes outside the lock, then `budget.admit` evicts;
`Strip.init` repacks a multi-frame strip into a second copy. Bounded by `decodedPixels` plus
`residentPixels`, so a transient spike, but two windows can decode one picture at once. Fix:
reserve (evict, then admit) before decoding; drop the repack by making frames `CGImage` views into
the strip.

**6. The mask cache has no byte limit (`paint#4`).** Confirmed. `AIMPSkinImage.swift:135`:
`AIMPSkinCache<MaskKey, CGImage?>(limit: 32)` has no cost function, so its byte limit is
unbounded; each entry is a full-size grey mask. With S1 item 6's sizes this reaches gigabytes.
Fix: a cost closure and byte limit, as `AIMPAlphaMask.swift:51` and `AIMPSkinImage.swift:189` do.

**7. `BlurLevel` is not clamped (`paint#5`).** Confirmed; runtime effect not measured.
`BlurLevel` is `Double(text)` (`AIMPSkinXML.swift:47`); `blurSigma` (`AIMPSkinCanvas.swift:323`)
is `3 × (level/100)^0.57`, so a huge level gives a huge sigma and `inf` gives `inf`; `blurred()`
guards only `level > 0` (:313). Glass redraws every frame (`AIMPSkinPainter+Displays.swift:95`).
Fix: clamp the level (AIMP's own range; 0…100 is the default reading) where it is read.

**8. The test-skin tool inflates hostile files without a cap (`testB#16`).** Confirmed; hand-run
tool. `scripts/aimp_test_skin.py:58` inflates with no `max_length`; :62 slices silently truncate
out-of-range table offsets; `_quote` (:25-29) lets `.` and `..` through as entry names. **Overlaps
`AIMP_TASKS.md` row 116** (truncated stream, 1 GiB payload); fold these three into it.

### Behaviour

**9. A quick search clears the whole playlist selection (`layout#6`).** Confirmed.
`AIMPSkinState.swift:162-168`: the doc says a chosen row the search hides is no longer chosen,
but `setSearch` calls `select(nil)`, which clears every chosen row (:174). Fix: keep the chosen
rows the search still shows (or correct the doc if AIMP 5.40 clears them; check under Wine).

**10. The AIMP audio host's observers leak (`pr#6`, its second half).** Confirmed. `init` registers
seven `NotificationCenter` observers and a KVO observer (`AIMPSkinAudioEngineHost.swift:76-104`);
only `stop()` removes them (:111-124), and there is no `deinit`. A host released without `stop()`
leaves them registered. Fix: remove them in `deinit` (or hold them in one owner that does). The
first half of `pr#6` (stop ends the recording) is decided; see Part B.

### Tests that can pass when they should not

**11. A hit-test hint assertion passes for a missing key (`testA#4`).**
`Tests/NullPlayerAppTests/AIMPSkinHitTestTests.swift:279-285`: the closure's
`frame.targets.first{…}?.control` is optional, so `XCTAssertNil(hint("Library"))` passes when no
"Library" target exists. Fix: `XCTUnwrap` the target first.

**12. The corpus determinism test skips the skins that fail to load (`testA#6`).**
`AIMPCorpusLoadTests.swift:90`: `guard let first = try? AIMPSkinLoader.load(...) else { continue }`.
Fix: `XCTFail` on a skin that does not load (or skip only the known four rejections).

**13. A snapshot equality test never checks equality when the clock moved (`testA#7`).**
`AIMPSkinAudioEngineHostTests.swift:16-21`: the loop sets `equal = true` whenever `timeOfDay`
differs, so the assertion at :20 never runs then. Fix: copy `timeOfDay` across and assert equality.

**14. The failed-install test accepts any error (`testA#8`).** `AIMPSkinCatalogueTests.swift:124-136`:
`catch {}`. Same shape at `SkinInstallFolderTests.swift:78-80` and `SkinFileCatalogueTests.swift:125-126`
(`testB#11`, S3). Fix: catch the specific error.

---

## Part B: decided by the maintainer, no change

These verified as S2 but the maintainer accepted them for this merge (2026-12-16: the branch's
changes outside the AIMP code are known and acceptable; each is in the CHANGELOG):

| id | What | Note |
|---|---|---|
| `pr#1` | Cmd/Option/Control chords are no longer player keys in Audion, Sonique, Original and AIMP | Verifier: WinampModern is not affected |
| `pr#2` | The same rule in Classic's `keyDown` | Not a duplicate: Classic never calls `MainWindowKeys.perform` |
| `pr#3` | Audion and Sonique side-window default heights | Only `defaultSideWindowHeight` was broadened |
| `pr#4` | The Equalizer's width beside WMP, Audion, Sonique and the cube | |
| `pr#5` | WMP's skin-switch placement timing | |
| `pr#6` (first half) | Closing an AIMP skin stops a recording | Intended: another skin has no way to show a recording |
| `win#1` | Hidden windows reopen beside the skin after a switch (`.wal`, `.wmz`, cube) | |
| `win#2` | Audion and Sonique switches reset placement and rescue windows | |
| `win#29` | The Effects submenu in every family's menu | |
