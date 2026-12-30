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

    private let importer = PlexampSkinImporter()
    private let skinView = PlexampSkinMainView()
    let skinLoad = SkinLoadTask()
    private(set) var loadedSkinURL: URL?
    /// The player's docking frame before the move or resize under way, which a resize carries docked windows from.
    private var lastDockingFrame: NSRect?
    /// The size the window had before a portrait-only skin made it tall, and the tall one it was given: the next skin
    /// with a landscape gets the first back, unless the user has sized the window since.
    private var madeTall: (from: NSSize, to: NSSize)?
    private(set) var surfaceStyle = unskinnedSurfaceStyle
    private let settingsStore = PlexampSkinSettingsStore()
    static let unskinnedSurfaceStyle = PlexampSkinPalette.neutral

    init() {
        PlexampSkinHost.registerDefaults()
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: Self.defaultSize),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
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
        window.contentView = skinView
        skinView.uiScale = WindowManager.shared.playerScale
        skinView.onKept = { [settingsStore] skin, values in settingsStore.set(values, skin: skin) }
        skinView.onMenu = { [weak self] point in self?.showMenu(at: point) }
        reloadSelectedSkin()
    }

    required init?(coder: NSCoder) { nil }

    // MARK: - Choosing a skin (`SkinFileMainWindow`)

    var skinSelection: SkinSelection { importer.selection }
    func selectedSkinURL() throws -> URL? { try importer.selectedSkinURL() }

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
                     failed: { error in
                         let alert = NSAlert()
                         alert.messageText = "“\(url.lastPathComponent)” could not be loaded."
                         alert.informativeText = "\(error)"
                         alert.runModal()
                     })
    }

    // MARK: - Presenting

    /// With nil the default skin stands in; a skin that failed is logged, never shown as an error.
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
        let style = presented?.style ?? Self.unskinnedSurfaceStyle
        if style != surfaceStyle {
            surfaceStyle = style
            NotificationCenter.default.post(name: .hostedSurfaceStyleDidChange, object: nil)
        }
        if let skin = presented?.skin {
            // The same skin again reads what the old one's last frame and clicks leave in the store.
            skinView.settle()
            settingsStore.apply(to: skin)
        }
        skinView.skin = presented?.skin
        if isAnother, let skin = presented?.skin { fitWindow(toPortraitOnly: skin.isPortraitOnly) }
    }

    /// Makes a wide window tall for a portrait-only skin, whose foot a wide one cuts off, and back for the next skin.
    private func fitWindow(toPortraitOnly portraitOnly: Bool) {
        guard let window, !window.styleMask.contains(.fullScreen) else { return }
        let screen = window.screen?.visibleFrame ?? NSRect(origin: .zero, size: Self.tallSize)
        if portraitOnly {
            guard let tall = Self.tallFrame(for: window.frame, on: screen) else { return }
            let from = window.frame.size
            window.setFrame(tall, display: true)
            madeTall = (from, window.frame.size)
        } else if let made = madeTall {
            madeTall = nil
            guard window.frame.size == made.to else { return }
            window.setFrame(Self.frame(of: made.from, atTopLeftOf: window.frame, on: screen), display: true)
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
        guard frame != .zero, let window else { return }
        window.setFrame(clampRestoredFrame(frame), display: true)
    }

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
    func prepareForTermination() { skinView.settle() }

    func prepareForUITeardown() {
        skinLoad.cancel()
        skinView.settle()
    }

    // MARK: - Window delegate

    func windowDidMove(_ notification: Notification) {
        guard let window else { return }
        WindowManager.shared.applySnappedPosition(window, to: WindowManager.shared.windowWillMove(window, to: window.frame.origin))
        lastDockingFrame = WindowManager.shared.dockingFrame(of: window)
    }

    /// The user sizes the player: the windows docked to its bottom and right edges follow them, as
    /// they follow an AIMP deck that grows (`WindowManager.carryWindowsDocked`).
    func windowDidResize(_ notification: Notification) {
        guard let window else { return }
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
