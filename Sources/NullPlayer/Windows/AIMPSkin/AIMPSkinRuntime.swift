import AppKit

/// One loaded skin, running: its scripts' state, what the player shows, and the scripts and timers
/// that move between them. The window controller owns one per skin and every view showing one of
/// the skin's forms (the deck, its speakers, its playlist) draws from it and changes it, so there is
/// one state rather than a copy per window kept in step. The scripts run off the main thread
/// (`scripts`); what they change of the state comes back to it here.
@MainActor
final class AIMPSkinRuntime {
    let skin: AIMPSkin

    /// The player as the engine last reported it (`update(player:)`).
    private(set) var player: AIMPSkinPlayerSnapshot
    private var playlistMatches: AIMPSkinHostState.PlaylistMatches?

    /// What a script reads outside a frame (a click's handler, a key's counter, the load scripts):
    /// the player, with no window's feedback.
    var host: AIMPSkinHostState { host(feedback: .init()) }

    /// The skin's state and the player as bindings read them, outside a frame.
    var flow: AIMPSkinDataflow { AIMPSkinDataflow(skin: skin, host: host, state: state) }

    /// What `view`'s frame reads at `clock`: the player, with the skin's meters and the window's
    /// pointer, gauges and last frame's measurements.
    func host(drawnBy view: AIMPSkinMainView, clock: Double) -> AIMPSkinHostState {
        let spectra = spectrumOverride.map { AIMPSkinAnalyzer.Spectra(mix: $0, left: $0, right: $0) }
            ?? (features.analyzes ? analyzer.bands(at: clock) : .silent)
        if features.spectrogram { spectrogram.record(spectra.mix, at: clock) }
        let level = levels()
        return host(feedback: AIMPSkinFrameFeedback(clock: clock, levelL: level.left, levelR: level.right, spectra: spectra,
                                             spectrogram: spectrogram,
                                             pointer: view.pointer, hoverRects: view.hoverRects,
                                             playlistRowsShown: view.playlistViewportShown?.rows,
                                             gaugeLevels: gaugesBy[ObjectIdentifier(view)]?.levels ?? [:]))
    }

    private func host(feedback: AIMPSkinFrameFeedback) -> AIMPSkinHostState {
        AIMPSkinHostState(player: player, feedback: feedback, playlistMatches: playlistMatches, places: places,
                          maximized: Set(views.filter(\.sizing.isMaximized).map(\.scriptName)), keyForm: keyForm,
                          monitors: Dictionary(views.compactMap { view in view.scriptMonitor.map { (view.scriptName, $0) } },
                                               uniquingKeysWith: { first, _ in first }))
    }

    /// The form whose window is the key one; with no window at all (the probe), the main form's. So it is
    /// until the deck has measured the skin: a skin opens as it looks in use, at the corner its window was
    /// saved at then. Opened with the shadow of a window not key (Analogue's, 16 px less), the deck stood
    /// that much further left at each launch.
    private var keyForm: String? {
        if let deck = views.first(where: { $0.formName == nil }), !deck.hasMeasured { return AIMPFormRole.mainForm }
        let windowed = views.filter { $0.window != nil }
        guard !windowed.isEmpty else { return AIMPFormRole.mainForm }
        return windowed.first { $0.window?.isKeyWindow == true }?.scriptName
    }

    /// A window of the skin came to the front or left it: a form's `Active` moved, which scripts
    /// and bindings read (#1121), so every window measures and draws again.
    func keyWindowChanged() {
        views.forEach { $0.invalidateContent() }
        scheduleTick()
    }

    /// Where each form's window is, by form name, as the scripts read it.
    private var places: [String: CGRect] {
        Dictionary(views.compactMap { view in view.scriptPlace.map { (view.scriptName, $0) } },
                   uniquingKeysWith: { first, _ in first })
    }

    /// The skin's own state (tab pages, counters, script variables).
    var state = AIMPSkinState() {
        didSet {
            guard state != oldValue else { return }
            if state.lists.playlistSearch != oldValue.lists.playlistSearch { matchPlaylist() }
            if state.script.config != oldValue.script.config { records?.setConfig(state.script.config) }
            onStateChange?()
            // Timers, animators and lamps move every frame; only the rest can change what shows,
            // so only then does the next frame measure it again.
            if state.layoutMoved(from: oldValue) { views.forEach { $0.invalidateContent() } }
            if let change = sizeChange(from: oldValue) { views.forEach { $0.refit(pages: change.pages, shown: change.shown) } }
            // A change a tick makes is drawn by that tick; any other runs one on the next turn.
            if !ticking { scheduleTick() }
        }
    }

