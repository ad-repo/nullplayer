import AppKit
import UniformTypeIdentifiers

/// The Sonique-mode main window: one borderless window in three modes, as Sonique's own. Loads the
/// selected `.sgf` off the main thread and shows it through `SoniqueSkinMainView`; with none
/// selected, or one that fails to load, it shows NullPlayer's default Sonique skin, which is the
/// family's unskinned fallback (decision record § *Omitted entries and the default skin*). The
/// window's size is the mode's canvas times the UI scale; a mode switch, a reload or a restored
/// frame keeps its top-left corner.
final class SoniqueSkinMainWindowController: NSWindowController, MainWindowProviding, NSWindowDelegate {
    static let modeKey = "soniqueSkinMode"
    static let splineTensionKey = "soniqueSplineTension"
    /// The window's size until the first skin is presented, which sizes it to its mode.
    static let placeholderSize = NSSize(width: 400, height: 300)

    private let importer = SoniqueSkinImporter()
    private let skinView = SoniqueSkinMainView()
    let skinLoad = SkinLoadTask()
    private var uiScale: CGFloat = 1
    /// The `.sgf` on screen, nil while the default skin stands in.
    private(set) var loadedSkinURL: URL?
    /// NullPlayer's own windows, coloured from the skin on screen (`SoniqueSkinPalette`).
    private(set) var surfaceStyle = unskinnedSurfaceStyle
    static let unskinnedSurfaceStyle = SoniqueSkinPalette.windowStyle(for: .defaultSkin)
    /// Whether the sliders are seen on the skin's open drawer (`SoniqueSkin.drawsEqualizer`).
    private var drawerShowsEqualizer = false
    private var equalizerObserver: NSObjectProtocol?
    /// Small mode's blinkers, so a spectrum frame redraws only when they change.
    private var blinkersLit = false

    var mode: SoniqueSkin.Mode {
        get { skinView.state.mode }
        set {
            guard newValue != skinView.state.mode else { return }
            skinView.state.mode = newValue
            UserDefaults.standard.set(newValue.rawValue, forKey: Self.modeKey)
            fitWindow()
        }
    }

    init() {
        let window = SkinnedBorderlessWindow(contentRect: NSRect(origin: .zero, size: Self.placeholderSize),
                                      styleMask: [.borderless], backing: .buffered, defer: false)
        window.backgroundColor = .clear
        window.isOpaque = false
        // The skin casts its own, from what it draws (`SoniqueSkinMainView`).
        window.hasShadow = false
        window.isMovableByWindowBackground = false
        window.title = "NullPlayer — Sonique"
        window.setAccessibilityIdentifier("SoniqueSkinMainWindow")
        window.center()
        super.init(window: window)
        window.delegate = self
        window.contentView = skinView
        skinView.state.mode = UserDefaults.standard.string(forKey: Self.modeKey).flatMap(SoniqueSkin.Mode.init(rawValue:)) ?? .navigator
        skinView.onCommand = { [weak self] control in MainActor.assumeIsolated { self?.perform(control) } }
        skinView.state.splineTension = UserDefaults.standard.object(forKey: Self.splineTensionKey) as? Bool ?? true
        skinView.onEqualizer = { [weak self] values, moved in
            MainActor.assumeIsolated { SoniqueSkinAudioEngineHost.setEqualizer(values, moved: moved, WindowManager.shared.audioEngine) }
            self?.refreshHostState()
        }
        skinView.onDial = { [weak self] control, value in
            MainActor.assumeIsolated { SoniqueSkinAudioEngineHost.setDial(control, to: value, WindowManager.shared.audioEngine) }
            self?.refreshHostState()
        }
        skinView.onMode = { [weak self] mode in self?.mode = mode }
        skinView.onOutlineChange = { [weak window] in window?.invalidateSkinShadowShape("drawer") }
        // A preset, or the equaliser turned on or off, from anywhere: with nothing playing no other update comes.
        equalizerObserver = NotificationCenter.default.addObserver(
            forName: .eqChangedOutsideEqualizer, object: nil, queue: .main
        ) { [weak self] _ in self?.refreshHostState() }
        reloadSelectedSkin()
    }

    deinit { equalizerObserver.map(NotificationCenter.default.removeObserver) }

    required init?(coder: NSCoder) { nil }

    // MARK: - Choosing a skin (`SkinFileMainWindow`)

    var skinSelection: SkinSelection { importer.selection }
    func selectedSkinURL() throws -> URL? { try importer.selectedSkinURL() }
    static func loadSkin(at url: URL) async throws -> SoniqueSkin { try await SoniqueSkinLoader.load(file: url) }

