# Slice: tests, part B, and scripts (paths relative to the repo root)

1. HIGH. skills/app-control/scripts/launch.sh:106-107 and :150. `pkill -x NullPlayer` and `pgrep -x NullPlayer` match the installed /Applications app as well as the debug build. That kills the user's installed app on every launch, against CLAUDE.md rule zero and against finder-open-matrix.sh:31, which promises the installed app is never killed. Fix: match the debug build path (`pgrep -f '\.build/.*/debug/NullPlayer'`, as window-census.sh:86-90 does), and never pkill by name.

2. HIGH. skills/skin-screenshots/scripts/capture.sh:32-37, skills/skin-screenshots/scripts/enumerate_skins.sh:9-13, and skills/app-control/scripts/window-interaction-matrix.sh:39. The target PID is `pgrep -x NullPlayer | head -1`. If only the installed app is running, the sweep drives it: it switches skins, closes windows through mcp_windows_off, and mcp() passes its port check because PID is the listener. Fix: require the debug build path match, or require NULLPLAYER_PID and fail when it is unset.

3. MEDIUM. skills/app-control/scripts/window-interaction-matrix.sh:58-60 (`ax`, `minimized`, `unminimize`). The window title $1 is spliced into AppleScript source. Titles carry track and skin text, so a double quote breaks the script and a crafted title can inject AppleScript. winhelper.swift:120 escapes the same kind of title, and aimp_oracle.sh:68-70 passes titles through argv. Fix: pass the title as argv to an `on run argv` script.

4. MEDIUM. scripts/aimp_corpus_crawl.py:104-112 and :144-157. Archive extraction and reads from a third-party catalog have no size, ratio or count bound. A hostile archive can fill the disk or exhaust memory through read_bytes. The app's own importer enforces SkinZipLimits, and the crawler does not. Fix: bound total and per-entry bytes (check the bsdtar listing sizes first, or stream with a cap).

5. MEDIUM. skills/app-control/scripts/skin-pick-matrix.py:219-226. Cleanup deletes Skins/MatrixClassic.wsz, ModernSkins/MatrixOriginal.nsz and the other fixed Matrix* names in the user's real support folder. It does not check whether they existed before the run, so a same-named user skin is removed. Fix: refuse to start if any target exists, or import into a scratch folder.

6. MEDIUM. Tests/NullPlayerAppTests/AIMPSkinSurfaceRoutingTests.swift:26-31, :41-46, :93-101. revealSurface(toggle:) orders real NSWindows front (AIMPSkinFormWindowMaterializer.swift:161 orderFront). Nothing hides them with makeUnseen or orderInUnseen (AIMPTestSupport.swift:5-13), which AIMPSkinDockingTests:116 and AIMPSkinLibraryHostTests:85,145 do. The comment at :84-85 says the deck is never on screen, which does not cover the playlist window. Fix: call makeUnseen() on the windows, or inject a non-presenting materializer. Check WMPPhase3Tests.swift:9-17, :68-83, :101-107, :115-127 the same way: it creates real controllers and windows in 100 cycles.

7. MEDIUM. Tests that cannot fail, or are generators in the test target. Tests/NullPlayerAppTests/AIMPToneControlTests.swift:178-233 (testSweepEveryEQScript) asserts nothing. Line 198 prints "NOT LOADED" for a missing skin and carries on, so a run without the corpus passes silently. Fix: XCTSkip when the env is set and a skin is missing, or assert per-skin outcomes. Also AIMPStaticDemandTests.swift:21-57 writes a file with no assertion, and its catch at :42 swallows every error. Fix: move both to a tool script.

8. MEDIUM. Tests/NullPlayerAppTests/AIMPStaticDemandTests.swift:130-279 and :295-519. About 300 lines of skin-analysis logic (features(of:), private ScriptWalk) live in an XCTest class. This is production-grade logic in the test target. Fix: move it into the AIMP analysis code (for example Sources/NullPlayer/AIMPSkin/), keep the test as a thin writer, and split it into its own file.

9. MEDIUM. Pinned NullPlayer output not labelled as AIMP behaviour. AIMPSkinTemplateTests.swift:4-5 says "as AIMP formats it", but :111-114 (unknown calls read their first argument, and `t`/`Value` are unknown fields) and :120-124 (StrLeft, StrRight, StrPos, Copy, Inc) are NullPlayer decisions. AIMPSkinVisibilityLoopTests.swift:63-92, :107-117 and :141-145 assert derived loop outcomes with no measurement cited (only the pair at :36-53 is labelled measured). AIMPSkinScriptTests.swift:13-17 (bare `&`) and :22-26 (`%.3d`) are unlabelled. AIMPSkinHostTests line 140 pins NullPlayer's tempo and pitch mapping. AIMPSkinWindowTests.swift:9-16 states a meter scale as an AIMP fact with no measurement. Fix: label each as a NullPlayer decision, or cite the measurement.

