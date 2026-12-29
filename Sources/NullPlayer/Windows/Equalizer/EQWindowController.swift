import AppKit

/// Controller for the equalizer window (classic skin).
/// Conforms to `EQWindowProviding` so WindowManager can use it interchangeably
/// with `ModernEQWindowController`.
class EQWindowController: NSWindowController, EQWindowProviding, ClassicShadeController {
    
    // MARK: - Properties

    private var eqView: EQView!

    let shadeKind = ClassicShadeWindow.equalizer
    var fullView: NSView { eqView }
    private(set) lazy var shadeView = ClassicShadeView(kind: .equalizer, fullView: eqView) { [weak self] _ in
        self?.window?.close()  // its one other button
    }
    
    // MARK: - Initialization
    
    convenience init() {
        // Create borderless window with manual resize handling
        let window = ResizableWindow(contentRect: NSRect(origin: .zero, size: Skin.eqWindowSize))
        
        self.init(window: window)
        
        setupWindow()
        setupView()
    }
    
    // MARK: - Setup
    
    private func setupWindow() {
        guard let window = window else { return }
        
        // Don't use isMovableByWindowBackground - we handle dragging manually in the view
        // This allows us to prevent window drag when clicking on sliders
        window.isMovableByWindowBackground = false
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasSkinShadow = true
        window.title = "Equalizer"
        
        // Set minimum size for EQ window
        window.minSize = Skin.eqWindowSize
        
        // Match main window's width and position below it
        if let mainWindow = WindowManager.shared.mainWindowController?.window {
            let mainFrame = mainWindow.frame
            let multiplier = WindowManager.shared.classicScaleMultiplier
            let eqHeight = WindowManager.shared.shadedHeight(.equalizer, full: Skin.eqWindowSize.height * multiplier)
            // A foreign skin's player is the skin's own canvas, not the classic 275, and the view keeps
            // its aspect: under Clock V2.76's 597-wide player it drew 343 wide between clear margins
            // that took no clicks, and the close corner was one of them; under Kenwood KX-800's
            // 1218-wide deck the same, and Flo 4K's 24-wide bar left it a sliver.
            let width = WindowManager.shared.uiMode.controllerFamily.hostsForeignSkin
                ? Skin.eqWindowSize.width * multiplier : mainFrame.width
            let newFrame = NSRect(
                x: mainFrame.minX,
                y: mainFrame.minY - eqHeight,
                width: width,
                height: eqHeight
            )
            window.setFrame(newFrame, display: true)
        } else {
            window.center()
        }
        
        window.delegate = self
        
        // Set accessibility identifier for UI testing
        window.setAccessibilityIdentifier("EqualizerWindow")
        window.setAccessibilityLabel("Equalizer Window")
    }
    
    private func setupView() {
        eqView = EQView(frame: NSRect(origin: .zero, size: Skin.eqWindowSize))
        eqView.controller = self
        window?.contentView = eqView
        (window as? ResizableWindow)?.excludesResize = { _ in WindowManager.shared.isRolledUp(.equalizer) }
        syncShade()
    }
    
    // MARK: - Public Methods
    
    func skinDidChange() {
        eqView.skinDidChange()
        shadeView.needsDisplay = true
    }
    
    
    // MARK: - Private Properties
    
    private var mainWindowController: MainWindowController? {
        return nil
    }
}

// MARK: - NSWindowDelegate

extension EQWindowController: NSWindowDelegate {
    func windowDidMove(_ notification: Notification) {
        guard let window = window else { return }
        let newOrigin = WindowManager.shared.windowWillMove(window, to: window.frame.origin)
        WindowManager.shared.applySnappedPosition(window, to: newOrigin)
    }
    
    func windowDidBecomeKey(_ notification: Notification) {
        window?.contentView?.needsDisplay = true
        // Bring all app windows to front when this window gets focus
        WindowManager.shared.bringAllWindowsToFront(keepingWindowOnTop: window)
    }
    
    func windowDidResignKey(_ notification: Notification) {
        window?.contentView?.needsDisplay = true
    }

    func windowWillClose(_ notification: Notification) {
        if let window { WindowManager.shared.handleCenterStackWindowWillClose(window) }
        WindowManager.shared.notifyMainWindowVisibilityChanged()
    }
}
