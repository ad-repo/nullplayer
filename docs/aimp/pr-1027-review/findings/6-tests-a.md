# Slice: tests, part A (paths under Tests/NullPlayerAppTests/)

1. HIGH. AIMPSkinPlaylistMenuTests.swift:9, 11-13, 183-187, and every test. The suite uses WindowManager.shared.audioEngine. make() clears and appends the real app playlist, the tests remove and crop it, and tearDown calls clearPlaylist(). Running this in the app host wipes the user's actual queue. Fix: inject a fresh AudioEngine() into AIMPSkinPlaylistMenuTarget and the runtime, and never touch the shared engine.

2. HIGH. AIMPSkinAudioEngineHostTests.swift:114-134, 140-159, 165-183. These tests change the shared engine's EQ, preset, SRS and True Bass settings. They also assert engine.state != .playing (lines 122, 149), so they fail if the user is playing music, and they alter live audio while running. Fix: use a private AudioEngine() for each test. Where MenuActions needs the shared engine, keep that to one test and restore state in defer.

3. HIGH. AIMPSkinFormWindowMaterializerTests.swift:15-21, 62-65, 115, 121-122, 371-372. setUp creates a real borderless deck window at (800,400) and orders it front. testAMinimizedFormGoesWhenItIsHidden calls window.miniaturize(nil) and spins the run loop for up to 3 s. The rescue test checks NSScreen.screens, and the below-deck and past-edge tests move the deck with NSScreen.main geometry. These tests put real windows on the user's display and depend on monitor layout. Fix: use off-screen frames (origin around -30000), inject a screen rect instead of reading NSScreen.main, and replace the real miniaturize with a stub.

4. HIGH. AIMPSkinHitTestTests.swift:278-288, the hint closure at 279. When the target is missing, the closure returns nil, so XCTAssertNil(hint("Library")) at 285 passes even if the key does not exist. The other hint assertions have the same gap. Fix: XCTUnwrap the target by name first, then compare its control.

5. MEDIUM-HIGH. Windows on the user's screen, root cause in Tests/NullPlayerAppTests/AIMPSkinTestSupport.swift:9-13. orderInUnseen() sets alpha 0 and then calls orderFront, so every caller registers a real window on the visible display. Callers here: AIMPSkinLibraryHostTests.swift:85 (window at 0,0) and 145 (window at 300,300); AIMPSkinDockingTests.swift:112-119 (windows at real frames, plus orderInUnseen at 116). Fix: place these windows off-screen and do not orderFront. Hit-testing and docking only need the frame.

6. MEDIUM. AIMPCorpusLoadTests.swift:88-92. guard let first = try? AIMPSkinLoader.load(...) else { continue } silently skips any skin that fails to load. The determinism test then ignores exactly the skins most likely to differ. Fix: load with try and let it fail, or XCTFail on a rejected skin.

7. MEDIUM. AIMPSkinAudioEngineHostTests.swift:16-21. equal becomes true when timeOfDay differs, and the assertion at line 20 runs only when the clock is equal. The test passes whenever the clock moved, whatever the other fields do. Fix: compare the snapshots with timeOfDay copied across, then assert equality.

8. MEDIUM. AIMPSkinCatalogueTests.swift:124-136. catch {} accepts any error, so the test passes for an unrelated failure. Fix: catch the specific AIMPSkinImportError case, or check the message.

9. MEDIUM. AIMPSkinLayoutDefectsTests.swift:380 vs 392. The comment says AIMP measured 460, 751 and 830, but the test uses 793. Fix: make the list match the measured values, or correct the comment.

10. MEDIUM. AIMPSkinLayoutDefectsTests.swift:632-645. The test asserts NullPlayer's A4 height of 514, while the doc comment says AIMP opens 516 (tracked in tasks/AIMP_TASKS.md row 110). It pins a known-wrong value as a passing assertion, and one test covers three unrelated rules. Fix: assert AIMP's 516 under XCTExpectFailure, with one test per skin.

11. MEDIUM. AIMPSkinLayoutDefectsTests.swift:204-212. The test asserts only XCTAssertNotNil(target.mask), which does not verify "keeps its last frame as its mask." Fix: compare the mask to the last frame's pixels.

12. MEDIUM. AIMPSkinMaskedSelectorTests.swift:79-84. The name and doc say the strip "steps," but the test checks only that the kind is .page. Fix: click the lever and assert the active page advances.

13. MEDIUM. AIMPSkinMaskedSelectorTests.swift:124-137. It spins the real run loop for 0.6 s with .background scripts, so it depends on timing. Fix: drive the background completion deterministically.

