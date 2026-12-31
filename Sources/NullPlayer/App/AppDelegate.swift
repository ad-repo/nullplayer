import AppKit

/// Main application delegate for NullPlayer
/// Manages application lifecycle and window coordination
class AppDelegate: NSObject, NSApplicationDelegate {
    
    private var windowManager: WindowManager!
    private var dynamicMenuBuilders: [ObjectIdentifier: () -> NSMenu] = [:]
    
    /// Whether the app is running in UI testing mode
    private(set) var isUITesting = false
    
    /// Tracks to open after app finishes launching (when opened via double-click before app is ready)
    private(set) var pendingFilesToOpen: [Track] = []
    
    /// Whether the app has finished launching and is ready to handle file opens
    private var isAppReady = false

    /// Set while a failed-play alert is up, so a burst of retried double-clicks shows one.
    private var isShowingPlayFailureAlert = false

    /// Whether artwork and other lookups may use the network: not under `--ui-testing`, which promises none.
    static func networkAllowed(arguments: [String] = CommandLine.arguments) -> Bool {
        !arguments.contains("--ui-testing")
    }
    
    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        PlaybackSnapshot.install()
        #endif

        // Check for UI testing mode
        if !Self.networkAllowed() {
            setupUITestingMode()
            return
        }
        
        // Set the application dock icon
        setupDockIcon()
        
        // One-time video-engine configuration hook
        VideoPlayerWindowController.configureVideoEngine()

        // Reclaim disk from temp artifacts orphaned by interrupted rip,
        // waveform-prerender, or skin-extraction operations. Runs off-main so
        // it never delays launch; skips items that may still be active.
        DispatchQueue.global(qos: .utility).async {
            // A rip process a killed instance left running would keep writing into the staging
            // the reaper is about to judge, so it goes first.
            RipJobCenter.terminateOrphanedRipProcesses()
            StreamRipper.reapOrphanedTempItems()
        }
        EQProfileResolver.shared.pruneMissingLocalTracks()

        // Initialize Plex manager early to start preloading library data
        // Accessing .shared triggers the singleton init which loads saved account and starts preload
        _ = PlexManager.shared
        
        // Initialize the window manager
        windowManager = WindowManager.shared
        
        // Initialize Now Playing integration for Discord Music Presence and media controls
        NowPlayingManager.shared.setup()
        // The MCP endpoint, when its switch is on (by default in a debug build) or the bridge launched us.
        MCPServer.shared.startIfWanted()
        PhoneRemoteServer.shared.startIfWanted()
        
        // Set up audio engine delegate
        followAudioEngine()
        // Main window always shows a mini spectrum overlay — register as permanent consumer
        windowManager.audioEngine.addSpectrumConsumer("mainWindowSpectrum")

        // Load skin from environment variable if set (for testing)
        #if DEBUG
        if let skinPath = ProcessInfo.processInfo.environment["NULLPLAYER_SKIN"] {
            let skinURL = URL(fileURLWithPath: skinPath)
            windowManager.loadSkin(from: skinURL)
        }
        // **Live QA needs playback**, and every readout a skin binds to the host — the clock, the
        // seek thumb, the duration, the title — reads its resting value with an empty playlist. A
        // pass with nothing playing is a different test, and driving a file in through the GUI
        // costs a Local Library window and a CGEvent double-click per launch. This is the same
        // path a Finder open takes (`application(_:openFiles:)`), so it enqueues and plays exactly
        // as a dropped file does. A `:`-separated list queues a playlist, as a multi-file drop does.
        if let play = ProcessInfo.processInfo.environment["NULLPLAYER_PLAY"] {
            application(NSApp, openFiles: play.split(separator: ":").map(String.init))
        }
        #endif
        
