import AppKit

@MainActor
final class WMPPlaylistSurfaceView: NSView {
    var onAction: ((WMPTransportAction, WMPHostValue?) -> Void)?
    /// A row of a *library* playlist was chosen to play: `(the playlist, row)` (W136).
    var onPlayLibrary: ((WMPWidgetScriptState.PlaylistRows, Int) -> Void)?
    /// The library source's playlists, below Play in its menu.
    var playlistMenuItems: (() -> [NSMenuItem])?
    private var snapshot = WMPHostSnapshot()
    /// The library playlist the skin pointed this control at (`playlist1.playlist = …`), drawn in
    /// place of the current playlist until the skin points it back. Nil is the current playlist.
    private var libraryRows: WMPWidgetScriptState.PlaylistRows?
    private var rows: [WMPPlaylistItemSnapshot] { libraryRows?.items ?? snapshot.playlistItems }
    /// The ▶ row: the playing track in the current playlist, or — for a library playlist — the
    /// row whose file is the one playing, if it is in there at all.
    private var playingRow: Int {
        guard let libraryRows else { return snapshot.playlistIndex }
        let playing = snapshot.metadata.sourceURL
        guard !playing.isEmpty else { return -1 }
        return libraryRows.items.firstIndex { $0.sourceURL == playing } ?? -1
    }
    /// The cursor row: where the arrow keys move from, and the row that follows the playing track.
    private var selectedIndex = -1
    /// Every highlighted row. Shift- and Cmd-click extend it past the cursor, so the host playlist
    /// menu's Remove, Crop and Invert have a selection to act on (W272).
    /// `private(set)` for the W272 selection tests, as `firstVisibleIndex` is for W246's.
    private(set) var selectedRows: Set<Int> = []
    private var selectionAnchor: Int?
    private var lastPlayingIndex = -1
    /// The row drawn at the top. `private(set)` rather than `private` so the W246 scrolling tests
    /// can read the position back: the alternative is asserting on rendered text, which measures
    /// the font rather than the scroll.
    private(set) var firstVisibleIndex = 0
    /// A track-change scroll that arrived before the surface had a height (`followPlayingRow`).
    private var needsTrackReveal = false
    /// Points of precise scrolling delta not yet worth a whole row.
    private var scrollRemainder: CGFloat = 0
    private let rowHeight: CGFloat = 18
    private var style = WMPSurfacePalette(viewID: "").surfaceStyle

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    func update(_ snapshot: WMPHostSnapshot) {
        // What this surface actually draws, before the update: the rows, the play marker, the
        // highlight and the scroll position. A host refresh arrives with every clock tick and
        // behind every present, and marking the view dirty unconditionally redrew the whole list
        // 11.8 times a second with all four of them unchanged (W224). Nothing else in `snapshot`
        // reaches `draw`.
        let drawnItems = rows
        let drawnPlaying = playingRow
        let drawnSelection = selectedRows
        let drawnScroll = firstVisibleIndex
        self.snapshot = snapshot
        // The highlight follows the track that is playing. Seeding it once and leaving it there
        // left every WMP skin's playlist highlighting row 1 for the whole session while the play
        // marker walked down the list on its own — reported against `nvidia`, but this surface is
        // shared by every skin that declares a `<PLAYLIST>`, so it was all of them. A click or an
        // arrow key still moves the highlight; the next track change takes it back, the way WMP's
        // own playlist does.
        var trackChanged = false
        let playing = playingRow
        if playing != lastPlayingIndex {
            lastPlayingIndex = playing
            // A selection of several rows is the user's, and survives a track change.
            if rows.indices.contains(playing), selectedRows.count <= 1 {
                selectedIndex = playing
                selectedRows = [playing]
                selectionAnchor = playing
                trackChanged = true
            }
        }
        if selectedIndex < 0 {
            selectedIndex = playing
            if rows.indices.contains(playing) { selectedRows = [playing]; selectionAnchor = playing }
        }
        selectedIndex = min(selectedIndex, rows.count - 1)
        selectedRows = selectedRows.filter { $0 < rows.count }
        // **Scrolling to the selection is an event, not a state (W246).** A host refresh arrives
        // ~12 times a second whether or not anything moved, and pulling the scroll position back
        // onto `selectedIndex` from every one of them clamped `firstVisibleIndex` into
        // `selected - visibleRows + 1 ... selected` permanently: a wheel gesture moved the list and
        // the next refresh put it back within ~85 ms. Measured live on `Xbox Live Skin` with a
        // 200-row playlist — 70 wheel events down reached row 19 and stopped, 40 back up reached
        // row 2 and stopped, because the playing row was pinned to the bottom and then the top of
        // an 11-row window. The list could not be scrolled at all beyond one page around the
        // current track. A refresh that changes nothing now only *clamps* the scroll position into
        // the list; the track change is what still scrolls it, the way WMP's own playlist does.
        if trackChanged { followPlayingRow() } else { clampScroll() }
        if drawnItems != rows || drawnPlaying != playing
            || drawnSelection != selectedRows || drawnScroll != firstVisibleIndex {
            needsDisplay = true
        }
        setAccessibilityValue(selectedIndex >= 0 ? selectedIndex + 1 : 0)
    }

