import AppKit

/// Controller for the main player window
class MainWindowController: NSWindowController, MainWindowProviding, ClassicShadeController {
    
    // MARK: - Properties
    
    private var mainView: MainWindowView!

    let shadeKind = ClassicShadeWindow.main
    var fullView: NSView { mainView }
    private(set) lazy var shadeView = ClassicShadeView(kind: .main, fullView: mainView, levels: { [weak self] in
        self?.mainView.spectrumLevels ?? []
    }) { [weak self] in
        self?.mainView.performAction(for: $0)
    }
    
    // MARK: - Initialization
    
    convenience init() {
        // Create borderless window with manual resize handling
        let window = ResizableWindow(contentRect: NSRect(origin: .zero, size: Skin.mainWindowSize))
        
        self.init(window: window)
        
        setupWindow()
        setupView()
    }
    
    // MARK: - Setup
    
    private func setupWindow() {
        guard let window = window else { return }
        
        // Disable automatic window dragging - we handle it manually in the view
        // to support moving docked windows together
        window.isMovableByWindowBackground = false
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasSkinShadow = true
        window.level = .normal
        window.title = "NullPlayer"
        
        // Set minimum size for main window
        window.minSize = Skin.mainWindowSize
        
        // Center on screen initially
        window.center()
        
        // Set up window delegate
        window.delegate = self
        
        // Set accessibility identifier for UI testing
        window.setAccessibilityIdentifier("MainWindow")
        window.setAccessibilityLabel("Main Window")
    }
    
    private func setupView() {
        mainView = MainWindowView(frame: NSRect(origin: .zero, size: Skin.mainWindowSize))
        mainView.controller = self
        window?.contentView = mainView
        // The bottom-right corner band would otherwise take the free-scale grip for an edge resize.
        (window as? ResizableWindow)?.excludesResize = { [weak mainView] point in
            WindowManager.shared.isRolledUp(.main) || mainView?.isOnResizeGrip(windowPoint: point) ?? false
        }
        syncShade()
    }
    
    // MARK: - Public Methods
    
    func skinDidChange() {
        mainView.skinDidChange()  // Update marquee layer's skin image
        mainView.needsDisplay = true
        shadeView.needsDisplay = true
    }
    
    func updatePlaybackState() {
        mainView.needsDisplay = true
        shadeView.needsDisplay = true
    }
    
    func updateTime(current: TimeInterval, duration: TimeInterval) {
        mainView.updateTime(current: current, duration: duration)
        shadeView.updateTime(current: current, duration: duration)
    }
    
    func updateTrackInfo(_ track: Track?) {
        mainView.updateTrackInfo(track)
    }
    
    /// The view follows `RadioManager.statusText` itself, which also says connecting and reconnecting.
    func radioSongDidChange(_ track: Track?) {}

    func updateVideoTrackInfo(title: String, artworkTrack: Track?) {
        mainView.updateVideoTrackInfo(title: title)
    }
    
    func clearVideoTrackInfo() {
        mainView.clearVideoTrackInfo()
        shadeView.clearTime()
    }
    
    func updateSpectrum(_ levels: [Float]) {
        if WindowManager.shared.isRolledUp(.main) {
            mainView.holdSpectrum(levels)
            shadeView.spectrumDidChange()
        } else {
            mainView.updateSpectrum(levels)
        }
    }

    func windowVisibilityDidChange() {
        mainView.windowVisibilityDidChange()
    }
    
    func setNeedsDisplay() {
        mainView.needsDisplay = true
    }
    
    var isWindowVisible: Bool {
        window?.isVisible == true
    }
    
}

// MARK: - NSWindowDelegate

extension MainWindowController: NSWindowDelegate {
    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        let wm = WindowManager.shared
        guard !wm.isRunningModernUI else { return frameSize }
        guard sender === window else { return frameSize }
        let hasAttachedChildren = !(sender.childWindows?.isEmpty ?? true)
        // Classic mode: while connected/docked, main window cannot be edge-resized.
        if hasAttachedChildren || wm.isWindowDocked(sender) {
            return sender.frame.size
        }
        return frameSize
    }

    func windowWillMove(_ notification: Notification) {
        // Handle window snapping via WindowManager
    }
    
    func windowDidMove(_ notification: Notification) {
        guard let window = window else { return }
        let newOrigin = WindowManager.shared.windowWillMove(window, to: window.frame.origin)
        WindowManager.shared.applySnappedPosition(window, to: newOrigin)
    }
    
    func windowWillMiniaturize(_ notification: Notification) {
        guard let window = window else { return }
        WindowManager.shared.attachDockedWindowsForMiniaturize(mainWindow: window)
    }
    
    func windowDidDeminiaturize(_ notification: Notification) {
        guard let window = window else { return }
        WindowManager.shared.detachDockedWindowsAfterDeminiaturize(mainWindow: window)
    }
    
    func windowDidBecomeKey(_ notification: Notification) {
        shadeView.needsDisplay = true
        // Bring all app windows to front when main window gets focus
        WindowManager.shared.bringAllWindowsToFront(keepingWindowOnTop: window)
    }

    func windowDidResignKey(_ notification: Notification) {
        shadeView.needsDisplay = true
    }
}
