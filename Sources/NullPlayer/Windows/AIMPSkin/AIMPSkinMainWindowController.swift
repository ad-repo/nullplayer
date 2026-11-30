import AppKit
import NullPlayerCore
import UniformTypeIdentifiers

/// The AIMP-mode main window: one borderless window showing the selected skin's main form. Loads
/// the `.acs5`/`.acs4`/`.acs3`/`.acs` off the main thread and shows it through `AIMPSkinMainView`; with none
/// selected, or one that fails to load, the view's app-authored panel stands in. The window's size is
/// the form's natural size times the UI scale; a reload or a restored frame keeps its top-left corner.
final class AIMPSkinMainWindowController: NSWindowController, NSWindowDelegate, SkinFileMainWindow, SkinSurfaceRouter, SkinOwnedWindowsProviding {
    static let placeholderSize = AIMPSkinMainView.unskinnedSize

    private let importer: AIMPSkinImporter
    private let store: AIMPSkinStore
    private let skinView = AIMPSkinMainView()
    /// The skin's other windows (speakers, amplifier, equalizer, its own playlist and library).
    private let forms: AIMPSkinFormWindowMaterializer
    /// NullPlayer's library browser over the skin's library lists, one per skin.
    let libraryHost = AIMPSkinLibraryHost(fallbackStyle: unskinnedSurfaceStyle)
    /// The skin playlist's menus and File Info, over its selection.
    let playlistMenu = AIMPSkinPlaylistMenuTarget()
    private var coverArt: CGImage?
    /// The track `coverArt` and `waveform` are (being) loaded for.
    private var mediaTrackID: Track.ID?
    private var artworkTask: Task<Void, Never>?
    /// The playing track's waveform in columns, for the skin's waveform seek bars, and its loading.
    private var waveform: [UInt16] = []
    private var waveformTask: Task<Void, Never>?
    /// What the last waveform load for the playing track was keyed on.
    private var waveformSource: WaveformSource?
    let skinLoad = SkinLoadTask()
    /// The skin's level meters: each channel's RMS with VU ballistics, from the stereo tap.
    private let levelModel = PeppyMeterLevelModel(consumerId: "aimpSkinLevels")
    /// The player as this skin session sees it; a file size, the library's scan or a track's
    /// details fetched off the main thread refresh the skin.
    private lazy var engineHost: AIMPSkinAudioEngineHost = {
        let host = AIMPSkinAudioEngineHost(engine: WindowManager.shared.audioEngine) { [weak self] in
            self?.refreshHostState()
        }
        host.showFileInfo = { [weak self] window in
            guard let self else { return }
            self.playlistMenu.window = window
            self.playlistMenu.showFileInfo(nil)
        }
        return host
    }()
    /// The skin file on screen, nil while the unskinned panel stands in.
    private(set) var loadedSkinURL: URL?
    /// The loaded skin, running; every window showing one of its forms draws from it.
    private var runtime: AIMPSkinRuntime?
    /// Set once the first skin (or the unskinned panel) is up; until then the playlist and library
    /// opens a launch restores wait in `opensAwaitingSkin`.
    private var skinPresented = false
    private var opensAwaitingSkin: [() -> Void] = []
    private var playlistRefreshPending = false
    /// NullPlayer's own windows (EQ, a skin without its own playlist or library) wear AIMP's dark
    /// grey with its orange accent beside every skin, never another family's chrome: an AIMP skin
    /// authors no palette for windows it does not draw. `SkinnedSurfaceStyle` runs every foreground
    /// through `legible`.
    let surfaceStyle = unskinnedSurfaceStyle
    static let unskinnedSurfaceStyle: SkinnedSurfaceStyle = {
        let ground = NSColor(calibratedWhite: 0.14, alpha: 1)
        let text = NSColor(calibratedWhite: 0.8, alpha: 1)
        let selection = SkinnedSurfaceStyle.blend(ground, toward: NSColor(calibratedRed: 0.94, green: 0.49, blue: 0.09, alpha: 1), by: 0.45)
        return SkinnedSurfaceStyle(roles: SkinnedSurfaceRoles(
            background: ground, text: text, currentText: .white, selectionBackground: selection, selectionText: .white,
            treeText: text, treeSelection: selection))
    }()