14. MEDIUM. AIMPSkinDataflowTests.swift:150-169. The name says the ladder is "read once per level," but nothing counts reads. A regression to 4^7 reads would pass if it still finishes. Fix: count reads with a counting provider, or rename the test.

15. MEDIUM. AIMPRenderDumpTests.swift:14-19 and 23-550. A roughly 530-line probe harness lives in a test file. run() (lines 206-494) is about 290 lines with around 25 environment flags. testSweepsSkinOrCorpus asserts nothing, so it cannot fail when AIMP_SKIN is set. Fix: move AIMPSkinProbe into its own file or tool target and split run() into one function per flag. Keep the test to a smoke assertion or drop it from XCTest.

16. MEDIUM. Duplicate ACLIMG32 picture builders: AIMPSkinHostileInputTests.swift:19-24 (acl), AIMPSkinHitTestTests.swift:335-354 (ring), AIMPSkinLayoutDefectsTests.swift:698-728 (solid, frames, pressedOnly), AIMPSkinMaskedSelectorTests.swift:187-211 (strip), AIMPSkinImageTests.swift:434-445 and 541. Fix: one AIMPTestProject.aclImage(width:height:frames:pixels:).

17. MEDIUM. Duplicate container builders: AIMPSkinArchiveTests.swift:120-166 (u32, utf16LE, scrambled, toc, zlib), AIMPSkinHostileInputTests.swift:60-68 (hand-built ACS4), AIMPSkinAIMP3SurfacesTests.swift:251-272 (key, scrambled, toc, zlib), AIMPSkinACSPTests.swift:314-336 (package, padded, le32). Fix: one shared container builder in AIMPTestProject.

18. MEDIUM. Duplicate BMP builders and u32: AIMPSkinACSPTests.swift:338-353 (bitmap, solid), AIMPSkinImageTests.swift:610-616 (bitmap), AIMPSkinAIMP3SurfacesTests.swift:241-249 (bitmap). u32 is redefined at AIMPSkinImageTests.swift:598 and 611 and at AIMPSkinAIMP3SurfacesTests.swift:252, although AIMPTestProject.u32 exists. Fix: use the shared helpers.

19. MEDIUM. Cross-class fixture reach. AIMPSkinFormWindowMaterializerTests.project (line 566) is used by AIMPSkinFileInfoTextTests.swift:81, AIMPSkinMultiplexerTests.swift:22 and AIMPSkinLibraryHostTests.swift:174, and it duplicates AIMPTestProject.data. AIMPSkinSurfaceRoutingTests.skinWithOwnPlaylist() is used by AIMPSkinCatalogueTests.swift:63, 98 and AIMPSkinPlaylistMenuTests.swift:188. AIMPSkinScriptTests.skin(...) is used across about ten files. AIMPCorpusLoadTests.dryRun is used by AIMPRenderDumpTests.swift:303. Fix: move these into AIMPTestProject or AIMPSkinTestSupport.swift.

20. MEDIUM. Duplicate test doubles. AIMPSkinLibraryHostTests.swift:123-136 (LibraryAreaDelegate) and AIMPSkinFormWindowMaterializerTests.swift:551-563 (FormsDelegate) are near-identical no-op AIMPSkinMainViewDelegate implementations. FormsDelegate:553 playlistCommands looks unused. Fix: one shared double.

21. MEDIUM. Duplicate layout-tree helpers: rects(...) at AIMPSkinDockOrderTests.swift:49-57, AIMPSkinEdgeStripTests.swift:33-36, AIMPSkinDockSiteWidthTests.swift:40-43 and AIMPSkinLayoutTests.swift:213-223. find(...) control walkers at AIMPSkinLayoutTests.swift:305, 340, 378, AIMPSkinAnimatorOwnSizeTests.swift:24-26 and AIMPSkinAIMP3SurfacesTests.swift:144-146. Fix: one tree and find helper in the test support file.

22. MEDIUM. Two corpus locators. AIMPCorpusSkin.swift:8-14 reads AIMP_TEST_SKINS and AIMPCorpusLoadTests.swift:155-172 reads AIMP_CORPUS_PATH. Both fall back to the same Application Support folder. Fix: one root resolver used by both.

23. MEDIUM. Copied program wrapper. AIMPSkinPageBindingTests.swift:64-65, 125-127 and 162-163 repeat the <program><procedure>…Execute… wrapper that run() (line 229) already provides. AIMPSkinLibraryFormTests.swift:18-19 repeats it too. Fix: use the helper.