    /// The playlist is a native surface, but its colours are authored by the WMP skin.  Keeping
    /// that palette here avoids the generic black AppKit list appearing inside a coloured skin.
    func update(libraryRows: WMPWidgetScriptState.PlaylistRows?) {
        guard libraryRows != self.libraryRows else { return }
        // A different list under the same control starts at its top, unselected.
        self.libraryRows = libraryRows
        firstVisibleIndex = 0
        restartSelection()
        needsDisplay = true
    }

    /// The queue changed under the selection, which indexes rows of the queue as it was: start it
    /// again on the playing row, as the Classic and Modern playlists' `reloadData` do, so Assign EQ
    /// Profile never writes to rows the user picked in a queue that is gone (M48). A library
    /// playlist on screen is not the queue, and keeps its selection.
    func queueDidChange() {
        if libraryRows == nil { restartSelection() }
        needsDisplay = true
    }

    /// Drop the selection; the next `update` seeds it on the playing row.
    private func restartSelection() {
        selectedIndex = -1
        selectedRows = []
        selectionAnchor = nil
        lastPlayingIndex = -1
        update(snapshot)
    }

    func apply(style: SkinnedSurfaceStyle) {
        guard self.style != style else { return }
        self.style = style
        needsDisplay = true
    }

    /// Scroll to the playing row on a track change, by `PlayingRowPlacement`'s rule (centred under
    /// shuffle). A new skin's — or a newly opened pane's — surface takes its first snapshot at 0x0,
    /// before its frame: scrolled then, it reads as one row and pins the playing row to the top, so
    /// the scroll waits for the frame (`setFrameSize`).
    private func followPlayingRow() {
        needsTrackReveal = bounds.height < rowHeight
        guard !needsTrackReveal else { return }
        #if DEBUG
        wmpWidgetTrace("playlist scroll shuffle=\(snapshot.shuffle) bounds=\(bounds.size) selected=\(selectedIndex) rows=\(rows.count) first=\(firstVisibleIndex)")
        #endif
        scrollSelectionIntoView(PlayingRowPlacement(shuffle: snapshot.shuffle))
    }

    /// Put `selectedIndex` on screen, and clamp the position when the playlist shrinks under it.
    private func scrollSelectionIntoView(_ placement: PlayingRowPlacement = .edge) {
        let visibleRows = max(1, Int(bounds.height / rowHeight))
        guard selectedIndex >= 0 else { clampScroll(); return }
        firstVisibleIndex = placement.firstRow(showing: selectedIndex, visibleRows: visibleRows,
                                               firstRow: firstVisibleIndex, rowCount: rows.count)
    }

    /// Keep the scroll position inside the list without moving it otherwise — the half of
    /// `scrollSelectionIntoView` that a refresh which changed nothing is still entitled to run.
    private func clampScroll() {
        let visibleRows = max(1, Int(bounds.height / rowHeight))
        let maximum = max(0, rows.count - visibleRows)
        firstVisibleIndex = max(0, min(maximum, firstVisibleIndex))
    }