        // Classic mode: spectrum transparent backgrounds always start off.
        // Waveform transparency is guarded by isRunningModernUI in WaveformAppearancePreferences,
        // so no reset is needed there.
        if windowManager.uiMode.controllerFamily == .classic {
            UserDefaults.standard.set(false, forKey: VisClassicBridge.PreferenceScope.spectrumWindow.transparentBgKey)
            UserDefaults.standard.set(false, forKey: VisClassicBridge.PreferenceScope.mainWindow.transparentBgKey)
        }

        // Initialize the shared modern-family skin engine when Modern or Metal is enabled.
        if let family = windowManager.uiMode.modernSkinFamily {
            ModernSkinEngine.shared.loadPreferredSkin(for: family)
        }
        
        // Restore settings state (skin, volume, EQ, windows). Compact Mode must be
        // entered only after the asynchronous window restoration has completed, so it
        // can capture and hide the actual restored window set.
        let supportsCompactSurfaces = !windowManager.uiMode.controllerFamily.bringsOwnRuntime
        let shouldRestoreCompactMode = supportsCompactSurfaces
            && UserDefaults.standard.bool(forKey: "compactModeEnabled")
        let shouldRestoreCompactWindow = !shouldRestoreCompactMode
            && supportsCompactSurfaces
            && UserDefaults.standard.bool(forKey: "compactWindowEnabled")

        // Create the main window, but only reveal it when we are NOT launching straight into
        // Compact Mode / Compact Window — otherwise the regular window flashes onscreen before
        // the compact surface hides it (~0.1s later, after async restore completes).
        // Started by the MCP stdio bridge (`--mcp-server`): the whole app starts hidden (the
        // standard app hide, so the Dock icon brings every window back) and never activates.
        let backgroundLaunch = CommandLine.arguments.contains(MCPServer.launchArgument)
        if backgroundLaunch { NSApp.hide(nil) }
        windowManager.showMainWindow(reveal: !shouldRestoreCompactMode && !shouldRestoreCompactWindow)

        // Bring app to foreground after windows are created (skip when starting in Compact
        // Mode/Window, where the main window stays hidden until the compact surface is ready).
        if !shouldRestoreCompactMode && !shouldRestoreCompactWindow && !backgroundLaunch {
            NSApp.activate(ignoringOtherApps: true)
            windowManager.mainWindowController?.window?.makeKeyAndOrderFront(nil)
        }

        // Set up the application menu
        setupMainMenu()

        // Start cast discovery from app lifecycle, not from menu construction.
        CastManager.shared.startDiscovery()

        AppStateManager.shared.restoreSettingsState { [weak self] in
            // Both restores have applied: this runs asynchronously, after the synchronous
            // `restorePlaylistState` below, so the first save records the restored session.
            AppStateManager.shared.startAutosave()
            self?.loadDiagnosticWMPSkinIfRequested()
            self?.loadDiagnosticAudionFaceIfRequested()
            #if DEBUG
            self?.loadDiagnosticPlexampSkinIfRequested()
            #endif
            // Everything the launch puts on screen is finally up: the player at its restored frame,
            // the skin's own windows at their final sizes, and any hosted window the session had
            // open. This is the first moment a `.wal` arrangement can be computed — see
            // `WinampModernMainWindowController.arrangeWindows`.
            self?.windowManager.arrangeWinampModernWindows()
            // Restored windows were ordered in after the launch hide; hide again once all are up.
            if backgroundLaunch { NSApp.hide(nil) }
            if shouldRestoreCompactMode {
                // The main window was created but never revealed, so force its snapshot to
                // "visible" — exiting Compact Mode must restore it onscreen.
                self?.windowManager.enterCompactMode(revealWindow: false, treatMainAsVisible: true,
                                                     activate: !backgroundLaunch)
            } else if shouldRestoreCompactWindow {
                self?.windowManager.enterCompactWindow(treatMainAsVisible: true)
                if !backgroundLaunch { NSApp.activate(ignoringOtherApps: true) }
            }
            MarbleMode.startIdleWatch()
            SkinPerSong.shared.start(engine: WindowManager.shared.audioEngine)
            PetKeeper.shared.start()
        }
        
