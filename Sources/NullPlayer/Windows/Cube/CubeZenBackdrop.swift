import AppKit

/// Zen mode: a visualizer of its own filling the screen, with the cube floating over it.
///
/// It is a second engine, not the cube's: the window manager does not know it, so the cube's
/// engine choice (the Visualizations menu, a face's keys) never reaches it, and its own keys and
/// right-click menu change only it. The menu bar and Dock hide until the pointer goes to them.
final class CubeZenBackdrop {
    private let window: CubeWindow
    private let surface: WinampModernVisualizationSurfaceView
    private let previousPresentation: NSApplication.PresentationOptions

    init?(screen: NSScreen, onExit: @escaping () -> Void) {
        guard let surface = WinampModernVisualizationSurfaceView(
            surfaceFrame: NSRect(origin: .zero, size: screen.frame.size), owner: .standalone) else { return nil }
        self.surface = surface
        window = CubeWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.backgroundColor = .black
        window.title = "NullPlayer — Zen"
        window.contentView = surface
        window.interceptor = { [weak surface] event in
            guard let surface else { return false }
            switch event.type {
            // The visualizer's own keys, and Escape (which it leaves alone outside fullscreen) leaves zen.
            case .keyDown:
                if surface.handleKeyDown(event) { return true }
                guard event.keyCode == 53 else { return false }
                onExit()
                return true
            // Its own menu, on a right-click anywhere on it.
            case .rightMouseDown:
                NSMenu.popUpContextMenu(surface.buildMenu(), with: event, for: surface)
                return true
            default:
                return false
            }
        }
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

