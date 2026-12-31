import AppKit
import SceneKit

/// One window as its marble needs it: its picture, name and screen frame.
struct MarbleWindow {
    let title: String
    let frame: NSRect
    let picture: CGImage
}

/// The transparent panel the marbles roll in: it covers one screen below its menu bar, floats over
/// other apps, and takes the mouse only while the pointer is on a marble.
final class MarbleOverlay: NSPanel, StandInPanel {
    private let world: MarbleWorld
    private let marbleView: MarbleView
    private let area: CGRect
    private let dockShape = DockShape()
    private var dock: CGRect?
    /// Follows the pointer and the Dock. Polled: a window that ignores the mouse is told nothing about it, and
    /// nothing announces the Dock.
    private var pointerWatch: Timer?
    /// The game on the marbles, from the moment it is set. The world applies it a frame later, on the render thread.
    private(set) var game: MarbleGameKind?
    /// Counts the games set here, so that a score from a game before (still on its way to the main queue) is dropped.
    private var session = 0
    private let scoreboard = MarbleScoreboard()

    init(screen: NSScreen, windows: [MarbleWindow], style: MarbleStyle, marbleSize: MarbleSize, menu: @escaping () -> NSMenu,
         onDoubleClick: @escaping () -> Void) {
        // Down to the screen's very edge: the Dock, which draws over this panel, is a block in the scene.
        var area = screen.frame
        area.size.height = screen.visibleFrame.maxY - area.minY
        self.area = area
        world = MarbleWorld(size: area.size, windows: windows.map {
            MarbleWindow(title: $0.title, frame: $0.frame.offsetBy(dx: -area.minX, dy: -area.minY), picture: $0.picture)
        }, style: style, marbleSize: marbleSize)
        marbleView = MarbleView(world: world, size: area.size, noun: style.kind.rawValue, contextMenu: menu, onDoubleClick: onDoubleClick)
        super.init(contentRect: area, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .floating
        hidesOnDeactivate = false
        ignoresMouseEvents = true
        title = "NullPlayer — \(style.kind.title)s"
        contentView = marbleView
    }

    /// Goes up and drops the marbles; `onFirstFrame` runs once they are drawn, so the windows they
    /// stand for can go without a gap.
    func drop(shrinking: Bool, onFirstFrame: @escaping () -> Void) {
        world.onFirstFrame = { DispatchQueue.main.async(execute: onFirstFrame) }
        world.onRest = { [weak self] seen in
            DispatchQueue.main.async {
                // A change made since, a grab included, is still to come to rest.
                guard let self, self.marbleView.isRunning, self.world.changeCount == seen else { return }
                self.marbleView.isRunning = false
                #if DEBUG
                NSLog("Marble: at rest, rendering paused")
                #endif
            }
        }
        world.onScore = { [weak self] scored, score, award, session in
            DispatchQueue.main.async {
                // Earned whatever is on the screen now, so it is kept even if the game was ended before this arrived.
                if score > scored.best { scored.best = score }
                guard let self else { return }
                // Only the game on the screen shows it. One from an earlier game of the same kind is just the record to beat;
                // the game's own is not told here, or it could not be seen to beat it.
                guard session == self.session else {
                    if scored == self.game { self.scoreboard.setRecord(scored.best) }
                    return
                }
                self.scoreboard.show(score)
                #if DEBUG
                NSLog("Marble: %@ %d, %@", scored.title, score, award)
                #endif
                self.announce("\(award), score \(score)")
            }
        }
        followDock()
        world.drop(shrinking: shrinking)
        orderFrontRegardless()
        marbleView.isRunning = true
        let watch = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            self?.followPointer()
            self?.followDock()
        }
        RunLoop.main.add(watch, forMode: .common)
        pointerWatch = watch
    }

    func setStyle(_ style: MarbleStyle) {
        world.setStyle(style)
        marbleView.isRunning = true
    }

    func setPicture(_ picture: MarblePicture, of index: Int) { world.setPicture(picture, of: index) }