    /// What a state change asks of each window's size, nil for none: `pages` for a page turned or a layout
    /// counter moved (a page turned or an item shown anywhere, by another window's key, a script or a menu,
    /// may change what a window needs: Kantaris-Teyp's settings window shows its main window's track-info
    /// panel; LX-tix's main-window keys show its settings and equalizer panels), `shown` for an item shown,
    /// hidden, docked or sized.
    private func sizeChange(from old: AIMPSkinState) -> (pages: Bool, shown: Bool)? {
        let turned = state.script.objects.values(\.activePage) != old.script.objects.values(\.activePage)
        let visibility = state.script.objects.values(\.visible) != old.script.objects.values(\.visible)
        // A form docked in a dock site shown or hidden, docked or undocked, is measured as a page
        // turn is in a window the user sizes, and as an item shown in a fixed one: AIMP 5.40 gives
        // back its site's room and takes it again (Bliss Compact Dark's 450x647 window is 450x247
        // with its docked playlist closed; fixed Himera's 1261x700 is 907x700).
        let sites = skin.index.siteOf.keys.contains { form in
            state.script[form].visible != old.script[form].visible || state.script[form].docked != old.script[form].docked
        }
        // A counter an item's `Visibility` reads moves the layout as a page turn does: A4's third
        // layout and its fourth dock the same forms and differ only by `Theme_Style`, which shows
        // one bottom panel or the other (775 against 928 px wide in AIMP 5.40).
        let counted = layoutCounters.contains { state.script[$0].counter != old.script[$0].counter }
        let pages = turned || sites || counted
        // An item's size or margins a script set refit a fixed window as an item shown does: AIMP
        // 5.40 sizes Soot's settings window to its rows once its timer has measured their captions.
        let sized = state.script != old.script && state.script.layouts != old.script.layouts
        guard pages || visibility || sized else { return nil }
        return (pages, visibility || sites || sized)
    }

    /// The counters an item's `Visibility` binding reads directly.
    private lazy var layoutCounters: Set<String> = Set(skin.index.byName.values.flatMap { element -> [String] in
        guard case .item(let item) = element else { return [] }
        return item.gates.compactMap(\.source).filter { name in
            if case .counter? = skin.index.providers[name]?.kind { return true }
            return false
        }
    })

    /// The output levels a frame draws, 0–1 each (AIMP's `LevelL`/`LevelR` over 145,
    /// `AIMPSkinFrameFeedback.level(rms:)`): the window's meter, silent once its clock stops; a probe's own.
    var levels: () -> (left: Double, right: Double) = { (0, 0) }
    /// The skin's own analysis of the PCM, read at each frame (`host(drawnBy:clock:)`); running only
    /// while a window with a spectrum, spectrogram, waveform or visualization handler is seen and playing (`updateClock`).
    private lazy var analyzer = AIMPSkinAnalyzer()
    /// A spectrum drawn in place of the analyzer's: the probes and sweeps that drive a skin's
    /// visualization without audio (`AIMPRenderDumpTests`).
    var spectrumOverride: [Double]?
    /// What the skin's controls and scripts need, found in one pass over every control, named or not (a
    /// spectrum in an unnamed control is still drawn). A waveform or a visualization handler reads the
    /// spectrum's mix too, so either one needs the analysis running.
    private lazy var features: (spectrum: Bool, spectrogram: Bool, analyzes: Bool) = {
        var spectrum = false, spectrogram = false, analyzes = !skin.index.visualizationHandlers.isEmpty
        for control in skin.index.controls {
            switch control.kind {
            case .spectrum, .visualization:
                spectrum = true
                analyzes = true
            case .spectrogram:
                spectrogram = true
                analyzes = true
            case .waveForm:
                analyzes = true
            default:
                break
            }
        }
        return (spectrum, spectrogram, analyzes)
    }()
    /// The spectrum as each frame drew it, kept only for a skin with a spectrogram.
    private var spectrogram = AIMPSkinSpectrumHistory()

    /// Where what the skin asks of the player goes (from a key, a control, a timer or a script): the
    /// window controller's wiring. A view sends its commands through `perform`.
    var onAction: ((AIMPSkinCommand) -> Void)?
    /// The state or the player moved (the controller shows and hides the skin's windows by it).
    var onStateChange: (() -> Void)?
    /// The clock started (true) or stopped: the skin's meters are measured only while it runs.
    var onClockChange: ((Bool) -> Void)?
    /// Re-reads the player's snapshot. The system clock reads its time from the snapshot, and while
    /// the clock is stopped nothing else refreshes it as the time moves (`wakeForTimers`).
    var refreshPlayer: (() -> Void)?

    /// Where the skin's scripts run: off the main thread, each job from the state the last left.
    private(set) lazy var scripts = AIMPSkinScriptScheduler(skin: skin) { [weak self] in
        (self?.state ?? AIMPSkinState(), self?.player ?? AIMPSkinPlayerSnapshot())
    }

    /// What is kept of this skin across launches (`AIMPSkinStore`), by its installed name; nil keeps
    /// nothing (the probe's and tests' runtimes).
    let records: AIMPSkinStore.Skin?

    /// `player`: the player now (a new skin's scripts load against it).
    init(skin: AIMPSkin, player: AIMPSkinPlayerSnapshot, records: AIMPSkinStore.Skin? = nil) {
        self.skin = skin
        self.player = player
        self.records = records
        matchPlaylist()
        // AIMP 5.40's visualization is off until chosen: a skin's visualization display shows its
        // own picture (4X's triangle, Kantaris's "AIMP PLAYER"; AIMP_TASKS.md row 81).
        state.script.visualMode = records?.visualMode ?? .off
        state.script.config = records?.config ?? [:]
        // Where the skin's counters were left, before its load scripts run, as AIMP restores them,
        // wrapped by the `Module` the skin declares now.
        let flow = self.flow
        for (name, position) in records?.counters ?? [:] where flow.keepsCounter(name) {
            state.script[name].counter = flow.wrapped(position, counter: name)
        }
        // The page each group was left on, by its name, also before the load scripts run: a page
        // the skin no longer has is dropped.
        for (group, page) in records?.pages ?? [:] where flow.keepsPage(group) {
            if let index = skin.index.groups[group]?.firstIndex(of: page) { state.script[group].activePage = index }
        }
    }

