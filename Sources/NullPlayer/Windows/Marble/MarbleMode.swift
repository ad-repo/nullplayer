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

/// Marble mode, and Balloon mode, which is the same with balloons that rise (`MarbleKind`): after a while untouched, or from the menu, every NullPlayer window turns into a marble
/// that drops to the bottom of the player's screen. A double-click on any marble brings them all back.
/// `WindowStandIn` hides the windows and brings them back.
final class MarbleMode {
    static let shared = MarbleMode(.marble)
    static let balloons = MarbleMode(.balloon)

    static let idleChoices = [1, 5, 10, 30]

    let kind: MarbleKind
    private var idleKey: String { kind.rawValue + "IdleMinutes" }
    private var styleKey: String { kind.rawValue + "Style" }
    private var sizeKey: String { kind.rawValue + "Size" }
    private var liftKey: String { kind.rawValue + "Lift" }
    private var inflationKey: String { kind.rawValue + "Inflation" }
    private var tiltKey: String { kind.rawValue + "FollowsTilt" }

    private var overlay: MarbleOverlay?
    private var feed: MarbleFeed?
    /// The MacBook's motion sensor, on only while there are marbles to feel it.
    private var tilt: MarbleTilt?
    /// One idle watch for both kinds: one clock, one input monitor, one timer (`startIdleWatch`).
    private static var watch: Timer?
    private static var inputMonitor: Any?
    /// One clock for both kinds: the windows one has just given back are not idle to the other.
    private static var lastInput = ProcessInfo.processInfo.systemUptime

    private init(_ kind: MarbleKind) { self.kind = kind }

    var isActive: Bool { overlay != nil }

    /// Minutes NullPlayer must be left alone before its windows drop; 0 is off.
    var idleMinutes: Int {
        get { UserDefaults.standard.integer(forKey: idleKey) }
        set {
            UserDefaults.standard.set(newValue, forKey: idleKey)
            Self.updateWatch()
        }
    }

    var style: MarbleStyle {
        get { UserDefaults.standard.string(forKey: styleKey).flatMap(MarbleStyle.init).flatMap { $0.kind == kind ? $0 : nil } ?? kind.styles[0] }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: styleKey)
            overlay?.setStyle(newValue)
        }
    }

    var size: MarbleSize {
        get { UserDefaults.standard.string(forKey: sizeKey).flatMap(MarbleSize.init) ?? .medium }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: sizeKey)
            overlay?.setMarbleSize(newValue)
        }
    }

    /// Only balloons have it.
    var lift: BalloonLift {
        get { UserDefaults.standard.string(forKey: liftKey).flatMap(BalloonLift.init) ?? .medium }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: liftKey)
            overlay?.setLift(newValue.scale)
        }
    }

    /// Only balloons have it.
    var inflation: BalloonInflation {
        get { UserDefaults.standard.string(forKey: inflationKey).flatMap(BalloonInflation.init) ?? .full }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: inflationKey)
            overlay?.setInflation(newValue)
        }
    }

    /// The game being played with the marbles. Only marbles have it, and only while they are out.
    var game: MarbleGameKind? { overlay?.game }

    /// Goes over to `kind`, or with nil to no game. A game drops the marbles if they are not out yet.
    func play(_ kind: MarbleGameKind?) {
        if !isActive, kind != nil { drop() }
        overlay?.setGame(kind)
    }

    /// Tilting a MacBook tilts the marbles' gravity, and moving it blows balloons about. On by default.
    var followsTilt: Bool {
        get { UserDefaults.standard.object(forKey: tiltKey) as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: tiltKey)
            updateTilt()
        }
    }

    /// The sensor is on exactly while there are marbles and tilt is followed.
    private func updateTilt() {
        let wanted = isActive && followsTilt
        if wanted, tilt == nil {
            tilt = MarbleTilt()
            tilt?.start(onChange: { [weak self] gravity in
                #if DEBUG
                NSLog("Marble: gravity %.2f, %.2f, %.2f", gravity.x, gravity.y, gravity.z)
                #endif
                self?.overlay?.setGravity(gravity, seat: self?.tilt?.seat ?? 0)
            }, onWind: kind.physics.rises ? { [weak self] in self?.overlay?.setWind($0) } : nil)
        } else if !wanted, let sensor = tilt {
            sensor.stop()
            tilt = nil
            overlay?.setGravity([0, -1, 0])
            overlay?.setWind(.zero)
        }
    }

    /// Once, at launch, when the windows are up.
    static func startIdleWatch() {
        // A menu's events reach no monitor.
        NotificationCenter.default.addObserver(forName: NSMenu.didEndTrackingNotification, object: nil, queue: .main) { _ in noteInput() }
        Self.updateWatch()
    }

    private static func noteInput() { lastInput = ProcessInfo.processInfo.systemUptime }

    private static func updateWatch() {
        noteInput()
        let watching = shared.idleMinutes > 0 || balloons.idleMinutes > 0
        if watching, inputMonitor == nil {
            inputMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp, .rightMouseDown, .otherMouseDown,
                                                                      .mouseMoved, .leftMouseDragged, .scrollWheel, .keyDown]) { event in
                noteInput()
                return event
            }
        } else if !watching, let monitor = inputMonitor {
            NSEvent.removeMonitor(monitor)
            inputMonitor = nil
        }
        guard watching else {
            watch?.invalidate()
            watch = nil
            return
        }
        guard watch == nil else { return }
        // In the default run loop mode only: an open menu or a drag holds the clock.
        watch = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in tick() }
    }

    /// The first kind whose idle minutes have passed drops its windows. The second then finds the windows already away.
    private static func tick() {
        guard WindowStandIn.current == nil else { return }
        let idle = ProcessInfo.processInfo.systemUptime - lastInput
        for mode in [shared, balloons] where WindowStandIn.blockers.allowsIdleDrop(idle: idle, minutes: mode.idleMinutes) {
            mode.drop()
            return
        }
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
        let overlay = MarbleOverlay(screen: screen, windows: pictures, style: style, marbleSize: size,
                                    menu: { [unowned self] in WindowToys.contextMenu(for: rowsMenu()) }) { standIn.restore() }
        self.overlay = overlay
        if kind.physics.rises {
            overlay.setLift(lift.scale)
            overlay.setInflation(inflation)
        }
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
        NSLog("%@: dropped %d windows, style %@", kind.title, pictures.count, style.rawValue)
    }

    private func takeMarblesAway() {
        guard let overlay else { return }
        // Before the overlay goes: it has to stop the game's scores, which it alone would still take.
        overlay.setGame(nil)
        self.overlay = nil
        feed?.stop()
        feed = nil
        overlay.dismiss()
        Self.updateWatch()
        updateTilt()
        NSLog("%@: windows restored", kind.title)
    }
}