    func setMarbleSize(_ marbleSize: MarbleSize) {
        world.setMarbleSize(marbleSize)
        marbleView.isRunning = true
    }

    /// Gravity as the screen has it, in g: (0, -1, 0) for an upright one.
    func setGravity(_ gravity: SIMD3<Double>, seat: Double = 0) {
        world.setGravity(gravity, seat: seat)
        marbleView.isRunning = true
    }

    /// How strongly the balloons rise, 1 being as `BallPhysics` has it.
    func setLift(_ lift: CGFloat) {
        world.setLift(lift)
        marbleView.isRunning = true
    }

    func setInflation(_ inflation: BalloonInflation) {
        world.setInflation(inflation, drifting: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        marbleView.isRunning = true
    }

    /// Starts a game from nothing, or with nil ends the one there.
    func setGame(_ kind: MarbleGameKind?) {
        game = kind
        session += 1
        world.setGame(kind, session: session)
        marbleView.isRunning = true
        guard let kind else {
            scoreboard.stop()
            return scoreboard.removeFromSuperlayer()
        }
        scoreboard.frame = CGRect(x: 0, y: area.height - MarbleScoreboard.height, width: area.width, height: MarbleScoreboard.height)
        scoreboard.begin(width: area.width, scale: backingScaleFactor, record: kind.best, hint: kind.hint,
                         isCalm: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        marbleView.layer?.addSublayer(scoreboard)
        announce("\(kind.title). \(kind.hint)")
    }

    private func announce(_ text: String) {
        NSAccessibility.post(element: self, notification: .announcementRequested,
                             userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
    }

    /// In scene units a second.
    func setWind(_ wind: SIMD3<Double>) {
        world.setWind(wind)
        marbleView.isRunning = true
    }

    /// Fades out and goes.
    func dismiss() {
        pointerWatch?.invalidate()
        pointerWatch = nil
        // The release may never arrive once the panel stops taking the mouse.
        marbleView.letGo()
        ignoresMouseEvents = true
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.25
            animator().alphaValue = 0
        }, completionHandler: { [self] in
            marbleView.isRunning = false
            orderOut(nil)
        })
    }

    private func followDock() {
        let now = dockShape.poll().flatMap { MarbleGeometry.dockBlock($0, in: area) }
        guard now != dock else { return }
        dock = now
        world.setDock(now)
        #if DEBUG
        NSLog("Marble: Dock %@", now.map { NSStringFromRect($0) } ?? "not here")
        #endif
        marbleView.isRunning = true
    }

    private func followPointer() {
        let pointer = convertPoint(fromScreen: NSEvent.mouseLocation)
        let ignores = !world.isHolding && world.marble(at: pointer) == nil
        if ignoresMouseEvents != ignores { ignoresMouseEvents = ignores }
    }
}

/// Draws the world and turns presses into grabs.
private final class MarbleView: SCNView {
    private let world: MarbleWorld
    private let noun: String
    private let contextMenu: () -> NSMenu
    private let onDoubleClick: () -> Void
    private lazy var marbleButtons = world.titles.indices.map { MarbleButton(index: $0, noun: noun, world: world, view: self, press: onDoubleClick, showMenu: contextMenu) }

