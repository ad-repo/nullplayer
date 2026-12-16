# Slice: AIMP layout, measure, dataflow and state

1. **HIGH** `AIMPSkinLayout+Controls.swift:482-625` (`key()`). Frame and mask inference is a 140-line chain of accreted special cases. `perStateFrames` is patched at 514, 520, 533 and 537. `mask` is reassigned at 554, 559, 571, 583. `frame` is overridden at 578, 593 and 601, and each step depends on the ones before it. Fix: extract a `KeyFrames` value, computed once from frameCount, role, declared per-state, the state binding, the blank-frame flags and the press kind. It returns perState, stateFrame, mask and disabled frame. `key()` then only maps interaction to a frame. Each heuristic becomes one row with one test.

2. **MEDIUM** `AIMPSkinLayout.swift:462-760` (measure cluster) and `:760-880` (Tree/Offers). Both sit in an 880-line file that is one split away from the limit. Fix: move the measure block to `AIMPSkinLayout+Measure.swift` and Tree/Offers to `AIMPSkinLayout+Offers.swift`.

3. **MEDIUM** `AIMPSkinLayout.swift:575-628`. `opening` is derived by an immediately-invoked closure at 578. It is then tested at 597, 611, 615-617 and 620. The `.frame` and `.opening` cases share one branch. Fix: split the cases, or put `opening` in a `Measure` struct and have a separate openingSize function call one shared content function.

4. **MEDIUM** `AIMPSkinLayout.swift:329-448` (`layout(_:in:)`, 120 lines). Four nested closures and six edge variables (top, bottom, left, right, placed, shared). Fix: a small `DockEdges` struct with `mutating take(edge:slot:) -> CGRect`, so the switch becomes a few lines.

5. **MEDIUM** Re-entrancy and depth guards are scattered: `laying` (`AIMPSkinLayout.swift:187`), `layingControls` (190), the literal `depth < 8` at 597, 675 and 703, the `hollow` pre-mark (727-732), and `DepthLimit` in `AIMPSkinDataflow.swift:45-56`, which has no structure entry. Fix: one scoped guard helper used for items and controls, and a `DepthLimit.structure = 8` constant in place of the three literals.

6. **MEDIUM** `AIMPSkinState.swift:162-168` (`setSearch`). The doc says "a chosen row the search hides is no longer chosen", but `select(nil)` clears the whole selection. Either the doc or the code is wrong. If the doc is right, filter `playlistSelection` against `shown`.

7. **MEDIUM** `AIMPSkinLayout+AutoHide.swift:21` and `AIMPSkinLayout.swift:751-759`. The "across" predicate `room == .across || (room == .shares && row)` is written twice. The threshold rule (`!decidesOwnVisibility && room < threshold`) appears in `yieldsWhenSmall` (AutoHide:12-13) and `autoHides` (755). Fix: one `thresholdHides(item, room:, across:)` and one across helper.

8. **MEDIUM** Page-gate predicate repeated. `AIMPSkinState+Pages.swift:23-27` (`pageIsOn`), `:31-38` (`pagesShownByBindings`) and `AIMPSkinDataflow.swift:114-120` (`shownPage`) each re-implement "all gates read non-zero", which `gatesOpen` (`AIMPSkinDataflow.swift:171-175`) already does. The empty-gate semantics differ, and `gatesOpen` also drops the mirror link. Fix: one `pageGatesOpen` that calls `gatesOpen` and states the empty and mirror policy once. Decide explicitly whether the mirror filter applies to pages.

9. **MEDIUM** `AIMPSkinControl+Input.swift:40` and `:113-125`. `Moves?` wraps `.provider(AIMPSkinProvider?)`, so both `nil` and `.provider(nil)` mean "no provider". It is read at `AIMPSkinDataflow+Controls.swift:43-49`. Also `:81`, `:84`, `:100` and `:126` string-match the class name ("SliderMasked", "Button", "Switch") even though `AIMPControlClass.Key.role` already holds it. Fix: drop the `.provider(nil)` path and pass the kind in.

10. **MEDIUM** Magic identities. `AIMPSkinLayout.swift:797-798` gives scroll-area targets `control: .init(value: Int.min + targets.count)`. `AIMPSkinControl.swift:19` encodes meter ids as negatives. `AIMPSkinTarget.swift:171` (`isScrollArea`) reads a `viewScroll` with `thumb == 0` as an area. Fix: a separate `Kind` case for a scroll area, and an explicit or optional control id for it.

11. **MEDIUM** `AIMPSkinLayout+Controls.swift:97-107`. `Control` is built and then mutated (`unavailable`, `disabled`). Line 105 re-reads `Accessibility == 0`, which `key()` already decided at 588. Fix: compute `disabled` once and pass it into the initializer.

