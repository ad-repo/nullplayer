import AppKit

/// The marble size setting: a scale on each marble's radius.
enum MarbleSize: String, CaseIterable {
    case small, medium, large

    var title: String { rawValue.capitalized }
    var scale: CGFloat {
        switch self {
        case .small: 0.7
        case .medium: 1
        case .large: 1.7
        }
    }
}

/// What keeps the windows from turning into marbles.
struct MarbleBlockers: OptionSet {
    let rawValue: Int
    /// Rules out a drop from the menu too.
    static let noWindows = MarbleBlockers(rawValue: 1 << 0)
    static let compact = MarbleBlockers(rawValue: 1 << 1)
    static let fullScreen = MarbleBlockers(rawValue: 1 << 2)
    static let modal = MarbleBlockers(rawValue: 1 << 3)
    static let hidden = MarbleBlockers(rawValue: 1 << 4)
    /// Rules out only the idle drop: someone is watching.
    static let videoPlaying = MarbleBlockers(rawValue: 1 << 5)

    var allowsManualDrop: Bool { subtracting(.videoPlaying).isEmpty }

    /// Whether the windows drop on their own: `minutes` is the setting, 0 for off.
    func allowsIdleDrop(idle: TimeInterval, minutes: Int) -> Bool {
        minutes > 0 && idle >= TimeInterval(minutes * 60) && isEmpty
    }
}

/// Marble mode: after a while untouched, or from the menu, every NullPlayer window turns into a marble
/// that drops to the bottom of the player's screen. A double-click on any marble brings them all back.
///
/// The windows are not closed or ordered out, only made clear (`alphaValue` 0): they stay `isVisible`,
/// so docking, child windows and the saved session see nothing change, and macOS passes clicks
/// through a clear window. A skin window's `ignoresMouseEvents` is never written, because once written, even
/// to `false`, a window stops passing clicks through (`AudionFaceMainWindowController`). The video window's
/// already has been (`WMPVideoSurface`), so that one is switched.
final class MarbleMode {
    static let shared = MarbleMode()

    static let idleChoices = [1, 5, 10, 30]
    private static let idleKey = "marbleIdleMinutes"
    private static let styleKey = "marbleStyle"
    private static let sizeKey = "marbleSize"
    private static let tiltKey = "marbleFollowsTilt"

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

    private var overlay: MarbleOverlay?
    /// The MacBook's motion sensor, on only while there are marbles to feel it.
    private var tilt: MarbleTilt?
    private var hidden: [HiddenWindow] = []
    /// The windows that were open at the drop: another set means one opened or closed since.
    private var dropped: Set<ObjectIdentifier> = []
    private var droppedSkin: [String] = []
    private var settingsChanged = false
    private var watch: Timer?
    private var inputMonitor: Any?
    private var lastInput = ProcessInfo.processInfo.systemUptime

    var isActive: Bool { overlay != nil }

    /// Minutes NullPlayer must be left alone before its windows drop; 0 is off.
    var idleMinutes: Int {
        get { UserDefaults.standard.integer(forKey: Self.idleKey) }
        set {
            UserDefaults.standard.set(newValue, forKey: Self.idleKey)
            updateWatch()
        }
    }

