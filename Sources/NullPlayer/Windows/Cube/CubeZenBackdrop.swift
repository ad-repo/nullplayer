import AppKit

/// Zen mode: a visualizer of its own filling the screen, with the cube floating over it.
///
/// It is a second engine, not the cube's: the window manager does not know it, so the cube's
/// engine choice (the Visualizations menu, a face's keys) never reaches it, and its own keys and
/// right-click menu change only it. The menu bar and Dock hide until the pointer goes to them.
final class CubeZenBackdrop {
    private let window: CubeZenWindow
    private let surface: WinampModernVisualizationSurfaceView
    private let previousPresentation: NSApplication.PresentationOptions

    init?(screen: NSScreen, onExit: @escaping () -> Void) {
        guard let surface = WinampModernVisualizationSurfaceView(
            surfaceFrame: NSRect(origin: .zero, size: screen.frame.size), isBackdrop: true) else { return nil }
        self.surface = surface
        window = CubeZenWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.backgroundColor = .black
        window.title = "NullPlayer — Zen"
        window.contentView = surface
        // The visualizer's own keys, and Escape (which it leaves alone outside fullscreen) leaves zen.
        window.keyHandler = { [weak surface] event in
            if surface?.handleKeyDown(event) == true { return true }
            guard event.keyCode == 53 else { return false }
            onExit()
            return true
        }
        window.menuProvider = { [weak surface] in surface?.buildMenu() }
        previousPresentation = NSApp.presentationOptions
    }

    /// On screen just under `cube`, which floats so a click on the backdrop never covers it.
    func show(below cube: NSWindow) {
        NSApp.presentationOptions = [.autoHideMenuBar, .autoHideDock]
        window.order(.below, relativeTo: cube.windowNumber)
        surface.resumeRendering()
    }

    func close() {
        surface.prepareForUITeardown()
        window.orderOut(nil)
        NSApp.presentationOptions = previousPresentation
    }
}

/// Borderless, so it must be told it can take the keyboard: the visualizer's keys and Escape.
private final class CubeZenWindow: NSWindow {
    var keyHandler: ((NSEvent) -> Bool)?
    /// The visualizer's own menu, on a right-click anywhere on it.
    var menuProvider: (() -> NSMenu?)?

    override var canBecomeKey: Bool { true }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .rightMouseDown, let menu = menuProvider?(), let view = contentView {
            return NSMenu.popUpContextMenu(menu, with: event, for: view)
        }
        super.sendEvent(event)
    }

    override func keyDown(with event: NSEvent) {
        if keyHandler?(event) != true { super.keyDown(with: event) }
    }
}
