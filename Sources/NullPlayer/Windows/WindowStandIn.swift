import AppKit

/// A panel that is up in place of the windows. Compact Mode's sweep leaves it alone: it fades out on its own.
protocol StandInPanel: NSPanel {}

/// What keeps the windows from giving way to a stand-in, and a new song from changing the skin (`SkinPerSong`).
struct StandInBlockers: OptionSet {
    let rawValue: Int
    /// Rules out a drop from the menu too.
    static let noWindows = StandInBlockers(rawValue: 1 << 0)
    static let compact = StandInBlockers(rawValue: 1 << 1)
    static let fullScreen = StandInBlockers(rawValue: 1 << 2)
    static let modal = StandInBlockers(rawValue: 1 << 3)
    static let hidden = StandInBlockers(rawValue: 1 << 4)
    /// Rules out only the idle drop: someone is watching.
    static let videoPlaying = StandInBlockers(rawValue: 1 << 5)

    var allowsManualDrop: Bool { subtracting(.videoPlaying).isEmpty }

    /// Whether the windows drop on their own: `minutes` is the setting, 0 for off.
    func allowsIdleDrop(idle: TimeInterval, minutes: Int) -> Bool {
        minutes > 0 && idle >= TimeInterval(minutes * 60) && isEmpty
    }
}

/// Every NullPlayer window hidden while something else stands in for them (Marble Mode, Tamagotchi Mode), and brought
/// back after. One at a time (`current`). Main thread only.
///
/// The windows are not closed or ordered out, only made clear (`alphaValue` 0): they stay `isVisible`,
/// so docking, child windows and the saved session see nothing change, and macOS passes clicks
/// through a clear window. A skin window's `ignoresMouseEvents` is never written, because once written, even
/// to `false`, a window stops passing clicks through (`AudionFaceMainWindowController`). The video window's
/// already has been (`WMPVideoSurface`), so that one is switched.
final class WindowStandIn {
    private(set) static var current: WindowStandIn?

    private final class HiddenWindow {
        let window: NSWindow
        /// The alpha the skin last asked for: what the window gets back on return.
        var alpha: CGFloat
        let ignoredMouse: Bool
        var observation: NSKeyValueObservation?
        /// Set while this mode writes the window's alpha, so its own zero is not taken for the skin's.
        var writing = false

        init(_ window: NSWindow) {
            self.window = window
            alpha = window.alphaValue
            ignoredMouse = window.ignoresMouseEvents
        }
    }

    /// The windows with something to show: not one a skin or a pending load holds clear.
    let shown: [NSWindow]
    /// The windows that were open at the start: another set means one opened or closed since.
    private let opened: Set<ObjectIdentifier>
    private let startSkin: [String]
    private let keepsDrawing: Bool
    private let onRestore: () -> Void
    private var hidden: [HiddenWindow] = []
    private var settingsChanged = false
    private var observers: [NSObjectProtocol] = []
    private var watch: Timer?

    private init(keepsDrawing: Bool, onRestore: @escaping () -> Void) {
        let open = Self.openWindows
        opened = Set(open.map(ObjectIdentifier.init))
        shown = open.filter { $0.alphaValue > 0 }
        startSkin = Self.skin
        self.keepsDrawing = keepsDrawing
        self.onRestore = onRestore
    }

    static var canBegin: Bool { current == nil && blockers.allowsManualDrop }

    /// Starts standing in; the windows stay until `hide()`. `onRestore` takes the stand-in away, whoever asked for the windows.
    /// With `keepsDrawing` the hidden windows go on drawing, for a stand-in that shows them live; otherwise they rest.
    static func begin(keepsDrawing: Bool = false, onRestore: @escaping () -> Void) -> WindowStandIn? {
        dispatchPrecondition(condition: .onQueue(.main))
        guard canBegin else { return nil }
        let standIn = WindowStandIn(keepsDrawing: keepsDrawing, onRestore: onRestore)
        current = standIn
        standIn.startWatching()
        return standIn
    }

