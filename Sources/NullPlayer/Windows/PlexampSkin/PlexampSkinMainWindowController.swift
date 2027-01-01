import AppKit
import UniformTypeIdentifiers

/// The Plexamp-mode main window: one resizable window the skin fills, under a transparent title bar whose
/// traffic lights sit over the skin's top left, as Plexamp desktop's window has them; laid out for its size
/// (`skins.md` § `scale`, `landscape`). Loads the selected skin off the main thread and shows it
/// through `PlexampSkinMainView`; with none selected, or one that fails to load, it shows
/// `PlexampSkinDefault`, the family's own fallback. The user sizes the window; a skin switch keeps it, but for a skin
/// laid out only for a tall window (`PlexampSkin.isPortraitOnly`), which a wide one is made tall for.
final class PlexampSkinMainWindowController: NSWindowController, MainWindowProviding, NSWindowDelegate {
    /// Plexamp desktop's Desktop window, the state it opens in (measured: 960×640). A narrower or
    /// taller window steps the skin through its other states (portrait, the queue below, compact).
    static let defaultSize = NSSize(width: 960, height: 640)
    static let minimumSize = NSSize(width: 240, height: 240)
    /// A phone's shape, what a portrait-only skin is made for (skins.md § `/debug/window/size`).
    static let tallSize = NSSize(width: 402, height: 874)

