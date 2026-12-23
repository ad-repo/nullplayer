import AppKit

/// Controller for the Plex browser window (classic skin mode)
class ClassicLibraryBrowserWindowController: NSWindowController, LibraryBrowserWindowProviding {
    
    // MARK: - Properties
    
    private var browserView: ClassicLibraryBrowserView!
    /// The window's content outside Compact Mode: the browser over its Cava backdrop, as siblings
    /// so Cava repaints independently beneath the browser's translucent list.
    private var contentContainer: NSView!
    
    /// Minimum window size. Width floors at the center-stack width so the window can be sized to
    /// align cleanly when docked top/bottom in a center stack (Compact Mode keeps a tab-label
    /// content floor via `minimumCompactContentWidth`).
    private static let minSize = NSSize(width: SkinElements.SpectrumWindow.minSize.width, height: 300)
    
    /// Default window size - height matches 4 stacked main windows (main + EQ + playlist + spectrum)
    static var defaultSize: NSSize {
        let height = Skin.mainWindowSize.height * 4  // Match combined height of 4 windows
        return NSSize(width: 550, height: height)
    }
    

    /// Compact Mode state. When active the browser view is wrapped in a container with an
    /// embedded `ClassicCompactPlayerBarView` pinned across the top.
    private(set) var isCompactMode = false
    private var compactBar: ClassicCompactPlayerBarView?
    private var compactContainer: ClassicCompactContainerView?
    private var compactFooter: ClassicCompactFooterView?
    private var compactPlaylist: PlaylistView?

    /// Persisted content choice for the compact window's Library|Playlist toggle. Shares the
    /// `compactContentMode` key with the modern library window so the choice is consistent
    /// across UI families (0 = library, 1 = playlist).
    private var compactShowsPlaylist: Bool {
        get { UserDefaults.standard.integer(forKey: "compactContentMode") == 1 }
        set { UserDefaults.standard.set(newValue ? 1 : 0, forKey: "compactContentMode") }
    }

    // MARK: - Initialization
    
    convenience init() {
        // Create borderless window with manual resize handling
        let window = ResizableWindow(contentRect: NSRect(origin: .zero, size: Self.defaultSize))
        
        self.init(window: window)
        
        setupWindow()
        setupView()
    }
    
    // MARK: - Setup
    
    private func setupWindow() {
        guard let window = window else { return }
        
        window.isMovableByWindowBackground = false  // Custom drag handling in ClassicLibraryBrowserView
        
        // On non-Retina displays, use opaque window to prevent compositing artifacts — Classic only.
        // Beside a foreign skin the window wears non-rectangular chrome (the gloss rim's rounded
        // corners, a `.wmz` frame's keyed-out ones), and an opaque window shows black there (#640)
        let backingScale = NSScreen.main?.backingScaleFactor ?? 2.0
        if backingScale < 1.5, !WindowManager.shared.runningControllerFamily.hostsForeignSkin {
            window.backgroundColor = .black
            window.isOpaque = true
        } else {
            window.backgroundColor = .clear
            window.isOpaque = false
        }
        window.hasSkinShadow = true
        window.minSize = Self.minSize
        window.title = "Plex Browser"
        window.collectionBehavior = [.fullScreenPrimary, .managed]
        
        // Initial center position - will be repositioned in showWindow()
        window.center()
        
        window.delegate = self
        
        // Set accessibility identifier for UI testing
        window.setAccessibilityIdentifier("PlexBrowserWindow")
        window.setAccessibilityLabel("Plex Browser Window")
    }
    
    private func setupView() {
        browserView = ClassicLibraryBrowserView(frame: NSRect(origin: .zero, size: Self.defaultSize))
        browserView.controller = self
        browserView.autoresizingMask = [.width, .height]
        contentContainer = NSView(frame: browserView.frame)
        contentContainer.wantsLayer = true
        contentContainer.layer?.backgroundColor = NSColor.clear.cgColor
        contentContainer.addSubview(browserView)
        window?.contentView = contentContainer
    }
    
    /// Normal-mode frame for position memory.
    var frameForPositionMemory: NSRect? {
        guard let window else { return nil }
        return window.frame
    }
    
    /// The part of the minimum width that UI Size leaves as it is: the side borders, and about 48 points
    /// of space around the tab names (the row's edge, box and Sort insets at their narrowest).
    private static let unscaledMinimumWidth =
        SkinElements.PlexBrowser.Layout.leftBorder + SkinElements.PlexBrowser.Layout.rightBorder + 48