10. MEDIUM. Weak or timing-dependent assertions. AIMPSkinScriptTests.swift:139 asserts budget.bytes >= 3 for three LinkAdd calls whose doc says 0, 1 and 2 links; assert the exact delta. AIMPSkinTemplateTests.swift:65 checks only non-empty. AIMPSkinWindowTests.swift:309-322 uses fixed 0.3, 0.45 and 0.25 s wall-clock windows with `fired >= 2`, which is flaky under load. AIMPSkinWindowTests.swift:287 is a fixed 0.2 s run-loop wait before asserting. Fix: polled expectations and exact values.

11. MEDIUM. Catch-alls that pass for the wrong reason. Tests/NullPlayerAppTests/SkinInstallFolderTests.swift:78-80 has `catch {}`, so any error passes. SkinFileCatalogueTests.swift:125-126 has the same shape after XCTFail. Fix: catch the specific error (`catch is Rejected`, or the CocoaError) and assert it.

12. MEDIUM. Tests/NullPlayerAppTests/AIMPToneControlTests.swift:100-129. The test loads 13 corpus skins in one loop. If any one is missing, XCTSkip ends the test and the rest of the samples are silently dropped, even though the doc says "skipped without the corpus". Fix: check the corpus up front, or skip per sample.

13. MEDIUM (quality). Duplicated fixtures and helpers that already have a canonical home:
   - `pixel(_:x:y:)`: identical in AIMPSkinSearchFillTests.swift:22-27 and AIMPSkinWebPlayerTests.swift:311-316.
   - ACLIMG32 picture builder: AIMPTestProject.swift:32-46 versus AIMPSkinSliderTrackTests.swift:11-25 (cappedTrack) and AIMPSkinWindowTests.swift:178-189 (hand-built). Add an alpha parameter to AIMPTestProject.picture.
   - UTF-16 length prefix: AIMPSkinScriptTests+Support.swift:53-55 duplicates AIMPTestProject.utf16LE (AIMPTestProject.swift:13-15).
   - scopedDefaults() (AIMPTestProject.swift:71-77) is inlined in SoundEffectsTests.swift:85-87, :99-101; WMPPhase3Tests.swift:63-65, :88-90, :112-114; WMPWOWTests.swift:190-192, :377-379; SkinFileCatalogueTests.swift:21 (which also leaks its suite).
   - waitUntil is re-implemented in at least 8 files, including WMPPhase3Tests.swift:149.
   - project(): AIMPSkinHostileInputTests.swift:11 duplicates AIMPTestProject.data. AIMPSkinWindowCounterTests.swift:38 calls another class's AIMPSkinFormWindowMaterializerTests.project. AIMPSkinWindowTests.swift:110, :133, :282 reach into other classes' skin helpers.
   - The cover-skin layout is repeated 3 times in AIMPSkinWebPlayerTests.swift:96-102, :219-225, :242-248. The lamp lookup is repeated at :57-58 and :271-272.
   - AIMPSkinResourceTests.swift:8, :23, :59, :78, :93: resource(_:) repeated 5 times.
   - AIMPSkinScriptSchedulerTests.swift:133-135, :144-147, :178-180: the queue-drain marker is repeated 3 times.
   - ffmpeg lavfi fixture generation is repeated in AudioRecorderTests.swift:54, MediaLibraryYearTests.swift:14, AIMPSkinTemplateTests.swift:134.
   - `Rejected` is declared twice in SkinInstallFolderTests.swift:26 and :54.
   Fix: extract each into the shared fixture file.

14. MEDIUM (quality, scripts). The debug-build quit, defaults backup and restore, and trap logic is copied across window-census.sh:86-96, size-isolation-test.sh:36-44, skin-mode-switch-test.sh:43-51, finder-open-matrix.sh:84-97 and skin-pick-matrix.py:201-226. The pgrep pattern is repeated in 4 places. open_menus and check are duplicated between size-isolation-test.sh and skin-mode-switch-test.sh. Fix: one skills/app-control/scripts/lib file with a single pattern constant and one quit/backup/restore implementation.