    override func draw(_ dirtyRect: NSRect) {
        // `bounds`, never `dirtyRect`: AppKit is free to hand a view a dirty rect larger than
        // itself — here the whole 596x468 window arrives as {{-269, -26}, {596, 468}} in this
        // view's coordinates — and a layer-backed view does not clip it (`masksToBounds` is
        // false). Filling it painted this surface's translucent wash over the entire skin.
        #if DEBUG
        wmpWidgetTrace("playlist draw rows=\(rows.count) bounds=\(bounds.size) selected=\(selectedIndex) first=\(firstVisibleIndex)")
        #endif
        style.background.setFill(); bounds.fill()
        let visibleRows = max(1, Int(bounds.height / rowHeight))
        let rows = rows, playing = playingRow
        let truncating = NSMutableParagraphStyle()
        truncating.lineBreakMode = .byTruncatingTail
        let fields = PlaylistRowFields.current
        let dimsSelection = UnfocusedSelection.dims(in: window)
        let selectionFill = dimsSelection ? UnfocusedSelection.fill(style.selectionBackground) : style.selectionBackground
        let selectionText = dimsSelection ? UnfocusedSelection.text(style.selectionText, toward: style.text) : style.selectionText
        var scrolling: (text: String, rect: NSRect, color: NSColor)?
        for index in firstVisibleIndex..<min(rows.count, firstVisibleIndex + visibleRows) {
            let rect = NSRect(x: 0, y: CGFloat(index - firstVisibleIndex) * rowHeight,
                              width: bounds.width, height: rowHeight)
            let selected = selectedRows.contains(index)
            if selected {
                selectionFill.setFill()
                rect.fill()
            }
            // NullPlayer's own playlist row: `N. Artist - Title`, the duration right-aligned.
            let item = rows[index]
            let color = selected ? selectionText : (index == playing ? style.currentText : style.text)
            let attributes: [NSAttributedString.Key: Any] = [
                .font: Self.rowFont, .paragraphStyle: truncating, .foregroundColor: color]
            var textRect = rect.insetBy(dx: 4, dy: 1)
            if item.duration > 0 {
                let duration = WMPHostSnapshot.timeString(item.duration)
                let width = duration.size(withAttributes: attributes).width
                duration.draw(in: NSRect(x: textRect.maxX - width, y: textRect.minY, width: width,
                                         height: textRect.height), withAttributes: attributes)
                textRect.size.width -= width + 6
            }
            let title = fields.text(title: item.title, artist: item.artist, album: item.album, isVideo: item.isVideo)
            let label = "\(index + 1). " + EQProfileResolver.queueTitle(title, marked: item.hasEQProfile)
            let size = label.size(withAttributes: attributes)
            if index == playing, size.width > textRect.width {
                // The playing row scrolls a title that does not fit, as every family's playlist does.
                // One line tall, so the layer's vertical centring lands on the static rows' baseline.
                scrolling = (label, NSRect(x: textRect.minX, y: textRect.minY,
                                           width: textRect.width, height: size.height), color)
            } else {
                label.draw(in: textRect, withAttributes: attributes)
            }
        }
        placeMarquee(scrolling)
    }

    private static let rowFont = NSFont.systemFont(ofSize: 11)

    /// The playing row's scrolling title, at Classic's playlist speed. The layer runs its own clock,
    /// so a scroll step repaints nothing here.
    private lazy var marquee: ModernMarqueeLayer = {
        let marquee = ModernMarqueeLayer()
        marquee.scrollSpeed = 24
        marquee.scrollGap = 30
        marquee.textFont = Self.rowFont
        layer?.addSublayer(marquee)
        return marquee
    }()

    private func placeMarquee(_ row: (text: String, rect: NSRect, color: NSColor)?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let row {
            marquee.frame = row.rect
            if marquee.textColor != row.color { marquee.textColor = row.color }
        }
        // Empty text stops the layer's clock.
        marquee.text = row?.text ?? ""
        marquee.isHidden = row == nil
        CATransaction.commit()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { placeMarquee(nil) }
    }