    init(world: MarbleWorld, size: CGSize, noun: String, contextMenu: @escaping () -> NSMenu, onDoubleClick: @escaping () -> Void) {
        self.world = world
        self.noun = noun
        self.contextMenu = contextMenu
        self.onDoubleClick = onDoubleClick
        super.init(frame: NSRect(origin: .zero, size: size), options: nil)
        backgroundColor = .clear
        antialiasingMode = .multisampling4X
        preferredFramesPerSecond = 60
        scene = world.scene
        pointOfView = world.camera
        delegate = world
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// `isPlaying` alone does not stop the drawing: anything the world writes into its scene brings another frame.
    /// A paused scene is still, and the world leaves it alone.
    var isRunning = false {
        didSet {
            scene?.isPaused = !isRunning
            isPlaying = isRunning
        }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2, world.marble(at: convert(event.locationInWindow, from: nil)) != nil { return onDoubleClick() }
        if event.modifierFlags.contains(.control) { return NSMenu.popUpContextMenu(contextMenu(), with: event, for: self) }
        grab(with: event, turning: event.modifierFlags.contains(.option))
    }

    override func mouseDragged(with event: NSEvent) { drag(with: event) }

    override func mouseUp(with event: NSEvent) { letGo(with: event) }

    /// The right button turns a marble where it stands; so does ⌥, for a trackpad. Pressed and let go in place, it opens the menu.
    override func rightMouseDown(with event: NSEvent) { grab(with: event, turning: true) }

    override func rightMouseDragged(with event: NSEvent) { drag(with: event) }

    override func rightMouseUp(with event: NSEvent) {
        let isClick = event.buttonNumber == gestureButton && !hasDragged
        letGo(with: event)
        if isClick { NSMenu.popUpContextMenu(contextMenu(), with: event, for: self) }
    }

    /// The button whose gesture is under way. Another button's drag or release is not this gesture's.
    private var gestureButton: Int?
    /// Where it began, and whether it has left there: a hand is never quite still through a click.
    private var gestureStart = CGPoint.zero, hasDragged = false

    private func grab(with event: NSEvent, turning: Bool) {
        let point = convert(event.locationInWindow, from: nil)
        // One button at a time.
        guard !world.isHolding, let marble = world.marble(at: point) else { return }
        // The panel leaves the app in front as it is, and the shortcuts (⇧⌘M, ⇧⌘G) would go on going there.
        NSApp.activate(ignoringOtherApps: true)
        world.grab(marble, at: point, turning: turning)
        gestureButton = event.buttonNumber
        gestureStart = point
        hasDragged = false
        isRunning = true
        NSCursor.closedHand.push()
    }

    private func drag(with event: NSEvent) {
        guard event.buttonNumber == gestureButton else { return }
        let point = convert(event.locationInWindow, from: nil)
        if hypot(point.x - gestureStart.x, point.y - gestureStart.y) > 4 { hasDragged = true }
        world.drag(to: point)
    }

    private func letGo(with event: NSEvent) {
        guard event.buttonNumber == gestureButton else { return }
        letGo()
    }

    /// Ends a drag, if there is one. Unconditional, so `dismiss()` can use it.
    func letGo() {
        gestureButton = nil
        guard world.isHolding else { return }
        world.release()
        NSCursor.pop()
    }

    override func accessibilityChildren() -> [Any]? { marbleButtons }
}

/// A marble to VoiceOver: a button named after its window, whose press brings the windows back.
private final class MarbleButton: NSAccessibilityElement {
    private let index: Int
    private let world: MarbleWorld
    private weak var view: NSView?
    private let press: () -> Void
    private let showMenu: () -> NSMenu

    init(index: Int, noun: String, world: MarbleWorld, view: NSView, press: @escaping () -> Void, showMenu: @escaping () -> NSMenu) {
        self.index = index
        self.world = world
        self.view = view
        self.press = press
        self.showMenu = showMenu
        super.init()
        setAccessibilityRole(.button)
        setAccessibilityLabel("\(world.titles[index]) \(noun)")
        setAccessibilityHelp("Brings the windows back")
        setAccessibilityParent(view)
    }

    override func accessibilityFrame() -> NSRect {
        guard let view, let window = view.window else { return .zero }
        return window.convertToScreen(view.convert(world.frame(of: index), to: nil))
    }

    override func accessibilityPerformPress() -> Bool {
        press()
        return true
    }

    override func accessibilityPerformShowMenu() -> Bool {
        let frame = accessibilityFrame()
        return showMenu().popUp(positioning: nil, at: CGPoint(x: frame.midX, y: frame.midY), in: nil)
    }
}