    private static let boxedStyle: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]

    private let importer = PlexampSkinImporter()
    private let skinView = PlexampSkinMainView()
    private lazy var content = PlexampWindowContent(skinView)
    let skinLoad = SkinLoadTask()
    private let isLaunching: () -> Bool
    /// The latest load began while the app launched: the window's own, or the restore's after it.
    private var isLaunchLoad = false
    /// A load failure the user has not been told of yet (`tell(of:)`).
    private(set) var untold: (name: String, error: Error)?
    private(set) var loadedSkinURL: URL?
    /// The player's docking frame before the move or resize under way, which a resize carries docked windows from.
    private var lastDockingFrame: NSRect?
    private let glide = PlexampDockGlide()
    /// The size the window had before a portrait-only skin made it tall, and the tall one it was given: the next skin
    /// with a landscape gets the first back, unless the user has sized the window since.
    private var madeTall: (from: NSSize, to: NSSize)?
    private(set) var surfaceStyle = unskinnedSurfaceStyle
    /// The window is being changed round a player that stays where it is: not moved or resized by the user.
    private var isReshaping = false
    private let settingsStore = PlexampSkinSettingsStore()
    /// The windows' colours being worked out for the cover shown.
    private var coverStyleTask: Task<Void, Never>?
    private var keptTask: Task<Void, Never>?
    static let unskinnedSurfaceStyle = PlexampSkinPalette.neutral

    init(isLaunching: @escaping () -> Bool = { false }) {
        self.isLaunching = isLaunching
        PlexampSkinHost.registerDefaults()
        // One that takes keys without a title bar too, as a shape leaves it (`wearShape`).
        let window = PlexampSkinWindow(contentRect: NSRect(origin: .zero, size: Self.defaultSize), styleMask: Self.boxedStyle,
                                             backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.backgroundColor = .black
        window.isOpaque = true
        window.isMovableByWindowBackground = false
        window.minSize = Self.minimumSize
        window.title = "NullPlayer — Plexamp"
        window.setAccessibilityIdentifier("PlexampSkinMainWindow")
        window.center()
        super.init(window: window)
        window.delegate = self
        window.contentView = content
        skinView.uiScale = WindowManager.shared.playerScale
        skinView.onKept = { [weak self, settingsStore] skin, values, byUser in
            settingsStore.set(values, skin: skin)
            self?.keptChanged(byUser: byUser)
        }
        skinView.host.onCover = { [weak self] in self?.matchWindowsToCover() }
        skinView.changeRoom = { [weak self] in self?.changeRoom($0) }
        skinView.onEdges = { [weak self] in self?.edgesDidMove() }
        skinView.onResize = { [weak self] frame in
            // What is docked to its edges follows once it is let go (`onEdges`).
            self?.reshaping { self?.setPlayerFrame(frame) }
        }
        skinView.onTrim = { [weak self] in self?.trimWindow($0) }
        skinView.onMenu = { [weak self] point in self?.showMenu(at: point) }
        reloadSelectedSkin()
    }

    required init?(coder: NSCoder) { nil }

    // MARK: - Choosing a skin (`SkinFileMainWindow`)

    var skinSelection: SkinSelection { importer.selection }
    /// Asked once as each load begins (`reloadSelectedSkin`).
    func selectedSkinURL() throws -> URL? {
        isLaunchLoad = isLaunching()
        return try importer.selectedSkinURL()
    }

    /// Loads the skin and reads its window style from a frame of it, both off the main thread.
    static func loadSkin(at url: URL) async throws -> PlexampPresentedSkin {
        try await Task.detached(priority: .userInitiated) { PlexampPresentedSkin(skin: try PlexampSkin(url: url)) }.value
    }

    func importFromPanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.allowedContentTypes = [UTType(filenameExtension: "plexampskin") ?? .data, .json]
        panel.message = "Select a Plexamp skin (.plexampskin or skin.json)"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        importSkin(from: url)
    }

    func importSkin(from url: URL) {
        skinLoad.run({ [importer] in try await importer.importSkin(from: url) },
                     done: { [weak self] _ in self?.reloadSelectedSkin(switching: true) },
                     failed: { Self.loadAlert(url.lastPathComponent, $0).runModal() })
    }

    private static func loadAlert(_ name: String, _ error: Error) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = "“\(name)” could not be loaded."
        alert.informativeText = "\(error)"
        return alert
    }

    // MARK: - Presenting

    /// With nil the default skin stands in. A skin that failed is logged, and the user told why unless it was the one worn at launch.
    func present(_ shown: (skin: PlexampPresentedSkin, url: URL)?, error: Error?) {
        if let shown { NSLog("PlexampSkin: loaded '%@'", shown.url.lastPathComponent) }
        if let shown, !shown.skin.problems.isEmpty {
            NSLog("PlexampSkin: '%@' has problems: %@", shown.url.lastPathComponent, shown.skin.problems.joined(separator: "; "))
        }
        if let error { NSLog("PlexampSkin: %@", "\(error)") }
        // A theme change presents the same skin again: the window is the user's by then.
        let isAnother = loadedSkinURL != shown?.url
        loadedSkinURL = shown?.url
        let presented = shown?.skin ?? (try? PlexampSkinDefault.skin()).map(PlexampPresentedSkin.init)
        if let skin = presented?.skin {
            // The same skin again reads what the old one's last frame and clicks leave in the store.
            skinView.settle()
            settingsStore.apply(to: skin)
        }
        skinView.skin = presented?.skin
        if let presented, skinView.host.shownCover == nil {
            coverStyleTask?.cancel()
            wear(presented.style)
        } else {
            // The last skin's colours stay for the moment these take, not a third set between.
            matchWindowsToCover()
        }
        wearShape()
        if isAnother, let skin = presented?.skin { fitWindow(toPortraitOnly: skin.isPortraitOnly) }
        if let error { tell(of: error) } else { untold = nil }
    }

    /// One sheet at a time, and the latest failure waits for its turn: Skin Per Song can pick skin after skin that fails.
    private func tell(of error: Error) {
        guard !isLaunchLoad else { return }
        untold = (skinSelection.name ?? "The skin", error)
        showUntold()
    }

    private func showUntold() {
        guard let window, window.isVisible, window.attachedSheet == nil, let told = untold else { return }
        untold = nil
        Self.loadAlert(told.name, told.error).beginSheetModal(for: window) { [weak self] _ in
            // The sheet is still attached as this is called.
            DispatchQueue.main.async { self?.showUntold() }
        }
    }

    private func wear(_ style: SkinnedSurfaceStyle) {
        guard style != surfaceStyle else { return }
        surfaceStyle = style
        NotificationCenter.default.post(name: .hostedSurfaceStyleDidChange, object: nil)
    }

    /// A kept value may have changed its colours. The user's change is matched at once; the program's waits until its values
    /// have settled, since a skin can move one it keeps with every frame, which must not start the work again each time.
    private func keptChanged(byUser: Bool) {
        keptTask?.cancel()
        if byUser { return matchWindowsToCover() }
        keptTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            if !Task.isCancelled { self?.matchWindowsToCover() }
        }
    }

    /// Gives NullPlayer's other windows the colours the skin takes from the cover shown, and from its settings.
    private func matchWindowsToCover() {
        coverStyleTask?.cancel()
        guard let package = skinView.skin?.package else { return wear(Self.unskinnedSurfaceStyle) }
        let cover = skinView.host.shownCover, settings = settingsStore
        coverStyleTask = Task.detached(priority: .utility) { [weak self] in
            let style = PlexampSkinPalette.windowStyle(for: package, settings: settings, cover: cover)
            await MainActor.run {
                // Cancelled: a newer cover or skin has taken this one's place.
                if !Task.isCancelled { self?.wear(style) }
            }
        }
    }

    /// Makes a wide window tall for a portrait-only skin, whose foot a wide one cuts off, and back for the next skin.
    private func fitWindow(toPortraitOnly portraitOnly: Bool) {
        guard let window, !window.styleMask.contains(.fullScreen) else { return }
        let screen = window.screen?.visibleFrame ?? NSRect(origin: .zero, size: Self.tallSize)
        if portraitOnly {
            guard let tall = Self.tallFrame(for: playerFrame, on: screen) else { return }
            let from = playerFrame.size
            playerFrame = tall
            madeTall = (from, playerFrame.size)
        } else if let made = madeTall {
            madeTall = nil
            guard playerFrame.size == made.to else { return }
            playerFrame = Self.frame(of: made.from, atTopLeftOf: playerFrame, on: screen)
        }
    }

    /// The frame a portrait-only skin needs in place of `frame`, or nil when that is already tall enough.
    static func tallFrame(for frame: NSRect, on screen: NSRect) -> NSRect? {
        // Measured on the two such skins (Groen Scherm, Retro TV): from 1.6 times as tall as wide all of them shows.
        guard frame.height < frame.width * 1.6 else { return nil }
        let height = min(tallSize.height, screen.height)
        return Self.frame(of: NSSize(width: (height * tallSize.width / tallSize.height).rounded(), height: height), atTopLeftOf: frame, on: screen)
    }

    /// `size` where `frame` has its top left corner, moved up or left as far as `screen` needs.
    private static func frame(of size: NSSize, atTopLeftOf frame: NSRect, on screen: NSRect) -> NSRect {
        NSRect(x: max(screen.minX, min(frame.minX, screen.maxX - size.width)),
               y: max(screen.minY, min(frame.maxY - size.height, screen.maxY - size.height)), width: size.width, height: size.height)
    }

    // MARK: - Shape

    /// The player's part of the window: all of it in Boxed, less the room round it in a shape.
    private var playerFrame: NSRect {
        get { DockingGeometry.dockingFrame(window?.frame ?? .zero, insets: skinView.windowRoom) }
        set { window?.setFrame(DockingGeometry.windowFrame(forDockingFrame: newValue, insets: skinView.windowRoom), display: true) }
    }

    var wornSkinName: String? { skinView.skin?.name }

    /// The worn skin's shape; nil with no skin.
    var chosenShape: PlexampSkinShape? { skinView.skin.map { PlexampSkinShape.chosen(for: $0.name) } }

    func chooseShape(_ shape: PlexampSkinShape) {
        guard let window, let skin = skinView.skin else { return }
        // Boxed again, where the shared shape doesn't suit the skin, is no choice: it would box every other.
        if shape != chosenShape { shape.choose(for: skin.name) }
        // A full-screen player is Boxed: it takes its shape as it leaves (`windowDidExitFullScreen`).
        if shape != .boxed, window.styleMask.contains(.fullScreen) { window.toggleFullScreen(nil) } else { wearShape() }
    }

    var shapeTurnTitle: String? { skinView.motion?.turnTitle }
    func turnShape() { _ = skinView.turnShape() }
    var isScattered: Bool { skinView.motion is PlexampScatter }
    func resetScatter() { skinView.resetScatter() }
    var scattersUnboxed: Bool? { skinView.scattersUnboxed }
    func toggleScatterUnboxed() { skinView.toggleScatterUnboxed() }

    /// Makes the window what the worn skin's shape needs, round a player that keeps its place and size.
    private func wearShape() {
        guard let window, !window.styleMask.contains(.fullScreen) else { return }
        let shape = chosenShape ?? .boxed
        guard shape != skinView.shape else { return }
        let player = playerFrame, isBoxed = shape == .boxed
        reshaping {
            lastDockingFrame = WindowManager.shared.dockingFrame(of: window)
            content.trim = NSEdgeInsets()
            skinView.shape = shape
            // Borderless, as macOS gives every click on a titled window to it, its clear parts too.
            window.styleMask = isBoxed ? Self.boxedStyle : [.borderless, .miniaturizable]
            window.isOpaque = isBoxed
            window.backgroundColor = isBoxed ? .black : .clear
            window.hasShadow = isBoxed
            setPlayerFrame(player)
            window.makeFirstResponder(skinView)
        }
        // A shape's edges are known once it is drawn and still (`onEdges`).
        if isBoxed { edgesDidMove() }
        skinView.drawFrame(waiting: true)
    }

    /// The player's seen edges are elsewhere in a window that stayed: what is docked to them goes along.
    private func edgesDidMove() {
        guard let window else { return }
        glide.finish()
        let manager = WindowManager.shared, now = manager.dockingFrame(of: window)
        if let lastDockingFrame, lastDockingFrame != now {
            glide.start(manager.movesOfWindowsDockedAllRound(window, fromDockingFrame: lastDockingFrame)) {
                manager.relinkDockedChildWindows()
                manager.postLayoutChangeNotification()
            }
        }
        lastDockingFrame = now
    }

    /// Puts the player at `frame` with the room its shape needs now.
    private func setPlayerFrame(_ frame: NSRect) {
        let room = skinView.windowRoom
        window?.minSize = NSSize(width: Self.minimumSize.width + room.left + room.right, height: Self.minimumSize.height + room.top + room.bottom)
        // AppKit moves a docked child window with its parent's origin, which a change of room moves: each goes back where it was.
        // The shadow finds its own place.
        let docked = window?.childWindows?.filter { !($0 is SkinShadowWindow) }.map { ($0, $0.frame) } ?? []
        let manager = WindowManager.shared, wasSnapping = manager.isSnappingWindow
        // Moved there and back, one would snap to an edge it passes.
        manager.isSnappingWindow = true
        defer { manager.isSnappingWindow = wasSnapping }
        playerFrame = frame
        for (child, at) in docked where child.frame != at { child.setFrame(at, display: true) }
    }

    /// A change of the window's shape or room, which is not the user moving or sizing it: `windowDidMove` and `windowDidResize` leave it be.
    private func reshaping(_ change: () -> Void) {
        isReshaping = true
        defer { isReshaping = false }
        change()
    }

    private func changeRoom(_ change: () -> Bool) {
        let player = playerFrame
        guard change() else { return }
        reshaping { setPlayerFrame(player) }
    }

    /// Takes `trim` off the window's sides, off the player's view too where that is more than its room, round a player that stays.
    private func trimWindow(_ trim: NSEdgeInsets) {
        guard let window, !NSEdgeInsetsEqual(trim, content.trim) else { return }
        let player = playerFrame
        reshaping {
            content.trim = trim
            // The shadow is still the whole view's, and stays as it is.
            let view = skinView.bounds.size
            skinView.shapeShadow.outlineBounds = NSEdgeInsetsEqual(trim, NSEdgeInsets()) ? nil : NSRect(x: -trim.left, y: -trim.bottom, width: view.width, height: view.height)
            setPlayerFrame(player)
            content.placePlayer()
        }
        lastDockingFrame = WindowManager.shared.dockingFrame(of: window)
    }

    func windowDidExitFullScreen(_ notification: Notification) { wearShape() }

    /// A failure that waited while the window was hidden is told once it is shown.
    func windowDidBecomeKey(_ notification: Notification) { showUntold() }

    // MARK: - Skin settings (skins.md § `settings`)

    /// The worn skin's settings, for Skins › Plexamp › Skin Settings.
    var skinSettings: [PlexampSkinSetting] { skinView.skin?.settings ?? [] }

    /// Each setting's value as the skin reads it now.
    var skinSettingValues: [String: Double] {
        skinView.shown?.settings ?? [:]
    }

    func setSkinSetting(_ key: String, to value: Double) {
        guard let skin = skinView.skin else { return }
        skinView.change { $0.machine[key] = .float(value) }
        skinView.drawFrame()
        settingsStore.set([key: value], skin: skin.name)
        matchWindowsToCover()
    }

    /// Reset to Defaults: every setting back to the skin's own default, the kept choices forgotten.
    func resetSkinSettings() {
        guard let skin = skinView.skin else { return }
        settingsStore.reset(skin.settings, skin: skin.name)
        skinView.change { stage in
            for s in stage.skin.settings {
                stage.machine[s.key] = .float(s.initial)
                stage.machine.forget(s.key)
            }
        }
        skinView.drawFrame()
        matchWindowsToCover()
    }

    // MARK: - The window's controls

    /// The red traffic light puts the player in the Dock; a skin's `close` key opens or closes the library (`PlexampSkinHost`).
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        sender.miniaturize(nil)
        return false
    }

    // MARK: - Sizing

    /// The user sizes the window; UI Size zooms the skin inside it, as Plexamp desktop's Font Size does.
    func applyUIScale(_ scale: CGFloat) { skinView.uiScale = scale }

    func mainWindowSize(atScale scale: CGFloat) -> NSSize? { window?.frame.size ?? Self.defaultSize }

    func restoreFrame(_ frame: NSRect) {
        guard frame != .zero else { return }
        playerFrame = clampRestoredFrame(frame)
    }

    /// The player's, whatever its shape: the next launch may load the skin, and its shape, after the frame.
    var frameForPersistence: NSRect? { playerFrame }

    func clampRestoredFrame(_ frame: NSRect) -> NSRect {
        NSRect(origin: frame.origin, size: NSSize(width: max(frame.width, Self.minimumSize.width),
                                                 height: max(frame.height, Self.minimumSize.height)))
    }

    // MARK: - The player's menu

    private func showMenu(at point: NSPoint) {
        let menu = ContextMenuBuilder.buildMenu(includeOutputDevices: false, includeRepeatShuffle: false)
        // Here too: an empty queue has no row to right-click.
        PlaylistMenuBuilder.offerFirst(SourcePlaylistMenu.shared.item(), in: menu)
        menu.popUp(positioning: nil, at: point, in: skinView)
    }

    // MARK: - MainWindowProviding

    func updateTrackInfo(_ track: Track?) {}
    func updateVideoTrackInfo(title: String, artworkTrack: Track?) {}
    func clearVideoTrackInfo() {}
    func updateTime(current: TimeInterval, duration: TimeInterval) {}
    func updatePlaybackState() {}
    func updateSpectrum(_ levels: [Float]) { skinView.updateSpectrum(levels) }
    func skinDidChange() {}
    func windowVisibilityDidChange() {}

    /// Both settle: a key pressed while a frame is being drawn is kept only once the frame is in.
    func prepareForTermination() {
        skinView.settle()
        skinView.keepShapeSide()
    }

    func prepareForUITeardown() {
        skinLoad.cancel()
        skinView.settle()
    }

    // MARK: - Window delegate

    func windowDidMove(_ notification: Notification) {
        guard let window, !isReshaping else { return }
        glide.finish()
        WindowManager.shared.applySnappedPosition(window, to: WindowManager.shared.windowWillMove(window, to: window.frame.origin))
        lastDockingFrame = WindowManager.shared.dockingFrame(of: window)
        // The screen's edge may be a different one now: the shape's controls are kept on the screen where they are placed.
        // `onlyIfMoved`: a window moved on a drag is not re-scanned for the strip's place unless that place has changed.
        skinView.placeShapeControls(onlyIfMoved: true)
    }

    /// The user sizes the player: the windows docked to its bottom and right edges follow them, as
    /// they follow an AIMP deck that grows (`WindowManager.carryWindowsDocked`).
    func windowDidResize(_ notification: Notification) {
        guard let window, !isReshaping else { return }
        glide.finish()
        let now = WindowManager.shared.dockingFrame(of: window)
        if let lastDockingFrame, lastDockingFrame != now {
            WindowManager.shared.carryWindowsDocked(window, fromDockingFrame: lastDockingFrame)
        }
        lastDockingFrame = now
    }
}