    /// `importer`: the installed skins and selection; `store`: what is kept of each skin (where its
    /// form windows were left, its sizes). A test passes its own of each.
    init(importer: AIMPSkinImporter = AIMPSkinImporter(),
         store: AIMPSkinStore = AIMPSkinStore(defaults: .standard)) {
        self.importer = importer
        self.store = store
        forms = AIMPSkinFormWindowMaterializer()
        let window = SkinnedBorderlessWindow(contentRect: NSRect(origin: .zero, size: Self.placeholderSize),
                                             styleMask: [.borderless], backing: .buffered, defer: false)
        window.backgroundColor = .clear
        window.isOpaque = false
        // Frames are drawn in sRGB; a window in the display's own space was matched to it one way or
        // another from one frame to the next, every colour flickering 10% (Kantaris-Teyp, WMP12 SB).
        window.colorSpace = .sRGB
        // The skin casts its own, from what it draws (`AIMPSkinMainView`).
        window.hasShadow = false
        window.isMovableByWindowBackground = false
        window.title = "NullPlayer — AIMP"
        window.setAccessibilityIdentifier("AIMPSkinMainWindow")
        window.center()
        super.init(window: window)
        window.delegate = self
        window.contentView = AIMPSkinWindowContent(skin: skinView)
        skinView.delegate = self
        playlistMenu.refreshRows = { [weak self] in self?.flushPendingPlaylistRefresh() }
        // A hidden form, or a view whose lists went away, gives the library browser up, and the
        // windows still showing lists take it back.
        forms.onFormHidden = { [weak self] view in self?.libraryHost.release(from: view) }
        libraryHost.onGiveUp = { [weak self] in
            guard let self else { return }
            self.skinView.reportLibraryArea()
            self.forms.reportLibraryAreas()
        }
        levelModel.onLevels = { [weak self] left, right in
            guard let self else { return }
            let floor = self.levelModel.floorDB
            self.runtime?.levels = (AIMPSkinAudioEngineHost.meterLevel(left, floor: floor), AIMPSkinAudioEngineHost.meterLevel(right, floor: floor))
        }
        reloadSelectedSkin()
    }

    required init?(coder: NSCoder) { nil }

    /// A runtime for `skin`, installed at `url`, wired to the player and to the skin's form windows.
    private func makeRuntime(_ skin: AIMPSkin, url: URL) -> AIMPSkinRuntime {
        let runtime = AIMPSkinRuntime(skin: skin, player: currentPlayer(),
                                      records: store.skin(url.deletingPathExtension().lastPathComponent))
        runtime.onStateChange = { [weak self] in self?.updateCompanionVisibility() }
        // The meters run with the skin's clock: playing, and on screen.
        runtime.onClockChange = { [weak self] running in
            guard let self else { return }
            running ? self.levelModel.start() : self.levelModel.stop()
        }
        runtime.onAction = { [weak self] action in
            self?.engineHost.perform(action, window: self?.window)
            self?.refreshHostState()
        }
        return runtime
    }

    // MARK: - Choosing a skin (`SkinFileMainWindow`)

    var skinSelection: SkinSelection { importer.selection }
    func selectedSkinURL() throws -> URL? { try importer.selectedSkinURL() }
    static func loadSkin(at url: URL) async throws -> AIMPSkin { try await AIMPSkinLoader.load(file: url) }