    var minimumSize: NSSize {
        let scale = WindowManager.shared.classicScaleMultiplier
        // Below 100% only the rest shrinks, or the names run over their tabs (at 50%, 208 points, not 172).
        let unscaledWidth = scale < 1 ? Self.unscaledMinimumWidth : 0
        return NSSize(width: (Self.minSize.width - unscaledWidth) * scale + unscaledWidth, height: Self.minSize.height * scale)
    }
    
    // MARK: - Public Methods
    
    override func showWindow(_ sender: Any?) {
        // Positioning is WindowManager.showPlexBrowser's job, and it has already happened: restored,
        // remembered, or docked right of the stack. Re-docking here overwrote the remembered frame.
        super.showWindow(sender)
        
        // Only refresh servers if we're linked, have no servers, and not already connecting
        // This prevents race conditions with the startup preload
        let plexManager = PlexManager.shared
        if plexManager.isLinked && plexManager.servers.isEmpty {
            if case .connecting = plexManager.connectionState {
                NSLog("ClassicLibraryBrowserWindowController: Already connecting, skipping refresh")
            } else {
                Task {
                    do {
                        NSLog("ClassicLibraryBrowserWindowController: No servers cached, refreshing...")
                        try await plexManager.refreshServers()
                        await MainActor.run {
                            self.browserView.model.reloadData()
                        }
                    } catch {
                        NSLog("ClassicLibraryBrowserWindowController: Failed to refresh servers: %@", error.localizedDescription.redactingSensitiveURLQueryItems)
                    }
                }
            }
        }
    }
    
    func skinDidChange() {
        browserView.skinDidChange()
        compactBar?.skinDidChange()
        compactFooter?.skinDidChange()
        compactPlaylist?.needsDisplay = true
    }

    /// Mode-dependent teardown: forward to the view so it cancels its in-flight tasks/timers
    /// before this controller is closed and niled for a UI reload.
    func prepareForUITeardown() {
        browserView?.prepareForUITeardown()
    }

    var libraryBackdropPresenter: CavaPresenter? {
        browserView.backdropPresenter
    }

    func refreshLibraryBackdrop() {
        browserView.refreshBackdrop()
    }

    // MARK: - Compact Mode

    /// Smallest content width to keep the window usable in Compact Mode.
    var minimumCompactContentWidth: CGFloat {
        max(Self.minSize.width, browserView.minimumCompactContentWidth)
    }

    /// Enable/disable Compact Mode. The full, resizable browser is kept; the browser view is
    /// wrapped in a container with an embedded classic player bar pinned across the top.
    func setCompactMode(_ enabled: Bool) {
        guard isCompactMode != enabled, let window = window else { return }
        isCompactMode = enabled

        if enabled {
            let size = browserView.frame.size
            // Tuck the browser's own "LIBRARY" title bar up behind the opaque player bar so it
            // disappears in this view; the player bar becomes the compact window's top chrome.
            let container = ClassicCompactContainerView(frame: NSRect(origin: .zero, size: size))
            container.autoresizingMask = [.width, .height]
            container.barHeight = ClassicCompactPlayerBarView.preferredHeight()
            container.footerHeight = ClassicCompactFooterView.preferredHeight()
            container.titleBarHeight = SkinElements.PlexBrowser.Layout.titleBarHeight

            browserView.autoresizingMask = []
            let bar = ClassicCompactPlayerBarView(frame: .zero)
            bar.autoresizingMask = []

            // Embedded play queue, shown in place of the browser in Playlist mode.
            let playlist = PlaylistView(frame: .zero)
            playlist.isEmbedded = true
            playlist.autoresizingMask = []
            container.playlistTitleInset = playlist.embeddedTopInset

            // Library | Playlist toggle footer across the bottom.
            let footer = ClassicCompactFooterView(frame: .zero)
            footer.autoresizingMask = []
            footer.onSelect = { [weak self] showPlaylist in
                self?.setCompactShowsPlaylist(showPlaylist)
            }

            container.addSubview(browserView)
            container.addSubview(playlist)
            container.addSubview(bar)
            container.addSubview(footer)
            container.browser = browserView
            container.playlist = playlist
            container.playerBar = bar
            container.footer = footer
            window.contentView = container
            container.layoutChildren()
            // Initialize selection and scroll only after layout establishes the final list area.
            playlist.reloadData()

            compactContainer = container
            compactBar = bar
            compactFooter = footer
            compactPlaylist = playlist
            seedCompactBar(bar)
            applyCompactContentMode()
        } else {
            let size = (window.contentView?.frame.size) ?? browserView.frame.size
            compactBar?.removeFromSuperview()
            compactFooter?.removeFromSuperview()
            compactPlaylist?.removeFromSuperview()
            compactBar = nil
            compactFooter = nil
            compactPlaylist = nil
            compactContainer = nil
            browserView.isHidden = false
            contentContainer.frame = NSRect(origin: .zero, size: size)
            browserView.frame = contentContainer.bounds
            browserView.autoresizingMask = [.width, .height]
            window.contentView = contentContainer
            contentContainer.addSubview(browserView)
        }
        browserView.needsDisplay = true
    }

