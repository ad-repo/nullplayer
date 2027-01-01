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
    let store: AIMPSkinStore
    /// The loader a load puts up, nil for none.
    private let loader: SkinLoadingOverlay?
    private let skinView = AIMPSkinMainView()
    /// The skin's other windows (speakers, amplifier, equalizer, its own playlist and library).
    let forms: AIMPSkinFormWindowMaterializer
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
    /// The playing track's lyrics, for a skin's lyrics displays (`AIMPSkinIndex.showsLiveLyrics`), and their lookup.
    /// Their text a line to a line and its hash are made once per track: a snapshot is taken ten times a second.
    private var lyrics: (lyrics: Lyrics, text: String, textHash: Int)?
    private var lyricsTask: Task<Void, Never>?
    private var lyricsObserver: NSObjectProtocol?
    /// What the last waveform load for the playing track was keyed on.
    private var waveformSource: WaveformSource?
    /// A skin can take seconds to load: the loader shows meanwhile, for at most `loadWait`.
    let skinLoad: SkinLoadTask
    /// How long the first skin may load before the window shows anyway, saying so: IZOT loads in
    /// about 5 s, and a load that hangs must not leave the window invisible.
    static let loadWait: TimeInterval = 30
    /// The skin's level meters: each channel's RMS over ~13 ms blocks, AIMP's level (`BlockLevelMeter`).
    private let levelMeter = BlockLevelMeter(consumerId: "aimpSkinLevels", measure: .rms)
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
    private(set) var runtime: AIMPSkinRuntime?
    /// Set once the first skin (or the unskinned panel) is up, its load scripts run; until then the
    /// playlist and library opens a launch restores wait in `opensAwaitingSkin`.
    private var skinPresented = false
    private var opensAwaitingSkin: [() -> Void] = []
    private var playlistRefreshPending = false
    /// The colours NullPlayer's own windows (EQ, Lyrics, a skin without its own playlist or library)
    /// wear: the skin's own list colours as it draws them now (`AIMPSkinPalette`), never another
    /// family's chrome.
    private(set) var surfaceStyle = unskinnedSurfaceStyle
    static let unskinnedSurfaceStyle = AIMPSkinPalette.neutral
    /// The theme's colour links `surfaceStyle` was last read under, and whether it waits for a frame
    /// drawn under them (`updateSurfaceStyle`).
    private var surfaceStyleLinks: [String: String]?
    private var surfaceStyleAwaitsFrame = false
    /// Whether `surfaceStyle` was read from a drawn frame: a read with none (the list fallback) gives
    /// way to the first frame that lands after it.
    private var surfaceStyleFromFrame = false
    /// The skin `surfaceStyle` was read for: the Spectrum default is keyed on it (`hostedStyleSkinIdentity`).
    private(set) var surfaceStyleIdentity: String?

    /// `importer`: the installed skins and selection; `store`: what is kept of each skin (where its
    /// form windows were left, its sizes); `loader`: the loader a load puts up, nil for none. A test
    /// passes its own importer and store, and no loader, so it shows no window.
    init(importer: AIMPSkinImporter = AIMPSkinImporter(),
         store: AIMPSkinStore = AIMPSkinStore(defaults: .standard),
         loader: SkinLoadingOverlay? = .shared) {
        self.importer = importer
        self.store = store
        self.loader = loader
        skinLoad = SkinLoadTask(loader: loader, showsLoaderForAtMost: Self.loadWait)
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
        skinView.onFrameShown = { [weak self] in self?.frameShown() }
        skinView.onFrameAbsent = { [weak self] in self?.readSurfaceStyleIfAwaiting() }
        playlistMenu.refreshRows = { [weak self] in self?.flushPendingPlaylistRefresh() }
        // The Lyrics window's Search Online turned on or off forgets the answers: the skin asks again.
        lyricsObserver = NotificationCenter.default.addObserver(forName: LyricsProvider.answersForgotten, object: nil,
                                                               queue: .main) { [weak self] _ in
            self?.loadLyrics(for: WindowManager.shared.audioEngine.currentTrack)
        }
        playlistMenu.noteReplacements = { [weak self] in self?.engineHost.noteReplacements($0) }
        playlistMenu.toggleDetails = { [weak self] in
            self?.store.playlistShowsDetails.toggle()
            self?.refreshHostState()
        }
        // A hidden form, or a view whose lists went away, gives the library browser up, and the
        // windows still showing lists take it back.
        forms.onFormHidden = { [weak self] view in self?.libraryHost.release(from: view) }
        libraryHost.onGiveUp = { [weak self] in
            guard let self else { return }
            self.skinView.reportLibraryArea()
            self.forms.reportLibraryAreas()
        }
        // Unseen until the first skin (or the unskinned panel) is presented: the loader stands in,
        // not the empty panel.
        window.alphaValue = 0
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.loadWait) { [weak self] in
            guard let self, !self.windowRevealed else { return }
            self.skinView.message = "This AIMP skin is still loading…"
            self.revealWindow()
        }
        reloadSelectedSkin()
    }

    required init?(coder: NSCoder) { nil }

    /// A runtime for `skin`, installed at `url`, wired to the player and to the skin's form windows.
    private func makeRuntime(_ skin: AIMPSkin, url: URL) -> AIMPSkinRuntime {
        let runtime = AIMPSkinRuntime(skin: skin, player: currentPlayer(),
                                      records: store.skin(url.deletingPathExtension().lastPathComponent))
        runtime.onStateChange = { [weak self] in
            guard let self else { return }
            self.updateCompanionVisibility()
            self.followLibraryLists()
            // A script that switches the skin's theme (Soot's light and dark) changes its colour links
            // with no load: the next frame reads the style again.
            if self.runtime?.state.script.resourceLinks != self.surfaceStyleLinks { self.requestSurfaceStyleRead() }
        }
        runtime.refreshPlayer = { [weak self] in self?.refreshHostState() }
        // Silent once the clock stops: `onClockChange(false)` below calls `levelMeter.stop()`, which clears
        // its blocks, so `level(at:)` then reads `.silence`.
        runtime.levels = { [levelMeter] in
            let level = levelMeter.level(at: ProcessInfo.processInfo.systemUptime)
            return (AIMPSkinFrameFeedback.level(rms: level.left), AIMPSkinFrameFeedback.level(rms: level.right))
        }
        // The meters run with the skin's clock: playing, and on screen.
        runtime.onClockChange = { [weak self] running in
            guard let self else { return }
            running ? self.levelMeter.start() : self.levelMeter.stop()
        }
        runtime.onAction = { [weak self] action in
            guard let self else { return }
            // A form placed by a script: the deck's view moves or sizes the deck, the materializer a form.
            if case .place(let form, let side, let value) = action {
                if form == AIMPFormRole.mainForm {
                    self.skinView.place(side, value)
                } else if let deck = self.window {
                    self.forms.place(form, side, value, deck: deck)
                }
                return
            }
            if case .action(.mainMinimize) = action, self.showMiniPlayer() { return }
            if case .action(.miniPlayerPinChildren) = action {
                self.store.miniPlayerPinsChildren.toggle()
                self.refreshHostState()
                self.updateCompanionVisibility()
                return
            }
            self.engineHost.perform(action, window: self.window)
            self.refreshHostState()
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
        panel.message = "Select an AIMP skin (\(AIMPSkinImporter.extensionsList), or a .zip from the AIMP catalog)"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        // Selected only here, as the load lands: a skin chosen, or another import started, while
        // this one installed cancels it (`skinLoad`), and its skin installs without being selected.
        skinLoad.run({ [importer] in try await importer.importSkins(from: url) },
                     done: { [weak self] installed in
                         guard let self else { return }
                         if let first = installed.first { self.importer.selection.select(first.name) }
                         self.reloadSelectedSkin(switching: true)
                     },
                     failed: { [weak self] error in
                         // An import started while the first skin loaded cancelled that load: the
                         // selected skin loads again, so the window presents and the opens it held run.
                         if let self, !self.skinPresented { self.reloadSelectedSkin() }
                         let alert = NSAlert()
                         alert.messageText = "“\(url.lastPathComponent)” could not be loaded."
                         alert.informativeText = "\(error.localizedDescription)"
                         alert.runModal()
                     })
    }

    // MARK: - Presenting

    func present(_ shown: (skin: AIMPSkin, url: URL)?, error: Error?) {
        // A skin's first frame is drawn off the main thread, seconds later for a large one: the
        // loader stays up until it shows (`skinView.onFrameShown`).
        holdLoaderUntilFirstFrame(shown != nil)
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
        // its main window) is part of that skin, not a window the user opened: it carries nothing, unless
        // the user opened its library there (`libraryInDeck`, still shown), which carries as a window would.
        // A window the Mini Player hid is open still: the deck's Mini Player ordered it out, not the user.
        // A handoff still pending (the lists just left the deck, NullPlayer's window not yet back: `moveLibrary`) is open too.
        let libraryOpenInDeck = libraryInDeck != nil && (isShowingSurface(.library) || libraryMove != nil)
        let flow = runtime?.flow
        let carried = List.allCases.filter { list in
            let userOpenedInDeck = list == .library && libraryOpenInDeck
            let deckOnly = flow.map { source(list.surface).isDeckOnly($0) } ?? false
            return (list.isOpen || isHeldByMiniPlayer(WindowManager.shared.nativeWindow(for: list.surface)) || userOpenedInDeck)
                && (!deckOnly || userOpenedInDeck)
        }
        // Taken before the swap closes the outgoing windows: the library's frame, for when it leaves the deck again.
        let libraryFrame = WindowManager.shared.nativeWindow(for: .library)?.frame ?? libraryInDeck?.frame
        // The browse mode the library takes across the switch: the deck's browser's while the library is in the deck
        // (the swap tears that browser down), else the native browser's, which is the newer one.
        let libraryMode = libraryOpenInDeck ? libraryHost.browseModeRawValue : nativeLibraryBrowseMode
        // The equalizer likewise: the outgoing skin's own window, or NullPlayer's. One drawn in the
        // deck is part of that skin and carries nothing.
        let equalizerWindow = WindowManager.shared.nativeWindow(for: .equalizer)
        // A docked one stays `Visible` off its page, so only a window of its own counts.
        let equalizerOpen = equalizerForms.contains { runtime?.flow.isVisible($0.name) == true && runtime?.flow.isDocked($0.name) == false }
            || (toggleClosesSurface(.equalizer) && isShowingSurface(.equalizer))
            || equalizerWindow?.isVisible == true || isHeldByMiniPlayer(equalizerWindow)
        let keyboardHolder = NSApp.keyWindow
        swapRuntime(to: shown)
        // No skin draws no frame: the style is the neutral one now.
        if shown == nil { updateSurfaceStyle() } else { requestSurfaceStyleRead() }
        libraryInDeck = nil
        libraryPlacementChecked = nil
        cancelLibraryMove()
        let nativeOpens = carry(carried)
        if carried.contains(.library) { handLibraryToDeck(frame: libraryFrame, browseMode: libraryMode) }
        followLibraryLists()
        // An open equalizer opens the incoming skin's own placement (`source(.equalizer)`), or only the
        // form that stands for NullPlayer's: another equalizer panel is the skin's own keys' to show. A
        // closed one closes every equalizer form, whatever `InitialVisible` says.
        let equalizer = source(.equalizer)
        if equalizerOpen, case .equalizer(let place) = equalizer, let flow = runtime?.flow {
            // Its deck or page is turned on as a toggle turns it, which its forms alone would not do.
            let shown = place.reveal(flow)
            runtime?.setVisible(shown.changes, decks: shown.decks)
        } else {
            runtime?.setVisible(carriedForms(equalizerOpen ? equalizer.forms : equalizerForms, open: equalizerOpen))
        }
        WindowManager.shared.dismissFallbackSurfacesTheSkinProvides()
        fitWindow()
        // A skin's window shows at its first frame (`firstFrameShown`); with none, now.
        if shown == nil { revealWindow() }
        // The main window may come on screen after the skin does.
        DispatchQueue.main.async { [weak self] in self?.updateCompanionVisibility() }
        SkinSurfaceOpens.perform(nativeOpens.map { list in { list.show() } }, beside: window, keyboardFrom: keyboardHolder)
        if nativeOpens.contains(.library), let libraryMode { WindowManager.shared.plexBrowserBrowseMode = libraryMode }
        // Its load scripts say where the skin's lists are (Soot's put the library's in the deck): asked
        // before them, a restored library opened in NullPlayer's window first.
        if let runtime {
            runtime.afterLoadScripts { [weak self] in self?.flushDeferredOpens() }
        } else {
            flushDeferredOpens()
        }
        // The outgoing skin's equalizer was open and the incoming one draws none: NullPlayer's opens.
        // Held behind the Mini Player, it stays so: `syncDeckWithMiniPlayer` brings it back with the deck.
        if equalizerOpen, !equalizer.drawsSurface, !WindowManager.shared.isEqualizerVisible, !isHeldByMiniPlayer(equalizerWindow) {
            SkinSurfaceOpens.perform([{ WindowManager.shared.showEqualizer() }], beside: window, keyboardFrom: keyboardHolder)
        }
    }

    /// A drawn frame shows: the first one's work, then the style if it is waiting for a frame.
    private func frameShown() {
        firstFrameShown()
        if !surfaceStyleFromFrame { requestSurfaceStyleRead() }
        readSurfaceStyleIfAwaiting()
    }

    private func readSurfaceStyleIfAwaiting() { if surfaceStyleAwaitsFrame { updateSurfaceStyle() } }

    /// The style is read at the next frame shown (`frameShown`, or a frame drawn with none).
    private func requestSurfaceStyleRead() { surfaceStyleAwaitsFrame = true }

    /// `surfaceStyle` from the skin on screen and the frame it drew (`AIMPSkinPalette`), posted when it
    /// or the skin it was read for changes, as Sonique's and Audion's are. Read once a skin's frame
    /// shows, and again at the frame after its theme's colour links move. A frame drawn under older
    /// links keeps the read waiting: its ground is the old theme's.
    private func updateSurfaceStyle() {
        if let runtime, skinView.drawnFrame != nil, skinView.drawnFrameLinks != runtime.state.script.resourceLinks { return }
        surfaceStyleAwaitsFrame = false
        surfaceStyleFromFrame = skinView.drawnFrame != nil
        surfaceStyleLinks = runtime?.state.script.resourceLinks
        let style = runtime.map { AIMPSkinPalette.surfaceStyle(for: $0.flow, drawn: skinView.drawnFrame) }
            ?? Self.unskinnedSurfaceStyle
        // The identity moves with the style, so the Spectrum default never pairs a skin with the last one's colours.
        let identity = loadedSkinURL?.path
        guard style != surfaceStyle || identity != surfaceStyleIdentity else { return }
        surfaceStyle = style
        surfaceStyleIdentity = identity
        libraryHost.updateFallbackStyle(style)
        NotificationCenter.default.post(name: .hostedSurfaceStyleDidChange, object: nil)
    }

    /// The loader while a skin's first frame is pending; released by `onFrameShown`.
    private var firstFrameHold: SkinLoadingOverlay.Hold?
    /// Whether the window has been shown: at a skin's first frame, or at once for no skin or an error.
    /// Until then it is transparent, so the dark unskinned panel never shows during a load.
    private var windowRevealed = false

    /// The longest the loader holds for a skin's first frame: a main form that draws no frame (hidden by
    /// its scripts) must not leave it up.
    private static let firstFrameHoldLimit: TimeInterval = 10

    private func holdLoaderUntilFirstFrame(_ hold: Bool) {
        let claim = hold ? loader?.hold(atMost: Self.firstFrameHoldLimit) : nil
        firstFrameHold?.release()
        firstFrameHold = claim
    }

    /// A frame of the skin is on screen: the loader comes down, and the window shows if it has not.
    private func firstFrameShown() {
        holdLoaderUntilFirstFrame(false)
        revealWindow()
    }

    private func revealWindow() {
        guard !windowRevealed else { return }
        windowRevealed = true
        window?.alphaValue = 1
    }

    /// One skin at a time: the outgoing one stops and its windows go, then the incoming one (none
    /// for nil) is installed with its windows, then its load scripts run. Started beside the
    /// outgoing windows, its scripts showed and hid those.
    private func swapRuntime(to shown: (skin: AIMPSkin, url: URL)?) {
        // Kept across a switch, where AIMP 5.40 drops them: switching back finds them as left.
        runtime?.keepRecords()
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
        // The lyrics likewise, for a skin that shows them; `LyricsProvider` keeps them for the session.
        loadLyrics(for: WindowManager.shared.audioEngine.currentTrack)
        // The library source's playlists too: for a server they are a request.
        if runtime?.skin.index.needsSourcePlaylists == true { engineHost.sourcePlaylists.follow() }
        // A skin shown for the first time opens centred, as AIMP opens it, before its load scripts read
        // where it is (Flo 4K works the screen's width out from its centred bar).
        if runtime?.records?.takeFirstShow() == true { skinView.centerOnScreen() }
        // The skin's load scripts read the player as it is (a theme by Night Mode, a restored track).
        refreshHostState()
        runtime?.start()
    }

    /// The skin is up: the opens a launch restored (`deferUntilSkinLoads`), which now open rather than wait.
    private func flushDeferredOpens() {
        skinPresented = true
        let opens = opensAwaitingSkin
        opensAwaitingSkin = []
        SkinSurfaceOpens.perform(opens, beside: window)
    }

    // MARK: - Form windows

    /// Shows the forms the skin's state has visible (a key, a script, the menu) and hides the rest.
    func updateCompanionVisibility() {
        guard let main = window else { return }
        syncDeckWithMiniPlayer(main)
        guard let flow = runtime?.flow else { return }
        forms.update(flow, deck: main, miniPlayerChildren: store.miniPlayerPinsChildren || pointerOverMiniPlayer)
    }

    /// Whether the deck is hidden behind the skin's Mini Player (`AIMPSkinMainWindowController+MiniPlayer`).
    var deckHiddenForMiniPlayer = false
    /// NullPlayer's own windows the Mini Player hid, as a minimize does, to come back with the deck.
    var hiddenWithDeck: [NSWindow] = [] {
        didSet { watchHeldWindows() }
    }
    /// The watch on `hiddenWithDeck`'s windows while it holds any (`watchHeldWindows`).
    var heldWindowsWatch: NSObjectProtocol?
    /// Whether the pointer is over the Mini Player or one of its children, which show while it is
    /// (AIMP 5.40 on Red House's floating bar), and the end of that, a moment after it leaves.
    var pointerOverMiniPlayer = false
    var pointerLeavesMiniPlayer: DispatchWorkItem?

    // MARK: - The skin's own playlist and library (`SkinSurfaceRouter`)

    /// The lists an AIMP skin may draw its own of, which a skin switch carries open or closed. Its
    /// equalizer forms are carried apart (`present`).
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
        var decks: [(site: String, pages: [String], visible: Bool)] = []
        var nativeOpens: [List] = []
        for list in List.allCases {
            switch source(list.surface) {
            case .forms(let own):
                shown += carriedForms(own, open: open.contains(list))
            // A deck that draws its playlist itself needs no window for it (CyberLink PowerPlayer); one
            // the skin's key hides (an AIMP 3.0 deck's dock site) is only ever opened, as a docked form.
            case .deck(let site, let pages):
                if let site, open.contains(list) { decks.append((site, pages, true)) }
            // `.equalizer` is never a playlist's or library's source: the arm only completes the switch.
            case .equalizer, .none:
                if open.contains(list), !list.isOpen { nativeOpens.append(list) }
            }
        }
        runtime?.setVisible(shown, decks: decks)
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

    /// Where the running skin draws `surface`: its forms, its deck, or nowhere (NullPlayer's
    /// window). Every question about a surface reads this one answer.
    private func source(_ surface: SkinSurface) -> AIMPSkinSurfaceSource { AIMPSkinSurfaceSource(surface, flow: runtime?.flow) }

    func drawsSurface(_ surface: SkinSurface) -> Bool { source(surface).drawsSurface }

    func toggleClosesSurface(_ surface: SkinSurface) -> Bool { source(surface).toggleCloses }

    /// The skin's equalizer forms, which a skin switch opens or closes as the equalizer was, not by
    /// the incoming skin's `InitialVisible` or its last record: a switch popped an equalizer open
    /// that was closed before it.
    private var equalizerForms: [AIMPSkin.Companion] { runtime.map { AIMPSkinSurfaceSource.equalizerForms($0.skin) } ?? [] }

    /// A library the user has open that the deck's own lists stand in for, with the frame it was to
    /// open at. A script may take those lists out again (`followLibraryLists`).
    private struct LibraryInDeck { let frame: NSRect? }
    private var libraryInDeck: LibraryInDeck?

    private func handLibraryToDeck(frame: NSRect? = nil, browseMode: Int? = nil) {
        // Its lists in the deck, or its library form docked there: both are the skin's, so both hand over.
        guard drawsSurface(.library) else { return }
        libraryInDeck = LibraryInDeck(frame: frame)
        if let browseMode { libraryHost.browseModeRawValue = browseMode }
    }

    /// NullPlayer's own library browser's browse mode: the newer one while the library is out of the deck, since
    /// the deck's took its last copy as the library left. The routed `plexBrowserBrowseMode` answers the deck's
    /// once it draws the lists, so it cannot supply this.
    private var nativeLibraryBrowseMode: Int? {
        (WindowManager.shared.nativeWindow(for: .library)?.windowController as? LibraryBrowserWindowProviding)?.browseModeRawValue
    }

    /// Whether the library is open on the wrong side: in NullPlayer's window with the skin's lists in the
    /// deck, or handed to the deck with the lists gone from it.
    private var libraryIsMisplaced: Bool {
        if WindowManager.shared.nativeWindow(for: .library)?.isVisible == true { return drawsSurface(.library) }
        return libraryInDeck != nil && !drawsSurface(.library)
    }

    /// How long the skin's lists stay in or out of the deck before an open library follows them: Soot's
    /// went in and out four times in a second as it loaded, NullPlayer's window opening and closing with them.
    private static let libraryMoveDelay: TimeInterval = 0.5
    private var libraryMove: DispatchWorkItem?

    /// The skin state the library placement was last checked against. Placement is a walk of the whole
    /// main form, so it is checked when the state changes, not at each frame drawn.
    private var libraryPlacementChecked: AIMPSkinState?

    /// Keeps an open library in one place as a script moves the skin's lists into the deck and out:
    /// Soot does at a window width, and at each load in a narrow window, its lists in the deck until the
    /// first frame measures it. Asked at each state change (`onStateChange`), as that is what the lists follow.
    private func followLibraryLists() {
        guard let state = runtime?.state, state != libraryPlacementChecked else { return }
        libraryPlacementChecked = state
        guard libraryIsMisplaced else {
            guard libraryMove != nil else { return }
            cancelLibraryMove()
            if skinPresented { flushDeferredOpens() }
            return
        }
        guard libraryMove == nil else { return }
        let move = DispatchWorkItem { [weak self] in self?.moveLibrary() }
        libraryMove = move
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.libraryMoveDelay, execute: move)
    }

    private func cancelLibraryMove() {
        libraryMove?.cancel()
        libraryMove = nil
    }

    /// The lists in the deck, NullPlayer's window gives way to their page; out of it, NullPlayer's opens
    /// in the browse mode the deck's had, as Soot puts back its own library window (`AIOMLRestore`).
    private func moveLibrary() {
        libraryMove = nil
        defer { if skinPresented { flushDeferredOpens() } }
        guard libraryIsMisplaced else { return }
        if drawsSurface(.library) {
            // The window's frame is kept for when the library leaves the deck (`libraryInDeck`).
            let frame = WindowManager.shared.nativeWindow(for: .library)?.frame
            let mode = nativeLibraryBrowseMode
            revealSurface(.library, toggle: false, restoredFrame: frame)
            if let mode { libraryHost.browseModeRawValue = mode }
            WindowManager.shared.dismissFallbackSurfacesTheSkinProvides()
        } else {
            let frame = libraryInDeck?.frame, mode = libraryHost.browseModeRawValue
            libraryInDeck = nil
            SkinSurfaceOpens.perform([{ WindowManager.shared.showPlexBrowser(at: frame) }], beside: window)
            if let mode { WindowManager.shared.plexBrowserBrowseMode = mode }
        }
    }

    /// Whether a playlist manager key shows or hides the playlist: not one the skin's deck shows, which the key
    /// leaves be (#1299). A playlist shown in its own window, or hidden, toggles.
    var playlistManagerTogglesPlaylist: Bool {
        guard let flow = runtime?.flow else { return false }
        let playlist = source(.playlist)
        return !playlist.isDeckOnly(flow) || !playlist.isShown(flow)
    }

    /// Whether the skin's state shows `surface`: one of its forms, in its window or in its dock site
    /// on the deck; the deck's own, while the item holding it shows and its tabbed pages are the active ones.
    func isShowingSurface(_ surface: SkinSurface) -> Bool {
        guard let flow = runtime?.flow else { return false }
        return source(surface).isShown(flow)
    }

    /// A show or toggle of the skin's own forms. Where a form's window opens is the skin's and the
    /// user's (`AIMPSkinFormWindowMaterializer`), so `restoredFrame` is not used.
    func revealSurface(_ surface: SkinSurface, toggle: Bool, restoredFrame: NSRect?) {
        // A page a counter turn moves shows only once the counter lands: a toggle read before then sees the old
        // page, and two toggles in a row would both ask for the same side. It waits for the turn.
        if toggle, runtime?.countersTurning == true {
            runtime?.whenCountersLand { [weak self] in self?.revealSurface(surface, toggle: toggle, restoredFrame: restoredFrame) }
            return
        }
        let open = toggle ? !isShowingSurface(surface) : true
        switch source(surface) {
        case .forms(let forms): runtime?.setVisible(forms.map { ($0.name, open) })
        // The deck's own playlist or library: its key's show and hide (Crysis 2 Nanosuite's `PlaylistFrame`).
        case .deck(let site, let pages): if let site { runtime?.setVisible([], decks: [(site, pages, open)]) }
        case .equalizer(let place):
            guard let flow = runtime?.flow else { break }
            if open || !place.closes {
                let shown = place.reveal(flow)
                runtime?.setVisible(shown.changes, decks: shown.decks)
            } else if let form = place.form {
                runtime?.setVisible(form.name, false)
            }
        case .none: break
        }
        if surface == .library {
            if open { handLibraryToDeck(frame: restoredFrame) } else {
                // A close ends a handoff still pending (`followLibraryLists`), which would reopen it, and the
                // native browser it would open is dismissed with the deck's library.
                libraryInDeck = nil
                cancelLibraryMove()
                WindowManager.shared.dismissFallbackSurfacesTheSkinProvides()
            }
        }
    }

    /// A playlist, library or equalizer show waits for the first skin: until it is up, nothing says
    /// whether the skin draws its own (a launch restores the playlist before the skin has loaded), so
    /// NullPlayer's would open and then close again.
    func deferUntilSkinLoads(_ surface: SkinSurface, _ open: @escaping () -> Void) -> Bool {
        // A library on its way out of the deck opens in NullPlayer's window shortly (`followLibraryLists`): what is
        // asked of it meanwhile (a restored session's browse mode, in a narrow Soot) waits for that window.
        let libraryIsLeaving = surface == .library && libraryMove != nil && libraryInDeck != nil && !drawsSurface(.library)
        guard [SkinSurface.playlist, .library, .equalizer].contains(surface), !skinPresented || libraryIsLeaving else { return false }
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
        forms.recordPlaces(scaleChanged: true)
    }

    func mainWindowSize(atScale scale: CGFloat) -> NSSize? {
        let size = skinView.displaySize
        return NSSize(width: size.width * scale, height: size.height * scale)
    }

    /// Sizes the window to the form at the current scale, holding its top-left corner, or its
    /// canvas's where the window showed `oldShown` of it and the skin's visible corner has not moved on
    /// it since: Analogue draws a wider soft shadow while its window is key, and holding the window's
    /// corner moved the deck at each click on it and away from it (#1161). The windows
    /// docked under the deck move with its bottom edge (GX-F90's AMP key grows the deck over the
    /// playlist under it), and those docked to its right with its right edge (Himera's playlist key).
    private func fitWindow(fromDockingFrame oldDocking: NSRect? = nil, showing oldShown: CGRect? = nil) {
        guard let window else { return }
        let old = oldDocking ?? WindowManager.shared.dockingFrame(of: window)
        let insets = WindowManager.shared.dockingInsets(of: window)
        let corner = NSPoint(x: window.frame.minX, y: window.frame.maxY)
        // A skin's first measure opens it at the corner its window has.
        let onCanvas = skinView.windowTopLeft(forCanvasTopLeft: skinView.canvasTopLeft(forWindowTopLeft: corner, showing: skinView.hasMeasured ? oldShown : nil))
        let topLeft = Self.refitTopLeft(corner, onCanvas: onCanvas, visibleFrom: old, insets: insets, scale: skinView.uiScale)
        // AppKit carries child windows with a parent that moves; those docked to it stand by what stood
        // still, and `carryWindowsDocked` moves the ones whose edge did move. Not its shadow, a child
        // too, which goes with it.
        let children = (window.childWindows ?? []).filter(WindowManager.shared.snapTargetWindows().contains).map { ($0, $0.frame.origin) }
        WindowManager.shared.withProgrammaticWindowFrameChange {
            AIMPSkinFormWindowMaterializer.fit(window, to: skinView, topLeft: topLeft)
            for (child, origin) in children where child.frame.origin != origin { child.setFrameOrigin(origin) }
        }
        WindowManager.shared.carryWindowsDocked(window, fromDockingFrame: old)
    }

    /// Where a refit puts the window's top-left corner: `onCanvas`, where its canvas stands still, if the
    /// skin's visible corner then stays where `old` has it (only the shadow around it changed), else
    /// `corner`, where it is (a panel opened beside or above the rest). Within two skin pixels: a
    /// rounded corner's edge reads a pixel off as the shadow behind it changes.
    static func refitTopLeft(_ corner: NSPoint, onCanvas: NSPoint, visibleFrom old: NSRect, insets: NSEdgeInsets, scale: CGFloat) -> NSPoint {
        let near = 2 * scale
        return abs(onCanvas.x + insets.left - old.minX) <= near && abs(onCanvas.y - insets.top - old.maxY) <= near ? onCanvas : corner
    }

    /// The skin's form windows made so far, which `WindowManager` docks, raises and re-places
    /// (`SkinOwnedWindowsProviding`): snap targets only, never centre-stack members, as a form is an
    /// authored canvas of its own size, with no column to join.
    var managedSkinWindows: [ManagedSkinWindow] { forms.materializedAuxiliaryWindows.map { ManagedSkinWindow(window: $0) } }

    // MARK: - Host state

    func refreshHostState() {
        runtime?.update(player: currentPlayer())
    }

    /// The player now, with the playing track's artwork.
    private func currentPlayer() -> AIMPSkinPlayerSnapshot {
        engineHost.refreshPlaylist()
        var player = engineHost.snapshot(coverArt: coverArt, waveform: waveform)
        player.miniPlayerPinsChildren = store.miniPlayerPinsChildren
        player.playlistShowsDetails = store.playlistShowsDetails
        if let lyrics {
            let line = lyrics.lyrics.lineIndex(at: WindowManager.shared.audioEngine.currentTime).map { lyrics.lyrics.texts[$0] } ?? ""
            player.lyrics = lyrics.text
            player.lyricsLine = line
            var hasher = Hasher()
            hasher.combine(lyrics.textHash)
            hasher.combine(line)
            player.lyricsKey = hasher.finalize()
        }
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
        loadLyrics(for: track)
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
            // The columns are reduced off the main thread (a task here would inherit main), then shown.
            let samples = snapshot.samples
            let columns = await Task.detached { WaveformDrawing.makeColumnAmplitudes(samples: samples, pixelWidth: 512) }.value
            guard !Task.isCancelled, self.mediaTrackID == track.id else { return }
            self.waveform = columns
            self.refreshHostState()
        }
    }

    /// The playing track's lyrics from NullPlayer's sources (`skills/lyrics`), only for a skin that
    /// shows them: for a server track the lookup is a request.
    private func loadLyrics(for track: Track?) {
        lyricsTask?.cancel()
        lyrics = nil
        guard let track, runtime?.skin.index.showsLiveLyrics == true else { return }
        lyricsTask = Task { [weak self] in
            let found = await LyricsProvider.answer(for: track).lyrics
            guard !Task.isCancelled, let self, WindowManager.shared.audioEngine.currentTrack?.id == track.id else { return }
            self.lyrics = found.map { found in
                let text = found.texts.joined(separator: "\n")
                return (found, text, text.hashValue)
            }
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

    /// The Classic window's display bands. An AIMP skin's spectrum is its own analysis
    /// (`AIMPSkinAnalyzer`, read by the runtime's frames), so these reach only the effects surfaces.
    func updateSpectrum(_ levels: [Float]) {
        skinView.updateEffectsSpectrum(levels)
        forms.updateEffectsSpectrum(levels)
    }

    func skinDidChange() {}
    func windowVisibilityDidChange() {
        runtime?.updateClock()
        refreshHostState()
        updateCompanionVisibility()
    }

    deinit {
        if let lyricsObserver { NotificationCenter.default.removeObserver(lyricsObserver) }
    }

    /// The app is quitting: the skin's counters and pages are kept, as AIMP keeps them at a clean exit.
    func prepareForTermination() { runtime?.keepRecords() }

    func prepareForUITeardown() {
        cancelLibraryMove()
        releaseHeldWindows()
        engineHost.stop()
        // After the form windows: each view's detach updates the clock, which a playing deck on
        // screen would start again.
        forms.teardown()
        runtime?.keepRecords()
        runtime?.stop()
        libraryHost.teardown()
        levelMeter.stop()
        skinLoad.cancel()
        holdLoaderUntilFirstFrame(false)
        artworkTask?.cancel()
        waveformTask?.cancel()
        lyricsTask?.cancel()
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
        skinView.refreshSizingCursor()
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

    /// The companion windows, checked while shown (AIMP lists them in its own menu), then the skin's
    /// credits where it has any (`AIMPSkinAbout`), for the context menu.
    func skinMenuItems() -> [NSMenuItem] {
        guard let runtime else { return [] }
        let windows = forms.menuItems(runtime.flow) { [weak runtime] name, visible in runtime?.setVisible(name, visible) }
        return windows + [AIMPSkinAbout.menuItem(for: runtime.skin.archive)].compactMap { $0 }
    }

    func menu(for popup: AIMPSkinPopup, clickedRow: Int?, at point: NSPoint?, from view: AIMPSkinMainView) -> NSMenu? {
        guard runtime != nil else { return nil }
        playlistMenu.window = view.window
        return Self.popupMenu(popup, playlist: playlistMenu, clickedRow: clickedRow, effects: view.effectsMenu(at: point)) { [weak self] action in
            self?.runtime?.perform(.action(action))
        }
    }

    var playlistCommands: AIMPSkinPlaylistMenuTarget { playlistMenu }

    /// The deck's window, or the form's, refits.
    func skinViewDidChangeDisplaySize(_ view: AIMPSkinMainView, fromDockingFrame oldDocking: NSRect?, shown oldShown: CGRect) {
        if view === skinView {
            fitWindow(fromDockingFrame: oldDocking, showing: oldShown)
            forms.recordPlaces()
        } else {
            forms.fitWindow(of: view, showing: oldShown)
        }
    }

    /// A form that starts or stops drawing anything shows or hides its window; the deck's first
    /// measure of a skin lets the forms waiting on it show (`AIMPSkinMainView.hasMeasured`).
    func skinViewDidChangeContent(_ view: AIMPSkinMainView) {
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

extension AIMPSkinMainWindowController: SkinLibraryBrowseProviding {
    /// The browse mode of the skin's own library lists, while the skin draws them.
    var libraryBrowseMode: Int? {
        get { drawsSurface(.library) ? libraryHost.browseModeRawValue : nil }
        set { if drawsSurface(.library) { libraryHost.browseModeRawValue = newValue } }
    }
}