    /// Redraw on this window's focus changes: the selection dims while it is not key (M54).
    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        let center = NotificationCenter.default
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            center.removeObserver(self, name: name, object: window)
            if let newWindow {
                center.addObserver(self, selector: #selector(keyStateDidChange), name: name, object: newWindow)
            }
        }
    }

    @objc private func keyStateDidChange() { needsDisplay = true }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        if needsTrackReveal {
            followPlayingRow()
            needsDisplay = true
        }
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let index = firstVisibleIndex + Int(point.y / rowHeight)
        guard rows.indices.contains(index) else { return }
        if event.modifierFlags.contains(.shift) {
            let anchor = selectionAnchor ?? selectedRows.min() ?? index
            selectedRows = Set(min(anchor, index)...max(anchor, index))
        } else if event.modifierFlags.contains(.command) {
            if selectedRows.contains(index) { selectedRows.remove(index) } else { selectedRows.insert(index) }
            selectionAnchor = index
        } else {
            selectedRows = [index]
            selectionAnchor = index
        }
        selectedIndex = index; needsDisplay = true; window?.makeFirstResponder(self)
        if event.clickCount > 1 { play(index) }
    }

    /// **NullPlayer's own playlist menu, since the skin authors none (W272).** WMP supplied these
    /// rows from its own menus, so no skin draws them. A library preview is read-only: its editing
    /// rows are disabled.
    override func menu(for event: NSEvent) -> NSMenu? {
        let point = convert(event.locationInWindow, from: nil)
        let index = firstVisibleIndex + Int(point.y / rowHeight)
        let menu = PlaylistMenuBuilder.menu(target: self, clickedRow: rows.indices.contains(index) ? index : nil, state: .init(
            selectedRows: selectedRows, hasTracks: !rows.isEmpty, canEdit: libraryRows == nil),
            autoenablesItems: false)
        PlaylistMenuBuilder.offerPlaylists(playlistMenuItems?() ?? [], in: menu, belowPlay: true)
        return menu
    }

    /// WMP plays a row of whichever playlist the control shows: a library playlist becomes the
    /// current one, starting at that row.
    private func play(_ index: Int) {
        if let libraryRows { onPlayLibrary?(libraryRows, index) }
        else { onAction?(.playPlaylistItem(index), nil) }
    }

    /// A wheel event carries a distance, and this surface used to read only its sign (W246): every
    /// event moved the list by exactly one row, so a trackpad flick that delivers hundreds of
    /// points of precise delta moved a 200-row playlist one row, and reaching its end took one
    /// event per row. Precise deltas accumulate in points — a fractional remainder is kept so slow
    /// scrolling is not rounded away to nothing — and line deltas move a row each, carrying the
    /// system's own wheel acceleration with them.
    override func scrollWheel(with event: NSEvent) {
        let rows: Int
        if event.hasPreciseScrollingDeltas {
            scrollRemainder -= event.scrollingDeltaY
            rows = Int((scrollRemainder / rowHeight).rounded(.towardZero))
            scrollRemainder -= CGFloat(rows) * rowHeight
        } else {
            scrollRemainder = 0
            rows = -Int(event.scrollingDeltaY.rounded(event.scrollingDeltaY < 0 ? .down : .up))
        }
        guard rows != 0 else { return }
        firstVisibleIndex += rows
        clampScroll()
        needsDisplay = true
    }

    override func keyDown(with event: NSEvent) {
        if libraryRows == nil, event.modifierFlags.contains(.option), selectedIndex >= 0,
           [125, 126].contains(event.keyCode) {
            let destination = max(0, min(rows.count - 1,
                                         selectedIndex + (event.keyCode == 125 ? 1 : -1)))
            if destination != selectedIndex {
                onAction?(.movePlaylistItem(selectedIndex, destination), nil)
                selectedIndex = destination; selectedRows = [destination]; selectionAnchor = destination
            }
            return
        }
        switch event.keyCode {
        case 125, 126:
            selectedIndex = event.keyCode == 125 ? min(rows.count - 1, selectedIndex + 1)
                                                 : max(0, selectedIndex - 1)
            if event.modifierFlags.contains(.shift), let anchor = selectionAnchor {
                selectedRows = Set(min(anchor, selectedIndex)...max(anchor, selectedIndex))
            } else if selectedIndex >= 0 {
                selectedRows = [selectedIndex]; selectionAnchor = selectedIndex
            }
        case 36, 76: if selectedIndex >= 0 { play(selectedIndex) }
        // A library playlist is read-only to a skin, so delete only edits the current one.
        case 51, 117: if !selectedRows.isEmpty, libraryRows == nil {
            for index in selectedRows.sorted(by: >) { onAction?(.removePlaylistItem(index), nil) }
            selectedIndex = selectedRows.min() ?? selectedIndex
            selectedRows = [selectedIndex]; selectionAnchor = selectedIndex
        }
        default: super.keyDown(with: event); return
        }
        scrollSelectionIntoView()
        needsDisplay = true
    }
}