    /// What AIMP writes of the skin as it closes (a skin switch, the app quitting), not as it
    /// changes: where its counters were left (`keepCounters`) and the page each group was left on
    /// (`keepPages`).
    func keepRecords() {
        keepCounters()
        keepPages()
    }

    /// Keeps where the skin's counters were left (`AIMPSkinStore.Skin.counters`): those away from
    /// their `PositionDefault`, as AIMP 5.40 writes them (Denon Classic Style's `Dur_Counter`, default 9,
    /// is written at 0; at 9 it is not). Called as the skin goes (a skin switch, the app quitting), not
    /// as they move, as AIMP writes them only as it closes: an animation's counter moves every frame
    /// (Denon Classic Style's `Frame_L_Counter`).
    private func keepCounters() {
        guard let records else { return }
        let flow = self.flow
        records.setCounters(state.script.objects.values(\.counter).filter { name, position in
            guard flow.keepsCounter(name), let provider = skin.index.providers[name] else { return false }
            return position != flow.wrapped(provider.positionDefault, counter: name)
        })
    }

    /// Keeps the page each group was left on (`AIMPSkinStore.Skin.pages`): those off the page the
    /// skin opens it on, as counters are kept off their default. The page the group shows
    /// (`AIMPSkinDataflow.activePage`): a script's turn past its ends shows, and is kept as, the end.
    private func keepPages() {
        guard let records else { return }
        let flow = self.flow
        records.setPages(skin.index.groups.reduce(into: [:]) { kept, entry in
            let (group, pages) = entry
            guard flow.keepsPage(group), !pages.isEmpty else { return }
            let page = flow.activePage(group)
            if page != (skin.index.initialPages[group] ?? 0) { kept[group] = pages[page] }
        })
    }

    /// Steps the visualization screen (`acVisualNext`, `acVisualPrev`) through its modes and each effect, and
    /// keeps the choice: the mode for the skin, the effect for the family. A script's step (`byUser` false)
    /// walks the modes only, keeping the skin's mode: the family's effect is the user's to choose.
    @MainActor func stepVisual(by steps: Int, byUser: Bool = true) {
        let mode = state.script.visualMode
        guard byUser else { return setVisual(mode.stepped(by: steps)) }
        let current: AIMPVisualStop = mode == .effects ? .effect(SkinEffectSelection.aimp.index) : .mode(mode)
        switch AIMPVisualMode.stepped(from: current, by: steps, effects: SkinEffectSelection.catalogue.count) {
        case .mode(let mode): setVisual(mode)
        case .effect(let index): runEffect(SkinEffectSelection.catalogue[index].id)
        }
    }

    /// Runs the catalogue effect `id` on the visualization screen, kept for the family (`SkinEffectSelection.aimp`).
    @MainActor func runEffect(_ id: String) {
        SkinEffectSelection.aimp.select(id)
        setVisual(.effects)
    }

    /// What the visualization screen draws (its right-click menu), kept for the skin.
    func setVisual(_ mode: AIMPVisualMode) {
        state.script.visualMode = mode
        records?.setVisualMode(mode)
    }

    /// What the player shows now. A changed playlist (a new build of it) chooses no row, unless
    /// only its file sizes filled in; a new track scrolls the skin's own playlist to it
    /// (`followPlayingRow`), at a new index or at the same one (the playing row removed, the next
    /// track loaded in its place), but not the same track shifted to another index or replaced
    /// where it stands.
    func update(player new: AIMPSkinPlayerSnapshot) {
        let old = player
        guard new != old else { return }
        player = new
        let playlistMoved = new.playlist != old.playlist
        if playlistMoved { matchPlaylist() }
        var state = self.state
        if playlistMoved, !Self.onlySizesMoved(new.playlist, old.playlist) { state.lists.select(nil) }
        // Another playlist lit than where the user left the tabs: they show it.
        if let place = state.lists.playlistTabs, place.lit != new.litPlaylist { state.lists.playlistTabs = nil }
        // A new track: another entry playing (`playingEntry`), not the same one at another index.
        // Removing, inserting or moving a row above it shifts its index, and AIMP 5.40 does not
        // jump to the playing row then (4X All-in-One: Delete on a row above it). Entries that
        // share a file (a cue sheet's tracks, a file queued twice) are each their own; one
        // replaced where it stands is the same.
        if new.playingEntry != old.playingEntry { followsPlayingRow = true }
        followPlayingRow(in: &state)
        // A form's `Visible` may be bound to the player (a provider): it follows a player change too,
        // not only a change of the skin's own state (which tells it itself, `state`).
        let stateMoved = state != self.state
        self.state = state
        if !stateMoved { onStateChange?() }
        scheduleTick()
        updateClock()
    }

    /// Opens one of the source's playlists. `scroll`: where the tabs stood when one was double-clicked, which
    /// they keep, it under the pointer; with none (the "Playlists list" menu) they come round to it.
    func openPlaylist(_ id: String, from scroll: AIMPSkinTabScroll? = nil) {
        let first = scroll.flatMap { player.playlistTabs.dropFirst($0.shown.lowerBound).first }
        perform(.openPlaylist(id))
        // After it is lit, which ends any earlier place.
        state.lists.playlistTabs = first.map { .init(first: $0.id, lit: id) }
    }