    /// Flip the compact window between the library browser and the embedded play queue,
    /// persisting the choice, then apply the new visibility.
    private func setCompactShowsPlaylist(_ showPlaylist: Bool) {
        guard compactShowsPlaylist != showPlaylist else { return }
        compactShowsPlaylist = showPlaylist
        applyCompactContentMode()
    }

    /// Show the browser XOR the embedded playlist to match the persisted mode, and hand
    /// keyboard focus to whichever view is now visible.
    private func applyCompactContentMode() {
        let showPlaylist = compactShowsPlaylist
        compactFooter?.showingPlaylist = showPlaylist
        browserView.isHidden = showPlaylist
        compactPlaylist?.isHidden = !showPlaylist
        compactPlaylist?.needsDisplay = true
        browserView.needsDisplay = true
        if let target: NSView = showPlaylist ? compactPlaylist : browserView {
            window?.makeFirstResponder(target)
        }
    }

    /// Seed the bar with the engine's current state so it isn't blank until the next tick.
    private func seedCompactBar(_ bar: ClassicCompactPlayerBarView) {
        let engine = WindowManager.shared.audioEngine
        bar.updateTrackInfo(engine.currentTrack)
        bar.updateTime(current: engine.currentTime, duration: engine.duration)
        bar.updatePlaybackState()
    }

    func updateCompactBarTime(current: TimeInterval, duration: TimeInterval) {
        compactBar?.updateTime(current: current, duration: duration)
    }

    func updateCompactBarTrack(_ track: Track?) {
        compactBar?.updateTrackInfo(track)
    }

    func updateCompactBarPlaybackState() {
        compactBar?.updatePlaybackState()
    }

    func reloadCompactPlaylist() {
        compactPlaylist?.reloadData()
    }
    
    func reloadData() {
        browserView.model.reloadData()
    }
    
    /// Current browse mode raw value for state save/restore
    var browseModeRawValue: Int {
        get { browserView.model.browseMode.rawValue }
        set { browserView.model.restoreBrowseMode(rawValue: newValue) }
    }
    
    /// Show the Plex link sheet
    func showLinkSheet() {
        guard let window = window else { return }
        
        let linkSheet = PlexLinkSheet()
        linkSheet.showAsSheet(from: window) { [weak self] success in
            if success {
                self?.browserView.model.reloadData()
            }
        }
    }
}

// MARK: - NSWindowDelegate

extension ClassicLibraryBrowserWindowController: NSWindowDelegate {
    func windowDidResize(_ notification: Notification) {
        browserView.needsDisplay = true
    }
    
    func windowDidBecomeKey(_ notification: Notification) {
        browserView.needsDisplay = true
        // Bring all app windows to front when this window gets focus
        WindowManager.shared.bringAllWindowsToFront(keepingWindowOnTop: window)
    }
    
    func windowDidResignKey(_ notification: Notification) {
        browserView.needsDisplay = true
    }
    
    func windowWillClose(_ notification: Notification) {
        browserView.stopBackdrop()
        WindowManager.shared.rememberPlexBrowserFrameBeforeClose()
        WindowManager.shared.notifyMainWindowVisibilityChanged()
    }

    /// In Compact Mode this window is the app's only surface, so closing it just hides it
    /// (the status-bar item brings it back). Exiting Compact Mode is done from the menu.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if isCompactMode {
            sender.orderOut(nil)
            WindowManager.shared.compactSurfaceDidHide()
            WindowManager.shared.notifyMainWindowVisibilityChanged()
            return false
        }
        return true
    }
}