/// The host playlist menu's actions. Queue edits go straight to the engine, as NullPlayer's own
/// playlist does; the next host refresh redraws the rows.
extension WMPPlaylistSurfaceView: PlaylistMenuTarget {
    private func selectOnly(_ rows: Set<Int>) {
        selectedRows = rows
        selectionAnchor = rows.min()
        if let first = rows.min() { selectedIndex = first }
        needsDisplay = true
    }

    @objc func selectForMenu(_ row: Int) { selectOnly([row]) }

    @objc func playSelected(_ sender: Any?) {
        guard let index = selectedRows.min() else { return }
        play(index)
    }
    @objc func removeSelected(_ sender: Any?) {
        guard libraryRows == nil else { return }
        PlaylistMenuBuilder.removeTracks(at: selectedRows)
        selectOnly([])
    }
    @objc func removeAll(_ sender: Any?) {
        guard libraryRows == nil else { return }
        WindowManager.shared.audioEngine.clearPlaylist()
        selectOnly([]); firstVisibleIndex = 0
    }
    @objc func removeDeadFiles(_ sender: Any?) {
        guard libraryRows == nil else { return }
        PlaylistMenuBuilder.removeDeadFiles()
        selectOnly([])
    }
    @objc override func selectAll(_ sender: Any?) { selectOnly(Set(rows.indices)) }
    @objc func selectNone(_ sender: Any?) { selectOnly([]) }
    @objc func invertSelection(_ sender: Any?) { selectOnly(Set(rows.indices).subtracting(selectedRows)) }
    @objc func cropSelection(_ sender: Any?) {
        guard libraryRows == nil else { return }
        PlaylistMenuBuilder.cropPlaylist(to: selectedRows)
        selectOnly(Set(0..<WindowManager.shared.audioEngine.playlist.count)); firstVisibleIndex = 0
    }
    @objc func sortByTitle(_ sender: Any?) { sort(.title) }
    @objc func sortByArtist(_ sender: Any?) { sort(.artist) }
    @objc func sortByAlbum(_ sender: Any?) { sort(.album) }
    @objc func sortByFilename(_ sender: Any?) { sort(.filename) }
    @objc func sortByPath(_ sender: Any?) { sort(.path) }
    @objc func reverse(_ sender: Any?) {
        guard libraryRows == nil else { return }
        WindowManager.shared.audioEngine.reversePlaylist()
    }
    @objc func randomize(_ sender: Any?) {
        guard libraryRows == nil else { return }
        WindowManager.shared.audioEngine.shufflePlaylist()
    }
    @objc func showFileInfo(_ sender: Any?) {
        guard libraryRows == nil, let index = selectedRows.min() else { return }
        PlaylistMenuBuilder.showFileInfo(forTrackAt: index)
    }

    private func sort(_ criteria: AudioEngine.SortCriteria) {
        guard libraryRows == nil else { return }
        WindowManager.shared.audioEngine.sortPlaylist(by: criteria)
    }
}

@MainActor
final class WMPDropdownPlaylistSurfaceView: NSPopUpButton {
    var onAction: ((WMPTransportAction, WMPHostValue?) -> Void)?