        // Mark app as ready for file opens
        isAppReady = true

        // If files were passed at launch (double-clicked to open), play them
        if !pendingFilesToOpen.isEmpty {
            processPendingFiles()
        } else {
            // Restore playlist state
            AppStateManager.shared.restorePlaylistState()
        }

        #if DEBUG
        // Phase 1 acceptance harness: `-winampModernAcceptanceLoop 1` drives the mode-switch
        // acceptance loop (Classic→Modern→Metal→WinampModern→Classic, repeated) and asserts the
        // correct controller family after each swap, then terminates with a PASS/FAIL log line.
        if UserDefaults.standard.bool(forKey: "winampModernAcceptanceLoop") {
            runWinampModernAcceptanceLoop()
        }
        // B20a live check: `-winampModernShowVisualization 1` opens the visualization window the way
        // the menu does, once the skin's scene has settled. For a `.wal` skin that declares an AVS
        // container that is the skin's own window, filled with the host's engine; for one that does
        // not it is NullPlayer's own — and which of the two happened is the whole point of looking.
        if UserDefaults.standard.bool(forKey: "winampModernShowVisualization") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                self?.windowManager.showProjectM()
                NSLog("WINAMP-MODERN-VIS: visible=%@",
                      self?.windowManager.isProjectMVisible == true ? "1" : "0")
            }
        }
        #endif
    }

    private func loadDiagnosticWMPSkinIfRequested() {
        // Run after state restoration so a remembered mode/skin reload cannot cancel this explicit
        // diagnostic launch request. NSArgumentDomain supplies `-uiMode wmp` and
        // `-wmpSkinPath /absolute/file.wmz` in debug and packaged release builds.
        guard windowManager.uiMode == .wmp,
              let path = UserDefaults.standard.string(forKey: "wmpSkinPath"),
              path.hasPrefix("/"),
              let controller = windowManager.mainWindowController as? WMPMainWindowController else { return }
        controller.importSkin(from: URL(fileURLWithPath: path))
    }

    /// `-uiMode audion -audionFacePath /absolute/face-folder`: show that face. An installed face is
    /// selected in place; any other folder or `.zip` is installed first. Runs after state restoration
    /// for the same reason as the `.wmz` path above.
    private func loadDiagnosticAudionFaceIfRequested() {
        guard windowManager.uiMode == .audion,
              let path = UserDefaults.standard.string(forKey: "audionFacePath"), path.hasPrefix("/"),
              let controller = windowManager.mainWindowController as? AudionFaceMainWindowController else { return }
        controller.showFace(at: URL(fileURLWithPath: path))
    }

    #if DEBUG
    /// `-uiMode plexamp -plexampSkinPath /absolute/skin.plexampskin` (or a `skin.json`): install and
    /// wear that skin, as the Skins menu's Load Skin does. DEBUG only: a harness hook.
    private func loadDiagnosticPlexampSkinIfRequested() {
        guard windowManager.uiMode == .plexamp,
              let path = UserDefaults.standard.string(forKey: "plexampSkinPath"), path.hasPrefix("/"),
              let controller = windowManager.mainWindowController as? PlexampSkinMainWindowController else { return }
        controller.importSkin(from: URL(fileURLWithPath: path))
    }

    /// DEBUG-only Phase 1 acceptance loop. Repeatedly live-switches through all four UI modes and
    /// verifies the running main-window controller matches the target mode's controller family
    /// after each swap. Logs `WINAMP-MODERN-ACCEPTANCE: PASS/FAIL` and terminates. Because
    /// `reloadUI(to:)` can defer the swap (Compact Mode), each step chains via its completion.
    private func runWinampModernAcceptanceLoop() {
        let sequence: [PlayerUIMode] = [.classic, .modern, .metal, .winampModern, .classic]
        let rounds = 3
        var steps: [PlayerUIMode] = []
        for _ in 0..<rounds { steps += sequence }
        NSLog("WINAMP-MODERN-ACCEPTANCE: starting — %d switches", steps.count)

        func expectedControllerMatches(_ mode: PlayerUIMode) -> Bool {
            let controller = windowManager.mainWindowController
            switch mode.controllerFamily {
            case .classic:
                return controller is MainWindowController
            case .nullPlayerModern:
                return controller is ModernMainWindowController
            case .winampModern:
                return controller is WinampModernMainWindowController
            case .wmp:
                return controller is WMPMainWindowController
            case .audion:
                return controller is AudionFaceMainWindowController
            case .sonique:
                return controller is SoniqueSkinMainWindowController
            case .aimp:
                return controller is AIMPSkinMainWindowController
            case .cube:
                return controller is CubeWindowController
            case .plexamp:
                return controller is PlexampSkinMainWindowController
            }
        }

        func step(_ index: Int) {
            guard index < steps.count else {
                NSLog("WINAMP-MODERN-ACCEPTANCE: PASS — %d switches, no crash, controllers matched",
                      steps.count)
                NSApp.terminate(nil)
                return
            }
            let target = steps[index]
            windowManager.reloadUI(to: target) { [weak self] in
                guard let self else { return }
                let ok = self.windowManager.uiMode == target && expectedControllerMatches(target)
                if !ok {
                    NSLog("WINAMP-MODERN-ACCEPTANCE: FAIL at step %d — target=%@ uiMode=%@ controller=%@",
                          index, target.displayName, self.windowManager.uiMode.displayName,
                          String(describing: type(of: self.windowManager.mainWindowController)))
                    NSApp.terminate(nil)
                    return
                }
                NSLog("WINAMP-MODERN-ACCEPTANCE: step %d/%d → %@ OK",
                      index + 1, steps.count, target.displayName)
                // Yield to the run loop between swaps so AppKit can settle teardown/rebuild.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { step(index + 1) }
            }
        }
        // Start after settling the initial launch.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { step(0) }
    }
    #endif
    
    // MARK: - UI Testing Mode
    
    /// Set up the app for UI testing
    /// - Skips Plex server auto-connection
    /// - Disables network requests
    /// - Loads test fixtures automatically
    private func setupUITestingMode() {
        isUITesting = true
        NSLog("NullPlayer: Running in UI testing mode")
        
        // Set the application dock icon
        setupDockIcon()
        
        // One-time video-engine configuration hook
        VideoPlayerWindowController.configureVideoEngine()
        
        // Skip Plex initialization in test mode
        // PlexManager.shared will still be initialized but won't auto-connect
        
        // Initialize the window manager
        windowManager = WindowManager.shared
        
        // Initialize Now Playing integration (still useful in test mode for media key handling)
        NowPlayingManager.shared.setup()
        
        // Set up audio engine delegate
        followAudioEngine()
        windowManager.audioEngine.addSpectrumConsumer("mainWindowSpectrum")

        // Use default skin for consistent test results
        // Don't load custom skins from environment in test mode
        if let family = windowManager.uiMode.modernSkinFamily {
            ModernSkinEngine.shared.loadDefaultSkin(for: family)
        }
        
        // Show the main player window
        windowManager.showMainWindow()
        
        // Bring app to foreground after windows are created
        NSApp.activate(ignoringOtherApps: true)
        windowManager.mainWindowController?.window?.makeKeyAndOrderFront(nil)
        
        // Set up the application menu
        setupMainMenu()

        // Skip network discovery in UI testing mode.
        
        // Mark app as ready for file opens
        isAppReady = true
        
        NSLog("NullPlayer: UI testing mode setup complete")
    }
    
    func applicationWillTerminate(_ notification: Notification) {
        // Hands the motion sensor's driver back as it was; a no-op unless marbles are up.
        WindowStandIn.current?.restore()
        windowManager.audioEngine.flushActiveRadioSession()
        // A knob turned in the last half second is saved now rather than lost.
        windowManager.audioEngine.soundEffectsController.savePending()

        // No rip or YouTube download outlives the app (an orphaned ffmpeg keeps encoding for hours).
        RipJobCenter.shared.terminateAll()

        // Stop any active casting (video or audio)
        // Use sync version to avoid deadlock - async stopCasting() uses MainActor.run
        // which can't execute while main thread is blocked waiting for completion
        CastManager.shared.stopCastingSync()
        
        // Save app state if "Remember State" is enabled; the process exits next, so wait for the write
        AppStateManager.shared.saveStateAndWait()
        
        // Compact Mode's floating frame is its own store, saved on quit whatever Remember State says.
        windowManager.persistCompactFloatingFrame()

        // A skin's scripts never hear the app quit; the main window saves what they would have.
        windowManager.mainWindowController?.prepareForTermination()

        // Flush WAL to disk before exit so history survives hard shutdown / reboot
        MediaLibraryStore.shared.checkpoint()
        MediaLibraryStore.shared.close()

        // Ratings and favorites are written on the store's queue; the process exits next, so wait for them.
        ProjectMPresetRatingsStore.shared.flushPendingWrites()

        // Disarm ProjectM crash detection on a clean quit so a fault during/after teardown is
        // not blamed on the last preset. No file to remove: the sentinel is only written by the
        // crash-signal handler (never on a clean or killed exit). Process exit does not run
        // ProjectMWrapper.deinit.
        ProjectMWrapper.disarmCrashSentinel()
    }
    
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Keep running even if windows are closed (like classic classic player)
        return false
    }
    
    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        return true
    }
    
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        windowManager.handleAppReopen()
        return true
    }
    
    // MARK: - File Open Handling
    
    /// A Finder open: double-click, Open With, or a drop on the Dock icon. Every type it accepts is
    /// declared in Info.plist's `CFBundleDocumentTypes` (`FinderOpenRoutingTests` holds the two together).
    func application(_ sender: NSApplication, openFiles filenames: [String]) {
        let tracksToLoad = PlaylistDrop.openedTracks(filenames.map { URL(fileURLWithPath: $0) })

        guard !tracksToLoad.isEmpty else {
            NSApp.reply(toOpenOrPrint: .failure)
            return
        }

        // If app isn't ready yet (called before applicationDidFinishLaunching completes),
        // store the files to be opened once the app is ready
        guard isAppReady else {
            pendingFilesToOpen.append(contentsOf: tracksToLoad)
            NSApp.reply(toOpenOrPrint: .success)
            return
        }

        // Load files into the audio engine
        windowManager.audioEngine.loadTracks(tracksToLoad)
        windowManager.audioEngine.play()
        // macOS brings the app forward for an open, not its windows: a player the user had closed
        // stayed hidden while the file played. Show it as a Dock click does.
        windowManager.handleAppReopen()

        NSApp.reply(toOpenOrPrint: .success)
    }
    
    /// Process files that were queued before app finished launching
    private func processPendingFiles() {
        guard !pendingFilesToOpen.isEmpty else { return }

        let tracksToOpen = pendingFilesToOpen
        pendingFilesToOpen = []

        // Load and play the files
        windowManager.audioEngine.loadTracks(tracksToOpen)
        windowManager.audioEngine.play()
    }
    
    // MARK: - Dock Icon Setup
    
    private func setupDockIcon() {
        // In a proper .app bundle, CFBundleIconFile in Info.plist registers AppIcon.icns
        // automatically — setting applicationIconImage would override it with a plain PNG
        // and produce a mis-sized dock icon. Only set it in SPM dev builds (bare executable)
        // where no .icns exists in the bundle.
        guard Bundle.main.url(forResource: "AppIcon", withExtension: "icns") == nil else { return }
        if let iconURL = BundleHelper.url(forResource: "AppIcon", withExtension: "png"),
           let iconImage = NSImage(contentsOf: iconURL) {
            iconImage.size = NSSize(width: 128, height: 128)
            NSApplication.shared.applicationIconImage = iconImage
        }
    }
    
    // MARK: - Menu Setup
    
    /// Rebuilds and reinstalls the application's main menu.
    ///
    /// Switching the activation policy from `.accessory` (Compact Mode) back to `.regular`
    /// makes macOS drop the menu bar, so it must be rebuilt when leaving Compact Mode.
    func rebuildMainMenu() {
        setupMainMenu()
    }

    private func buildAppMenu() -> NSMenu {
        let appMenu = NSMenu()
        appMenu.addItem(
            withTitle: "About nullPlayer",
            action: #selector(showAbout),
            keyEquivalent: ""
        )
        // The App Store forbids self-update prompts; it delivers updates itself.
        if !BundleHelper.isAppStoreBuild {
            appMenu.addItem(withTitle: "Check for Updates…", action: #selector(checkForUpdates), keyEquivalent: "")
        }
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(ContextMenuBuilder.mcpServerItem())
        appMenu.addItem(ContextMenuBuilder.analysisIndexItem())
        appMenu.addItem(ContextMenuBuilder.phoneRemoteItem())
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(withTitle: "Quit nullPlayer", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        return appMenu
    }

    private func setupMainMenu() {
        dynamicMenuBuilders.removeAll(keepingCapacity: true)
        let mainMenu = NSMenu()
        
        // Application menu (NullPlayer menu)
        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        
        // Rebuilt on open, so the MCP Server tick is current.
        let appMenu = buildAppMenu()
        appMenu.delegate = self
        dynamicMenuBuilders[ObjectIdentifier(appMenu)] = { [unowned self] in self.buildAppMenu() }
        appMenuItem.submenu = appMenu

        // The standard Edit menu: text fields receive ⌘X/C/V/A/Z only through these items. With no
        // text field focused they are disabled and the keystroke reaches the window as before.
        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: "Edit")
        editMenuItem.submenu = editMenu
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        addDynamicTopLevelMenu(title: "Windows", to: mainMenu, builder: ContextMenuBuilder.buildMenuBarWindowsMenu, refreshOnOpen: true)
        addDynamicTopLevelMenu(title: "Skins", to: mainMenu, builder: ContextMenuBuilder.buildMenuBarUIMenu, refreshOnOpen: true)
        addDynamicTopLevelMenu(title: "Playback", to: mainMenu, builder: ContextMenuBuilder.buildMenuBarPlaybackMenu, refreshOnOpen: true)
        addDynamicTopLevelMenu(title: "Visuals", to: mainMenu, builder: ContextMenuBuilder.buildMenuBarVisualsMenu, refreshOnOpen: true)
        addDynamicTopLevelMenu(title: "Libraries", to: mainMenu, builder: ContextMenuBuilder.buildMenuBarLibrariesMenu, refreshOnOpen: true)
        addDynamicTopLevelMenu(title: "Output", to: mainMenu, builder: ContextMenuBuilder.buildMenuBarOutputMenu, refreshOnOpen: true)
        
        NSApplication.shared.mainMenu = mainMenu
    }

    private func addDynamicTopLevelMenu(title: String, to mainMenu: NSMenu, builder: @escaping () -> NSMenu, refreshOnOpen: Bool = false) {
        let topLevelItem = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        mainMenu.addItem(topLevelItem)

        let submenu = builder()
        submenu.title = title
        if refreshOnOpen {
            submenu.delegate = self
            dynamicMenuBuilders[ObjectIdentifier(submenu)] = builder
        }
        topLevelItem.submenu = submenu
    }
    
    // MARK: - Menu Actions
    
    @objc func showAbout() {
        aboutPanel.makeKeyAndOrderFront(nil)
    }

    @MainActor @objc func checkForUpdates() {
        UpdateChecker.checkNow()
    }

    private lazy var aboutPanel = AboutPanel()
    
}