12. **MEDIUM** `AIMPSkinWindowMeasure.swift:16-97` (`naturalSize`). It is an 80-line ladder with forks at 26-31, 35-41, 49-52, 63, 65 and 81. The main-form shortfall closure (66-87) and the list closure (92-95) are inline. Fix: name both as static functions and make the body a short pipeline of steps.

13. **MEDIUM** `AIMPSkinWindowMeasure.swift:197-213` (`fittedSize`). Two independent height rules are applied in sequence. Line 203 reads the current state, but line 204 measures with `state: .init()`, the start state, and nothing says why. Fix: pick one state and document the rule in one sentence.

14. **MEDIUM** `AIMPSkinHostState.swift:35` (`playlistIndices` with empty search returns a fresh `Array(rows.indices)`). It is called three times per frame: `AIMPSkinLayout+Controls.swift:205`, `:328` and `AIMPSkinDataflow.swift:282`. Fix: compute once per frame on the snapshot and reuse it.

15. **LOW-MED** Helpers for the same concept. `AIMPSkinDataflow+Controls.swift:148-150` (`static text(of:read:)`) has no production caller; only the tests use it (`AIMPSkinDataflowTests.swift:13,32,65`, `AIMPSkinScriptTests+Host.swift:66`). `hostText` and `hostFormatted` duplicate it. Delete the static, have tests go through `hostText`, and collapse the `formatted` and `hostFormatted` layers. `AIMPSkinAlignment.swift:22-35`: `Pages.every` is never used. Delete it.

16. **LOW-MED** `AIMPSkinLayout+Controls.swift:179`, `:398`, `:419`, `:616`, `:345`. Each builds an `AIMPSkinTarget` by hand, with local `target` helpers repeated. Fix: one factory for a control's target.

17. **LOW-MED** `AIMPSkinLayout+Controls.swift:82-96` (gauge and VU wiring in `place`) and `:261-264` (`look`). Gauge state is split across the two. The gauge tuple `(value, up, down)` is spelled out four times. Fix: a named `Gauge` struct and one home for the wiring.

18. **LOW-MED** `AIMPSkinDataflow.swift:224`, `:231-245`, and `AIMPSkinState.swift:111` (`scriptInputs: [Double]`). Hashes (`eqPreset.hashValue`, `templateFingerprint`, `expression.hashValue`) are squeezed into `Double`, which loses precision above 2^53. Fix: a `Fingerprint` type for trigger inputs.

19. **LOW-MED** `AIMPSkinDataflow.swift:186-192` (`value(of:gating:)`). The loop-cut rule is three conditions and builds a Set on every read. Fix: precompute the cut set per item in the index, which is static.

20. **LOW-MED** `AIMPSkinDockSites.swift:40-55`. The `reading` closure is documented as "registering" forms, which is a hidden side effect in a parser whose guard order depends on it. Line 46 uses `lowercased()` and line 47 uses `caseInsensitiveCompare`. Fix: resolve purely, register in the caller, and use one case-folding method.

21. **LOW** `AIMPSkinControl+Input.swift:98` and `:199` repeat the `menuNames.contains ? .custom : AIMPSkinPopup` mapping. Line 100 is a three-level `??` chain. Fix: extract `popupKind`.

22. **LOW** `AIMPSkinLayout+Controls.swift:130-135` (`scrollsFittingTabs`) is a feature special case inside the generic key path (called at 496). Fix: move it into the input classification.

23. **LOW** `AIMPSkinItem.swift:163-176`. The `AIMPSkinDock.none` case shadows `Optional.none`. Line `AIMPSkinLayout.swift:612` has to spell it out. Fix: rename to `.floating`.

24. **LOW** `AIMPSkinItem.swift:206-248` (`AIMPSkinColor`) and `AIMPSkinControl.swift:121-142` (`AIMPPlacement.Info`) live in the wrong files. Fix: move them to `AIMPSkinColor.swift` and `AIMPPlacement.swift`.

25. **LOW** `AIMPControlClass.swift:139-144`. The doc for `Cover` (CoverFrame, BlurLevel, mask) is attached to `struct Spectrogram`. `Cover` at 146 has no doc. Fix: move the doc.

26. **LOW** `AIMPSkinState+Changes.swift:27-38`. The merge field list is a hand-kept mirror of `Object` and `Motion`. I checked that every current field is covered, but a new field would silently drop out of job merges; the test is the only guard.

27. **LOW** `AIMPSkinItem.swift:93` (`var dock`) is never reassigned, so it can be `let`. `AIMPSkinLayout.swift:222` declares `leastWindow` after `init`.

Note: `AIMPSkinLayout.autoHidden` is written inside a `filter` (`:339-344`), which is only safe because each layout is used once; that invariant is worth a comment or a return value.