    func importFromPanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.allowedContentTypes = [UTType(filenameExtension: "sgf") ?? .data]
        panel.message = "Select a Sonique skin (.sgf)"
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
    func present(_ shown: (skin: SoniqueSkin, url: URL)?, error: Error?) {
        if let shown {
            NSLog("SoniqueSkin: loaded '%@' (%d findings)", shown.url.lastPathComponent, shown.skin.findings.count)
        }
        if let error { NSLog("SoniqueSkin: %@", "\(error)") }
        let skin = shown?.skin ?? .defaultSkin
        loadedSkinURL = shown?.url
        let style = SoniqueSkinPalette.windowStyle(for: skin)
        if style != surfaceStyle {
            surfaceStyle = style
            NotificationCenter.default.post(name: .hostedSurfaceStyleDidChange, object: nil)
        }
        skinView.skin = skin
        drawerShowsEqualizer = skin.drawsEqualizer
        fitWindow()
        refreshHostState()
    }

    func applyUIScale(_ scale: CGFloat) {
        uiScale = max(0.1, scale)
        skinView.uiScale = uiScale
        fitWindow()
    }

    func mainWindowSize(atScale scale: CGFloat) -> NSSize? {
        guard let scene = skinView.scene else { return nil }
        return NSSize(width: CGFloat(scene.width) * scale, height: CGFloat(scene.height) * scale)
    }

    /// Sizes the window to the mode at the current scale, holding its top-left corner.
    private func fitWindow() {
        guard let window, let size = mainWindowSize(atScale: uiScale) else { return }
        let topLeft = NSPoint(x: window.frame.minX, y: window.frame.maxY)
        window.setContentSize(size)
        window.setFrameTopLeftPoint(topLeft)
        window.invalidateSkinShadowShape("fit")
    }

    // MARK: - The equaliser: the audio enhancement screen and the drawer

    /// Whether the equaliser is on screen: in the navigator, its audio enhancement screen or an open
    /// drawer with the sliders on it.
    var isEqualizerShowing: Bool {
        mode == .navigator && (skinView.state.navScreen == .audio || (skinView.state.navDrawerOpen && drawerShowsEqualizer))
    }

    /// NullPlayer's Equalizer request, answered with the audio enhancement screen and the drawer, which are
    /// this family's equaliser (decision record § *Auxiliary-window policy*). A toggle goes to the
    /// navigator first; a show is the restore path, which never changes the mode the user left.
    func revealEqualizer(toggle: Bool) {
        if toggle {
            if isEqualizerShowing {
                var state = skinView.state
                state.navDrawerOpen = false
                if state.navScreen == .audio { state.navScreen = .menu }
                skinView.state = state
                return
            }
            mode = .navigator
        }
        if mode == .navigator, !isEqualizerShowing { showAudioScreen() }
    }

    /// The screen, with the drawer slid out under it, as Sonique's audio controls shows them.
    private func showAudioScreen() {
        var state = skinView.state
        state.navScreen = .audio
        state.navDrawerOpen = true
        skinView.state = state
        refreshHostState()
    }

    private func presetMenu(for engine: AudioEngine) -> NSMenu {
        let menu = NSMenu(), current = engine.matchingEQPreset()?.id
        for preset in EQPreset.allPresets {
            let item = ClosureMenuItem(title: preset.name) { SoniqueSkinAudioEngineHost.choose(preset, engine) }
            item.state = preset.id == current ? .on : .off
            menu.addItem(item)
        }
        return menu
    }

    // MARK: - Controls