    func update(_ snapshot: WMPHostSnapshot) {
        let fields = PlaylistRowFields.current
        // A menu built here, not `addItems(withTitles:)`, which drops repeated titles and shifts
        // every later row off the queue's index by one per repeat.
        let rows = NSMenu()
        for item in snapshot.playlistItems {
            rows.addItem(withTitle: fields.text(title: item.title, artist: item.artist,
                                                album: item.album, isVideo: item.isVideo),
                         action: nil, keyEquivalent: "")
        }
        menu = rows
        if snapshot.playlistItems.indices.contains(snapshot.playlistIndex) { selectItem(at: snapshot.playlistIndex) }
        target = self; action = #selector(selected(_:))
    }

    @objc private func selected(_ sender: Any?) {
        guard indexOfSelectedItem >= 0 else { return }
        onAction?(.playPlaylistItem(indexOfSelectedItem), nil)
    }
}

/// A `<POPUP>`, which in this corpus means one thing: an equaliser preset menu.
///
/// All four archives that author one do the same thing — `popupPreset.appendItem(...)` in an
/// `onLoad` fills it, and `selectedItem_onchange="eq.currentPreset = popupPreset.selectedItem"`
/// applies the choice. So the items come from the skin's own script, and the fallback when a skin
/// has not filled it yet is the engine's real preset list rather than an invented menu: the four
/// hardcoded entries that used to be here ("Presets", "Flat EQ", "Enable EQ", "Disable EQ") are in
/// no skin's markup and in no skin's script.
@MainActor
final class WMPPopupSurfaceView: NSPopUpButton {
    var onSelect: ((Int, String) -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect, pullsDown: false)
        target = self; action = #selector(chosen(_:))
        update(items: [])
    }

    required init?(coder: NSCoder) { nil }

    func update(items: [String]) {
        let titles = items.isEmpty ? EQPreset.allPresets.map(\.name) : items
        guard titles != itemTitles else { return }
        removeAllItems()
        addItems(withTitles: titles)
    }

    @objc private func chosen(_ sender: Any?) {
        guard indexOfSelectedItem >= 0, let title = titleOfSelectedItem else { return }
        onSelect?(indexOfSelectedItem, title)
    }
}

/// An `<EDITBOX>`. Nine of the corpus's ten are `plSearchEdit` — the playlist search field whose
/// `onKeyUp` runs the skin's own `searchMediaLb()` — so what it owes the skin is a real text field
/// with the skin's own colours and face, and a `value` its script can read back.
@MainActor
final class WMPEditBoxSurfaceView: NSTextField {
    var onEdit: ((String) -> Void)?
    /// Return, which a skin's `onKeyUp` reads as `event.keyCode == 13` (W136).
    var onReturn: ((String) -> Void)?
    /// `onFocus` / `onBlur`: `true` when the field takes the keyboard, `false` when it leaves.
    var onFocusChange: ((Bool) -> Void)?

    /// Set once the user types after taking focus; from then until focus leaves, the text is
    /// theirs and a script value arriving from an older transaction must not overwrite it.
    private var typedSinceFocus = false

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became { typedSinceFocus = false; onFocusChange?(true) }
        return became
    }

    /// The `value` the skin's script holds for this field.
    func update(scriptValue: String?) {
        guard let scriptValue, scriptValue != stringValue else { return }
        if currentEditor() != nil, typedSinceFocus { return }
        stringValue = scriptValue
    }

    init() {
        super.init(frame: .zero)
        isBordered = false
        isBezeled = false
        drawsBackground = true
        focusRingType = .none
        target = self
        action = #selector(committed(_:))
        delegate = self
    }

    required init?(coder: NSCoder) { nil }

    func apply(background: NSColor?, foreground: NSColor?, font: NSFont?) {
        if let background { backgroundColor = background }
        if let foreground { textColor = foreground }
        if let font { self.font = font }
    }

    @objc private func committed(_ sender: Any?) { onReturn?(stringValue) }
}

extension WMPEditBoxSurfaceView: NSTextFieldDelegate {
    // `onKeyUp` is what the corpus binds, so the skin expects a callback per keystroke rather than
    // only on Return.
    func controlTextDidChange(_ notification: Notification) {
        typedSinceFocus = true
        onEdit?(stringValue)
    }

    func controlTextDidEndEditing(_ notification: Notification) { onFocusChange?(false) }
}

