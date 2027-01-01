import AppKit

/// Controller for the library browser window (modern skin).
/// Conforms to `LibraryBrowserWindowProviding` so WindowManager can use it interchangeably
/// with `ClassicLibraryBrowserWindowController`.
///
/// This controller has ZERO dependencies on the classic skin system.
class ModernLibraryBrowserWindowController: NSWindowController, LibraryBrowserWindowProviding {
    
    // MARK: - Properties
    
    private var browserView: ModernLibraryBrowserView!
    
    // MARK: - Initialization
    
    convenience init() {
        let windowSize = ModernSkinElements.libraryDefaultSize
        
        let window = BorderlessWindow(
            contentRect: NSRect(origin: .zero, size: windowSize),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        
        // Enable multi-edge resizing (all edges + corners)
        window.allowedResizeEdges = [.left, .right, .top, .bottom]
        window.titleBarHeight = ModernSkinElements.titleBarBaseHeight * ModernSkinElements.scaleFactor

        self.init(window: window)
        
        setupWindow()
        setupView()
    }
    
    // MARK: - Setup
    
    private func setupWindow() {
        guard let window = window else { return }
        
        // Disable automatic window dragging - we handle it manually in the view
        window.isMovableByWindowBackground = false
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasSkinShadow = true
        window.title = "Library Browser"
        
        // Prevent window from being released when closed - we reuse the same controller
        window.isReleasedWhenClosed = false
        
        // Resizable in all directions
        window.minSize = ModernSkinElements.libraryMinSize
        window.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        
        // Allow fullscreen
        window.collectionBehavior = [.fullScreenPrimary, .managed]
        
        // Initial center position - will be repositioned by WindowManager
        window.center()
        
        window.delegate = self
        
        // Enable mouse moved events for edge resize cursors
        window.acceptsMouseMovedEvents = true
        
        // Set accessibility identifier for UI testing
        window.setAccessibilityIdentifier("ModernLibraryBrowserWindow")
        window.setAccessibilityLabel("Library Browser Window")
    }
    
    private func setupView() {
        browserView = ModernLibraryBrowserView(frame: NSRect(origin: .zero, size: ModernSkinElements.libraryDefaultSize))
        browserView.controller = self
        browserView.autoresizingMask = [.width, .height]

        // The backdrop and browser are siblings so Cava can repaint independently beneath the
        // browser's translucent custom drawing.
        let container = NSView(frame: browserView.frame)
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor.clear.cgColor
        container.addSubview(browserView)
        window?.contentView = container
    }
    
    // MARK: - Public Methods

    /// Mode-dependent teardown: forward to the view so it cancels its in-flight tasks/timers
    /// before this controller is closed and niled for a UI reload.
    func prepareForUITeardown() {
        browserView?.prepareForUITeardown()
    }

    func skinDidChange() {
        browserView.skinDidChange()
    }
    
    func reloadData() {
        browserView.model.reloadData()
    }

    func reveal(_ track: Track, album: Bool) { browserView.model.reveal(track, album: album) }
    func reveal(artist: String, of track: Track) { browserView.model.reveal(artist: artist, of: track) }
    func reveal(_ playlist: QueuePlaylist) { browserView.model.reveal(playlist) }
    
    /// Current browse mode raw value for state save/restore
    var browseModeRawValue: Int {
        get { browserView.model.browseMode.rawValue }
        set { browserView.model.restoreBrowseMode(rawValue: newValue) }
    }
    
    func showLinkSheet() {
        guard let window = window else { return }
        
        let linkSheet = PlexLinkSheet()
        linkSheet.showAsSheet(from: window) { [weak self] success in
            if success {
                self?.browserView.model.reloadData()
            }
        }
    }
    
    /// Window frame for position memory across restart.
    var frameForPositionMemory: NSRect? {
        return window?.frame
    }

    var minimumSize: NSSize {
        // As wide as UI Size makes it already. The height is the one at 100%, which Compact Mode keeps.
        let size = ModernSkinElements.libraryMinSize
        return NSSize(width: size.width, height: size.height * ModernSkinElements.sizeMultiplier)
    }

    // MARK: - Compact Mode

    /// Whether the browser is showing the embedded compact player bar.
    private(set) var isCompactMode = false

    /// Smallest width that keeps the tab labels inside their outlines. Used to floor the
    /// Compact Mode window so it never launches too thin.
    var minimumCompactContentWidth: CGFloat {
        browserView.minimumCompactContentWidth
    }

    /// Enable/disable Compact Mode. The full, resizable library window is kept; only the
    /// embedded player bar is toggled and the list/content region shifts to make room.
    func setCompactMode(_ enabled: Bool) {
        isCompactMode = enabled
        browserView.compactMode = enabled
        browserView.needsDisplay = true
    }

    func setFloatingCompactWindow(_ floating: Bool) {
        browserView.isFloatingCompactWindow = floating
    }

    func updateCompactBarTime(current: TimeInterval, duration: TimeInterval) {
        browserView.compactBarUpdateTime(current: current, duration: duration)
    }

    func updateCompactBarTrack(_ track: Track?) {
        browserView.compactBarUpdateTrack(track)
    }

    func updateCompactBarPlaybackState() {
        browserView.compactBarUpdatePlaybackState()
    }

    func reloadCompactPlaylist() {
        browserView.reloadCompactPlaylist()
    }

    var compactBackdropPresenter: CavaPresenter? {
        browserView.backdropPresenter
    }

    func refreshCompactBackdrop() {
        browserView.refreshBackdrop()
    }

    var libraryBackdropPresenter: CavaPresenter? {
        guard !isCompactMode else { return nil }
        return browserView.backdropPresenter
    }

    func refreshLibraryBackdrop() {
        guard !isCompactMode else { return }
        browserView.refreshBackdrop()
    }
}

// MARK: - NSWindowDelegate

extension ModernLibraryBrowserWindowController: NSWindowDelegate {
    func windowDidResize(_ notification: Notification) {
        browserView.needsDisplay = true
        WindowManager.shared.postWindowLayoutDidChange()
    }

    func windowDidMove(_ notification: Notification) {
        guard let window = window else { return }
        let newOrigin = WindowManager.shared.windowWillMove(window, to: window.frame.origin)
        WindowManager.shared.applySnappedPosition(window, to: newOrigin)
    }

    func windowDidBecomeKey(_ notification: Notification) {
        browserView.windowKeyStateDidChange()
        WindowManager.shared.bringAllWindowsToFront(keepingWindowOnTop: window)
    }
    
    func windowDidResignKey(_ notification: Notification) {
        browserView.windowKeyStateDidChange()
    }
    
    func windowWillClose(_ notification: Notification) {
        browserView.stopBackdrop()
        WindowManager.shared.rememberPlexBrowserFrameBeforeClose()
        WindowManager.shared.notifyMainWindowVisibilityChanged()
    }

    /// In Compact Mode the window is the app's only surface, so closing it just hides it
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