24. MEDIUM. AIMPSkinPlaylistMenuTests.swift:76-80, 98-103, 117-122 and 134-138. The refreshRows closure is copied four times. Fix: one helper that feeds rows.

25. LOW-MEDIUM. Misfiled or misnamed tests. AIMPSkinOpeningSizeTests.swift:110-131 tests thumb geometry, not opening size. AIMPSkinACSPTests.swift:364-375 sits in the fixtures section, is named as an AIMP 2 test, and builds a version 3 package at line 367, so it never exercises the AIMP 2 path. AIMPSkinImageTests.swift:516 is named "…FromMainIni" but never touches main.ini. AIMPSkinPlaylistFollowTests.swift:56-64 is named "…UntilTheTrackChanges" but does not change the track.

26. LOW. Comment contradicts assertion. AIMPSkinAIMP3SurfacesTests.swift:108-110 says sleep, help and utilities keys "come out dimmed," but line 127 asserts none is unavailable. Fix: correct the comment.

27. LOW. Equality that holds when both sides are nil: AIMPSkinIndexTests.swift:174, 189, 227, 248 and AIMPSkinACSPTests.swift:374 compare fixedWidth with naturalSize?.width. Fix: XCTUnwrap naturalSize first.

28. LOW. AIMPSkinACSPTests.swift:276 uses a "least size" check that only asserts >= 200 and >= 150. Fix: assert the exact size.

29. LOW. Brittle error checks. AIMPSkinHostileInputTests.swift:89 and 146 match description text ("deeper", "names") rather than the finding code. AIMPSkinImageTests.swift:605 asserts only that something throws. AIMPSkinHostileInputTests.swift:52-54 patches bytes at data.count - 4, which depends on the helper's layout. Fix: assert the AIMPSkinFinding code.

30. LOW. Pinned NullPlayer policy with no AIMP claim. AIMPSkinFormSizingTests.swift:49-53 and 144 pin "four times the natural size" without measurement, and the doc at 136 states it as fact. AIMPSkinLibraryRowPaddingTests.swift:20 pins the 1e9 clamp to 64. AIMPSkinImageTests.swift:216-218 pins a cache-path implementation detail. Fix: label each as NullPlayer behaviour.

31. LOW. Oversized mixed-subject files. AIMPSkinLayoutDefectsTests.swift is 767 lines covering clip, blend, dock, key hit-masks and window hold sizing. Split the hold-sizing tests (about lines 401-694) out. AIMPSkinImageTests.swift is 617 lines covering frames, stretch, blur, bitmap and thumb. AIMPSkinFormWindowMaterializerTests.swift is 567 lines. AIMPSkinIndexTests.swift is 423 lines covering index, pages, sizing, clones and formatting. Fix: split by subject.

32. LOW. Shadowing. EdgeStripTests:41 and PlaylistFollowTests:19, 28, 57 use a local named like the helper it calls (let skin = try skin(), var (runtime, player) = try runtime(...)). This reads badly and may not compile on every Swift version. Fix: rename.

33. LOW. Comment hygiene. AIMPSkinAIMP3SurfacesTests.swift:176-177 cites a "CodeRabbit review" in code. AIMPSkinLibraryFormTests.swift:62 cites "the row 94 case" with no explanation. AIMPSkinNameTests.swift:105-106 duplicates a comment that contradicts itself, and :42-43 has a double blank line.

34. LOW. AIMPSkinLibraryHostTests.swift:87 captures host strongly in the onGiveUp closure, creating a cycle. The delegates property sits mid-file at line 120. AIMPSkinLayoutTests.swift:146 uses ?? nil on an optional-of-optional, which reads wrongly.

35. LOW. Hard-coded pixel coordinates. AIMPSkinPageKeyTests.swift:23-26 and 155 hard-code lamp x and y positions. AIMPSkinLayoutDefectsTests.swift:171-177 hard-code corpus coordinates. These are fragile against skin changes.

36. LOW. Performance. AIMPSkinImageTests.swift:140 runs 3,000 separate XCTAssert calls over a 100,000-frame strip. Fold it into one assertion over the range.

37. LOW. AIMPSkinFormSizingTests.swift:82-83 uses scripted(...) == false &&, which is awkward. AIMPSkinDockingTests.swift:54-59 keeps a stray x - 0. AIMPCorpusLoadTests.swift:175-181 puts an AIMPSkin.allForms production-style extension in a test file, and AIMPRenderDumpTests uses it.