    var style: MarbleStyle {
        get { UserDefaults.standard.string(forKey: Self.styleKey).flatMap(MarbleStyle.init) ?? .glass }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: Self.styleKey)
            overlay?.setStyle(newValue)
        }
    }

    var size: MarbleSize {
        get { UserDefaults.standard.string(forKey: Self.sizeKey).flatMap(MarbleSize.init) ?? .medium }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: Self.sizeKey)
            overlay?.setMarbleSize(newValue)
        }
    }

    /// Tilting a MacBook tilts the marbles' gravity. On by default.
    var followsTilt: Bool {
        get { UserDefaults.standard.object(forKey: Self.tiltKey) as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: Self.tiltKey)
            updateTilt()
        }
    }

    /// The sensor is on exactly while there are marbles and tilt is followed.
    private func updateTilt() {
        let wanted = isActive && followsTilt
        if wanted, tilt == nil {
            tilt = MarbleTilt()
            tilt?.start { [weak self] gravity in
                #if DEBUG
                NSLog("Marble: gravity %.2f, %.2f, %.2f", gravity.x, gravity.y, gravity.z)
                #endif
                self?.overlay?.setGravity(gravity)
            }
        } else if !wanted, let sensor = tilt {
            sensor.stop()
            tilt = nil
            overlay?.setGravity([0, -1, 0])
        }
    }

    /// Once, when the launch has put its windows up.
    func start() {
        let center = NotificationCenter.default
        // A menu's events reach no monitor.
        center.addObserver(forName: NSMenu.didEndTrackingNotification, object: nil, queue: .main) { [weak self] _ in self?.noteInput() }
        center.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in self?.restore() }
        // Listing the skins takes a look at the disk, so only when a setting has changed, as each skin switch does.
        center.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in self?.settingsChanged = true }
        updateWatch()
    }

    private func noteInput() { lastInput = ProcessInfo.processInfo.systemUptime }

    private func updateWatch() {
        noteInput()
        if idleMinutes > 0, inputMonitor == nil {
            inputMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp, .rightMouseDown, .otherMouseDown,
                                                                      .mouseMoved, .leftMouseDragged, .scrollWheel, .keyDown]) { [weak self] event in
                self?.noteInput()
                return event
            }
        } else if idleMinutes == 0, let monitor = inputMonitor {
            NSEvent.removeMonitor(monitor)
            inputMonitor = nil
        }
        guard idleMinutes > 0 || isActive else {
            watch?.invalidate()
            watch = nil
            return
        }
        guard watch == nil else { return }
        // The default mode only: an open menu or a drag holds the clock.
        watch = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
    }

    /// The skin on show, by the row ticked in the Skins menu: the one place that knows it for every family.
    private var skin: [String] {
        let mode = WindowManager.shared.uiMode
        // The cube picks a skin per face, which its menu rows do not list.
        let faces = mode == .cube ? CubeState.faceSkinNames : []
        return [mode.rawValue] + ContextMenuBuilder.skinRows(for: mode).filter { $0.state == .on }.map(\.title) + faces
    }

    private func tick() {
        if isActive {
            // The marbles would go on showing the old skin.
            let skinChanged = settingsChanged && skin != droppedSkin
            settingsChanged = false
            if skinChanged || Set(openWindows.map(ObjectIdentifier.init)) != dropped { restore() }
        } else if blockers.allowsIdleDrop(idle: ProcessInfo.processInfo.systemUptime - lastInput, minutes: idleMinutes) {
            drop()
        }
    }

    /// The windows that become marbles: every one the window manager knows, the DSP windows, the debug console and the Viz Cube.
    private var openWindows: [NSWindow] {
        let windows = WindowManager.shared.visibleWindows() + SoundEffectWindowController.openWindows
            + [VizCubeWindowController.current?.window, WindowManager.shared.debugConsoleWindow].compactMap { $0 }
        return windows.filter(\.isVisible)
    }

    var blockers: MarbleBlockers {
        let manager = WindowManager.shared, windows = openWindows
        var found: MarbleBlockers = []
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

    // MARK: - Dropping and restoring

    func drop() {
        guard !isActive, blockers.allowsManualDrop,
              let screen = WindowManager.shared.mainWindowController?.window?.screen ?? NSScreen.main else { return }
        let open = openWindows
        // One a skin or a pending load holds clear has nothing to show.
        let shown = open.filter { $0.alphaValue > 0 }
        let pictures = shown.compactMap { window -> MarbleWindow? in
            guard let picture = window.contentView?.shownPicture() else { return nil }
            let name = window.title.replacingOccurrences(of: "NullPlayer — ", with: "")
            return MarbleWindow(title: name.isEmpty ? "NullPlayer" : name, frame: window.frame, picture: picture)
        }
        guard !pictures.isEmpty else { return }
        dropped = Set(open.map(ObjectIdentifier.init))
        droppedSkin = skin
        let overlay = MarbleOverlay(screen: screen, windows: pictures, style: style, marbleSize: size) { [weak self] in self?.restore() }
        self.overlay = overlay
        overlay.drop(shrinking: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion) { [weak self, weak overlay] in
            guard let self, let overlay, self.overlay === overlay else { return }
            self.hide(shown)
        }
        updateWatch()
        updateTilt()
        NSLog("Marble: dropped %d windows, style %@", pictures.count, style.rawValue)
    }

    private var videoWindow: NSWindow? { WindowManager.shared.currentVideoPlayerController?.window }

    private func hide(_ windows: [NSWindow]) {
        hidden = windows.map(HiddenWindow.init)
        for entry in hidden {
            entry.window.alphaValue = 0
            if entry.window === videoWindow { entry.window.ignoresMouseEvents = true }
            // A skin's script may fade its window meanwhile: the window gets that alpha when it is back, zero included.
            entry.observation = entry.window.observe(\.alphaValue) { [weak entry] window, _ in
                guard let entry, !entry.writing else { return }
                entry.alpha = window.alphaValue
                entry.writing = true
                window.alphaValue = 0
                entry.writing = false
            }
        }
    }

    func restore() {
        guard let overlay else { return }
        self.overlay = nil
        for entry in hidden {
            entry.observation = nil
            entry.window.alphaValue = entry.alpha
            if entry.window === videoWindow { entry.window.ignoresMouseEvents = entry.ignoredMouse }
        }
        hidden = []
        dropped = []
        overlay.dismiss()
        updateWatch()
        updateTilt()
        NSApp.activate(ignoringOtherApps: true)
        WindowManager.shared.bringAllWindowsToFront()
        NSLog("Marble: windows restored")
    }
}