    func importFromPanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = AIMPSkinImporter.fileExtensions.sorted().compactMap { UTType(filenameExtension: $0) } + [.zip]
        panel.message = "Select an AIMP skin (.acs5, .acs4, .acs3, .acs, or a .zip from the AIMP catalog)"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        // Selected only here, as the load lands: a skin chosen, or another import started, while
        // this one installed cancels it (`skinLoad`), and its skin installs without being selected.
        skinLoad.run({ [importer] in try await importer.importSkins(from: url) },
                     done: { [weak self] installed in
                         guard let self else { return }
                         if let first = installed.first { self.importer.selection.select(first.name) }
                         self.reloadSelectedSkin()
                     },
                     failed: { error in
                         let alert = NSAlert()
                         alert.messageText = "“\(url.lastPathComponent)” could not be loaded."
                         alert.informativeText = "\(error.localizedDescription)"
                         alert.runModal()
                     })
    }

    // MARK: - Presenting

    func present(_ shown: (skin: AIMPSkin, url: URL)?, error: Error?) {
        if let shown {
            NSLog("AIMPSkin: loaded '%@' (%d findings)", shown.url.lastPathComponent, shown.skin.findings.count)
        }
        if let error { NSLog("AIMPSkin: %@", "\(error)") }
        loadedSkinURL = shown?.url
        skinView.message = error.map { "This AIMP skin could not be loaded:\n\($0.localizedDescription)" }
        // As with `.wal` skins, a skin switch neither opens nor closes the playlist or library: what
        // is open now (the skin's own window, or NullPlayer's for a skin with none) stays open. The
        // first skin up carries NullPlayer's windows as the outgoing mode left them, its own starting
        // closed rather than at each skin's `InitialVisible`; a launch's restored session opens them
        // after it (`deferUntilSkinLoads`). Read through the routed answer, before the outgoing skin
        // stops: its own window where it draws one, else NullPlayer's.
        // A list the outgoing skin draws only inside its deck (M5's library and playlist, docked in
        // its main window) is part of that skin, not a window the user opened: it carries nothing.
        let carried = List.allCases.filter { $0.isOpen && !deckOnly($0) }
        // The equalizer likewise: the outgoing skin's own, or NullPlayer's window beside it.
        let equalizerOpen = equalizerForms.contains { runtime?.flow.isVisible($0.name) == true }
            || WindowManager.shared.isEqualizerVisible
        swapRuntime(to: shown)
        let nativeOpens = carry(carried)
        runtime?.setVisible(carriedForms(equalizerForms, open: equalizerOpen))
        WindowManager.shared.dismissFallbackSurfacesTheSkinProvides()
        fitWindow()
        // The main window may come on screen after the skin does.
        DispatchQueue.main.async { [weak self] in self?.updateCompanionVisibility() }
        flushDeferredOpens(then: nativeOpens)
    }

    /// One skin at a time: the outgoing one stops and its windows go, then the incoming one (none
    /// for nil) is installed with its windows, then its load scripts run. Started beside the
    /// outgoing windows, its scripts showed and hid those.
    private func swapRuntime(to shown: (skin: AIMPSkin, url: URL)?) {
        runtime?.stop()
        forms.teardown()
        libraryHost.teardown()
        runtime = shown.map { makeRuntime($0.skin, url: $0.url) }
        playlistMenu.runtime = runtime
        skinView.runtime = runtime
        forms.rebuild(runtime: runtime, scale: skinView.uiScale, delegate: self)
        // The forms the user last left open or closed with this skin, before its load scripts.
        if let runtime { forms.restoreVisibility(of: runtime.skin, into: &runtime.state) }
        updateCompanionVisibility()
        // A skin that draws the track's waveform, switched to mid-track: the waveform a skin without
        // one never asked for (`AIMPSkinIndex.drawsTrackWaveform`).
        if runtime?.skin.index.drawsTrackWaveform != true {
            // One that draws none: the outgoing skin's load stops (a Plex stream's full download).
            waveformTask?.cancel()
            waveformTask = nil
        } else if waveform.isEmpty, let track = WindowManager.shared.audioEngine.currentTrack, track.id == mediaTrackID {
            loadWaveform(for: track)
        }
        // The skin's load scripts read the player as it is (a theme by Night Mode, a restored track).
        refreshHostState()
        runtime?.start()
    }

    /// The skin is up: the opens a launch restored (`deferUntilSkinLoads`), then `nativeOpens`,
    /// NullPlayer's windows the skin draws none of, which now open rather than wait.
    private func flushDeferredOpens(then nativeOpens: [List]) {
        skinPresented = true
        let opens = opensAwaitingSkin
        opensAwaitingSkin = []
        opens.forEach { $0() }
        nativeOpens.forEach { $0.show() }
    }

    // MARK: - Form windows

    /// Shows the forms the skin's state has visible (a key, a script, the menu) and hides the rest.
    private func updateCompanionVisibility() {
        guard let flow = runtime?.flow, let main = window else { return }
        forms.update(flow, deck: main)
    }

    // MARK: - The skin's own playlist and library (`SkinSurfaceRouter`)

    /// The surfaces an AIMP skin may draw its own of. Its equalizer is one of its forms, never a
    /// stand-in: NullPlayer's EQ window serves beside every skin.
    private enum List: CaseIterable {
        case playlist, library

        var surface: SkinSurface {
            switch self {
            case .playlist: return .playlist
            case .library: return .library
            }
        }

        /// Whether it is open as `WindowManager` answers it: the skin's own form where it draws one,
        /// else NullPlayer's window.
        var isOpen: Bool {
            switch self {
            case .playlist: return WindowManager.shared.isPlaylistVisible
            case .library: return WindowManager.shared.isPlexBrowserVisible
            }
        }

        /// Opens it as `WindowManager` routes it.
        func show() {
            switch self {
            case .playlist: WindowManager.shared.showPlaylist()
            case .library: WindowManager.shared.showMediaLibrary()
            }
        }
    }

    /// Opens the incoming skin's playlist and library forms that are in `open` and closes the rest.
    /// Returns the surfaces in `open` the skin draws none of and NullPlayer's window does not show
    /// yet, to open once the skin is up. NullPlayer's windows beside the skin's own are closed after
    /// (`dismissFallbackSurfacesTheSkinProvides`).
    /// With no skin (one that failed to load), every surface open is NullPlayer's to open.
    private func carry(_ open: [List]) -> [List] {
        var shown: [(name: String, visible: Bool)] = []
        var nativeOpens: [List] = []
        for list in List.allCases {
            let own = ownForms(list.surface)
            if own.isEmpty {
                // A deck that draws its playlist itself (CyberLink PowerPlayer) needs no window for it.
                if open.contains(list), !list.isOpen, !(list == .playlist && deckDrawsPlaylist) { nativeOpens.append(list) }
                continue
            }
            shown += carriedForms(own, open: open.contains(list))
        }
        runtime?.setVisible(shown)
        return nativeOpens
    }

    /// What a skin switch sets of `forms`, the incoming skin's for a surface that was `open` before
    /// it: each shown or hidden as the surface was, except that one docked in the deck is only ever
    /// opened. Closed, it starts as AIMP starts it, as `InitialVisible` says: FLAT DARK's playlist
    /// and equalizer pages, hidden by a closed playlist and equalizer, showed their "Restore"
    /// placeholders until clicked; Bliss Compact Dark opens with its playlist.
    private func carriedForms(_ forms: [AIMPSkin.Companion], open: Bool) -> [(name: String, visible: Bool)] {
        guard let index = runtime?.skin.index else { return [] }
        return forms.filter { open || !index.startsDocked($0.name) }.map { ($0.name, open) }
    }

    /// The skin's forms standing for NullPlayer's `surface`, docked or in a window of their own.
    private func ownForms(_ surface: SkinSurface) -> [AIMPSkin.Companion] {
        switch surface {
        case .playlist: return runtime?.skin.companions(.playlist) ?? []
        case .library: return runtime?.skin.companions(.library) ?? []
        case .equalizer, .video: return []
        }
    }

    func drawsSurface(_ surface: SkinSurface) -> Bool { !ownForms(surface).isEmpty }

    /// Whether the running skin shows `list` only docked in its deck: forms of its own for it, every
    /// visible one docked (none in a window of its own).
    private func deckOnly(_ list: List) -> Bool {
        guard let flow = runtime?.flow else { return false }
        let shown = ownForms(list.surface).filter { flow.isVisible($0.name) }
        return !shown.isEmpty && shown.allSatisfy { flow.isDocked($0.name) }
    }

    /// Whether the main form draws a playlist of its own (a `PlaylistBox` in the deck), so a skin
    /// switch carrying an open playlist opens no NullPlayer window beside it.
    private var deckDrawsPlaylist: Bool {
        func draws(_ item: AIMPSkinItem) -> Bool {
            item.controls.contains { if case .playlist = $0.kind { true } else { false } } || item.items.contains(where: draws)
        }
        return runtime?.skin.index.form(AIMPFormRole.mainForm).map(draws) ?? false
    }

    /// The skin's equalizer forms (`AIMPFormRole.equalizer`), which a skin switch opens or closes as
    /// the equalizer was, not by the incoming skin's `InitialVisible` or its last record: a switch
    /// popped an equalizer open that was closed before it.
    private var equalizerForms: [AIMPSkin.Companion] {
        runtime?.skin.companions.filter { form in
            let name = form.name.lowercased()
            return AIMPFormRole(form.name) == .equalizer || name.contains("equalizer") || name.contains("equaform")
        } ?? []
    }

    /// Whether the skin's state shows one of its forms for `surface`: in its window, or in its dock
    /// site on the deck.
    func isShowingSurface(_ surface: SkinSurface) -> Bool {
        guard let flow = runtime?.flow else { return false }
        return ownForms(surface).contains { flow.isVisible($0.name) }
    }

    /// A show or toggle of the skin's own forms. Where a form's window opens is the skin's and the
    /// user's (`AIMPSkinFormWindowMaterializer`), so `restoredFrame` is not used.
    func revealSurface(_ surface: SkinSurface, toggle: Bool, restoredFrame: NSRect?) {
        let open = toggle ? !isShowingSurface(surface) : true
        runtime?.setVisible(ownForms(surface).map { ($0.name, open) })
    }

    /// A playlist or library show waits for the first skin: until it is up, nothing says whether the
    /// skin draws its own (a launch restores the playlist before the skin has loaded), so NullPlayer's
    /// would open and then close again. The equalizer is always NullPlayer's.
    func deferUntilSkinLoads(_ surface: SkinSurface, _ open: @escaping () -> Void) -> Bool {
        guard List.allCases.contains(where: { $0.surface == surface }), !skinPresented else { return false }
        opensAwaitingSkin.append(open)
        return true
    }


    func applyUIScale(_ scale: CGFloat) {
        let scale = max(0.1, scale)
        // Taken before the scale changes: the docking insets scale with it.
        let docking = window.map(WindowManager.shared.dockingFrame(of:))
        // So are the forms' places beside the deck, which grow with it.
        let places = window.map(forms.placesFromDeck) ?? [:]
        let ratio = scale / max(0.1, skinView.uiScale)
        skinView.uiScale = scale
        fitWindow(fromDockingFrame: docking)
        forms.apply(scale: scale, keeping: places, by: ratio, beside: window)
    }

    func mainWindowSize(atScale scale: CGFloat) -> NSSize? {
        let size = skinView.displaySize
        return NSSize(width: size.width * scale, height: size.height * scale)
    }

    /// Sizes the window to the form at the current scale, holding its top-left corner. The windows
    /// docked under the deck move with its bottom edge (GX-F90's AMP key grows the deck over the
    /// playlist under it).
    private func fitWindow(fromDockingFrame oldDocking: NSRect? = nil) {
        guard let window else { return }
        let old = oldDocking ?? WindowManager.shared.dockingFrame(of: window)
        AIMPSkinFormWindowMaterializer.fit(window, to: skinView)
        WindowManager.shared.carryWindowsDockedBelow(window, fromDockingFrame: old)
    }

    /// The skin's form windows made so far, which `WindowManager` docks, raises and re-places
    /// (`SkinOwnedWindowsProviding`): snap targets only, never centre-stack members, as a form is an
    /// authored canvas of its own size, with no column to join.
    var managedSkinWindows: [ManagedSkinWindow] { forms.materializedAuxiliaryWindows.map { ManagedSkinWindow(window: $0) } }

    // MARK: - Host state

    private func refreshHostState() {
        runtime?.update(player: currentPlayer())
    }

    /// The player now, with the playing track's artwork.
    private func currentPlayer() -> AIMPSkinPlayerSnapshot {
        engineHost.refreshPlaylist()
        var player = engineHost.snapshot()
        player.coverArt = coverArt
        player.waveform = waveform
        return player
    }

    func updateTrackInfo(_ track: Track?) {
        engineHost.playbackDidChange()
        // A track's tags and duration can arrive after it was queued, under the same id.
        engineHost.playlistChanged()
        loadTrackMedia(for: track)
        refreshHostState()
    }

    /// The playing track's artwork, for the skin's cover-art displays, and its waveform, for its
    /// waveform seek bars: each loaded once per track.
    private func loadTrackMedia(for track: Track?) {
        guard mediaTrackID != track?.id else {
            // The same track filled in: a Plex stream's duration arrives after it is queued, and its
            // waveform can be worked out only then (`WaveformCacheService`), so a load that found
            // nothing tries again once what it is keyed on has changed.
            if let track, waveform.isEmpty, WaveformSource(track) != waveformSource { loadWaveform(for: track) }
            return
        }
        mediaTrackID = track?.id
        artworkTask?.cancel()
        coverArt = nil
        loadWaveform(for: track)
        guard let track else { return refreshHostState() }
        artworkTask = Task { [weak self] in
            let image = await TrackArtworkLoader.loadArtwork(for: track)
            guard !Task.isCancelled, let self, self.mediaTrackID == track.id else { return }
            self.coverArt = image
            self.refreshHostState()
        }
    }
    /// The playing track's waveform, worked out (or read from its cache) once per track by NullPlayer's
    /// waveform service, peaks kept per 512 columns; none for a stream.
    private func loadWaveform(for track: Track?) {
        waveformTask?.cancel()
        waveform = []
        waveformSource = track.map(WaveformSource.init)
        guard let track, runtime?.skin.index.drawsTrackWaveform != false else { return }
        waveformTask = Task { [weak self] in
            let snapshot = await WaveformCacheService.shared.loadSnapshot(for: track)
            guard !Task.isCancelled, let self, self.mediaTrackID == track.id, snapshot.state == .ready, !snapshot.samples.isEmpty else { return }
            self.waveform = WaveformDrawing.makeColumnAmplitudes(samples: snapshot.samples, pixelWidth: 512)
            self.refreshHostState()
        }
    }

    func updateVideoTrackInfo(title: String, artworkTrack: Track?) {}
    func clearVideoTrackInfo() {}
    func updateTime(current: TimeInterval, duration: TimeInterval) { refreshHostState() }
    func updatePlaybackState() {
        engineHost.playbackDidChange()
        refreshHostState()
    }

    /// The playlist changed (added to, sorted, a row taken out): the skin's own list follows.
    /// A burst of playlist changes (a restore swaps thousands of streaming placeholders in one by
    /// one) refreshes once, after it.
    func playlistContentDidChange() {
        engineHost.playlistChanged()
        guard !playlistRefreshPending else { return }
        playlistRefreshPending = true
        DispatchQueue.main.async { [weak self] in self?.flushPendingPlaylistRefresh() }
    }

    /// The refresh `playlistContentDidChange` put off, now, if it has not run yet: a playlist command
    /// reads row numbers, which must be the engine's playlist as it stands.
    private func flushPendingPlaylistRefresh() {
        guard playlistRefreshPending else { return }
        playlistRefreshPending = false
        refreshHostState()
    }

    /// Show Artist / Show Album changed: the rows' text follows.
    func playlistMarkersDidChange() {
        engineHost.playlistChanged()
        refreshHostState()
    }

    func updateSpectrum(_ levels: [Float]) { runtime?.spectrum = levels.map { Double($0) } }

    func skinDidChange() {}
    func windowVisibilityDidChange() {
        runtime?.updateClock()
        refreshHostState()
        updateCompanionVisibility()
    }

    func prepareForUITeardown() {
        engineHost.stop()
        // After the form windows: each view's detach updates the clock, which a playing deck on
        // screen would start again.
        forms.teardown()
        runtime?.stop()
        libraryHost.teardown()
        levelModel.stop()
        skinLoad.cancel()
        artworkTask?.cancel()
        waveformTask?.cancel()
    }

    // MARK: - Window delegate

    func windowDidChangeOcclusionState(_ notification: Notification) {
        runtime?.updateClock()
        updateCompanionVisibility()
    }

    /// The deck's own moves; the form windows' go to `AIMPSkinFormWindowMaterializer`.
    func windowDidMove(_ notification: Notification) {
        guard let window else { return }
        WindowManager.shared.applySnappedPosition(window, to: WindowManager.shared.windowWillMove(window, to: window.frame.origin))
    }

    /// Minimize All sends the deck last, with the windows docked to it as its children, and its
    /// restore brings back the windows Minimize All sent to the Dock beside it, as every other
    /// family's main window does.
    func windowWillMiniaturize(_ notification: Notification) {
        guard let window else { return }
        WindowManager.shared.attachDockedWindowsForMiniaturize(mainWindow: window)
    }

    func windowDidDeminiaturize(_ notification: Notification) {
        guard let window else { return }
        WindowManager.shared.detachDockedWindowsAfterDeminiaturize(mainWindow: window)
    }
}

