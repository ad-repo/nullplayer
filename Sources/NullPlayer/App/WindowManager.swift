import AppKit
import NullPlayerCore

// MARK: - Notifications

extension Notification.Name {
    static let timeDisplayModeDidChange = Notification.Name("timeDisplayModeDidChange")
    static let timeDisplaySettingsDidChange = Notification.Name("timeDisplaySettingsDidChange")
    static let doubleSizeDidChange = Notification.Name("doubleSizeDidChange")
    /// The SRS (WOW) effect was changed from Playback ▸ Effects ▸ SRS. Posted for a window that shows
    /// its levels (an AIMP skin's True Bass and Enhancer knobs); nothing else observes it.
    static let srsSettingsDidChange = Notification.Name("srsSettingsDidChange")
    /// A Classic skin was applied and every window told to redraw with it (an Original skin posts
    /// `ModernSkinEngine.skinDidChangeNotification`).
    static let classicSkinDidChange = Notification.Name("classicSkinDidChange")
    static let windowLayoutDidChange = Notification.Name("windowLayoutDidChange")
    static let connectedWindowHighlightDidChange = Notification.Name("connectedWindowHighlightDidChange")
    static let windowDragDidBegin = Notification.Name("windowDragDidBegin")
    static let windowDragDidEnd = Notification.Name("windowDragDidEnd")
    /// Hosted appearance or geometry changed: palette/theme, WMP presentation, completed frame
    /// size, resolved donor insets, or donor fallback. Posted on the main thread without a per-window
    /// payload. Hosted views re-read family-gated style/artwork, invalidate layout, and repaint;
    /// HostedWindowBorderLayout also observes it to update outer sizes/minima around interiors.
    /// This is not a repaint-only event or a guarantee that every requested frame is ready. An AIMP
    /// skin-identity change posts too, with or without a change of palette.
    static let hostedSurfaceStyleDidChange = Notification.Name("hostedSurfaceStyleDidChange")
}

#if DEBUG
extension WindowManager {
    var debugVideoPlayerWindowControllerForTesting: VideoPlayerWindowController? {
        videoPlayerWindowController
    }

    var debugTargetVideoCastDeviceForTesting: CastDevice? {
        targetVideoCastDevice
    }

    func debugSetVideoPlayerWindowControllerForTesting(_ controller: VideoPlayerWindowController?) {
        videoPlayerWindowController = controller
    }
}
#endif

// MARK: - Time Display Mode

enum TimeDisplayMode: String {
    case elapsed
    case remaining
}

enum TimeDisplayNumberSystem: String, CaseIterable {
    case decimal
    case arabicIndic
    case extendedArabicIndic
    case devanagari
    case bengali
    case thai
    case fullwidth
    case octal
    case hexadecimal

    static let modernDefault: TimeDisplayNumberSystem = .decimal

    var displayName: String {
        switch self {
        case .decimal:
            return "Decimal"
        case .arabicIndic:
            return "Arabic-Indic"
        case .extendedArabicIndic:
            return "Extended Arabic-Indic"
        case .devanagari:
            return "Devanagari"
        case .bengali:
            return "Bengali"
        case .thai:
            return "Thai"
        case .fullwidth:
            return "Fullwidth"
        case .octal:
            return "Octal"
        case .hexadecimal:
            return "Hexadecimal"
        }
    }
}

/// Determines how a window drag affects its connected group.
enum DragMode {
    case pending   // mouseDown received, drag not yet started
    case separate  // drag started before holdThreshold — window moves alone
    case group     // holdThreshold elapsed before drag — connected windows move together
}

private enum CompactModeState {
    case regular
    case entering
    case compactHidden
    case compactVisible
    case exiting
}

private enum AuxiliaryControllerStyle {
    case classic
    case nullPlayerModern
    /// A `.wmz` skin hosts NullPlayer's own windows, and they are drawn in chrome derived from that
    /// skin (`WMPSurfacePalette`) — never in another family's artwork. The window *controllers* are
    /// the shared NullPlayer-owned ones the `.classic` arm also builds, because the chrome comes from
    /// `hostedSurfaceStyle` rather than from the controller: in this mode those views draw no `.wsz`
    /// sprite and read no classic skin. Kept a separate case so a policy that has to differ (docking,
    /// default placement) has somewhere to say so, and so the compiler asks.
    case wmp
}

enum BrowserBackdropMode: Int, CaseIterable {
    case off = 0
    case art = 1
    case cava = 2
    case cavaAndArt = 3

    static let allCases: [BrowserBackdropMode] = [.off, .cava, .art, .cavaAndArt]
    static let defaultMode: BrowserBackdropMode = .cavaAndArt
    static let compactPreferenceKey = "compactBackdropMode"
    static let libraryPreferenceKey = "libraryBackdropMode"
    /// The classic view's library window (Classic, and the `.wal`, `.wmz` and Audion windows),
    /// kept apart from Original/Metal's. Art by default, as the classic browser always was.
    static let classicLibraryPreferenceKey = "ClassicLibraryBackdropMode"
    static let classicDefaultMode: BrowserBackdropMode = .art
    static let legacyArtworkPreferenceKey = "showBrowserArtworkBackground"
    static let preferenceKeys = [compactPreferenceKey, libraryPreferenceKey, classicLibraryPreferenceKey]

    /// Carry the legacy artwork toggle into each window's own choice: Original/Metal adopt Cava and
    /// keep the art choice; the classic view keeps exactly the art choice. Existing window-specific
    /// selections always win, and an installation with no legacy choice resolves through the
    /// registered defaults.
    static func migrateLegacyArtworkPreference(
        in defaults: UserDefaults,
        persistentDomainName: String
    ) {
        let persistedPreferences = defaults.persistentDomain(forName: persistentDomainName) ?? [:]
        guard persistedPreferences[legacyArtworkPreferenceKey] != nil else { return }
        let showsArt = defaults.bool(forKey: legacyArtworkPreferenceKey)
        let migratedModes: [String: BrowserBackdropMode] = [
            compactPreferenceKey: showsArt ? .cavaAndArt : .cava,
            libraryPreferenceKey: showsArt ? .cavaAndArt : .cava,
            classicLibraryPreferenceKey: showsArt ? .art : .off,
        ]
        for (preferenceKey, mode) in migratedModes where persistedPreferences[preferenceKey] == nil {
            defaults.set(mode.rawValue, forKey: preferenceKey)
        }
    }

    var showsCava: Bool {
        self == .cava || self == .cavaAndArt
    }

    var showsArt: Bool {
        self == .art || self == .cavaAndArt
    }

    var title: String {
        switch self {
        case .off: return "Off"
        case .art: return "Art"
        case .cava: return "Cava"
        case .cavaAndArt: return "Cava + Art"
        }
    }
}

private struct WindowSnapshot {
    var wasVisible: Bool
    var frame: NSRect
    /// Normal frame for position memory (Library only). Stores the full window frame.
    /// nil for windows with no special frame handling.
    var normalFrame: NSRect?
    /// Whether a window whose floating position must survive a UI-family switch was detached at
    /// capture time. Used to re-detach it after a UI Size re-apply force-docks it.
    var wasDetached: Bool = false
}

private struct CompactWindowSnapshot {
    var main: WindowSnapshot?
    var equalizer: WindowSnapshot?
    var playlist: WindowSnapshot?
    var centerStack: [WindowManager.CenterStackFeature: WindowSnapshot] = [:]
    var projectM: WindowSnapshot?
    var library: WindowSnapshot?
    var debug: WindowSnapshot?
    var additionalWindows: [NSWindow] = []
}

/// Joined edge intervals for seamless modern window border suppression.
/// Top/bottom ranges are in local X coordinates; left/right ranges are in local Y coordinates.
struct EdgeOcclusionSegments: Equatable {
    var top: [ClosedRange<CGFloat>] = []
    var bottom: [ClosedRange<CGFloat>] = []
    var left: [ClosedRange<CGFloat>] = []
    var right: [ClosedRange<CGFloat>] = []

    static let empty = EdgeOcclusionSegments()

    var isEmpty: Bool {
        top.isEmpty && bottom.isEmpty && left.isEmpty && right.isEmpty
    }
}

/// Manages all application windows and their interactions
/// Handles window docking, snapping, and coordinated movement
class WindowManager {
    
    // MARK: - Singleton
    
    static let shared = WindowManager()

    /// Grows NullPlayer's own windows around their interiors when a foreign skin lends them a frame
    /// (W207). Held for its lifetime; it drives itself off notifications.
    private(set) var hostedBorderLayout: HostedWindowBorderLayout?
    
    // MARK: - Properties
    
    /// The audio engine instance
    let audioEngine = AudioEngine()
    
    /// The currently loaded skin
    private(set) var currentSkin: Skin?
    
    /// Path to the currently loaded custom skin (nil if using a base skin)
    private(set) var currentSkinPath: String?
    
    
    // MARK: - User Preferences
    
    /// Time display mode (elapsed vs remaining)
    var timeDisplayMode: TimeDisplayMode = .elapsed {
        didSet {
            UserDefaults.standard.set(timeDisplayMode.rawValue, forKey: "timeDisplayMode")
            NotificationCenter.default.post(name: .timeDisplayModeDidChange, object: nil)
            NotificationCenter.default.post(name: .timeDisplaySettingsDidChange, object: nil)
        }
    }

    private var storedTimeDisplayNumberSystem: TimeDisplayNumberSystem = .modernDefault

    /// Numeral system for the modern time display. Falls back to decimal outside modern UI mode.
    var timeDisplayNumberSystem: TimeDisplayNumberSystem {
        get { isRunningModernUI ? storedTimeDisplayNumberSystem : .modernDefault }
        set {
            guard isRunningModernUI else { return }
            guard storedTimeDisplayNumberSystem != newValue else { return }
            storedTimeDisplayNumberSystem = newValue
            UserDefaults.standard.set(newValue.rawValue, forKey: "timeDisplayNumberSystem")
            NotificationCenter.default.post(name: .timeDisplaySettingsDidChange, object: nil)
        }
    }
    
    /// UI scale mode - not persisted here, restored by AppStateManager when Remember State is enabled.
    /// Setting it replaces a free scale (`freeUIScale`), even with the level already selected.
    var uiScaleLevel: UIScaleLevel = .p100 {
        didSet {
            // Any level set except through `setUIScaleLevelForSkin` is the user's (or the app's own),
            // and replaces whatever a skin asked for.
            skinUIScaleOverride = nil
            let replacedFreeScale = freeUIScale != nil
            freeUIScale = nil
            guard oldValue != uiScaleLevel || replacedFreeScale else { return }
            applyUIScaleLevelChangeIfNeeded()
        }
    }

    /// The level a `.wal` skin's `setScale` moved UI Size to, and the user's level it replaced (B238).
    /// Winamp's scale belongs to the layout, so it dies with the skin: Alpha Media Player X5 raises
    /// UI Size to 135% on load, and every skin loaded after it opened at 135%. Only
    /// `WinampModernMainWindowController` sets it, so with no `.wal` skin loaded it is always nil and
    /// `userUIScaleLevel` is `uiScaleLevel`.
    private var skinUIScaleOverride: (user: UIScaleLevel, skin: UIScaleLevel)?

    /// The level the user chose, under any skin override: what is persisted, and what a mode switch
    /// carries into the next mode.
    var userUIScaleLevel: UIScaleLevel { skinUIScaleOverride?.user ?? uiScaleLevel }

    func setUIScaleLevelForSkin(_ level: UIScaleLevel) {
        let user = userUIScaleLevel
        uiScaleLevel = level
        skinUIScaleOverride = (user: user, skin: level)
    }

    /// The skin that asked for its level is going away; UI Size goes back to the user's.
    func endSkinUIScaleLevel() {
        guard let override = skinUIScaleOverride else { return }
        uiScaleLevel = override.user
    }

    private var appliedUIScaleLevel: UIScaleLevel = .p100
    /// The free scale the windows are drawn at, over `appliedUIScaleLevel`; nil while they are drawn
    /// at that level, as they always are in a family that does not `drawsPixelArt`.
    private var appliedFreeUIScale: CGFloat?
    private var isApplyingUIScaleLevel = false
    /// What a free-scale drag scales the windows from, so that its steps do not add up rounding.
    private let unroundedWindowSizes = UnroundedWindowSizes()
    private var pendingUIScaleLevel: UIScaleLevel?
    /// A `.wal` UI Size change the player was hidden for (B244/B245): on its next show it re-fits, these
    /// windows take its width and the scene is re-tiled. Nil when nothing is owed.
    private var windowsAwaitingPlayerShow: [NSWindow]?

    /// Back-compat shim for callers that only need to know whether the UI is at a non-default size.
    var isDoubleSize: Bool {
        uiScaleLevel != .p100
    }

    /// The scale of the player, and of a skin's own windows: the UI Size level's, or the free scale
    /// dragged in its place.
    var playerScale: CGFloat {
        freeUIScale ?? uiScaleLevel.scaleFactor
    }

    /// The scale of NullPlayer's own windows beside the player: the player's, but never below 100% in a
    /// family that `shrinksSkinOnly`.
    var classicScaleMultiplier: CGFloat { uiMode.controllerFamily.nativeWindowScale(playerScale: playerScale) }

    /// The width of `player`, drawn at `scale`, for a window that matches it: below 100% in a family that
    /// `shrinksSkinOnly`, the width it has at 100%.
    private func matchingWidth(_ player: NSWindow, drawnAt scale: CGFloat) -> CGFloat {
        player.frame.width * (uiMode.controllerFamily.nativeWindowScale(playerScale: scale) / scale)
    }

    /// The UI Size level in force; nil while a free scale is (the menu shows "Custom" then).
    var selectedUIScaleLevel: UIScaleLevel? {
        freeUIScale == nil ? uiScaleLevel : nil
    }

    /// A scale between the UI Size levels, dragged with the classic main window's resize grip or an
    /// Audion face's (`FreeScaleDrag`). Nil while a UI Size level is in force; setting `uiScaleLevel`
    /// clears it, so a mode switch drops it. Only a family that `drawsPixelArt` has one.
    private(set) var freeUIScale: CGFloat?

    /// Scales every window to `scale`, clamped to the family's UI Size range, anchored at the main
    /// window's top-left, as a UI Size change does. `settle` also pulls windows back on screen, which
    /// a live drag leaves until the drag ends.
    func setFreeUIScale(_ scale: CGFloat, settle: Bool = false) {
        let family = uiMode.controllerFamily
        guard family.drawsPixelArt else { return }
        let range = UIScaleLevel.scaleRange(for: family)
        freeUIScale = min(max(scale, range.lowerBound), range.upperBound)
        applyUIScaleLevelChangeIfNeeded(settle: settle)
    }

    /// Scale factor for playlist-style title-bar controls on NullPlayer's own secondary windows,
    /// derived from the live main-window width so chrome stays in sync when the user resizes.
    ///
    /// **Except beside a foreign skin, where that derivation is meaningless.** The ratio assumes the
    /// main window is a *classic* player, 275 skin-pixels wide, so its width is the zoom the user
    /// chose. A `.wmz` or `.wal` main window is the skin's own canvas instead: Corona's drew our
    /// playlist title and rows at 3x, and Slimline XP's 1024-wide taskbar drew the fallback playlist
    /// at 3.7x and snapped it 1024 wide. UI Size there zooms the skin's window and nothing else, so
    /// these windows stay at the app's own scale.
    var playlistChromeScale: CGFloat {
        if !uiMode.controllerFamily.hostsForeignSkin,
           let mainWindow = mainWindowController?.window, mainWindow.frame.width > 0 {
            return mainWindow.frame.width / Skin.baseMainSize.width
        }
        return Skin.scaleFactor * classicScaleMultiplier
    }
    
    /// Always on top mode (floating window level)
    var isAlwaysOnTop: Bool = false {
        didSet {
            UserDefaults.standard.set(isAlwaysOnTop, forKey: "isAlwaysOnTop")
            NSLog("WindowManager: isAlwaysOnTop changed to %d, applying to windows", isAlwaysOnTop ? 1 : 0)
            applyAlwaysOnTop()
            mainWindowController?.setNeedsDisplay()  // the main window may draw this state
        }
    }

    /// Lock connected windows so dragging keeps connected groups together.
    var isWindowLayoutLocked: Bool = false {
        didSet {
            UserDefaults.standard.set(isWindowLayoutLocked, forKey: "isWindowLayoutLocked")
            NSLog("WindowManager: isWindowLayoutLocked changed to %d", isWindowLayoutLocked ? 1 : 0)
        }
    }
    
    /// Main player window controller (classic or modern, accessed via protocol)
    private(set) var mainWindowController: MainWindowProviding?

    private var storedUIMode = PlayerUIMode.stored()

    var uiMode: PlayerUIMode {
        get { storedUIMode }
        set {
            guard PlayerUIMode.allowsAssignment(newValue) else {
                NSLog("WindowManager: Ignoring %@ UI assignment because this edition is forced to %@",
                      newValue.displayName,
                      AppPersistence.forcedUIMode?.displayName ?? "its configured mode")
                return
            }
            storedUIMode = newValue
            newValue.persist()
            if !newValue.controllerFamily.drawsPixelArt { PixelArtSmoothing.releaseCopies() }
        }
    }

    /// Whether the **NullPlayer modern** controller family is active (`.modern`/`.metal`).
    ///
    /// Narrowly scoped on purpose: this is `false` for both `.classic` and `.winampModern`.
    /// The ~15 geometry / size-multiplier / modern-skin call sites that read this want
    /// "NullPlayer-modern geometry?", and `.winampModern` deliberately uses classic geometry in
    /// Phase 1. Controller-*factory* decisions that must distinguish all three families switch on
    /// `uiMode.controllerFamily` instead (see `showMainWindow`).
    var isModernUIEnabled: Bool {
        get { uiMode.controllerFamily == .nullPlayerModern }
        set { uiMode = newValue ? .modern : .classic }
    }

    /// Runtime UI mode inferred from the active main window controller.
    /// Falls back to the persisted preference before controllers exist.
    var isRunningModernUI: Bool { runningControllerFamily == .nullPlayerModern }

    /// The family of the running main window controller, or the persisted mode before one exists.
    /// `isRunningModernUI` / `isRunningWMPUI` are derived from it, so a new family is a compile error
    /// here rather than a silent fall-through.
    var runningControllerFamily: PlayerUIControllerFamily {
        switch mainWindowController {
        case is WinampModernMainWindowController: return .winampModern
        case is CubeWindowController: return .cube
        case is WMPMainWindowController: return .wmp
        case is AudionFaceMainWindowController: return .audion
        case is SoniqueSkinMainWindowController: return .sonique
        case is AIMPSkinMainWindowController: return .aimp
        case is PlexampSkinMainWindowController: return .plexamp
        case is ModernMainWindowController: return .nullPlayerModern
        case is MainWindowController: return .classic
        default: return uiMode.controllerFamily
        }
    }

    var isRunningWMPUI: Bool { runningControllerFamily == .wmp }

    private var auxiliaryControllerStyle: AuxiliaryControllerStyle {
        let family = uiMode.controllerFamily
        // A family with its own runtime shares `.wmp`'s controllers; their chrome comes from `hostedSurfaceStyle`.
        if family.bringsOwnRuntime { return .wmp }
        // Phase 1 aux-window policy (§5): winampModern and the cube reuse the classic providers.
        return family == .nullPlayerModern ? .nullPlayerModern : .classic
    }

    var isRunningModernFamilyUI: Bool {
        isRunningModernUI
    }

    var isRunningMetalUI: Bool {
        isRunningModernFamilyUI && uiMode == .metal
    }
    
    /// Whether title bars are hidden on all windows (only applies in modern UI mode)
    var hideTitleBars: Bool {
        get { isRunningModernUI && UserDefaults.standard.bool(forKey: "hideTitleBars") }
        set { UserDefaults.standard.set(newValue, forKey: "hideTitleBars") }
    }

    /// Whether Compact Mode (menu-bar mini-player) is currently active. Works in both
    /// classic and modern UI; toggled live at runtime. The persisted preference key
    /// `compactModeEnabled` mirrors this so the mode can be restored on the next launch.
    private(set) var compactModeEnabled = false

    /// Whether Compact Window (free-floating mini-player) is currently active. Unlike
    /// Compact Mode, this keeps the app regular and hides only the main window.
    private(set) var compactWindowEnabled = false

    private var compactModeState: CompactModeState = .regular

    private var regularWindowSnapshot: CompactWindowSnapshot?
    private var mainWasVisibleBeforeCompactWindow = false

    /// Status-bar item shown while Compact Mode is active.
    private var compactStatusItem: NSStatusItem?

    private var compactWindowController: CompactModeWindowController?

    /// Save Compact Mode's floating frame, on quit.
    func persistCompactFloatingFrame() {
        compactWindowController?.persistFloatingFrameForStateSaving()
    }

    /// Backdrop used by the modern/metal compact surface. Classic always resolves to Off.
    var compactBackdropMode: BrowserBackdropMode {
        guard isRunningModernUI else { return .off }
        return BrowserBackdropMode(
            rawValue: UserDefaults.standard.integer(forKey: BrowserBackdropMode.compactPreferenceKey)
        ) ?? .defaultMode
    }

    var compactBackdropPresenter: CavaPresenter? {
        guard isRunningModernUI else { return nil }
        return compactWindowController?.compactBackdropPresenter
    }

    func setCompactBackdropMode(_ mode: BrowserBackdropMode) {
        guard isRunningModernUI else { return }
        UserDefaults.standard.set(mode.rawValue, forKey: BrowserBackdropMode.compactPreferenceKey)
        compactWindowController?.refreshCompactBackdrop()
    }

    /// Where the library window's backdrop is saved: Original/Metal's key, or the classic view's own.
    private var libraryBackdropPreferenceKey: String {
        isRunningModernUI ? BrowserBackdropMode.libraryPreferenceKey : BrowserBackdropMode.classicLibraryPreferenceKey
    }

    var libraryBackdropMode: BrowserBackdropMode {
        BrowserBackdropMode(rawValue: UserDefaults.standard.integer(forKey: libraryBackdropPreferenceKey))
            ?? (isRunningModernUI ? .defaultMode : .classicDefaultMode)
    }

    var libraryBackdropPresenter: CavaPresenter? {
        libraryBackdropHost?.libraryBackdropPresenter
    }

    /// Whichever library is showing the backdrop: a `.wal` skin's embedded one, else the window.
    private var libraryBackdropHost: LibraryBackdropHosting? {
        if let surface = winampModernLibrarySurface { return surface }
        return plexBrowserWindowController
    }

    func setLibraryBackdropMode(_ mode: BrowserBackdropMode) {
        UserDefaults.standard.set(mode.rawValue, forKey: libraryBackdropPreferenceKey)
        libraryBackdropHost?.refreshLibraryBackdrop()
    }

    /// Marks mode-dependent player windows so stale instances can be distinguished from
    /// legitimate standalone dialogs when sweeping NSApp.windows.
    private static let modeDependentWindowIdentifier =
        NSUserInterfaceItemIdentifier("nullPlayer.modeDependentWindow")

    /// Ensure modern main window keeps full-height geometry in HT mode at startup/restore.
    /// Keeps the top edge fixed so legacy compact HT frames are expanded.
    @discardableResult
    func normalizeModernMainWindowForHTIfNeeded(_ explicitWindow: NSWindow? = nil) -> CGFloat {
        guard isRunningModernUI, hideTitleBars else { return 0 }
        guard let mainWindow = explicitWindow ?? mainWindowController?.window else { return 0 }

        let targetHeight = fullMainHeightForCurrentScale()
        mainWindow.minSize = NSSize(width: mainWindow.minSize.width, height: targetHeight)

        var frame = mainWindow.frame
        let oldOriginY = frame.origin.y
        guard abs(frame.height - targetHeight) > 0.5 else { return 0 }

        let topY = frame.maxY
        frame.size.height = targetHeight
        frame.origin.y = topY - targetHeight
        mainWindow.setFrame(frame, display: true)

        return frame.origin.y - oldOriginY
    }
    
    /// Toggle hide title bars mode (modern UI only). Sub-windows only hide their title bar when docked.
    func toggleHideTitleBars() {
        guard isRunningModernUI else { return }
        hideTitleBars = !hideTitleBars

        // Keep main window size unchanged across HT toggles (internal reflow is view-level).
        if let mainWindow = mainWindowController?.window {
            let newSize = NSSize(width: mainWindow.frame.width, height: fullMainHeightForCurrentScale())
            mainWindow.minSize = newSize
            var frame = mainWindow.frame
            let topY = frame.maxY
            let oldOriginY = frame.origin.y
            frame.size = newSize
            frame.origin.y = topY - newSize.height
            let dy = frame.origin.y - oldOriginY

            // Find sub-windows stacked below the main window (below-only BFS, same pattern as
            // slideUpWindowsBelow). Library browser and ProjectM are side-docked and must NOT
            // be moved — only the main window's bottom changes, its top is anchored.
            let subWindows = managedWindowRecords.compactMap {
                $0.centerStack && $0.window !== mainWindow ? $0.window : nil
            }
            var windowsBelow: [NSWindow] = []
            var frontier: [NSRect] = [mainWindow.frame]
            while !frontier.isEmpty {
                let ref = frontier.removeFirst()
                for win in subWindows {
                    guard win.isVisible, !windowsBelow.contains(win) else { continue }
                    let vGap = abs(win.frame.maxY - ref.minY)
                    let hOverlap = win.frame.minX < ref.maxX && win.frame.maxX > ref.minX
                    if vGap <= dockThreshold && hOverlap {
                        windowsBelow.append(win)
                        frontier.append(win.frame)
                    }
                }
            }

            // Suppress windowDidMove → windowWillMove side-effects during programmatic resize.
            // Without this, windowWillMove either uses stale offsets (leaving draggingWindow set
            // from a prior HT toggle) or computes fresh offsets relative to the post-resize origin
            // (which leaves every docked window at its pre-move position, creating a gap).
            isSnappingWindow = true
            mainWindow.setFrame(frame, display: true, animate: false)
            // Move below-stacked windows by the same Y delta so they stay flush against the main.
            for win in windowsBelow {
                win.setFrameOrigin(NSPoint(x: win.frame.origin.x, y: win.frame.origin.y + dy))
            }
            // Keep connected center-stack window sizes unchanged across HT toggles.
            // These windows already hide titlebars while docked, so changing HT should
            // not change their frame heights; only their stacked position should move.
            let orderedBelow = windowsBelow.sorted { $0.frame.maxY > $1.frame.maxY }
            var nextTop = frame.minY
            for win in orderedBelow {
                guard let kind = centerStackWindowKind(for: win) else { continue }
                var winFrame = win.frame
                if kind == .equalizer { winFrame.size.width = frame.width }
                let targetHeight = winFrame.height
                winFrame.origin.x = frame.minX
                winFrame.origin.y = nextTop - targetHeight
                win.setFrame(winFrame, display: true, animate: false)
                nextTop = winFrame.minY
            }
            // Resize side windows (library browser, projectM) so their bottom follows the main
            // window's bottom. Their top (maxY) is anchored to the main window's top and must
            // not change — only height and origin.y are adjusted.
            for win in [plexBrowserWindowController?.window, projectMWindowController?.window].compactMap({ $0 }) {
                guard win.isVisible else { continue }
                let newOriginY = win.frame.origin.y + dy
                let newHeight = win.frame.height - dy
                win.setFrame(NSRect(x: win.frame.origin.x, y: newOriginY,
                                    width: win.frame.width, height: newHeight),
                             display: true, animate: false)
            }
            isSnappingWindow = false
        }

        // Refresh the materialized graph. Unopened hosted descriptors stay unopened.
        // The whole subtree: the library's view sits inside a container.
        for record in managedWindowRecords {
            record.window.contentView?.markSubtreeForDisplayAndLayout()
        }
        // The Compact Window has no record in the graph.
        compactWindowController?.window?.contentView?.markSubtreeForDisplayAndLayout()
    }
    
    /// Returns true if any other window is currently docked to the given window.
    func isWindowDocked(_ window: NSWindow) -> Bool {
        !findDockedWindows(to: window).isEmpty
    }
    
    /// Returns true if the title bar should be hidden for the given window.
    /// - Base behavior: EQ, Playlist, Spectrum, and Waveform always hide when docked.
    /// - HT on: ALL windows hide titlebars regardless of docking.
    func effectiveHideTitleBars(for window: NSWindow?) -> Bool {
        guard let window else { return false }
        guard isRunningModernUI else { return false }

        // Sub-windows always hide when docked (base behavior)
        let isSubWindow = managedWindowRecords.contains {
            $0.window === window && $0.centerStack && window !== mainWindowController?.window
        }
        if isSubWindow && isWindowDocked(window) {
            return true
        }

        // When HT is on, ALL app windows hide titlebars
        guard hideTitleBars else { return false }
        let isAppWindow = managedWindowRecords.contains { $0.window === window }
        return isAppWindow
    }
    
    /// Playlist window controller (classic or modern, accessed via protocol)
    private(set) var playlistWindowController: PlaylistWindowProviding?
    
    /// Equalizer window controller (classic or modern, accessed via protocol)
    private(set) var equalizerWindowController: EQWindowProviding?
    
    /// Library browser window controller (classic or modern, accessed via protocol)
    private(set) var plexBrowserWindowController: LibraryBrowserWindowProviding?

    /// Last known Library window frame, remembered across hide/close so the
    /// window reopens where the user left it instead of the default right-of-stack layout.
    private var lastPlexBrowserFrame: NSRect?
    private var lastPlexBrowserFrameWasDocked = false

    /// Video player window controller
    private var videoPlayerWindowController: VideoPlayerWindowController?
    
    /// ProjectM visualization window controller (classic or modern, accessed via protocol)
    private var projectMWindowController: ProjectMWindowProviding?

    /// Last known Visualizations window frame, remembered across hide/close so a docked
    /// window can refit to the current center stack while a floating one reopens exactly.
    private var lastProjectMFrame: NSRect?
    private var lastProjectMFrameWasDocked = false
    
    /// Spectrum analyzer window controller (classic or modern, accessed via protocol)
    private var spectrumWindowController: SpectrumWindowProviding?

    /// Audio analysis window controller for the active UI mode, accessed via protocol.
    private var audioAnalysisWindowController: AudioAnalysisWindowProviding?

    /// PeppyMeter (analog VU meter) window controller for the active UI mode, accessed via protocol.
    private var peppyMeterWindowController: PeppyMeterWindowProviding?

    /// Art window (the playing track's cover, rating and VIS) for the active UI mode.
    private var artWindowController: ArtWindowController?

    /// Network monitor window controller for the active UI mode, accessed via protocol.
    private var networkMonitorWindowController: NetworkMonitorWindowProviding?

    /// Cava spectrum analyzer window controller for the active UI mode, accessed via protocol.
    private var cavaWindowController: CavaWindowProviding?
    private var sonosWindowController: SonosWindowController?
    private var ripWindowController: RipWindowController?
    var lyricsWindowController: LyricsWindowController?

    /// Shared vis_classic bridge — created on first use, driven by audioWaveform576DataUpdated notifications.
    private(set) var sharedVisClassicBridge: VisClassicBridge?
    private(set) var mainWindowVisClassicBridge: VisClassicBridge?

    /// Waveform window controller (classic or modern, accessed via protocol)
    private var waveformWindowController: WaveformWindowProviding?

    /// One inventory for every AppKit operation that treats player windows as a graph. Entries are
    /// materialized windows only; unopened hosted descriptors therefore have no docking, Compact
    /// Mode, ordering, or teardown footprint.
    private struct ManagedWindowRecord {
        let window: NSWindow
        let centerStack: Bool
        let snapTarget: Bool
        let modeDependent: Bool
    }

    private var managedWindowRecords: [ManagedWindowRecord] {
        var records: [ManagedWindowRecord] = []
        var indices: [ObjectIdentifier: Int] = [:]
        func add(_ window: NSWindow?, centerStack: Bool = false, snapTarget: Bool = false,
                 modeDependent: Bool = true) {
            guard let window else { return }
            let key = ObjectIdentifier(window)
            if let index = indices[key] {
                let old = records[index]
                records[index] = ManagedWindowRecord(
                    window: window,
                    centerStack: old.centerStack || centerStack,
                    snapTarget: old.snapTarget || snapTarget,
                    modeDependent: old.modeDependent || modeDependent)
                return
            }
            indices[key] = records.count
            records.append(ManagedWindowRecord(window: window, centerStack: centerStack,
                                               snapTarget: snapTarget, modeDependent: modeDependent))
        }

        // A single canvas is an arbitrary authored picture with no column for the stack to hang off.
        add(mainWindowController?.window, centerStack: !uiMode.controllerFamily.isSingleCanvas, snapTarget: true)
        add(playlistWindowController?.window, centerStack: true, snapTarget: true)
        add(equalizerWindowController?.window, centerStack: true, snapTarget: true)
        for feature in CenterStackFeature.allCases {
            add(centerStackFeatureWindow(feature).controller?.window, centerStack: true, snapTarget: true)
        }
        add(plexBrowserWindowController?.window, snapTarget: true)
        add(projectMWindowController?.window, snapTarget: true)
        // Not mode-dependent: Compact Mode's orphan sweep hides and restores it, as before it docked.
        add(equalizerStudioWindow, snapTarget: true, modeDependent: false)
        add(videoPlayerWindowController?.window, modeDependent: false)

        // A skin's own windows, in a family that has them (`SkinOwnedWindowsProviding`): each as its
        // family manages it, so no other UI mode reaches this.
        for managed in skinOwnedWindowsProvider?.managedSkinWindows ?? [] {
            add(managed.window, centerStack: managed.centerStack, snapTarget: managed.snapTarget)
        }
        return records
    }

    /// The visible windows of the column below the main window, by kind.
    ///
    /// `routingFeatureWindows` picks how a feature window is read. The launch repair passes `true`
    /// and reads each through its `.wal` route (`centerStackWindow(_:)`). The post-drag tighten
    /// passes `false` and reads the controllers only, as it did before hosted windows existed, so
    /// under `.wal` it leaves a hosted window where it is. Classic and Original read the same
    /// windows either way.
    func visibleCenterStackColumn(routingFeatureWindows: Bool) -> [CenterStackWindowKind: NSWindow] {
        var windows: [CenterStackWindowKind: NSWindow] = [:]
        func add(_ window: NSWindow?, _ kind: CenterStackWindowKind) {
            if let window, window.isVisible { windows[kind] = window }
        }
        add(equalizerWindowController?.window, .equalizer)
        add(playlistWindowController?.window, .playlist)
        for feature in CenterStackFeature.allCases {
            add(routingFeatureWindows ? centerStackWindow(feature) : centerStackFeatureWindow(feature).controller?.window,
                feature.kind)
        }
        return windows
    }

    /// The row for one feature window.
    func centerStackFeatureWindow(_ feature: CenterStackFeature) -> CenterStackFeatureWindow {
        switch feature {
        case .spectrum: CenterStackFeatureWindow(controller: spectrumWindowController, show: showSpectrum)
        case .audioAnalysis: CenterStackFeatureWindow(controller: audioAnalysisWindowController, show: showAudioAnalysis)
        case .peppyMeter: CenterStackFeatureWindow(controller: peppyMeterWindowController, show: showPeppyMeter)
        case .art: CenterStackFeatureWindow(controller: artWindowController, show: showArt)
        case .networkMonitor: CenterStackFeatureWindow(controller: networkMonitorWindowController, show: showNetworkMonitor)
        case .cava: CenterStackFeatureWindow(controller: cavaWindowController, show: showCava)
        case .sonos: CenterStackFeatureWindow(controller: sonosWindowController, show: showSonos)
        case .rip: CenterStackFeatureWindow(controller: ripWindowController, show: { self.showRip(at: $0) })
        case .lyrics: CenterStackFeatureWindow(controller: lyricsWindowController, show: showLyrics)
        case .waveform: CenterStackFeatureWindow(controller: waveformWindowController, show: showWaveform)
        }
    }

    /// The feature window on screen: the hosted one while a `.wal` skin hosts it, else the
    /// controller's.
    func centerStackWindow(_ feature: CenterStackFeature) -> NSWindow? {
        if winampModernHostedController?.handlesHostedWindow(feature.hostedID) == true {
            return winampModernHostedController?.hostedWindow(ifMaterialized: feature.hostedID)
        }
        return centerStackFeatureWindow(feature).controller?.window
    }

    /// Whether the feature window is open, in either chrome.
    func isCenterStackWindowVisible(_ feature: CenterStackFeature) -> Bool {
        centerStackWindow(feature)?.isVisible == true
    }

    /// Debug console window controller
    private var debugWindowController: DebugWindowController?
    
    /// Video playback time tracking
    private(set) var videoCurrentTime: TimeInterval = 0
    private var _videoDuration: TimeInterval = 0
    private(set) var videoTitle: String?
    
    /// Video duration - returns cast duration when video casting is active
    var videoDuration: TimeInterval {
        get {
            if case .video = CastManager.shared.currentCast {
                return CastManager.shared.videoCastDuration
            }
            return _videoDuration
        }
        set {
            _videoDuration = newValue
        }
    }
    
    /// Snap threshold in pixels - how close windows need to be to snap
    private let snapThreshold: CGFloat = 15
    
    /// Docking threshold - windows closer than this are considered docked
    /// Should be small so only truly touching windows are grouped
    let dockThreshold: CGFloat = 3
    
    /// Hold threshold - how long (seconds) before a drag moves the connected group
    private let holdThreshold: TimeInterval = 0.4

    /// Time when current drag's mouseDown was received
    private var holdStartTime: CFTimeInterval?

    /// Window that primed hold timing on mouseDown before drag motion started.
    private weak var primedDragWindow: NSWindow?

    /// Current drag mode, determined on first windowWillMove call
    private var dragMode: DragMode = .pending

    /// Whether a connectedWindowHighlightDidChange notification was posted for this drag
    private var highlightWasPosted = false
    
    /// Track which window is currently being dragged
    private var draggingWindow: NSWindow?

    /// Local monitor used to guarantee drag teardown even when a view misses mouseUp.
    private var dragMouseUpMonitor: Any?

    /// Track the last drag delta for grouped movement
    private var lastDragDelta: NSPoint = .zero
    
    /// Windows that should move together with the dragging window
    private var dockedWindowsToMove: [NSWindow] = []

    private lazy var seamlessStackShadow = SeamlessStackShadow { [unowned self] in self.seamlessStackLayout() }
    
    /// Store relative offsets of docked windows from the dragging window's origin
    /// This prevents drift during fast movement by maintaining exact relative positions
    private var dockedWindowOffsets: [ObjectIdentifier: NSPoint] = [:]

    /// Store absolute origins of docked windows at drag start, for position restoration on separation
    private var dockedWindowOriginalOrigins: [ObjectIdentifier: NSPoint] = [:]
    
    /// Flag to prevent feedback loop when moving docked windows programmatically
    private var isMovingDockedWindows = false
    
    /// Flag to prevent feedback loop when snapping windows
    var isSnappingWindow = false

    /// The rolled-up Classic windows (`WindowManager+ClassicShade`), each with its full height at 100% UI Size.
    var classicFullHeights: [ClassicShadeWindow: CGFloat] = [:]
    private var programmaticFrameChangeToken = 0

    /// Guard against re-entrant classic stack tightening while applying repaired frames.
    private var isTighteningClassicCenterStack = false

    /// Time gate for drag layout notifications (throttle to ~30Hz)
    private var lastDragLayoutNotificationTime: TimeInterval = 0

    /// Per-notification-cycle caches for adjacency/sharp-corners computation
    private var adjacencyCache: [ObjectIdentifier: AdjacentEdges] = [:]
    private var edgeOcclusionSegmentsCache: [ObjectIdentifier: EdgeOcclusionSegments] = [:]
    private var sharpCornersCache: [ObjectIdentifier: CACornerMask] = [:]

    /// Windows that were attached as children for coordinated minimize (for restore)
    private var coordinatedMiniaturizedWindows: [NSWindow] = []

    /// Windows Minimize All sent to the Dock on their own; they come back with the main window.
    private var minimizeAllCompanionWindows: [NSWindow] = []
    /// Set once the main window reaches the Dock after a Minimize All. Until then its restore is
    /// not the user's: the main window turning key mid-sequence runs `bringAllWindowsToFront`, and
    /// the Dock answers with a `didDeminiaturize` before the main window has even left.
    private var minimizeAllMainWindowReachedDock = false
    private var minimizeAllMainWindowObserver: NSObjectProtocol?
    /// True while Minimize All's animations run. Each window leaving hands key to another, whose
    /// `windowDidBecomeKey` raises everything, and an `orderFront` on a window waiting to minimize
    /// cancels it.
    private var isMinimizingAll = false

    /// Windows currently in miniaturize animation; suppress drag/group movement for these.
    private var miniaturizingWindowIds = Set<ObjectIdentifier>()
    /// Coalesces the burst of `didChangeScreenParameters` a display reconfiguration produces.
    private var isScreenParameterSweepScheduled = false
    
    // MARK: - Initialization
    
    private init() {
        if !storedUIMode.isAvailable {
            storedUIMode = .classic
            storedUIMode.persist()
        }
        // The cube with every ClassicPro skin gone since: open the `.wal` family it runs on, and say why.
        if storedUIMode == .cube && CubeState.classicProSkins().isEmpty {
            storedUIMode = .winampModern
            storedUIMode.persist()
            DispatchQueue.main.async { CubeMenuTarget.explainNoClassicProSkins() }
        }
        // Register and load preferences
        if let persistentDomainName = Bundle.main.bundleIdentifier {
            BrowserBackdropMode.migrateLegacyArtworkPreference(
                in: .standard,
                persistentDomainName: persistentDomainName
            )
        }
        registerPreferenceDefaults()
        loadPreferences()

        // W207: a hosted window is its interior plus whatever border the hosting skin lends. Built
        // here so it is listening before any window opens or any skin is presented.
        hostedBorderLayout = MainActor.assumeIsolated { HostedWindowBorderLayout() }

        // WMP and Audion own app-authored unskinned fallbacks and must not consult another skin engine.
        if !storedUIMode.controllerFamily.bringsOwnRuntime {
            loadDefaultSkin()
        }

        // Clean up drag state if a window closes mid-drag
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleWindowWillClose(_:)),
            name: NSWindow.willCloseNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleWindowWillMiniaturize(_:)),
            name: NSWindow.willMiniaturizeNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleWindowDidMiniaturize(_:)),
            name: NSWindow.didMiniaturizeNotification,
            object: nil
        )
        // Nothing watched the display configuration for the player's windows — only Compact Mode and
        // two GL views did — so unplugging a monitor or changing resolution left every window on it
        // at coordinates that no longer exist.
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleScreenParametersDidChange(_:)),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
        // `.wal` / `.wmz`: the Spectrum window's default vis_classic profile follows the skin.
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleHostedSurfaceStyleDidChange(_:)),
            name: .hostedSurfaceStyleDidChange,
            object: nil
        )
        // Every queue's and the library's EQ profile row marker follows assignments and the global toggle.
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleEQProfilesDidChange(_:)),
            name: .eqProfilesDidChange,
            object: nil
        )
        // Smooth Pixel Art redraws the classic windows as a skin change does; an Audion face redraws itself.
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleSmoothPixelArtDidChange(_:)),
            name: PixelArtSmoothing.didChangeNotification,
            object: nil
        )
    }

    @objc private func handleSmoothPixelArtDidChange(_ notification: Notification) {
        guard uiMode.controllerFamily == .classic else { return }
        notifySkinChanged()
    }

    @objc private func handleEQProfilesDidChange(_ notification: Notification) {
        redrawPlaylistViews()
        plexBrowserWindowController?.window?.contentView?.markSubtreeForDisplayAndLayout()
    }

    @objc private func handleHostedSurfaceStyleDidChange(_ notification: Notification) {
        applyHostedVisClassicSkinDefault(notify: true)
    }

    /// The loaded `.wal` / `.wmz` archive path — the skin identity the once-per-skin vis_classic
    /// default is keyed on. Nil in Classic and Original.
    var hostedSkinIdentity: String? {
        let family = uiMode.controllerFamily
        guard family.hostsForeignSkin else { return nil }
        if family.runsWalEngine { return walEngineController?.loadedSkinURL?.path }
        if family == .wmp { return (mainWindowController as? WMPMainWindowController)?.loadedSkinURL?.path }
        // Every other foreign family's player is a skin file's window.
        return (mainWindowController as? any SkinFileMainWindow)?.loadedSkinURL?.path
    }

    /// The skin `hostedSurfaceStyle` was read for. An AIMP skin's style arrives at its first frame, so
    /// its identity is the one the style carries, not the skin the window has just loaded.
    private var hostedStyleSkinIdentity: String? {
        if uiMode.controllerFamily == .aimp { return (mainWindowController as? AIMPSkinMainWindowController)?.surfaceStyleIdentity }
        return hostedSkinIdentity
    }

    /// Gives the Spectrum window's vis_classic scope the bundled profile nearest the hosted skin's
    /// `dimText → currentText`, once per skin (`VisClassicProfileMatcher`). Nil style or identity —
    /// Classic, Original, or a skin still loading — does nothing. `notify` pushes the pick into a
    /// visible window; a hidden one picks it up from the key when it next acquires its bridge.
    func applyHostedVisClassicSkinDefault(notify: Bool, defaults: UserDefaults = .standard) {
        guard let style = hostedSurfaceStyle, let identity = hostedStyleSkinIdentity,
              let match = VisClassicProfileMatcher.applySkinDefault(
                for: .spectrumWindow, skinIdentity: identity,
                low: style.visualizationLow, high: style.visualizationHigh,
                defaults: defaults) else { return }
        sharedVisClassicBridge?.reloadPersistedSettings()
        guard notify else { return }
        NotificationCenter.default.post(
            name: .visClassicProfileCommand,
            object: nil,
            userInfo: ["command": "load", "profileName": match.name, "target": "spectrumWindow"]
        )
    }

    /// macOS posts this repeatedly while a display reconfigures, and the frames are not settled until
    /// it stops, so the sweep is coalesced onto the next runloop pass rather than run per notification.
    @objc private func handleScreenParametersDidChange(_ notification: Notification) {
        guard !isScreenParameterSweepScheduled else { return }
        isScreenParameterSweepScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.isScreenParameterSweepScheduled = false
            self.ensureAllWindowsOnScreen()
        }
    }
    
    /// Register default preference values
    private func registerPreferenceDefaults() {
        UserDefaults.standard.register(defaults: [
            "timeDisplayMode": TimeDisplayMode.elapsed.rawValue,
            "timeDisplayNumberSystem": TimeDisplayNumberSystem.modernDefault.rawValue,
            "isAlwaysOnTop": false,
            "isWindowLayoutLocked": false,
            "hideTitleBars": true,
            "waveformShowCuePoints": false,
            "waveformHideTooltip": false,
            "compactModeEnabled": false,
            "compactWindowEnabled": false,
            BrowserBackdropMode.compactPreferenceKey: BrowserBackdropMode.defaultMode.rawValue,
            BrowserBackdropMode.libraryPreferenceKey: BrowserBackdropMode.defaultMode.rawValue,
            BrowserBackdropMode.classicLibraryPreferenceKey: BrowserBackdropMode.classicDefaultMode.rawValue
        ])
    }
    
    /// Load preferences from UserDefaults
    private func loadPreferences() {
        if let mode = UserDefaults.standard.string(forKey: "timeDisplayMode"),
           let displayMode = TimeDisplayMode(rawValue: mode) {
            timeDisplayMode = displayMode
        }
        if let rawValue = UserDefaults.standard.string(forKey: "timeDisplayNumberSystem"),
           let numberSystem = TimeDisplayNumberSystem(rawValue: rawValue) {
            storedTimeDisplayNumberSystem = numberSystem
        }
        // Note: uiScaleLevel always starts normal - windows are created at 1x size
        // and AppStateManager applies the saved UI Size after they're created if needed.
        let savedAlwaysOnTop = UserDefaults.standard.bool(forKey: "isAlwaysOnTop")
        isAlwaysOnTop = savedAlwaysOnTop
        NSLog("WindowManager: Loaded isAlwaysOnTop = %d from UserDefaults", savedAlwaysOnTop ? 1 : 0)
        let savedWindowLayoutLocked = UserDefaults.standard.bool(forKey: "isWindowLayoutLocked")
        isWindowLayoutLocked = savedWindowLayoutLocked
        NSLog("WindowManager: Loaded isWindowLayoutLocked = %d from UserDefaults", savedWindowLayoutLocked ? 1 : 0)
    }

    func toggleWindowLayoutLock() {
        isWindowLayoutLocked.toggle()
    }
    
    // MARK: - Window Management
    
    /// - Parameter reveal: When `false`, the controller (and its window) are created and
    ///   configured but the window is never ordered onscreen. Used at launch when starting
    ///   straight into Compact Mode, so the regular window doesn't flash before it is hidden.
    func showMainWindow(reveal: Bool = true) {
        let isNew = mainWindowController == nil
        if isNew {
            // Explicit four-way controller factory — no binary fall-through. The auxiliary
            // windows reuse the classic providers (see the playlist/EQ/library factories).
            mainWindowController = Self.makeMainWindowController(for: uiMode)
        }
        markModeDependentWindow(mainWindowController?.window)
        // Enforce HT compact height on both first show and subsequent re-shows.
        if isRunningModernUI {
            normalizeModernMainWindowForHTIfNeeded()
        }
        if reveal && !compactWindowEnabled {
            mainWindowController?.showWindow(nil)
        }
        applyAlwaysOnTopToWindow(mainWindowController?.window)
        notifyMainWindowVisibilityChanged()
    }

    static func makeMainWindowController(for mode: PlayerUIMode) -> MainWindowProviding {
        switch mode.controllerFamily {
        case .classic: return MainWindowController()
        case .nullPlayerModern: return ModernMainWindowController()
        case .winampModern: return WinampModernMainWindowController()
        case .cube: return CubeWindowController()
        case .wmp: return WMPMainWindowController()
        case .audion: return AudionFaceMainWindowController()
        case .sonique: return SoniqueSkinMainWindowController()
        case .aimp: return AIMPSkinMainWindowController()
        case .plexamp: return PlexampSkinMainWindowController(isLaunching: { (NSApp.delegate as? AppDelegate)?.isAppReady != true })
        }
    }
    
    func toggleMainWindow() {
        if compactWindowEnabled {
            exitCompactWindow()
            return
        }
        if let controller = mainWindowController, controller.window?.isVisible == true {
            controller.window?.orderOut(nil)
        } else {
            showMainWindow()
        }
        notifyMainWindowVisibilityChanged()
    }
    
    // MARK: - Winamp Modern surface routing

    /// The loaded `.wal` skin's surface router, or nil when this mode/skin has no opinion.
    ///
    /// A `.wal` skin is a whole UI suite: it may draw the playlist inside its own window, open a
    /// window of its own for it, or offer nothing at all. Every public `show*`/`toggle*`/`is*Visible`
    /// asks here first, so the View menu and the skin's own button can never resolve to different
    /// windows. When the router does not handle a surface, the classic path below runs unchanged.
    private var winampModernSurfaces: WinampModernSurfaceCoordinator? {
        return walEngineController?.surfaceCoordinator
    }

    // MARK: - Skin surface routing

    /// The router for the surfaces the loaded skin may draw itself, or nil when this family has
    /// none and NullPlayer's windows are the only ones. Every family answers here, so a new one
    /// decides by adding its case.
    var skinSurfaceRouter: SkinSurfaceRouter? {
        switch uiMode.controllerFamily {
        // A Plexamp skin's queue holds only the tracks round the playing one: the whole list is NullPlayer's window.
        case .classic, .nullPlayerModern, .audion, .plexamp: return nil
        case .winampModern, .cube: return winampModernSurfaces
        case .wmp: return (mainWindowController as? WMPMainWindowController).map(WMPSkinSurfaceRouter.init)
        case .sonique: return mainWindowController as? SoniqueSkinMainWindowController
        case .aimp: return mainWindowController as? AIMPSkinMainWindowController
        }
    }

    /// Gives the skin's own copy of `surface` the show or toggle; false when the skin does not draw
    /// it and NullPlayer's window should answer.
    @discardableResult
    private func routeSkinSurface(_ surface: SkinSurface, toggle: Bool, restoredFrame: NSRect? = nil) -> Bool {
        guard let router = skinSurfaceRouter, router.drawsSurface(surface) else { return false }
        router.revealSurface(surface, toggle: toggle, restoredFrame: restoredFrame)
        notifyMainWindowVisibilityChanged()
        postLayoutChangeNotification()
        return true
    }

    /// The show of a surface NullPlayer also draws: the skin's own copy when it draws one, else held
    /// until the skin has said whether it does (`deferUntilSkinLoads`), so NullPlayer's window does not
    /// open first and close again. True when the show is taken; the caller opens NullPlayer's window
    /// only on false.
    private func showSkinSurfaceOrHold(_ surface: SkinSurface, restoredFrame: NSRect?, reopen: @escaping () -> Void) -> Bool {
        if routeSkinSurface(surface, toggle: false, restoredFrame: restoredFrame) { return true }
        // Asked after a failed route: a `.wmz` at launch flashed ours beside the held player.
        return skinSurfaceRouter?.deferUntilSkinLoads(surface, reopen) == true
    }

    /// Whether the skin's copy of `surface` is on screen, or nil when the skin does not draw it.
    private func skinSurfaceVisibility(_ surface: SkinSurface) -> Bool? {
        guard let router = skinSurfaceRouter, router.drawsSurface(surface) else { return nil }
        return router.isShowingSurface(surface)
    }

    /// Whether the placement and ordering corrections this branch introduced for `.wal` window
    /// management apply right now.
    ///
    /// They were written for one problem: a `.wal` skin's windows are sized by the skin, arranged by
    /// a generated tiling, and could land off the display with no way back. Classic and Original
    /// place their windows by rules that predate all of it and that people have laid their desktops
    /// out around — including the habit of parking a window mostly past an edge, which every one of
    /// these corrections reads as damage to repair.
    ///
    /// So they are gated rather than justified as no-ops, per `CLAUDE.md` and the
    /// `winamp-modern-skin-guide` rule. B56 is the precedent: a screen clamp added for `.wal`
    /// placement moved Classic's sub-windows too, and cost four confidently static-reasoned fixes,
    /// two of them regressions, before anyone launched the app.
    var appliesWinampModernPlacement: Bool { uiMode.controllerFamily == .winampModern }

    /// The main window, in a family whose skins open windows of their own
    /// (`PlayerUIControllerFamily.hasSkinOwnedWindows`); nil in every other, whatever the controller.
    var skinOwnedWindowsProvider: SkinOwnedWindowsProviding? {
        guard uiMode.controllerFamily.hasSkinOwnedWindows else { return nil }
        return mainWindowController as? SkinOwnedWindowsProviding
    }

    /// The `.wal` engine instance the skin-surface, palette and menu routing reach: the `.wal`
    /// mode's own controller, or the cube's front face. Nil in every other family — the one gate
    /// every `.wal` menu, surface and palette route asks, so none of them checks the family itself.
    var walEngineController: WinampModernMainWindowController? {
        guard uiMode.controllerFamily.runsWalEngine else { return nil }
        switch mainWindowController {
        case let controller as WinampModernMainWindowController: return controller
        case let cube as CubeWindowController: return cube.frontFaceController
        default: return nil
        }
    }

    /// The `.wal` controller whose skin opens windows of its own (hosted containers). `.wal` mode
    /// only: a cube face owns no windows, so the cube is deliberately left out here.
    var winampModernHostedController: WinampModernMainWindowController? {
        guard uiMode.controllerFamily == .winampModern else { return nil }
        return mainWindowController as? WinampModernMainWindowController
    }

    private var isPerformingWinampModernHostedFallback = false

    /// How the surfaces NullPlayer draws itself should look right now, or nil when they should use
    /// their own classic drawing (Phase 16).
    ///
    /// Non-nil **only** in `winampModern` mode and only once a skin has actually loaded, so every
    /// other mode — and this mode's own placeholder — runs the untouched classic path. The style is
    /// derived on each read rather than cached: a colour-theme switch changes the palette underneath
    /// us. `.hostedSurfaceStyleDidChange` prompts consumers to re-read this accessor; its broader
    /// layout and border-growth semantics are documented at the notification declaration.
    var winampModernSurfaceStyle: WinampModernSurfaceStyle? {
        guard let controller = walEngineController, let palette = controller.currentPalette else { return nil }
        return controller.fallbackStyle(for: palette)
    }

    /// The style of a surface mounted in the hosting skin's own frame: a `.wal` skin's flat palette, as
    /// everything else in that frame wears; `hostedSurfaceStyle` in every other family.
    var mountedSurfaceStyle: SkinnedSurfaceStyle? {
        winampModernPalette.map { WinampModernSurfaceStyle(palette: $0) } ?? hostedSurfaceStyle
    }

    var winampModernPalette: WasabiPalette? {
        return walEngineController?.currentPalette
    }

    /// The colours NullPlayer's own windows take from the active `.wmz`, or nil in every other mode
    /// and while WMP's app-authored unskinned player is up (`WMPSurfacePalette`).
    var wmpSurfaceStyle: SkinnedSurfaceStyle? {
        guard uiMode.controllerFamily == .wmp,
              let palette = (mainWindowController as? WMPMainWindowController)?.currentSurfacePalette
        else { return nil }
        return palette.surfaceStyle
    }

    /// A skin-file family's colours: its window's, or its unskinned ones before there is one.
    private func skinFileSurfaceStyle<Window: SkinFileMainWindow>(_: Window.Type) -> SkinnedSurfaceStyle {
        (mainWindowController as? Window)?.surfaceStyle ?? Window.unskinnedSurfaceStyle
    }

    /// How the surfaces NullPlayer draws itself should look right now, whichever foreign skin family
    /// is hosting them — or nil when they should use their own classic drawing.
    ///
    /// This is the one seam those views read. It is a `switch` on the controller family rather than a
    /// pair of `??`s so that a family which has not answered the auxiliary-window question cannot
    /// silently inherit another one's answer (`skin-subsystem-blueprint`).
    var hostedSurfaceStyle: SkinnedSurfaceStyle? {
        switch uiMode.controllerFamily {
        case .classic, .nullPlayerModern: return nil
        case .winampModern, .cube: return winampModernSurfaceStyle
        case .wmp: return wmpSurfaceStyle
        case .audion: return skinFileSurfaceStyle(AudionFaceMainWindowController.self)
        case .sonique: return skinFileSurfaceStyle(SoniqueSkinMainWindowController.self)
        case .aimp: return skinFileSurfaceStyle(AIMPSkinMainWindowController.self)
        case .plexamp: return skinFileSurfaceStyle(PlexampSkinMainWindowController.self)
        }
    }

    /// The frame the hosting skin lends one of NullPlayer's own windows at `size`, or nil when it
    /// lends none and the window should draw the palette-derived chrome instead.
    ///
    /// Only `.wmz` answers (`frameLender`). `.wal` deliberately lends none — a `.wal` skin's
    /// own windows reach our surfaces through the hosted-window materializer, which mounts them *in*
    /// the skin's frame rather than painting a picture of it (`winamp-modern-skin-guide`,
    /// `reference/components.md`).
    func hostedSurfaceFrameArtwork(for size: CGSize) -> SkinnedSurfaceFrameArtwork? {
        guard let lender = frameLender else { return nil }
        // Every caller is a view's draw or hit test, which is already the main thread; the
        // provider is `@MainActor` because it mutates its render cache from a completed build.
        return MainActor.assumeIsolated { lender.hostedFrames.artwork(for: size) }
    }

    /// The main window, when its skin lends NullPlayer's windows a frame: only a `.wmz` one does, so
    /// this is the WMP controller, asked with `as?` (Sonique S22). Every other family lends nothing,
    /// has every frame question settled and draws its own palette chrome — right for any family that
    /// never hears of this, so it needs no exhaustive switch. The main controller is torn down before
    /// `uiMode` changes, so the cast and the family never disagree.
    private var frameLender: WMPMainWindowController? { mainWindowController as? WMPMainWindowController }

    /// **The frame the hosting skin has *already rendered* for `size`, which is not what a drawing
    /// view is answered (W238).**
    ///
    /// `hostedSurfaceFrameArtwork(for:)` serves a `draw`: it schedules the build for a size it has
    /// not got and answers the nearest thing available in the meantime. Both are right for pixels
    /// and wrong for a measurement — a rule that reads a window's border back to decide how big the
    /// window should be must not schedule work by asking, and must not be handed a stretched ring
    /// whose insets are that ring's scaled rather than this window's. This is the measuring seam:
    /// the frame or nothing.
    func hostedSurfaceRenderedFrameArtwork(for size: CGSize) -> SkinnedSurfaceFrameArtwork? {
        guard let lender = frameLender else { return nil }
        return MainActor.assumeIsolated { lender.hostedFrames.renderedArtwork(for: size) }
    }

    /// **Whether the hosting skin has a final answer for a window of `size` (W250).**
    ///
    /// Final means one of three things: a frame already rendered for exactly this size, a refusal
    /// recorded for it, or a skin (or a mode) that lends no frame at all. False means a window
    /// opening at this size would appear wearing NullPlayer's own palette chrome and be re-dressed
    /// under the user's eyes when the render lands, which is what `HostedWindowBorderLayout` holds
    /// the open for.
    ///
    /// A family that lends nothing is always settled — a hold there would be a hold that never ends.
    func hostedSurfaceHasSettledFrameAnswer(for size: CGSize) -> Bool {
        guard let lender = frameLender else { return true }
        return MainActor.assumeIsolated { lender.hostedFrames.hasSettledAnswer(for: size) }
    }

    /// **Render the hosting skin's frame for `size` now, because a window is opening at it (W250).**
    ///
    /// The sibling of `prewarmHostedSurfaceFrames(_:)` and the opposite of it in one respect: that
    /// one speculates from persisted interiors and is capped, this one names the exact size a
    /// window is being opened at. Idempotent, and it joins rather than duplicates a build the
    /// prewarm queue already has in flight.
    func demandHostedSurfaceFrame(for size: CGSize) {
        guard let lender = frameLender else { return }
        MainActor.assumeIsolated { lender.hostedFrames.demand(size) }
    }

    /// **A hosted window started or stopped being dragged to a new size (the 2026-09-23 drag fix).**
    ///
    /// While a drag is on, the `.wmz` provider builds one frame at a time rather than one per pixel,
    /// keeps the drag's sizes out of the way of the windows at rest, and draws the nearest render
    /// re-laid out; the end of the drag builds the size the window came to rest at. A family that
    /// lends no frame has nothing to coalesce.
    func hostedSurfaceLiveResize(began: Bool, size: CGSize) {
        guard let lender = frameLender else { return }
        MainActor.assumeIsolated {
            if began {
                lender.hostedFrames.beginLiveResize()
            } else {
                lender.hostedFrames.endLiveResize(at: size)
            }
        }
    }

    /// The size every open hosted window would be under a border of `insets` — what a `.wmz` skin
    /// switch pre-renders before it commits, so each window draws its exact frame the moment it is
    /// resized to the new border. Only the `.wmz` provider asks.
    func hostedWindowTargets(for insets: NSEdgeInsets) -> [CGSize] {
        MainActor.assumeIsolated {
            hostedBorderLayout?.openTargets(border: SkinnedSurfaceChrome.Metrics(insets: insets)) ?? []
        }
    }

    /// Whether any hosted window is on screen and seen — not held transparent while it waits for
    /// its frame (W250). A skin switch with none of these has nothing to keep consistent.
    var hasVisibleHostedWindows: Bool {
        hostedBorderWindows.contains { entry in
            guard let window = entry.window else { return false }
            return window.isVisible && window.alphaValue > 0 && !window.isMiniaturized
        }
    }

    /// **Whether a hosted window's frame can be read back as interior + border right now (W238).**
    ///
    /// `hostedSurfaceBorderInsets` answers nil for two different situations and only one of them is
    /// safe to measure in: a skin that lends no border at all — where the window wears its own
    /// chrome and that chrome is exactly what `HostedWindowBorderLayout` adds — and a skin that
    /// lends one whose borders have not resolved yet, where the window may still be wearing the
    /// previous skin's. A reading taken in the second outlives the session as the size the user
    /// gets next launch, which is what left Cava wanting a 299x70 interior and the waveform 355x111
    /// where both should have been 297x111.
    ///
    /// A family that lends no borders at all is always settled — which is what the predicate this
    /// replaced already answered for it.
    var hostedSurfaceBordersAreSettled: Bool {
        guard let lender = frameLender else { return true }
        return MainActor.assumeIsolated { lender.hostedBordersAreSettled }
    }

    /// **The border the hosting skin adds around one of NullPlayer's own windows, asked without
    /// reference to any window (W207).**
    ///
    /// `hostedSurfaceFrameArtwork(for:)` answers "what does the frame at *this* size look like", and
    /// that is not enough to grow a window: a window that cannot yet carry the donor's border has
    /// no frame rendered for it, so its insets are never learned that way. The donor states
    /// its four borders on its own (`WMPHostedFrameTemplate.borderInsets`), and that is what
    /// `HostedWindowBorderLayout` grows by.
    ///
    /// `.wal` mounts our surfaces in the skin's own frame rather than painting a picture of one, so
    /// it lends nothing and adds nothing here.
    var hostedSurfaceBorderInsets: SkinnedSurfaceChrome.Metrics? {
        guard let lender = frameLender,
              let insets = MainActor.assumeIsolated({ lender.hostedFrames.donorInsets })
        else { return nil }
        return SkinnedSurfaceChrome.Metrics(insets: insets)
    }

    /// The windows `HostedWindowBorderLayout` grows around their interiors, each with the chrome it
    /// draws for itself when no skin lends it one. **A hosted window added later joins the rule by
    /// appearing here and nowhere else.**
    ///
    /// Playlist and the equalizer are deliberately absent: both lay themselves out from classic
    /// sprite geometry in fixed steps rather than from `SkinnedSurfaceChrome.Metrics`, so growing
    /// their frames would move their furniture without moving their borders.
    var hostedBorderWindows: [(window: NSWindow?, fallback: SkinnedSurfaceChrome.Metrics)] {
        [
            (spectrumWindowController?.window, .spectrumFamily),
            (cavaWindowController?.window, .spectrumFamily),
            (networkMonitorWindowController?.window, .spectrumFamily),
            (audioAnalysisWindowController?.window, .spectrumFamily),
            (peppyMeterWindowController?.window, .spectrumFamily),
            (artWindowController?.window, .spectrumFamily),
            (waveformWindowController?.window, .waveform),
            (projectMWindowController?.window, .projectM),
            (plexBrowserWindowController?.window, .plexBrowser),
            // Sonos Rooms is one controller for Classic, Original and `.wal` too; it joins the rule
            // only where a `.wmz` lends it a border.
            (isRunningWMPUI ? sonosWindowController?.window : nil, .spectrumFamily),
            // The Rip window is built the same way and joins the rule on the same terms.
            (isRunningWMPUI ? ripWindowController?.window : nil, .spectrumFamily),
            (isRunningWMPUI ? lyricsWindowController?.window : nil, .spectrumFamily)
        ]
    }

    /// **Grow a hosted window to interior + border before it is ordered front (W248).**
    ///
    /// `HostedWindowBorderLayout` can only reach a window once it is visible — it is driven by
    /// `didBecomeKey` and by the layout notification a show posts on its way out — so the growth
    /// lands a runloop turn after the window is already on screen and the user watches it resize.
    /// Nothing about the target needs the window to be visible, so every show path calls this
    /// **after it has positioned the window and before `showWindow(nil)`**, and the pass that
    /// follows finds the window already at its target.
    ///
    /// A no-op in every mode that lends no border: the rule then adds the window's own chrome back
    /// around the interior it already has, which is the size it is at.
    /// **Build the hosting skin's frames for windows that are not open yet (W248).**
    ///
    /// A donor ring is a scene build per size and a slow one, so a hosted window opened cold wears
    /// palette chrome until it lands. The sizes are knowable at skin load — `HostedWindowBorderLayout`
    /// computes them from the interiors it persists — and this hands them to the family that can
    /// render them. Speculative work with nothing waiting on it: a size that fails here is not
    /// recorded as refused, and a window that opens mid-queue is served by the drawing path as usual.
    func prewarmHostedSurfaceFrames(_ sizes: [CGSize]) {
        guard let lender = frameLender else { return }
        MainActor.assumeIsolated { lender.hostedFrames.prewarm(sizes) }
    }

    func presizeHostedWindow(_ window: NSWindow?) {
        guard let window else { return }
        MainActor.assumeIsolated { hostedBorderLayout?.prepare(window) }
    }

    // MARK: - Whose sizes these are

    /// **Which skin's sizes the hosted windows are at.** `HostedWindowBorderLayout` reseeds every
    /// window's interior when this changes, so no skin inherits another's. Per family everywhere
    /// but `.wmz`, where it is the skin whose border is live — a staged switch changes it only on
    /// commit. Nil while a `.wmz` player has not been built.
    var hostedInteriorScope: String? {
        switch uiMode.controllerFamily {
        case .classic: return "classic"
        case .nullPlayerModern: return "original"
        case .winampModern: return "wal"
        case .cube: return "cube"
        case .audion: return "audion"
        case .sonique: return "sonique"
        case .aimp: return "aimp"
        case .plexamp: return "plexamp"
        case .wmp:
            guard let controller = mainWindowController as? WMPMainWindowController else { return nil }
            return MainActor.assumeIsolated { controller.hostedInteriorScope }
        }
    }

    /// The `.wmz` skin a hosted window's interior is stored under. Nil in every other family:
    /// only a `.wmz` lends a border, so only a `.wmz` has an interior worth keeping.
    var hostedInteriorSkinKey: String? {
        guard uiMode.controllerFamily == .wmp,
              let controller = mainWindowController as? WMPMainWindowController else { return nil }
        return MainActor.assumeIsolated { controller.hostedInteriorSkinKey }
    }

    /// Whether a `.wmz` skin switch is staging: the old skin still answers, so nothing measured now
    /// belongs to the skin whose name is already selected.
    var hostedSurfaceIsStagingSwitch: Bool {
        guard uiMode.controllerFamily == .wmp,
              let controller = mainWindowController as? WMPMainWindowController else { return false }
        return MainActor.assumeIsolated { controller.hostedFrames.isStagingSwitch }
    }

    // MARK: - Default sizes

    /// **Match Main Window Width** (Windows menu). Off by default: NullPlayer's own windows open at
    /// the classic width in every mode. On, their default width follows the main window's, which
    /// is what they always did — and what a `.wal` or `.wmz` player's own width makes too wide or
    /// too narrow. It sets the default only; a size saved for the skin still wins. Global, not per
    /// skin.
    var matchesMainWindowWidth: Bool {
        get { UserDefaults.standard.bool(forKey: "matchMainWindowWidth") }
        set { UserDefaults.standard.set(newValue, forKey: "matchMainWindowWidth") }
    }

    /// **The width every NullPlayer-native window opens at when nothing is saved for it.** Beside a
    /// `.wal` or `.wmz` player, the classic width — 275 skin pixels at the current UI size. Not the
    /// main window's: that player is whatever width its skin says, and the analyser opened 500, 596
    /// and 750 wide beside three of them.
    ///
    /// **Classic and Original keep the main window's width**, as they always have: Classic's player
    /// is the classic width anyway, and an Original skin's `window.scale` sizes its player and its
    /// stack together — a fixed width there left the stack misaligned with the player and the EQ.
    var nativeWindowDefaultWidth: CGFloat {
        // Audion and Sonique do not offer the item, but follow the setting as they always have.
        let family = uiMode.controllerFamily
        let matches = matchesMainWindowWidth && family.followsMatchWidthSetting
        if matches || !family.hostsForeignSkin,
           let player = mainWindowController?.window, player.frame.width > 0 {
            return matchingWidth(player, drawnAt: playerScale)
        }
        return Skin.baseMainSize.width * Skin.scaleFactor * classicScaleMultiplier
    }

    /// **The size a NullPlayer-native window opens at in every mode**, where nothing is saved for
    /// it: `nativeWindowDefaultWidth` by the window's classic default height. The one table the
    /// classic `resetToDefaultFrame()`s and a hosted window's reseed on a skin switch both read.
    /// Nil for a window that is not one of them. `addedHeight` is what a lent border adds to the window.
    func nativeWindowDefaultSize(for window: NSWindow, addedHeight: CGFloat = 0) -> CGSize? {
        let scale = classicScaleMultiplier
        let width = nativeWindowDefaultWidth
        switch window {
        case spectrumWindowController?.window, cavaWindowController?.window,
             audioAnalysisWindowController?.window, networkMonitorWindowController?.window:
            return CGSize(width: width, height: SkinElements.SpectrumWindow.windowSize.height * scale)
        case peppyMeterWindowController?.window:
            return CGSize(width: width, height: (SkinElements.PeppyMeterWindow.windowSize.height * scale).rounded())
        case artWindowController?.window:
            return artWindowController.map { CGSize(width: width, height: $0.defaultHeight(forWidth: width)) }
        case waveformWindowController?.window:
            return CGSize(width: width, height: SkinElements.WaveformWindow.minSize.height * scale)
        case projectMWindowController?.window, plexBrowserWindowController?.window:
            // The height it has at 100%, or more where the screen has the room.
            let size = window === plexBrowserWindowController?.window
                ? ClassicLibraryBrowserWindowController.defaultSize : SkinElements.ProjectM.defaultSize
            let height = min(size.height * scale, sideWindowHeightLimit - addedHeight)
            return CGSize(width: size.width * scale, height: max(size.height, height))
        case sonosWindowController?.window, lyricsWindowController?.window:
            return CGSize(width: width, height: 270 * scale)
        case ripWindowController?.window:
            return CGSize(width: width, height: 400 * scale)
        default:
            return nil
        }
    }

    /// **The least size, in its own chrome, of a NullPlayer-native window at the current UI Size.** The one
    /// table `HostedWindowBorderLayout` keeps `minSize` by. Nil for a window that is not one of them.
    /// `addedHeight` is what a lent border adds to the window.
    func nativeWindowMinimumSize(for window: NSWindow, addedHeight: CGFloat = 0) -> CGSize? {
        if let library = plexBrowserWindowController, library.window === window {
            return minimumFittingScreen(library.minimumSize, addedHeight: addedHeight)
        }
        if let visualizations = projectMWindowController, visualizations.window === window {
            return minimumFittingScreen(visualizations.minimumSize, addedHeight: addedHeight)
        }
        return CenterStackFeature.allCases.first { centerStackFeatureWindow($0).controller?.window === window }
            .map { centerStackMinimumSize(for: $0.kind, addedHeight: addedHeight) }
    }

    /// Whether `window` is the Library or Visualizations, which are resized while closed.
    func isSideWindow(_ window: NSWindow) -> Bool {
        window === plexBrowserWindowController?.window || window === projectMWindowController?.window
    }

    /// **An in-mode skin switch starts every window's placement afresh.** A `.wal` or `.wmz` skin
    /// switch keeps the windows, so without this each reopened "where left" at the previous skin's
    /// frame. The same caches a mode switch drops (`teardownModeDependentWindows`).
    func forgetSkinWindowPlacement() {
        placedFreeFloatingWindows.removeAllObjects()
        windowsAwaitingPlayerShow = nil
        lastPlexBrowserFrame = nil
        lastPlexBrowserFrameWasDocked = false
        lastProjectMFrame = nil
        lastProjectMFrameWasDocked = false
    }

    /// Whether the loaded `.wal` skin registered any settings of its own (Phase 27.3). Safe default
    /// in every other mode, per the mode-guarding rule in CLAUDE.md — the menu asks this before it
    /// offers an entry point, so a skin that registers nothing shows no menu item at all.
    var hasWinampModernSkinSettings: Bool {
        return !(walEngineController?
            .registeredSkinSettings.isEmpty ?? true)
    }

    /// The `.wal` skin's section of the Windows menu: the extra windows it declares, names, and
    /// binds no button to (Defix's two speaker cabinets and its configurator), the items it adds to
    /// Winamp's own Windows menu, and a ClassicPro strip's tabs (B350). In Winamp these live in its
    /// Windows menu; without this they render and are unreachable. Empty in every other mode.
    var winampModernSkinMenuEntries: [WinampModernSkinMenuEntry] {
        return walEngineController?.skinMenuEntries ?? []
    }

    func toggleWinampModernSkinMenuEntry(_ target: WinampModernSkinMenuEntry.Target) {
        walEngineController?.toggleSkinMenuEntry(target)
    }

    /// Whether the loaded skin keeps a ClassicPro tab strip, which **Restore Default Tabs** resets.
    var winampModernHasClassicProTabs: Bool {
        return walEngineController?.classicProTabs != nil
    }

    func restoreWinampModernDefaultTabs() {
        walEngineController?.restoreDefaultClassicProTabs()
    }

    /// Whether the loaded `.wal` skin draws its own About page — the `skin.about.group` Winamp puts
    /// on the "Skin" tab of its About box, which twenty of the measured seventy skins define. Gated
    /// on the mode like every other reader here: Classic and Original have no such page and answer
    /// false, so nothing they show changes.
    var winampModernHasSkinAbout: Bool {
        return walEngineController?.skinAboutContainerID != nil
    }

    /// Open it. The skin's own window, in the skin's own frame — the same one
    /// `TOGGLE guid:{D6201408-…}` reaches from a skin's button.
    @discardableResult
    func showWinampModernSkinAbout() -> Bool {
        return walEngineController?.showSkinAbout() == true
    }

    /// The loaded `.wal` skin's colour themes and the applied one (Phase 32). Safe default in every
    /// other mode, per the mode-guarding rule in CLAUDE.md.
    ///
    /// Four skins with themes — Itemskin, micro, T800, Overdrive_2 — ship no picker of any kind, and
    /// Anexa and ZDL none either: in real Winamp those are picked from Winamp's own preferences
    /// dialog, which is host UI we do not have. The menu built from this is that dialog.
    var winampModernColorThemes: (names: [String], active: String) {
        return walEngineController?.colorThemes ?? ([], "")
    }

    func selectWinampModernColorTheme(_ name: String) {
        walEngineController?.selectColorTheme(name)
    }

    /// The loaded `.wal` skin's Text Size — how large NullPlayer draws its own text on the surfaces it
    /// fills the skin's holders with (the playlist rows and the Media Library, which move together),
    /// plus what `.auto` currently resolves to for the menu entry that shows it. Safe default in every
    /// other mode, per the mode-guarding rule in CLAUDE.md.
    var winampModernTextScale: (scale: WinampModernTextScale, resolvedPercent: Int) {
        guard let controller = walEngineController
        else { return (.auto, 100) }
        return (controller.textScale, controller.resolvedTextPercent)
    }

    func setWinampModernTextScale(_ scale: WinampModernTextScale) {
        walEngineController?.setTextScale(scale)
    }

    /// Whether the loaded skin reserves a box the host can fill with the waveform seeker, and
    /// whether the user has it switched on (BB18). Safe defaults in every other mode, per CLAUDE.md's
    /// rule that a mode-specific feature is guarded at all three layers.
    var winampModernWaveformSeeker: (declared: Bool, enabled: Bool) {
        guard let controller = walEngineController
        else { return (false, false) }
        return (controller.declaresWaveformSeeker, controller.waveformSeekerEnabled)
    }

    func setWinampModernWaveformSeekerEnabled(_ enabled: Bool) {
        walEngineController?
            .setWaveformSeekerEnabled(enabled)
    }

    /// What paints the loaded `.wal` skin's `<vis>` boxes — Winamp's own analyzer and oscilloscope,
    /// or one of NullPlayer's (B53). Safe default in every other mode, per CLAUDE.md's rule that a
    /// mode-specific feature is guarded at all three layers.
    var winampModernSpectrumAnalyzer: WinampModernSpectrumAnalyzer {
        guard let controller = walEngineController
        else { return .skin }
        return controller.spectrumAnalyzer
    }

    /// Whether the loaded skin draws a `<vis>` at all — Defix declares none, and an engine picker
    /// over a skin with no box to paint would be a control for nothing.
    var winampModernHasVisualizationBox: Bool {
        guard let controller = walEngineController
        else { return false }
        return controller.hasVisualizationBox
    }

    /// The controls belonging to whatever is painting the skin's `<vis>` box — Cava's own menu,
    /// vis_classic's profile catalogue — or nil for the skin's own analyzer, whose options are
    /// `<vis>` attributes and live with the box.
    func winampModernSpectrumAnalyzerMenus() -> [(suite: WinampModernSpectrumAnalyzer, menu: NSMenu)] {
        guard let controller = walEngineController
        else { return [] }
        return controller.spectrumAnalyzerMenus()
    }

    /// Repaint the loaded skin's `<vis>` boxes now — for a setting that changes how they draw without
    /// changing anything the visualization clock watches (Sensitivity, B53). A paused player has no
    /// clock running at all, so without this the new gain would not show until the music restarted.
    func repaintWinampModernVisualization() {
        walEngineController?.repaintVisualization()
    }

    func setWinampModernSpectrumAnalyzer(_ suite: WinampModernSpectrumAnalyzer) {
        walEngineController?.setSpectrumAnalyzer(suite)
    }

    /// The engine and the mode for the loaded skin's unhosted `{0000000A}` panes, which carry a
    /// selection of their own (BB9). Mode-guarded like everything else here.
    func setWinampModernVisualizationHolderEngine(_ suite: WinampModernSpectrumAnalyzer) {
        walEngineController?
            .setVisualizationHolderEngine(suite)
    }

    func setWinampModernVisualizationHolderMode(_ mode: WasabiVisualizationMode) {
        walEngineController?
            .setVisualizationHolderMode(mode)
    }

    /// Whether there is a loaded `.wal` skin whose colours could be overridden (B146). Safe default in
    /// every other mode, per the mode-guarding rule in CLAUDE.md — Classic and Original have no
    /// `WasabiPalette` to override, and the menu asks this before it offers the entry point.
    var canEditWinampModernSkinColors: Bool {
        return walEngineController?.currentPalette != nil
    }

    /// The colours the user has set by hand for the loaded skin under the theme applied now, and the
    /// name of that theme. Safe defaults in every other mode.
    var winampModernPaletteOverrides: (overrides: [WasabiPalette.Role: NSColor], theme: String) {
        guard let controller = walEngineController
        else { return ([:], "") }
        return (controller.paletteOverrides, controller.activeThemeName)
    }

    func setWinampModernPaletteOverride(_ color: NSColor?, for role: WasabiPalette.Role) {
        walEngineController?.setPaletteOverride(color, for: role)
    }

    func resetWinampModernPaletteOverrides() {
        walEngineController?.resetAllPaletteOverrides()
    }

    /// Open the per-skin colour overrides panel.
    func showWinampModernSkinColors() {
        walEngineController?.showSkinColors()
    }

    /// Open the list of settings the skin registered but bound no control to.
    func showWinampModernSkinSettings() {
        walEngineController?.showSkinSettings()
    }

    @discardableResult
    private func routeWinampModernSurface(_ kind: WinampModernComponentKind, toggle: Bool,
                                          restoredFrame: NSRect? = nil) -> Bool {
        guard let coordinator = winampModernSurfaces, coordinator.handles(kind) else { return false }
        coordinator.reveal(kind, toggle: toggle, restoredFrame: restoredFrame)
        notifyMainWindowVisibilityChanged()
        postLayoutChangeNotification()
        return true
    }

    /// Put away NullPlayer's own playlist, equalizer or library when the skin now on screen draws
    /// that surface itself.
    ///
    /// Ours is a *fallback* — `routeSkinSurface` gives the skin's own copy the toggle first. But the
    /// fallback is decided at the moment a window is opened, and the skin can change underneath it:
    /// loading a `.wmz` with no equaliser of its own opens ours, and switching from there to one
    /// that has an equaliser (164 of the 180 corpus archives do) left our window standing beside the
    /// skin's. Reported on `xsn_sports` as two equalizer windows.
    ///
    /// A family calls it on every skin presentation (`.wmz` today), so it is the skin *currently*
    /// loaded that decides, and it closes rather than destroys: the window keeps its frame for the
    /// next skin that needs it.
    func dismissFallbackSurfacesTheSkinProvides() {
        guard let router = skinSurfaceRouter else { return }
        var closed = false
        for (surface, window) in [(SkinSurface.playlist, playlistWindowController?.window),
                                  (SkinSurface.equalizer, equalizerWindowController?.window),
                                  (SkinSurface.library, plexBrowserWindowController?.window)] {
            guard router.drawsSurface(surface), let window, window.isVisible else { continue }
            // Keep where the user left the library, so the next skin that needs ours reopens it
            // there (as `classicTogglePlexBrowser` does before hiding it).
            if surface == .library { rememberPlexBrowserFrame() }
            window.orderOut(nil)
            // Ordering the library out posts no occlusion change, so its Cava backdrop would keep
            // analysing for a hidden window (as `togglePlexBrowser` reconciles it).
            if surface == .library { plexBrowserWindowController?.refreshLibraryBackdrop() }
            closed = true
        }
        guard closed else { return }
        notifyMainWindowVisibilityChanged()
        postLayoutChangeNotification()
    }

    @discardableResult
    func routeWinampModernHostedWindow(_ id: WinampModernHostedWindowID, toggle: Bool,
                                       restoredFrame: NSRect? = nil) -> Bool {
        guard !isPerformingWinampModernHostedFallback,
              let controller = winampModernHostedController,
              controller.handlesHostedWindow(id) else { return false }

        let wasVisible = controller.isHostedWindowVisible(id)
        let wasMaterialized = controller.hostedWindow(ifMaterialized: id) != nil
        if !toggle || !wasVisible {
            if let window = controller.hostedWindow(materializing: id) {
                markModeDependentWindow(window)
                if let kind = centerStackKind(for: id) {
                    applyCenterStackSizingConstraints(window, kind: kind)
                    let keepsLeftFrame = reopensWhereLeft(window)
                    if let restoredFrame, restoredFrame != .zero {
                        applyRestoredCenterStackFrame(restoredFrame, to: window, kind: kind)
                    } else if !keepsLeftFrame {
                        if !wasMaterialized { applyHostedWindowDefaultWidth(window) }
                        positionSubWindow(window)
                    }
                } else if let restoredFrame, restoredFrame != .zero {
                    window.setFrame(restoredFrame, display: false)
                }
            }
            _ = controller.showHostedWindow(id)
            applyAlwaysOnTopToWindow(controller.hostedWindow(ifMaterialized: id))
            if ProcessInfo.processInfo.environment["WINAMP_MODERN_PLACE_TRACE"] == "1" {
                NSLog("[place/hosted] \(id) afterShow=\(NSStringFromRect(controller.hostedWindow(ifMaterialized: id)?.frame ?? .zero)) main=\(NSStringFromRect(mainWindowController?.window?.frame ?? .zero))")
            }
        } else {
            _ = controller.toggleHostedWindow(id)
        }
        return true
    }

    /// A hosted window opens as wide as the player it docks under — the rule the equalizer has
    /// followed in every UI mode, now shared by the rest of the stack: Cava, the spectrum analyzer,
    /// Flow, the analyzer, the waveform, PeppyMeter. It applies in both directions, so a wide `.wal`
    /// player pulls them out and a narrow one (Anaheim and its kind) pulls them in, and the stack
    /// reads as one column under the player rather than a ragged edge on either side.
    ///
    /// First materialization only, so a window the user has since resized is never snapped back.
    private func applyHostedWindowDefaultWidth(_ window: NSWindow) {
        guard let mainWindow = mainWindowController?.window else { return }
        // The skin frame's own resize limits still win: a frame that cannot be drawn at the player's
        // width keeps the nearest size it can draw, rather than being set and bounced back by the
        // resize handler.
        let frame = WindowManager.winampModernHostedOpeningFrame(
            window.frame,
            mainFrame: mainWindow.frame,
            width: nativeWindowDefaultWidth,
            minimumWidth: window.contentMinSize.width,
            maximumWidth: max(window.contentMaxSize.width, window.contentMinSize.width))
        guard frame != window.frame else { return }
        window.setFrame(frame, display: false)
    }

    /// The width rule above, as arithmetic: pure, so it can be exercised without a window server.
    /// Returns `frame` unchanged whenever the rule does not apply.
    static func winampModernHostedOpeningFrame(_ frame: NSRect,
                                               mainFrame: NSRect,
                                               width preferred: CGFloat? = nil,
                                               minimumWidth: CGFloat,
                                               maximumWidth: CGFloat) -> NSRect {
        guard mainFrame.width > 0 else { return frame }
        let width = max(min(preferred ?? mainFrame.width, maximumWidth), minimumWidth)
        guard width > 0, width != frame.width else { return frame }
        var matched = frame
        matched.size.width = width
        matched.origin.x = mainFrame.minX
        return matched
    }

    func hostedWindowVisibilityDidChange(id: WinampModernHostedWindowID, visible: Bool,
                                         transitionFrame: NSRect) {
        // The Studio's session follows a real show or hide; a skin teardown reports neither.
        if id == .equalizerStudio { EqualizerStudioSession.shared.hostVisibilityDidChange(visible) }
        // No slide-up on close (B158): a hosted window reopens where it was left, so sliding the
        // window below into its spot put the reopened one exactly over it. Same rule as
        // `handleCenterStackWindowWillClose` for `.wal` and `.wmz`.
        notifyMainWindowVisibilityChanged()
        _ = tightenClassicCenterStackIfNeeded()
        postLayoutChangeNotification()
        updateDockedChildWindows()
    }

    // MARK: - Re-homing NullPlayer's own windows across a `.wal` skin change

    /// The standalone window a hosted id falls back to, whether or not it is on screen. Read
    /// directly rather than through `isCavaVisible` and its siblings, which answer for the *hosted*
    /// route first and would report the incoming skin's unopened window instead of this one.
    private func classicHostedFallbackWindow(for id: WinampModernHostedWindowID) -> NSWindow? {
        switch id {
        case .spectrum: return spectrumWindowController?.window
        case .equalizer: return equalizerWindowController?.window
        case .cava: return cavaWindowController?.window
        case .sonos: return sonosWindowController?.window
        case .rip: return ripWindowController?.window
        case .lyrics: return lyricsWindowController?.window
        case .flow: return networkMonitorWindowController?.window
        case .peppyMeter: return peppyMeterWindowController?.window
        case .art: return artWindowController?.window
        case .audioAnalysis: return audioAnalysisWindowController?.window
        case .waveform: return waveformWindowController?.window
        case .projectM: return projectMWindowController?.window
        case .equalizerStudio: return equalizerStudioWindow
        }
    }

    /// Which of NullPlayer's own feature windows are open right now, in either chrome. Captured by
    /// the `.wal` controller immediately *before* it tears a skin down.
    func openWinampModernHostedWindowIDs() -> Set<WinampModernHostedWindowID> {
        guard uiMode.controllerFamily == .winampModern else { return [] }
        return Set(WinampModernHostedWindowID.allCases.filter { id in
            winampModernHostedController?.isHostedWindowVisible(id) == true
                || classicHostedFallbackWindow(for: id)?.isVisible == true
        })
    }

    /// Re-ask the route for each of those windows now that a different skin is up.
    ///
    /// A skin switch is not a fresh launch: the outgoing skin's hosted windows are torn down with it,
    /// but a window that fell back to NullPlayer's own chrome is a plain `NSWindow` nothing touches,
    /// so it simply stayed there — wearing the fallback under a skin that hosts it perfectly well
    /// from a cold start. This closes it and opens the skin-framed one instead (and the reverse: a
    /// hosted window whose new skin has no usable frame comes back as the fallback rather than
    /// vanishing).
    ///
    /// Called only from the `.wal` controller, and gated on the mode besides: no other UI family
    /// runs a line of it.
    func rehomeWinampModernHostedWindows(_ ids: Set<WinampModernHostedWindowID>) {
        guard uiMode.controllerFamily == .winampModern, !ids.isEmpty,
              let controller = winampModernHostedController else { return }
        for id in WinampModernHostedWindowID.allCases where ids.contains(id) {
            let fallbackIsUp = classicHostedFallbackWindow(for: id)?.isVisible == true
            guard controller.handlesHostedWindow(id) else {
                // The new skin cannot host it. Whatever the old one did, the fallback is the answer.
                if !fallbackIsUp { showClassicHostedWindowForWinampModern(id, showOnly: true) }
                continue
            }
            // Close the standalone first — the two must never be up at once — through the classic
            // toggle, which is what stops its rendering and slides the stack back up behind it.
            if fallbackIsUp { showClassicHostedWindowForWinampModern(id, showOnly: false) }
            routeWinampModernHostedWindow(id, toggle: false)
        }
    }

    /// Whether each routed surface — playlist, library, equalizer — is open right now, captured by
    /// the `.wal` controller immediately *before* a skin switch tears the outgoing skin down.
    ///
    /// A skin switch must neither open nor close these windows, but each skin decides its own
    /// containers' visibility at load (`default_visible`, or what the user last did *in that skin*),
    /// so a library open under one skin came up closed under the next. An embedded surface is part
    /// of the player window and has no state of its own to carry, so it is left out; so is an
    /// equalizer on the hosted-window route, which `rehomeWinampModernHostedWindows` already carries.
    ///
    /// Empty unless a `.wal` skin is already up — a mode switch into `.wal` and the launch load are
    /// not skin switches. A mode switch passes its own snapshot to `restoreWinampModernSurfaceVisibility`
    /// from `recreateModeDependentLayout` instead.
    func winampModernSurfaceVisibility() -> [WinampModernComponentKind: Bool] {
        guard uiMode.controllerFamily == .winampModern, let coordinator = winampModernSurfaces else { return [:] }
        var states: [WinampModernComponentKind: Bool] = [:]
        for kind in [WinampModernComponentKind.playlist, .library, .equalizer] {
            if coordinator.handles(kind) {
                guard !coordinator.isEmbedded(kind) else { continue }
                states[kind] = coordinator.isSurfaceVisible(kind)
            } else {
                if kind == .equalizer { continue }
                states[kind] = classicSurfaceWindow(kind)?.isVisible == true
            }
        }
        return states
    }

    /// Put the routed surfaces back the way `winampModernSurfaceVisibility` found them, now that
    /// the incoming skin is up and has opened whatever *it* opens at load. Called from the `.wal`
    /// controller after `rehomeWinampModernHostedWindows`, and from a mode-switch rebuild.
    ///
    /// Takes any of the three kinds: an embedded surface or a hosted-window equalizer is never
    /// closed here, so a caller need not filter them out the way the skin-switch capture does.
    func restoreWinampModernSurfaceVisibility(_ states: [WinampModernComponentKind: Bool]) {
        guard uiMode.controllerFamily == .winampModern, !states.isEmpty,
              let coordinator = winampModernSurfaces else { return }
        for (kind, wasOpen) in states {
            let skinOwned = coordinator.handles(kind)
            // The outgoing skin had no surface of its own, so NullPlayer's window is still up — a
            // plain `NSWindow` the teardown never touched. The two must never be up at once.
            if skinOwned, classicSurfaceWindow(kind)?.isVisible == true {
                showClassicSurfaceForWinampModern(kind, showOnly: false)
            }
            let isOpen: Bool
            switch kind {
            case .playlist: isOpen = isPlaylistVisible
            case .library: isOpen = isPlexBrowserVisible
            default: isOpen = isEqualizerVisible
            }
            // A page inside the skin's own window is not opened either: which page an SUI shows is
            // the skin's call, and opening one would reopen a ClassicPro tab the user closed (B350).
            if wasOpen, !isOpen, !coordinator.isEmbeddedPage(kind) {
                switch kind {
                case .playlist: showPlaylist()
                case .library: showPlexBrowser()
                default: showEqualizer()
                }
            } else if !wasOpen, isOpen, skinOwned, !coordinator.isEmbedded(kind) {
                // The incoming skin opened its own at load; the user had it closed.
                coordinator.closeCarriedOver(kind)
                notifyMainWindowVisibilityChanged()
                postLayoutChangeNotification()
            }
        }
    }

    /// NullPlayer's own window for a routed surface — the one the classic fallback shows.
    private func classicSurfaceWindow(_ kind: WinampModernComponentKind) -> NSWindow? {
        switch kind {
        case .playlist: return playlistWindowController?.window
        case .library: return plexBrowserWindowController?.window
        case .equalizer: return equalizerWindowController?.window
        default: return nil
        }
    }

    /// The materializer's deterministic fallback. The recursion guard makes the existing public
    /// paths construct exactly their old standalone controllers without consulting the failed route.
    func showClassicHostedWindowForWinampModern(_ id: WinampModernHostedWindowID, showOnly: Bool) {
        guard !isPerformingWinampModernHostedFallback else { return }
        isPerformingWinampModernHostedFallback = true
        defer { isPerformingWinampModernHostedFallback = false }
        switch id {
        case .spectrum: showOnly ? showSpectrum() : toggleSpectrum()
        case .equalizer: showOnly ? showEqualizer() : classicToggleEqualizer()
        case .cava: showOnly ? showCava() : toggleCava()
        case .sonos: showOnly ? showSonos() : toggleSonos()
        case .rip: showOnly ? showRip() : toggleRip()
        case .lyrics: showOnly ? showLyrics() : toggleLyrics()
        case .flow: showOnly ? showNetworkMonitor() : toggleNetworkMonitor()
        case .peppyMeter: showOnly ? showPeppyMeter() : togglePeppyMeter()
        case .art: showOnly ? showArt() : toggleArt()
        case .audioAnalysis: showOnly ? showAudioAnalysis() : toggleAudioAnalysis()
        case .waveform: showOnly ? showWaveform() : toggleWaveform()
        case .projectM: showOnly ? showProjectM(routeToSkin: false) : toggleLocalProjectMWindow()
        case .equalizerStudio: showOnly ? showEqualizerStudio() : toggleEqualizerStudio()
        }
    }

    /// Repaint every `.wal` surface — an EQ preset, a theme, or a queue change made anywhere.
    func refreshWinampModernSurfaces() {
        winampModernSurfaces?.surfaceContentDidChange()
        equalizerWindowController?.window?.contentView?.needsDisplay = true
        equalizerWindow?.contentView?.markSubtreeForDisplayAndLayout()
    }

    /// The classic fallback's only entry point, called *by* the coordinator when a skin offers no
    /// surface of its own. It deliberately bypasses the public `show*`/`toggle*` above: those consult
    /// the coordinator, which would route straight back here.
    func showClassicSurfaceForWinampModern(_ kind: WinampModernComponentKind, showOnly: Bool) {
        switch kind {
        case .playlist: showOnly ? showPlaylist() : classicTogglePlaylist()
        case .equalizer: showOnly ? showEqualizer() : classicToggleEqualizer()
        case .library: showOnly ? showPlexBrowser() : classicTogglePlexBrowser()
        case .video: showOrToggleLocalVideoWindow(showOnly: showOnly)
        // Bypassing the routing on purpose: the coordinator only calls this when the skin has no
        // visualization window of its own, and re-entering would route straight back here.
        case .visualization: showOnly ? showProjectM(routeToSkin: false) : toggleLocalProjectMWindow()
        default: break
        }
    }

    // MARK: - Video in a `.wal` skin's own window (B20)

    /// Hand the video output to the loaded skin's video window and open it. False for every other
    /// mode, and for a `.wal` skin that declares no video window of its own — which is what leaves
    /// `VideoPlayerWindowController`'s own window in charge exactly as before.
    ///
    /// Casting is not a caller: every `play*` entry point returns *before* reaching the video
    /// controller when a cast device is active, so a cast never resurrects a local window, skin-owned
    /// or not.
    @discardableResult
    func hostVideoOutputInWinampModernSkin() -> Bool {
        guard uiMode.controllerFamily == .winampModern else { return false }
        return (mainWindowController as? WinampModernMainWindowController)?.hostVideoOutput() ?? false
    }

    /// A play call's reveal: the loaded `.wmz` or `.wal` skin's own video window, opened and given
    /// key focus. False for every other mode, and for a skin with no video window of its own.
    @discardableResult
    func hostVideoOutputInSkin() -> Bool {
        if uiMode.controllerFamily == .wmp {
            return (mainWindowController as? WMPMainWindowController)?
                .revealSkinSurface(.video, activate: true) ?? false
        }
        return hostVideoOutputInWinampModernSkin()
    }

    /// Put the skin's video window away (`autoclose="1"`). False when there is none showing.
    @discardableResult
    func hideWinampModernVideoSurface() -> Bool {
        guard uiMode.controllerFamily == .winampModern else { return false }
        return (mainWindowController as? WinampModernMainWindowController)?.hideVideoSurfaceWindow() ?? false
    }

    /// Escape on a parked film: shut the skin's own video window. False under `.wmz` and for a
    /// `.wal` video tab, which have no window of their own to shut.
    @discardableResult
    func closeWinampModernVideoWindow() -> Bool {
        guard uiMode.controllerFamily == .winampModern else { return false }
        return (mainWindowController as? WinampModernMainWindowController)?.closeVideoSurfaceWindow() ?? false
    }

    /// Unpark the video output from the skin's box — the picture is finished with, and the child
    /// window must stop hanging off a skin window that may be torn down next.
    func detachWinampModernVideoOutput() {
        guard uiMode.controllerFamily == .winampModern else { return }
        (mainWindowController as? WinampModernMainWindowController)?.detachVideoOutput()
    }

    /// `VID_1X` / `VID_2X` — size the skin's video window from the stream's own dimensions.
    @discardableResult
    func sizeWinampModernVideoSurface(toNativeMultiple multiple: CGFloat) -> Bool {
        guard uiMode.controllerFamily == .winampModern else { return false }
        return (mainWindowController as? WinampModernMainWindowController)?
            .sizeVideoSurface(toNativeMultiple: multiple) ?? false
    }

    /// The classic fallback for `.visualization`: NullPlayer's own visualization window, toggled
    /// without consulting the coordinator that asked for it.
    private func toggleLocalProjectMWindow() {
        if let controller = projectMWindowController, controller.window?.isVisible == true {
            rememberProjectMFrame()
            controller.stopRenderingForHide()
            controller.window?.orderOut(nil)
        } else {
            showProjectM(routeToSkin: false)
        }
        postLayoutChangeNotification()
        updateDockedChildWindows()
    }

    /// The classic fallback for `.video`: NullPlayer's own video window, and only when a video is
    /// actually loaded. A skin button asking for a video window when nothing is playing must not open
    /// a black rectangle — that is the same rule `VID_FS` has followed since Phase 39.
    private func showOrToggleLocalVideoWindow(showOnly: Bool) {
        guard let controller = videoPlayerWindowController, controller.currentTitle != nil else { return }
        if !showOnly, controller.isVideoOutputVisible {
            controller.window?.orderOut(nil)
            return
        }
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
    }

    func showPlaylist(at restoredFrame: NSRect? = nil) {
        if showSkinSurfaceOrHold(.playlist, restoredFrame: restoredFrame, reopen: { [weak self] in self?.showPlaylist(at: restoredFrame) }) { return }
        let isNewWindow = playlistWindowController == nil
        if isNewWindow {
            switch auxiliaryControllerStyle {
            case .nullPlayerModern:
                playlistWindowController = ModernPlaylistWindowController()
            case .classic, .wmp:
                playlistWindowController = PlaylistWindowController()
            }
        }
        markModeDependentWindow(playlistWindowController?.window)

        // Position BEFORE showing (unless restoring from saved state)
        if let playlistWindow = playlistWindowController?.window {
            applyCenterStackSizingConstraints(playlistWindow, kind: .playlist)
            let keepsLeftFrame = reopensWhereLeft(playlistWindow)
            if let frame = restoredFrame, frame != .zero {
                applyRestoredCenterStackFrame(frame, to: playlistWindow, kind: .playlist)
            } else if !keepsLeftFrame {
                // By design: always reset to default when showing without a saved frame.
                // This keeps the window snapped below main whenever the user opens it fresh,
                // even if it was previously resized. Stretch state is intentionally not persisted
                // across hide/show toggles.
                if auxiliaryControllerStyle == .nullPlayerModern {
                    applyDefaultCenterStackFrameForCurrentHT(playlistWindow, kind: .playlist)
                } else {
                    (playlistWindowController as? PlaylistWindowController)?.resetToDefaultFrame()
                }
                positionSubWindow(playlistWindow)
            }
            NSLog("showPlaylist: window frame = \(playlistWindow.frame)")
        }
        
        playlistWindowController?.showWindow(nil)
        playlistWindowController?.window?.makeKeyAndOrderFront(nil)
        applyAlwaysOnTopToWindow(playlistWindowController?.window)
        notifyMainWindowVisibilityChanged()
        postLayoutChangeNotification()
    }

    var isPlaylistVisible: Bool {
        if let shown = skinSurfaceVisibility(.playlist) { return shown }
        return playlistWindowController?.window?.isVisible == true
    }

    func togglePlaylist() {
        if routeSkinSurface(.playlist, toggle: true) { return }
        classicTogglePlaylist()
    }

    private func classicTogglePlaylist() {
        if let controller = playlistWindowController,
           let window = controller.window,
           window.isVisible {
            let closingFrame = window.frame
            window.orderOut(nil)
            slideUpWindowsBelow(closingFrame: closingFrame)
        } else {
            showPlaylist()
        }
        notifyMainWindowVisibilityChanged()
        _ = tightenClassicCenterStackIfNeeded()
        postLayoutChangeNotification()
        updateDockedChildWindows()
    }
    
    func showEqualizer(at restoredFrame: NSRect? = nil) {
        if showSkinSurfaceOrHold(.equalizer, restoredFrame: restoredFrame, reopen: { [weak self] in self?.showEqualizer(at: restoredFrame) }) { return }
        // The skin owns no equalizer, so NullPlayer's goes inside the skin's own frame when one
        // qualifies (B55) and into the standalone window below when none does.
        if routeWinampModernHostedWindow(.equalizer, toggle: false, restoredFrame: restoredFrame) { return }
        let isNewWindow = equalizerWindowController == nil
        if isNewWindow {
            switch auxiliaryControllerStyle {
            case .nullPlayerModern:
                equalizerWindowController = ModernEQWindowController()
            case .classic, .wmp:
                equalizerWindowController = EQWindowController()
            }
        }
        markModeDependentWindow(equalizerWindowController?.window)
        
        // Position BEFORE showing (unless restoring from saved state)
        if let eqWindow = equalizerWindowController?.window {
            applyCenterStackSizingConstraints(eqWindow, kind: .equalizer)
            let keepsLeftFrame = reopensWhereLeft(eqWindow)
            if let frame = restoredFrame, frame != .zero {
                applyRestoredCenterStackFrame(frame, to: eqWindow, kind: .equalizer)
            } else if !keepsLeftFrame {
                if isNewWindow {
                    applyDefaultCenterStackFrameForCurrentHT(eqWindow, kind: .equalizer)
                }
                if uiMode.controllerFamily == .classic, let mainWindow = mainWindowController?.window {
                    insertClassicEqualizerBelowMain(eqWindow, mainWindow: mainWindow)
                } else {
                    positionSubWindow(eqWindow)
                }
            }
        }
        
        equalizerWindowController?.showWindow(nil)
        applyAlwaysOnTopToWindow(equalizerWindowController?.window)
        notifyMainWindowVisibilityChanged()
        postLayoutChangeNotification()
    }

    var isEqualizerVisible: Bool {
        if let shown = skinSurfaceVisibility(.equalizer) { return shown }
        if winampModernHostedController?.handlesHostedWindow(.equalizer) == true {
            return winampModernHostedController?.isHostedWindowVisible(.equalizer) == true
        }
        return equalizerWindowController?.window?.isVisible == true
    }

    /// False only for a `.wal` skin that draws its equalizer inside the player (B253).
    var isEqualizerMenuToggleable: Bool {
        winampModernSurfaces?.isMenuToggleable(.equalizer) ?? true
    }

    /// The equalizer's native window, whichever of the three routes owns it. An equalizer the *skin*
    /// draws has no NullPlayer window at all, so this is nil for it — as it is for every other
    /// skin-owned surface.
    var equalizerWindow: NSWindow? {
        if winampModernHostedController?.handlesHostedWindow(.equalizer) == true {
            return winampModernHostedController?.hostedWindow(ifMaterialized: .equalizer)
        }
        return equalizerWindowController?.window
    }

    /// NullPlayer's own window for `surface` (the playlist, the library, the equalizer), nil for none.
    func nativeWindow(for surface: SkinSurface) -> NSWindow? {
        switch surface {
        case .playlist: return playlistWindowController?.window
        case .library: return plexBrowserWindowController?.window
        case .equalizer: return equalizerWindow
        case .video: return nil
        }
    }

    func toggleEqualizer() {
        if routeSkinSurface(.equalizer, toggle: true) { return }
        if routeWinampModernHostedWindow(.equalizer, toggle: true) { return }
        classicToggleEqualizer()
    }

    private func classicToggleEqualizer() {
        if let controller = equalizerWindowController,
           let window = controller.window,
           window.isVisible {
            let closingFrame = window.frame
            window.orderOut(nil)
            slideUpWindowsBelow(closingFrame: closingFrame)
        } else {
            showEqualizer()
        }
        notifyMainWindowVisibilityChanged()
        _ = tightenClassicCenterStackIfNeeded()
        postLayoutChangeNotification()
        updateDockedChildWindows()
    }
    
    // MARK: - Winamp Modern window tiling (B56)

    /// A tiler anchored on the player's current frame, over the screen it is on.
    func winampModernTiler() -> WinampModernTiler? {
        guard let player = winampModernHostedController?.playerSnapFrame ?? mainWindowController?.window.map(dockingFrame(of:)),
              let region = (mainWindowController?.window?.screen ?? NSScreen.main)?.visibleFrame
        else { return nil }
        return WinampModernTiler(playerFrame: player, region: region)
    }

    /// Every player window currently on screen, for a caller that must not land on one.
    func occupiedWindowFrames(excluding excluded: NSWindow? = nil) -> [NSRect] {
        allWindows().compactMap { window in
            guard window !== excluded else { return nil }
            let frame = dockingFrame(of: window)
            return frame.isEmpty ? nil : frame
        }
    }

    /// Every screen's visible frame, in the coordinate space window frames are already in.
    func visibleScreenFrames() -> [NSRect] {
        NSScreen.screens.map(\.visibleFrame)
    }

    /// Where `window` has to move to be reachable, or `nil` if it already is.
    ///
    /// The fallback for every path that would otherwise leave a window at whatever origin it happens
    /// to have — which, when that path is running at all, is usually an origin off the display.
    /// Judged by the visible edges (`dockingFrame(of:)`): an AIMP window snapped flush to a screen
    /// edge has its shadow margin past it, and is where the user put it.
    func rescuedOrigin(for window: NSWindow) -> NSPoint? {
        let screens = visibleScreenFrames()
        let insets = dockingInsets(of: window)
        let frame = DockingGeometry.dockingFrame(window.frame, insets: insets)
        guard !WindowPlacement.isReachable(frame, screens: screens) else { return nil }
        guard let host = WindowPlacement.hostScreen(for: frame, screens: screens)
                ?? (window.screen ?? NSScreen.main)?.visibleFrame
        else { return nil }
        return DockingGeometry.windowFrame(forDockingFrame: WindowPlacement.rescued(frame, into: host), insets: insets).origin
    }

    /// The first tiling slot that is clear of `occupied` — how a window opened *after* the initial
    /// arrangement joins it without disturbing anything already placed. Walks the same slot sequence
    /// `arrangeWinampModernWindows` uses, so a window opened later lands where the arrangement would
    /// have put it — except that a slot landing on a window restarts the walk flush under that
    /// window, so a window taller than the one opening cannot push it a gap further down (B157).
    ///
    /// Never answers `nil` for want of a free slot. Both call sites treat `nil` as "leave the window
    /// where it is", and where it is may be off screen — that is the state this whole path exists to
    /// prevent. When the walk finds no clear slot the last one is rescued onto the region and
    /// returned: an overlapping window the user can drag apart, rather than an invisible one.
    func tiledOrigin(for size: NSSize, avoiding occupied: [NSRect]) -> NSPoint? {
        guard var tiler = winampModernTiler() else { return nil }
        var tried: [NSRect] = []
        for _ in 0..<64 {
            let slot = tiler.nextSlot(for: size)
            tried.append(WindowPlacement.rescued(slot, into: tiler.region))
            let hits = occupied.filter { $0.intersects(slot) }
            if hits.isEmpty { return slot.origin }
            if slot.minX + size.width >= tiler.region.maxX && slot.minY <= tiler.region.minY {
                break
            }
            tiler.skip(past: hits)
        }
        guard let first = tried.first else { return nil }
        // Nothing is clear, so take whichever candidate covers least — every slot the walk tried and
        // the region's four corners. Rescuing the *last* slot instead parked New_Night's 806pt
        // browser on the player and its colour-theme list.
        return tiler.leastCovered(first, Array(tried.dropFirst()) + tiler.corners(for: size),
                                 among: occupied).origin
    }

    /// The materialized hosted windows, for the arrangement sweep to lay out alongside the skin's own.
    func winampModernHostedWindowsForArrangement() -> [NSWindow] {
        winampModernHostedController?.materializedHostedWindows.map(\.window) ?? []
    }

    /// Lay out the loaded `.wal` skin's windows in one sweep. No-op in every other mode.
    ///
    /// Called once launch has settled — the first moment the player's final frame and every window's
    /// final size are known, which is the moment the arrangement can be computed at all.
    func arrangeWinampModernWindows() {
        guard uiMode.controllerFamily == .winampModern else { return }
        winampModernHostedController?.arrangeWindows()
    }

    /// Position a sub-window (EQ, Playlist, Spectrum, or Waveform) in the vertical stack.
    /// Fills the first gap between visible stack windows if one exists,
    /// otherwise positions below the lowest visible window in the stack.
    /// Windows already placed once in a WMP or `.wal` session.
    private let placedFreeFloatingWindows = NSHashTable<NSWindow>.weakObjects()

    /// Whether a reopen keeps the frame the user left the window at, instead of re-stacking it.
    ///
    /// The centre stack is Classic and Original's, whose windows have fixed sizes and shapes. In WMP
    /// and `.wal` these windows float free, so only the first open in a session is placed; every
    /// reopen after that is where the user left it. Registers the window, so call it once per show,
    /// before any branch — a launch restore counts as the first placement.
    private func reopensWhereLeft(_ window: NSWindow) -> Bool {
        guard uiMode.controllerFamily.hostsForeignSkin else { return false }
        if placedFreeFloatingWindows.contains(window) { return true }
        placedFreeFloatingWindows.add(window)
        return false
    }

    /// The host just tiled `window` onto the frame it now has, so a closed window whose remembered
    /// frame lies under it has lost that spot and is placed afresh on its next open (B154).
    ///
    /// "Reopens where left" assumes the spot is still the closed window's. The tiler only avoids
    /// windows on screen, so it hands a closed window's slot to the next window that opens — measured
    /// on Sony_Walkman, the equalizer reopened exactly over the playlist that took its slot. Only a
    /// host placement calls this, never a drag, so a window the user left overlapping on purpose
    /// keeps its frame. `.wal` only; WMP shares `reopensWhereLeft` and keeps the rule unchanged.
    func releaseClosedWindowSlots(under window: NSWindow) {
        guard uiMode.controllerFamily == .winampModern else { return }
        let frame = window.frame
        for closed in placedFreeFloatingWindows.allObjects
        where closed !== window && !closed.isVisible && !closed.isMiniaturized
            && closed.frame.intersects(frame) {
            placedFreeFloatingWindows.remove(closed)
        }
        winampModernHostedController?.releaseClosedContainerSlots(under: frame, except: window)
    }

    private func positionSubWindow(_ window: NSWindow, preferBelowEQ: Bool = false) {
        guard let mainWindow = mainWindowController?.window else { return }
        
        if let kind = centerStackWindowKind(for: window) {
            applyCenterStackSizingConstraints(window, kind: kind)
        }

        // Winamp Modern has no center stack for this to scan — the skin's windows belong to no
        // column and are any size — so a hosted window joins the tiling instead. Everything below is
        // the Classic/Original stack, untouched.
        //
        // **`.wmz` is in the same branch, and had to be (W217).** The Classic stack below opens each
        // window under the lowest one already open and clamps nothing, so in WMP mode — where the
        // skin owns the player and our own surfaces are what opens here — the fourth window down was
        // measured at the screen bottom, the fifth entirely below it and the sixth 200pt past that
        // (`Halo 2`, 1800x1130 visible: CAVA at the edge, Audio Analyzer and Flow off it). Those
        // windows are borderless in this mode and there is nothing left on screen to drag them back
        // by. The tiler this branch uses clamps every slot onto the visible frame on both axes, which
        // is the protection the Classic path has never had and does not need — its stack is a layout
        // the user has arranged their desktop around.
        if uiMode.controllerFamily.hostsForeignSkin {
            // `tiledOrigin` now only declines when there is no player window or screen to tile
            // against at all; the reachability fallback covers that, so no path here can leave a
            // window at an off-screen origin.
            if let origin = tiledOrigin(for: window.frame.size,
                                        avoiding: occupiedWindowFrames(excluding: window))
                ?? rescuedOrigin(for: window) {
                isSnappingWindow = true
                window.setFrameOrigin(origin)
                isSnappingWindow = false
                releaseClosedWindowSlots(under: window)
                if uiMode.controllerFamily.placeTrace.isOn {
                    NSLog("[place/tile] hosted %@", NSStringFromRect(window.frame))
                }
                postLayoutChangeNotification()
            }
            return
        }

        let mainFrame = mainWindow.frame
        let newHeight = window.frame.size.height
        let newWidth = window.frame.size.width
        
        // Detached windows moved aside should not affect where new stack windows open.
        var visibleWindows: [NSWindow] = [mainWindow]
        for win in dockedCenterStackWindowsBelowMain(mainFrame: mainFrame) where win !== window {
            visibleWindows.append(win)
        }
        
        // Sort top-to-bottom (highest minY first, since macOS Y increases upward)
        visibleWindows.sort { $0.frame.minY > $1.frame.minY }
        
        // Scan for gaps between adjacent windows (first gap from top wins)
        var targetY: CGFloat? = nil
        for i in 0..<(visibleWindows.count - 1) {
            let upper = visibleWindows[i]
            let lower = visibleWindows[i + 1]
            let gap = upper.frame.minY - lower.frame.maxY
            if gap >= newHeight {
                targetY = upper.frame.minY - newHeight
                NSLog("positionSubWindow: Found gap (%.0f px) between windows at minY=%.0f and maxY=%.0f, placing at y=%.0f",
                      gap, upper.frame.minY, lower.frame.maxY, targetY!)
                break
            }
        }
        
        // No gap found: position below the lowest visible window
        if targetY == nil {
            let lowest = visibleWindows.last!
            targetY = lowest.frame.minY - newHeight
            NSLog("positionSubWindow: No gap found, positioning below lowest window (minY=%.0f), placing at y=%.0f",
                  lowest.frame.minY, targetY!)
        }
        
        let newFrame = NSRect(
            x: mainFrame.minX,  // Always align with main window
            y: targetY!,
            width: newWidth,
            height: newHeight
        )
        
        // Disable snapping during programmatic frame changes to prevent docking logic
        // from moving the entire window stack
        isSnappingWindow = true
        window.setFrame(newFrame, display: true)
        isSnappingWindow = false
        postLayoutChangeNotification()
    }
    
    /// Call from windowWillClose on classic center-stack windows (EQ, Playlist, Spectrum, Waveform)
    /// when closed via the X button. Slides up windows below and tightens the stack.
    func handleCenterStackWindowWillClose(_ window: NSWindow) {
        // Modern UI: `handleModernManagedWindowWillClose`, from the willClose observer.
        guard !isRunningModernUI else { return }
        // No stack in WMP or `.wal`: closing one window must not move the others.
        if !uiMode.controllerFamily.hostsForeignSkin {
            slideUpWindowsBelow(closingFrame: window.frame)
        }
        _ = tightenClassicCenterStackIfNeeded()
        postLayoutChangeNotification()
        updateDockedChildWindows()
    }

    /// Modern UI's half of the above, for every managed window rather than only those whose
    /// controller calls in. A window its own view closes (its close button, the fallback close
    /// corner) leaves the docked layout without the layout change the Windows-menu path posts, so
    /// the seamless stack shadow and the neighbours' shared edges went on outlining it. Posted once
    /// it is off screen.
    private func handleModernManagedWindowWillClose(_ window: NSWindow) {
        guard isRunningModernUI, managedWindowRecords.contains(where: { $0.window === window }) else { return }
        DispatchQueue.main.async { [weak self] in self?.postLayoutChangeNotification() }
    }

    /// Show local media library (redirects to unified browser in local mode)
    func showMediaLibrary() {
        // Redirect to unified browser - it handles both Plex and local files
        showPlexBrowser()
    }
    
    var isMediaLibraryVisible: Bool {
        // Redirects to unified browser visibility
        isPlexBrowserVisible
    }
    
    func toggleMediaLibrary() {
        // Redirect to unified browser toggle
        togglePlexBrowser()
    }
    
    // MARK: - Plex Browser Window
    
    func showPlexBrowser(at restoredFrame: NSRect? = nil) {
        if showSkinSurfaceOrHold(.library, restoredFrame: restoredFrame, reopen: { [weak self] in self?.showPlexBrowser(at: restoredFrame) }) { return }
        let isNewWindow = plexBrowserWindowController == nil
        if isNewWindow {
            createPlexBrowserWindowController()
        }
        markModeDependentWindow(plexBrowserWindowController?.window)
        if uiMode.controllerFamily == .wmp {
            // Keep rapid skin toggles synchronous with the browser's visible state.
            plexBrowserWindowController?.window?.animationBehavior = .none
        }
        // **Positioned, then grown, then shown (W248).** This block used to run *after*
        // `showWindow(nil)`, so the library appeared at whatever size its controller built it and
        // jumped to the remembered frame in front of the user — the first of the two resizes
        // reported on 2026-09-20. None of it needs the window to be visible: the docked helpers
        // take the window as a parameter and exclude it from the cluster they measure.
        if let window = plexBrowserWindowController?.window {
            placeSideWindow(window, edge: .right, isNew: isNewWindow, restored: restoredFrame,
                            remembered: lastPlexBrowserFrame, rememberedDocked: lastPlexBrowserFrameWasDocked)
        }
        presizeHostedWindow(plexBrowserWindowController?.window)
        plexBrowserWindowController?.showWindow(nil)
        applyAlwaysOnTopToWindow(plexBrowserWindowController?.window)
        plexBrowserWindowController?.refreshLibraryBackdrop()
        postLayoutChangeNotification()
    }

    private func createPlexBrowserWindowController() {
        switch auxiliaryControllerStyle {
        case .nullPlayerModern:
            plexBrowserWindowController = ModernLibraryBrowserWindowController()
        case .classic, .wmp:
            plexBrowserWindowController = ClassicLibraryBrowserWindowController()
        }
        markModeDependentWindow(plexBrowserWindowController?.window)
    }

    var isPlexBrowserVisible: Bool {
        if let shown = skinSurfaceVisibility(.library) { return shown }
        return plexBrowserWindowController?.window?.isVisible == true
    }
    
    /// Get the Plex Browser window frame if visible (for positioning other windows)
    var plexBrowserWindowFrame: NSRect? {
        guard let window = plexBrowserWindowController?.window, window.isVisible else { return nil }
        return window.frame
    }
    
    /// Get/set the library browser browse mode raw value (for state save/restore).
    ///
    /// In Winamp Modern the library may live inside the skin, where there is no window controller to
    /// ask — the embedded surface holds the mode instead, and must still save and restore with the
    /// session.
    /// An AIMP skin that draws its own library lists holds the mode in its embedded browser too.
    var plexBrowserBrowseMode: Int? {
        get {
            if let skin = skinLibraryBrowse { return MainActor.assumeIsolated { skin.libraryBrowseMode } }
            return winampModernLibrarySurface?.browseModeRawValue ?? plexBrowserWindowController?.browseModeRawValue
        }
        set {
            guard let value = newValue else { return }
            if let skin = skinLibraryBrowse {
                MainActor.assumeIsolated { skin.libraryBrowseMode = value }
            } else if let surface = winampModernLibrarySurface {
                surface.browseModeRawValue = value
            } else {
                plexBrowserWindowController?.browseModeRawValue = value
            }
        }
    }

    /// The skin's own library browser, when the loaded skin draws its library lists (AIMP's).
    private var skinLibraryBrowse: SkinLibraryBrowseProviding? {
        guard let router = skinSurfaceRouter, router.drawsSurface(.library) else { return nil }
        return router as? SkinLibraryBrowseProviding
    }

    /// The skin's embedded library, when this mode/skin has one.
    private var winampModernLibrarySurface: WinampModernLibrarySurface? {
        guard let coordinator = winampModernSurfaces, coordinator.handles(.library) else { return nil }
        return walEngineController?.embeddedLibrarySurface
    }

    var isLibraryHistoryVisible: Bool {
        guard isPlexBrowserVisible else { return false }
        return plexBrowserBrowseMode == LibraryBrowseMode.history.rawValue
    }
    
    /// Get the ProjectM window frame (for state saving)
    var projectMWindowFrame: NSRect? {
        if let frame = winampModernHostedController?.hostedWindow(ifMaterialized: .projectM)?.frame {
            return frame
        }
        return projectMWindowController?.window?.frame
    }

    /// Cache the current Visualizations frame before it is hidden/closed.
    private func rememberProjectMFrame() {
        if let window = projectMWindowController?.window,
           window.isVisible,
           window.frame != .zero {
            lastProjectMFrame = window.frame
            lastProjectMFrameWasDocked = sideFrameIsLeftDockedToCurrentStack(window.frame)
        }
    }

    /// Public entry point so the Visualizations controllers can cache their frame from
    /// `windowWillClose` (the red-button close path bypasses `toggleProjectM`).
    func rememberProjectMFrameBeforeClose() {
        rememberProjectMFrame()
    }

    /// Cache the current library frame before it is hidden/closed.
    private func rememberPlexBrowserFrame() {
        if let window = plexBrowserWindowController?.window,
           let f = plexBrowserWindowController?.frameForPositionMemory,
           f != .zero {
            lastPlexBrowserFrame = f
            lastPlexBrowserFrameWasDocked = window.isVisible && sideFrameIsRightDockedToCurrentStack(f)
        }
    }

    /// Public entry point so the library controllers can cache their frame from
    /// `windowWillClose` (the red-button close path bypasses `togglePlexBrowser`).
    func rememberPlexBrowserFrameBeforeClose() {
        rememberPlexBrowserFrame()
    }

    /// Frame to persist at quit: live controller frame (valid even when orderOut-hidden, e.g.
    /// Compact Mode) when the controller exists, else the last remembered frame (seeded/closed).
    var plexBrowserFrameForPersistence: NSRect? {
        plexBrowserWindowController?.frameForPositionMemory ?? lastPlexBrowserFrame
    }

    /// Seed the remembered frame at launch when the library is not reopened.
    func seedPlexBrowserFrame(_ frame: NSRect?) {
        if let f = frame, f != .zero {
            lastPlexBrowserFrame = f
            lastPlexBrowserFrameWasDocked = sideFrameIsRightDockedToCurrentStack(f)
        }
    }

    func togglePlexBrowser() {
        if routeSkinSurface(.library, toggle: true) { return }
        classicTogglePlexBrowser()
    }

    private func classicTogglePlexBrowser() {
        if let controller = plexBrowserWindowController, controller.window?.isVisible == true {
            rememberPlexBrowserFrame()
            controller.window?.orderOut(nil)
            controller.refreshLibraryBackdrop()
        } else {
            showPlexBrowser()
        }
        postLayoutChangeNotification()
        updateDockedChildWindows()
    }

    // MARK: - Compact Mode

    /// Toggle the menu-bar Compact Mode (works in both classic and modern UI). Live — no restart.
    func toggleCompactMode() {
        guard !uiMode.controllerFamily.bringsOwnRuntime else { return }
        if compactModeEnabled {
            exitCompactMode()
        } else {
            enterCompactMode()
        }
    }

    /// Toggle the free-floating Compact Window. This reuses the compact mini-player surface
    /// without changing activation policy or hiding any secondary windows.
    func toggleCompactWindow() {
        guard !uiMode.controllerFamily.bringsOwnRuntime else { return }
        if compactWindowEnabled {
            exitCompactWindow()
        } else {
            enterCompactWindow()
        }
    }

    /// Enter the free-floating Compact Window variant.
    ///
    /// - Parameter treatMainAsVisible: Used at launch restore when the main window was created
    ///   hidden only to avoid flash. Exiting Compact Window should still bring it back.
    func enterCompactWindow(treatMainAsVisible: Bool = false) {
        guard !uiMode.controllerFamily.bringsOwnRuntime else { return }
        if compactModeState != .regular {
            exitCompactMode { [weak self] in
                self?.enterCompactWindow(treatMainAsVisible: treatMainAsVisible)
            }
            return
        }
        guard !compactWindowEnabled else { return }

        compactWindowEnabled = true
        UserDefaults.standard.set(true, forKey: "compactWindowEnabled")
        UserDefaults.standard.set(false, forKey: "compactModeEnabled")

        mainWasVisibleBeforeCompactWindow = treatMainAsVisible
            || (mainWindowController?.window?.isVisible ?? false)
        mainWindowController?.window?.orderOut(nil)

        createCompactWindowControllerIfNeeded()
        compactWindowController?.showFloating(level: isAlwaysOnTop ? .floating : .normal)
        postLayoutChangeNotification()
    }

    func exitCompactWindow(restoreMainWindow: Bool = true) {
        guard compactWindowEnabled else { return }
        compactWindowEnabled = false
        UserDefaults.standard.set(false, forKey: "compactWindowEnabled")

        compactWindowController?.hide()
        compactWindowController = nil

        if restoreMainWindow, mainWasVisibleBeforeCompactWindow,
           let mainWindow = mainWindowController?.window {
            mainWindow.makeKeyAndOrderFront(nil)
            applyAlwaysOnTopToWindow(mainWindow)
        }
        mainWasVisibleBeforeCompactWindow = false
        postLayoutChangeNotification()
    }

    /// A Dock click or a Finder open: shows the player. Compact Mode is menu-bar only by choice, so
    /// it shows nothing there. Windows hidden by Marble or Tamagotchi Mode come back first, or the player stays clear.
    func handleAppReopen() {
        WindowStandIn.current?.restore()
        guard !compactModeEnabled else { return }
        if compactWindowEnabled {
            mainWindowController?.window?.orderOut(nil)
            createCompactWindowControllerIfNeeded()
            compactWindowController?.showFloating(level: isAlwaysOnTop ? .floating : .normal)
            postLayoutChangeNotification()
            return
        }

        showMainWindow()
        mainWindowController?.window?.makeKeyAndOrderFront(nil)
    }

    /// - Parameter revealWindow: When `true` (live toggle from the menu) the compact window is
    ///   shown and positioned under the status item. When `false` (restore on launch) the window
    ///   is left hidden behind the status item so the *first* click reveals it — otherwise the
    ///   status item starts in a "visible" state and the first click would just hide it.
    /// - Parameter treatMainAsVisible: When `true` (launch-into-compact path), the captured
    ///   snapshot records the main window as visible even though it was never revealed, so
    ///   exiting Compact Mode later restores it onscreen. The main window is always part of the
    ///   regular layout, so this matches the live-toggle behavior. Defaults to `false` so the
    ///   live menu toggle keeps recording the main window's actual visibility.
    /// - Parameter activate: When `false` (background launch) the app is not brought forward.
    func enterCompactMode(revealWindow: Bool = true, treatMainAsVisible: Bool = false, activate: Bool = true) {
        guard !uiMode.controllerFamily.bringsOwnRuntime else { return }
        // Before the sweep below, which would take a stand-in's panel for a window to hide and reopen.
        WindowStandIn.current?.restore()
        let compactWindowMainWasVisible = compactWindowEnabled && mainWasVisibleBeforeCompactWindow
        if compactWindowEnabled {
            exitCompactWindow(restoreMainWindow: false)
        }
        guard compactModeState == .regular else { return }
        compactModeState = .entering
        compactModeEnabled = true
        UserDefaults.standard.set(true, forKey: "compactModeEnabled")

        regularWindowSnapshot = captureRegularWindowSnapshot()
        if treatMainAsVisible || compactWindowMainWasVisible {
            regularWindowSnapshot?.main?.wasVisible = true
        }

        // Put an (invisible) compact window on the current Space *before* hiding the regular
        // windows and dropping to .accessory, so NullPlayer always has a window here for the
        // re-activation below to focus. See CompactModeWindowController.establishPresenceOnActiveSpace().
        createCompactWindowControllerIfNeeded()
        compactWindowController?.establishPresenceOnActiveSpace()

        detachManagedChildWindowsForCompactMode()
        orderOutRegularWindows()

        NSApp.setActivationPolicy(.accessory)
        // Going .accessory makes macOS resign NullPlayer and activate the next app in the stack.
        // If that app is fullscreen on another Space (e.g. Console), the user gets switched to that
        // Space (and the .moveToActiveSpace compact window follows). Immediately re-activate so
        // NullPlayer stays frontmost on the *current* Space — the compact window is already ordered
        // front here. Mirrors the NSApp.activate the exit path uses to reclaim focus.
        if activate { NSApp.activate(ignoringOtherApps: true) }
        createCompactStatusItem()

        DispatchQueue.main.async { [weak self] in
            guard let self, self.compactModeState == .entering else { return }
            if revealWindow {
                // showCompactWindow() self-defers its reveal until the status-item anchor is
                // ready, so a single call is enough — no second show needed.
                self.showCompactWindow()
                self.compactModeState = .compactVisible
            } else {
                self.hideCompactWindow()
                self.compactModeState = .compactHidden
            }
        }
        postLayoutChangeNotification()
    }

    /// Exit Compact Mode and restore the regular window layout.
    ///
    /// The restore is deferred to the next runloop tick (after the compact window/status item
    /// are torn down) so AppKit settles before the regular windows are re-shown — this is what
    /// keeps the transition artifact-free. Callers that must run work only *after* the layout is
    /// fully restored and `compactModeState` is back to `.regular` (e.g. live UI-mode switching,
    /// which re-enters Compact Mode afterward) MUST pass `completion`; it runs at the very end of
    /// that deferred restore. It also fires if the guard rejects the call, so a completion is
    /// never silently dropped.
    ///
    /// Pass `restoreRegularWindows: false` when the caller is about to tear down and rebuild the
    /// regular windows anyway (the live UI switch). The pre-compact windows are `.managed` and
    /// assigned to whatever Space they were created on; re-showing them here would activate the
    /// app on *that* Space and yank the user away from the Space they're currently viewing. Skip
    /// the restore and the dock/activation-policy churn so the rebuilt-fresh windows (and the
    /// re-entered compact window) land on the current Space instead.
    func exitCompactMode(restoreRegularWindows: Bool = true, completion: (() -> Void)? = nil) {
        guard compactModeState == .compactVisible ||
              compactModeState == .compactHidden ||
              compactModeState == .entering else {
            completion?()
            return
        }
        compactModeState = .exiting
        compactModeEnabled = false
        UserDefaults.standard.set(false, forKey: "compactModeEnabled")

        hideCompactWindow()
        compactWindowController = nil
        removeCompactStatusItem()

        if restoreRegularWindows {
            NSApp.setActivationPolicy(.regular)
            restoreDockIconImage()
        }

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            (NSApp.delegate as? AppDelegate)?.rebuildMainMenu()
            if restoreRegularWindows {
                self.restoreRegularWindowSnapshot()
                self.updateDockedChildWindows()
                self.restoreDockIconImage()

                // Bounce the activation policy to force the system menu bar to rebuild for the new
                // `.regular` policy. The `.accessory → .regular` switch alone does not repopulate the
                // menu bar while NullPlayer is *already* the active app — and it is, throughout the
                // whole round trip: exiting from the status-item menu keeps it active, and on the
                // launch-straight-into-Compact-Mode path it launches active and `enterCompactMode`
                // re-activates it under `.accessory`. In that state `NSApp.activate` (and even
                // `NSApp.deactivate`) are no-ops, so the menu bar keeps showing the *previously*
                // active regular app's menus until the user minimizes/restores a window. Toggling to
                // `.accessory` and immediately back to `.regular` is the one reliable trigger that
                // makes AppKit re-own the menu bar. Verified across launch and live-toggle exits.
                NSApp.setActivationPolicy(.accessory)
                NSApp.setActivationPolicy(.regular)

                // The transition settles over a runloop turn or two: re-assert the rebuilt menu,
                // activation, key window, and Dock icon once it (and the bounce above) have landed
                // so none of them depends on winning that race.
                DispatchQueue.main.async {
                    guard self.compactModeState == .regular else { return }
                    (NSApp.delegate as? AppDelegate)?.rebuildMainMenu()
                    self.reassertRegularActivation()
                }
                // The policy bounce makes macOS rebuild the Dock tile *asynchronously*, and that
                // rebuild can land after the re-assert above and stamp the tile with the generic
                // executable icon. Re-apply the app icon a couple of turns later so it wins that
                // race. (Only observable on the un-bundled dev binary, which has no bundle icon to
                // fall back to; a shipped `.app` rebuilds from its `CFBundleIconFile`.)
                for delay in [0.3, 0.8] {
                    DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                        guard self?.compactModeState == .regular else { return }
                        self?.restoreDockIconImage()
                    }
                }
            }
            self.compactModeState = .regular
            self.postLayoutChangeNotification()
            completion?()
        }
    }

    /// Reclaim foreground activation after leaving Compact Mode's `.accessory` policy: activate the
    /// app, make the restored main window key, and re-apply the Dock icon. The activation-policy
    /// bounce in `exitCompactMode` is what re-owns the menu bar; this restores first responder / key
    /// window and the Dock tile alongside it. Re-applying the icon here (after macOS has built the
    /// `.regular` Dock tile) keeps the NullPlayer logo from being replaced by the generic executable
    /// icon.
    private func reassertRegularActivation() {
        NSApp.activate(ignoringOtherApps: true)
        if let window = mainWindowController?.window, window.isVisible, !isInNativeFullScreen(window) {
            window.makeKey()
        }
        restoreDockIconImage()
    }

    private func captureRegularWindowSnapshot() -> CompactWindowSnapshot {
        func snap(_ controller: ModeDependentWindow?, normalFrame: NSRect? = nil,
                  trackDetachedState: Bool = false) -> WindowSnapshot? {
            guard let window = controller?.window else { return nil }
            return WindowSnapshot(
                wasVisible: window.isVisible,
                frame: window.frame,
                normalFrame: normalFrame,
                // Record detached-ness while the window is live (it's determinable here; after
                // Compact Mode hides it, docking can no longer be measured).
                wasDetached: trackDetachedState && window.isVisible && isDetachedFromMainWindow(window)
            )
        }

        func snapWindow(_ window: NSWindow?, trackDetachedState: Bool = false) -> WindowSnapshot? {
            guard let window else { return nil }
            return WindowSnapshot(
                wasVisible: window.isVisible,
                frame: window.frame,
                wasDetached: trackDetachedState && window.isVisible && isDetachedFromMainWindow(window))
        }

        return CompactWindowSnapshot(
            main: snap(mainWindowController),
            equalizer: snap(equalizerWindowController, trackDetachedState: true)
                ?? snapWindow(equalizerWindow, trackDetachedState: true),
            playlist: snap(playlistWindowController, trackDetachedState: true),
            centerStack: CenterStackFeature.allCases.reduce(into: [:]) { snapshots, feature in
                snapshots[feature] = snapWindow(centerStackWindow(feature), trackDetachedState: true)
            },
            projectM: snap(projectMWindowController, trackDetachedState: true)
                ?? snapWindow(winampModernHostedController?.hostedWindow(ifMaterialized: .projectM),
                              trackDetachedState: true),
            // Library stores its position frame for restoration after Compact-mode rebuild.
            library: snap(plexBrowserWindowController,
                          normalFrame: plexBrowserWindowController?.frameForPositionMemory,
                          trackDetachedState: true),
            debug: snapWindow(debugWindowController?.window)
        )
    }

    /// A window in native fullscreen occupies its own Space. Calling `orderOut` (or `orderFront`)
    /// on it forces macOS to switch to that Space to run the transition animation — which, when
    /// the user is viewing a different Space, yanks them away from the desktop they're on. Compact
    /// Mode must leave such windows untouched: they simply stay on their own Space, out of view.
    private func isInNativeFullScreen(_ window: NSWindow?) -> Bool {
        window?.styleMask.contains(.fullScreen) ?? false
    }

    private func orderOutRegularWindows() {
        // The video player and debug console are allowed to stay in Compact Mode. They are
        // deliberately excluded here and skipped by the orphan sweep below, so Compact Mode
        // never hides or restores them.
        for window in managedWindowRecords.compactMap({ $0.modeDependent ? $0.window : nil })
        where !isInNativeFullScreen(window) {
            if let hosted = winampModernHostedController?.materializedHostedWindows.first(where: {
                $0.window === window
            }) {
                winampModernHostedController?.hideHostedWindow(hosted.id)
            } else {
                window.orderOut(nil)
            }
        }

        orderOutOrphanedAppWindows()

        // Ordering the library window out does not reliably post an occlusion change, so its
        // windowDidChangeOcclusionState → reload() path never fires and the Library Cava backdrop
        // presenter keeps running its 60 Hz analyzer against a hidden window (a second, wasted DSP
        // queue alongside the visible Compact backdrop). Reconcile the presenter to the window's
        // now-hidden state explicitly, matching togglePlexBrowser's orderOut + refresh pattern.
        // (If the library window is in native fullscreen it was skipped above and stays visible, so
        // the refresh simply keeps its presenter running — the reconciliation is correct either way.)
        plexBrowserWindowController?.refreshLibraryBackdrop()
    }

    /// Break persistent AppKit parent/child relationships before hiding the normal window set.
    /// Docking is recomputed on Compact Mode exit after all prior windows are visible again.
    private func detachManagedChildWindowsForCompactMode() {
        guard let mainWindow = mainWindowController?.window else { return }
        let managedWindows = managedWindowRecords.map(\.window).filter { $0 !== mainWindow }

        for child in mainWindow.childWindows ?? []
        where managedWindows.contains(where: { $0 === child }) {
            mainWindow.removeChildWindow(child)
        }
    }

    private func orderOutOrphanedAppWindows() {
        let compactWindow = compactWindowController?.window
        for window in NSApp.windows where window.isVisible {
            if window === compactWindow { continue }
            // These windows are allowed to remain visible in Compact Mode (see orderOutRegularWindows).
            if window === videoPlayerWindowController?.window { continue }
            if window === debugWindowController?.window { continue }
            // A stand-in's panel (marbles, the pet) fades out on its own; taken here, Compact Mode would order it front again on exit.
            if window is StandInPanel { continue }
            // A drop shadow follows its own window in and out, the video player's included.
            if window is SkinShadowWindow { continue }
            if isSystemOrTransientWindow(window) { continue }
            // Leave fullscreen windows on their own Space — hiding them would switch Spaces.
            if isInNativeFullScreen(window) { continue }
            let isOrphanedPlayerWindow =
                window.identifier == Self.modeDependentWindowIdentifier
            if !isOrphanedPlayerWindow {
                regularWindowSnapshot?.additionalWindows.append(window)
            }
            NSLog("WindowManager: compact mode hiding %@ window class=%@",
                  isOrphanedPlayerWindow ? "orphaned" : "additional",
                  NSStringFromClass(type(of: window)))
            window.orderOut(nil)
        }
    }

    /// Windows the compact-mode sweep must never touch: the status-bar item window,
    /// system popovers/tooltips/palettes, and attached modal sheets. App-owned NSPanel
    /// instances (such as About) are not exempt.
    private func isSystemOrTransientWindow(_ window: NSWindow) -> Bool {
        if window is NSColorPanel || window is NSFontPanel { return true }
        if window.sheetParent != nil { return true }    // attached modal sheet
        let className = NSStringFromClass(type(of: window))
        let systemClasses = ["NSStatusBarWindow", "_NSPopoverWindow",
                             "NSToolTipPanel", "NSCarbonMenuWindow", "NSMenuWindowManagerWindow"]
        return systemClasses.contains(className)
    }

    private func restoreRegularWindowSnapshot() {
        guard let snapshot = regularWindowSnapshot else { return }

        func restore(_ snapshot: WindowSnapshot?, controller: ModeDependentWindow?) {
            guard let snapshot, let window = controller?.window else { return }
            // Never touched on entry (see isInNativeFullScreen); leave it on its own Space so
            // exiting Compact Mode doesn't switch away from the user's current desktop.
            if isInNativeFullScreen(window) { return }
            if snapshot.frame != .zero {
                window.setFrame(snapshot.frame, display: true)
            }
            if snapshot.wasVisible {
                window.orderFront(nil)
            } else {
                window.orderOut(nil)
            }
        }

        func restoreRouted(_ snapshot: WindowSnapshot?, window: NSWindow?,
                           show: (NSRect?) -> Void) {
            guard let snapshot, let window else { return }
            if isInNativeFullScreen(window) { return }
            if snapshot.wasVisible {
                show(snapshot.frame == .zero ? nil : snapshot.frame)
            } else {
                window.orderOut(nil)
            }
        }

        restore(snapshot.main, controller: mainWindowController)
        if equalizerWindowController != nil {
            restore(snapshot.equalizer, controller: equalizerWindowController)
        } else {
            restoreRouted(snapshot.equalizer, window: equalizerWindow, show: showEqualizer)
        }
        restore(snapshot.playlist, controller: playlistWindowController)
        // The routed path exists for the hosted surfaces, whose windows are owned by the skin's graph
        // rather than by a per-feature controller. Where a controller exists — which is every one of
        // these in Classic and Original — the original `restore` runs, so Compact Mode gives back the
        // frame it took and nothing else. `showX(at:)` does considerably more than that.
        // Prefer the per-feature controller; fall back to the routed path only when there is none,
        // which is the hosted `.wal` case.
        for feature in CenterStackFeature.allCases {
            let row = centerStackFeatureWindow(feature)
            if row.controller != nil {
                restore(snapshot.centerStack[feature], controller: row.controller)
            } else {
                restoreRouted(snapshot.centerStack[feature], window: centerStackWindow(feature), show: row.show)
            }
        }
        restore(snapshot.projectM, controller: projectMWindowController)
        restore(snapshot.library, controller: plexBrowserWindowController)
        // Restart the Library Cava backdrop we stopped on entry (orderOutRegularWindows). Restoring
        // visibility re-runs reload() via shouldAnimate; the occlusion notification is a backstop if
        // occlusionState hasn't updated synchronously after orderFront.
        plexBrowserWindowController?.refreshLibraryBackdrop()
        // The video player and debug console are never hidden by Compact Mode, so they are not restored here either.

        for window in snapshot.additionalWindows where !isInNativeFullScreen(window) {
            window.orderFront(nil)
        }
        regularWindowSnapshot = nil
    }

    private func markModeDependentWindow(_ window: NSWindow?) {
        window?.identifier = Self.modeDependentWindowIdentifier
    }

    /// While Compact Mode is active, state persistence must record the windows that were
    /// visible before entry rather than the intentionally hidden compact-mode window set.
    func visibilityForStateSaving(_ key: String, current: Bool) -> Bool {
        if compactWindowEnabled, key == "main" {
            return mainWasVisibleBeforeCompactWindow
        }
        guard compactModeState != .regular, let snapshot = regularWindowSnapshot else { return current }
        switch key {
        case "main": return snapshot.main?.wasVisible ?? current
        case "equalizer": return snapshot.equalizer?.wasVisible ?? current
        case "playlist": return snapshot.playlist?.wasVisible ?? current
        case "projectM": return snapshot.projectM?.wasVisible ?? current
        case "plexBrowser": return snapshot.library?.wasVisible ?? current
        // "video" and "debug" are intentionally omitted: Compact Mode no longer hides them,
        // so their live visibility is already the value worth saving (falls through to `current`).
        default: return current
        }
    }

    func visibilityForStateSaving(_ feature: CenterStackFeature, current: Bool) -> Bool {
        guard compactModeState != .regular, let snapshot = regularWindowSnapshot else { return current }
        return snapshot.centerStack[feature]?.wasVisible ?? current
    }

    /// Switching activation policy `.accessory` → `.regular` makes macOS forget the bundle's
    /// CFBundleIconFile and show the generic executable icon in the Dock. Re-apply the app icon
    /// explicitly so the NullPlayer logo returns when leaving Compact Mode.
    private func restoreDockIconImage() {
        let image: NSImage?
        if let icnsURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns") {
            image = NSImage(contentsOf: icnsURL)
        } else if let pngURL = BundleHelper.url(forResource: "AppIcon", withExtension: "png"),
                  let png = NSImage(contentsOf: pngURL) {
            png.size = NSSize(width: 128, height: 128)
            image = png
        } else {
            image = nil
        }
        if let image { NSApp.applicationIconImage = image }
    }

    /// Draws the NullPlayer brand mark (a circle with a slash through it) as a monochrome
    /// template image sized for the menu bar. As a template, macOS tints it automatically to
    /// match light/dark menu bars and selection state.
    private static func makeCompactStatusItemImage() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            let lineWidth: CGFloat = 1.6
            let inset = lineWidth + 1.5
            let circleRect = rect.insetBy(dx: inset, dy: inset)
            NSColor.black.setStroke()

            let circle = NSBezierPath(ovalIn: circleRect)
            circle.lineWidth = lineWidth
            circle.stroke()

            // Diagonal slash from lower-left to upper-right, extending slightly past the circle.
            let slash = NSBezierPath()
            let pad: CGFloat = 1.0
            slash.move(to: NSPoint(x: circleRect.minX - pad, y: circleRect.minY - pad))
            slash.line(to: NSPoint(x: circleRect.maxX + pad, y: circleRect.maxY + pad))
            slash.lineWidth = lineWidth
            slash.lineCapStyle = .round
            slash.stroke()
            return true
        }
        image.isTemplate = true
        return image
    }

    private func createCompactStatusItem() {
        guard compactStatusItem == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.image = WindowManager.makeCompactStatusItemImage()
            button.image?.isTemplate = true
            button.target = self
            button.action = #selector(compactStatusItemClicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        compactStatusItem = item
    }

    private func removeCompactStatusItem() {
        if let item = compactStatusItem {
            NSStatusBar.system.removeStatusItem(item)
            compactStatusItem = nil
        }
    }

    @objc private func compactStatusItemClicked() {
        let event = NSApp.currentEvent
        let isContextClick = event?.type == .rightMouseUp || (event?.modifierFlags.contains(.control) ?? false)
        if isContextClick {
            presentCompactStatusMenu()
        } else {
            toggleCompactWindowVisibility()
        }
    }

    private func presentCompactStatusMenu() {
        guard let item = compactStatusItem else { return }
        let menu = NSMenu()
        let title = compactModeState == .compactVisible ? "Hide Compact Window" : "Show Compact Window"
        let toggle = NSMenuItem(title: title, action: #selector(toggleCompactWindowVisibility), keyEquivalent: "")
        toggle.target = self
        menu.addItem(toggle)
        menu.addItem(.separator())
        let exit = NSMenuItem(title: "Exit Compact Mode", action: #selector(exitCompactModeMenuAction), keyEquivalent: "")
        exit.target = self
        menu.addItem(exit)
        menu.addItem(.separator())
        // Compact Mode runs `.accessory` — no app menu bar and no Dock icon — so this is the only
        // in-app way to quit while compact. Without it users are forced to Activity Monitor, which
        // does not run the normal terminate → `saveState`, losing that session's settings (e.g. the
        // selected skin) on the next launch.
        let quit = NSMenuItem(title: "Quit nullPlayer", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        menu.addItem(quit)
        // Temporarily attach the menu so the button presents it, then detach so plain
        // left-clicks keep toggling the window.
        item.menu = menu
        item.button?.performClick(nil)
        item.menu = nil
    }

    @objc private func toggleCompactWindowVisibility() {
        switch compactModeState {
        case .compactVisible:
            hideCompactWindow()
            compactModeState = .compactHidden
        case .compactHidden:
            showCompactWindow()
            compactModeState = .compactVisible
        default:
            break
        }
    }

    private func createCompactWindowControllerIfNeeded() {
        if compactWindowController == nil {
            compactWindowController = CompactModeWindowController(modernUI: isRunningModernUI)
        }
        compactWindowController?.seedFromAudioEngine()
    }

    private func hideCompactWindow() {
        compactWindowController?.hide()
    }

    private func showCompactWindow() {
        guard compactModeEnabled else { return }
        createCompactWindowControllerIfNeeded()
        compactWindowController?.show(anchoredTo: compactStatusItem?.button)
    }

    func compactSurfaceDidHide() {
        if compactWindowEnabled {
            exitCompactWindow()
            return
        }
        guard compactModeState == .compactVisible || compactModeState == .entering else { return }
        compactModeState = .compactHidden
    }

    @objc private func exitCompactModeMenuAction() {
        exitCompactMode()
    }

    // Forwarders from the AudioEngine broadcast hub to the embedded compact player bar.
    func compactBarUpdateTime(current: TimeInterval, duration: TimeInterval) {
        guard compactModeEnabled || compactWindowEnabled else { return }
        compactWindowController?.updateTime(current: current, duration: duration)
    }

    func compactBarUpdateTrack() {
        guard compactModeEnabled || compactWindowEnabled else { return }
        compactWindowController?.updateTrack(audioEngine.playingTrack)
    }

    func compactBarUpdatePlaybackState() {
        guard compactModeEnabled || compactWindowEnabled else { return }
        compactWindowController?.updatePlaybackState()
    }

    /// Keep every playlist presentation synchronized with the shared audio-engine queue.
    /// Compact Mode owns a private browser controller, so it cannot be reached through the
    /// standalone `playlistWindowController` channel used before the embedded queue existed.
    func reloadPlaylistViews() {
        playlistWindowController?.reloadPlaylist()
        compactWindowController?.reloadPlaylist()
        // A `.wal` or `.wmz` skin draws its own queue, with no controller to reload.
        mainWindowController?.playlistContentDidChange()
    }

    /// Repaint every queue without reloading it: an EQ profile change moves the ∿ row markers and
    /// Show Artist / Show Album change the row text, not the queue, and a reload would drop the
    /// selection.
    func redrawPlaylistViews() {
        playlistWindowController?.window?.contentView?.markSubtreeForDisplayAndLayout()
        compactWindowController?.window?.contentView?.markSubtreeForDisplayAndLayout()
        mainWindowController?.playlistMarkersDidChange()
    }

    // MARK: - Library History

    func showLibraryHistory() {
        // A skin that holds the library until it loads (AIMP) holds the whole History request: the
        // browse mode set below has no browser to reach until then.
        if skinSurfaceRouter?.deferUntilSkinLoads(.library, { [weak self] in self?.showLibraryHistory() }) == true { return }
        showPlexBrowser()
        plexBrowserBrowseMode = LibraryBrowseMode.history.rawValue
        // An AIMP skin showing its own library lists: NullPlayer's window, hidden beside them, stays so.
        if skinLibraryBrowse == nil {
            plexBrowserWindowController?.window?.makeKeyAndOrderFront(nil)
            applyAlwaysOnTopToWindow(plexBrowserWindowController?.window)
        }
        postLayoutChangeNotification()
        updateDockedChildWindows()
    }

    func toggleLibraryHistory() {
        if isLibraryHistoryVisible {
            togglePlexBrowser()
            return
        }

        showLibraryHistory()
    }

    /// Show the Plex account linking sheet
    func showPlexLinkSheet() {
        // Show from main window if available, otherwise standalone
        if let mainWindow = mainWindowController?.window {
            let linkSheet = PlexLinkSheet()
            linkSheet.showAsSheet(from: mainWindow) { [weak self] success in
                if success {
                    self?.plexBrowserWindowController?.reloadData()
                }
            }
        } else {
            let linkSheet = PlexLinkSheet()
            linkSheet.showAsWindow { [weak self] success in
                if success {
                    self?.plexBrowserWindowController?.reloadData()
                }
            }
        }
    }
    
    /// Unlink the Plex account
    func unlinkPlexAccount() {
        PlexManager.shared.unlinkAccount()
        plexBrowserWindowController?.reloadData()
    }
    
    // MARK: - Subsonic Sheets
    
    /// Subsonic dialogs
    private var subsonicLinkSheet: SubsonicLinkSheet?
    private var subsonicServerListSheet: SubsonicServerListSheet?
    
    /// Show the Subsonic server add dialog
    func showSubsonicLinkSheet() {
        subsonicLinkSheet = SubsonicLinkSheet()
        subsonicLinkSheet?.showDialog { [weak self] server in
            self?.subsonicLinkSheet = nil
            if server != nil {
                self?.plexBrowserWindowController?.reloadData()
            }
        }
    }
    
    /// Show the Subsonic server list management dialog
    func showSubsonicServerList() {
        subsonicServerListSheet = SubsonicServerListSheet()
        subsonicServerListSheet?.showDialog { [weak self] _ in
            self?.subsonicServerListSheet = nil
            self?.plexBrowserWindowController?.reloadData()
        }
    }
    
    // MARK: - Jellyfin Sheets
    
    private var jellyfinLinkSheet: JellyfinLinkSheet?
    private var jellyfinServerListSheet: JellyfinServerListSheet?

    private var embyLinkSheet: EmbyLinkSheet?
    private var embyServerListSheet: EmbyServerListSheet?
    
    /// Show the Jellyfin server add dialog
    func showJellyfinLinkSheet() {
        jellyfinLinkSheet = JellyfinLinkSheet()
        jellyfinLinkSheet?.showDialog { [weak self] server in
            self?.jellyfinLinkSheet = nil
            if server != nil {
                self?.plexBrowserWindowController?.reloadData()
            }
        }
    }
    
    /// Show the Jellyfin server list management dialog
    func showJellyfinServerList() {
        jellyfinServerListSheet = JellyfinServerListSheet()
        jellyfinServerListSheet?.showDialog { [weak self] _ in
            self?.jellyfinServerListSheet = nil
            self?.plexBrowserWindowController?.reloadData()
        }
    }

    // MARK: - Emby Sheets

    /// Show the Emby server add dialog
    func showEmbyLinkSheet() {
        embyLinkSheet = EmbyLinkSheet()
        embyLinkSheet?.showDialog { [weak self] server in
            self?.embyLinkSheet = nil
            if server != nil {
                self?.plexBrowserWindowController?.reloadData()
            }
        }
    }

    /// Show the Emby server list management dialog
    func showEmbyServerList() {
        embyServerListSheet = EmbyServerListSheet()
        embyServerListSheet?.showDialog { [weak self] _ in
            self?.embyServerListSheet = nil
            self?.plexBrowserWindowController?.reloadData()
        }
    }

    // MARK: - Video Player Window

    private var targetVideoCastDevice: CastDevice? {
        let castManager = CastManager.shared
        if castManager.currentCast == .video,
           let activeDevice = castManager.activeSession?.device,
           activeDevice.supportsVideo {
            return activeDevice
        }
        // A persisted preference is only a default for an explicit cast action. It must not
        // silently redirect ordinary video playback after relaunch or after a previous cast.
        return nil
    }

    private func routeToVideoCastIfNeeded(_ track: Track) -> Bool {
        guard let device = targetVideoCastDevice else { return false }
        let title = track.displayTitle

        // If a video cast is already active, close it now — two simultaneous casts aren't possible.
        // Local video teardown is deferred until the cast succeeds so playback isn't lost on failure.
        let hasLocalVideoRunning: Bool
        if let vpc = videoPlayerWindowController, vpc.currentTitle != nil {
            if vpc.isCastingVideo {
                vpc.closeForCastTransition()
                hasLocalVideoRunning = false
            } else {
                hasLocalVideoRunning = true
            }
        } else {
            hasLocalVideoRunning = false
        }

        videoTitle = title
        mainWindowController?.updateVideoTrackInfo(title: title, artworkTrack: track)
        mainWindowController?.updatePlaybackState()

        Task {
            do {
                try await CastManager.shared.castVideoTrack(track, to: device)
                // Cast succeeded — safe to stop any local video that was running
                if hasLocalVideoRunning {
                    await MainActor.run {
                        self.videoPlayerWindowController?.stop()
                        self.videoTitle = title
                        self.mainWindowController?.updateVideoTrackInfo(title: title, artworkTrack: track)
                        self.mainWindowController?.updatePlaybackState()
                    }
                }
            } catch {
                NSLog("WindowManager: Failed to route video '%@' to active cast device %@: %@", title, device.name, error.localizedDescription.redactingSensitiveURLQueryItems)
                await MainActor.run {
                    if hasLocalVideoRunning,
                       let localController = self.videoPlayerWindowController,
                       let localTitle = localController.currentTitle {
                        self.videoTitle = localTitle
                        self.mainWindowController?.updateVideoTrackInfo(
                            title: localTitle,
                            artworkTrack: localController.currentArtworkTrack
                        )
                    } else {
                        self.videoTitle = nil
                        self.mainWindowController?.clearVideoTrackInfo()
                    }
                    self.mainWindowController?.updatePlaybackState()
                }
                CastManager.shared.postError(.playbackFailed("Could not play '\(title)' on \(device.name): \(error.localizedDescription)"))
            }
        }

        return true
    }
    
    /// Play a file in the local video window outside the queue (Stream Ripper **Play Now**), even
    /// while a video cast runs. It supersedes a library Play still resolving, so that play cannot
    /// replace this film when its fetch lands.
    func showVideoPlayer(url: URL, title: String) {
        MainActor.assumeIsolated { TrackVerb.supersedePendingPlays() }
        let controller = videoPlayerWindowController ?? VideoPlayerWindowController()
        videoPlayerWindowController = controller
        controller.volume = audioEngine.volume
        // A film from outside the queue must not advance the playlist when it ends
        controller.onQueuedVideoEnded = nil
        controller.play(url: url, title: title)
        applyAlwaysOnTopToWindow(controller.window)
    }

    /// Play a video Track from the playlist
    /// Called by AudioEngine when it encounters a video track
    func playVideoTrack(_ track: Track) {
        guard track.mediaType == .video else {
            NSLog("WindowManager: playVideoTrack called with non-video track")
            return
        }

        if routeToVideoCastIfNeeded(track) {
            return
        }
        
        if videoPlayerWindowController == nil {
            videoPlayerWindowController = VideoPlayerWindowController()
        }
        
        // Set up callback for when video finishes (to advance playlist)
        videoPlayerWindowController?.onQueuedVideoEnded = { [weak self] end in
            self?.audioEngine.videoTrackDidEnd(end)
        }
        
        videoPlayerWindowController?.volume = audioEngine.volume
        
        videoPlayerWindowController?.play(track: track)

        applyAlwaysOnTopToWindow(videoPlayerWindowController?.window)
        NSLog("WindowManager: Playing video track from playlist: %@", track.title)
    }
    
    var isVideoPlayerVisible: Bool {
        // Same shape as `isPlaylistVisible`: a skin that draws its own video box (a `.wmz` view) is
        // showing the picture whenever that view is on screen, and there is no window of ours to ask
        // about — the output is parked inside the skin's own window as a child (W102/W105).
        if let shown = skinSurfaceVisibility(.video) { return shown }
        return videoPlayerWindowController?.isVideoOutputVisible == true
    }
    
    /// Whether video is currently playing
    var isVideoPlaying: Bool {
        if case .video = CastManager.shared.currentCast {
            return CastManager.shared.isVideoCastPlaying
        }
        return videoPlayerWindowController?.isPlaying ?? false
    }
    
    /// Current video title (if playing)
    var currentVideoTitle: String? {
        if case .video = CastManager.shared.currentCast {
            return CastManager.shared.videoCastTitle
        }
        return videoPlayerWindowController?.currentTitle
    }
    
    /// Public access to video player controller (for About Playing feature)
    var currentVideoPlayerController: VideoPlayerWindowController? {
        videoPlayerWindowController
    }
    
    func toggleVideoPlayer() {
        if routeSkinSurface(.video, toggle: true) { return }
        guard let controller = videoPlayerWindowController else { return }
        if uiMode.controllerFamily == .winampModern,
           (mainWindowController as? WinampModernMainWindowController)?.toggleVideo() == true { return }
        if controller.window?.isVisible == true {
            controller.window?.orderOut(nil)
        } else {
            controller.showWindow(nil)
        }
    }
    
    /// Toggle video play/pause
    func toggleVideoPlayPause() {
        switch CastManager.shared.currentCast {
        case .video:
            Task {
                if CastManager.shared.isVideoCastPlaying {
                    try? await CastManager.shared.pause()
                } else {
                    try? await CastManager.shared.resume()
                }
            }
        default:
            videoPlayerWindowController?.togglePlayPause()
        }
    }

    /// Stop video playback
    func stopVideo() {
        switch CastManager.shared.currentCast {
        case .video:
            Task {
                await CastManager.shared.stopCasting()
                await MainActor.run {
                    WindowManager.shared.videoPlaybackDidStop()
                }
            }
        default:
            videoPlayerWindowController?.stop()
        }
    }
    
    /// Set video player volume
    func setVideoVolume(_ volume: Float) {
        videoPlayerWindowController?.volume = volume
    }
    
    /// Whether video casting is currently active
    var isVideoCastingActive: Bool {
        if case .video = CastManager.shared.currentCast { return true }
        return false
    }

    /// Set volume on video cast device
    func setVideoCastVolume(_ volume: Float) {
        guard isVideoCastingActive else { return }
        Task {
            try? await CastManager.shared.setVolume(volume)
        }
    }

    /// Toggle play/pause on video cast
    func toggleVideoCastPlayPause() {
        switch CastManager.shared.currentCast {
        case .video:
            Task {
                if CastManager.shared.isVideoCastPlaying {
                    try? await CastManager.shared.pause()
                } else {
                    try? await CastManager.shared.resume()
                }
            }
        default:
            videoPlayerWindowController?.togglePlayPause()
        }
    }

    /// Seek video cast (normalized 0-1 position)
    func seekVideoCast(position: Double) {
        switch CastManager.shared.currentCast {
        case .video:
            let duration = CastManager.shared.videoCastDuration
            guard duration > 0 else { return }
            let time = position * duration
            Task {
                try? await CastManager.shared.seek(to: time)
            }
        default:
            if let controller = videoPlayerWindowController {
                let time = position * controller.duration
                controller.seek(to: time)
            }
        }
    }

    /// Skip video forward
    func skipVideoForward(_ seconds: TimeInterval = 10) {
        switch CastManager.shared.currentCast {
        case .video:
            let duration = CastManager.shared.videoCastDuration
            let requestedTime = CastManager.shared.videoCastCurrentTime + seconds
            let newTime = duration > 0 ? min(requestedTime, duration) : requestedTime
            Task {
                try? await CastManager.shared.seek(to: newTime)
            }
        default:
            videoPlayerWindowController?.skipForward(seconds)
        }
    }

    /// Skip video backward
    func skipVideoBackward(_ seconds: TimeInterval = 10) {
        switch CastManager.shared.currentCast {
        case .video:
            let newTime = max(CastManager.shared.videoCastCurrentTime - seconds, 0)
            Task {
                try? await CastManager.shared.seek(to: newTime)
            }
        default:
            videoPlayerWindowController?.skipBackward(seconds)
        }
    }

    /// Seek video to specific time
    func seekVideo(to time: TimeInterval) {
        switch CastManager.shared.currentCast {
        case .video:
            Task {
                try? await CastManager.shared.seek(to: time)
            }
        default:
            videoPlayerWindowController?.seek(to: time)
        }
    }
    
    /// Called when video playback starts - pause audio
    func videoPlaybackDidStart() {
        if audioEngine.state == .playing {
            audioEngine.pause()
        }
        // In Compact Mode the mini-player floats at `.statusBar`, above the video player window.
        // Drop it below normal level and bring the video forward so the player launches in front
        // instead of behind the floating compact window. (Clicking the mini-player still raises it
        // again via CompactModeWindowController's key-window handling.)
        if compactModeEnabled, let videoWindow = videoPlayerWindowController?.window {
            compactWindowController?.yieldFrontForVideoPlayer()
            videoWindow.makeKeyAndOrderFront(nil)
        }
        // Update main window with video title
        if let title = videoPlayerWindowController?.currentTitle {
            videoTitle = title
            mainWindowController?.updateVideoTrackInfo(title: title, artworkTrack: videoPlayerWindowController?.currentArtworkTrack)
        }
        mainWindowController?.updatePlaybackState()
    }
    
    /// Called when video playback stops
    /// Close the video player window when an audio cast supersedes an active video cast.
    /// Called from CastManager when castNewTrack or cast() transitions video→audio.
    func closeVideoPlayerForCastTransition(wasVideoCast: Bool = false) {
        if let vpc = videoPlayerWindowController, vpc.isCastingVideo {
            // castNewTrack path: isCastingVideo still true
            vpc.closeForCastTransition()
        } else if let vpc = videoPlayerWindowController,
                  wasVideoCast || CastManager.shared.isVideoCasting || CastManager.shared.currentCast == .video {
            // cast() path: isCastingVideo already cleared by stopCastingAndAwaitTeardown,
            // so use CastManager's explicit video-cast state instead of window visibility.
            vpc.closeForCastTransition()
        }
    }

    func videoPlaybackDidStop() {
        videoCurrentTime = 0
        videoDuration = 0
        videoTitle = nil
        // If audio was paused (by video starting), stop it so main window shows stopped state
        if audioEngine.state == .paused {
            audioEngine.stop()
        }
        mainWindowController?.clearVideoTrackInfo()
        mainWindowController?.updateTime(current: 0, duration: 0)
        mainWindowController?.updatePlaybackState()
        // Restore the compact window's floating level dropped in videoPlaybackDidStart(), so the
        // mini-player returns to always-on-top even if the user never re-focuses it.
        if compactModeEnabled {
            compactWindowController?.restoreFloatingLevelAfterVideoPlayer()
        }
    }

    /// A film has played to its own end.
    ///
    /// The session is already over as far as anything that *asks* is concerned —
    /// `isVideoActivePlayback` and `videoPlaybackState` both answer from `didReachEndOfMedia`. But
    /// Classic and Original only repaint what something pushes to them, so with nothing pushed the
    /// transport keeps the dead film's position and title on screen indefinitely: the seek thumb
    /// parked at the end of a film that is over. This is the push that resets them.
    ///
    /// The paused audio engine is stopped for the same reason `videoPlaybackDidStop` stops it — the
    /// engine was paused *by* the film starting, and leaving it paused reads as a paused session
    /// with a 0:00 clock. Not shared with that method: the compact window's floating level, which
    /// belongs to the video window actually going away. The film stays loaded and on screen here.
    func videoPlaybackDidReachEndOfMedia() {
        videoCurrentTime = 0
        videoDuration = 0
        videoTitle = nil
        if audioEngine.state == .paused {
            audioEngine.stop()
        }
        mainWindowController?.clearVideoTrackInfo()
        mainWindowController?.updateTime(current: 0, duration: 0)
        mainWindowController?.updatePlaybackState()
    }

    /// Called by the video player when it starts or stops playing.
    ///
    /// **A paused film stops reporting time, and in `.wmz` mode that was the only thing refreshing
    /// the host.** `videoDidUpdateTime` below is driven by VLC's time-changed callback, so pausing
    /// silenced it and the skin was never told playback had stopped: it went on drawing — and
    /// hit-testing — a pause button. The click after that then died in `WMPMainView.mouseUp`,
    /// because its `mousedown` triggered the rebuild that finally saw `paused` and swapped the
    /// button, leaving `mouseup` over a different element than the one captured. Reported as
    /// "play then pause then play just breaks it".
    ///
    /// **Gated to the WMP family deliberately.** Classic, Original and `.wal` drive their transport
    /// from their own sources and none of them was measured against this call; CLAUDE.md's rule is
    /// that a shared change is gated on the mode rather than justified as a no-op. If the same
    /// staleness is ever shown in another family, widen it on that measurement.
    func videoDidChangePlaybackState(_ playing: Bool) {
        guard uiMode.controllerFamily == .wmp else { return }
        mainWindowController?.updatePlaybackState()
    }

    /// Called by video player to update time (for main window display)
    func videoDidUpdateTime(current: TimeInterval, duration: TimeInterval) {
        videoCurrentTime = current
        videoDuration = duration
        mainWindowController?.updateTime(current: current, duration: duration)
    }
    
    /// Whether video is the active playback source (video session is active)
    /// Returns true when a video is loaded in the video player (even if paused) OR when video casting is active
    /// This is used by playlist mini controls to route commands correctly
    var isVideoActivePlayback: Bool {
        // Video casting is active - controls should route to video cast
        if isVideoCastingActive {
            return true
        }
        
        // A video session is active if the video player is visible AND has a video loaded
        // (indicated by currentTitle being set). This is different from isVideoPlaying
        // which only returns true when actively playing (not paused).
        // `isVideoOutputVisible` and not `window.isVisible`: with the picture lent to a `.wal`
        // skin's video window this controller's own window is ordered out, and asking it would
        // answer "no video session" while a film plays in plain sight (B20).
        guard let controller = videoPlayerWindowController, controller.isVideoOutputVisible else {
            return false
        }
        // A film that has played to its end is not a session. Without this the readout keeps the
        // dead film's title and every transport keeps driving the corpse — the play button toggles
        // a finished player, the seek bar scrubs it, and audio can never take the transport back.
        // The content stays loaded (the picture is still up, and seeking back and pressing play
        // revives it); what ends here is the session. `isVideoContentActive` is the other question
        // — "is there a video window holding content" — and deliberately still answers yes.
        if controller.didReachEndOfMedia { return false }
        return controller.currentTitle != nil
    }

    /// True if a video is actively loaded in the player window or CastManager is video casting.
    /// Unlike isVideoActivePlayback, does NOT rely on VideoPlayerWindowController.isCastingVideo,
    /// and does NOT go false at end of media: a film that has run out still holds the window and
    /// still has to be torn down before audio takes over. This is the "is there content" question;
    /// `isVideoActivePlayback` is the "is video the transport" one.
    var isVideoContentActive: Bool {
        if case .video = CastManager.shared.currentCast { return true }
        guard let controller = videoPlayerWindowController, controller.isVideoOutputVisible else {
            return false
        }
        return controller.currentTitle != nil
    }

    /// Get current video playback state for main window display
    var videoPlaybackState: PlaybackState {
        if case .video = CastManager.shared.currentCast {
            return CastManager.shared.isVideoCastPlaying ? .playing : .paused
        }
        guard let controller = videoPlayerWindowController else { return .stopped }
        // A finished film is stopped, not paused. Nothing else could ever answer `.stopped` while a
        // controller exists, so without this a film that ran out reads `.paused` for good.
        if controller.didReachEndOfMedia { return .stopped }
        return controller.isPlaying ? .playing : .paused
    }
    
    // MARK: - ProjectM Visualization Window
    
    /// - Parameter routeToSkin: whether a loaded `.wal` skin's own AVS window may take this (B20a).
    ///   False is the deliberate bypass for the two things only our own window does — custom
    ///   fullscreen (`VIS_FS`) and the classic fallback the surface coordinator calls back into.
    func showProjectM(at restoredFrame: NSRect? = nil, restoringPresetIndex presetIndex: Int? = nil,
                      routeToSkin: Bool = true) {
        // One visualization window at a time: the Viz Cube is one.
        VizCubeWindowController.close()
        if routeToSkin,
           routeWinampModernSurface(.visualization, toggle: false, restoredFrame: restoredFrame) { return }
        if routeToSkin,
           routeWinampModernHostedWindow(.projectM, toggle: false, restoredFrame: restoredFrame) {
            if let presetIndex, presetIndex >= 0 {
                hostedProjectMView?.visualizationGLView?.restorePresetSelection(index: presetIndex)
            }
            return
        }
        // Our own window is going up, so the skin's comes down: one visualization at a time.
        hideWinampModernVisualizationWindow()
        let isNewWindow = projectMWindowController == nil
        if isNewWindow {
            switch auxiliaryControllerStyle {
            case .nullPlayerModern:
                projectMWindowController = ModernProjectMWindowController()
            case .classic, .wmp:
                projectMWindowController = ProjectMWindowController()
            }
        }
        markModeDependentWindow(projectMWindowController?.window)
        // When rebuilding the visualization window, stash the live preset before showWindow()
        // starts the display link. Otherwise the first render can queue the saved startup preset
        // and the immediate restore can be rejected by ProjectMWrapper's rapid-change guard.
        if let presetIndex, presetIndex >= 0 {
            projectMWindowController?.restorePresetSelection(index: presetIndex)
        }
        // **Positioned, then grown, then shown (W248)** — the same reordering as `showPlexBrowser`,
        // and for the same reason. `showWindow(nil)` starts the display link, so it stays last.
        if let window = projectMWindowController?.window {
            // A restored frame is state restoration's, for the first creation only.
            placeSideWindow(window, edge: .left, isNew: isNewWindow, restored: isNewWindow ? restoredFrame : nil,
                            remembered: lastProjectMFrame, rememberedDocked: lastProjectMFrameWasDocked)
        }
        presizeHostedWindow(projectMWindowController?.window)
        projectMWindowController?.showWindow(nil)
        applyAlwaysOnTopToWindow(projectMWindowController?.window)
        postLayoutChangeNotification()
    }
    
    /// Whether **a** visualization window is up — ours or the skin's (B20a).
    ///
    /// Both are asked, never one or the other. Answering only for the skin's while ours was on screen
    /// is what let the two exist at once: the menu believed nothing was open, so nothing ever closed
    /// the window that was, and two engines rendered side by side against the same audio.
    var isProjectMVisible: Bool {
        if projectMWindowController?.window?.isVisible == true { return true }
        if winampModernHostedController?.isHostedWindowVisible(.projectM) == true { return true }
        return winampModernSurfaces?.isSurfaceVisible(.visualization) == true
    }

    /// Put NullPlayer's own visualization window away, without touching the skin's.
    ///
    /// The rule this serves: **one visualization window at a time.** Whichever of the two is being
    /// shown puts the other away first, so a skin that owns the surface and a leftover window of ours
    /// (a restored session, a `VIS_FS` before Phase 48's fullscreen, a skin switched mid-session)
    /// cannot end up competing.
    func hideLocalVisualizationWindow() {
        if let controller = projectMWindowController, controller.window?.isVisible == true {
            rememberProjectMFrame()
            controller.stopRenderingForHide()
            controller.window?.orderOut(nil)
        }
        winampModernHostedController?.hideHostedWindow(.projectM)
    }

    /// The other half of the rule: put the skin's AVS window away before ours goes up.
    private func hideWinampModernVisualizationWindow() {
        guard let coordinator = winampModernSurfaces, coordinator.handles(.visualization),
              coordinator.isSurfaceVisible(.visualization) else { return }
        coordinator.toggleSurface(.visualization)
    }

    /// A `.wal` skin that owns the visualization has just finished loading. If our own window was the
    /// one showing it — a restored session, or the skin before this one had no AVS window — hand the
    /// visualization over rather than leaving two of them.
    func handOverVisualizationToSkinIfNeeded() {
        guard projectMWindowController?.window?.isVisible == true,
              winampModernSurfaces?.handles(.visualization) == true else { return }
        hideLocalVisualizationWindow()
        routeWinampModernSurface(.visualization, toggle: false)
    }
    
    /// Whether ProjectM is in fullscreen mode
    var isProjectMFullscreen: Bool {
        projectMWindowController?.isFullscreen ?? false
    }
    
    /// Toggle ProjectM fullscreen
    func toggleProjectMFullscreen() {
        projectMWindowController?.toggleFullscreen()
    }

    /// Step the visualization window's preset. A `.wal` skin's `VIS_NEXT`/`VIS_PREV` buttons are
    /// Winamp's "next/previous visualization"; with the visualization window up, its presets are
    /// what those buttons are pointing at.
    func stepVisualizationPreset(by delta: Int) {
        if let controller = projectMWindowController, controller.window?.isVisible == true {
            controller.stepPreset(by: delta)
        } else {
            hostedProjectMView?.visualizationGLView?.stepEnginePreset(by: delta)
        }
    }

    /// Show the visualization window and put it fullscreen — Winamp's `VIS_FS`, which starts the
    /// visualization if it is not already running.
    func showProjectMFullscreen() {
        // Our own window, never the skin's: custom fullscreen is this controller's, and a borderless
        // `.wal` container window has no fullscreen of its own to enter.
        if projectMWindowController?.window?.isVisible != true { showProjectM(routeToSkin: false) }
        guard !isProjectMFullscreen else { return }
        toggleProjectMFullscreen()
    }
    
    /// The debug console's window, once it has been opened.
    var debugConsoleWindow: NSWindow? { debugWindowController?.window }

    /// Whether the debug console window is visible
    var isDebugWindowVisible: Bool {
        debugWindowController?.window?.isVisible == true
    }
    
    func toggleProjectM() {
        // A window of ours that is actually on screen wins the toggle, whatever the skin declares:
        // it is the one the user is looking at, and leaving it open while toggling the skin's is how
        // two visualization windows used to appear at once.
        if let controller = projectMWindowController, controller.window?.isVisible == true {
            hideLocalVisualizationWindow()
            postLayoutChangeNotification()
            updateDockedChildWindows()
            return
        }
        if winampModernHostedController?.isHostedWindowVisible(.projectM) == true {
            winampModernHostedController?.hideHostedWindow(.projectM)
            postLayoutChangeNotification()
            updateDockedChildWindows()
            return
        }
        VizCubeWindowController.close()
        if routeWinampModernSurface(.visualization, toggle: true) { return }
        if routeWinampModernHostedWindow(.projectM, toggle: true) { return }
        if let controller = projectMWindowController, controller.window?.isVisible == true {
            rememberProjectMFrame()
            // Stop rendering before hiding to save CPU (orderOut doesn't trigger windowWillClose)
            controller.stopRenderingForHide()
            controller.window?.orderOut(nil)
        } else {
            showProjectM()
        }
        postLayoutChangeNotification()
        updateDockedChildWindows()
    }
    
    // MARK: - Spectrum Analyzer Window
    
    func showSpectrum(at restoredFrame: NSRect? = nil) {
        if routeWinampModernHostedWindow(.spectrum, toggle: false, restoredFrame: restoredFrame) { return }
        let isNewWindow = spectrumWindowController == nil
        if isNewWindow {
            switch auxiliaryControllerStyle {
            case .nullPlayerModern:
                spectrumWindowController = ModernSpectrumWindowController()
            case .classic, .wmp:
                spectrumWindowController = SpectrumWindowController()
            }
        }
        markModeDependentWindow(spectrumWindowController?.window)
        
        // Position BEFORE showing (unless restoring from saved state)
        if let window = spectrumWindowController?.window {
            applyCenterStackSizingConstraints(window, kind: .spectrum)
            let keepsLeftFrame = reopensWhereLeft(window)
            if let frame = restoredFrame, frame != .zero {
                applyRestoredCenterStackFrame(frame, to: window, kind: .spectrum)
            } else if !keepsLeftFrame {
                // By design: always reset to default when showing without a saved frame.
                // Same rationale as showPlaylist — stretch state is not persisted across toggles.
                if auxiliaryControllerStyle == .nullPlayerModern {
                    applyDefaultCenterStackFrameForCurrentHT(window, kind: .spectrum)
                } else {
                    (spectrumWindowController as? SpectrumWindowController)?.resetToDefaultFrame()
                }
                positionSubWindow(window)
            }
        }
        
        // W248: grown to interior + border while still off screen, so the window the user
        // sees is never resized under them a turn later.
        presizeHostedWindow(spectrumWindowController?.window)
        spectrumWindowController?.showWindow(nil)
        applyAlwaysOnTopToWindow(spectrumWindowController?.window)
        notifyMainWindowVisibilityChanged()
        postLayoutChangeNotification()
    }
    
    var isSpectrumVisible: Bool { isCenterStackWindowVisible(.spectrum) }
    
    /// Access the spectrum window when visible/internal geometry repairs need direct frame updates.
    var spectrumWindow: NSWindow? { centerStackWindow(.spectrum) }
    
    func toggleSpectrum() {
        if routeWinampModernHostedWindow(.spectrum, toggle: true) { return }
        if let controller = spectrumWindowController,
           let window = controller.window,
           window.isVisible {
            let closingFrame = window.frame
            // Stop rendering before hiding to save CPU (orderOut doesn't trigger windowWillClose)
            controller.stopRenderingForHide()
            window.orderOut(nil)
            slideUpWindowsBelow(closingFrame: closingFrame)
        } else {
            showSpectrum()
        }
        notifyMainWindowVisibilityChanged()
        _ = tightenClassicCenterStackIfNeeded()
        postLayoutChangeNotification()
        updateDockedChildWindows()
    }

    // MARK: - Audio Analysis Window

    func showAudioAnalysis(at restoredFrame: NSRect? = nil) {
        if routeWinampModernHostedWindow(.audioAnalysis, toggle: false, restoredFrame: restoredFrame) { return }
        let runningModernMode = isRunningModernUI
        if audioAnalysisWindowController == nil {
            if runningModernMode {
                audioAnalysisWindowController = ModernAudioAnalysisWindowController()
            } else {
                audioAnalysisWindowController = AudioAnalysisWindowController()
            }
        }
        markModeDependentWindow(audioAnalysisWindowController?.window)

        if let window = audioAnalysisWindowController?.window {
            applyCenterStackSizingConstraints(window, kind: .audioAnalysis)
            let keepsLeftFrame = reopensWhereLeft(window)
            if let frame = restoredFrame, frame != .zero {
                applyRestoredCenterStackFrame(frame, to: window, kind: .audioAnalysis)
            } else if !keepsLeftFrame {
                if runningModernMode {
                    applyDefaultCenterStackFrameForCurrentHT(window, kind: .audioAnalysis)
                } else {
                    (audioAnalysisWindowController as? AudioAnalysisWindowController)?.resetToDefaultFrame()
                }
                positionSubWindow(window)
            }
        }

        // W248: grown to interior + border while still off screen, so the window the user
        // sees is never resized under them a turn later.
        presizeHostedWindow(audioAnalysisWindowController?.window)
        audioAnalysisWindowController?.showWindow(nil)
        applyAlwaysOnTopToWindow(audioAnalysisWindowController?.window)
        notifyMainWindowVisibilityChanged()
        postLayoutChangeNotification()
    }

    var isAudioAnalysisVisible: Bool { isCenterStackWindowVisible(.audioAnalysis) }

    func toggleAudioAnalysis() {
        if routeWinampModernHostedWindow(.audioAnalysis, toggle: true) { return }
        if let controller = audioAnalysisWindowController,
           let window = controller.window,
           window.isVisible {
            let closingFrame = window.frame
            controller.stopRenderingForHide()
            window.orderOut(nil)
            slideUpWindowsBelow(closingFrame: closingFrame)
        } else {
            showAudioAnalysis()
        }
        notifyMainWindowVisibilityChanged()
        _ = tightenClassicCenterStackIfNeeded()
        postLayoutChangeNotification()
        updateDockedChildWindows()
    }

    // MARK: - PeppyMeter Window

    func showPeppyMeter(at restoredFrame: NSRect? = nil) {
        if routeWinampModernHostedWindow(.peppyMeter, toggle: false, restoredFrame: restoredFrame) { return }
        let runningModernMode = isRunningModernUI
        if peppyMeterWindowController == nil {
            if runningModernMode {
                peppyMeterWindowController = ModernPeppyMeterWindowController()
            } else {
                peppyMeterWindowController = PeppyMeterWindowController()
            }
        }
        markModeDependentWindow(peppyMeterWindowController?.window)

        if let window = peppyMeterWindowController?.window {
            applyCenterStackSizingConstraints(window, kind: .peppyMeter)
            let keepsLeftFrame = reopensWhereLeft(window)
            if let frame = restoredFrame, frame != .zero {
                applyRestoredCenterStackFrame(frame, to: window, kind: .peppyMeter)
            } else if !keepsLeftFrame {
                if runningModernMode {
                    applyDefaultCenterStackFrameForCurrentHT(window, kind: .peppyMeter)
                } else {
                    (peppyMeterWindowController as? PeppyMeterWindowController)?.resetToDefaultFrame()
                }
                positionSubWindow(window)
            }
        }

        // W248: grown to interior + border while still off screen, so the window the user
        // sees is never resized under them a turn later.
        presizeHostedWindow(peppyMeterWindowController?.window)
        peppyMeterWindowController?.showWindow(nil)
        applyAlwaysOnTopToWindow(peppyMeterWindowController?.window)
        notifyMainWindowVisibilityChanged()
        postLayoutChangeNotification()
    }

    var isPeppyMeterVisible: Bool { isCenterStackWindowVisible(.peppyMeter) }

    var isPeppyMeterFullscreen: Bool {
        if let window = winampModernHostedController?.hostedWindow(ifMaterialized: .peppyMeter) {
            return window.styleMask.contains(.fullScreen)
        }
        return peppyMeterWindowController?.isFullscreen ?? false
    }

    func togglePeppyMeterFullscreen() {
        if winampModernHostedController?.handlesHostedWindow(.peppyMeter) == true {
            if !isPeppyMeterVisible { showPeppyMeter() }
            winampModernHostedController?.hostedWindow(ifMaterialized: .peppyMeter)?.toggleFullScreen(nil)
            return
        }
        if peppyMeterWindowController?.window?.isVisible == true {
            peppyMeterWindowController?.toggleFullscreen()
        } else {
            showPeppyMeter()
            peppyMeterWindowController?.toggleFullscreen()
        }
    }

    func togglePeppyMeter() {
        if routeWinampModernHostedWindow(.peppyMeter, toggle: true) { return }
        if let controller = peppyMeterWindowController,
           let window = controller.window,
           window.isVisible {
            if controller.isFullscreen {
                controller.toggleFullscreen()
            }
            let closingFrame = window.frame
            controller.stopRenderingForHide()
            window.orderOut(nil)
            slideUpWindowsBelow(closingFrame: closingFrame)
        } else {
            showPeppyMeter()
        }
        notifyMainWindowVisibilityChanged()
        _ = tightenClassicCenterStackIfNeeded()
        postLayoutChangeNotification()
        updateDockedChildWindows()
    }

    // MARK: - Art Window

    func showArt(at restoredFrame: NSRect? = nil) {
        if routeWinampModernHostedWindow(.art, toggle: false, restoredFrame: restoredFrame) { return }
        let controller = artWindowController ?? (isRunningModernUI ? .modern() : .classic())
        artWindowController = controller
        guard let window = controller.window else { return }
        markModeDependentWindow(window)

        applyCenterStackSizingConstraints(window, kind: .art)
        let keepsLeftFrame = reopensWhereLeft(window)
        if let frame = restoredFrame, frame != .zero {
            applyRestoredCenterStackFrame(frame, to: window, kind: .art)
        } else if !keepsLeftFrame {
            controller.resetToDefaultFrame()
            positionSubWindow(window)
        }

        presizeHostedWindow(window)
        controller.showWindow(nil)
        applyAlwaysOnTopToWindow(window)
        notifyMainWindowVisibilityChanged()
        postLayoutChangeNotification()
    }

    var isArtVisible: Bool { isCenterStackWindowVisible(.art) }

    func toggleArt() {
        if routeWinampModernHostedWindow(.art, toggle: true) { return }
        if let controller = artWindowController, let window = controller.window, window.isVisible {
            if controller.isFullscreen { controller.toggleFullscreen() }
            let closingFrame = window.frame
            controller.tearDown()
            window.orderOut(nil)
            slideUpWindowsBelow(closingFrame: closingFrame)
        } else {
            showArt()
        }
        notifyMainWindowVisibilityChanged()
        _ = tightenClassicCenterStackIfNeeded()
        postLayoutChangeNotification()
        updateDockedChildWindows()
    }

    // MARK: - Network Monitor Window

    func showNetworkMonitor(at restoredFrame: NSRect? = nil) {
        if routeWinampModernHostedWindow(.flow, toggle: false, restoredFrame: restoredFrame) { return }
        let runningModernMode = isRunningModernUI
        if networkMonitorWindowController == nil {
            if runningModernMode {
                networkMonitorWindowController = ModernNetworkMonitorWindowController()
            } else {
                networkMonitorWindowController = NetworkMonitorWindowController()
            }
        }
        markModeDependentWindow(networkMonitorWindowController?.window)

        if let window = networkMonitorWindowController?.window {
            applyCenterStackSizingConstraints(window, kind: .networkMonitor)
            let keepsLeftFrame = reopensWhereLeft(window)
            if let frame = restoredFrame, frame != .zero {
                applyRestoredCenterStackFrame(frame, to: window, kind: .networkMonitor)
            } else if !keepsLeftFrame {
                if runningModernMode {
                    applyDefaultCenterStackFrameForCurrentHT(window, kind: .networkMonitor)
                } else {
                    (networkMonitorWindowController as? NetworkMonitorWindowController)?.resetToDefaultFrame()
                }
                positionSubWindow(window)
            }
        }

        // W248: grown to interior + border while still off screen, so the window the user
        // sees is never resized under them a turn later.
        presizeHostedWindow(networkMonitorWindowController?.window)
        networkMonitorWindowController?.showWindow(nil)
        applyAlwaysOnTopToWindow(networkMonitorWindowController?.window)
        notifyMainWindowVisibilityChanged()
        postLayoutChangeNotification()
    }

    var isNetworkMonitorVisible: Bool { isCenterStackWindowVisible(.networkMonitor) }

    func toggleNetworkMonitor() {
        if routeWinampModernHostedWindow(.flow, toggle: true) { return }
        if let controller = networkMonitorWindowController,
           let window = controller.window,
           window.isVisible {
            let closingFrame = window.frame
            controller.stopMonitoringForHide()
            window.orderOut(nil)
            slideUpWindowsBelow(closingFrame: closingFrame)
        } else {
            showNetworkMonitor()
        }
        notifyMainWindowVisibilityChanged()
        _ = tightenClassicCenterStackIfNeeded()
        postLayoutChangeNotification()
        updateDockedChildWindows()
    }

    // MARK: - Auxiliary windows (Sonos Rooms, Stream Ripper, Lyrics)

    var isSonosVisible: Bool { isCenterStackWindowVisible(.sonos) }
    var isRipVisible: Bool { isCenterStackWindowVisible(.rip) }

    func showSonos(at restoredFrame: NSRect? = nil) {
        showAuxiliaryWindow(.sonos, hosted: .sonos, controller: \.sonosWindowController, make: SonosWindowController.init,
                            defaultSize: NSSize(width: 360, height: 260),
                            restoredFrame: restoredFrame)
    }

    func toggleSonos() { toggleAuxiliaryWindow(.sonos, controller: sonosWindowController) { showSonos() } }

    /// Opens the Stream Ripper; `focusURL` focuses its URL field, pre-filled from the clipboard
    /// (Libraries → YouTube → Rip URL…).
    func showRip(at restoredFrame: NSRect? = nil, focusURL: Bool = false) {
        let controller = showAuxiliaryWindow(.rip, hosted: .rip, controller: \.ripWindowController, make: RipWindowController.init,
                                             defaultSize: NSSize(width: 380, height: 400), restoredFrame: restoredFrame)
        guard focusURL else { return }
        let hosted = winampModernHostedController?.hostedWindowSurface(.rip) as? RipWindowView
        (controller?.ripView ?? hosted)?.focusURLField()
    }

    func toggleRip() { toggleAuxiliaryWindow(.rip, controller: ripWindowController) { showRip() } }

    /// Shows an auxiliary center-stack window, building its controller on first use, or routes it
    /// into the running `.wal` skin's container (returning nil).
    @discardableResult
    func showAuxiliaryWindow<Controller: AuxiliarySurfaceWindowController>(
        _ kind: CenterStackWindowKind, hosted: WinampModernHostedWindowID,
        controller slot: ReferenceWritableKeyPath<WindowManager, Controller?>, make: () -> Controller,
        defaultSize: NSSize, restoredFrame: NSRect?
    ) -> Controller? {
        if routeWinampModernHostedWindow(hosted, toggle: false, restoredFrame: restoredFrame) { return nil }
        let created = self[keyPath: slot] == nil
        if created { self[keyPath: slot] = make() }
        guard let controller = self[keyPath: slot], let window = controller.window else { return nil }
        markModeDependentWindow(window)
        if !isRunningModernUI { applyCenterStackMinimumSize(window, kind: kind) }
        applyCenterStackSizingConstraints(window, kind: kind)
        let keepsLeftFrame = reopensWhereLeft(window)
        if let restoredFrame, restoredFrame != .zero {
            applyRestoredCenterStackFrame(restoredFrame, to: window, kind: kind)
        } else if keepsLeftFrame {
            // Free-floating family: where the user left it.
        } else if created {
            window.setContentSize(nativeWindowDefaultSize(for: window) ?? defaultSize)
            if isRunningModernUI { applyDefaultCenterStackFrameForCurrentHT(window, kind: kind) }
            positionSubWindow(window)
        } else if !window.isVisible, controller.wasDockedWhenHidden
                    || uiMode.controllerFamily.hostsForeignSkin && !uiMode.controllerFamily.isOwnCanvas {
            // Here `keepsLeftFrame` is false, so a foreign-skin window is unregistered: a skin switch
            // forgot it, and it takes the placement beside the skin, docked or detached alike.
            // A family that is its own canvas keeps the old rule (only a window hidden docked is re-placed).
            positionSubWindow(window)
        }
        presizeHostedWindow(window)
        controller.showWindow(nil)
        applyAlwaysOnTopToWindow(window)
        notifyMainWindowVisibilityChanged()
        postLayoutChangeNotification()
        updateDockedChildWindows()
        return controller
    }

    func toggleAuxiliaryWindow(_ hosted: WinampModernHostedWindowID,
                               controller: AuxiliarySurfaceWindowController?, show: () -> Void) {
        if routeWinampModernHostedWindow(hosted, toggle: true) { return }
        if let window = controller?.window, window.isVisible {
            let frame = window.frame
            controller?.prepareForUITeardown()
            window.orderOut(nil)
            // No stack in WMP: hiding one window must not move the others (as closing it doesn't).
            if !uiMode.controllerFamily.hostsForeignSkin { slideUpWindowsBelow(closingFrame: frame) }
        } else { show() }
        notifyMainWindowVisibilityChanged()
        postLayoutChangeNotification()
        updateDockedChildWindows()
    }

    // MARK: - Cava Window

    func showCava(at restoredFrame: NSRect? = nil) {
        if routeWinampModernHostedWindow(.cava, toggle: false, restoredFrame: restoredFrame) { return }
        let runningModernMode = isRunningModernUI
        if cavaWindowController == nil {
            if runningModernMode {
                cavaWindowController = ModernCavaWindowController()
            } else {
                cavaWindowController = CavaWindowController()
            }
        }
        markModeDependentWindow(cavaWindowController?.window)

        if let window = cavaWindowController?.window {
            applyCenterStackSizingConstraints(window, kind: .cava)
            let keepsLeftFrame = reopensWhereLeft(window)
            if let frame = restoredFrame, frame != .zero {
                applyRestoredCenterStackFrame(frame, to: window, kind: .cava)
            } else if !keepsLeftFrame {
                if runningModernMode {
                    applyDefaultCenterStackFrameForCurrentHT(window, kind: .cava)
                } else {
                    (cavaWindowController as? CavaWindowController)?.resetToDefaultFrame()
                }
                positionSubWindow(window)
            }
        }

        // W248: grown to interior + border while still off screen, so the window the user
        // sees is never resized under them a turn later.
        presizeHostedWindow(cavaWindowController?.window)
        cavaWindowController?.showWindow(nil)
        applyAlwaysOnTopToWindow(cavaWindowController?.window)
        notifyMainWindowVisibilityChanged()
        postLayoutChangeNotification()
    }

    var isCavaVisible: Bool { isCenterStackWindowVisible(.cava) }

    func toggleCava() {
        if routeWinampModernHostedWindow(.cava, toggle: true) { return }
        if let controller = cavaWindowController,
           let window = controller.window,
           window.isVisible {
            let closingFrame = window.frame
            controller.stopRenderingForHide()
            window.orderOut(nil)
            slideUpWindowsBelow(closingFrame: closingFrame)
        } else {
            showCava()
        }
        notifyMainWindowVisibilityChanged()
        _ = tightenClassicCenterStackIfNeeded()
        postLayoutChangeNotification()
        updateDockedChildWindows()
    }

    // MARK: - Waveform Window

    func showWaveform(at restoredFrame: NSRect? = nil) {
        if routeWinampModernHostedWindow(.waveform, toggle: false, restoredFrame: restoredFrame) {
            if let surface = winampModernHostedController?.hostedWindowSurface(.waveform)
                as? WinampModernHostedWaveformSurface {
                surface.updateTrack(audioEngine.currentTrack)
                surface.updateTime(current: audioEngine.currentTime, duration: audioEngine.duration)
            }
            return
        }
        let isNewWindow = waveformWindowController == nil
        if isNewWindow {
            switch auxiliaryControllerStyle {
            case .nullPlayerModern:
                waveformWindowController = ModernWaveformWindowController()
            case .classic, .wmp:
                waveformWindowController = WaveformWindowController()
            }
        }
        markModeDependentWindow(waveformWindowController?.window)

        if let window = waveformWindowController?.window {
            let classicController = waveformWindowController as? WaveformWindowController
            applyCenterStackSizingConstraints(window, kind: .waveform)
            let keepsLeftFrame = reopensWhereLeft(window)
            if let frame = restoredFrame, frame != .zero {
                classicController?.clearPendingFrameReset()
                applyRestoredCenterStackFrame(frame, to: window, kind: .waveform)
            } else if !keepsLeftFrame {
                if auxiliaryControllerStyle == .nullPlayerModern {
                    applyDefaultCenterStackFrameForCurrentHT(window, kind: .waveform)
                } else {
                    // Classic waveform should only reset after explicit close + reopen.
                    // orderOut/show cycles and unrelated layout changes must preserve user size.
                    let shouldResetClassicFrame = classicController?.consumeShouldResetFrameOnNextShow() ?? isNewWindow
                    if shouldResetClassicFrame {
                        classicController?.resetToDefaultFrame()
                    }
                }
                positionSubWindow(window)
            }
        }

        // W248: grown to interior + border while still off screen, so the window the user
        // sees is never resized under them a turn later.
        presizeHostedWindow(waveformWindowController?.window)
        waveformWindowController?.showWindow(nil)
        waveformWindowController?.updateTrack(audioEngine.currentTrack)
        waveformWindowController?.updateTime(current: audioEngine.currentTime, duration: audioEngine.duration)
        applyAlwaysOnTopToWindow(waveformWindowController?.window)
        notifyMainWindowVisibilityChanged()
        postLayoutChangeNotification()
    }

    var isWaveformVisible: Bool { isCenterStackWindowVisible(.waveform) }

    /// Access the waveform window when visible/internal geometry repairs need direct frame updates.
    var waveformWindow: NSWindow? { centerStackWindow(.waveform) }

    func toggleWaveform() {
        if routeWinampModernHostedWindow(.waveform, toggle: true) {
            if isWaveformVisible, let surface = winampModernHostedController?.hostedWindowSurface(.waveform)
                as? WinampModernHostedWaveformSurface {
                surface.updateTrack(audioEngine.currentTrack)
                surface.updateTime(current: audioEngine.currentTime, duration: audioEngine.duration)
            }
            return
        }
        if let controller = waveformWindowController,
           let window = controller.window,
           window.isVisible {
            let closingFrame = window.frame
            controller.stopLoadingForHide()
            window.orderOut(nil)
            slideUpWindowsBelow(closingFrame: closingFrame)
        } else {
            showWaveform()
        }
        notifyMainWindowVisibilityChanged()
        _ = tightenClassicCenterStackIfNeeded()
        postLayoutChangeNotification()
        updateDockedChildWindows()
    }

    func updateWaveformTrack(_ track: Track?) {
        (winampModernHostedController?.hostedWindowSurface(.waveform)
            as? WinampModernHostedWaveformSurface)?.updateTrack(track)
        waveformWindowController?.updateTrack(track)
    }

    func updateWaveformTime(current: TimeInterval, duration: TimeInterval) {
        (winampModernHostedController?.hostedWindowSurface(.waveform)
            as? WinampModernHostedWaveformSurface)?.updateTime(current: current, duration: duration)
        waveformWindowController?.updateTime(current: current, duration: duration)
    }

    func reloadWaveform(force: Bool) {
        (winampModernHostedController?.hostedWindowSurface(.waveform)
            as? WinampModernHostedWaveformSurface)?.reloadWaveform(force: force)
        waveformWindowController?.reloadWaveform(force: force)
    }

    func clearCurrentWaveformCache() {
        (winampModernHostedController?.hostedWindowSurface(.waveform)
            as? WinampModernHostedSurface)?.suspend()
        waveformWindowController?.stopLoadingForHide()
        let track = audioEngine.currentTrack
        Task {
            await WaveformCacheService.shared.clearCache(for: track)
            await MainActor.run {
                WindowManager.shared.reloadWaveform(force: false)
            }
        }
    }

    func toggleWaveformCuePoints() {
        let current = UserDefaults.standard.bool(forKey: "waveformShowCuePoints")
        UserDefaults.standard.set(!current, forKey: "waveformShowCuePoints")
        (winampModernHostedController?.hostedWindowSurface(.waveform)
            as? WinampModernHostedWaveformSurface)?.updateTrack(audioEngine.currentTrack)
        waveformWindowController?.updateTrack(audioEngine.currentTrack)
    }

    func isWaveformTransparentBackgroundEnabled() -> Bool {
        WaveformAppearancePreferences.transparentBackgroundEnabled(
            isRunningModernUI: isRunningModernUI,
            modernSkinName: ModernSkinEngine.shared.currentSkinName
        )
    }

    func toggleWaveformTransparentBackground() {
        WaveformAppearancePreferences.setTransparentBackgroundEnabled(!isWaveformTransparentBackgroundEnabled())
    }

    func toggleWaveformTooltip() {
        let current = UserDefaults.standard.bool(forKey: "waveformHideTooltip")
        UserDefaults.standard.set(!current, forKey: "waveformHideTooltip")
        (winampModernHostedController?.hostedWindowSurface(.waveform)
            as? WinampModernHostedWaveformSurface)?.updateTrack(audioEngine.currentTrack)
        waveformWindowController?.updateTrack(audioEngine.currentTrack)
    }
    
    // MARK: - Debug Window
    
    /// Show the debug console window
    func showDebugWindow() {
        if debugWindowController == nil {
            // Start capturing BEFORE creating the window so toolbar shows correct state
            DebugConsoleManager.shared.startCapturing()
            debugWindowController = DebugWindowController()
        }
        debugWindowController?.showWindow(nil)
        debugWindowController?.window?.makeKeyAndOrderFront(nil)
    }
    
    /// Toggle debug console window visibility
    func toggleDebugWindow() {
        if isDebugWindowVisible {
            debugWindowController?.window?.orderOut(nil)
        } else {
            showDebugWindow()
        }
    }
    
    // MARK: - Visualization Settings

    /// The hosted ProjectM view inside a `.wal` skin frame, if one has been materialized.
    private var hostedProjectMView: ModernProjectMView? {
        winampModernHostedController?.hostedWindowSurface(.projectM) as? ModernProjectMView
    }

    /// Whether projectM visualization is available
    var isProjectMAvailable: Bool {
        projectMWindowController?.isProjectMAvailable
            ?? hostedProjectMView?.visualizationGLView?.isProjectMAvailable
            ?? false
    }

    /// Current visualization preset index
    var visualizationPresetIndex: Int? {
        projectMWindowController?.currentPresetIndex
            ?? hostedProjectMView?.visualizationGLView?.projectMPresetIndex
    }

    /// The visualization engine running inside the loaded `.wal` skin's own AVS window, if it has
    /// one and a scene has made it (B20a). The Visualizations menu drives it alongside our own
    /// window, so the two can never disagree about which engine is running.
    var winampModernVisualizationSurface: WinampModernVisualizationSurface? {
        return walEngineController?.embeddedVisualizationSurface
    }

    /// Current visualization engine type
    var visualizationEngineType: VisualizationType {
        projectMWindowController?.currentEngineType
            ?? hostedProjectMView?.visualizationGLView?.currentEngineType
            ?? winampModernVisualizationSurface?.engineType ?? {
            if let raw = UserDefaults.standard.string(forKey: "visualizationEngineType"),
               let type = VisualizationType(rawValue: raw) {
                return type
            }
            return .projectM
        }()
    }

    /// Switch visualization engine if the window exists; otherwise persist for next creation.
    func switchVisualizationEngine(to type: VisualizationType) {
        UserDefaults.standard.set(type.rawValue, forKey: "visualizationEngineType")
        projectMWindowController?.switchEngine(to: type)
        hostedProjectMView?.visualizationGLView?.switchEngine(to: type)
        winampModernVisualizationSurface?.switchEngine(to: type)
    }

    /// Reset visualization-window preferences to defaults and force the live view to re-read them.
    func resetVisualizationWindowPreferences() {
        UserDefaults.standard.set(VisualizationType.projectM.rawValue, forKey: "visualizationEngineType")
        projectMWindowController?.resetVisualizationWindowPreferences()
        hostedProjectMView?.resetVisualizationWindowPreferences()
        // Live Fluid views, including a skin's effects surface, reset their own palettes and re-read
        // the cleared finish, intensity and colours.
        NotificationCenter.default.post(name: FluidEngine.resetNotification, object: nil)
        NotificationCenter.default.post(name: FluidEngine.settingsChanged, object: nil)
    }

    /// Force the open standalone Cava window (if any) to re-read tuning and re-derive its
    /// skin-default colors after "Reset All Visualization Preferences" cleared its keys.
    func refreshCavaWindowAfterReset() {
        (winampModernHostedController?.hostedWindowSurface(.cava)
            as? WinampModernHostedCavaSurface)?.refreshAfterReset()
        cavaWindowController?.refreshAfterReset()
        compactWindowController?.refreshCompactBackdrop()
        plexBrowserWindowController?.refreshLibraryBackdrop()
    }
    

    /// Build the visualization window's full controls menu when the window has been created.
    func buildVisualizationMenu() -> NSMenu? {
        projectMWindowController?.buildVisualizationMenu()
            ?? hostedProjectMView?.buildVisualizationMenu()
    }

    /// Select a visualization preset by index
    func selectVisualizationPreset(at index: Int) {
        projectMWindowController?.selectPreset(at: index, hardCut: false)
        hostedProjectMView?.visualizationGLView?.selectProjectMPreset(at: index, hardCut: false)
    }

    func notifyMainWindowVisibilityChanged() {
        mainWindowController?.windowVisibilityDidChange()
        guard let windows = windowsAwaitingPlayerShow, uiMode.controllerFamily == .winampModern,
              let player = mainWindowController?.window, player.isVisible else { return }
        windowsAwaitingPlayerShow = nil
        fitWinampModernScene(player: player, playerWide: windows.filter(\.isVisible))
    }

    /// `playerWide` set to the `.wal` player's width (B245), then the scene tiled around it (B56a).
    private func fitWinampModernScene(player: NSWindow, playerWide: [NSWindow]) {
        isSnappingWindow = true
        for window in playerWide {
            var frame = window.frame
            frame.size.width = max(window.minSize.width, matchingWidth(player, drawnAt: playerScale))
            window.setFrame(frame, display: true, animate: false)
        }
        arrangeWinampModernScene(player: player)
        isSnappingWindow = false
    }
    
    // MARK: - Skin Management

    enum ClassicSkinImportError: LocalizedError {
        case unsupportedExtension(String)

        var errorDescription: String? {
            switch self {
            case .unsupportedExtension(let ext):
                return "Expected a .wsz skin file, got .\(ext)"
            }
        }
    }
    
    
    @discardableResult
    func loadSkin(from url: URL, userDefaults: UserDefaults = .standard) -> Bool {
        loadClassicSkin(from: url, userDefaults: userDefaults, resetCavaAppearance: true)
    }

    /// Restore a persisted classic skin without treating launch as an explicit skin change.
    @discardableResult
    func restoreClassicSkin(from url: URL, userDefaults: UserDefaults = .standard) -> Bool {
        loadClassicSkin(from: url, userDefaults: userDefaults, resetCavaAppearance: false)
    }

    @discardableResult
    private func loadClassicSkin(
        from url: URL,
        userDefaults: UserDefaults,
        resetCavaAppearance: Bool
    ) -> Bool {
        do {
            let skin = try SkinLoader.shared.load(from: url)
            currentSkin = skin
            currentSkinPath = url.path
            // Persist last used classic skin for easy reload when switching UI modes
            userDefaults.set(url.path, forKey: WindowManager.lastClassicSkinPathKey)
            if resetCavaAppearance {
                CavaSettings.resetAppearanceForSkinChange()
            }
            notifySkinChanged()
            return true
        } catch {
            print("Failed to load skin: \(error)")
            return false
        }
    }

    /// Import a classic `.wsz` skin into the persistent user skins directory.
    /// Returns the canonical imported URL used for future selection.
    @discardableResult
    func importClassicSkin(from sourceURL: URL) throws -> URL {
        try Self.importClassicSkin(from: sourceURL, to: skinsDirectoryURL)
    }
    
    private func loadDefaultSkin() {
        // 1. Try last used skin from UserDefaults
        if let lastPath = UserDefaults.standard.string(forKey: WindowManager.lastClassicSkinPathKey),
           FileManager.default.fileExists(atPath: lastPath) {
            do {
                currentSkin = try SkinLoader.shared.load(from: URL(fileURLWithPath: lastPath))
                currentSkinPath = lastPath
                seedClassicVisualizationDefaults()
                return
            } catch {
                NSLog("Failed to restore last skin: \(error)")
            }
        }
        
        // 2. Try bundled default skin from app resources
        if let bundledURL = findBundledClassicSkin("NullPlayer-Silver") {
            do {
                currentSkin = try SkinLoader.shared.load(from: bundledURL)
                seedClassicVisualizationDefaults()
                return
            } catch {
                NSLog("Failed to load bundled skin: \(error)")
            }
        }
        
        // 3. Fallback: unskinned native macOS rendering
        currentSkin = SkinLoader.shared.loadDefault()
        seedClassicVisualizationDefaults()
    }
    
    private func findBundledClassicSkin(_ name: String) -> URL? {
        let bundle = Bundle.main
        guard let resourceURL = bundle.resourceURL else { return nil }
        // Mirror search paths from ModernSkinLoader.findBundledSkinDirectory()
        let searchPaths = [
            resourceURL.appendingPathComponent("Resources/Skins/\(name).wsz"),
            resourceURL.appendingPathComponent("NullPlayer_NullPlayer.bundle/Resources/Skins/\(name).wsz"),
            resourceURL.appendingPathComponent("Skins/\(name).wsz"),
        ]
        for path in searchPaths {
            if FileManager.default.fileExists(atPath: path.path) {
                return path
            }
        }
        return nil
    }
    
    /// The Classic skin Classic mode reopens with — a path in the Skins folder, or absent for the
    /// bundled NullPlayer-Silver.
    static let lastClassicSkinPathKey = "lastClassicSkinPath"

    /// The Classic skin "Remove …" would take: the loaded one in Classic mode, otherwise the one
    /// Classic reopens with — and only when it lives in the Skins folder, since the bundled skin
    /// has no file to remove.
    func removableClassicSkinURL() -> URL? {
        let path = uiMode == .classic
            ? currentSkinPath
            : UserDefaults.standard.string(forKey: Self.lastClassicSkinPathKey)
        guard let path else { return nil }
        let url = URL(fileURLWithPath: path).standardizedFileURL
        guard url.deletingLastPathComponent().path == skinsDirectoryURL.standardizedFileURL.path,
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }

    /// Moves a Skins-folder skin to the Trash and forgets it as the one Classic reopens with. The
    /// caller loads the bundled skin when Classic is on screen.
    func trashClassicSkin(at url: URL) throws {
        try FileManager.default.trashItem(at: url, resultingItemURL: nil)
        UserDefaults.standard.removeObject(forKey: Self.lastClassicSkinPathKey)
    }

    /// Load the bundled default classic skin (NullPlayer-Silver) at runtime
    func loadBundledDefaultSkin() {
        if let bundledURL = findBundledClassicSkin("NullPlayer-Silver") {
            do {
                currentSkin = try SkinLoader.shared.load(from: bundledURL)
                currentSkinPath = nil
                UserDefaults.standard.removeObject(forKey: WindowManager.lastClassicSkinPathKey)
                CavaSettings.resetAppearanceForSkinChange()
                notifySkinChanged()
                return
            } catch {
                NSLog("Failed to load bundled default skin: \(error)")
            }
        }
        // Fallback: unskinned
        currentSkin = SkinLoader.shared.loadDefault()
        currentSkinPath = nil
        UserDefaults.standard.removeObject(forKey: WindowManager.lastClassicSkinPathKey)
        CavaSettings.resetAppearanceForSkinChange()
        notifySkinChanged()
    }

    func acquireSharedVisClassicBridge() -> VisClassicBridge {
        if let b = sharedVisClassicBridge { return b }
        let bridge = VisClassicBridge(width: 576, height: 128, scope: .spectrumWindow)!
        bridge.setReferenceWidth(VisClassicBridge.standardReferenceWidth)
        sharedVisClassicBridge = bridge
        return bridge
    }

    /// Dedicated bridge for the main window's embedded analyzer, scoped to `.mainWindow`
    /// so it loads and persists its own profile independently of the dedicated spectrum
    /// window (which uses `acquireSharedVisClassicBridge`). This realizes the window-scoped
    /// vis_classic profile independence and lets metal skins default the main-window
    /// analyzer to a per-finish profile without clobbering the spectrum window's choice.
    func acquireMainWindowVisClassicBridge() -> VisClassicBridge {
        if let b = mainWindowVisClassicBridge { return b }
        let bridge = VisClassicBridge(width: 576, height: 128, scope: .mainWindow)!
        bridge.setReferenceWidth(VisClassicBridge.standardReferenceWidth)
        mainWindowVisClassicBridge = bridge
        return bridge
    }

    /// The default vis_classic profile for the classic UI. Classic skins do not go
    /// through `ModernSkinEngine`, so this is the single source of truth for their
    /// analyzer default (used both on classic skin load and on a visualization reset
    /// performed while the classic UI is active).
    static let classicVisClassicProfileName = "Purple Neon"

    /// Writes the classic-UI visualization defaults (vis_classic in the Spectrum window,
    /// "Purple Neon" profile + fit-to-width) for the given reset scope, WITHOUT posting refresh
    /// notifications. It leaves the main-window mode alone: entering Classic keeps the mode Classic
    /// last chose (M39), and only a reset writes Spectrum, in `VisualizationPreferences`.
    /// `VisualizationPreferences.reset` calls this when the classic UI is active so a
    /// reset restores classic's own defaults instead of the modern skin engine's
    /// current skin (which would wrongly apply e.g. NeonWave's "Lavender Pink Tips").
    /// The Classic launch passes `onlyIfUnset: true`: it seeds a fresh install, whose fallbacks
    /// (Classic mode in the Spectrum window, the first profile alphabetically) are not Classic's
    /// defaults, and never overrides a choice the user already saved.
    /// The caller is responsible for posting the appropriate refresh notifications.
    func writeClassicVisualizationDefaultKeys(
        for scope: VisualizationPreferenceResetScope,
        defaults: UserDefaults = .standard,
        onlyIfUnset: Bool = false
    ) {
        func put(_ value: Any, _ key: String) {
            if !onlyIfUnset || defaults.object(forKey: key) == nil {
                defaults.set(value, forKey: key)
            }
        }
        let classicProfile = Self.classicVisClassicProfileName

        if scope == .mainWindow || scope == .all {
            put(classicProfile, "visClassicLastProfileName.mainWindow")
            put(true, "visClassicFitToWidth.mainWindow")
        }
        if scope == .spectrumWindow || scope == .all {
            put(SpectrumQualityMode.visClassicExact.rawValue, "spectrumQualityMode")
            put(classicProfile, "visClassicLastProfileName.spectrumWindow")
            put(true, "visClassicFitToWidth.spectrumWindow")
        }

        // Legacy fallback keys are still read by VisClassicBridge.
        put(classicProfile, "visClassicLastProfileName")
        put(true, "visClassicFitToWidth")
    }

    /// Which families may have Classic's visualization defaults written over their session.
    ///
    /// **W214.** `isRunningModernUI` answers a two-way question in a four-family world: it is
    /// `false` for `.wmz` as much as for `.classic`, so a guard written to mean "not Modern"
    /// admitted a WMP session — and a `.wal` one. Only Classic takes Classic's defaults: `.wal` and
    /// `.wmz` pick their vis_classic profile from the skin's colours (`VisClassicProfileMatcher`).
    /// Pure so every family can be pinned without a running window.
    static func appliesClassicVisualizationDefaults(family: PlayerUIControllerFamily) -> Bool {
        family == .classic
    }

    /// Seeds Classic's visualization defaults at launch, writing only keys never written before.
    /// A Classic skin carries no visualization settings, so a skin load — at launch or a pick —
    /// must not override what the user chose (M38); a reset or a switch into Classic still writes
    /// all of them.
    private func seedClassicVisualizationDefaults() {
        // Classic and modern skins are independent. WindowManager still loads the
        // remembered classic skin at startup so it is ready if the user switches UI
        // modes, but its visualization defaults must not overwrite modern scoped
        // profile preferences while the modern UI is active.
        //
        // W214: `!isRunningModernUI` is false for `.wmz` as well as `.classic`, so picking a
        // classic skin from Skins > Classic while WMP is running used to rewrite the WMP
        // session's own vis keys to classic's defaults and post the live profile-load
        // commands — measured on screen as the Spectrum Analyzer flipping from "Enhanced" to
        // vis_classic / "Purple Neon" while the WMP window never changed at all. Gate on the
        // family: only `.classic` takes these. `.wal` used to take them too — and since the classic
        // skin loads at every launch in every mode, every `.wal` launch reset the Spectrum window to
        // "Purple Neon". `.wal` and `.wmz` now match a profile to the skin instead.
        guard Self.appliesClassicVisualizationDefaults(family: runningControllerFamily) else { return }
        writeClassicVisualizationDefaultKeys(for: .all, defaults: .standard, onlyIfUnset: true)
    }
    
    private func notifySkinChanged() {
        // Notify all windows to redraw with new skin
        mainWindowController?.skinDidChange()
        playlistWindowController?.skinDidChange()
        equalizerWindowController?.skinDidChange()
        plexBrowserWindowController?.skinDidChange()
        projectMWindowController?.skinDidChange()
        for feature in CenterStackFeature.allCases {
            centerStackFeatureWindow(feature).controller?.skinDidChange()
        }
        compactWindowController?.skinDidChange()
        NotificationCenter.default.post(name: .classicSkinDidChange, object: nil)
    }

    // MARK: - Skin Discovery
    
    /// Application Support directory for NullPlayer
    var applicationSupportURL: URL {
        let paths = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
        return paths[0].appendingPathComponent("NullPlayer")
    }
    
    /// Skins directory
    var skinsDirectoryURL: URL {
        applicationSupportURL.appendingPathComponent("Skins")
    }
    
    /// Get list of available skins (name, URL)
    func availableSkins() -> [(name: String, url: URL)] {
        // Ensure directory exists
        try? FileManager.default.createDirectory(at: skinsDirectoryURL, withIntermediateDirectories: true)

        return Self.availableClassicSkins(in: skinsDirectoryURL)
    }

    /// Import a classic `.wsz` file into a skins directory.
    /// Existing files with the same name are replaced.
    static func importClassicSkin(from sourceURL: URL, to skinsDirectoryURL: URL, fileManager: FileManager = .default) throws -> URL {
        let ext = sourceURL.pathExtension.lowercased()
        guard ext == "wsz" else {
            throw ClassicSkinImportError.unsupportedExtension(ext.isEmpty ? "(none)" : ext)
        }

        try fileManager.createDirectory(at: skinsDirectoryURL, withIntermediateDirectories: true)

        let destinationURL = skinsDirectoryURL.appendingPathComponent(sourceURL.lastPathComponent)
        if sourceURL.standardizedFileURL != destinationURL.standardizedFileURL {
            if fileManager.fileExists(atPath: destinationURL.path) {
                try fileManager.removeItem(at: destinationURL)
            }
            try fileManager.copyItem(at: sourceURL, to: destinationURL)
        }

        return destinationURL
    }

    /// Discover available classic `.wsz` skins in a directory.
    static func availableClassicSkins(in directoryURL: URL, fileManager: FileManager = .default) -> [(name: String, url: URL)] {
        guard let contents = try? fileManager.contentsOfDirectory(at: directoryURL, includingPropertiesForKeys: nil) else {
            return []
        }

        return contents
            .filter { $0.pathExtension.lowercased() == "wsz" }
            .map { (name: $0.deletingPathExtension().lastPathComponent, url: $0) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
    
    // MARK: - UI Size

    /// Applies the UI Size level, or the free scale over it, to the windows when they are drawn at another.
    /// `settle` pulls them back on screen afterwards; a live free-scale drag leaves that to its end.
    private func applyUIScaleLevelChangeIfNeeded(settle: Bool = true) {
        guard !isApplyingUIScaleLevel else {
            pendingUIScaleLevel = uiScaleLevel
            return
        }

        isApplyingUIScaleLevel = true
        defer {
            isApplyingUIScaleLevel = false
            pendingUIScaleLevel = nil
        }

        // Under Match Main Window Width NullPlayer's own windows open as wide as a `.wal` player
        // (`nativeWindowDefaultWidth`), and `applyDoubleSize` scales them by the ratio. A player whose
        // `onScale` re-fits it to the screen (Nitrous monitor mode) does not grow by that ratio, so they
        // would hang past the display (B245): the ones as wide as the player — within the playlist's
        // PLEDIT width step, which it still takes while a `.wal` skin is loading — come back to the
        // player's width. A window the user sized keeps it.
        // Below 100% the player changes alone, and they keep the width they have.
        let playerMatched: [NSWindow]
        let family = uiMode.controllerFamily, appliedScale = appliedFreeUIScale ?? appliedUIScaleLevel.scaleFactor
        if family == .winampModern, matchesMainWindowWidth,
           family.nativeWindowScale(playerScale: appliedScale) != classicScaleMultiplier,
           let player = mainWindowController?.window {
            let width = matchingWidth(player, drawnAt: appliedScale)
            let tolerance = 25 * playlistChromeScale
            playerMatched = snapTargetWindows().filter {
                $0 !== player && abs($0.frame.width - width) < tolerance
            }
        } else {
            playerMatched = []
        }

        var resizedWindows = false
        repeat {
            pendingUIScaleLevel = nil
            let targetLevel = uiScaleLevel
            // Only a family that `drawsPixelArt` has a free scale: for every other one these are nil,
            // and the levels alone decide.
            let targetFreeScale = freeUIScale
            guard targetLevel != appliedUIScaleLevel || targetFreeScale != appliedFreeUIScale else { continue }

            let previousScale = appliedFreeUIScale ?? appliedUIScaleLevel.scaleFactor
            let targetScale = targetFreeScale ?? targetLevel.scaleFactor
            // A free scale taking over from the level it equals, or giving way to it (a drag snapped to
            // that level), resizes nothing; `applyDoubleSize` would still re-dock detached windows.
            let resizes = previousScale != targetScale || (appliedFreeUIScale == nil && targetFreeScale == nil)
            if resizes { applyDoubleSize(previousScale: previousScale, targetScale: targetScale) }
            appliedUIScaleLevel = targetLevel
            appliedFreeUIScale = targetFreeScale
            guard resizes else { continue }
            resizedWindows = true
            NotificationCenter.default.post(name: .doubleSizeDidChange, object: nil)
        } while pendingUIScaleLevel != nil
            && (uiScaleLevel != appliedUIScaleLevel || freeUIScale != appliedFreeUIScale)

        // Winamp Modern has no centre stack, and every window just changed size, so the tiling the
        // launch sweep produced no longer holds; lay it out again around the player (B56a). Gated
        // on the mode: the other families keep exactly the path they ran before.
        if resizedWindows, uiMode.controllerFamily == .winampModern,
           let player = mainWindowController?.window {
            fitWinampModernScene(player: player, playerWide: playerMatched)
            // A hidden player hears its `onScale` when it is shown (B244), and re-fits then; the scene
            // follows it there (`notifyMainWindowVisibilityChanged`).
            windowsAwaitingPlayerShow = player.isVisible ? nil : playerMatched
        }

        // Growing the UI is the most reliable way to push the bottom of a stack, or the right of a
        // wide skin, past the edge of the display — every window is re-sized around the main window
        // as an anchor and nothing was checking where they landed.
        if settle { ensureAllWindowsOnScreen() }
    }

    /// Apply UI scaling to all windows.
    private func applyDoubleSize(previousScale: CGFloat, targetScale: CGFloat) {
        let runningModernMode = isRunningModernUI
        // NullPlayer's own windows, which may not follow the player below 100%.
        let family = uiMode.controllerFamily
        let previousNativeScale = family.nativeWindowScale(playerScale: previousScale)
        let scale = family.nativeWindowScale(playerScale: targetScale)
        let ratio = scale / previousNativeScale

        // For modern UI, set the sizeMultiplier so all ModernSkinElements computed
        // sizes (window sizes, title bar heights, border widths, etc.) reflect the UI size.
        // This must happen BEFORE reading any ModernSkinElements sizes.
        if runningModernMode {
            ModernSkinElements.applySizeMultiplier(targetScale)
        }
        
        // Get main window position as anchor point
        guard let mainWindow = mainWindowController?.window else { return }
        
        // For modern UI, sizes already include the multiplier via scaleFactor.
        // For classic UI, sizes are base sizes that need explicit * scale.
        let mainTargetSize: NSSize
        if let controller = mainWindowController as? SkinSizedMainWindow {
            // A `.wal` layout, a `.wmz` view or an Audion face sizes the window, not
            // `Skin.mainWindowSize` — UI Size multiplies the skin's pixel grid. The controller is
            // told the scale here too, so the window and its contents change together.
            controller.applyUIScale(targetScale)
            mainTargetSize = controller.mainWindowSize(atScale: targetScale) ?? mainWindow.frame.size
        } else if runningModernMode {
            mainTargetSize = NSSize(width: ModernSkinElements.mainWindowSize.width,
                                    height: fullMainHeightForCurrentScale())
        } else {
            mainTargetSize = NSSize(width: Skin.mainWindowSize.width * targetScale,
                                    height: Skin.mainWindowSize.height * targetScale)
        }
        
        let mainAdjustedSize = NSSize(width: mainTargetSize.width,
                                      height: shadedHeight(.main, newFull: mainTargetSize.height, scale: scale))
        
        // Update minSize. A `.wal` skin declares its own `minimum_w`/`minimum_h` and may be freely
        // resizable, so pinning the minimum to the current size would take that away. A `.wmz`
        // skin declares the same thing as `WMPResizeLimits`, enforced in its own
        // `windowWillResize`, and is excluded for the same reason. An AIMP skin sizes from its own
        // edges, never below its layout's least size (`AIMPSkinMainView+Sizing`), likewise.
        if !uiMode.controllerFamily.sizesOwnMainWindow {
            mainWindow.minSize = mainTargetSize
        }

        // Suppress windowDidMove → windowWillMove feedback during programmatic layout.
        // Animated setFrame fires windowDidMove on every display-link tick, which triggers
        // the docked-window movement loop and causes infinite recursion (stack overflow).
        isSnappingWindow = true

        // Resize main window (anchor top-left)
        var mainFrame = mainWindow.frame
        let mainTopY = mainFrame.maxY  // Keep top edge fixed
        mainFrame.size = mainAdjustedSize
        mainFrame.origin.y = mainTopY - mainAdjustedSize.height
        mainWindow.setFrame(mainFrame, display: true, animate: false)
        
        // Track the bottom edge for stacking windows below main: its visible edge, above an AIMP
        // deck's transparent margin (`dockingFrame(of:)`; zero for every other family).
        let mainDockingFrame = dockingFrame(of: mainWindow)
        var nextY = mainDockingFrame.minY
        // The right edge of the player and the visible windows stacked under it.
        var columnMaxX = mainDockingFrame.maxX
        
        // EQ window - position below main window
        if let eqWindow = equalizerWindowController?.window {
            let eqTargetSize: NSSize
            if runningModernMode {
                eqTargetSize = NSSize(width: mainFrame.width, height: expectedMainHeightForCurrentHT(mainWindowController?.window))
            } else {
                eqTargetSize = NSSize(width: Skin.eqWindowSize.width * scale,
                                      height: Skin.eqWindowSize.height * scale)
            }
            let eqAdjustedSize = NSSize(width: eqTargetSize.width,
                                        height: shadedHeight(.equalizer, newFull: eqTargetSize.height, scale: scale))
            eqWindow.minSize = eqTargetSize
            eqWindow.maxSize = eqTargetSize
            if eqWindow.isVisible {
                let eqFrame = NSRect(
                    x: mainFrame.minX,
                    y: nextY - eqAdjustedSize.height,
                    width: eqAdjustedSize.width,
                    height: eqAdjustedSize.height
                )
                eqWindow.setFrame(eqFrame, display: true, animate: false)
                nextY = eqFrame.minY
                columnMaxX = max(columnMaxX, eqFrame.maxX)
            } else {
                eqWindow.setContentSize(eqAdjustedSize)
            }
        }
        
        // A window's size at the new scale, never below `minimum`. A family that scales freely takes many
        // steps in one drag, so it scales from the size the window had before the first of them.
        let scalesFreely = family.drawsPixelArt
        func scaledSize(of window: NSWindow, minimum: NSSize = .zero) -> NSSize {
            let size = scalesFreely ? unroundedWindowSizes.size(of: window, from: previousNativeScale, to: scale)
                : NSSize(width: window.frame.width * ratio, height: window.frame.height * ratio)
            return NSSize(width: max(minimum.width, size.width), height: max(minimum.height, size.height))
        }
        // Resizes a window of the column, below the previous one when it is visible.
        func placeInColumn(_ window: NSWindow, size: NSSize) {
            if window.isVisible {
                let frame = NSRect(x: mainFrame.minX, y: nextY - size.height, width: size.width, height: size.height)
                window.setFrame(frame, display: true, animate: false)
                nextY = frame.minY
                columnMaxX = max(columnMaxX, frame.maxX)
            } else {
                window.setContentSize(size)
            }
            if scalesFreely { unroundedWindowSizes.didResize(window) }
        }

        // Playlist - position below EQ (or main if no EQ)
        if let playlistWindow = playlistWindowController?.window {
            let baseMinSize: NSSize = runningModernMode ? ModernSkinElements.playlistMinSize : Skin.playlistMinSize
            let minHeight = runningModernMode
                ? expectedMainHeightForCurrentHT(mainWindowController?.window)
                : baseMinSize.height * scale
            let minWidth = runningModernMode
                ? ModernSkinElements.playlistMinSize.width
                : PlaylistWindowController.minimumWidth(stepped: baseMinSize.width * scale)
            playlistWindow.minSize = NSSize(width: minWidth, height: minHeight)
            playlistWindow.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)

            var size = scaledSize(of: playlistWindow, minimum: NSSize(width: minWidth, height: minHeight))
            size.height = shadedHeight(.playlist, full: size.height, scale: scale)
            placeInColumn(playlistWindow, size: size)
        }
        
        // Spectrum window - position below playlist (or previous window)
        if let spectrumWindow = spectrumWindowController?.window {
            applyCenterStackMinimumSize(spectrumWindow, kind: .spectrum)
            spectrumWindow.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)

            placeInColumn(spectrumWindow, size: scaledSize(of: spectrumWindow, minimum: spectrumWindow.minSize))
        }

        // Waveform window - position below spectrum (or previous window)
        if let waveformWindow = waveformWindowController?.window {
            applyCenterStackMinimumSize(waveformWindow, kind: .waveform)
            waveformWindow.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)

            // Waveform width should transition with UI Size in both modes so toggling off
            // reliably returns to the prior 1x geometry.
            placeInColumn(waveformWindow, size: scaledSize(of: waveformWindow, minimum: waveformWindow.minSize))
        }
        
        // The spectrum-family windows, each below the previous stack window, in stack order.
        func restackSpectrumFamilyWindow(_ window: NSWindow?, kind: CenterStackWindowKind) {
            guard let window else { return }
            applyCenterStackMinimumSize(window, kind: kind)
            window.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)

            placeInColumn(window, size: scaledSize(of: window, minimum: window.minSize))
        }
        // Spectrum and Waveform were restacked above, each by its own rules.
        for feature in CenterStackFeature.spectrumFamily {
            restackSpectrumFamilyWindow(centerStackFeatureWindow(feature).controller?.window, kind: feature.kind)
        }

        // Side windows - match the vertical stack height and reposition, against the main
        // window's visible edges (its docking frame; the full frame for every family but AIMP)
        let stackTopY = mainDockingFrame.maxY
        let stackHeight = nextY < mainDockingFrame.minY && !hasRolledUpWindow ? stackTopY - nextY : nil
        // When the player alone changed size, a side window keeps its height, and stands clear of the
        // windows under the player, which may now be wider than it.
        let onlyPlayerChanged = family.shrinksSkinOnly && ratio == 1

        // Resizes a side window, open or closed, and returns the frame to remember it by.
        func resizeSideWindow(_ window: NSWindow?, remembered: NSRect?, edge: SideWindowEdge) -> NSRect? {
            guard let window else {
                // Closed since the launch: no window yet, only the saved frame.
                return remembered.map { NSRect(x: $0.minX, y: $0.maxY - $0.height * ratio,
                                               width: $0.width * ratio, height: $0.height * ratio) }
            }
            MainActor.assumeIsolated { hostedBorderLayout?.updateMinimum(of: window) }
            // In every family from the size before the run of changes, so that a step held at a limit
            // (the minimum, the screen) does not lose the size the window came with.
            let scaled = unroundedWindowSizes.size(of: window, from: previousNativeScale, to: scale)
            var size = sideWindowSize(window, scaled: scaled, stackHeight: stackHeight)
            if onlyPlayerChanged { size.height = window.frame.height }
            // A closed one is resized where it is, for the next time it opens.
            var topLeft = NSPoint(x: window.frame.minX, y: window.frame.maxY)
            if window.isVisible {
                topLeft.y = stackTopY
                topLeft.x = edge == .left ? mainDockingFrame.minX - size.width
                    : onlyPlayerChanged ? columnMaxX : mainDockingFrame.maxX
            }
            window.setFrame(NSRect(x: topLeft.x, y: topLeft.y - size.height, width: size.width, height: size.height),
                            display: true, animate: false)
            unroundedWindowSizes.didResize(window)
            return !window.isVisible && remembered != nil ? window.frame : remembered
        }
        lastPlexBrowserFrame = resizeSideWindow(plexBrowserWindowController?.window, remembered: lastPlexBrowserFrame, edge: .right)
        lastProjectMFrame = resizeSideWindow(projectMWindowController?.window, remembered: lastProjectMFrame, edge: .left)

        isSnappingWindow = false

        // Force every affected window to redraw its skin at the new scale. Classic views are
        // layer-backed with `.onSetNeedsDisplay`, so resizing alone just stretches/leaves the
        // cached bitmap (a stale "ghost" of the old size) until something marks them dirty —
        // switching Spaces and back used to be the only thing that cleared it. Redraw explicitly.
        for controller in modeDependentWindowControllers {
            guard let window = controller.window, window.isVisible,
                  let contentView = window.contentView else { continue }
            contentView.markSubtreeForDisplayAndLayout()
            window.displayIfNeeded()
        }
    }

    private func applyAlwaysOnTop() {
        let level: NSWindow.Level = isAlwaysOnTop ? .floating : .normal
        for record in managedWindowRecords { record.window.level = level }
        if compactWindowEnabled {
            compactWindowController?.window?.level = level
        }
        // A skin window's own `ontop` layout keeps its level above the global one.
        winampModernHostedController?.applyAuxiliaryLevels()
    }
    
    /// Apply always on top level to a single window (used when showing windows)
    private func applyAlwaysOnTopToWindow(_ window: NSWindow?) {
        guard let window = window else { return }
        window.level = isAlwaysOnTop ? .floating : .normal
    }
    
    /// Bring all visible app windows to front (called when any app window gets focus).
    /// If possible, keep the active window on top so detached-window overlap feels consistent.
    func bringAllWindowsToFront(keepingWindowOnTop preferredTopWindow: NSWindow? = nil) {
        // Order all visible windows to front without making them key.
        // Keep a predictable base order, then re-raise the active window at the end.
        //
        // This order **is** the z-order — the windows are ordered front in sequence, so whatever
        // comes last sits on top. It is therefore written out explicitly rather than taken from
        // `managedWindowRecords`, whose order exists to describe docking membership and is free to
        // change for reasons that have nothing to do with stacking. Reading it from there silently
        // raised the equalizer above the playlist, and the video window above the visualizer and the
        // library, in Classic. The feature windows keep the case order of `CenterStackWindowKind`.
        //
        // A skin's own windows are not controllers, so they are not in this list; they are appended
        // after it, in the order the controller lists them, in a family that has them
        // (`PlayerUIControllerFamily.hasSkinOwnedWindows`) only: `skinOwnedWindowsProvider` is nil in
        // every other family.
        let appWindows: [NSWindow?] = [
            mainWindowController?.window,
            equalizerWindowController?.window,
            playlistWindowController?.window,
        ] + CenterStackFeature.allCases.map { centerStackFeatureWindow($0).controller?.window } + [
            videoPlayerWindowController?.window,
            projectMWindowController?.window,
            plexBrowserWindowController?.window,
            equalizerStudioWindow
        ]

        // In a family with skin-owned windows (`hasSkinOwnedWindows`) only: ordered front regardless
        // of activation. A click from another app starts this raise while the activation is still
        // settling, and a plain `orderFront` then left some of a skin's panels behind the other app's
        // window (W273).
        let family = uiMode.controllerFamily
        let raisesSkinWindows = family.hasSkinOwnedWindows
        let skinWindows: [NSWindow?] = skinOwnedWindowsProvider?.managedSkinWindows.map { $0.window } ?? []
        let windows = appWindows + skinWindows

        if isMinimizingAll { return }

        let topWindow = preferredTopWindow ?? NSApp.keyWindow

        for window in windows {
            if let window = window, window.isVisible, window !== topWindow {
                if raisesSkinWindows {
                    window.orderFrontRegardless()
                } else {
                    window.orderFront(nil)
                }
            }
        }

        if let topWindow = topWindow, topWindow.isVisible {
            topWindow.orderFront(nil)
        }

        // Raising a `.wal` skin's containers in list order can put a script-glued frame behind the
        // window it is drawn on. Every caller raises through here — NullPlayer's own windows as well
        // as the skin's — so the frames are put back here, not in each caller's `windowDidBecomeKey`.
        if family == .winampModern {
            (mainWindowController as? WinampModernMainWindowController)?.glue.restack()
        }
    }
    
    /// Find visible center-stack windows that are docked below the main window
    /// (directly or transitively), using the current dock threshold.
    private func dockedCenterStackWindowsBelowMain(mainFrame: NSRect) -> [NSWindow] {
        Self.windowsDocked(below: mainFrame, among: centerStackSubWindows, threshold: dockThreshold, dockingFrame: dockingFrame(of:))
    }

    /// The centre stack's windows other than the player.
    var centerStackSubWindows: [NSWindow] {
        managedWindowRecords.compactMap {
            $0.centerStack && $0.window !== mainWindowController?.window ? $0.window : nil
        }
    }

    /// Calculate the bounding box of the docked vertical center stack
    /// (main + only windows docked below main).
    func verticalStackBounds() -> NSRect {
        guard let mainFrame = mainWindowController?.window.map(dockingFrame(of:)) else { return .zero }

        let topY = mainFrame.maxY
        var bottomY = mainFrame.minY
        let x = mainFrame.minX
        let width = mainFrame.width

        // Only include center windows that are currently docked below main.
        for dockedWindow in dockedCenterStackWindowsBelowMain(mainFrame: mainFrame) {
            bottomY = min(bottomY, dockingFrame(of: dockedWindow).minY)
        }

        return NSRect(x: x, y: round(bottomY), width: width, height: round(topY) - round(bottomY))
    }

    /// Calculate the bounding box of the full cluster of windows docked to main
    /// (all directions), optionally excluding the window being positioned.
    func windowClusterBounds(excluding excludedWindow: NSWindow? = nil) -> NSRect {
        guard let mainWindow = mainWindowController?.window else { return .zero }
        var bounds = dockingFrame(of: mainWindow)
        for win in findDockedWindows(to: mainWindow) {
            guard win !== excludedWindow else { continue }
            bounds = bounds.union(dockingFrame(of: win))
        }
        return bounds
    }

    private func centerStackKind(for id: WinampModernHostedWindowID) -> CenterStackWindowKind? {
        if id == .equalizer { return .equalizer }
        return CenterStackFeature.allCases.first { $0.hostedID == id }?.kind
    }

    private func centerStackWindowKind(for window: NSWindow) -> CenterStackWindowKind? {
        if window === equalizerWindowController?.window { return .equalizer }
        if window === playlistWindowController?.window { return .playlist }
        if let feature = CenterStackFeature.allCases.first(where: {
            centerStackFeatureWindow($0).controller?.window === window
        }) {
            return feature.kind
        }
        if let hosted = winampModernHostedController?.materializedHostedWindows.first(where: {
            $0.window === window
        }) {
            return centerStackKind(for: hosted.id)
        }
        return nil
    }

    private func fullMainHeightForCurrentScale() -> CGFloat {
        ModernSkinElements.baseMainSize.height * ModernSkinElements.scaleFactor
    }

    /// W237: the frame a remembered, docked library reopens at, and Visualizations on the other side.
    ///
    /// Classic and Original take the re-derived docked frame whole — its height is the centre
    /// stack's, and following the stack is their rule. A `.wmz` session takes only the dock edge
    /// and keeps the height the user left it at, anchored at the top, because the library wears
    /// the skin's borrowed frame and the centre stack has no claim on its size. A `.wal` session
    /// keeps it for the same reason (B147): the stack there is not the library's to follow.
    static func dockedSideWindowReopenFrame(reDerived: NSRect,
                                         remembered: NSRect,
                                         preservingRememberedHeight: Bool) -> NSRect {
        guard preservingRememberedHeight else { return reDerived }
        var frame = reDerived
        let topY = frame.maxY
        frame.size.height = remembered.height
        frame.origin.y = topY - remembered.height
        return frame
    }

    private func refitDockedPlexBrowserToVerticalStack() {
        // W237: a side-docked library that follows the centre stack's height is a Classic and
        // Original rule, and it is not a `.wmz` one — there the library wears the skin's
        // borrowed frame and the stack has no claim on its size. A `.wmz` session reaches this
        // through `handleCenterStackWindowWillClose` (whose guard reads `!isRunningModernUI`,
        // which is true for WMP) and through every other `updateDockedChildWindows` caller, so
        // the library grew and shrank with our fallback EQ/playlist/spectrum windows. Gate the
        // resize, not `isRunningModernUI` — that predicate answers a four-family question for
        // ~15 other call sites (W214). `.wal` too (B147): a skin that draws no library of its own
        // gets this window, its place is the `.wal` tiler's, and the refit re-derived its dock edge
        // from a cluster a Cava tiled under the library had widened — a 9pt gap on Sony_Walkman.
        guard !runningControllerFamily.hostsForeignSkin, !hasRolledUpWindow else { return }
        guard let window = plexBrowserWindowController?.window, window.isVisible else { return }
        guard sideFrameIsRightDockedToCurrentStack(window.frame) else { return }
        guard let frame = rightDockedSideFrame(for: window, width: window.frame.width),
              frame != window.frame else { return }

        let previousSnappingState = isSnappingWindow
        isSnappingWindow = true
        window.setFrame(frame, display: true, animate: false)
        isSnappingWindow = previousSnappingState
    }

    private func refitDockedProjectMToVerticalStack() {
        // Beside a skin's player Visualizations keeps the height UI Size gave it (W237), as the Library does.
        guard !runningControllerFamily.hostsForeignSkin, !hasRolledUpWindow else { return }
        guard let window = projectMWindowController?.window, window.isVisible else { return }
        guard sideFrameIsLeftDockedToCurrentStack(window.frame) else { return }
        guard let frame = leftDockedSideFrame(for: window, width: window.frame.width),
              frame != window.frame else { return }

        let previousSnappingState = isSnappingWindow
        isSnappingWindow = true
        window.setFrame(frame, display: true, animate: false)
        isSnappingWindow = previousSnappingState
    }

    private func peppyMeterHeight(for baseHeight: CGFloat) -> CGFloat {
        (baseHeight * CenterStackWindowKind.peppyMeter.heightMultiplier).rounded()
    }

    /// A stack window's height from a single-height `base`. PeppyMeter's 1.75 lands between points,
    /// so it alone rounds.
    private func centerStackHeight(for kind: CenterStackWindowKind, base: CGFloat) -> CGFloat {
        kind == .peppyMeter ? peppyMeterHeight(for: base) : base * kind.heightMultiplier
    }

    /// Height for a restored PeppyMeter frame. Collapses the previous double-height default
    /// down to the current 1.75x landscape floor, but otherwise honors a user-stretched height
    /// so the window remembers its size like the other stack windows.
    private static func restoredPeppyMeterHeight(saved: CGFloat, floor: CGFloat, legacyDoubleHeight: CGFloat) -> CGFloat {
        if abs(saved - legacyDoubleHeight) <= 2 { return floor }
        return max(floor, saved)
    }

    private func targetCenterStackHeight(for kind: CenterStackWindowKind,
                                         currentHeight: CGFloat,
                                         titleBarDelta: CGFloat,
                                         preservePlaylistContentHeight: Bool) -> CGFloat {
        let target = centerStackHeight(for: kind, base: expectedMainHeightForCurrentHT(mainWindowController?.window))
        guard kind.keepsContentHeightOnReflow else { return target }
        guard preservePlaylistContentHeight else { return target }
        let adjusted = hideTitleBars ? (currentHeight - titleBarDelta) : (currentHeight + titleBarDelta)
        return max(target, adjusted)
    }

    /// The least size of a center-stack window, in its own chrome, at the current UI Size, no taller than
    /// the screen has room for with `addedHeight` (a lent border) around it.
    private func centerStackMinimumSize(for kind: CenterStackWindowKind, addedHeight: CGFloat = 0) -> NSSize {
        let size: NSSize
        if isRunningModernUI {
            size = NSSize(width: modernMinimumWidth(for: kind),
                          height: centerStackHeight(for: kind, base: expectedMainHeightForCurrentHT(mainWindowController?.window)))
        } else {
            let classic = kind.classicMinimumSize
            size = NSSize(width: classic.width * classicScaleMultiplier, height: classic.height * classicScaleMultiplier)
        }
        return minimumFittingScreen(size, addedHeight: addedHeight)
    }

    /// Sets a center-stack window's least size from the table. A window with a lent border gets the border
    /// added by `HostedWindowBorderLayout`, the one owner of `minSize` for a hosted window.
    func applyCenterStackMinimumSize(_ window: NSWindow, kind: CenterStackWindowKind) {
        window.minSize = centerStackMinimumSize(for: kind)
        MainActor.assumeIsolated { hostedBorderLayout?.updateMinimum(of: window) }
    }

    private func applyCenterStackSizingConstraints(_ window: NSWindow, kind: CenterStackWindowKind) {
        guard isRunningModernUI, mainWindowController?.window != nil else { return }
        applyCenterStackMinimumSize(window, kind: kind)
        // The equalizer is pinned to the player's size; every other stack window stretches.
        window.maxSize = kind == .equalizer
            ? window.minSize
            : NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
    }

    private func applyDefaultCenterStackFrameForCurrentHT(_ window: NSWindow, kind: CenterStackWindowKind) {
        guard isRunningModernUI, let mainWindow = mainWindowController?.window else { return }
        var frame = window.frame
        let topY = frame.maxY
        // The equalizer is pinned to the player's width (`applyCenterStackSizingConstraints`);
        // every other window opens at the native default width.
        frame.size.width = kind == .equalizer ? mainWindow.frame.width : nativeWindowDefaultWidth
        frame.size.height = targetCenterStackHeight(for: kind,
                                                    currentHeight: frame.height,
                                                    titleBarDelta: 0,
                                                    preservePlaylistContentHeight: false)
        frame.origin.y = topY - frame.size.height
        frame.origin.x = mainWindow.frame.minX
        window.setFrame(frame, display: true)
    }

    private func applyRestoredCenterStackFrame(_ frame: NSRect, to window: NSWindow, kind: CenterStackWindowKind) {
        let normalizedFrame = normalizedCenterStackRestoredFrame(frame, kind: kind)
        withProgrammaticWindowFrameChange {
            window.setFrame(normalizedFrame, display: true)
        }
    }

    private func modernMinimumWidth(for kind: CenterStackWindowKind) -> CGFloat {
        switch kind {
        case .equalizer:
            return mainWindowController?.window?.frame.width ?? ModernSkinElements.mainWindowSize.width
        case .playlist:
            return ModernSkinElements.playlistMinSize.width
        case .spectrum, .audioAnalysis, .peppyMeter, .art, .networkMonitor, .cava, .sonos, .rip, .lyrics:
            return ModernSkinElements.spectrumMinSize.width
        case .waveform:
            return ModernSkinElements.waveformMinSize.width
        }
    }

    static func normalizedModernCenterStackRestoredFrame(
        _ frame: NSRect,
        kind: CenterStackWindowKind,
        mainWidth: CGFloat,
        minimumWidth: CGFloat,
        targetHeight: CGFloat,
        peppyMeterFloor: CGFloat,
        peppyMeterLegacyDoubleHeight: CGFloat
    ) -> NSRect {
        var normalized = frame
        if kind == .equalizer {
            normalized.size.width = mainWidth
        } else {
            normalized.size.width = max(minimumWidth, normalized.width)
        }

        let topY = normalized.maxY
        switch kind {
        case .sonos, .rip, .lyrics:
            normalized.size.height = max(targetHeight * kind.heightMultiplier, normalized.height)
        case .equalizer:
            normalized.size.height = targetHeight
        case .playlist, .spectrum, .waveform, .audioAnalysis, .art, .networkMonitor, .cava:
            normalized.size.height = max(targetHeight, normalized.height)
        case .peppyMeter:
            normalized.size.height = abs(normalized.height - peppyMeterLegacyDoubleHeight) <= 2
                ? peppyMeterFloor
                : max(peppyMeterFloor, normalized.height)
        }
        normalized.origin.y = topY - normalized.size.height
        return normalized
    }

    static func normalizedClassicNetworkMonitorRestoredFrame(
        _ frame: NSRect,
        minimumHeight: CGFloat
    ) -> NSRect {
        var normalized = frame
        let topY = normalized.maxY
        normalized.size.height = max(minimumHeight, normalized.height)
        normalized.origin.y = topY - normalized.size.height
        return normalized
    }

    /// The frame a restored PeppyMeter or NetworkMonitor takes outside the NullPlayer-modern family.
    ///
    /// Classic floors both by its own sprite arithmetic and snaps a legacy double-height PeppyMeter
    /// to the current floor — a migration for a size old builds used to save.
    ///
    /// **A `.wmz` session keeps the frame it saved (W214).** `isRunningModernUI` answers false for
    /// the WMP controller, so both Classic rules ran over windows that wear the skin's borrowed
    /// frame. Measured 2026-09-20: a `.wmz` PeppyMeter saved at 380x290 came back 34 pt short,
    /// because 290 is exactly Classic's legacy double height (145x2) and the rule snapped it to
    /// Classic's 254 floor while every sibling restored at its saved height. A `.wmz` session never
    /// had the legacy size the migration exists for, and the centre stack has no claim on these
    /// heights (W237). Gate the rule, not the predicate — `isRunningModernUI` answers a four-family
    /// question for ~15 other call sites. `.wal` never reaches here: `showPeppyMeter` and
    /// `showNetworkMonitor` route winampModern to its hosted controller first.
    static func normalizedClassicCenterStackRestoredFrame(
        _ frame: NSRect,
        kind: CenterStackWindowKind,
        peppyMeterFloor: CGFloat,
        peppyMeterLegacyDoubleHeight: CGFloat,
        networkMonitorMinimumHeight: CGFloat,
        preservingSavedFrame: Bool
    ) -> NSRect {
        guard kind == .peppyMeter || kind == .networkMonitor else { return frame }
        guard !preservingSavedFrame else { return frame }
        guard kind == .peppyMeter else {
            return normalizedClassicNetworkMonitorRestoredFrame(frame, minimumHeight: networkMonitorMinimumHeight)
        }
        var normalized = frame
        let topY = normalized.maxY
        normalized.size.height = restoredPeppyMeterHeight(
            saved: normalized.height,
            floor: peppyMeterFloor,
            legacyDoubleHeight: peppyMeterLegacyDoubleHeight
        )
        normalized.origin.y = topY - normalized.size.height
        return normalized
    }

    private func normalizedCenterStackRestoredFrame(_ frame: NSRect, kind: CenterStackWindowKind) -> NSRect {
        guard isRunningModernUI else {
            return Self.normalizedClassicCenterStackRestoredFrame(
                frame,
                kind: kind,
                peppyMeterFloor: (SkinElements.PeppyMeterWindow.windowSize.height * classicScaleMultiplier).rounded(),
                peppyMeterLegacyDoubleHeight: (SkinElements.SpectrumWindow.windowSize.height * 2 * classicScaleMultiplier).rounded(),
                networkMonitorMinimumHeight: SkinElements.SpectrumWindow.minSize.height * classicScaleMultiplier,
                preservingSavedFrame: runningControllerFamily.bringsOwnRuntime
            )
        }
        let target = expectedMainHeightForCurrentHT(mainWindowController?.window)
        return Self.normalizedModernCenterStackRestoredFrame(
            frame,
            kind: kind,
            mainWidth: mainWindowController?.window?.frame.width ?? ModernSkinElements.mainWindowSize.width,
            minimumWidth: modernMinimumWidth(for: kind),
            targetHeight: target,
            peppyMeterFloor: peppyMeterHeight(for: target),
            peppyMeterLegacyDoubleHeight: (target * 2).rounded()
        )
    }

    /// Baseline center-stack height in modern UI.
    private func expectedMainHeightForCurrentHT(_ mainWindow: NSWindow?) -> CGFloat {
        guard isRunningModernUI else { return mainWindow?.frame.height ?? 0 }
        return fullMainHeightForCurrentScale()
    }

    /// Default side-window height when only the main window is visible.
    /// Uses the center-stack baseline height in modern UI.
    ///
    /// The `×4` is calibrated for a *thin strip* of a main window — classic's 145pt, giving the 580pt
    /// column this app has always opened a side window at — so that it spans roughly the stack the
    /// user is about to build under it. A `.wal` skin's main window is its own full-size canvas
    /// instead, and multiplying *that* by four is nonsense: Lobe's is 300pt, so the product is
    /// 1200pt, and 2400pt at 2× UI Size; cPro-Bento's is taller still. The `.winampModern` family
    /// therefore measures from classic's strip rather than from the skin, so every skin opens the
    /// same familiar column whatever size its own window happens to be (B28). A `.wmz` player is
    /// the same kind of canvas — corona's 468pt opened the library 890pt tall — so it does too, as
    /// does every family drawing a skin of its own (AIMP's Kenwood deck opened Visualizations 869pt
    /// tall): a native window's default size is its classic one in every mode.
    ///
    /// The result is anchored at the main window's *top* edge and grows downward, so it is clamped
    /// to the display afterwards — nothing else stopped it running off the bottom.
    func defaultSideWindowHeight(mainFrame: NSRect) -> CGFloat {
        let baseline: CGFloat
        // The cube too: its window is the turning square, far taller than any player.
        if runningControllerFamily.hostsForeignSkin {
            // Classic's own strip, 145pt at 100% — the height `Skin.mainWindowSize` gives the
            // library and visualization windows their default size from.
            baseline = Skin.mainWindowSize.height * classicScaleMultiplier
        } else if isRunningModernUI {
            baseline = expectedMainHeightForCurrentHT(mainWindowController?.window)
        } else {
            baseline = shadedMainFullHeight ?? mainFrame.height
        }
        return clampToScreen(sideWindowHeight: baseline * 4, mainFrame: mainFrame)
    }

    /// Trim a default side-window height to what the main window's display can actually show below
    /// the anchor. Never grows a height, and never returns less than the main window's own height —
    /// a main window parked at the very bottom of the screen must not collapse the side window to
    /// nothing.
    func clampToScreen(sideWindowHeight height: CGFloat, mainFrame: NSRect) -> CGFloat {
        guard let screen = mainWindowController?.window?.screen ?? NSScreen.main else { return height }
        let visible = screen.visibleFrame
        // The frame is laid out downward from `mainFrame.maxY`, so the room available is the drop
        // from that edge to the bottom of the visible frame — capped by the visible height for a main
        // window whose top edge sits above it.
        let available = min(visible.height, max(0, mainFrame.maxY - visible.minY))
        return max(min(height, available), mainFrame.height)
    }

    /// Classic-only runtime self-heal for near-docked center-stack gaps/width drift.
    /// Keeps modern mode untouched and only adjusts windows that match classic near-dock rules.
    @discardableResult
    private func tightenClassicCenterStackIfNeeded() -> Bool {
        guard !isRunningModernUI else { return false }
        // **A `.wmz` window's size is the skin's, and this repair is Classic's floor (W213).**
        // `isRunningModernUI` answers false for the WMP controller, so the whole Classic stack
        // repair ran over a borderless skin window — and its first act is to grow the main window
        // to `Skin.mainWindowSize.height`, which is Classic's, not the one the `.wmz` authored.
        // Reported 2026-09-17 as a bar spectrum hanging off the bottom of `circle`: its 192x82
        // player came back **192x145** on the mouse-up of the first click, because `mouseDown` on
        // bare artwork is a window drag and `windowDidFinishDragging` calls this. The strip was the
        // skin's own `<EFFECTS height="jscript:vMain.height">` growing into the 63 px that were
        // never the skin's. This is `WMP_TASKS.md` W217's G4 arriving through a second door (that
        // row was filed as W196 and renumbered for an ID collision); the gate is the mode, per
        // CLAUDE.md, and Classic, Original and `.wal` reach this exactly as before.
        // An Audion face's size is the face's for the same reason, so the gate is `bringsOwnRuntime`.
        guard !runningControllerFamily.bringsOwnRuntime else { return false }
        guard !isTighteningClassicCenterStack else { return false }
        guard let mainWindow = mainWindowController?.window else { return false }

        let scale = classicScaleMultiplier
        let windows = visibleCenterStackColumn(routingFeatureWindows: false)
        let repaired = AppStateManager.repairClassicCenterStackFrames(
            mainFrame: mainWindow.frame,
            frames: windows.mapValues(\.frame),
            scale: scale,
            floorsMainHeight: !runningControllerFamily.hostsForeignSkin && !isRolledUp(.main),
            stripHeight: stackedStripHeight
        )

        guard repaired.repaired else { return false }

        isTighteningClassicCenterStack = true
        let previousSnappingState = isSnappingWindow
        isSnappingWindow = true
        defer {
            isSnappingWindow = previousSnappingState
            isTighteningClassicCenterStack = false
        }

        if repaired.mainFrame != mainWindow.frame {
            mainWindow.setFrame(repaired.mainFrame, display: true, animate: false)
        }
        for kind in CenterStackWindowKind.columnOrder {
            if let window = windows[kind], let repairedFrame = repaired.frames[kind],
               repairedFrame != window.frame {
                window.setFrame(repairedFrame, display: true, animate: false)
            }
        }

        return true
    }
    
    /// The saved per-window frames, dropped so windows open relative to the main window again.
    /// Shared by both Snap To Default routines; the key set is unchanged from when it lived inline.
    private func clearSavedWindowFramePositions() {
        let defaults = UserDefaults.standard
        // Clear any saved positions (windows will be positioned relative to main on open)
        defaults.removeObject(forKey: AppPersistence.key("MainWindowFrame"))
        defaults.removeObject(forKey: AppPersistence.key("EqualizerWindowFrame"))
        defaults.removeObject(forKey: AppPersistence.key("PlaylistWindowFrame"))
        defaults.removeObject(forKey: AppPersistence.key("PlexBrowserWindowFrame"))
        defaults.removeObject(forKey: AppPersistence.key("ProjectMWindowFrame"))
        defaults.removeObject(forKey: AppPersistence.key("VideoPlayerWindowFrame"))
        defaults.removeObject(forKey: AppPersistence.key("ArtVisualizerWindowFrame"))
        defaults.removeObject(forKey: AppPersistence.key("SpectrumWindowFrame"))
        defaults.removeObject(forKey: AppPersistence.key("WaveformWindowFrame"))
        defaults.removeObject(forKey: AppPersistence.key("PeppyMeterWindowFrame"))
        defaults.removeObject(forKey: AppPersistence.key("NetworkMonitorWindowFrame"))
    }

    /// Where the player lands when Snap To Default re-centres it: centred on `region`, at its own
    /// size, shrunk to fit when the skin is larger than the display. The clamp is what makes this a
    /// recovery rather than a re-strand — a 900pt-tall player on an 800pt screen must still come
    /// back with its top-left visible.
    static func recenteredPlayerFrame(size: NSSize, in region: NSRect) -> NSRect {
        let fitted = NSSize(width: min(size.width, region.width),
                            height: min(size.height, region.height))
        return NSRect(x: region.midX - fitted.width / 2,
                      y: region.midY - fitted.height / 2,
                      width: fitted.width,
                      height: fitted.height)
    }

    /// Snap To Default for Winamp Modern (B81).
    ///
    /// The classic routine stacks visible windows read off the per-feature controllers, which in this
    /// mode are almost all nil: a skin's own auxiliary containers and the lazily materialized hosted
    /// windows are reached through `winampModernHostedController` and the managed-window graph. So
    /// this re-runs the arrangement instead of building a stack — the same deterministic tiling
    /// launch runs (`WinampModernTiler`), which is what "default positions" means here.
    ///
    /// Unlike the launch sweep, the player is *moved*: it is re-centred first. There the player's
    /// frame is restored user state and the anchor; here the user has explicitly asked for a reset,
    /// and a player dragged off the display is one of the states this has to recover — the same
    /// re-centring Classic does with its own main window.
    private func snapWinampModernToDefaultPositions() {
        guard let playerWindow = mainWindowController?.window else { return }
        guard let region = (playerWindow.screen ?? NSScreen.main)?.visibleFrame else { return }

        clearSavedWindowFramePositions()

        isSnappingWindow = true
        defer { isSnappingWindow = false }

        playerWindow.setFrame(Self.recenteredPlayerFrame(size: playerWindow.frame.size, in: region),
                              display: true, animate: false)

        arrangeWinampModernScene(player: playerWindow)

        // The contract this command has to keep is that **one** press recovers everything. It used to
        // take several — and sometimes never worked — because it re-ran the same unclamped tiler and
        // so reproduced the same off-screen layout, appearing to improve only because more windows
        // had materialized between presses and the occupancy set differed each time. The clamped
        // tiler above fixes the cause; this pass makes the guarantee unconditional, and makes a
        // second press a no-op.
        let screens = visibleScreenFrames()
        for window in allWindows() where !WindowPlacement.isReachable(window.frame, screens: screens) {
            guard let origin = rescuedOrigin(for: window) else { continue }
            window.setFrameOrigin(origin)
        }

        postLayoutChangeNotification()
    }

    /// Every `.wal` window laid out around the player where it stands: the generated arrangement,
    /// then whatever it does not own. Shared by Snap To Default, which re-centres the player first,
    /// and a live UI-Size change (B56a), which resizes every window and so invalidates the tiling
    /// the launch sweep produced — the skin's containers grow from their bottom-left, and the
    /// classic-fallback windows are re-stacked by `applyDoubleSize` as though this mode had a
    /// centre stack. Measured on Sony_Walkman at 100% → 150%: four overlapping pairs, the equalizer
    /// 53pt into the player.
    private func arrangeWinampModernScene(player playerWindow: NSWindow) {
        // Anything the controller's sweep does not own — a classic-fallback playlist or library
        // window, the standalone video window — is laid out by the same sweep, flush after the skin's
        // own windows. Not `tiledOrigin` per window: that restarts the walk at the player for each
        // one and avoids the frames its siblings are about to leave, which after a UI-Size change are
        // `applyDoubleSize`'s stale classic stack — it put the playlist 190pt below the equalizer.
        var arranged = Set<ObjectIdentifier>([ObjectIdentifier(playerWindow)])
        if let controller = winampModernHostedController {
            for window in controller.materializedAuxiliaryWindows {
                arranged.insert(ObjectIdentifier(window))
            }
        }
        for window in winampModernHostedWindowsForArrangement() {
            arranged.insert(ObjectIdentifier(window))
        }

        var leftovers = snapTargetWindows()
        if let videoWindow = videoPlayerWindowController?.window, videoWindow.isVisible {
            leftovers.append(videoWindow)
        }
        leftovers.removeAll { arranged.contains(ObjectIdentifier($0)) }

        winampModernHostedController?.arrangeWindows(then: leftovers)
    }

    /// Snap To Default for a skin's own windows (`SkinOwnedWindowsProviding`): Windows Media Player's
    /// (W217 / G4), and AIMP's forms the same way.
    ///
    /// Left to fall through, the command reached the Classic stack routine, which measures against
    /// `screen.frame` rather than `visibleFrame`, builds its column from the per-feature controllers
    /// — the very windows `dismissFallbackSurfacesTheSkinProvides` has closed when the skin
    /// provides those surfaces — and ends with no reachability pass. In `.wmz` that left a skin's own
    /// panel, which is borderless and carries no title bar to drag, with no route back onto the
    /// display at all. This is `snapWinampModernToDefaultPositions`' reasoning applied to the one
    /// family where the windows genuinely cannot be recovered by hand.
    ///
    /// "Default positions" means what the first launch meant: the player re-centred, then every
    /// materialized view re-placed through the same clamped tiler that placed it originally, in the
    /// order the provider lists them (`managedSkinWindows`: `.wmz`'s in `openPresentations` order).
    /// Both materializers' `place` (`WMPViewWindowMaterializer`, `AIMPSkinFormWindowMaterializer`)
    /// are once-only by design, so this walks the tiler directly rather than through them.
    private func snapSkinOwnedWindowsToDefaultPositions(_ provider: SkinOwnedWindowsProviding) {
        guard let playerWindow = provider.window,
              snapHostedFamilyToDefaultPositions(playerWindow: playerWindow, skinWindows: provider.managedSkinWindows.map(\.window))
        else { return }

        let trace = uiMode.controllerFamily.placeTrace
        if trace.isOn {
            NSLog("[%@/place] snap-to-default player %@", trace.tag, NSStringFromRect(playerWindow.frame))
            for window in provider.managedSkinWindows.map(\.window) {
                NSLog("[%@/place] snap-to-default %@ %@",
                      trace.tag, window.title, NSStringFromRect(window.frame))
            }
        }
    }

    /// The body of Snap To Default for a family whose windows float free of any stack (`.wmz`,
    /// Audion): the player re-centred, then `skinWindows` and NullPlayer's own visible windows
    /// re-placed through one clamped tiler, then anything still unreachable rescued. False when
    /// there was no screen or tiler to place against, and nothing moved past the player; the layout
    /// notification is posted only when the walk ran.
    @discardableResult
    private func snapHostedFamilyToDefaultPositions(playerWindow: NSWindow, skinWindows: [NSWindow]) -> Bool {
        isSnappingWindow = true
        defer { isSnappingWindow = false }
        guard let region = (playerWindow.screen ?? NSScreen.main)?.visibleFrame else { return false }

        clearSavedWindowFramePositions()

        playerWindow.setFrame(Self.recenteredPlayerFrame(size: playerWindow.frame.size, in: region),
                              display: true, animate: false)

        // **One tiler, walked sequentially** — `WinampModernMainWindowController.arrangeWindows`'
        // recipe, and the reason this is not `tiledOrigin(for:avoiding:)` per window. That call
        // builds a *fresh* tiler each time and returns the first slot free of an occupancy set, which
        // is how a window opened *after* an arrangement joins one; asked to lay out a whole session
        // it re-derives every column from the current window's own width and piles late windows on
        // top of each other. A shared cursor is what makes the result an arrangement, and it is where
        // `WinampModernTiler`'s own off-screen protection lives: every slot it hands back is clamped
        // onto `region` on both axes, so no window this walk places can land off the display.
        guard var tiler = winampModernTiler() else { return false }
        var arranged: Set<ObjectIdentifier> = [ObjectIdentifier(playerWindow)]

        // By docking frames (`dockingFrame(of:)`): an AIMP skin's windows tile with their visible
        // edges touching.
        func reposition(_ window: NSWindow) {
            arranged.insert(ObjectIdentifier(window))
            let insets = dockingInsets(of: window)
            let slot = tiler.nextSlot(for: dockingFrame(of: window).size)
            window.setFrameOrigin(DockingGeometry.windowFrame(forDockingFrame: slot, insets: insets).origin)
        }

        // The skin's own views first, in the order it opened them, so the result is the layout the
        // skin would have produced on a fresh launch.
        for window in skinWindows where window.isVisible {
            reposition(window)
        }

        // Then the themed NullPlayer surfaces the skin does *not* provide — a fallback playlist or
        // EQ, the visualizer windows, the standalone video window — which hang off their own
        // controllers and are invisible to the materializer.
        var leftovers = snapTargetWindows()
        if let videoWindow = videoPlayerWindowController?.window, videoWindow.isVisible {
            leftovers.append(videoWindow)
        }
        for window in leftovers where !arranged.contains(ObjectIdentifier(window)) {
            reposition(window)
        }

        // One press is the guarantee, and a second press is a no-op: anything the walk above could
        // not seat — a window owned by no controller in either list — is rescued outright.
        let screens = visibleScreenFrames()
        for window in allWindows() where !WindowPlacement.isReachable(window.frame, screens: screens) {
            guard let origin = rescuedOrigin(for: window) else { continue }
            window.setFrameOrigin(origin)
        }
        postLayoutChangeNotification()
        return true
    }

    /// The safety net: no window this app manages is left where the user cannot reach it.
    ///
    /// Every placement path is now supposed to keep its own output on screen, but placement is not
    /// the only way a window ends up off it — a display can be unplugged, a resolution can change,
    /// the Dock can be resized, and a saved session can be restored onto a desktop that is smaller
    /// than the one it was saved on. This runs after the moments that produce those states rather
    /// than trying to anticipate them.
    ///
    /// A stranded window is moved with its whole docked cluster, by one shared offset, so docking
    /// survives the rescue; only what that offset cannot save is then moved on its own, accepting
    /// overlap with its neighbours. Overlapping windows are preferable to hidden ones.
    ///
    /// It runs in every family. It only ever starts from a window whose **top-left corner** is off
    /// every screen (`WindowPlacement.isReachable`), so a window parked mostly past an edge is never
    /// touched. An AIMP window is judged by its docking frame (its visible edges, not the soft shadow
    /// its skin draws round it); every other window's docking frame is its frame.
    func ensureAllWindowsOnScreen() {
        let screens = visibleScreenFrames()
        guard !screens.isEmpty else { return }
        // A full-screen visualizer legitimately fills a display and must not be "corrected" off it.
        guard !isProjectMFullscreen else { return }

        var moved = false
        var handled = Set<ObjectIdentifier>()

        isSnappingWindow = true
        defer {
            isSnappingWindow = false
            if moved { postLayoutChangeNotification() }
        }

        for window in allWindows() {
            let id = ObjectIdentifier(window)
            if handled.contains(id) { continue }
            // A window on its way to the Dock has no meaningful frame to correct.
            if miniaturizingWindowIds.contains(id) || window.isMiniaturized { continue }
            if WindowPlacement.isReachable(dockingFrame(of: window), screens: screens) { continue }

            // The cluster this window belongs to, moved as one.
            let docked = findDockedWindows(to: window).filter {
                !miniaturizingWindowIds.contains(ObjectIdentifier($0)) && !$0.isMiniaturized
            }
            // A child is positioned by its parent when it is glued over it (a hosted video output on a
            // skin's `<VIDEO>` box). Only a child docked beside its parent is a cluster member.
            if let parent = window.parent, !docked.contains(parent) { continue }
            let cluster = [window] + docked
            // AppKit carries a child with its parent, so a member whose parent is in the cluster
            // moves with it. Moving that member as well would move it twice.
            let roots = cluster.filter { member in !cluster.contains { $0 === member.parent } }
            // Roots first, so a child is measured after its parent has carried it.
            let members = roots + cluster.filter { member in !roots.contains { $0 === member } }

            let union = cluster.dropFirst().reduce(dockingFrame(of: window)) { $0.union(dockingFrame(of: $1)) }

            if let host = WindowPlacement.hostScreen(for: union, screens: screens) {
                let offset = WindowPlacement.groupOffset(union: union, into: host)
                if offset != .zero {
                    for member in roots {
                        member.setFrameOrigin(NSPoint(x: member.frame.minX + offset.x,
                                                      y: member.frame.minY + offset.y))
                    }
                    moved = true
                }
            }

            // A cluster larger than the display cannot be saved by one offset; its far members are
            // still outside, and those are rescued individually.
            for member in members {
                handled.insert(ObjectIdentifier(member))
                guard let origin = rescuedOrigin(for: member) else { continue }
                member.setFrameOrigin(origin)
                moved = true
            }
        }

        if moved {
            // A member moved on its own is no longer docked where it was; re-sync the parent links,
            // or the next drag of main carries it straight back off screen.
            updateDockedChildWindows()
            NSLog("WindowManager: rescued off-screen window(s) back onto the display")
        }
    }

    /// The combined height of the visible windows Snap To Default stacks beneath the main window.
    ///
    /// Measured up front so the routine knows whether the stack it is about to build fits before it
    /// decides where the top of it goes. The membership and order here must match the stack the
    /// routine actually builds below.
    private func visibleCenterStackHeightBelowMain() -> CGFloat {
        centerStackWindowsBelowMain.filter(\.isVisible).reduce(0) { $0 + $1.frame.height }
    }

    /// The windows Snap To Default stacks beneath the main window, top to bottom.
    private var centerStackWindowsBelowMain: [NSWindow] {
        ([equalizerWindowController?.window, playlistWindowController?.window]
            + CenterStackFeature.stackOrder.map(centerStackWindow)).compactMap { $0 }
    }

    /// Reset all windows to their default positions
    /// Only stacks currently visible windows with no gaps, preserving their current sizes
    func snapToDefaultPositions() {
        // Winamp Modern has no center stack for the sweep below to build, and none of its windows
        // hang off the per-feature controllers it walks — a skin's auxiliary containers and the
        // hosted windows both live in the managed-window graph instead. Left to fall through, the
        // command moved only the player and a `.wal` window stranded off-screen had no way back
        // (B81). The modern arrangement is generated, not stacked, so it gets its own routine.
        if uiMode.controllerFamily == .winampModern {
            snapWinampModernToDefaultPositions()
            return
        }

        // `.wmz` and AIMP have the same mismatch and a sharper consequence: their windows are
        // borderless, so a panel dragged off the display cannot be dragged back (W217 G4). Their
        // routine re-runs the placement the materializer performed at load.
        if let provider = skinOwnedWindowsProvider {
            snapSkinOwnedWindowsToDefaultPositions(provider)
            return
        }
        // A single canvas's window is borderless too, and has no stack to build.
        if uiMode.controllerFamily.isSingleCanvas {
            if let playerWindow = mainWindowController?.window {
                snapHostedFamilyToDefaultPositions(playerWindow: playerWindow, skinWindows: [])
            }
            return
        }

        // Get screen for positioning - use the screen the main window is on, or fall back to main screen
        // Use full screen frame (not visibleFrame) so windows aren't constrained by menu bar/dock
        //
        // The `.wal` recovery this branch needed — `visibleFrame`, a measured stack that anchors to
        // the top when it overruns, and clamped side windows — is in
        // `snapWinampModernToDefaultPositions` above, reached by the early return at the top of this
        // function. None of it belongs here: Classic and Original have laid their desktops out around
        // these rules, and parking a window past an edge is a placement, not damage to repair.
        guard let screen = mainWindowController?.window?.screen ?? NSScreen.main else { return }
        let screenFrame = screen.frame
        
        // Use current main window size (preserves user scaling)
        let fallbackMainSize: NSSize
        switch uiMode.controllerFamily {
        case .classic, .winampModern, .cube: fallbackMainSize = Skin.mainWindowSize
        case .nullPlayerModern: fallbackMainSize = ModernSkinElements.mainWindowSize
        case .wmp: fallbackMainSize = WMPMainWindowController.unskinnedSize
        case .audion: fallbackMainSize = AudionFaceMainWindowController.unskinnedSize
        case .sonique: fallbackMainSize = SoniqueSkinMainWindowController.placeholderSize
        case .aimp: fallbackMainSize = AIMPSkinMainWindowController.placeholderSize
        case .plexamp: fallbackMainSize = PlexampSkinMainWindowController.defaultSize
        }
        let mainSize = mainWindowController?.window?.frame.size ?? fallbackMainSize

        let mainFrame = NSRect(
            x: screenFrame.midX - mainSize.width / 2,
            y: screenFrame.midY - mainSize.height / 2,
            width: mainSize.width,
            height: mainSize.height
        )
        
        // Build a tight vertical stack of only visible windows below main
        // Each window preserves its current size and aligns left with main
        var nextY = mainFrame.minY  // Bottom of previous window in stack
        
        // Each visible stack window, flush below the previous one.
        var stackFrames: [(window: NSWindow, frame: NSRect)] = []
        for window in centerStackWindowsBelowMain where window.isVisible {
            nextY -= window.frame.height
            stackFrames.append((window, NSRect(x: mainFrame.minX, y: nextY,
                                               width: window.frame.width, height: window.frame.height)))
        }

        // Side windows span the full stack height, or keep their own beside rolled-up windows, whose
        // stack is too short to span.
        let stackTopY = mainFrame.maxY
        let stackHeight = hasRolledUpWindow ? nil : stackTopY - nextY
        
        var browserFrame: NSRect?
        var projectMFrame: NSRect?
        
        if let plexWindow = plexBrowserWindowController?.window, plexWindow.isVisible {
            let w = plexWindow.frame.width
            let h = stackHeight ?? plexWindow.frame.height
            browserFrame = NSRect(x: mainFrame.maxX, y: stackTopY - h, width: w, height: h)
        }
        
        if let projectMWindow = projectMWindowController?.window, projectMWindow.isVisible {
            let w = projectMWindow.frame.width
            let h = stackHeight ?? projectMWindow.frame.height
            projectMFrame = NSRect(x: mainFrame.minX - w, y: stackTopY - h, width: w, height: h)
        }
        
        clearSavedWindowFramePositions()
        
        // Disable snapping during programmatic frame changes to prevent interference
        isSnappingWindow = true
        defer { isSnappingWindow = false }
        
        // Apply positions to visible windows
        if let mainWindow = mainWindowController?.window {
            mainWindow.setFrame(mainFrame, display: true, animate: false)
        }
        for (window, frame) in stackFrames {
            window.setFrame(frame, display: true, animate: false)
        }
        if let frame = browserFrame, let window = plexBrowserWindowController?.window {
            window.setFrame(frame, display: true, animate: false)
        }
        if let frame = projectMFrame, let window = projectMWindowController?.window {
            window.setFrame(frame, display: true, animate: false)
        }
        if let videoWindow = videoPlayerWindowController?.window, videoWindow.isVisible {
            videoWindow.center()
        }
        _ = tightenClassicCenterStackIfNeeded()
        postLayoutChangeNotification()
    }
    
    // MARK: - Window Snapping & Docking

    /// Pure timing function: determines drag mode from hold duration.
    /// - Parameters:
    ///   - holdStart: The CACurrentMediaTime() value captured at mouseDown, or nil if unavailable.
    ///   - currentTime: The current CACurrentMediaTime() value.
    ///   - threshold: The hold duration threshold in seconds.
    /// - Returns: `.separate` if elapsed time is below threshold; `.group` otherwise.
    static func determineDragMode(
        holdStart: CFTimeInterval?,
        currentTime: CFTimeInterval,
        threshold: TimeInterval,
        isWindowLayoutLocked: Bool = false
    ) -> DragMode {
        if isWindowLayoutLocked { return .group }
        guard let start = holdStart else { return .group }
        return (currentTime - start) < threshold ? .separate : .group
    }

    /// Decide whether a move callback should be treated as an active user drag.
    /// Programmatic moves (startup restore, snapping, frame repair) must not arm drag state.
    static func shouldTreatMoveAsDrag(
        holdPrimed: Bool,
        pressedMouseButtons: Int
    ) -> Bool {
        // A move counts as an interactive drag only if a drag was primed by the window's own
        // mouse-down handler, or the left mouse button is physically held right now.
        //
        // We deliberately do NOT key off `currentEventType` alone: `NSApp.currentEvent` can be a
        // stale `.leftMouseDown` from the click that opened a window via a menu/toolbar item, long
        // after the button was released. Programmatic positioning `setFrame`s during window open or
        // docking then emit `windowDidMove`, and treating those as drags starts a phantom drag that
        // never ends — leaving the cluster tinted in drag-highlight and the visualization window
        // render-suspended until a real click finishes the imaginary drag.
        if holdPrimed { return true }
        if (pressedMouseButtons & 0x1) != 0 { return true } // Left mouse button physically held.
        return false
    }

    /// Whether a window drag is actually in progress right now. Consumers of the
    /// `windowDragDidBegin` / `windowDragDidEnd` notifications (e.g. `VisualizationGLView`,
    /// which suspends rendering during drags) use this to resync their suspended state and
    /// recover if those notifications ever arrive unbalanced.
    ///
    /// A real interactive drag always has the left mouse button held down. Programmatic frame
    /// changes (window open/dock/restore) can leave `draggingWindow` set without a matching
    /// drag-end — a phantom "stuck drag". Requiring the button to be pressed rejects that stale
    /// state so a just-opened visualization window doesn't strand itself drag-suspended.
    var isWindowDragInProgress: Bool {
        draggingWindow != nil && (NSEvent.pressedMouseButtons & 0x1) != 0
    }

    /// Called when a window drag begins
    /// - Parameters:
    ///   - window: The window being dragged
    ///   - fromTitleBar: Whether the drag originated from the title bar. Currently unused by the drag
    ///     logic; retained so call sites can document drag origin and for future title-bar-specific behavior.
    func windowWillStartDragging(_ window: NSWindow, fromTitleBar: Bool = false) {
        let usingPrimedHold = (primedDragWindow === window && holdStartTime != nil)
        draggingWindow = window
        installDragMouseUpMonitorIfNeeded()
        if !usingPrimedHold {
            holdStartTime = CACurrentMediaTime()
        }
        primedDragWindow = nil
        dragMode = .pending

        // Find all windows that are docked to this window
        dockedWindowsToMove = findDockedWindows(to: window)

        // Store relative offsets from dragging window's origin (prevents drift during fast movement)
        dockedWindowOffsets.removeAll()
        dockedWindowOriginalOrigins.removeAll()
        let dragOrigin = window.frame.origin
        for dockedWindow in dockedWindowsToMove {
            let offset = NSPoint(
                x: dockedWindow.frame.origin.x - dragOrigin.x,
                y: dockedWindow.frame.origin.y - dragOrigin.y
            )
            dockedWindowOffsets[ObjectIdentifier(dockedWindow)] = offset
            dockedWindowOriginalOrigins[ObjectIdentifier(dockedWindow)] = dockedWindow.frame.origin
        }

        // Highlight connected peers and dragged window so user can see full moving set
        if !dockedWindowsToMove.isEmpty {
            var highlightSet = Set(dockedWindowsToMove)
            highlightSet.insert(window)
            postConnectedWindowHighlight(highlightSet)
            highlightWasPosted = true
        }
        NotificationCenter.default.post(name: .windowDragDidBegin, object: window)
    }

    /// Prime hold timing at mouseDown without starting drag movement yet.
    /// Used by views that begin movement on first mouseDragged (e.g. HT on in library view).
    func windowWillPrimeDragging(_ window: NSWindow) {
        guard draggingWindow == nil else { return }
        installDragMouseUpMonitorIfNeeded()
        primedDragWindow = window
        holdStartTime = CACurrentMediaTime()
        dragMode = .pending
    }

    /// Cancel a primed hold when mouseUp occurs without an actual window drag.
    func windowDidCancelDragPrime(_ window: NSWindow) {
        guard draggingWindow == nil, primedDragWindow === window else { return }
        primedDragWindow = nil
        holdStartTime = nil
        dragMode = .pending
        removeDragMouseUpMonitor()
    }
    
    @objc private func handleWindowWillClose(_ notification: Notification) {
        guard let closingWindow = notification.object as? NSWindow else { return }
        if closingWindow === draggingWindow { windowDidFinishDragging(closingWindow) }
        handleModernManagedWindowWillClose(closingWindow)
    }

    @objc private func handleWindowWillMiniaturize(_ notification: Notification) {
        guard let miniaturizingWindow = notification.object as? NSWindow else { return }
        miniaturizingWindowIds.insert(ObjectIdentifier(miniaturizingWindow))

        // Minimize should never leave drag/group state armed.
        if draggingWindow === miniaturizingWindow {
            windowDidFinishDragging(miniaturizingWindow)
        } else if primedDragWindow === miniaturizingWindow {
            primedDragWindow = nil
            holdStartTime = nil
            dragMode = .pending
            if highlightWasPosted {
                postConnectedWindowHighlight([])
                highlightWasPosted = false
            }
        }
    }

    @objc private func handleWindowDidMiniaturize(_ notification: Notification) {
        guard let miniaturizedWindow = notification.object as? NSWindow else { return }
        miniaturizingWindowIds.remove(ObjectIdentifier(miniaturizedWindow))
    }

    /// Called when a window drag ends
    func windowDidFinishDragging(_ window: NSWindow) {
        guard draggingWindow === window else { return }
        draggingWindow = nil
        removeDragMouseUpMonitor()
        primedDragWindow = nil
        dockedWindowsToMove.removeAll()
        dockedWindowOffsets.removeAll()
        dockedWindowOriginalOrigins.removeAll()
        holdStartTime = nil
        dragMode = .pending
        if highlightWasPosted {
            postConnectedWindowHighlight([])
            highlightWasPosted = false
        }
        NotificationCenter.default.post(name: .windowDragDidEnd, object: nil)
        _ = tightenClassicCenterStackIfNeeded()
        postLayoutChangeNotification()
        updateDockedChildWindows()
    }

    private func installDragMouseUpMonitorIfNeeded() {
        guard dragMouseUpMonitor == nil else { return }
        dragMouseUpMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseUp]) { [weak self] event in
            guard let self else { return event }
            if let dragging = self.draggingWindow {
                self.windowDidFinishDragging(dragging)
            } else if let primed = self.primedDragWindow {
                self.windowDidCancelDragPrime(primed)
            }
            return event
        }
    }

    private func removeDragMouseUpMonitor() {
        guard let monitor = dragMouseUpMonitor else { return }
        NSEvent.removeMonitor(monitor)
        dragMouseUpMonitor = nil
    }
    
    /// Safely apply snapped position to a window without triggering feedback loop
    func applySnappedPosition(_ window: NSWindow, to position: NSPoint) {
        // Re-entrant move callbacks can arrive synchronously while setFrameOrigin is in flight.
        // Ignore them so we don't recursively set the same frame until the stack overflows.
        guard !isSnappingWindow else { return }
        guard position != window.frame.origin else { return }
        let previousSnappingState = isSnappingWindow
        isSnappingWindow = true
        defer { isSnappingWindow = previousSnappingState }
        window.setFrameOrigin(position)
    }

    /// Run a programmatic frame mutation without letting windowDidMove feed back into
    /// docking/drag state. Animated fullscreen transitions emit move callbacks during
    /// the animation; those are not user drags.
    func withProgrammaticWindowFrameChange(animationDuration: TimeInterval = 0, _ work: () -> Void) {
        let previousSnappingState = isSnappingWindow
        programmaticFrameChangeToken += 1
        let token = programmaticFrameChangeToken
        isSnappingWindow = true
        work()
        guard animationDuration > 0 else {
            isSnappingWindow = previousSnappingState
            return
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + animationDuration) { [weak self] in
            guard let self, self.programmaticFrameChangeToken == token else { return }
            self.isSnappingWindow = previousSnappingState
        }
    }
    
    /// Called when a window is being dragged - handle snapping and move docked windows
    func windowWillMove(_ window: NSWindow, to newOrigin: NSPoint) -> NSPoint {
        // The Compact Mode window is a floating, status-item-anchored window positioned
        // explicitly by CompactModeWindowController. It must never participate in snapping or
        // docking against the regular window set — when extra regular windows are open, snapping
        // pulls it off its menu-bar anchor. Always accept its programmatic origin verbatim.
        if window === compactWindowController?.window {
            return newOrigin
        }
        // Ahead of the guards below: a snap or a carried child reshapes a stack as surely as a drag.
        if isSeamlessDocking { seamlessStackShadow.setNeedsCast() }

        // Programmatic frame changes should never re-enter snap logic.
        if isSnappingWindow {
            return newOrigin
        }

        // Intercept minimize button/animation movement from drag-group logic.
        if miniaturizingWindowIds.contains(ObjectIdentifier(window)) {
            return newOrigin
        }

        let holdPrimedForWindow = (primedDragWindow === window && holdStartTime != nil)
        let treatAsDrag = WindowManager.shouldTreatMoveAsDrag(
            holdPrimed: holdPrimedForWindow,
            pressedMouseButtons: Int(NSEvent.pressedMouseButtons)
        )

        // Ignore non-drag moves for drag-state purposes (e.g. startup/applyFrame).
        // Also clear stale primed/highlight state if a no-button move arrives.
        if !treatAsDrag {
            if draggingWindow === window {
                windowDidFinishDragging(window)
            } else {
                if holdPrimedForWindow {
                    primedDragWindow = nil
                    holdStartTime = nil
                    dragMode = .pending
                }
                if highlightWasPosted {
                    postConnectedWindowHighlight([])
                    highlightWasPosted = false
                }
            }
            return applySnapping(for: window, to: newOrigin)
        }
        
        // Ignore all window movement while we're programmatically repositioning docked windows.
        // This covers both the docked windows themselves and windows AppKit moves automatically
        // as child windows of a docked window (e.g. the dragging window is a child of main).
        if isMovingDockedWindows {
            return newOrigin
        }

        // If this window is a child of the currently-dragging window, AppKit moved it
        // automatically as part of the parent's setFrameOrigin — don't treat it as an
        // independent drag or we'll corrupt the drag state (draggingWindow, offsets).
        if let dragging = draggingWindow, dragging !== window,
           dragging.childWindows?.contains(window) == true {
            return newOrigin
        }

        // If this move callback is for a peer in the active drag group, ignore it.
        // Peers can report late/asynchronous move notifications during fast group drags.
        if let dragging = draggingWindow, dragging !== window,
           dockedWindowsToMove.contains(where: { $0 === window }) {
            return newOrigin
        }

        // If this is a new drag, find docked windows
        if draggingWindow !== window {
            let hadPrimedHold = (primedDragWindow === window && holdStartTime != nil)
            windowWillStartDragging(window)
            // windowWillStartDragging sets holdStartTime to now, so determineDragMode would see
            // elapsed ≈ 0 → .separate. Override to .group: mid-flight drag is always group move.
            if !hadPrimedHold {
                dragMode = .group
            }
        }

        // NEW — determine mode on first drag movement
        if dragMode == .pending {
            let mode = WindowManager.determineDragMode(
                holdStart: holdStartTime,
                currentTime: CACurrentMediaTime(),
                threshold: holdThreshold,
                isWindowLayoutLocked: isWindowLayoutLocked
            )
            dragMode = mode
            if mode == .separate {
                // Restore peers to their pre-drag positions before breaking the dock
                isMovingDockedWindows = true
                for dockedWindow in dockedWindowsToMove {
                    if let origin = dockedWindowOriginalOrigins[ObjectIdentifier(dockedWindow)] {
                        dockedWindow.setFrameOrigin(origin)
                    }
                }
                isMovingDockedWindows = false
                // A peer that is this window's child window still moves with it: AppKit carries it.
                // It stays in the moving set, so snapping skips it and the group's screen guards
                // count it. Every window docked to the player is the player's child
                // (`updateDockedChildWindows`), so a quick drag of the player still moves them all.
                dockedWindowsToMove = dockedWindowsToMove.filter { $0.parent === window }
                let carried = Set(dockedWindowsToMove.map(ObjectIdentifier.init))
                dockedWindowOffsets = dockedWindowOffsets.filter { carried.contains($0.key) }
                dockedWindowOriginalOrigins.removeAll()
                if highlightWasPosted {
                    postConnectedWindowHighlight([])
                    highlightWasPosted = false
                }
            }
        }
        
        // Apply snap to screen edges and other windows
        let snappedOrigin = applySnapping(for: window, to: newOrigin)
        
        // Move all docked windows using stored offsets (prevents drift during fast movement).
        // Child windows of the dragging window are skipped here — AppKit will move them
        // synchronously when the parent's setFrameOrigin is called, which keeps them
        // in the same display frame as the parent and prevents visual tearing.
        if !dockedWindowsToMove.isEmpty {
            var autoMovedChildWindowIds = Set(window.childWindows?.map { ObjectIdentifier($0) } ?? [])
            // Any parent window moved in this tick will bring its child windows along automatically.
            // Skip explicit repositioning for those children to avoid duplicate moves and transient gaps.
            for parent in dockedWindowsToMove {
                for child in parent.childWindows ?? [] {
                    autoMovedChildWindowIds.insert(ObjectIdentifier(child))
                }
            }

            isMovingDockedWindows = true
            for dockedWindow in dockedWindowsToMove {
                guard !autoMovedChildWindowIds.contains(ObjectIdentifier(dockedWindow)) else { continue }
                if let offset = dockedWindowOffsets[ObjectIdentifier(dockedWindow)] {
                    // Use stored offset from drag start to maintain exact relative position
                    let newDockedOrigin = NSPoint(
                        x: snappedOrigin.x + offset.x,
                        y: snappedOrigin.y + offset.y
                    )
                    dockedWindow.setFrameOrigin(newDockedOrigin)
                }
            }
            isMovingDockedWindows = false
        }

        let now = CACurrentMediaTime()
        if now - lastDragLayoutNotificationTime >= 1.0 / 30.0 {
            lastDragLayoutNotificationTime = now
            postLayoutChangeNotification()
        }

        return snappedOrigin
    }
    
    /// Check if snapping would cause any docked window to end up on a different screen
    /// - Parameters:
    ///   - mainOrigin: The proposed origin for the main/dragging window after snapping
    ///   - mainSize: The size of the main/dragging window
    /// - Returns: true if any docked window would end up on a different screen than main
    private func wouldSnapCauseScreenSeparation(mainOrigin: NSPoint, mainSize: NSSize) -> Bool {
        guard !dockedWindowsToMove.isEmpty else { return false }
        
        let mainFrame = NSRect(origin: mainOrigin, size: mainSize)
        
        // Find which screen the main window would be on after snapping
        var mainScreen: NSScreen? = nil
        var maxIntersection: CGFloat = 0
        for screen in NSScreen.screens {
            let intersection = mainFrame.intersection(screen.frame)
            let area = intersection.width * intersection.height
            if area > maxIntersection {
                maxIntersection = area
                mainScreen = screen
            }
        }
        
        guard let targetScreen = mainScreen else { return false }
        
        // Check if any docked window would end up primarily on a different screen
        for dockedWindow in dockedWindowsToMove {
            guard let offset = dockedWindowOffsets[ObjectIdentifier(dockedWindow)] else { continue }
            
            let dockedOrigin = NSPoint(
                x: mainOrigin.x + offset.x,
                y: mainOrigin.y + offset.y
            )
            let dockedFrame = NSRect(origin: dockedOrigin, size: dockedWindow.frame.size)
            
            // Find which screen this docked window would be on
            var dockedScreen: NSScreen? = nil
            var dockedMaxIntersection: CGFloat = 0
            for screen in NSScreen.screens {
                let intersection = dockedFrame.intersection(screen.frame)
                let area = intersection.width * intersection.height
                if area > dockedMaxIntersection {
                    dockedMaxIntersection = area
                    dockedScreen = screen
                }
            }
            
            // If docked window would be on a different screen, snapping would cause separation
            if dockedScreen !== targetScreen {
                return true
            }
        }
        
        return false
    }
    
    /// Apply snapping to other windows and screen edges
    /// How far a window may sit above the screen top: the rows at its top that draw nothing.
    /// Only a `.wmz` window has any — `Alpine`'s frame keeps ~260pt of transparent room for its
    /// drawers — so every other family clamps and snaps exactly as before.
    private static func transparentTopOverhang(of window: NSWindow) -> CGFloat {
        ((window as? WMPSkinWindow)?.contentView as? WMPMainView)?.transparentTopInset ?? 0
    }

    private func applySnapping(for window: NSWindow, to newOrigin: NSPoint) -> NSPoint {
        // Snapped by its docking frame (`dockingFrame(of:)`), in whose coordinates every snap below is
        // worked out; the window's own origin is that less its insets.
        let insets = dockingInsets(of: window)
        let frame = DockingGeometry.dockingFrame(NSRect(origin: newOrigin, size: window.frame.size), insets: insets)
        func windowOrigin(_ docking: NSPoint) -> NSPoint { NSPoint(x: docking.x - insets.left, y: docking.y - insets.bottom) }
        var snappedX = newOrigin.x
        var snappedY = newOrigin.y
        
        // Track best snaps (closest distance)
        var bestHorizontalSnap: (distance: CGFloat, value: CGFloat)? = nil
        var bestVerticalSnap: (distance: CGFloat, value: CGFloat)? = nil
        
        // Helper to check if ranges overlap (with tolerance for snapping)
        func rangesOverlap(_ min1: CGFloat, _ max1: CGFloat, _ min2: CGFloat, _ max2: CGFloat) -> Bool {
            return max1 > min2 - snapThreshold && min1 < max2 + snapThreshold
        }
        
        // Track if we're dragging a group (for screen separation checks)
        let isDraggingGroup = !dockedWindowsToMove.isEmpty
        let windowSize = window.frame.size
        
        // Snap to screen edges (with special handling for groups to prevent separation)
        if let screen = window.screen ?? NSScreen.main {
            let screenFrame = screen.visibleFrame
            
            // Left edge to screen left
            let leftDist = abs(frame.minX - screenFrame.minX)
            if leftDist < snapThreshold {
                let candidateOrigin = windowOrigin(NSPoint(x: screenFrame.minX, y: frame.minY))
                // Only snap if it won't cause docked windows to end up on different screen
                if !isDraggingGroup || !wouldSnapCauseScreenSeparation(mainOrigin: candidateOrigin, mainSize: windowSize) {
                    if bestHorizontalSnap == nil || leftDist < bestHorizontalSnap!.distance {
                        bestHorizontalSnap = (leftDist, screenFrame.minX)
                    }
                }
            }
            
            // Right edge to screen right
            let rightDist = abs(frame.maxX - screenFrame.maxX)
            if rightDist < snapThreshold {
                let candidateX = screenFrame.maxX - frame.width
                let candidateOrigin = windowOrigin(NSPoint(x: candidateX, y: frame.minY))
                if !isDraggingGroup || !wouldSnapCauseScreenSeparation(mainOrigin: candidateOrigin, mainSize: windowSize) {
                    if bestHorizontalSnap == nil || rightDist < bestHorizontalSnap!.distance {
                        bestHorizontalSnap = (rightDist, candidateX)
                    }
                }
            }
            
            // Bottom edge to screen bottom
            let bottomDist = abs(frame.minY - screenFrame.minY)
            if bottomDist < snapThreshold {
                let candidateOrigin = windowOrigin(NSPoint(x: frame.minX, y: screenFrame.minY))
                if !isDraggingGroup || !wouldSnapCauseScreenSeparation(mainOrigin: candidateOrigin, mainSize: windowSize) {
                    if bestVerticalSnap == nil || bottomDist < bestVerticalSnap!.distance {
                        bestVerticalSnap = (bottomDist, screenFrame.minY)
                    }
                }
            }
            
            // Top edge to screen top
            let topOverhang = Self.transparentTopOverhang(of: window)
            let topDist = abs(frame.maxY - topOverhang - screenFrame.maxY)
            if topDist < snapThreshold {
                let candidateY = screenFrame.maxY + topOverhang - frame.height
                let candidateOrigin = windowOrigin(NSPoint(x: frame.minX, y: candidateY))
                if !isDraggingGroup || !wouldSnapCauseScreenSeparation(mainOrigin: candidateOrigin, mainSize: windowSize) {
                    if bestVerticalSnap == nil || topDist < bestVerticalSnap!.distance {
                        bestVerticalSnap = (topDist, candidateY)
                    }
                }
            }
        }
        
        // All windows can snap to dockable windows plus the Library browser.
        let windowsToSnapTo = snapTargetWindows()
        // A `.wal` script-glued partner sits on this window's exact rect and follows it. Snapping
        // to it held the dragged window in place until the pointer passed the threshold, then
        // moved it in ~16 pt jumps every ~35 ms.
        let gluedPartner = winampModernHostedController?.glue.partner(of: window)
        for otherWindow in windowsToSnapTo {
            guard otherWindow != window else { continue }
            // Skip docked windows as they're moving with us
            guard !dockedWindowsToMove.contains(otherWindow) else { continue }
            guard otherWindow !== gluedPartner else { continue }

            let otherFrame = dockingFrame(of: otherWindow)
            
            // Check if windows overlap or are close vertically (for horizontal snapping)
            let verticallyClose = rangesOverlap(frame.minY, frame.maxY, otherFrame.minY, otherFrame.maxY)
            
            // Check if windows overlap or are close horizontally (for vertical snapping)
            let horizontallyClose = rangesOverlap(frame.minX, frame.maxX, otherFrame.minX, otherFrame.maxX)
            
            // HORIZONTAL SNAPPING (only if vertically aligned)
            if verticallyClose {
                // Priority 1: Edge-to-edge docking (most intuitive)
                // Snap right edge to left edge (dock side by side)
                let rightToLeftDist = abs(frame.maxX - otherFrame.minX)
                if rightToLeftDist < snapThreshold {
                    if bestHorizontalSnap == nil || rightToLeftDist < bestHorizontalSnap!.distance {
                        bestHorizontalSnap = (rightToLeftDist, otherFrame.minX - frame.width)
                    }
                }
                
                // Snap left edge to right edge (dock side by side)
                let leftToRightDist = abs(frame.minX - otherFrame.maxX)
                if leftToRightDist < snapThreshold {
                    if bestHorizontalSnap == nil || leftToRightDist < bestHorizontalSnap!.distance {
                        bestHorizontalSnap = (leftToRightDist, otherFrame.maxX)
                    }
                }
                
                // Priority 2: Edge alignment (only if not already snapping to edge-to-edge)
                // Snap left edges together
                let leftToLeftDist = abs(frame.minX - otherFrame.minX)
                if leftToLeftDist < snapThreshold && leftToLeftDist > 0 {
                    if bestHorizontalSnap == nil || leftToLeftDist < bestHorizontalSnap!.distance * 0.8 {
                        // Only use alignment snap if significantly closer (0.8 factor)
                        bestHorizontalSnap = (leftToLeftDist, otherFrame.minX)
                    }
                }
                
                // Snap right edges together
                let rightToRightDist = abs(frame.maxX - otherFrame.maxX)
                if rightToRightDist < snapThreshold && rightToRightDist > 0 {
                    if bestHorizontalSnap == nil || rightToRightDist < bestHorizontalSnap!.distance * 0.8 {
                        bestHorizontalSnap = (rightToRightDist, otherFrame.maxX - frame.width)
                    }
                }
            }
            
            // VERTICAL SNAPPING (only if horizontally aligned)
            if horizontallyClose {
                // Priority 1: Edge-to-edge docking
                // Snap bottom edge to top edge (stack below)
                let bottomToTopDist = abs(frame.minY - otherFrame.maxY)
                if bottomToTopDist < snapThreshold {
                    if bestVerticalSnap == nil || bottomToTopDist < bestVerticalSnap!.distance {
                        bestVerticalSnap = (bottomToTopDist, otherFrame.maxY)
                    }
                }
                
                // Snap top edge to bottom edge (stack above)
                let topToBottomDist = abs(frame.maxY - otherFrame.minY)
                if topToBottomDist < snapThreshold {
                    if bestVerticalSnap == nil || topToBottomDist < bestVerticalSnap!.distance {
                        bestVerticalSnap = (topToBottomDist, otherFrame.minY - frame.height)
                    }
                }
                
                // Priority 2: Edge alignment
                // Snap top edges together
                let topToTopDist = abs(frame.maxY - otherFrame.maxY)
                if topToTopDist < snapThreshold && topToTopDist > 0 {
                    if bestVerticalSnap == nil || topToTopDist < bestVerticalSnap!.distance * 0.8 {
                        bestVerticalSnap = (topToTopDist, otherFrame.maxY - frame.height)
                    }
                }
                
                // Snap bottom edges together
                let bottomToBottomDist = abs(frame.minY - otherFrame.minY)
                if bottomToBottomDist < snapThreshold && bottomToBottomDist > 0 {
                    if bestVerticalSnap == nil || bottomToBottomDist < bestVerticalSnap!.distance * 0.8 {
                        bestVerticalSnap = (bottomToBottomDist, otherFrame.minY)
                    }
                }
            }
        }
        
        // Apply best snaps.
        //
        // Classic windows are opaque and square-cornered, so their docked edge must land
        // exactly on the neighbor's edge. `bestVerticalSnap.value` / `bestHorizontalSnap.value`
        // are edge-derived (e.g. `otherFrame.minY - frame.height`), so using them directly makes
        // the shared edges coincide. Rounding the snapped *origin* to an integer while the
        // neighbor's edge sits on a fractional pixel — main's origin becomes fractional after any
        // free drag on a 1x display — leaves a gap of `frac(neighborEdge)` that shows the desktop
        // as a ~1px seam between the two opaque frames (issue #364). Only the drag-snap path has
        // this bug: default-open (`positionSubWindow`) and restore
        // (`normalizedCenterStackRestoredFrame`) already place the docked edge edge-exact.
        //
        // Modern/metal keep the integer round: their windows are translucent with rounded corners,
        // and a fractional origin would rasterize those corners across pixel boundaries and soften
        // them on 1x displays. Modern's seam is a separate mechanism (translucent background exposed
        // by seamless docking) handled by the joined-edge content bleed in each view's
        // `contentAreaRect()`, not by this snap.
        let pixelSnapOrigin = isRunningModernUI
        if let hSnap = bestHorizontalSnap {
            snappedX = (pixelSnapOrigin ? round(hSnap.value) : hSnap.value) - insets.left
        }
        if let vSnap = bestVerticalSnap {
            snappedY = (pixelSnapOrigin ? round(vSnap.value) : vSnap.value) - insets.bottom
        }

        // Hard-clamp to screen top: macOS enforces this on setFrameOrigin to keep the
        // title bar visible. If we don't clamp first, the main window ends up at a
        // different Y than the docked windows we already repositioned → they detach.
        // Also clamp so that docked windows above the dragging window don't go off-screen:
        // when a lower window is dragged upward, its docked peers above (positive Y offset)
        // get placed at snappedY + offset.y and can exceed the screen top.
        // An AIMP skin window's margin outside its visible edge may stand past the top, as it may
        // past the other edges (`dockingInsets(of:)`).
        func topOverhang(_ window: NSWindow) -> CGFloat {
            Self.transparentTopOverhang(of: window) + dockingInsets(of: window).top
        }
        if let screen = window.screen ?? NSScreen.main {
            var maxAllowedY = screen.visibleFrame.maxY + topOverhang(window) - window.frame.height
            for dockedWindow in dockedWindowsToMove {
                // In AIMP every carried window, below too: AIMP windows' top margins differ, so one
                // carried below the dragged window can still stand past the top.
                if let offset = dockedWindowOffsets[ObjectIdentifier(dockedWindow)],
                   offset.y > 0 || uiMode.controllerFamily.clampsEveryDockedWindow {
                    let clampForDocked = screen.visibleFrame.maxY + topOverhang(dockedWindow)
                        - offset.y - dockedWindow.frame.height
                    maxAllowedY = min(maxAllowedY, clampForDocked)
                }
            }
            snappedY = min(snappedY, maxAllowedY)
        }

        return NSPoint(x: snappedX, y: snappedY)
    }
    
    /// Find all windows that are docked (touching) the given window
    /// Any connected group of 2+ eligible windows moves together, regardless of main-window membership.
    func findDockedWindows(to window: NSWindow) -> [NSWindow] {
        findDockedWindows(to: window, among: groupMovableWindows())
    }

    /// The windows among `candidateWindows` docked to `window`, directly or through each other.
    func findDockedWindows(to window: NSWindow, among candidateWindows: [NSWindow]) -> [NSWindow] {
        guard candidateWindows.contains(where: { $0 === window }) else { return [] }
        
        var dockedWindows: [NSWindow] = []
        var windowsToCheck: [NSWindow] = [window]
        var checkedWindows: Set<ObjectIdentifier> = [ObjectIdentifier(window)]
        
        // Use BFS to find all transitively docked windows among group-movable candidates.
        while !windowsToCheck.isEmpty {
            let currentWindow = windowsToCheck.removeFirst()
            
            for otherWindow in candidateWindows {
                let otherId = ObjectIdentifier(otherWindow)
                if checkedWindows.contains(otherId) { continue }
                
                if areWindowsDocked(currentWindow, otherWindow) {
                    dockedWindows.append(otherWindow)
                    windowsToCheck.append(otherWindow)
                    checkedWindows.insert(otherId)
                }
            }
        }
        
        return dockedWindows
    }

    /// Every connected group of two or more docked windows.
    /// `excluded` takes no part, so a window it bridged leaves its neighbours in separate groups.
    private func dockedGroups(excluding excluded: NSWindow?) -> [[NSWindow]] {
        let candidates = groupMovableWindows().filter { $0 !== excluded }
        var grouped = Set<ObjectIdentifier>()
        return candidates.compactMap { window in
            guard !grouped.contains(ObjectIdentifier(window)) else { return nil }
            let docked = findDockedWindows(to: window, among: candidates)
            guard !docked.isEmpty else { return nil }
            let group = [window] + docked
            grouped.formUnion(group.map(ObjectIdentifier.init))
            return group
        }
    }

    /// The stacks the seamless Original shadows regroup to, read after every view has taken the
    /// layout, its corner masks included. A stack the drag carries whole — a group drag, or the player's docked
    /// children — cannot change shape, and regrouping it mid-move reads its members a step apart
    /// and pulls the stack apart, so it stands until the drop.
    ///
    /// **A window dragged alone casts its own shadow until the drop.** Joined to a stack it would
    /// cast — or carry, as the player does — the stack's shadow, and the shadow is its child: every
    /// step along a neighbour's side, and the pull away, dragged the neighbour's outline with it.
    private func seamlessStackLayout() -> SeamlessStackShadow.Layout? {
        guard draggingWindow == nil || dockedWindowsToMove.isEmpty else { return nil }
        return .init(stacks: isSeamlessDocking ? dockedGroups(excluding: draggingWindow) : [],
                     main: mainWindowController?.window)
    }

    private var isSeamlessDocking: Bool {
        isRunningModernUI && (ModernSkinEngine.shared.currentSkin?.config.window.seamlessDocking ?? 0) > 0
    }

    
    /// Public entry point for window controllers to post a layout change notification.
    /// Always clears per-cycle caches first so all observers receive fresh occlusion data.
    /// Use this instead of posting windowLayoutDidChange directly.
    func postWindowLayoutDidChange() {
        postLayoutChangeNotification()
    }

    /// Post a windowLayoutDidChange notification, clearing per-cycle caches first.
    func postLayoutChangeNotification() {
        adjacencyCache.removeAll(keepingCapacity: true)
        edgeOcclusionSegmentsCache.removeAll(keepingCapacity: true)
        sharpCornersCache.removeAll(keepingCapacity: true)
        NotificationCenter.default.post(name: .windowLayoutDidChange, object: nil)
        seamlessStackShadow.cast()
    }

    /// Post a connectedWindowHighlightDidChange notification.
    /// - Parameter windows: The windows to highlight. Pass an empty set to clear all highlights.
    private func postConnectedWindowHighlight(_ windows: Set<NSWindow>) {
        NotificationCenter.default.post(
            name: .connectedWindowHighlightDidChange,
            object: nil,
            userInfo: ["highlightedWindows": windows]
        )
    }

    /// Compute joined edge intervals in window-local coordinates for modern seamless border rendering.
    /// Uses a per-notification-cycle cache so multiple observers share one computation.
    func computeEdgeOcclusionSegments(for window: NSWindow) -> EdgeOcclusionSegments {
        guard uiMode.controllerFamily == .nullPlayerModern else { return .empty }
        let key = ObjectIdentifier(window)
        if let cached = edgeOcclusionSegmentsCache[key] { return cached }
        let result = _computeEdgeOcclusionSegmentsImpl(for: window)
        edgeOcclusionSegmentsCache[key] = result
        return result
    }

    /// Compute which edges of a window are adjacent to another visible managed window.
    /// Uses a per-notification-cycle cache so multiple observers share one computation.
    func computeAdjacentEdges(for window: NSWindow) -> AdjacentEdges {
        guard uiMode.controllerFamily == .nullPlayerModern else { return [] }
        let key = ObjectIdentifier(window)
        if let cached = adjacencyCache[key] { return cached }
        let segments = computeEdgeOcclusionSegments(for: window)
        let result = adjacentEdges(from: segments)
        adjacencyCache[key] = result
        return result
    }

    private func adjacentEdges(from segments: EdgeOcclusionSegments) -> AdjacentEdges {
        var edges: AdjacentEdges = []
        if !segments.top.isEmpty { edges.insert(.top) }
        if !segments.bottom.isEmpty { edges.insert(.bottom) }
        if !segments.left.isEmpty { edges.insert(.left) }
        if !segments.right.isEmpty { edges.insert(.right) }
        return edges
    }

    /// Returns a frame suitable for edge-occlusion calculations.
    ///
    /// During active drag-group moves, windows can briefly report mixed frame
    /// timing. Derive group members from the dragging window + stored offset.
    private func edgeOcclusionFrame(for window: NSWindow) -> NSRect {
        guard let dragging = draggingWindow else { return window.frame }
        if window === dragging { return dragging.frame }
        if let offset = dockedWindowOffsets[ObjectIdentifier(window)] {
            return Self.dragAdjustedFrame(
                windowFrame: window.frame,
                draggingFrame: dragging.frame,
                offsetFromDragging: offset
            )
        }
        return window.frame
    }

    /// Pure helper for deriving a drag-group member frame from the dragging
    /// window's frame plus stored relative offset. Used by runtime logic and tests.
    static func dragAdjustedFrame(windowFrame: NSRect, draggingFrame: NSRect, offsetFromDragging: NSPoint) -> NSRect {
        NSRect(
            origin: NSPoint(
                x: draggingFrame.origin.x + offsetFromDragging.x,
                y: draggingFrame.origin.y + offsetFromDragging.y
            ),
            size: windowFrame.size
        )
    }

    private func _computeEdgeOcclusionSegmentsImpl(for window: NSWindow) -> EdgeOcclusionSegments {
        let frame = edgeOcclusionFrame(for: window)
        let otherFrames = allWindows().compactMap { other in
            other === window ? nil : edgeOcclusionFrame(for: other)
        }
        return Self.computeEdgeOcclusionSegments(frame: frame, otherFrames: otherFrames, dockThreshold: dockThreshold)
    }

    /// Pure geometry helper for interval-based edge occlusion. Used by runtime logic and unit tests.
    static func computeEdgeOcclusionSegments(frame: NSRect, otherFrames: [NSRect], dockThreshold: CGFloat) -> EdgeOcclusionSegments {
        var top: [ClosedRange<CGFloat>] = []
        var bottom: [ClosedRange<CGFloat>] = []
        var left: [ClosedRange<CGFloat>] = []
        var right: [ClosedRange<CGFloat>] = []

        let width = frame.width
        let height = frame.height

        for other in otherFrames {
            let hOverlapMin = max(frame.minX, other.minX)
            let hOverlapMax = min(frame.maxX, other.maxX)
            let hOverlap = hOverlapMax > hOverlapMin

            let vOverlapMin = max(frame.minY, other.minY)
            let vOverlapMax = min(frame.maxY, other.maxY)
            let vOverlap = vOverlapMax > vOverlapMin

            if hOverlap {
                if abs(frame.maxY - other.minY) <= dockThreshold {
                    let start = max(0, hOverlapMin - frame.minX)
                    let end = min(width, hOverlapMax - frame.minX)
                    if end > start { top.append(start...end) }
                }
                if abs(frame.minY - other.maxY) <= dockThreshold {
                    let start = max(0, hOverlapMin - frame.minX)
                    let end = min(width, hOverlapMax - frame.minX)
                    if end > start { bottom.append(start...end) }
                }
            }

            if vOverlap {
                if abs(frame.maxX - other.minX) <= dockThreshold {
                    let start = max(0, vOverlapMin - frame.minY)
                    let end = min(height, vOverlapMax - frame.minY)
                    if end > start { right.append(start...end) }
                }
                if abs(frame.minX - other.maxX) <= dockThreshold {
                    let start = max(0, vOverlapMin - frame.minY)
                    let end = min(height, vOverlapMax - frame.minY)
                    if end > start { left.append(start...end) }
                }
            }
        }

        return EdgeOcclusionSegments(
            top: mergeOcclusionIntervals(top),
            bottom: mergeOcclusionIntervals(bottom),
            left: mergeOcclusionIntervals(left),
            right: mergeOcclusionIntervals(right)
        )
    }

    private static func mergeOcclusionIntervals(_ intervals: [ClosedRange<CGFloat>], epsilon: CGFloat = 0.5) -> [ClosedRange<CGFloat>] {
        guard !intervals.isEmpty else { return [] }
        let sorted = intervals.sorted { lhs, rhs in
            if lhs.lowerBound == rhs.lowerBound { return lhs.upperBound < rhs.upperBound }
            return lhs.lowerBound < rhs.lowerBound
        }

        var merged: [ClosedRange<CGFloat>] = [sorted[0]]
        for interval in sorted.dropFirst() {
            guard let last = merged.last else { continue }
            if interval.lowerBound <= last.upperBound + epsilon {
                let combined = last.lowerBound...max(last.upperBound, interval.upperBound)
                merged[merged.count - 1] = combined
            } else {
                merged.append(interval)
            }
        }
        return merged
    }

    /// Returns a CACornerMask indicating which corners should be sharp
    /// because an adjacent window actually reaches/covers that corner.
    /// Uses a per-notification-cycle cache so multiple observers share one computation.
    func computeSharpCorners(for window: NSWindow) -> CACornerMask {
        guard uiMode.controllerFamily == .nullPlayerModern else { return [] }
        let key = ObjectIdentifier(window)
        if let cached = sharpCornersCache[key] { return cached }
        let result = _computeSharpCornersImpl(for: window)
        sharpCornersCache[key] = result
        return result
    }

    private func _computeSharpCornersImpl(for window: NSWindow) -> CACornerMask {
        // Sharp corners apply only inside the center stack
        // (main/EQ/playlist/spectrum/waveform).
        // Side windows (library/projectM) keep rounded corners and do not force
        // sharp corners on center-stack windows where they meet.
        guard isDockableWindow(window) else { return [] }

        var sharp: CACornerMask = []
        let f = window.frame
        let t = dockThreshold
        for other in allWindows() where other !== window {
            guard isDockableWindow(other) else { continue }
            let o = other.frame
            let vOverlap = f.minY < o.maxY && f.maxY > o.minY
            let hOverlap = f.minX < o.maxX && f.maxX > o.minX
            // Window to the right
            if abs(f.maxX - o.minX) <= t && vOverlap {
                if o.minY <= f.minY + t { sharp.insert(.layerMaxXMinYCorner) }
                if o.maxY >= f.maxY - t { sharp.insert(.layerMaxXMaxYCorner) }
            }
            // Window to the left
            if abs(f.minX - o.maxX) <= t && vOverlap {
                if o.minY <= f.minY + t { sharp.insert(.layerMinXMinYCorner) }
                if o.maxY >= f.maxY - t { sharp.insert(.layerMinXMaxYCorner) }
            }
            // Window above (macOS Y-up: o.minY ≈ f.maxY)
            if abs(f.maxY - o.minY) <= t && hOverlap {
                if o.minX <= f.minX + t { sharp.insert(.layerMinXMaxYCorner) }
                if o.maxX >= f.maxX - t { sharp.insert(.layerMaxXMaxYCorner) }
            }
            // Window below
            if abs(f.minY - o.maxY) <= t && hOverlap {
                if o.minX <= f.minX + t { sharp.insert(.layerMinXMinYCorner) }
                if o.maxX >= f.maxX - t { sharp.insert(.layerMaxXMinYCorner) }
            }
        }
        return sharp
    }

    /// Get all managed windows
    private func allWindows() -> [NSWindow] {
        managedWindowRecords.compactMap { $0.window.isVisible ? $0.window : nil }
    }

    /// Get windows that participate in docking/snapping together (classic skin windows)
    private func dockableWindows() -> [NSWindow] {
        managedWindowRecords.compactMap { $0.centerStack && $0.window.isVisible ? $0.window : nil }
    }

    /// Get windows that can be used as snapping targets.
    /// Includes Library browser and ProjectM for side-docking.
    func snapTargetWindows() -> [NSWindow] {
        managedWindowRecords.compactMap { $0.snapTarget && $0.window.isVisible ? $0.window : nil }
    }

    /// Get windows that can participate in connected group dragging.
    /// Grouping is connection-based and does not depend on the main window being part of the group.
    private func groupMovableWindows() -> [NSWindow] {
        snapTargetWindows()
    }
    
    /// Check if a window participates in docking
    private func isDockableWindow(_ window: NSWindow) -> Bool {
        managedWindowRecords.contains { $0.window === window && $0.centerStack }
    }
    
    /// Get all visible windows
    func visibleWindows() -> [NSWindow] {
        return allWindows()
    }

    // MARK: - Mode-Dependent Window Teardown / Rebuild

    /// Controllers whose window layer depends on the active UI mode (classic vs. modern).
    /// This is the single source of truth for `teardownModeDependentWindows()`.
    ///
    /// It is intentionally **separate** from `allWindows()` / `dockableWindows()` /
    /// `snapTargetWindows()` — those encode docking/snap *capabilities* and are not
    /// interchangeable with "things to rebuild on a UI switch". The mode-independent
    /// `videoPlayerWindowController` and the DEBUG console are deliberately excluded:
    /// the video player must survive a switch (closing it stops playback / casts).
    private var modeDependentWindowControllers: [ModeDependentWindow] {
        ([mainWindowController,
          playlistWindowController,
          equalizerWindowController,
          plexBrowserWindowController,
          projectMWindowController]
            + CenterStackFeature.allCases.map { centerStackFeatureWindow($0).controller }).compactMap { $0 }
    }

    /// Tear down only the mode-dependent window layer, leaving audio, casting, the video
    /// player, and all application-level services untouched. After this returns, every
    /// mode-dependent controller is `nil` and its window is closed; callers rebuild via
    /// `recreateModeDependentLayout(_:)` (or the individual `show*()` paths).
    ///
    /// This is the central primitive proven by the DEBUG "Recreate Windows" action and
    /// reused by the live UI switch (PR4). It does **not** touch Compact Mode or the
    /// `modernUIEnabled` flag — that orchestration belongs to the caller.
    func teardownModeDependentWindows() {
        NSLog("WindowManager: teardownModeDependentWindows — begin")

        // End any in-flight drag so monitors and drag state never reference dead windows.
        if let dragging = draggingWindow {
            windowDidFinishDragging(dragging)
        }
        removeDragMouseUpMonitor()

        // Detach docked child-window relationships first: AppKit retains children through the
        // parent, and ordering the main window out orders its children out with it — which put
        // away a docked window the rebuild does not recreate (the standalone Equalizer Studio).
        if let mainWindow = mainWindowController?.window {
            for child in mainWindow.childWindows ?? [] {
                mainWindow.removeChildWindow(child)
            }
        }

        // 1 + 2: order out, then let each controller/root view release its own resources
        // (cancel tasks/timers, stop render loops, unregister observers + audio consumers).
        for controller in modeDependentWindowControllers {
            controller.window?.orderOut(nil)
            controller.prepareForUITeardown()
        }

        // 3: close() then nil the mode-dependent controllers. Preserve the video player.
        mainWindowController?.window?.close()
        mainWindowController = nil
        playlistWindowController?.window?.close()
        playlistWindowController = nil
        equalizerWindowController?.window?.close()
        equalizerWindowController = nil
        plexBrowserWindowController?.window?.close()
        plexBrowserWindowController = nil
        // The close() above fires windowWillClose, which caches the old-mode library frame.
        // Discard it so a classic frame can't leak onto the modern controller (or vice-versa);
        // classic/modern differ in coordinates/size. An open library that must survive the
        // switch is repositioned explicitly via recreateModeDependentLayout's snapshot frame.
        lastPlexBrowserFrame = nil
        lastPlexBrowserFrameWasDocked = false
        projectMWindowController?.window?.close()
        projectMWindowController = nil
        lastProjectMFrame = nil
        lastProjectMFrameWasDocked = false
        spectrumWindowController?.window?.close()
        spectrumWindowController = nil
        audioAnalysisWindowController?.window?.close()
        audioAnalysisWindowController = nil
        peppyMeterWindowController?.window?.close()
        peppyMeterWindowController = nil
        artWindowController?.window?.close()
        artWindowController = nil
        networkMonitorWindowController?.window?.close()
        networkMonitorWindowController = nil
        cavaWindowController?.window?.close()
        cavaWindowController = nil
        sonosWindowController?.window?.close()
        sonosWindowController = nil
        // Only the window goes: its jobs belong to `RipJobCenter` and keep running.
        ripWindowController?.window?.close()
        ripWindowController = nil
        lyricsWindowController?.window?.close()
        lyricsWindowController = nil
        waveformWindowController?.window?.close()
        waveformWindowController = nil

        // 4: clear drag/snap/dock state so stale ObjectIdentifier keys can't survive.
        draggingWindow = nil
        primedDragWindow = nil
        dockedWindowsToMove.removeAll()
        dockedWindowOffsets.removeAll()
        dockedWindowOriginalOrigins.removeAll()
        holdStartTime = nil
        dragMode = .pending
        highlightWasPosted = false

        // 5: synchronously flush the ObjectIdentifier-keyed geometry caches (otherwise new
        // controllers can collide with dead entries — these are normally only cleared on
        // layout-change notifications).
        adjacencyCache.removeAll(keepingCapacity: true)
        edgeOcclusionSegmentsCache.removeAll(keepingCapacity: true)
        sharpCornersCache.removeAll(keepingCapacity: true)
        // The same for the hosted-window interiors: a new window at a reused address must not
        // match a released one's.
        MainActor.assumeIsolated { hostedBorderLayout?.forgetAllWindows() }

        NSLog("WindowManager: teardownModeDependentWindows — complete")
    }

    /// Visibility + frame of a single mode-dependent window, captured before teardown.
    private struct UIWindowSnapshot {
        let visible: Bool
        let frame: NSRect
        /// Normal frame for position memory. Stores the full window frame for Library window
        /// restoration; nil for other window types.
        var normalFrame: NSRect?
    }

    /// Snapshot of the mode-dependent window layer, used to restore which windows were open
    /// (and where) after a teardown/rebuild.
    private struct ModeDependentLayoutSnapshot {
        var main: UIWindowSnapshot?
        var playlist: UIWindowSnapshot?
        var equalizer: UIWindowSnapshot?
        var library: UIWindowSnapshot?
        var projectM: UIWindowSnapshot?
        /// Captured only while open. The standalone Studio is not mode-dependent and survives a
        /// rebuild; a `.wal` frame hosting it does not.
        var equalizerStudio: UIWindowSnapshot?
        var centerStack: [CenterStackFeature: UIWindowSnapshot] = [:]
        /// Live ProjectM preset index, carried across the rebuild so the visualization stays on the
        /// exact preset the user was viewing rather than reverting to the saved startup default.
        var projectMPresetIndex: Int?
        /// The family the frames were taken in. A frame's size belongs to it (rule 1 of the
        /// size-isolation plan), so a rebuild in another family keeps only the position.
        var family: PlayerUIControllerFamily
    }

    /// Visibility comes from the canonical getters — the ones the session save uses — because a
    /// `.wal` or `.wmz` skin usually draws the playlist, equalizer and library itself, with no
    /// NullPlayer window to ask. The frame comes from whichever native window exists, `.zero` when
    /// the skin owns the surface (every `show*(at:)` ignores `.zero`).
    /// `countingHeld`: a window an AIMP Mini Player ordered out still counts as open, for a switch to
    /// another family, which carries it to that family's UI (the Mini Player does not come with it).
    private func captureModeDependentLayout(countingHeld: Bool = false) -> ModeDependentLayoutSnapshot {
        func snap(_ visible: Bool, _ window: NSWindow?, normalFrame: NSRect? = nil, frame: NSRect? = nil) -> UIWindowSnapshot? {
            guard visible || window != nil else { return nil }
            return UIWindowSnapshot(visible: visible, frame: frame ?? window?.frame ?? .zero, normalFrame: normalFrame)
        }
        func snap(_ window: NSWindow?) -> UIWindowSnapshot? { snap(window?.isVisible == true, window) }
        func held(_ window: NSWindow?) -> Bool {
            countingHeld && uiMode.controllerFamily == .aimp
                && (mainWindowController as? AIMPSkinMainWindowController)?.isHeldByMiniPlayer(window) == true
        }
        return ModeDependentLayoutSnapshot(
            // A shaped Plexamp player's window is its player with the room round it: the player is what a switch keeps.
            main: snap(mainWindowController?.window?.isVisible == true, mainWindowController?.window,
                       frame: plexampController?.frameForPersistence),
            playlist: snap(isPlaylistVisible || held(playlistWindowController?.window), playlistWindowController?.window),
            equalizer: snap(isEqualizerVisible || held(equalizerWindow), equalizerWindow),
            // Library stores its position frame for restoration after the rebuild.
            library: snap(isPlexBrowserVisible || held(plexBrowserWindowController?.window), plexBrowserWindowController?.window,
                          normalFrame: plexBrowserWindowController?.frameForPositionMemory),
            projectM: snap(isProjectMVisible || held(projectMWindowController?.window), projectMWindowController?.window
                ?? winampModernHostedController?.hostedWindow(ifMaterialized: .projectM)),
            // Held behind the Mini Player, the standalone Studio is open still (nil stays nil for a closed one).
            equalizerStudio: held(equalizerStudioWindow) ? snap(true, equalizerStudioWindow) : snap(shownEqualizerStudioWindow),
            centerStack: CenterStackFeature.allCases.reduce(into: [:]) { snapshots, feature in
                snapshots[feature] = snap(isCenterStackWindowVisible(feature) || held(centerStackWindow(feature)), centerStackWindow(feature))
            },
            projectMPresetIndex: restorableProjectMPresetIndex(),
            family: uiMode.controllerFamily
        )
    }

    private func restorableProjectMPresetIndex() -> Int? {
        if let controller = projectMWindowController, controller.isProjectMAvailable {
            let count = controller.presetCount
            let index = controller.currentPresetIndex
            if count > 0, index >= 0, index < count { return index }
        }
        if let visView = hostedProjectMView?.visualizationGLView, visView.isProjectMAvailable {
            let count = visView.projectMPresetCount
            let index = visView.projectMPresetIndex
            if count > 0, index >= 0, index < count { return index }
        }
        return nil
    }

    /// Where the main window goes when a live UI-mode switch rebuilds it — the same rule
    /// `AppStateManager.mainFrameForRestore` applies at launch, applied to the switch.
    ///
    /// Every family lays its main window out at its own base size: classic at
    /// `Skin.mainWindowSize * scale`, modern off `ModernSkinElements`, a `.wal` skin at whatever its
    /// own layout declares. Stamping the *outgoing* mode's whole frame onto the freshly created
    /// target-mode window therefore drew the incoming UI into a foreign box — switching Ebonite
    /// (197×297) → Classic left the 275×116 classic skin scaled down inside a 197×297 window. Only
    /// the UI Size re-apply in `performReloadUI` would have corrected it, and that runs only when
    /// the scale is not 100%, so at 100% nothing ever resized the window.
    ///
    /// Only the size is mode-specific. The **position** is the user's, so it survives: the snapshot's
    /// origin is kept and the incoming window's own size substituted, anchored at the same top-left —
    /// the corner `applyDoubleSize` anchors to.
    static func mainFrameForModeSwitch(outgoing: NSRect, ownSize: NSSize) -> NSRect {
        NSRect(x: outgoing.minX, y: outgoing.maxY - ownSize.height,
               width: ownSize.width, height: ownSize.height)
    }

    /// Rebuild the mode-dependent windows from a snapshot: the main window always returns,
    /// but callers may keep it ordered out for transitions where another surface replaces it
    /// temporarily (Compact Window). Each sub-window returns only if it was visible, restored
    /// to its captured frame.
    private func recreateModeDependentLayout(_ snapshot: ModeDependentLayoutSnapshot,
                                             revealMainWindow: Bool = true) {
        showMainWindow(reveal: revealMainWindow)
        if let main = snapshot.main, main.frame != .zero,
           let mainWindow = mainWindowController?.window {
            // The freshly created controller has already sized this window to the incoming mode's
            // own layout, so its current size is the one to keep.
            mainWindow.setFrame(
                Self.mainFrameForModeSwitch(outgoing: main.frame, ownSize: mainWindow.frame.size),
                display: true
            )
        }

        // **A window's size belongs to the family that drew it.** Across families a NullPlayer
        // window opens exactly as a fresh open in the new family would — its default size and
        // placement, which Original's stack and a `.wal` skin frame each decide their own way. The
        // whole frame carried an anemone-grown 498x278 analyser into Classic, and a Classic resize
        // back out into `.wmz` (measured 2026-09-27). A window that was not docked gets its position
        // back from `restoreDetachedWindowFrames`. Within one family — Recreate Windows, the Compact
        // Window round trip — the frame is the user's and is kept.
        let crossesFamily = snapshot.family != uiMode.controllerFamily
        func carried(_ frame: NSRect?) -> NSRect? { crossesFamily ? nil : frame }

        // Classic stacks main, EQ, playlist. A Classic skin's art often runs across all three as one
        // picture, so entering Classic from another family opens the EQ first and the playlist fresh
        // beneath it. Left to the carried frames, the playlist kept its frame under the main window and
        // the EQ opened under the playlist, splitting the art.
        if crossesFamily && uiMode.controllerFamily == .classic {
            if let equalizer = snapshot.equalizer, equalizer.visible { showEqualizer(at: nil) }
            if let playlist = snapshot.playlist, playlist.visible { showPlaylist(at: nil) }
        } else {
            if let playlist = snapshot.playlist, playlist.visible {
                showPlaylist(at: carried(playlist.frame))
            }
            if let equalizer = snapshot.equalizer, equalizer.visible {
                showEqualizer(at: carried(equalizer.frame))
            }
        }
        if let library = snapshot.library, library.visible {
            let normalFrame = library.normalFrame ?? library.frame
            showPlexBrowser(at: carried(normalFrame))
        }
        for feature in CenterStackFeature.allCases {
            if let window = snapshot.centerStack[feature], window.visible {
                centerStackFeatureWindow(feature).show(carried(window.frame))
            }
        }
        if let projectM = snapshot.projectM, projectM.visible {
            showProjectM(
                at: carried(projectM.frame),
                restoringPresetIndex: snapshot.projectMPresetIndex
            )
        }
        // Only a switch into or out of `.wal` moves the Studio between hosts: the rebuild tore down
        // the skin frame that hosted it, or the standalone must give way to the incoming skin's.
        if let studio = snapshot.equalizerStudio,
           snapshot.family == .winampModern || uiMode.controllerFamily == .winampModern {
            showEqualizerStudio(at: carried(studio.frame))
        }
        // An incoming `.wal` skin has opened its own containers at load (`default_visible`, or its
        // last state); close the ones the user had closed. A no-op outside `.wal`.
        restoreWinampModernSurfaceVisibility([
            .playlist: snapshot.playlist?.visible == true,
            .library: snapshot.library?.visible == true,
            .equalizer: snapshot.equalizer?.visible == true,
        ])

        pushCurrentPresentationStateToRecreatedWindows()

        if revealMainWindow {
            mainWindowController?.window?.makeKeyAndOrderFront(nil)
        } else {
            mainWindowController?.window?.orderOut(nil)
        }
        postWindowLayoutDidChange()
        updateDockedChildWindows()

        // The freshly rebuilt visualization window starts its CVDisplayLink, but the rapid
        // window reordering during recreate (main window made key last) fires an occlusion-state
        // change that pauses it (stoppedDueToOcclusion). Without an explicit kick the loop only
        // resumes once the user clicks the window. Re-pin the GL drawable and restart on the next
        // runloop, after AppKit's occlusion state has settled. Mirrors the fullscreen-transition path.
        if isProjectMVisible {
            DispatchQueue.main.async { [weak self] in
                self?.projectMWindowController?.resumeRenderingAfterWindowTransition()
            }
        }

        #if DEBUG
        // Log any visible orphaned windows that survived the rebuild
        var trackedWindows = Set<ObjectIdentifier>()
        for window in managedWindowRecords.map(\.window) + [debugWindowController?.window].compactMap({ $0 }) {
            trackedWindows.insert(ObjectIdentifier(window))
        }

        for window in NSApp.windows where window.isVisible {
            guard !trackedWindows.contains(ObjectIdentifier(window)) else { continue }
            guard window.identifier == Self.modeDependentWindowIdentifier else { continue }
            NSLog("WindowManager: DEBUG orphan survived rebuild class=%@",
                  NSStringFromClass(type(of: window)))
        }
        #endif
    }

    /// Re-seed freshly created windows with the current audio/video presentation state.
    /// `AudioEngine` is alive across the rebuild, so this is purely a display refresh —
    /// it does not start, stop, or seek playback.
    private func pushCurrentPresentationStateToRecreatedWindows() {
        let track = audioEngine.currentTrack
        mainWindowController?.updateTrackInfo(track)
        mainWindowController?.updatePlaybackState()
        mainWindowController?.updateTime(current: audioEngine.currentTime, duration: audioEngine.duration)
        updateWaveformTrack(track)
        updateWaveformTime(current: audioEngine.currentTime, duration: audioEngine.duration)
        reloadPlaylistViews()

        // If a video session is active, the video player survived teardown — restore its
        // title/state on the new main window instead of the audio track display.
        if isVideoActivePlayback, let title = videoPlayerWindowController?.currentTitle {
            mainWindowController?.updateVideoTrackInfo(
                title: title,
                artworkTrack: videoPlayerWindowController?.currentArtworkTrack
            )
            mainWindowController?.updatePlaybackState()
        }
    }

    #if DEBUG
    /// DEBUG-only proof-of-concept: tear down and rebuild the mode-dependent windows in the
    /// **same** UI mode (no `modernUIEnabled` flip, no runtime swap). This exercises the full
    /// AppKit teardown/rebuild cycle so leaks and lifecycle bugs surface before the live mode
    /// switch (PR4) layers mode-change semantics on top. Logs teardown/recreate timing.
    func debugRecreateModeDependentWindows() {
        NSLog("WindowManager: debugRecreateModeDependentWindows — start")
        // Compact Mode restores the underlying layout asynchronously on exit; defer the rebuild
        // until that completes so the snapshot captures the real windows and the re-enter is not
        // swallowed by the `.exiting` guard. Mirrors the production reloadUI path.
        if compactModeEnabled {
            // Same-mode rebuild: UI Size is not collapsed/re-applied here, so restore the snapshot
            // frames as-is (no 1x collapse — they'd never be re-scaled).
            let snapshot = modeDependentLayout(from: regularWindowSnapshot, collapsingScale: 1)
            let preSwitchSnapshot = regularWindowSnapshot
            exitCompactMode(restoreRegularWindows: false) { [weak self] in
                guard let self else { return }
                self.performDebugRecreateModeDependentWindows(snapshot: snapshot, reenterCompact: true)
                self.reapplyModeIndependentWindows(from: preSwitchSnapshot)
            }
        } else if compactWindowEnabled {
            let compactWindowMainWasVisible = mainWasVisibleBeforeCompactWindow
            exitCompactWindow(restoreMainWindow: false)
            performDebugRecreateModeDependentWindows(snapshot: captureModeDependentLayout(), reenterCompact: false,
                                                     reenterCompactWindow: true,
                                                     compactWindowTreatMainAsVisible: compactWindowMainWasVisible)
        } else {
            performDebugRecreateModeDependentWindows(snapshot: captureModeDependentLayout(), reenterCompact: false,
                                                     reenterCompactWindow: false)
        }
    }

    private func performDebugRecreateModeDependentWindows(snapshot: ModeDependentLayoutSnapshot, reenterCompact: Bool,
                                                         reenterCompactWindow: Bool = false,
                                                         compactWindowTreatMainAsVisible: Bool = false) {
        let t0 = CACurrentMediaTime()
        teardownModeDependentWindows()
        let tTorn = CACurrentMediaTime()
        recreateModeDependentLayout(snapshot, revealMainWindow: !reenterCompactWindow)
        if reenterCompact { enterCompactMode() }
        if reenterCompactWindow {
            enterCompactWindow(treatMainAsVisible: compactWindowTreatMainAsVisible)
        }
        let tDone = CACurrentMediaTime()

        NSLog("WindowManager: debugRecreateModeDependentWindows — teardown %.1fms, recreate %.1fms",
              (tTorn - t0) * 1000.0, (tDone - tTorn) * 1000.0)
    }
    #endif

    /// Switch the live UI to `targetMode` in-process, with **no app restart**.
    ///
    /// This is the production live-switch built on the same teardown/rebuild primitive proven
    /// by the DEBUG recreate action, with mode-change semantics layered on:
    ///   1. snapshot which mode-dependent windows are open (+ frames) and the Compact-Mode state;
    ///   2. `teardownModeDependentWindows()` — synchronous; its completion gates recreation;
    ///   3. persist the explicit target controller family between teardown and recreation;
    ///   4. `prepareUIRuntime(forModernUI:)` — target-mode runtime prep before any controller exists;
    ///   5. reprogram both EQ nodes to the target layout via canonical per-layout gains;
    ///   6. rebuild the menu bar (mode-dependent items);
    ///   7+8. recreate windows, restore visibility/frames, re-push presentation state, make the
    ///      new main window key (all inside `recreateModeDependentLayout`), then restore Compact Mode.
    ///
    /// Audio, casting, the video player, and all playback state survive untouched: `AudioEngine`
    /// is owned here (not by any window), so playlist / current track / seek / play-pause continue
    /// across the switch — audio state is deliberately *not* snapshotted or restored. No-op if the
    /// requested mode is already running.
    ///
    /// When Compact Mode is active the actual swap is deferred until compact teardown finishes, so callers that need to read the post-swap
    /// state (`uiMode`, `isRunningModernFamilyUI`) or rebuild window/skin state must pass
    /// `completion` — it runs after `performReloadUI`, on the main thread, in both the
    /// synchronous and deferred paths. It also fires when no switch is needed.
    func reloadUI(to targetMode: PlayerUIMode, completion: (() -> Void)? = nil) {
        guard targetMode.isAvailable else {
            NSLog("WindowManager: Ignoring switch to unavailable %@ UI", targetMode.displayName)
            completion?()
            return
        }
        guard PlayerUIMode.allowsAssignment(targetMode) else {
            NSLog("WindowManager: Ignoring switch to %@ UI because this edition is forced to %@",
                  targetMode.displayName,
                  AppPersistence.forcedUIMode?.displayName ?? "its configured mode")
            completion?()
            return
        }
        guard targetMode != uiMode else {
            completion?()
            return
        }
        NSLog("WindowManager: reloadUI — switching to %@ UI", targetMode.displayName)

        let restoreCompactWindow = compactWindowEnabled
        let compactWindowMainWasVisible = restoreCompactWindow && mainWasVisibleBeforeCompactWindow
        if restoreCompactWindow {
            exitCompactWindow(restoreMainWindow: false)
        }

        // If an enlarged UI size is active, collapse it to 1x in the *current* mode before the switch and
        // re-apply it in the target mode afterward (inside performReloadUI). The two UI systems
        // have different window geometry (and modern layout is driven by the global
        // ModernSkinElements.sizeMultiplier), so forcing the old mode's enlarged frames onto
        // freshly-created target-mode windows renders them distorted. Collapsing first lets each
        // mode drive its own tested 1x-to-target scaling. The 1x windows are torn down immediately, so
        // no flash is visible.
        //
        // Capture every auxiliary outside the visible main window's docking cluster before any
        // transition work. A non-100% UI Size collapse force-docks them into its canonical layout;
        // Compact Window also leaves the regular main hidden, so rebuild-time docking must not use
        // that inactive window as an anchor. Compact Mode hides every regular window, so derive its
        // frames from `regularWindowSnapshot`, which recorded detached state at entry.
        // The windows are drawn at `uiScaleLevel` (or, in a family that `drawsPixelArt`, a free scale),
        // which is what gets collapsed; the target mode gets the user's level, not one a `.wal` skin
        // asked for (B238), and never a free scale.
        let drawnScaleLevel = uiScaleLevel
        let drawnScale = classicScaleMultiplier
        let restoreScaleLevel = userUIScaleLevel
        let preservedDetachedFrames = compactModeEnabled
            ? detachedWindowFrames(from: regularWindowSnapshot)
            : captureDetachedWindowFrames()
        if drawnScaleLevel != .p100 || freeUIScale != nil { uiScaleLevel = .p100 }

        // Compact Mode hides the underlying regular window layout and restores it *asynchronously*
        // on exit. When in Compact Mode, derive the layout to rebuild from the pre-compact capture
        // (`regularWindowSnapshot`) rather than the live windows — they're still hidden, and
        // re-showing them would pull the user to whatever Space those `.managed` windows live on.
        // Defer the swap until the compact teardown completes so the re-enter sees
        // `compactModeState == .regular` instead of a no-op `.exiting` guard.
        if compactModeEnabled {
            let snapshot = modeDependentLayout(from: regularWindowSnapshot, collapsingScale: drawnScale)
            // The hidden mode-independent windows (app panels) survive teardown but were
            // hidden on compact entry and are not re-shown here. enterCompactMode() will re-capture
            // the snapshot from the live (still-hidden) windows, losing their visibility — so carry
            // their pre-switch state forward afterward. (The video player and debug console are
            // exempt from Compact Mode hiding and stay visible throughout.) See reapplyModeIndependentWindows(from:).
            let preSwitchSnapshot = regularWindowSnapshot
            exitCompactMode(restoreRegularWindows: false) { [weak self] in
                guard let self else { return }
                self.performReloadUI(to: targetMode, snapshot: snapshot, reenterCompact: true,
                                     reenterCompactWindow: false,
                                     restoreScaleLevel: restoreScaleLevel,
                                     preservedDetachedFrames: preservedDetachedFrames)
                self.reapplyModeIndependentWindows(from: preSwitchSnapshot)
                completion?()
            }
        } else {
            performReloadUI(to: targetMode, snapshot: captureModeDependentLayout(countingHeld: true), reenterCompact: false,
                            reenterCompactWindow: restoreCompactWindow,
                            compactWindowTreatMainAsVisible: compactWindowMainWasVisible,
                            restoreScaleLevel: restoreScaleLevel,
                            preservedDetachedFrames: preservedDetachedFrames)
            completion?()
        }
    }

    /// Frames of windows that `applyDoubleSize()` moves into its canonical docked layout. Captured
    /// before a UI Size collapse so detached positions can be restored after a UI-family switch.
    private struct DetachedWindowFrames {
        var equalizer: NSRect?
        var playlist: NSRect?
        var centerStack: [CenterStackFeature: NSRect] = [:]
        var library: NSRect?
        var projectM: NSRect?
    }

    /// Preserve only visible windows outside the active main-window layout. Windows docked to a
    /// visible main should be recomputed for the target family, while hidden windows have no
    /// on-screen position to carry forward.
    static func detachedFrameForSkinSwitch(
        _ frame: NSRect,
        isVisible: Bool,
        isDetached: Bool
    ) -> NSRect? {
        guard isVisible, isDetached else { return nil }
        return frame
    }

    static func isDetachedForSkinSwitch(
        isMainWindowVisible: Bool,
        isConnectedToMainWindow: Bool
    ) -> Bool {
        !isMainWindowVisible || !isConnectedToMainWindow
    }

    /// Capture only detached windows. A docked window is intentionally laid out against the
    /// target-mode stack by `applyDoubleSize()`; restoring its old-mode frame would fight that
    /// layout. A detached window has no docking geometry to recompute, so carry its exact frame.
    private func captureDetachedWindowFrames() -> DetachedWindowFrames {
        func detachedFrame(_ window: NSWindow?) -> NSRect? {
            guard let window else { return nil }
            return Self.detachedFrameForSkinSwitch(
                window.frame,
                isVisible: window.isVisible,
                isDetached: isDetachedFromMainWindow(window)
            )
        }
        return DetachedWindowFrames(
            equalizer: detachedFrame(equalizerWindow),
            playlist: detachedFrame(playlistWindowController?.window),
            centerStack: CenterStackFeature.allCases.reduce(into: [:]) { frames, feature in
                frames[feature] = detachedFrame(centerStackWindow(feature))
            },
            library: detachedFrame(plexBrowserWindowController?.window),
            projectM: detachedFrame(projectMWindowController?.window
                ?? winampModernHostedController?.hostedWindow(ifMaterialized: .projectM))
        )
    }

    /// Detached means outside the main window's transitive docking cluster. A floating group of
    /// auxiliary windows must remain floating together. When Compact Window is active the regular
    /// main window is hidden, so every visible auxiliary is detached from that inactive layout.
    private func isDetachedFromMainWindow(_ window: NSWindow) -> Bool {
        guard let mainWindow = mainWindowController?.window else { return true }
        guard window !== mainWindow else { return false }
        let isConnected = findDockedWindows(to: mainWindow).contains(where: { $0 === window })
        return Self.isDetachedForSkinSwitch(
            isMainWindowVisible: mainWindow.isVisible,
            isConnectedToMainWindow: isConnected
        )
    }

    /// Detached frames drawn from a Compact-Mode capture. The live windows are hidden in Compact
    /// Mode, so read each Compact-entry frame and carry only those that were detached then. Frames
    /// were captured at the active UI Size, matching the scale at which they are restored.
    private func detachedWindowFrames(from snapshot: CompactWindowSnapshot?) -> DetachedWindowFrames {
        guard let snapshot else { return DetachedWindowFrames() }
        func detachedFrame(_ w: WindowSnapshot?) -> NSRect? {
            guard let w else { return nil }
            return Self.detachedFrameForSkinSwitch(
                w.frame,
                isVisible: w.wasVisible,
                isDetached: w.wasDetached
            )
        }
        return DetachedWindowFrames(
            equalizer: detachedFrame(snapshot.equalizer),
            playlist: detachedFrame(snapshot.playlist),
            centerStack: snapshot.centerStack.compactMapValues(detachedFrame),
            library: detachedFrame(snapshot.library),
            projectM: detachedFrame(snapshot.projectM)
        )
    }

    /// `crossesFamily`: the frames were taken in another family. A window then keeps only its
    /// position — its size belongs to the family that drew it, and the rebuild has already opened
    /// it at this family's default. Without this, a detached window grown in `.wmz` (a `.wmz`-grown
    /// analyser is never docked) comes back at its grown size in the new family.
    private func restoreDetachedWindowFrames(_ frames: DetachedWindowFrames, crossesFamily: Bool = false) {
        let playlistWindow = playlistWindowController?.window
        let restorations: [(NSRect?, NSWindow?)] = [
            (frames.equalizer, equalizerWindow),
            (frames.playlist, playlistWindow),
        ] + CenterStackFeature.stackOrder.map {
            (frames.centerStack[$0], centerStackWindow($0))
        } + [
            (frames.library, plexBrowserWindowController?.window),
            (frames.projectM, projectMWindowController?.window),
        ]
        withProgrammaticWindowFrameChange {
            for (frame, window) in restorations {
                guard var frame, let window, window.isVisible else { continue }
                if crossesFamily {
                    let size = window.frame.size
                    frame = NSRect(x: frame.minX, y: frame.maxY - size.height, width: size.width, height: size.height)
                }
                window.setFrame(frame, display: true)
            }
        }
    }

    /// A Compact-Mode-preserving UI switch leaves hidden mode-independent app-owned panels
    /// hidden without re-showing them, then `enterCompactMode()`
    /// re-captures `regularWindowSnapshot` from those still-hidden windows — recording them as not
    /// visible and dropping `additionalWindows`. Carry those fields forward from the pre-switch
    /// capture so a later Compact-Mode exit restores them. The mode-dependent fields in the fresh
    /// capture are correct (rebuilt then captured) and are left untouched. (The video player and
    /// debug console are exempt from Compact Mode hiding, so they need no carry-forward.)
    private func reapplyModeIndependentWindows(from previous: CompactWindowSnapshot?) {
        guard let previous, regularWindowSnapshot != nil else { return }
        // The video player and debug console are exempt from Compact Mode hiding, so they need
        // no carry-forward; only additional app windows are hidden and must be preserved.
        regularWindowSnapshot?.additionalWindows = previous.additionalWindows
    }

    /// Build a mode-dependent layout snapshot from a Compact-Mode capture, so the live UI switch
    /// can rebuild the regular windows without first re-showing them. Falls back to a live capture
    /// if no Compact snapshot exists.
    private func modeDependentLayout(from snapshot: CompactWindowSnapshot?,
                                     collapsingScale: CGFloat) -> ModeDependentLayoutSnapshot {
        guard let snapshot else { return captureModeDependentLayout() }

        // The regular windows were snapshotted at Compact-Mode *entry*, so their frames still carry
        // the enlarged UI scale if it was active. performReloadUI re-applies that scale after the
        // rebuild, and applyDoubleSize scales the relative-sized stack/side windows off their
        // *current* frame. Collapse those frames back to 1x here so the re-apply lands once, matching the non-Compact path
        // (which captures its frames *after* the 1x collapse). Main and EQ use absolute target sizes
        // in applyDoubleSize, so they are left untouched.
        let inverse: CGFloat = 1.0 / collapsingScale
        func collapsed(_ rect: NSRect?) -> NSRect? {
            guard var rect else { return nil }
            rect.size.width *= inverse
            rect.size.height *= inverse
            return rect
        }
        func conv(_ w: WindowSnapshot?) -> UIWindowSnapshot? {
            guard let w else { return nil }
            return UIWindowSnapshot(visible: w.wasVisible, frame: w.frame,
                                    normalFrame: w.normalFrame)
        }
        func convScaled(_ w: WindowSnapshot?) -> UIWindowSnapshot? {
            guard let w else { return nil }
            return UIWindowSnapshot(visible: w.wasVisible, frame: collapsed(w.frame) ?? w.frame,
                                    normalFrame: collapsed(w.normalFrame))
        }
        return ModeDependentLayoutSnapshot(
            main: conv(snapshot.main),
            playlist: convScaled(snapshot.playlist),
            equalizer: conv(snapshot.equalizer),
            library: convScaled(snapshot.library),
            projectM: convScaled(snapshot.projectM),
            centerStack: snapshot.centerStack.compactMapValues(convScaled),
            projectMPresetIndex: restorableProjectMPresetIndex(),
            family: uiMode.controllerFamily
        )
    }

    /// The actual mode-dependent window swap. Runs synchronously when not in Compact Mode, or as
    /// the `exitCompactMode` completion when it was — see `reloadUI(to:)`.
    private func performReloadUI(to targetMode: PlayerUIMode, snapshot: ModeDependentLayoutSnapshot, reenterCompact: Bool,
                                 reenterCompactWindow: Bool = false,
                                 compactWindowTreatMainAsVisible: Bool = false,
                                 restoreScaleLevel: UIScaleLevel,
                                 preservedDetachedFrames: DetachedWindowFrames) {
        let t0 = CACurrentMediaTime()
        teardownModeDependentWindows()
        let tTorn = CACurrentMediaTime()
        let crossesFamily = targetMode.controllerFamily != uiMode.controllerFamily

        // Persist the mode before recreate — show*() reads it to choose controllers.
        uiMode = targetMode
        // Windowshade mode is Classic's and is not carried across a switch: back in Classic, its windows open full.
        if crossesFamily { classicFullHeights = [:] }

        prepareUIRuntime(for: targetMode)
        audioEngine.applyEQLayout(forModernUI: targetMode.usesModernEQLayout)
        (NSApp.delegate as? AppDelegate)?.rebuildMainMenu()

        recreateModeDependentLayout(snapshot, revealMainWindow: !reenterCompactWindow)

        // Re-apply UI size (collapsed to 1x in reloadUI before the switch) now that the target-mode
        // windows exist. This must happen *before* enterCompactMode() so the compact capture records
        // the enlarged regular layout, not a 1x one. Then restore every auxiliary that was outside
        // the active main-window cluster; this also covers Compact Window, where main is hidden.
        if restoreScaleLevel != .p100 {
            uiScaleLevel = restoreScaleLevel.offered(by: targetMode.controllerFamily)
        }
        // Entering `.wal` from another family: the skin opened its own windows while it loaded, against
        // a player not yet at its frame, so they sat at the screen's left edge. Lay them out now, as
        // launch does once it has settled.
        // The scene sweep also lays out the native fallback windows just placed above (playlist, library),
        // so it cannot hand one's slot to a skin window.
        if crossesFamily && targetMode.controllerFamily == .winampModern, let player = mainWindowController?.window {
            arrangeWinampModernScene(player: player)
        }
        // A detached Equalizer was opened into the Classic column's slot under main; the restore moves it
        // away, so the slot it vacated is closed and the docked windows beneath it move up. The slot closes
        // first: it selects windows by their geometry, and a restored detached window must not be shifted.
        let vacatedEqualizerSlot = crossesFamily && uiMode.controllerFamily == .classic
            && preservedDetachedFrames.equalizer != nil ? equalizerWindow?.frame : nil
        if let vacatedEqualizerSlot, let equalizer = equalizerWindow {
            closeClassicEqualizerSlot(vacatedEqualizerSlot, equalizer: equalizer)
        }
        restoreDetachedWindowFrames(preservedDetachedFrames, crossesFamily: crossesFamily)
        // The rebuild linked windows that were docked at their temporary layout; the restore may have
        // moved them apart, so the links are recomputed. Links only: a full `updateDockedChildWindows()`
        // would refit a restored detached Library or ProjectM that sits within the dock threshold of a
        // hidden main window (Compact Window), and overwrite its restored frame.
        relinkDockedChildWindows()
        // Sonique holds the Equalizer's open until its skin is up, so the restore above found no window:
        // its place waits behind that open. A skin whose drawer is the equaliser has none to move.
        if crossesFamily, targetMode.controllerFamily == .sonique, let equalizer = preservedDetachedFrames.equalizer {
            _ = skinSurfaceRouter?.deferUntilSkinLoads(.equalizer) { [weak self] in
                self?.restoreDetachedWindowFrames(DetachedWindowFrames(equalizer: equalizer), crossesFamily: true)
                self?.relinkDockedChildWindows()
            }
        }

        // Restore Compact Mode last so it captures the freshly rebuilt window set, not stale state.
        if reenterCompact { enterCompactMode() }
        if reenterCompactWindow {
            enterCompactWindow(treatMainAsVisible: compactWindowTreatMainAsVisible)
        }
        let tDone = CACurrentMediaTime()

        NSLog("WindowManager: reloadUI — teardown %.1fms, recreate %.1fms (now %@ UI)",
              (tTorn - t0) * 1000.0, (tDone - tTorn) * 1000.0, targetMode.displayName)
    }

    /// Prepare mode-specific runtime state *before* target-mode controllers are created.
    /// Mirrors the startup branches in `AppDelegate.applicationDidFinishLaunching`: load the
    /// preferred modern skin when entering modern; reset classic spectrum transparent-background
    /// defaults when entering classic. The classic `currentSkin` is loaded once at init and
    /// survives across switches, so no classic skin reload is needed here.
    private func prepareUIRuntime(for targetMode: PlayerUIMode) {
        if targetMode.controllerFamily.hostsForeignSkin {
            // Entering `.wal` / `.wmz` / Audion is a skin change for the shared Spectrum window profile key,
            // which still holds whatever Classic ("Purple Neon") or Original left there. Forget the
            // skin it was matched for, so the skin's own match is written once its style resolves.
            VisClassicProfileMatcher.forgetAppliedSkin(for: [.spectrumWindow])
        }
        if targetMode.controllerFamily.bringsOwnRuntime {
            // WMP and Audion runtime state is loaded by its dedicated controller. Do not consult or mutate
            // Classic/Original skin engines, modern engines, or their appearance bridges here.
            return
        }
        if let family = targetMode.modernSkinFamily {
            // Modern window sizes are derived from this global multiplier, so pin it to the
            // current UI Size state before any modern controller is created — otherwise a
            // stale value left over from a previous modern session would create the windows
            // at the wrong scale. reloadUI collapses uiScaleLevel to 1x before switching, so
            // this is normally 1.0 here; UI Size is re-applied via applyDoubleSize afterward.
            ModernSkinElements.applySizeMultiplier(uiScaleLevel.scaleFactor)
            // `.familyEntry`: the incoming skin replaces the shared vis_classic profile keys (which
            // would otherwise leak e.g. Classic's "Purple Neon" into a modern skin), and keeps the
            // family's own main-window mode. See `ModernSkinLoadReason`.
            ModernSkinEngine.shared.loadPreferredSkin(for: family, reason: .familyEntry)
        } else if targetMode.controllerFamily == .classic {
            if currentSkin == nil { loadDefaultSkin() }
            UserDefaults.standard.set(false, forKey: VisClassicBridge.PreferenceScope.spectrumWindow.transparentBgKey)
            UserDefaults.standard.set(false, forKey: VisClassicBridge.PreferenceScope.mainWindow.transparentBgKey)
            // Entering classic is also a skin change: re-apply classic's own vis_classic
            // defaults ("Purple Neon") so the shared, window-scoped profile keys don't
            // retain the outgoing modern skin's profile (e.g. "Lavender Pink Tips").
            writeClassicVisualizationDefaultKeys(for: .all)
            // Cava's skin-owned appearance is shared across UIs; entering modern/metal resets
            // it via configureSkinDependencies, but the classic branch doesn't reload a skin,
            // so reset it here too. Otherwise a modern-picked gradient or transparent Cava
            // background survives into an unrelated UI family.
            CavaSettings.resetAppearanceForSkinChange()
        }

        // The vis_classic bridges are cached on WindowManager and survive UI-family
        // switches, so the incoming family's defaults (written just above) must be pushed
        // into the live bridges explicitly. The one-shot .visClassicProfileCommand reload
        // is dropped when a window isn't visible mid-rebuild (and the dedicated spectrum
        // window has no self-resync), so fully rehydrate both scoped bridges directly here —
        // visibility-independent — before the target controllers are created.
        resyncCachedVisClassicBridgesToScopedSettings()
    }

    /// Fully rehydrate cached, window-scoped vis_classic bridges from persisted state.
    /// Profile, fit-to-width, and the C++ transparent-background option are independent;
    /// reloading only the profile leaves transparent rendering stale across UI switches.
    private func resyncCachedVisClassicBridgesToScopedSettings() {
        mainWindowVisClassicBridge?.reloadPersistedSettings()
        sharedVisClassicBridge?.reloadPersistedSettings()
    }

    /// Miniaturize all visible, managed player windows.
    /// Windows not docked to the main window go first; the main window goes last and
    /// carries its docked group with it through the coordinated-miniaturize path.
    func miniaturizeAllManagedWindows() {
        let windowsToMiniaturize = visibleWindows().filter { !$0.isMiniaturized }
        guard !windowsToMiniaturize.isEmpty else { return }

        // AppKit ignores `miniaturize` on a window whose mask lacks `.miniaturizable`, and several
        // `.borderless` windows (Sonos Rooms, Original's auxiliary windows) are built without it.
        // On a borderless window the flag draws nothing; it only lets the window into the Dock.
        for window in windowsToMiniaturize where !window.styleMask.contains(.miniaturizable) {
            window.styleMask.insert(.miniaturizable)
        }

        let mainWindow = mainWindowController?.window
        let mainIsVisible = mainWindow.map { main in windowsToMiniaturize.contains { $0 === main } } ?? false
        let dockedToMain = mainIsVisible ? mainWindow.map(findDockedWindows(to:)) ?? [] : []

        // A window docked to the main window rides into the Dock as its child (see
        // `attachDockedWindowsForMiniaturize`). Every other window goes first: a `miniaturize`
        // sent while the main window's own animation is running is dropped.
        let companions = windowsToMiniaturize.filter { window in
            window !== mainWindow && window.parent !== mainWindow
                && !dockedToMain.contains(where: { $0 === window })
        }
        isMinimizingAll = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            self?.isMinimizingAll = false
        }
        for window in companions {
            window.miniaturize(nil)
        }

        if mainIsVisible {
            minimizeAllCompanionWindows = companions
            minimizeAllMainWindowReachedDock = false
            if let observer = minimizeAllMainWindowObserver {
                NotificationCenter.default.removeObserver(observer)
            }
            minimizeAllMainWindowObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didMiniaturizeNotification, object: mainWindow, queue: .main
            ) { [weak self] _ in
                guard let self else { return }
                self.minimizeAllMainWindowReachedDock = true
                self.isMinimizingAll = false
                if let observer = self.minimizeAllMainWindowObserver {
                    NotificationCenter.default.removeObserver(observer)
                    self.minimizeAllMainWindowObserver = nil
                }
            }
            mainWindow?.miniaturize(nil)
        }
    }

    /// Bring back the windows Minimize All sent to the Dock beside the main window, so one restore
    /// undoes it. A window already restored from its own Dock tile is skipped.
    func restoreMinimizeAllCompanions(mainWindow: NSWindow) {
        guard mainWindow === mainWindowController?.window,
              minimizeAllMainWindowReachedDock else { return }
        minimizeAllMainWindowReachedDock = false
        let companions = minimizeAllCompanionWindows
        minimizeAllCompanionWindows.removeAll()
        for window in companions where window.isMiniaturized {
            window.deminiaturize(nil)
        }
    }
    
    // MARK: - Coordinated Miniaturize
    
    /// Update persistent child window relationships so docked windows follow the
    /// main window when it moves across macOS Spaces.
    func updateDockedChildWindows() {
        guard mainWindowController?.window != nil else { return }
        refitDockedPlexBrowserToVerticalStack()
        refitDockedProjectMToVerticalStack()
        relinkDockedChildWindows()
    }

    /// The child-link half of `updateDockedChildWindows()`, without the refits that move a docked
    /// Library or ProjectM. For a caller that has just restored frames it must not disturb.
    func relinkDockedChildWindows() {
        guard let mainWindow = mainWindowController?.window else { return }
        let docked = findDockedWindows(to: mainWindow)

        // Remove children that are no longer docked — except the window's drop shadow, which is a
        // child of it for as long as it is on screen and would otherwise be stripped on the first
        // drag and left behind on the desktop. A `.wal` backdrop is the same: its glue keeps it a
        // child below the player (B390), and stripping it put the visualization on top of the skin.
        for child in mainWindow.childWindows ?? [] {
            if child is SkinShadowWindow { continue }
            if (child as? WinampModernSkinWindow)?.isGluedBackdrop == true { continue }
            if !docked.contains(child) {
                mainWindow.removeChildWindow(child)
            }
        }

        // Add newly docked children
        let existingChildren = Set(mainWindow.childWindows?.map { ObjectIdentifier($0) } ?? [])
        for window in docked {
            if !existingChildren.contains(ObjectIdentifier(window)) {
                mainWindow.addChildWindow(window, ordered: .above)
            }
        }
    }

    /// Temporarily attach all docked windows as child windows of the main window
    /// so they animate together into the dock as a group.
    /// Called from windowWillMiniaturize (before the animation starts).
    func attachDockedWindowsForMiniaturize(mainWindow: NSWindow) {
        let docked = findDockedWindows(to: mainWindow)
        coordinatedMiniaturizedWindows = docked
        for window in docked {
            // Only add if not already a child window
            if !(mainWindow.childWindows?.contains(window) ?? false) {
                mainWindow.addChildWindow(window, ordered: .above)
            }
        }
    }
    
    /// Remove child window relationships after the main window is restored from dock,
    /// so windows become independent again for normal docking/dragging behavior.
    /// Called from windowDidDeminiaturize.
    func detachDockedWindowsAfterDeminiaturize(mainWindow: NSWindow) {
        for window in coordinatedMiniaturizedWindows {
            mainWindow.removeChildWindow(window)
        }
        coordinatedMiniaturizedWindows.removeAll()
        // Reinstate persistent docked-child relationships for Spaces following
        updateDockedChildWindows()
        restoreMinimizeAllCompanions(mainWindow: mainWindow)
    }
}