/// A `<LISTBOX>`. Sixteen uses across eight skins, and every one is a playlist chooser
/// (`plListBox1`/`plListBox2`) that the skin's own script fills by walking WMP's media collection.
/// The rows are whatever the script appended — since W136 the library browser's selected source's
/// playlists, from `player.playlistCollection`. A click sets `selectedItem` and raises
/// `selectedItem_onChange`; a double-click raises `onDblClick` with the clicked row selected.
@MainActor
final class WMPListBoxSurfaceView: NSView {
    var onSelect: ((Int) -> Void)?
    /// The row double-clicked. It is handed over rather than left to `selectedItem`, which the
    /// skin's own script may have moved in the meantime — a refill resets it to row 0, and the
    /// double-click then played "Now Playing" instead of the row under the pointer.
    var onDoubleClick: ((Int) -> Void)?
    private(set) var items: [String] = []
    /// `private(set)` so the W136 tests can read the highlight back without rendering it.
    private(set) var selected = -1
    /// The row drawn at the top. A server's playlist list runs to hundreds of rows in a box that
    /// shows a dozen, so the box scrolls the way `WMPPlaylistSurfaceView` does (W136).
    private var firstVisible = 0
    private var scrollRemainder: CGFloat = 0
    private let rowHeight: CGFloat = 14
    private static let rowStyle: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        return style
    }()

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    var backgroundFill = NSColor(calibratedWhite: 1, alpha: 1)
    var textColor = NSColor.black

    func update(items: [String]) {
        guard items != self.items else { return }
        // A refill is a different list — the source changed under the skin — so it starts at the
        // top; the skin's own `selectedItem` arrives with it and sets the highlight.
        self.items = items
        selected = -1
        firstVisible = 0
        needsDisplay = true
    }

    /// The row the skin's script selected — `plListBox1.selectedItem = 0` after `WoW` plays a
    /// playlist moves the highlight back to "Now Playing" (W136).
    func update(selection: Int?) {
        guard let selection, selection != selected, items.indices.contains(selection) else { return }
        selected = items.indices.contains(selection) ? selection : -1
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        // `bounds`, never `dirtyRect` — see WMPPlaylistSurfaceView.
        backgroundFill.setFill(); bounds.fill()
        for (index, item) in items.enumerated() where index >= firstVisible {
            let rect = NSRect(x: 0, y: CGFloat(index - firstVisible) * rowHeight,
                              width: bounds.width, height: rowHeight)
            guard rect.minY < bounds.height else { break }
            if index == selected { NSColor.selectedContentBackgroundColor.setFill(); rect.fill() }
            // One line per row: a playlist name longer than the box is truncated, not wrapped into
            // the row below it.
            item.draw(in: rect.insetBy(dx: 3, dy: 0), withAttributes: [
                .font: NSFont.systemFont(ofSize: 10),
                .foregroundColor: index == selected ? NSColor.white : textColor,
                .paragraphStyle: Self.rowStyle])
        }
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let index = firstVisible + Int(point.y / rowHeight)
        guard items.indices.contains(index) else { return }
        window?.makeFirstResponder(self)
        // The first click of the pair already selected this row, so the second needs no check
        // against `selected` — which a transaction in flight may briefly have moved back.
        if event.clickCount == 2 {
            selected = index; needsDisplay = true
            onDoubleClick?(index)
            return
        }
        selected = index; needsDisplay = true
        onSelect?(index)
    }

    override func scrollWheel(with event: NSEvent) {
        let rows: Int
        if event.hasPreciseScrollingDeltas {
            scrollRemainder -= event.scrollingDeltaY
            rows = Int((scrollRemainder / rowHeight).rounded(.towardZero))
            scrollRemainder -= CGFloat(rows) * rowHeight
        } else {
            scrollRemainder = 0
            rows = -Int(event.scrollingDeltaY.rounded(event.scrollingDeltaY < 0 ? .down : .up))
        }
        guard rows != 0 else { return }
        firstVisible += rows
        clampScroll()
        needsDisplay = true
    }

    private func clampScroll() {
        let visibleRows = max(1, Int(bounds.height / rowHeight))
        firstVisible = max(0, min(max(0, items.count - visibleRows), firstVisible))
    }
}
