import AppKit

/// Who owns a visualization surface, and so what it answers to. One value answers every question
/// that differs between them, so the surface asks it rather than checking a flag at each site.
enum VisualizationSurfaceOwner {
    /// A skin's visualization box: the app's engine setting, through the window manager; Fullscreen and Close.
    case skinBox
    /// A surface of its own — cube zen's backdrop, a Viz Cube face: its engine choice is its own,
    /// never the app's; already a screen of its own, so no Fullscreen or Close.
    case standalone

    /// Engine picks go through `WindowManager`, which is the app's engine setting for the menu bar and window.
    var routesEngineThroughWindowManager: Bool { self == .skinBox }
    /// Fullscreen, Close and the F key.
    var hasFullscreenAndClose: Bool { self == .skinBox }
    /// An engine change is saved as the app's `visualizationEngineType`.
    var savesEngineAsAppSetting: Bool { self == .skinBox }
}

/// The host's visualization engine, drawn into a `.wal` skin's own AVS/visualization window (B20a).
///
/// Eight of the installed skins declare a container — `avs`, `avs_window`, `AVS`, `AVS_window` —
/// whose body is a `<component param="{0000000A-000C-0010-FF7B-01014263450C}">`: Winamp's
/// visualization *plugin* holder, the box AVS and MilkDrop drew into. We filled it with the same
/// engine-drawn spectrum bars the `<vis>` box in the player draws, so a skin's dedicated
/// visualization window was a second, larger analyzer. This puts ProjectM / Geiss / Tripex there
/// instead — the same stack, the same preferences and the same preset store as NullPlayer's own
/// visualization window.
///
/// Unlike the video surface (B20) this one really does host its output. `VisualizationGLView` is a
/// self-contained `NSOpenGLView`: it installs no view of its own above itself and sizes no ancestor,
/// which is exactly what the video engine did and why the picture had to be parked as a child
/// window. So this is the `.library` seam's shape — a subview at the holder's frame — and the GL
/// view's `hitTest` returns nil, so every click over the box still reaches the skin.
///
/// It is a **second** engine instance, not a lend of the visualization window's: two
/// `VisualizationGLView`s can render at once (each owns its GL context, display link and engine),
/// and lending would have made opening a skin's AVS window steal the picture out of a window the
/// user had already placed. The cost is bounded by the surface's own lifetime — no holder, no view,
/// no engine.
final class WinampModernVisualizationSurfaceView: NSView, WinampModernVisualizationSurface,
                                                  VisualizationMenuTarget {
    private let engineView: VisualizationGLView
    /// `VisualizationMenuTarget`: the engine the shared menu acts on.
    var visualizationGLView: VisualizationGLView? { engineView }
    private var pcmObserver: NSObjectProtocol?
    private var spectrumObserver: NSObjectProtocol?
    private var playbackObserver: NSObjectProtocol?
    /// The occlusion watch on whichever window this surface is in — see `viewDidMoveToWindow`.
    private var windowVisibilityObserver: NSObjectProtocol?
    private var isTornDown = false
    private let owner: VisualizationSurfaceOwner
    /// Told every engine change, so a standalone host can remember its surface's choice.
    var onEngineChange: ((VisualizationType) -> Void)?

    /// The audio engine's spectrum tap is reference-counted by consumer name, and every consumer has
    /// to be a distinct one or the first `remove` silences the others.
    private static let spectrumConsumer = "winampModernVisSurface"

    var view: NSView { self }

    override var isOpaque: Bool { true }

    /// Failable, and not an override of `init(frame:)`: `NSOpenGLView.init(frame:pixelFormat:)`
    /// gives up when the machine has no usable pixel format, and there is nothing this surface can
    /// be without it. `makeVisualizationSurface()` then answers nil and the skin's box keeps the
    /// analyzer, which is exactly what the seam's "nil when unavailable" default is for.
    init?(surfaceFrame frameRect: NSRect, owner: VisualizationSurfaceOwner = .skinBox) {
        self.owner = owner
        guard let gl = VisualizationGLView(frame: NSRect(origin: .zero, size: frameRect.size),
                                           pixelFormat: nil) else { return nil }
        engineView = gl
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        // No autoresizing mask, for the same reason the video box has none: `layoutHostedSubviews`
        // gives this view its frame outright from the holder's own resolved geometry.
        autoresizingMask = []
        engineView.autoresizingMask = [.width, .height]
        addSubview(engineView)
        // The engine the user picked in the Visualizations menu, so opening a skin's AVS window
        // shows what the app's own visualization window would have shown.
        let engine = WindowManager.shared.visualizationEngineType
        if engine != engineView.currentEngineType { engineView.switchEngine(to: engine) }
        subscribeToAudio()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit {
        removeObservers()
    }

    // MARK: - Audio

    /// The same three taps `ProjectMView` takes, and deliberately the same shape: PCM and spectrum
    /// arrive on the posting thread (the GL view's own lock makes that safe) and the playback state
    /// on the main one, because it only chooses between the normal and the calmer idle sensitivity.
    private func subscribeToAudio() {
        pcmObserver = NotificationCenter.default.addObserver(
            forName: .audioPCMDataUpdated, object: nil, queue: nil
        ) { [weak self] notification in
            guard let pcm = notification.userInfo?["pcm"] as? [Float] else { return }
            self?.engineView.updatePCM(pcm)
        }
        spectrumObserver = NotificationCenter.default.addObserver(
            forName: .audioSpectrumDataUpdated, object: nil, queue: nil
        ) { [weak self] notification in
            guard let spectrum = notification.userInfo?["spectrum"] as? [Float] else { return }
            self?.engineView.updateSpectrum(spectrum)
        }
        playbackObserver = NotificationCenter.default.addObserver(
            forName: .audioPlaybackStateChanged, object: nil, queue: .main
        ) { [weak self] _ in
            self?.updateAudioActiveState()
        }
        WindowManager.shared.audioEngine.addSpectrumConsumer(Self.spectrumConsumer)
        updateAudioActiveState()
    }

    private func updateAudioActiveState() {
        engineView.setAudioActive(WindowManager.shared.audioEngine.state == .playing)
    }

    private func removeObservers() {
        for observer in [pcmObserver, spectrumObserver, playbackObserver].compactMap({ $0 }) {
            NotificationCenter.default.removeObserver(observer)
        }
        pcmObserver = nil
        spectrumObserver = nil
        playbackObserver = nil
    }

    // MARK: - WinampModernVisualizationSurface

    var engineType: VisualizationType { engineView.currentEngineType }

    func switchEngine(to type: VisualizationType) {
        guard !isTornDown, type != engineView.currentEngineType else { return }
        engineView.switchEngine(to: type, persistPreference: owner.savesEngineAsAppSetting)
        onEngineChange?(type)
    }

    /// `VIS_NEXT` / `VIS_PREV`. Each engine's own idea of "the next one": ProjectM steps its preset
    /// list, Geiss and Tripex their effects, AVS its presets — which is what the same buttons do in NullPlayer's own
    /// visualization window.
    func stepPreset(by delta: Int) { stepPreset(by: delta, hardCut: false) }

    /// `hardCut` is Winamp's shift-step: switch instantly rather than blending. Only ProjectM blends,
    /// so it is the only engine the flag reaches.
    private func stepPreset(by delta: Int, hardCut: Bool) {
        guard !isTornDown, delta != 0 else { return }
        engineView.stepEnginePreset(by: delta, hardCut: hardCut)
    }

    /// The **same** menu NullPlayer's own visualization window has
    /// (`VisualizationContextMenu`), minus the two items that need a window of one's own.
    ///
    /// This was a short hand-written menu at first — engine, next/previous/random, and the host's
    /// Visualizations submenu — and the first thing reported against it from a live Bento run was
    /// that it was truncated beside the real one. It was: no preset list, no ratings or favourites,
    /// no auto-cycle, no Geiss or Tripex configuration. All of it is here now, because all three
    /// callers build one menu.
    func buildMenu() -> NSMenu {
        VisualizationContextMenu.build(target: self, options: .init(
            // Both apply here: Fullscreen moves the engine to a screen-filling window of its own,
            // and Close puts the skin's AVS window away through the surface catalog.
            showsFullscreen: owner.hasFullscreenAndClose,
            showsClose: owner.hasFullscreenAndClose))
    }

    /// Nothing here for a colour theme to recolour: what fills the box is a rendered frame, and the
    /// black behind it is only ever seen for the moment before the first one.
    func applyPalette(_ palette: WasabiPalette) {}

    /// The holder's frame already arrives scaled, and the GL view fills this view, so UI Size needs
    /// no arithmetic here — only the drawable's own resolution follows, which AppKit does.
    func applySkinScale(_ scale: CGFloat) {}

    // MARK: - VisualizationMenuTarget
    //
    // Every action is the same one-liner against the engine the visualization window's view makes —
    // the engine API is where the behaviour lives, and both views were already thin wrappers over it.
    // The presets and auto-cycle every engine shares target the engine view itself.

    @objc func setCurrentPresetAsDefault(_ sender: NSMenuItem?) { engineView.setCurrentPresetAsDefault() }

    @objc func setCurrentPresetRatingFromMenu(_ sender: NSMenuItem) {
        guard let preset = currentPresetIdentity() else { return }
        ProjectMPresetRatingsStore.shared.setRating(min(5, max(0, sender.tag)),
                                                    forPresetPath: preset.path,
                                                    presetName: preset.name)
    }

    @objc func toggleCurrentPresetFavorite(_ sender: NSMenuItem?) {
        guard let preset = currentPresetIdentity() else { return }
        let store = ProjectMPresetRatingsStore.shared
        store.setFavorite(!store.isFavorite(forPresetPath: preset.path),
                          forPresetPath: preset.path, presetName: preset.name)
    }

    @objc func selectFavoritePresetFromMenu(_ sender: NSMenuItem) {
        guard let path = sender.representedObject as? String,
              let index = presetIndex(forPath: path) else { return }
        engineView.selectProjectMPreset(at: index, hardCut: false)
    }

    @objc func switchVisualizationEngine(_ sender: NSMenuItem) {
        guard let type = sender.representedObject as? VisualizationType else { return }
        chooseEngine(type)
    }

    /// Through the window manager, not straight into the engine: the choice is a preference the menu
    /// bar and NullPlayer's own visualization window share. Any other surface's is its own.
    private func chooseEngine(_ type: VisualizationType) {
        guard owner.routesEngineThroughWindowManager else { return switchEngine(to: type) }
        WindowManager.shared.switchVisualizationEngine(to: type)
    }

    @objc func setAudioSensitivity(_ sender: NSMenuItem) {
        engineView.setPCMGain(Float(sender.tag) / 10.0)
    }

    @objc func setBeatSensitivityAction(_ sender: NSMenuItem) {
        engineView.setNormalBeatSensitivity(Float(sender.tag) / 10.0)
    }

    @objc func togglePerformanceMode(_ sender: NSMenuItem?) { engineView.toggleLowPowerMode() }

    @objc func toggleFullscreenAction(_ sender: NSMenuItem?) { toggleFullscreen() }

    /// Closing means putting the skin's own AVS window away, which routes through the surface catalog
    /// so every menu stays in agreement about what is open.
    @objc func closeWindow(_ sender: NSMenuItem?) { WindowManager.shared.toggleProjectM() }

    // MARK: - ProjectM ratings

    private func currentPresetIdentity() -> (name: String, path: String)? {
        guard engineView.isProjectMAvailable else { return nil }
        let path = engineView.presetPath(at: engineView.projectMPresetIndex)
        guard !path.isEmpty else { return nil }
        return (engineView.currentPresetName, path)
    }

    private func presetIndex(forPath path: String) -> Int? {
        let wanted = (path as NSString).standardizingPath
        guard !wanted.isEmpty else { return nil }
        return (0..<engineView.projectMPresetCount).first {
            (engineView.presetPath(at: $0) as NSString).standardizingPath == wanted
        }
    }

    /// Start (or re-pin) the engine now that its window is on screen.
    ///
    /// `VisualizationGLView.startRendering()` requires `window.isVisible`, and the skin's AVS window
    /// is created hidden and ordered in later — so the surface built during the first layout pass
    /// asked to render against a window nobody could see, was refused, and never asked again: the
    /// only thing that restarts it is an occlusion change, and that only resumes a link that had
    /// been stopped *because* of occlusion. cPro-Bento was the one skin unaffected, because its
    /// holder lives in the main player window, which is already visible.
    func resumeRendering() {
        guard !isTornDown, !isFullscreen else { return }
        engineView.resumeRenderingAfterWindowTransition()
        #if DEBUG
        // One line that answers "why is the box black?" without a GUI session: whether the surface is
        // in a window, whether that window is on screen (the only thing the display link refuses on),
        // the box it was given, and whether frames are actually being produced.
        NSLog("WINAMP-MODERN-VIS: resume window=%@ visible=%d box=%@ engine=%@ rendering=%d",
              window?.title ?? "-", window?.isVisible == true ? 1 : 0,
              NSStringFromRect(frame), engineView.currentEngineType.rawValue,
              engineView.isRendering ? 1 : 0)
        #endif
    }

    /// Every other ask (`setSceneVisible`, the mount pass) is made on the assumption that the window
    /// is on screen, and at launch the player's is not yet: Big Bento Modern's mini pane was mounted
    /// and resumed twice with `visible=0`, and drew black for the session (BB34). The engine's own
    /// occlusion observer only restarts a link it stopped for occlusion, so the ask that cannot be
    /// early is the one made when the window actually comes on screen.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let observer = windowVisibilityObserver {
            NotificationCenter.default.removeObserver(observer)
            windowVisibilityObserver = nil
        }
        guard let window, !isTornDown else { return }
        windowVisibilityObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main
        ) { [weak self] _ in
            guard let self, let window = self.window, window.occlusionState.contains(.visible),
                  !self.engineView.isRendering else { return }
            self.resumeRendering()
        }
    }

    // MARK: - Keyboard

    /// The same keys NullPlayer's own visualization window answers, against the engine in the skin's
    /// box. Winamp's visualization keys are part of what a visualization *is*, and a skin's window
    /// gives the user nothing else to press but its five buttons.
    ///
    /// Offered only after the skin has refused the key, so a skin accelerator (`alt+g`, `ctrl+w`)
    /// always wins, and `false` here still falls through to the host's own menu shortcuts.
    @discardableResult
    func handleKeyDown(_ event: NSEvent) -> Bool {
        guard !isTornDown else { return false }
        if DancerSession.shared.handleKey(event, in: self) { return true }
        let hard = event.modifierFlags.contains(.shift)
        // The standard visualization keys (`VisualizationKey`), plain arrows too: a skin's main
        // window takes those first (`WinampModernMainView.keyDown`), so only the skin's visualization
        // window and fullscreen ever offer them. The engine goes through the window manager, as the
        // menu's does: it is a preference the visualization window shares.
        if let key = VisualizationKey(event, plainArrows: true) {
            switch key {
            case .engine(let delta): chooseEngine(engineType.advanced(by: delta))
            case .preset(let delta): stepPreset(by: delta, hardCut: hard)
            }
            return true
        }
        switch event.keyCode {
        case 53: // Escape — only meaningful while this surface owns a screen
            guard isFullscreen else { return false }
            toggleFullscreen()
            return true
        case 3: // F
            guard owner.hasFullscreenAndClose else { return false }
            toggleFullscreen()
            return true
        case 35: // P — 30/60fps
            engineView.toggleLowPowerMode()
            return true
        case 15: // R
            engineView.randomEnginePreset(hardCut: hard)
            return true
        case 8: // C — Manual → Auto-Cycle → Auto-Random → Manual
            engineView.presetCycler.mode = engineView.presetCycler.mode.next
            return true
        default:
            return false
        }
    }

    // MARK: - Fullscreen (`VIS_FS`)

    var isFullscreen: Bool { WinampModernFullscreen.shared.isPresenting(engineView) }

    /// Take the **engine** fullscreen, not the skin's window.
    ///
    /// Winamp's `VIS_FS` fills the screen with the visualization; the skin's window, its chrome and
    /// its buttons stay where they are. Ours used to answer this button by opening NullPlayer's own
    /// visualization window fullscreen, which left a second engine running behind it in the skin's
    /// box — reported as "the viz pops out of the skin window and the two windows compete".
    ///
    /// The engine view simply *moves* (`WinampModernFullscreen`), so one view serves both places and
    /// no second engine is ever created. The GL view passes every key on, so the whole map here goes
    /// with it: there are no buttons on screen at all in fullscreen.
    func toggleFullscreen() {
        guard !isTornDown else { return }
        WinampModernFullscreen.shared.toggle(
            engineView,
            keyDown: { [weak self] event in self?.handleKeyDown(event) ?? false },
            didMove: { [weak engineView] in engineView?.resumeRenderingAfterWindowTransition() })
    }

    /// The holder went away: the engine stops and the view leaves the hierarchy, but nothing is
    /// released and `isTornDown` stays closed — the bridge caches one engine per skin, and the next
    /// time the holder appears `resumeRendering()` starts this same one again.
    func unmountFromHolder() {
        guard !isTornDown else { return }
        WinampModernFullscreen.shared.exit(presenting: engineView)
        // `engineView` stays a subview of this one: it is the engine, and the surface is what leaves
        // the holder. Detaching it here would give the remount an empty box.
        engineView.stopRendering()
        removeFromSuperview()
    }

    func prepareForUITeardown() {
        guard !isTornDown else { return }
        WinampModernFullscreen.shared.exit(presenting: engineView)
        isTornDown = true
        removeObservers()
        if let observer = windowVisibilityObserver {
            NotificationCenter.default.removeObserver(observer)
            windowVisibilityObserver = nil
        }
        WindowManager.shared.audioEngine.removeSpectrumConsumer(Self.spectrumConsumer)
        engineView.stopRendering()
        engineView.removeFromSuperview()
        removeFromSuperview()
    }
}
