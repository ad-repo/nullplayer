import AppKit

/// The marble size setting: a scale on each marble's radius.
enum MarbleSize: String, CaseIterable {
    case extraSmall, small, medium, large

    var title: String { self == .extraSmall ? "Extra Small" : rawValue.capitalized }
    var scale: CGFloat {
        switch self {
        case .extraSmall: 0.45
        case .small: 0.7
        case .medium: 1
        case .large: 1.7
        }
    }
}

/// Marble mode: after a while untouched, or from the menu, every NullPlayer window turns into a marble
/// that drops to the bottom of the player's screen. A double-click on any marble brings them all back.
/// `WindowStandIn` hides the windows and brings them back.
final class MarbleMode {
    static let shared = MarbleMode()

    static let idleChoices = [1, 5, 10, 30]
    private static let idleKey = "marbleIdleMinutes"
    private static let styleKey = "marbleStyle"
    private static let sizeKey = "marbleSize"
    private static let tiltKey = "marbleFollowsTilt"

    private var overlay: MarbleOverlay?
    private var feed: MarbleFeed?
    /// The MacBook's motion sensor, on only while there are marbles to feel it.
    private var tilt: MarbleTilt?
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
        guard idleMinutes > 0 else {
            watch?.invalidate()
            watch = nil
            return
        }
        guard watch == nil else { return }
        // The default mode only: an open menu or a drag holds the clock.
        watch = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
    }

    private func tick() {
        guard WindowStandIn.current == nil else { return }
        if WindowStandIn.blockers.allowsIdleDrop(idle: ProcessInfo.processInfo.systemUptime - lastInput, minutes: idleMinutes) { drop() }
    }

    // MARK: - Dropping and restoring

    func drop() {
        // Reduce Motion: the marbles keep the picture they dropped with.
        let isLive = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        guard let screen = WindowManager.shared.mainWindowController?.window?.screen ?? NSScreen.main,
              let standIn = WindowStandIn.begin(keepsDrawing: isLive, onRestore: { [weak self] in self?.takeMarblesAway() }) else { return }
        let shown = standIn.shown.compactMap { window -> (window: NSWindow, marble: MarbleWindow)? in
            guard let picture = window.contentView?.shownPicture() else { return nil }
            let name = window.title.replacingOccurrences(of: "NullPlayer — ", with: "")
            return (window, MarbleWindow(title: name.isEmpty ? "NullPlayer" : name, frame: window.frame, picture: picture))
        }
        guard !shown.isEmpty else { return standIn.abandon() }
        let sources = shown.map(\.window), pictures = shown.map(\.marble)
        let overlay = MarbleOverlay(screen: screen, windows: pictures, style: style, marbleSize: size) { standIn.restore() }
        self.overlay = overlay
        if isLive {
            feed = MarbleFeed(windows: sources, style: { [unowned self] in style }, onPicture: { [weak overlay] index, picture in
                overlay?.setPicture(picture, of: index)
            })
        }
        overlay.drop(shrinking: isLive) { [weak self] in
            standIn.hide()
            self?.feed?.start()
        }
        updateTilt()
        NSLog("Marble: dropped %d windows, style %@", pictures.count, style.rawValue)
    }

    private func takeMarblesAway() {
        guard let overlay else { return }
        self.overlay = nil
        feed?.stop()
        feed = nil
        overlay.dismiss()
        updateWatch()
        updateTilt()
        NSLog("Marble: windows restored")
    }
}
