# Slice: AIMP windows and shared App changes

Base path B/ = Sources/NullPlayer/

1. HIGH, cross-family, not gated. B/App/WindowManager.swift:4470-4472 (showAuxiliaryWindow). The condition `wasDockedWhenHidden || hostsForeignSkin && ![.audion, .sonique].contains(family)` now also covers .winampModern (.wal), .wmp, .cube and .aimp. When a skin switch has forgotten a window, a hidden centre-stack window used to reopen where it was left in .wal, .wmz and cube; it is now re-placed beside the skin. The comment says only Audion and Sonique keep the old rule, and cube is not even in the exclusion. CLAUDE.md requires the user's explicit permission, naming the families, before a change touches more than one family. Fix: add a PlayerUIControllerFamily trait (e.g. `reopensBesideSkinWhenHidden`) set only for .aimp, or get that permission and name the families.

2. HIGH, cross-family, ungated shared path. B/App/MainWindowProviding.swift:195-212 (presentOnScreen), with callers at 167 (reloadSelectedSkin), 201 (selectSkin) and 206 (resetToUnskinned). Every SkinFileMainWindow family now runs forgetSkinWindowPlacement() on a switch or reset, and ensureAllWindowsOnScreen() after every present. Audion and Sonique change with no gate. Fix: gate on the family trait, or get permission and name the families.

3. MEDIUM-HIGH, spaghetti. B/Windows/AIMPSkin/AIMPSkinRuntime.swift:46-75 (state didSet). One 30-line observer does playlist matching, config save, onStateChange, invalidation, four layout classifications (turned, sites, counted, shown), refit dispatch and the ticking flag. Fix: a `stateDidChange(from:)` function returning a typed LayoutChange (pages / shown / none), with the didSet reduced to one call.

4. MEDIUM, latent infinite recursion. B/Windows/AIMPSkin/AIMPSkinMainView+Mouse.swift:490-512 (perform(_:at:)) has `default: runtime?.perform(.action(action))` (AIMPSkinRuntime.swift:472-480), which sends any performer != .player action back to the deck view's perform. Every .window and .windowMenu action is listed today (AIMPAction.swift:71-79), so there is no live loop. But a new window action missed from the switch recurses forever. Fix: switch on action.performer in one place, with no default.

5. MEDIUM, spaghetti in a shared path. B/App/WindowManager.swift:1790-1800 (hide-skin-surfaces loop). A tuple list plus two `if surface == .library` special cases inside the loop. Fix: a per-surface close function, with the library steps in their own function.

6. MEDIUM, AIMP leaking into the shared library path. B/App/WindowManager.swift:2634-2660 (plexBrowserBrowseMode, skinLibraryBrowse with `router as? SkinLibraryBrowseProviding`) and 3375-3388 (showLibraryHistory with a deferUntilSkinLoads call and `if skinLibraryBrowse == nil`). Fix: put the "the skin draws the library, do not open NullPlayer's window" decision on the router protocol, so WindowManager asks one question and does no cast.

7. MEDIUM, duplicated idiom. B/App/AppStateManager.swift (new deferUntilSkinLoads block, about line 1001) and WindowManager.swift:3380 each re-implement the defer-or-run idiom that the canonical showSkinSurfaceOrHold (WindowManager.swift:2129-2175) already provides. Fix: reuse that helper.

8. MEDIUM, two mechanisms for one concept. B/App/WindowManager.swift:6774-6776 (transparentTopOverhang, WMP only) and the dockingInsets top (AIMP only, WindowManager+Docking.swift:147), summed in topOverhang at 6982-6984. Fix: make WMP's content view a DockingInsetProviding and delete transparentTopOverhang.

9. MEDIUM, internals widened for AIMP. B/App/WindowManager.swift: dockThreshold (859), isSnappingWindow (901), centerStackSubWindows (5539), verticalStackBounds (5547), windowClusterBounds (5565), defaultSideWindowHeight (5855), findDockedWindows(to:among:) (7010), postLayoutChangeNotification (7078) and snapTargetWindows (7302) all went from private to internal so an extension in another file can reach them. Fix: keep them private and move the AIMP docking seam into a small internal type that takes explicit inputs.

10. MEDIUM, family switch sprawl. .aimp was added to eight exhaustive controllerFamily switches in WindowManager.swift (438-457, 1025, 1140, 1180, 1297, 1499, 6276-6281). Fix: put per-family values (controller factory, surface source, fallback size, place-trace key) on the PlayerUIControllerFamily traits or the controller protocol.

11. MEDIUM, not atomic. B/App/Skinning/SkinFileCatalogue.swift, install (diff lines 179-185). The commit places the skin, then removeOtherFiles can throw. The caller then sees a failure with the new skin already installed and the selection unchanged. installAll does this cleanup inside its all-or-none. Fix: fold the cleanup into the commit, as installAll does.

12. MEDIUM, boolean flag. B/App/MainWindowProviding.swift:167 (reloadSelectedSkin(switching:)). The flag is threaded through three callers into presentOnScreen, so the policy (forget placement, rescue) is picked by the caller. Fix: two entry points (launch, and switch/reset) sharing one private function.