extension PlexampSkinMainWindowController: SkinFileMainWindow {}

extension PlexampSkinMainWindowController {
    static let mode = PlayerUIMode.plexamp
    static let feature = AppFeature.plexampSkinMode
    static func importer() -> PlexampSkinImporter { PlexampSkinImporter() }
}

/// Kept under the menu bar by the player, not by the clear room a shape has round it.
private final class PlexampSkinWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    /// The player of a window in a shape; nil for Boxed.
    private var shapedPlayer: PlexampSkinMainView? {
        guard let view = (contentView as? PlexampWindowContent)?.player, view.shape != .boxed else { return nil }
        return view
    }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        guard let view = shapedPlayer else { return super.constrainFrameRect(frameRect, to: screen) }
        let player = DockingGeometry.dockingFrame(frameRect, insets: view.dockingInsets)
        return frameRect.offsetBy(dx: 0, dy: min(0, super.constrainFrameRect(player, to: screen).maxY - player.maxY))
    }

    /// AppKit's own drag stops the window's top at the menu bar, and with it a shape's player as far below as its clear room
    /// is deep. A shaped window follows the pointer itself; `windowWillMove` keeps the player, not its room, on the screen.
    override func performDrag(with event: NSEvent) {
        guard shapedPlayer != nil else { return super.performDrag(with: event) }
        // Where it was pressed: the pointer may be on its way since.
        let pointer = convertPoint(toScreen: event.locationInWindow), origin = frame.origin, manager = WindowManager.shared
        while let next = nextEvent(matching: [.leftMouseDragged, .leftMouseUp]), next.type == .leftMouseDragged {
            let now = NSEvent.mouseLocation
            manager.applySnappedPosition(self, to: manager.windowWillMove(self, to: NSPoint(x: origin.x + now.x - pointer.x, y: origin.y + now.y - pointer.y)))
        }
        // The release went to this loop, not to the manager's monitor.
        manager.windowDidFinishDragging(self)
    }
}