extension AppDelegate: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        guard let builder = dynamicMenuBuilders[ObjectIdentifier(menu)] else { return }

        let rebuiltMenu = builder()
        menu.removeAllItems()

        while let item = rebuiltMenu.items.first {
            rebuiltMenu.removeItem(item)
            menu.addItem(item)
        }
    }
}

// MARK: - AudioEngineDelegate

extension AppDelegate: AudioEngineDelegate {
    func audioEngineDidChangeState(_ state: PlaybackState) {
        windowManager.mainWindowController?.updatePlaybackState()
        windowManager.compactBarUpdatePlaybackState()
    }

    func audioEngineDidUpdateTime(current: TimeInterval, duration: TimeInterval) {
        // Don't update main window time if video session is active (video has its own time source)
        guard !windowManager.isVideoActivePlayback else { return }
        windowManager.mainWindowController?.updateTime(current: current, duration: duration)
        windowManager.updateWaveformTime(current: current, duration: duration)
        windowManager.compactBarUpdateTime(current: current, duration: duration)
    }

    func audioEngineDidChangeTrack(_ track: Track?) {
        windowManager.mainWindowController?.updateTrackInfo(track)
        windowManager.updateWaveformTrack(track)
        windowManager.compactBarUpdateTrack()
    }

    /// A station's next song is no track change, so it comes by its own notification (`radioSongDidChange`).
    private func followAudioEngine() {
        windowManager.audioEngine.delegate = self
        NotificationCenter.default.addObserver(self, selector: #selector(radioSongDidChange),
                                               name: RadioManager.streamMetadataDidChangeNotification, object: nil)
    }