    /// Every press, in one place (decision record § *Control mapping*). The mode jumps and minimise
    /// are the window's; mid mode's nav button goes to the navigator, its vis window to visual mode
    /// and its song window to the Playlist Editor, as the menu screen's items do. Play is Sonique's
    /// play/stop toggle; pause resumes a paused track (help `02.htm`).
    @MainActor
    private func perform(_ control: SoniqueSkinControl) {
        let engine = WindowManager.shared.audioEngine
        switch control {
        case .ball(.modeUp): mode = mode == .small ? .mid : .navigator
        case .ball(.modeUpTwice), .navButton: mode = .navigator
        // Back from the audio enhancement screen takes the drawer in with it, as Sonique does.
        case .ball(.back):
            var state = skinView.state
            if state.navScreen == .audio { state.navDrawerOpen = false }
            state.navScreen = .menu
            skinView.state = state
        case .vis, .menu(.visualMode):
            mode = .navigator
            skinView.state.navScreen = .visualMode
        case .songInfo, .menu(.playlist): WindowManager.shared.togglePlaylist()
        case .menu(.library): WindowManager.shared.toggleMediaLibrary()
        case .menu(.setup):
            skinView.popUp(ContextMenuBuilder.buildMenu(includeOutputDevices: false, includeRepeatShuffle: false), under: control)
        case .menu(.audio): showAudioScreen()
        case .audio(.enabled): engine.setEQEnabled(!engine.isEQEnabled())
        case .audio(.tension):
            skinView.state.splineTension.toggle()
            UserDefaults.standard.set(skinView.state.splineTension, forKey: Self.splineTensionKey)
        case .audio(.presets), .audio(.presetName): skinView.popUp(presetMenu(for: engine), under: control)
        case .audio(.reset): EQPreset.flat.apply(to: engine)
        case .audio(.previousPreset): SoniqueSkinAudioEngineHost.stepEQPreset(by: -1, engine)
        case .audio(.nextPreset): SoniqueSkinAudioEngineHost.stepEQPreset(by: 1, engine)
        case .menu(.spectrum): WindowManager.shared.toggleSpectrum()
        case .menu(.peppyMeter): WindowManager.shared.togglePeppyMeter()
        case .menu(.art): WindowManager.shared.toggleArt()
        case .menu(.waveform): WindowManager.shared.toggleWaveform()
        case .menu(.skins): skinView.popUp(ContextMenuBuilder.buildSoniqueSkinsMenu(), under: control)
        case .menu(.history): WindowManager.shared.showLibraryHistory()
        case .menu(.about): (NSApp.delegate as? AppDelegate)?.showAbout()
        case .ball(.modeDown): mode = mode == .navigator ? .mid : .small
        case .ball(.modeDownTwice): mode = .small
        case .ball(.minimize): window?.miniaturize(nil)
        // NullPlayer has no help book; its About panel is the nearest thing.
        case .ball(.help): (NSApp.delegate as? AppDelegate)?.showAbout()
        case .ball(.close): NSApp.terminate(nil)
        case .play: engine.state == .playing ? engine.stop() : engine.play()
        case .pause: engine.state == .paused ? engine.play() : engine.pause()
        case .prev: engine.previous()
        case .next: engine.next()
        case .eject: MenuActions.shared.openFile()
        case .shuffle: engine.shuffleEnabled.toggle()
        case .repeatButton: engine.repeatEnabled.toggle()
        case .drawerTab: skinView.state.navDrawerOpen.toggle()
        // The rocker (S17): on the visual mode screen it steps the effect, as ⌘↓/⌘↑ do; anywhere
        // else it pages the Playlist Editor when that is open. Sonique paged its display with it.
        case .up, .down:
            let step = control == .down ? 1 : -1
            if skinView.state.navScreen == .visualMode {
                SkinEffectSelection.sonique.step(by: step)
            } else if let playlist = WindowManager.shared.playlistWindowController, playlist.window?.isVisible == true {
                playlist.page(by: step)
            }
        // The dials and the shuttle turn by dragging (`onDial`); the rings do nothing yet.
        case .volume, .amp, .balance, .pitch, .eqSlider, .eqPoint, .shuttle, .songRing, .listRing: break
        }
        refreshHostState()
    }

    // MARK: - Host state

    private func refreshHostState() {
        skinView.state.host = MainActor.assumeIsolated {
            SoniqueSkinAudioEngineHost.snapshot(WindowManager.shared.audioEngine, blinkersLit: blinkersLit)
        }
    }

    func updateTrackInfo(_ track: Track?) { refreshHostState() }
    func updateVideoTrackInfo(title: String, artworkTrack: Track?) {}
    func clearVideoTrackInfo() {}
    func updateTime(current: TimeInterval, duration: TimeInterval) { refreshHostState() }
    func updatePlaybackState() { refreshHostState() }

    func updateSpectrum(_ levels: [Float]) {
        skinView.updateSpectrum(levels)
        guard mode == .small else { return }
        let lit = (levels.prefix(4).max() ?? 0) > 0.6
        guard lit != blinkersLit else { return }
        blinkersLit = lit
        refreshHostState()
    }

    func skinDidChange() {}
    func windowVisibilityDidChange() {}

    func prepareForUITeardown() {
        skinLoad.cancel()
    }

    // MARK: - Window delegate

    func windowDidMove(_ notification: Notification) {
        guard let window else { return }
        WindowManager.shared.applySnappedPosition(window, to: WindowManager.shared.windowWillMove(window, to: window.frame.origin))
    }
}

/// The audio enhancement screen and the drawer answer every Equalizer show and toggle in every skin, so NullPlayer's EQ
/// window never opens in this family. The playlist and the library stay NullPlayer's windows.
extension SoniqueSkinMainWindowController: SkinSurfaceRouter {
    func drawsSurface(_ surface: SkinSurface) -> Bool { surface == .equalizer }

    func isShowingSurface(_ surface: SkinSurface) -> Bool { surface == .equalizer && isEqualizerShowing }

    /// Neither has a window of its own, so `restoredFrame` is ignored.
    func revealSurface(_ surface: SkinSurface, toggle: Bool, restoredFrame: NSRect?) {
        guard surface == .equalizer else { return }
        revealEqualizer(toggle: toggle)
    }
}