// MARK: - What the skin's views ask (`AIMPSkinMainViewDelegate`)

extension AIMPSkinMainWindowController: AIMPSkinMainViewDelegate {
    func skinView(_ view: AIMPSkinMainView, didMoveLibraryArea rect: NSRect?, colours: AIMPSkinControl.Library?) {
        libraryHost.libraryArea(rect, colours: colours, in: view)
    }

    /// The companion windows, checked while shown, for the context menu (AIMP lists them in its own).
    func companionMenuItems() -> [NSMenuItem] {
        guard let runtime else { return [] }
        return forms.menuItems(runtime.flow) { [weak runtime] name, visible in runtime?.setVisible(name, visible) }
    }

    func menu(for popup: AIMPSkinPopup, clickedRow: Int?, in window: NSWindow?) -> NSMenu? {
        guard runtime != nil else { return nil }
        playlistMenu.window = window
        return Self.popupMenu(popup, playlist: playlistMenu, clickedRow: clickedRow)
    }

    var playlistCommands: AIMPSkinPlaylistMenuTarget { playlistMenu }

    /// The deck's window, or the form's, refits.
    func skinViewDidChangeDisplaySize(_ view: AIMPSkinMainView) {
        if view === skinView { fitWindow() } else { forms.fitWindow(of: view) }
    }

    /// A form that starts or stops drawing anything shows or hides its window.
    func skinViewDidChangeContent(_ view: AIMPSkinMainView) {
        guard view !== skinView else { return }
        updateCompanionVisibility()
    }
}

/// What a track's waveform is worked out from (`WaveformCacheService.cacheDescriptor`): a track that
/// changes any of these under the same id (a Plex stream given its URL or duration) may now have one.
struct WaveformSource: Equatable {
    let url: URL
    let duration: TimeInterval?
    let bitrate: Int?
    let sampleRate: Int?
    let cueStartOffset: TimeInterval?
    let cueEndOffset: TimeInterval?

    init(_ track: Track) {
        url = track.url
        duration = track.duration
        bitrate = track.bitrate
        sampleRate = track.sampleRate
        cueStartOffset = track.cueStartOffset
        cueEndOffset = track.cueEndOffset
    }
}