    /// The playlist tabs `tabs` further on (back where negative).
    func scrollPlaylistTabs(_ scroll: AIMPSkinTabScroll, by tabs: Int) {
        let shown = player.playlistTabs, top = scroll.top(movedBy: tabs, from: state.lists.playlistTabs?.top(in: shown))
        guard shown.indices.contains(top) else { return }
        state.lists.playlistTabs = .init(first: shown[top].id, lit: player.litPlaylist)
    }

    /// Whether a new build of the playlist only filled in file sizes (read off the main thread after
    /// a rebuild, for the totals): the same tracks in the same rows, so a row chosen meanwhile stays
    /// chosen. Each row keeps its title, length, folder and type, and its size unless it had none:
    /// two tracks of one title and length from different folders, or of different sizes, swapped,
    /// are a move. A build whose rows are all the same moved its tracks (`AIMPSkinAudioEngineHost`
    /// builds anew only for a change), so it is not one; nor is one whose tracks moved (`order`),
    /// though its sizes filled in with it: two entries of one file swapped read the same.
    static func onlySizesMoved(_ new: AIMPSkinPlayerSnapshot.Playlist, _ old: AIMPSkinPlayerSnapshot.Playlist) -> Bool {
        guard new.order == old.order, new.rows.count == old.rows.count, new.rows != old.rows else { return false }
        return zip(new.rows, old.rows).allSatisfy { new, old in
            new.title == old.title && new.seconds == old.seconds && new.group == old.group && new.codec == old.codec
                && (old.bytes == 0 || new.bytes == old.bytes)
        }
    }

    /// The skin's playlist as its last frame drew it; nil before one.
    private var playlistViewport: AIMPSkinPlaylistViewport?
    /// A track change (or a skin just loaded) whose playing row still has to be scrolled to: it
    /// waits for a frame to say how many rows the playlist shows.
    private var followsPlayingRow = true

    /// A window's playlist was drawn at `viewport` (`AIMPSkinMainView.notePlaylistViewport`).
    func notePlaylistViewport(_ viewport: AIMPSkinPlaylistViewport) {
        playlistViewport = viewport
        guard followsPlayingRow else { return }
        var state = self.state
        followPlayingRow(in: &state)
        self.state = state
    }

    /// Selects the playing track and scrolls the skin's own playlist to it, among the rows its quick
    /// search leaves, by the rule every family's playlist follows (`PlayingRowPlacement`): the least
    /// scroll that shows it, or under shuffle the row centred. It becomes the one row selected and
    /// the focused one, as AIMP 5.40 moves both to each new track, over a row clicked meanwhile, and
    /// to the playing one at launch (4X, CYBERWAVE, 2026-12-18). Rows are as tall as their headers
    /// make them, so the rule runs over each row's top in points, and the row it lands on is picked
    /// from those tops.
    private func followPlayingRow(in state: inout AIMPSkinState) {
        // A frame drawn before the details were turned on or off measured other rows: the next one is waited for.
        guard followsPlayingRow, let viewport = playlistViewport, viewport.metrics.details == player.playlistShowsDetails else { return }
        followsPlayingRow = false
        let shown = host.playlistIndices(matching: state.lists.playlistSearch)
        guard player.playlistIndex >= 0, let row = shown.firstIndex(of: player.playlistIndex) else { return }
        state.lists.select(player.playlistIndex)
        let tracks = player.playlist.rows
        let group = { (position: Int) in tracks[shown[position]].group }
        var tops: [CGFloat] = [], total: CGFloat = 0
        for position in shown.indices {
            tops.append(total)
            total += viewport.metrics.band(opensGroup: AIMPSkinPlaylistMetrics.opensGroup(group, at: position))
        }
        let band = viewport.metrics.band(opensGroup: AIMPSkinPlaylistMetrics.opensGroup(group, at: row))
        let offset = PlayingRowPlacement(shuffle: player.shuffle).offset(
            itemTop: tops[row], itemHeight: band, viewport: viewport.room,
            current: tops[min(state.lists.playlistTop, tops.count - 1)], contentHeight: total)
        // A centred row takes the top at or above its place; an edge fit takes the first top that
        // leaves its foot in view.
        if player.shuffle {
            state.lists.playlistTop = tops.lastIndex { $0 <= offset } ?? 0
        } else {
            state.lists.playlistTop = tops.firstIndex { $0 >= offset } ?? tops.count - 1
        }
    }

    /// The quick search's matches, worked out once per playlist and search: the window asks every
    /// frame. Stale ones (another search, an earlier playlist) are not answered from.
    private func matchPlaylist() {
        let search = state.lists.playlistSearch
        playlistMatches = .init(search: search, generation: player.playlist.generation, indices: host.playlistIndices(matching: search))
    }

    /// The views drawing this skin's forms; the deck's (`formName` nil) gives the clock its pointer.
    private var views: [AIMPSkinMainView] { attached.compactMap(\.view) }
    private var attached: [WeakView] = []
    private struct WeakView { weak var view: AIMPSkinMainView? }

    /// The quick search key in a window with no search box: the playlist's, in another window that
    /// draws the playlist (a companion form's). False when none does.
    func beginPlaylistSearch(except view: AIMPSkinMainView) -> Bool {
        views.contains { $0 !== view && $0.beginSearch(of: .playlist) }
    }

    /// Show Playing in a window with no playlist of its own: the window that draws the playlist does it.
    func showPlayingRow(except view: AIMPSkinMainView) -> Bool {
        views.contains { $0 !== view && $0.showPlayingRow() }
    }