    /// A turn later: a track started over a station clears its song first, and a skin's scripts are to hear of the
    /// new track alone, not of the station's name and then the track.
    @objc private func radioSongDidChange() {
        DispatchQueue.main.async { [self] in
            windowManager.compactBarUpdateTrack()
            // A film shows its own title.
            guard !windowManager.isVideoActivePlayback else { return }
            windowManager.mainWindowController?.radioSongDidChange(windowManager.audioEngine.currentTrack)
        }
    }

    func audioEngineDidUpdateSpectrum(_ levels: [Float]) {
        windowManager.mainWindowController?.updateSpectrum(levels)
    }
    
    func audioEngineDidChangePlaylist() {
        windowManager.reloadPlaylistViews()
    }

    func audioEngineDidUpdatePlaylistRows() {
        windowManager.redrawPlaylistViews()
    }
    
    func audioEngineDidFailToLoadTrack(_ track: Track, error: Error) {
        // Log the failure - UI notification is handled via NotificationCenter
        NSLog("AppDelegate: Failed to load track '%@': %@", track.title, error.localizedDescription)
    }

    /// A play the user asked for failed and nothing is playing. The marquee, songticker or
    /// `player.status` also says so, but the user is looking at the library or playlist they
    /// clicked, which is often in front of the player — an alert is the one readout every skin
    /// system shares. Deliberately no "Remove from Library": a missing folder looks exactly like
    /// a disconnected NAS, whose tracks the library keeps.
    func audioEngineUserPlayRequestDidFail(_ track: Track, error: Error, fileIsMissing: Bool) {
        guard !isShowingPlayFailureAlert else { return }
        isShowingPlayFailureAlert = true
        // Off the click that caused it, so the modal loop does not run inside mouse tracking.
        DispatchQueue.main.async { [weak self] in
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "\u{201C}\(track.title)\u{201D} can\u{2019}t be played"
            if fileIsMissing {
                alert.informativeText = "The file can\u{2019}t be found. It may have been moved or deleted, "
                    + "or the drive it\u{2019}s on may be disconnected.\n\n\(track.url.path)"
            } else {
                alert.informativeText = "\(error.localizedDescription)\n\n\(track.url.path)"
            }
            alert.addButton(withTitle: "OK")
            alert.runModal()
            self?.isShowingPlayFailureAlert = false
        }
    }
}
