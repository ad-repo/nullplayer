# PR #1027 review: S1 (critical) findings

Ten findings from the thermo-nuclear review of PR #1027 (`feature/aimp-skins` into `main`), each
checked against the code by a fresh agent on 2026-12-16 at `71256c64`. S1 means: a hostile skin
file or script can crash, hang or exhaust memory or disk, or a tool can destroy the user's data.
None was already in a backlog (`tasks/AIMP_TASKS.md`, `tasks/MISC_TASKS.md`, `docs/aimp/backlog-archive.md`).

Each entry gives the finding id (its reviewer's text is in `findings/`, see `HANDOFF.md`), what the
verifier confirmed and corrected, and the fix. Figures are arithmetic on the code, not timed runs.
Line numbers are as of `71256c64`; they drift by a line or two in places.

Limits the fixes work within (`Sources/NullPlayer/AIMPSkin/AIMPSkinPolicy.swift`): `fileBytes` 1 GiB,
`inflatedBytes` 1 GiB per entry, `loadInflatedBytes` 2 GiB per load, `xmlNodes` 1M per document,
`entries` 32,768, `decodedPixels` and `residentPixels` (the pixel budget). The script `Budget`:
20,000 steps, 4 MiB charged text, 32 nested calls, 4,096-byte stored template text, 512-token expressions.

---

## 1. Set and array scans are not charged to the script budget (`script#1`)

**Confirmed.** `AIMPSkinScript+Run.swift:343-361` builds a set literal without charging its `.value`
members (only ranges are charged, :351, :357); `contains` (:308-320) and the `in` path (:370-371,
:391-393) scan every member with no `budget.step()` or charge. Syntax has no member limit. A
100k-member literal tested inside a 20,000-iteration loop is about 2e9 uncharged evaluations per
tick, on the AIMP queue every frame waits on.

**Fix.** Charge the member or element count before each scan; fold constant set literals into a
`Set` at compile time (`AIMPSkinScript+Syntax.swift`) so membership is O(1).
**Done when** a test script with a large literal in a loop stops at the step budget.

## 2. Writing array elements is quadratic (`script#3`)

**Confirmed.** `AIMPSkinScript+Run.swift:233-236` (`assignElement`): `lookup` returns a copy while
the scope still holds the dictionary, so each element write copies the whole array; one step is
charged (:223). 20k writes into a 20k-element array is about 2e8 entry copies, every tick.

**Fix.** Take the value out of the scope before mutating so the write is in place, and
`charge(elements.count)` for growth. **Done when** filling a 20k-element array in a test is linear
and charged.

## 3. Host calls and the text they make are not charged (`script#2`, partly)

**Partly confirmed.** Host and member calls (`AIMPSkinScript+Run.swift:514` into
`AIMPSkinScript+HostBridge.swift:132-233`) charge nothing; only builtins do (`Run.swift:436-441`).
**Corrected:** the input to `Set('Template', …)` is capped at 4,096 bytes (`HostBridge.swift:334`,
`:361`), not 64 KB. Still uncapped: the `@Lng` expansion (`AIMPSkinLanguage.swift:103-113`), and a
file-info read can return about 64 KB per call (`AIMPSkinTemplate.swift:261-266`), so 20k calls in
one tick churn about 1.3 GB of text.

**Fix.** Charge argument and result text in `Run.call` (`Run.swift:499-519`), which sees every
host, builtin and member call; cap `AIMPSkinLanguage.expanded` at the stored-text limit.

## 4. No node budget across a whole skin load (`load#1`)

**Confirmed.** `AIMPSkinXML.swift:72-81` (`NodeBudget`) is per reader (:88, :140, :186).
`AIMPSkinDocuments.swift:74-81` charges only declared inflated bytes (2 GiB per load).
`Schema.xml` can list up to 32,768 forms (`AIMPSkin.swift:444-447`), each parsed and cached. A
~2 MB inflated form holds about 1M nodes, so a load can retain about 1e9 nodes.

**Fix.** One node counter for the whole load, held by `AIMPSkinDocuments` and passed into every
reader (forms, scripts: see 5), against a new `AIMPSkinPolicy` constant (a few million nodes),
throwing a typed finding. **Done when** a synthetic skin whose schema lists thousands of large
forms is rejected with that finding.

## 5. Script parsing is capped per script only (`script#6`, partly)

**Partly confirmed.** `AIMPSkinScript.swift:100-120` and `AIMPSkinScript+Decoder.swift:11-14`: the
1M-node cap resets per script. **Corrected:** not unbounded; each script is charged its declared
size against `loadInflatedBytes` first (`AIMPSkinScript.swift:107-110`), so the total is about
2.7e8 nodes of parse and compile CPU, at load only.

**Fix.** The same load-wide node counter as 4.

## 6. A masked control's mask has no size cap (`paint#2`, partly)

**Partly confirmed.** `AIMPSkinCanvas.swift:275-287` (`mask(_:frame:size:)`) builds a full-size
premultiplied `CGContext` plus a grey copy for every masked control draw
(`AIMPSkinPainter.swift:147`), with no cap; `sliced` has a 16M-pixel guard (:132). Layout clamps
only `scrollViewRoom` (`AIMPSkinLayout.swift:524`). A 20,000-px masked control is a mask of about
1.6 GB. **Corrected:** the integer-conversion trap the reviewer named is not reachable: geometry is
held to ±1,000,000 (`AIMPSkinNodeValues.swift:14-17`) and script-moved margins likewise.

**Fix.** One device-size helper (finite, clamped per side, area capped at `decodedPixels`) used by
`paint`, `sliced` and `mask`, and by `drawWaveform` (`AIMPSkinPainter+Controls.swift:251`) and the
oscilloscope (`AIMPSkinPainter+Displays.swift:242`). Pairs with S2 item 6 (the mask cache).

## 7. Pictures re-decode every frame past the resident budget (`paint#7`)

**Confirmed; a policy decision.** `AIMPSkinPixelBudget.admit` (`AIMPSkinPixels.swift:45-62`)
evicts the least recently drawn. A working set above `residentPixels` drawn in one frame
re-decodes every picture every frame. `loadInflatedBytes` bounds header reads at load, not draws.
A crafted skin with five or six maximal pictures forces about 1 GB of decode per frame; no corpus
skin does this.

**Fix (decide first).** Detect a working set over budget and refuse the skin at load (a typed
finding), or fall back to drawing at reduced resolution. Ask the maintainer which.

## 8. A zip import at its limit needs about 8 GiB of free disk (`load#15`)

**Confirmed.** `AIMPSkinImporter.swift:62-68` stages the zip (up to 4 GiB expanded), then
`SkinInstallFolder.swift:44-52` copies every skin into the install folder (:97-99) while the
staging folder still exists: two full copies at peak. Also (S4, same file): the non-zip path
(:54-61) does not check the extension before commit, and `.inflatesPastDeclaredSize` maps to
AM0002 `fileTooLarge` (:128-129).

**Fix.** Move from staging into the install folder rather than copy, or check free space against
the staged size first.

## 9. The corpus crawler has no size limits (`testB#4`)

**Confirmed.** `scripts/aimp_corpus_crawl.py`: `save()` (:104-112) streams each download to disk
uncapped, `entries_of()` (:144-157) reads whole files into memory, and `bsdtar` extraction has no
size, ratio or count check. The app's `SkinZipLimits` is not used. A hostile archive in the
third-party catalog fills the disk or memory. (S4, same file, `testB#15`: unquote before taking
the basename, and reject `/` and `\`.)

**Fix.** Cap per-download and total bytes; check the `bsdtar` listing's sizes, ratio and count
against limits matching `SkinZipLimits` before extracting.

## 10. The skin-pick matrix deletes the user's `Matrix*` skins (`testB#5`)

**Confirmed.** `skills/app-control/scripts/skin-pick-matrix.py` builds `Matrix*` copies (:87-92),
imports them into the user's real support folder (:167-168), and its cleanup (:222-224) removes
those names without checking they existed before the run. A user skin named `MatrixClassic.wsz`
(or any of the other `Matrix*` names) is deleted. Related: `MISC_TASKS.md` M95 (the script no
longer matches the Skins menu).

**Fix.** Refuse to start if any target name already exists, or import into a scratch support
folder. **Done when** a pre-existing `Matrix*` skin survives a run.
