import AppKit
import UniformTypeIdentifiers

/// The Plexamp-mode main window: one resizable window the skin fills, under a transparent title bar whose
/// traffic lights sit over the skin's top left, as Plexamp desktop's window has them; laid out for its size
/// (`skins.md` § `scale`, `landscape`). Loads the selected skin off the main thread and shows it
/// through `PlexampSkinMainView`; with none selected, or one that fails to load, it shows
/// `PlexampSkinDefault`, the family's own fallback. The user sizes the window; a skin switch keeps it.
final class PlexampSkinMainWindowController: NSWindowController, MainWindowProviding, NSWindowDelegate {
    /// Plexamp desktop's Desktop window, the state it opens in (measured: 960×640). A narrower or
    /// taller window steps the skin through its other states (portrait, the queue below, compact).
    static let defaultSize = NSSize(width: 960, height: 640)
    static let minimumSize = NSSize(width: 240, height: 240)

    private let importer = PlexampSkinImporter()
    private let skinView = PlexampSkinMainView()
    let skinLoad = SkinLoadTask()
    private(set) var loadedSkinURL: URL?
    /// The player's docking frame before the move or resize under way, which a resize carries docked windows from.
    private var lastDockingFrame: NSRect?
    private(set) var surfaceStyle = unskinnedSurfaceStyle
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
        if let error { NSLog("PlexampSkin: %@", "\(error)") }
        loadedSkinURL = shown?.url
        let presented = shown?.skin ?? (try? PlexampSkinDefault.skin()).map(PlexampPresentedSkin.init)
        let style = presented?.style ?? Self.unskinnedSurfaceStyle
        if style != surfaceStyle {
            surfaceStyle = style
            NotificationCenter.default.post(name: .hostedSurfaceStyleDidChange, object: nil)
        }
        if let skin = presented?.skin {
            settingsStore.apply(to: skin.machine, skin: skin.name, settings: PlexampSkinSetting.parse(skin.json["settings"]))
        }
        skinView.skin = presented?.skin
    }

    // MARK: - Skin settings (skins.md § `settings`)

    private let settingsStore = PlexampSkinSettingsStore()

    /// The worn skin's settings, for Skins › Plexamp › Skin Settings.
    var skinSettings: [PlexampSkinSetting] { skinView.skin.map { PlexampSkinSetting.parse($0.json["settings"]) } ?? [] }

    /// Each setting's value as the skin reads it now.
    var skinSettingValues: [String: Double] {
        guard let skin = skinView.skin else { return [:] }
        return Dictionary(uniqueKeysWithValues: skinSettings.map { ($0.key, skin.machine[$0.key].number) })
    }

    func setSkinSetting(_ key: String, to value: Double) {
        guard let skin = skinView.skin else { return }
        skin.machine[key] = .float(value)
        settingsStore.set(value, for: key, skin: skin.name)
    }

    /// Reset to Defaults: every setting back to the skin's own default, the kept choices forgotten.
    func resetSkinSettings() {
        guard let skin = skinView.skin else { return }
        settingsStore.reset(skin: skin.name)
        for s in skinSettings { skin.machine[s.key] = .float(s.initial) }
    }

    // MARK: - The window's controls

    /// The red traffic light does what a skin's `close` key does (`PlexampSkinHost`): the player goes to the Dock.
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
        window.setFrame(NSRect(origin: frame.origin, size: NSSize(width: max(frame.width, Self.minimumSize.width),
                                                                    height: max(frame.height, Self.minimumSize.height))), display: true)
    }

    func clampRestoredFrame(_ frame: NSRect) -> NSRect {
        NSRect(origin: frame.origin, size: NSSize(width: max(frame.width, Self.minimumSize.width),
                                                 height: max(frame.height, Self.minimumSize.height)))
    }

    // MARK: - The player's menu

    private func showMenu(at point: NSPoint) {
        let menu = ContextMenuBuilder.buildMenu(includeOutputDevices: false, includeRepeatShuffle: false)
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

    func prepareForUITeardown() {
        skinLoad.cancel()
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

/// A skin with a `below` tree draws its own play queue, so NullPlayer's playlist toggle shows it:
/// scrolled up into under the player, or already on screen in its column beside it (skins.md § `below`).
/// A skin without one, or whose `queueAt` is `app` or `none`, leaves the playlist NullPlayer's.
extension PlexampSkinMainWindowController: SkinSurfaceRouter {
    func drawsSurface(_ surface: SkinSurface) -> Bool { surface == .playlist && skinView.stage?.hasQueue == true }

    func isShowingSurface(_ surface: SkinSurface) -> Bool { surface == .playlist && skinView.isQueueShowing }

    /// Beside the player the column is always there: nothing for a toggle to put away.
    func toggleClosesSurface(_ surface: SkinSurface) -> Bool { skinView.stage?.columnRect == nil }

    func revealSurface(_ surface: SkinSurface, toggle: Bool, restoredFrame: NSRect?) {
        guard surface == .playlist, toggle || !skinView.isQueueShowing else { return }
        skinView.toggleQueue()
    }
}

extension PlexampSkinMainWindowController {
    static let mode = PlayerUIMode.plexamp
    static let feature = AppFeature.plexampSkinMode
    static func importer() -> PlexampSkinImporter { PlexampSkinImporter() }
}