15. LOW. scripts/aimp_corpus_crawl.py:59. The served name is unquoted after rsplit("/"), so an encoded `/` gets through. The `<rec>-` prefix makes the write fail with ENOENT rather than traverse, so I could not confirm an exploit. Fix: basename after unquote, and reject `/` and `\`.

16. LOW. scripts/aimp_test_skin.py:58 inflates with no max_length cap. :62 slices silently truncate on out-of-range table offsets. :25-29 `_quote` does not guard `.` and `..`. Fix: cap the inflate, validate table bounds, reject dot names.

17. LOW. skills/skin-screenshots/scripts/capture.sh:112 streams `unzip -C -p` over an untrusted .wal with no bound. capture.sh:149 `done < "$LIST"` lets commands in the loop consume the sweep list; add `</dev/null` as window-interaction-matrix.sh does. capture.sh:44 leaks a mktemp file.

18. LOW. Predictable /tmp log names: skills/app-control/scripts/launch.sh:26 (LOG=/tmp/np.log), size-isolation-test.sh:30, skin-mode-switch-test.sh:36, window-census.sh:81 (default output). Use mktemp -d.

19. LOW. skills/app-control/scripts/launch.sh:107 `while pgrep -x NullPlayer ...; sleep 0.3; done` has no bound, so a hung app hangs launch.sh. Fix: add a timeout such as the 30 s used later.

20. LOW. scripts/lib/oracle.sh:5 `perl -e "select(undef,undef,undef,$1)"` puts $1 (from AIMP_SETTLE) into Perl source. Fix: `perl -e 'select(undef,undef,undef,$ARGV[0])' "$1"`.

21. LOW. scripts/sonique_winewins.swift:6 drops non-numeric PID arguments silently, and an empty set means all Wine windows. Fix: fail on unparsable arguments.

22. LOW. skills/app-control/scripts/winhelper.swift:462-469 `pairs` accepts NaN and inf. winhelper.swift:575 `scroll` count is unbounded; bound it as resizedrag does.

23. LOW. scripts/aimp_visual_pair.sh:87 exits 0 whatever the rows say, so a caller cannot tell a failed sweep. Fix: exit non-zero when any row is not ok.

24. LOW. skills/skin-screenshots/scripts/makegif.sh:61 passes bare `ls` names to magick, so a frame named `-x.png` is read as an option. `-resize ${SIZE}x${SIZE}` is unvalidated. Fix: prefix `./` and validate --size digits.

25. LOW. skills/app-control/scripts/size-isolation-test.sh:119 `check "..." saved saved` compares constants and is hard to read. Fix: `check label "$(stored "$A")" ...` with a real comparison.

26. LOW. scripts/aimp_function_map.py:24-186. A 160-line hand-kept table has duplicate keys (acPlaylistNew at :42 and :114, prvEnhancer* at :75 and :147, prvBookmarks* at :76 and :140) that work only through first-match-wins plus the answered filter. Fix: two tables keyed by answered state, or a comment on the rule.

27. LOW. Shared global state. Tests/NullPlayerAppTests/SkinLoadTaskTests.swift:34-93 uses the SkinLoadingOverlay.shared singleton and asserts its initial state (:37, :85). AIMPSkinScriptSchedulerTests suspends the process-wide AIMPSkinFrameScheduler.queue. Both are safe only under serial execution. Fix: reset in setUp, or document the assumption.

28. LOW. Timing gates. PlaylistDropTests.swift:54-66 uses an inverted expectation with a 0.2 s window, which cannot catch a late delivery. SkinLoadTaskTests.swift:61 uses a 100 ms sleep as a must-not-happen gate.

29. LOW. Tests/NullPlayerAppTests/AIMPSkinShownItemFitTests.swift:134-136 calls MainActor.assumeIsolated inside an XCTNSPredicateExpectation closure, which traps if the predicate runs off the main actor.

30. LOW. AIMPSkinShownItemFitTests.swift:138-162 reads ~/Library/Application Support/NullPlayer/AIMPSkins/Cassette-3D.acs4 directly. It skips cleanly, but it bypasses AIMPCorpusSkin, so AIMP_TEST_SKINS is ignored. Fix: use AIMPCorpusSkin.load.

31. LOW. AIMPSkinResourceTests.swift:126 `XCTFail(...); fatalError()` in a closure crashes the whole test run on a mismatch. Fix: XCTFail and return or throw.

32. LOW. AIMPSkinScriptTests.swift:11-12: the doc comment for testInitializersAndParameterDefaults sits above testABareAmpersand...

33. LOW. PeppyMeterConfigTests.swift:81, :95, :109, :120, :190 use `let t = try? XCTUnwrap(x); guard let t else { return }`. Use `try XCTUnwrap`. :129 force-unwraps.

34. LOW. Tests/NullPlayerAppTests/WMPWOWTests.swift:292-293 is a single-element loop `for channels in [2]`.

35. LOW. Tests/NullPlayerAppTests/WMPPhase3Tests.swift:136 pins stateVersion == 4, so every bump breaks it. Compare against the current constant.

36. LOW. AIMPSkinSurfaceRoutingTests.swift:119-123 never removes its temp folders (no teardown), and duplicates WMPSkinTestSupport.temporaryDirectory().

37. LOW. Tests/NullPlayerAppTests/AIMPSkinZipImportTests.swift:11-14 depends on WMP test support types (WMPTestArchiveEntry, WMPSkinTestSupport), which is cross-family coupling. Fix: AIMP-owned support.

38. LOW. Tests/NullPlayerAppTests/AIMPSkinSpectrogramTests.swift:27 uses accuracy 8, which is loose for a pixel check.