    private func startWatching() {
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
                guard let self else { return }
                NSLog("StandIn: the screens changed")
                self.restore()
            },
            // Listing the skins takes a look at the disk, so only when a setting has changed, as each skin switch does.
            // Not `queue: .main`: that makes the writer wait for main, which may be waiting for it (`AppStateManager.saveStateAndWait`).
            center.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: nil) { [weak self] _ in
                DispatchQueue.main.async { self?.settingsChanged = true }
            },
        ]
        // The default mode only: an open menu or a drag holds the clock.
        watch = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self else { return }
            // The stand-in would go on showing the old skin.
            let skinChanged = self.settingsChanged && Self.skin != self.startSkin
            self.settingsChanged = false
            let windowsChanged = Set(Self.openWindows.map(ObjectIdentifier.init)) != self.opened
            guard skinChanged || windowsChanged else { return }
            NSLog("StandIn: the %@ changed", skinChanged ? "skin" : "open windows")
            self.restore()
        }
    }

    func hide() {
        guard Self.current === self, hidden.isEmpty else { return }
        hidden = shown.map(HiddenWindow.init)
        for entry in hidden {
            entry.window.alphaValue = 0
            if entry.window === Self.videoWindow { entry.window.ignoresMouseEvents = true }
            // A skin's script may fade its window meanwhile: the window gets that alpha when it is back, zero included.
            entry.observation = entry.window.observe(\.alphaValue) { [weak entry] window, _ in
                guard let entry, !entry.writing else { return }
                entry.alpha = window.alphaValue
                entry.writing = true
                window.alphaValue = 0
                entry.writing = false
            }
        }
        if keepsDrawing, !hidden.isEmpty { KeptDrawing.begin(shown) }
    }

    /// Brings the windows back, to the front.
    func restore() {
        guard end() else { return }
        NSApp.activate(ignoringOtherApps: true)
        WindowManager.shared.bringAllWindowsToFront()
    }

    /// Ends one that never got as far as showing anything, and leaves the app in front alone.
    func abandon() { end() }

    @discardableResult
    private func end() -> Bool {
        dispatchPrecondition(condition: .onQueue(.main))
        guard Self.current === self else { return false }
        Self.current = nil
        watch?.invalidate()
        observers.forEach(NotificationCenter.default.removeObserver)
        for entry in hidden {
            entry.observation = nil
            entry.window.alphaValue = entry.alpha
            if entry.window === Self.videoWindow { entry.window.ignoresMouseEvents = entry.ignoredMouse }
        }
        if keepsDrawing, !hidden.isEmpty { KeptDrawing.end(shown) }
        hidden = []
        onRestore()
        return true
    }

    // MARK: - The windows

    private static var videoWindow: NSWindow? { WindowManager.shared.currentVideoPlayerController?.window }

    /// The windows that give way: every one the window manager knows, the DSP windows, the debug console and the Viz Cube.
    private static var openWindows: [NSWindow] {
        let windows = WindowManager.shared.visibleWindows() + SoundEffectWindowController.openWindows
            + [VizCubeWindowController.current?.window, WindowManager.shared.debugConsoleWindow].compactMap { $0 }
        return windows.filter(\.isVisible)
    }

    /// The skin on show, by the row ticked in the Skins menu: the one place that knows it for every family.
    private static var skin: [String] {
        let mode = WindowManager.shared.uiMode
        // The cube picks a skin per face, which its menu rows do not list.
        let faces = mode == .cube ? CubeState.faceSkinNames : []
        return [mode.rawValue] + ContextMenuBuilder.skinRows(for: mode).filter { $0.state == .on }.map(\.title) + faces
    }

    static var blockers: StandInBlockers {
        let manager = WindowManager.shared, windows = openWindows
        var found: StandInBlockers = []
        if !windows.contains(where: { $0.alphaValue > 0 }) { found.insert(.noWindows) }
        if manager.compactModeEnabled || manager.compactWindowEnabled { found.insert(.compact) }
        // A custom fullscreen (ProjectM, PeppyMeter) is a window at the screen saver level, as `VisualizationGLView` finds it.
        if windows.contains(where: { $0.styleMask.contains(.fullScreen) || $0.level == .screenSaver })
            || (manager.mainWindowController as? CubeWindowController)?.isZen == true { found.insert(.fullScreen) }
        // The account and station dialogs are plain windows at `.modalPanel`: no session, no sheet.
        if NSApp.modalWindow != nil
            || NSApp.windows.contains(where: { $0.attachedSheet != nil || ($0.isVisible && $0.level == .modalPanel) }) { found.insert(.modal) }
        if NSApp.isHidden { found.insert(.hidden) }
        if manager.isVideoPlaying { found.insert(.videoPlaying) }
        return found
    }
}