    func attach(_ view: AIMPSkinMainView) {
        attached.removeAll { $0.view == nil || $0.view === view }
        attached.append(WeakView(view: view))
        updateClock()
    }

    func detach(_ view: AIMPSkinMainView) {
        attached.removeAll { $0.view == nil || $0.view === view }
        autoHiddenBy[ObjectIdentifier(view)] = nil
        gaugesBy[ObjectIdentifier(view)] = nil
        updateClock()
    }

    /// What `AutoHide` hid in each view's form as last drawn. The skin's bindings read the items
    /// hidden in the windows on screen (`AIMPSkinState.Script.autoHidden`): a docked form's own window,
    /// closed, measures nothing.
    private var autoHiddenBy: [ObjectIdentifier: Set<String>] = [:]

    /// Holds the bindings' set still where it and the deck's size feed each other (row 141).
    private var autoHideHold = AIMPSkinAutoHideHold()

    func noteAutoHidden(_ hidden: Set<String>, by view: AIMPSkinMainView, clock: Double) {
        autoHiddenBy[ObjectIdentifier(view)] = hidden
        let onScreen = Set(views.filter(\.isOnScreen).map(ObjectIdentifier.init))
        let union = autoHiddenBy.filter { onScreen.contains($0.key) }.values.reduce(into: Set<String>()) { $0.formUnion($1) }
        if let settled = autoHideHold.settle(union, current: state.script.autoHidden, clock: clock) {
            state.script.autoHidden = settled
        }
    }

    /// Each view's gauges, eased frame by frame toward what it last drew.
    private var gaugesBy: [ObjectIdentifier: AIMPSkinGauges] = [:]

    /// `view` drew `gauges` at `clock`: its levels move toward them.
    func easeGauges(_ gauges: [AIMPSkinControl.ID: AIMPSkinGauges.Gauge], drawnBy view: AIMPSkinMainView, clock: Double) {
        gaugesBy[ObjectIdentifier(view), default: AIMPSkinGauges()].ease(gauges, playing: player.playState == .playing, clock: clock)
    }

    /// The skin's load scripts, once, with the actions they ask for.
    func start() {
        run(.load) { [weak self] _ in
            guard let self else { return }
            self.loadScriptsRan = true
            let waiting = self.awaitingLoadScripts
            self.awaitingLoadScripts = []
            waiting.forEach { $0() }
        }
    }

    /// Runs `body` once the load scripts have run, now if they have. A skin stopped before its load lands
    /// drops `body` with the load's completion (`stop` cancels the scripts): the controller's queue of
    /// deferred opens is shared across skins, and the next skin's own load drains it, so none is lost.
    func afterLoadScripts(_ body: @escaping () -> Void) {
        if loadScriptsRan { body() } else { awaitingLoadScripts.append(body) }
    }
    private var loadScriptsRan = false
    private var awaitingLoadScripts: [() -> Void] = []

    /// Stops the clock and drops the scripts' work still to land; the skin is going.
    func stop() {
        scripts.cancel()
        if features.analyzes { analyzer.setNeeded(false) }
        tickScheduled = false
        // Paused, a skin timer's wake may be due: it would run a frame for a skin that is gone.
        timerWake?.invalidate()
        timerWake = nil
        guard let clock else { return }
        clock.invalidate()
        self.clock = nil
        onClockChange?(false)
    }

    // MARK: - The clock

    /// The one clock every window of the skin runs on: 30 frames a second while playing and on
    /// screen, 60 while a spectrum is shown (AIMP 5.40 draws 36.5 spectrum frames a second, A133);
    /// nothing otherwise, where a change runs a single tick instead, and a skin timer
    /// due wakes it (`wakeForTimers`).
    private var clock: Timer?
    /// The interval `clock` was made at, nil while it is stopped.
    private var clockInterval: TimeInterval?
    /// The wake-up for the next skin timer due while the clock is stopped.
    private var timerWake: Timer?
    /// Set while a tick's scripts' changes are taken: the state they settle is drawn by that tick.
    private var ticking = false
    private var tickScheduled = false

    /// Whether any of the skin's windows has a running line.
    private lazy var hasRunningLine: Bool = {
        func holds(_ item: AIMPSkinItem) -> Bool {
            item.controls.contains { $0.kind.key?.role == .runningLine } || item.items.contains(where: holds)
        }
        return ([nil] + skin.companions.map(\.name)).contains { skin.index.form($0).map(holds) ?? false }
    }()

    /// Whether a playlist on its way turns a spinner, in its tab.
    private lazy var drawsPlaylistTabs = skin.index.drawsPlaylistTabs

    /// Whether a window shows the system clock (`AIMPSkinControl.showsClock`); stopped, such a skin
    /// wakes on each half second to redraw it (`nextClockDue`).
    lazy var showsClock: Bool = skin.index.controls.contains { $0.showsClock(in: skin.index) }

    /// The next half-second edge after `now` while a clock is shown: its colons blink on each edge
    /// (`Flashing` is the even half second, `AIMPSkinHostState`), and its time moves with the snapshot.
    func nextClockDue(after now: Double) -> Double? {
        showsClock ? (floor(now * 2) + 1) / 2 : nil
    }