13. MEDIUM, file doing five jobs. B/Windows/AIMPSkin/AIMPSkinMainView+Mouse.swift (613 lines): hit handling, the wheel (135-178), action dispatch (490-512), NSMenu construction (453-476, 570-577) and the key-to-playlist map `playlistMove` (584-597). playlistMove is used only by +Keys.swift:57 and belongs there. Fix: move playlistMove to +Keys, and move action dispatch and menus to a +Actions file.

14. MEDIUM, state machine spread across files. B/Windows/AIMPSkin/AIMPSkinMainView.swift:87-98 (Refits: measuring, asked, renderWaits, placesWaiting), with `return refits.renderWaits = true` at line 284, and AIMPSkinMainView+Sizing.swift:73-114, where the completion calls refit(...) recursively and reads four flags. Fix: one enum state (idle or measuring with pending asks) and a single transition function.

15. MEDIUM, hard-to-read state. B/Windows/AIMPSkin/AIMPSkinSizing.swift:270-281 (collapse): `let restore = height == nil ? (unmaximized != nil ? maximizedHeight : nil) ?? heldHeight : nil`, a nested ternary with ??. heldHeight is written in three places. The struct (408 lines, about 16 mutable fields) carries sizing, hold, maximize, script and refit state. Fix: split hold and maximize state into a sub-struct and name the restore cases.

16. MEDIUM, too many coordinate frames. B/Windows/AIMPSkin/AIMPSkinFormWindowMaterializer.swift: four frames in one class (canvas, window corner, deck corner, screen visible frame), with dockedOffset, and `place` overloaded at 245 and 350. recordsVisibility (53, 85, 100, 128) is redundant with `records` being nil, because record() already guards on it. FormWindow.wasWanted is set twice (131, 150). Fix: a small FormPlacement type; delete recordsVisibility; rename the private place.

17. MEDIUM, side effects in getters. B/Windows/AIMPSkin/AIMPSkinPlaylistMenuTarget.swift:25-38. `selection` and `shownRows` call refreshRows?(), which reaches into the window and rebuilds rows, on every read. Fix: refresh once at each command entry and pass the selection down.

18. MEDIUM, wrong layer and duplication. B/Windows/AIMPSkin/AIMPSkinMainWindowController+Menus.swift: app NSMenus are built inside a window-controller extension, not in ContextMenuBuilder. The .add (28-31) and .openVariants (35-38) cases repeat the same items. .equalizer (45-55) builds a preset menu inline; check for a canonical EQ preset menu first. Fix: move to a ContextMenuBuilder AIMP extension and extract the shared items.

19. MEDIUM, nested optionals. B/Windows/AIMPSkin/AIMPSkinSurfaceSource.swift:66-74 (deckPlaylist returns String??). Fix: an enum (.none / .deck(site: String?)), which the init already maps to.

20. MEDIUM, AIMP actions dispatched in four places. AIMPSkinAudioEngineHost.swift:302-412 (perform), AIMPSkinAudioEngineHost+Assigned.swift:8-44 (performAssigned, reached through the default at AIMPSkinAudioEngineHost.swift:407-410), AIMPSkinMainView+Mouse.swift:490-512, and AIMPSkinRuntime.swift:472-480 (routing by performer). Fix: one dispatch keyed by performer, with handlers grouped by owner.

21. LOW-MEDIUM. AIMPSkinRuntime.swift:473-474 puts recording rules (Stop stops recording) in the skin runtime; move them to the host's stop path. AIMPSkinRuntime.swift:26 mutates a recorder inside host(drawnBy:), a builder; split out a recordFrame. AIMPSkinGauges (556-578) belongs in its own file.

22. LOW-MEDIUM. AIMPSkinAudioEngineHost.swift:166-167, a nested ternary with an optional chain for `mark`. Fix: a named helper.

23. LOW-MEDIUM. ContextMenuBuilder+Effects.swift:93-96 and 123: the `local` closure is a pass-through, and casting state is checked twice. Fix: call greyedWhileCasting directly. Also, the .srsSettingsDidChange post is repeated in three MenuActions handlers (ContextMenuBuilder.swift diff, about 462-474). Fix: one helper.

24. LOW. SkinFileCatalogue.swift removeSkin (diff 167-172) deletes files one at a time, so a throw leaves a partly removed skin. Fix: set aside, then delete, as installAll does.

25. LOW. AIMPSkinLibraryHost.swift:92-101: make(scaledBy:) takes the view only for a weak closure, and the name misleads. Lines 106-113 read browseModeRawValue from two sources. Fix: a single owner.

26. LOW. AIMPSkinMainView.swift:503-508: two stacked doc comments on refreshSizingBounds. Merge them.

27. LOW. AIMPSkinHoverTip.swift:45: `self.map { $0.show(...) }` is cryptic; use guard let.

28. LOW, verify. AIMPSkinSizing.swift:91: load computes fixedWidth from an empty AIMPSkinState(), not the loaded state. Confirm the intent.

29. LOW, process. The Effects submenu now appears in every family's context menu (ContextMenuBuilder.swift, about line 50), the Recording row is AIMP-only, and the MCP and Analysis Index items moved out of the Options menu. These are deliberate multi-family changes, so confirm the user's permission is on record, along with #1 and #2.

30. VERIFY, threads. Not verified: AudioEngineHost.swift:247 and 369 call MediaLibrary.shared.findTrack(byURL:) off main, which depends on the library's thread-safety.