    /// The earlier of the skin's next timer and its clock's next edge, nil when neither is due.
    private func nextWakeDue(after now: Double) -> Double? {
        switch (nextTimerDue(), nextClockDue(after: now)) {
        case let (timer?, clock?): return min(timer, clock)
        case let (timer?, nil): return timer
        case let (nil, clock?): return clock
        case (nil, nil): return nil
        }
    }

    /// Starts or stops the clock as playing and being seen say: a skin sent to the tray, minimized,
    /// or covered by other windows draws nothing, runs no scripts and measures no levels.
    func updateClock() {
        // The clock is for a window; the probe's windowless views tick on their own.
        let seen = views.contains { $0.window != nil && $0.isSeen }
        // The effects surfaces follow the same playing and seen state, whether or not a frame draws.
        views.forEach { $0.updateEffectsActivity() }
        // Paused, a skin with a running line keeps running: AIMP 5.40 scrolls Web Player's title
        // on while paused (and empties it when stopped, `AIMPSkinDataflow.runningText`).
        // A playlist on its way turns a spinner in its tab, playing or not.
        let wanted = (player.playState == .playing || player.playState == .paused && hasRunningLine
            || player.openingPlaylist != nil && drawsPlaylistTabs) && seen
        let spectrumShown = seen && player.playState == .playing && features.spectrum
        if features.analyzes { analyzer.setNeeded(seen && player.playState == .playing) }
        let interval = spectrumShown ? 1.0 / 60 : 1.0 / 30
        guard wanted != (clock != nil) || (wanted && interval != clockInterval) else {
            // Stopped and seen again with a skin timer running but no wake armed (it came due while
            // every window was hidden, which arms none): one tick runs it and arms the next.
            if !wanted, seen, timerWake == nil, nextTimerDue() != nil || showsClock { scheduleTick() }
            // Every window hidden or covered: a wake armed while one was seen is dropped.
            if !views.contains(where: \.isSeen) {
                timerWake?.invalidate()
                timerWake = nil
            }
            return
        }
        clock?.invalidate()
        clock = nil
        clockInterval = wanted ? interval : nil
        timerWake?.invalidate()
        timerWake = nil
        if wanted {
            // In the common modes, so it keeps running while a button is held: AppKit tracks a held
            // mouse in its event-tracking mode, where a default-mode timer waits, and the skin's own
            // timers run here (Sony TC-RX80's REW/FF seek every 100 ms while held).
            let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.tick() }
            }
            RunLoop.main.add(timer, forMode: .common)
            clock = timer
        } else {
            scheduleTick()
        }
        onClockChange?(wanted)
    }

    /// One tick on the next turn, however many changes ask for it before then; while the clock runs,
    /// its next tick draws them.
    func scheduleTick() {
        guard clock == nil, !tickScheduled else { return }
        tickScheduled = true
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.tickScheduled else { return }
                self.tick()
            }
        }
    }

    /// One frame of the skin: due timers fire, visualization handlers run, then scripts whose input
    /// moved, over what the deck shows at `clock`; when they have run (off the main thread), every
    /// window draws once. The actions the scripts ask for go out last, so what they change is drawn
    /// by the next tick, never inside this one.
    func tick(at clock: Double? = nil, woken: Bool = false) {
        tickScheduled = false
        let deck = views.first { $0.formName == nil }
        let now = clock ?? deck?.scheduler.probeClock ?? CACurrentMediaTime()
        let drawn = deck.map { host(drawnBy: $0, clock: now) } ?? host(feedback: .init(clock: now))
        let asked = CACurrentMediaTime()
        scripts.run([.frame], host: drawn, coalesces: true) { [weak self] outcomes in
            guard let self, let outcome = outcomes.first else { return }
            self.ticking = true
            self.apply(outcome.changes)
            self.ticking = false
            // A window off screen (a docked form's own) draws only to measure its content. Woken
            // for a timer alone, a frame that changed nothing draws nothing.
            if !(woken && outcome.changes.isEmpty) {
                for view in self.views where view.isOnScreen || view.contentDirty { view.render(clock: now) }
            }
            self.send(outcome, byUser: false)
            self.wakeForTimers(after: now, late: CACurrentMediaTime() - asked)
        }
    }

    /// While the clock is stopped (nothing playing), the skin's timers still run, as AIMP's do: a
    /// tick when the next one is due, at most ten a second. Soot's volume ring shows on a volume
    /// change and its 2.1-s timer hides it; stopped, it stayed. A shown system clock also wakes it on
    /// each half second (`nextClockDue`), to move its time and blink its colons. `late`: how long the
    /// frame's scripts took to land after `now` was read, taken off the wait so the timer fires when it is due.
    private func wakeForTimers(after now: Double, late: Double) {
        timerWake?.invalidate()
        timerWake = nil
        guard clock == nil, let due = nextWakeDue(after: now), views.contains(where: \.isSeen) else { return }
        let delay = max(0.1, due - now - max(0, late))
        let wake = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.clock == nil else { return }
                self.timerWake = nil
                // A shown clock's wake redraws the deck even when no script changed: its colons blink.
                let clockShown = self.showsClock
                if clockShown { self.refreshPlayer?() }
                self.tick(woken: !clockShown)
            }
        }
        RunLoop.main.add(wake, forMode: .common)
        timerWake = wake
    }

    /// When the next skin timer that drives something fires (`AIMPSkinScript.Engine.fireTimers`),
    /// on the clock its last firing was read on; nil when none is running. One with no `Action`
    /// link does nothing when it fires: Kantaris-Teyp's `Forward` and `Backward`, every 100 ms,
    /// woke a stopped deck to redraw it ten times a second.
    private func nextTimerDue() -> Double? {
        let flow = self.flow
        return skin.index.timers.compactMap { name, timer -> Double? in
            guard !timer.bindings.all("Action").isEmpty else { return nil }
            let script = state.script[name]
            if script.timerEnabled == false { return nil }
            if let gate = timer.bindings["Accessibility"], flow.value(of: gate) == 0 { return nil }
            let interval = AIMPSkinFormat.tickedInterval(script.timerInterval ?? timer.interval ?? AIMPSkinIndex.Provider.defaultInterval)
            return (state.animation[name].timerFired ?? 0) + interval
        }.min()
    }

    /// What the scripts changed, over the state as it stands now.
    private func apply(_ changes: AIMPSkinState.Changes) {
        guard !changes.isEmpty else { return }
        var state = self.state
        changes.apply(to: &state)
        self.state = state
    }

    /// Sends what the scripts ask of the player. The first job whose budget ran out is logged: the
    /// scripts it stopped run again when their input next moves, rather than stalling anything now.
    /// Scripts the user's input did not run (the frame's, timers', load handlers') may not ask for an
    /// action that needs it (`AIMPAction.needsUserInput`).
    private func send(_ outcome: AIMPSkinScript.Outcome, byUser: Bool) {
        if outcome.spentBudget, !reportedSpentBudget {
            reportedSpentBudget = true
            NSLog("AIMPSkin: '%@' scripts ran out of their per-frame budget", skin.name)
        }
        for command in outcome.commands {
            if !byUser, case .action(let action) = command, action.needsUserInput { continue }
            perform(command, byUser: byUser)
        }
    }
    private var reportedSpentBudget = false

    /// Runs `job` as an event (with its own budget, unless inside `asOneEvent`): what it changes and
    /// asks for is taken when it lands, then `done` hears whether it did anything. `byUser`: a press
    /// of the user's asked for it, not the pointer passing over (`AIMPAction.needsUserInput`).
    private func run(_ job: AIMPSkinScript.Job, byUser: Bool = true, done: (@MainActor (Bool) -> Void)? = nil) {
        let asked = Asked(job: job, byUser: byUser && job != .load, done: done)
        if event != nil {
            event?.append(asked)
        } else {
            run([asked])
        }
    }

    /// A job, whether the user's press asked for it, and what hears whether it did anything.
    private typealias Asked = (job: AIMPSkinScript.Job, byUser: Bool, done: (@MainActor (Bool) -> Void)?)

    private func run(_ jobs: [Asked]) {
        guard !jobs.isEmpty else { return }
        scripts.run(jobs.map(\.job), host: host) { [weak self] outcomes in
            for (outcome, asked) in zip(outcomes, jobs) {
                self?.apply(outcome.changes)
                self?.send(outcome, byUser: asked.byUser)
                asked.done?(outcome.didSomething)
            }
        }
    }

    /// The jobs `asOneEvent` is gathering.
    private var event: [Asked]?

    /// Runs `body` as one event: every script it runs shares one budget (a pointer move over several
    /// controls' handlers), and they go to the scripts' queue together.
    func asOneEvent(_ body: () -> Void) {
        guard event == nil else { return body() }
        event = []
        body()
        let jobs = event ?? []
        event = nil
        run(jobs)
    }

    /// A command the user's input asks of the player directly (a click, a drag, the wheel, a held
    /// key, a list row played), or a script, timer or handler asks for. AIMP's window actions
    /// (`AIMPAction.performer`) go to the deck's view, which does them as a click on it
    /// does; the rest go to the player.
    /// `byUser` false for a script's command: a script's Stop stops playback but leaves a recording
    /// running; only the user's Stop (or Record) ends one, and opens its tag dialog.
    func perform(_ command: AIMPSkinCommand, byUser: Bool = true) {
        if case .action(let action) = command, action.performer != .player,
           let deck = views.first(where: { $0.formName == nil }) {
            return deck.perform(action, byUser: byUser)
        }
        sendToPlayer(command, byUser: byUser)
    }

    /// Hands a command to the player (the window controller's wiring). A user's Stop stops a recording too.
    /// The deck's view calls this for the player's actions it is sent, so it never routes back here.
    func sendToPlayer(_ command: AIMPSkinCommand, byUser: Bool = true) {
        if byUser, case .action(.playerStop) = command { AudioRecorder.shared.stop() }
        onAction?(command)
    }

    // MARK: - Changing the state

    /// Moves a skin counter to `position` and runs what its scripts ask for.
    func setCounter(_ name: String, to position: Int) { run(.setCounter(name, to: position)) }

    /// Runs a skin event handler with `sender` as `Sender`, and the actions it asks for; `done`
    /// hears whether it did anything, once it has run. `byUser` false for the pointer's handlers
    /// (entering, moving over, leaving): they may not ask for what only a press may.
    func runHandler(_ handler: String, sender: String, arguments: [String: Double] = [:], byUser: Bool = true,
                    done: (@MainActor (Bool) -> Void)? = nil) {
        run(.handle(handler, sender: sender, arguments: arguments), byUser: byUser, done: done)
    }

    /// Moves a skin counter as `step` says from its position, wrapped by its `Module`: a click on a
    /// counter key, or `notches` of the wheel.
    func stepCounter(_ name: String, by step: AIMPSkinStep, notches: Int = 1) {
        run(.stepCounter(name, by: step, notches: notches))
    }

    /// Moves a skin counter `steps` positions, stopping at its ends.
    func moveCounter(_ name: String, by steps: Int) { run(.moveCounter(name, by: steps)) }

    /// Turns a tabbed group to the page `step` gives from the current one, wrapped to its tab count.
    func turnPage(_ group: String, by step: AIMPSkinStep) {
        let flow = self.flow
        let count = flow.skin.index.groups[group]?.count ?? 0
        guard count > 0 else { return }
        let current = Double(flow.activePage(group))
        // A skin's step expression may evaluate to anything (`AIMPSkinStep.next` holds it to an `Int`).
        let next = AIMPSkinFormat.integer(step.next(from: current) ?? current)
        showPage(group, AIMPSkinDataflow.wrappedPage(next, count: count))
    }

    /// Steps tabbed group `group` `steps` pages from the one shown, stopping at its ends (the wheel
    /// over a selector); false for a group with no pages.
    func stepPage(_ group: String, by steps: Int) -> Bool {
        let flow = self.flow
        let count = skin.index.groups[group]?.count ?? 0
        guard count > 0 else { return false }
        showPage(group, min(max(flow.activePage(group) + steps, 0), count - 1))
        return true
    }

    /// Shows page `page` of tabbed group `group`, a click's or the wheel's; a mirrored page's group
    /// turns with it (`AIMPSkinIndex.mirrors`), as one change: what watches the state never sees
    /// one group turned and its mirror not.
    func showPage(_ group: String, _ page: Int) {
        let flow = self.flow
        var state = self.state
        state.turn(group, to: page, mirroring: true, flow: flow)
        self.state = state
    }

    /// Shows a hidden item, or hides a shown one; for a form NullPlayer's window stands for
    /// (`AIMPSkinDataflow.standIn`), opens or closes that window.
    func toggle(_ item: String) {
        if let stand = flow.standIn(for: item) { return perform(.action(stand.opens)) }
        setVisible(item, flow.value(item, "Visibility") == 0)
    }

    /// Shows or hides a form or item over its bindings (`AIMPSkinState.override`).
    func setVisible(_ name: String, _ visible: Bool) { setVisible([(name, visible)]) }

    /// Shows or hides several forms or items, and deck sites, as one change, each over its bindings as
    /// they stood before it. A deck site that is a tabbed group's page (FUi's `Library`) turns its group,
    /// as the skin's own page keys do: shown, every tabbed page around it (`pages`, outermost first) turns
    /// to it too, and its script `Visible` gives way to its pages; hidden, it turns its group to the
    /// group's next page (`Playlists`), never to none, and only while it is on its page. A page's
    /// `Visibility` set alone does not turn it. A site that is no tabbed page (Office2016's `Library_TAB`)
    /// turns none of its own, but the pages around it turn to it as they would. A group that follows a
    /// counter (Soot's `liAioContent`) is turned by the counter, after the change, as the skin's key does,
    /// so what else reads it follows.
    func setVisible(_ changes: [(name: String, visible: Bool)], decks: [(site: String, pages: [String], visible: Bool)] = []) {
        guard !changes.isEmpty || !decks.isEmpty else { return }
        let flow = self.flow
        let index = flow.skin.index
        var state = self.state
        for change in changes { state.override(.visible, of: change.name, to: change.visible, flow: flow) }
        var counters: [(counter: String, position: Int)] = []
        func turn(_ group: String, to page: Int) {
            guard let counterTurn = flow.counterTurn(group, to: page) else {
                state.turn(group, to: page, mirroring: true, flow: flow)
                return
            }
            state.release(.page, of: group)
            counters.append(counterTurn)
        }
        for deck in decks {
            let route = deck.pages + [deck.site]
            let tab = index.tabOf[deck.site], count = tab.flatMap { index.groups[$0.group]?.count } ?? 0
            if deck.visible {
                for name in route {
                    guard let page = index.tabOf[name] else { continue }
                    turn(page.group, to: page.index)
                    state.release(.visible, of: name)
                }
                if count < 2 { state.override(.visible, of: deck.site, to: true, flow: flow) }
            } else if let tab, count > 1 {
                guard route.allSatisfy({ flow.isOnActivePage($0) }) else { continue }
                turn(tab.group, to: (tab.index + 1) % count)
                state.release(.visible, of: deck.site)
            } else {
                state.override(.visible, of: deck.site, to: false, flow: flow)
            }
        }
        self.state = state
        for turn in counters {
            counterTurnsOut += 1
            // Not a press: a skin switch or an automatic library handoff turns the page, as the load does (`run`).
            run(.setCounter(turn.counter, to: turn.position), byUser: false) { [weak self] _ in self?.counterTurnLanded() }
        }
    }

    /// Counter turns `setVisible` sent that have not landed: the page they move shows only then.
    private var counterTurnsOut = 0
    private var countersLanded: [() -> Void] = []

    /// Whether a counter turn is still out (`setVisible`).
    var countersTurning: Bool { counterTurnsOut > 0 }

    /// Runs `body` once the counter turns out have landed, now if none is out.
    func whenCountersLand(_ body: @escaping () -> Void) {
        if countersTurning { countersLanded.append(body) } else { body() }
    }

    private func counterTurnLanded() {
        counterTurnsOut -= 1
        guard counterTurnsOut == 0 else { return }
        let waiting = countersLanded
        countersLanded = []
        waiting.forEach { $0() }
    }
}
