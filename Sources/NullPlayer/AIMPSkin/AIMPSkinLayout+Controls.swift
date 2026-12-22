import CoreGraphics
import Foundation

extension AIMPSkinLayout {
    /// The controls `item` shows in `rect`, in drawing order. The playlist is a window of its own in
    /// AIMP, over whatever the skin draws beside it (Sony ES-Style Silver 2's scope behind its list),
    /// and its scroll bar over it: the item's playlist draws after its other controls, its scroll
    /// bars last (sized by the form's playlist once the form is laid out: `withScrollBars`).
    func controls(of item: AIMPSkinItem, in rect: CGRect) -> [Control] {
        let held = heldControls(item, own: item.controls)
        // A control wholly outside its item does not show: AIMP 4 and 5's controls are windows inside
        // their item's (RealPlayer 11's equalizer sliders sit below its 65-px panel until the window
        // grows), unless the item's `ClipChildren` is False (`AIMPSkinItem.clipsChildren`). Not in
        // every format (`AIMPSkinDialect.controlsOutliveItems`).
        let dialectOutlives = skin.index.dialect.controlsOutliveItems
        // Nor an item laid out with no room on an axis, a bare anchor: AIMP 5.40 draws Soot's tree-pane
        // footer (`pafTreeBottom`, 110 px) from its 0-px `liAioTreeBottom` over the tree above it.
        let collapsed = rect.width <= 0 || rect.height <= 0
        func outlives(_ control: AIMPSkinControl) -> Bool { (dialectOutlives && !control.confined) || !item.clipsChildren || collapsed }
        func inside(_ control: AIMPSkinControl) -> Bool {
            guard !outlives(control), let placement = control.placement else { return true }
            let set = control.name.map { flow.state.script[$0] }
            return placement.rect(in: rect, moved: set?.margins ?? [:], sized: set?.sizes ?? [:]).intersects(rect)
        }
        func isPlaylist(_ control: AIMPSkinControl) -> Bool { if case .playlist = control.kind { true } else { false } }
        func scrolls(_ control: AIMPSkinControl) -> Bool { if case .playlistScrollBar = control.kind { true } else { false } }
        var placed: [Control] = []
        for control in held where !isPlaylist(control) && !scrolls(control) && inside(control) {
            // A control is a window inside its item's and draws only within it: W10's 136-px cover
            // strip in its 50-px icon bar lay over the big cover beside it; Telos's 478x330 backdrop
            // panels, in 110-px areas, lit up its playlist. Not in an item whose `ClipChildren` is
            // False: Liada's separator lines, across their rows' lower edges, show whole. A confined
            // control of a format whose controls outlive their items is cut there too
            // (`AIMPSkinControl.confined`).
            let cut = !outlives(control)
            guard var made = place(control, in: rect, cut: cut ? rect : nil) else { continue }
            // Clicks too stop at the item's edge, a window's: Soot's play/pause, prev and next are
            // 400-px squares over their panels, each taking clicks only within its own. So do those
            // of the controls it holds, child windows of a window inside the item's.
            if !outlives(control) { Self.stop(&made, at: rect) }
            placed.append(made)
        }
        // A confined list and its scroll bar are cut at the item's edge too, drawing and clicks.
        placed += held.filter(isPlaylist).compactMap { place($0, in: rect, cut: $0.confined ? rect : nil) }
        placed += held.filter(scrolls).compactMap { place($0, in: rect, cut: $0.confined ? rect : nil) }
        return placed
    }

    /// `placed` and every control it holds taking clicks only within their item's `rect` (`stopped`).
    /// A view's scroll bar, at any depth, has its target once its view is laid out: `withScrollBars`
    /// stops it at the `hitClip` kept here.
    private static func stop(_ placed: inout Control, at rect: CGRect) {
        placed.targets = stopped(placed.targets, at: rect)
        if case .viewScrollBar = placed.control.kind { placed.hitClip = rect }
        for i in placed.controls.indices { stop(&placed.controls[i], at: rect) }
    }

    /// `targets` taking clicks only within their item's `rect`; those wholly outside it go. A
    /// target's `rect` stays, for its mask, its local coordinates and a bar's thumb.
    static func stopped(_ targets: [AIMPSkinTarget], at rect: CGRect) -> [AIMPSkinTarget] {
        targets.compactMap { target in
            guard !rect.contains(target.rect) else { return target }
            let shown = target.rect.intersection(rect)
            guard !shown.isNull, !shown.isEmpty else { return nil }
            var target = target
            target.visibleRect = shown
            return target
        }
    }

    /// A control placed in `parent`, then the controls nested in it (a `Panel` holding animators);
    /// nil while it is not shown.
    func place(_ control: AIMPSkinControl, in parent: CGRect, cut: CGRect? = nil) -> Control? {
        // As a script restyled it (Unsquareable's light theme recolours its playlist).
        let control = skin.index.control(control, restyledBy: flow.state.script)
        guard flow.isShown(control), let placement = control.placement,
              layingControls.insert(control.id).inserted else { return nil }
        defer { layingControls.remove(control.id) }
        let set = control.name.map { flow.state.script[$0] }
        let written = placement.rect(in: parent, moved: set?.margins ?? [:], sized: set?.sizes ?? [:])
        let image = flow.image(control.picture)
        // A control (not a key) whose picture is bigger than it every way is placed at its size, so its
        // mask, its flips and the controls it holds all follow where it is drawn.
        let placed = AIMPSkinPainter.ownSizeRect(placing: control, image: image, in: written) ?? written
        let rect = autoSized(placed, control, margins: image?.contentMargins)
        let (look, targets) = look(control, image: image, in: rect)
        var gauges: [AIMPSkinControl.ID: AIMPSkinGauges.Gauge] = [:]
        if case .gauge(let reaction?) = control.kind {
            // At the speeds a script set, where it did (Kenwood KX-4520's MONITOR key: 20 or 70 up).
            let set = control.name.map { flow.state.script[$0].properties } ?? [:]
            func speed(_ key: String, _ declared: Double) -> Double { set[key].flatMap(Double.init).flatMap { $0 > 0 ? $0 : nil } ?? declared }
            gauges[control.id] = AIMPSkinGauges.Gauge(value: flow.boundValue(control, "DisplayValue") ?? 0,
                                  up: speed("ReactionSpeedLevelUp", reaction.up), down: speed("ReactionSpeedLevelDown", reaction.down))
        }
        // The VU meters' needles swing up quickly and fall back slowly, as a VU's do: about a third
        // of a second to rise, twice that to fall (needle positions 0–1 per thirtieth of a second).
        if case .visualization = control.kind, flow.state.script.visualMode == .vu {
            for (channel, level) in [flow.host.feedback.levelL, flow.host.feedback.levelR].enumerated() {
                gauges[control.id.meter(channel)] = AIMPSkinGauges.Gauge(value: AIMPSkinPainter.needle(level: level), up: 0.1, down: 0.05)
            }
        }
        if case .spectrum(let spectrum) = control.kind, spectrum.peakColor != nil {
            layoutPeaks(spectrum, id: control.id, height: rect.height, into: &gauges)
        }
        // A visualization in spectrum mode draws its spectrum in the box's inset (`AIMPSkinPainter`), its peaks with it.
        if case .visualization(let spectrum, _) = control.kind, spectrum.peakColor != nil, flow.state.script.visualMode == .spectrum {
            let inset = AIMPSkinPainter.visualizationSpectrumInset * 2
            layoutPeaks(spectrum, id: control.id, height: rect.height - inset, into: &gauges)
        }
        var made = Control(control: control, image: image, placed: placed, rect: rect, cut: cut, look: look, targets: targets,
                           hint: flow.hint(control), gauges: gauges,
                           // What a control holds draws within it, as AIMP clips a control's children
                           // (M5's half-wave bar: a 56-px waveform in a 36-px panel, its lower half cut).
                           controls: heldControls(control, own: control.controls).compactMap {
                               place($0, in: rect, cut: cut.map { $0.intersection(rect) } ?? rect)
                           })
        made.unavailable = Self.unavailable(control, index: skin.index)
        if case .key(let key, _, _, _) = look, key.isKey, flow.boundValue(control, "Accessibility") == 0 { made.disabled = true }
        // A panel's or running line's cover, unless it is the frame shown or its picture has no such
        // frame: a one-frame `Infobar` (CMD) would otherwise draw its last frame over its text. A key's
        // cover lands where its picture does (`AIMPSkinPainter.keyPictureRect`: a button's own size).
        if case .key(let key, let frame, _, _) = look, let cover = key.coverFrame, cover != frame,
           cover < image?.frameCount ?? 0 { made.cover = cover }
        return made
    }

    /// A key that asks for what NullPlayer does not do: an AIMP action it has no counterpart for
    /// (Bento's Convert and Help), or something in a form NullPlayer does not open (M5's lyrics
    /// window, its tray mini player's pages); a key bound to a pin of AIMP's own that nothing here
    /// answers (the WMP skins' library `MLTable.GroupMode` view switch, their playlist tab arrows
    /// `PlaylistTabs.ScrollUp`). Keys a
    /// script drives (bound to the skin's own providers, or with handlers) are never so.
    static func unavailable(_ control: AIMPSkinControl, index: AIMPSkinIndex) -> Bool {
        guard case .key(let key) = control.kind, key.isKey, control.input.onMouseUp == nil else { return false }
        switch control.input.press {
        case .action(let action)?: return !action.isHandled
        case .menu(.unavailable?)?: return true
        case nil:
            guard let source = control.bindings["Action"]?.source else { return false }
            return index.elsewhere.contains(source) || index.providers[source] == nil
        default: return false
        }
    }

    /// A key that scrolls a playlist tab row (`PlaylistTabs.ScrollUp`, `ScrollDown`): NullPlayer has
    /// one playlist, its tab always fits, and AIMP 5.40 turns such keys off while nothing is hidden:
    /// MediaTower's ◂ ▸ either side of its "Default" tab show their disabled frame, nothing.
    private func scrollsFittingTabs(_ control: AIMPSkinControl) -> Bool {
        guard let link = control.bindings["Action"], link.pin == "ScrollUp" || link.pin == "ScrollDown",
              let source = link.source, case .control(let tabs)? = skin.index.byName[source], case .playlistTabs = tabs.kind
        else { return false }
        return true
    }

    /// A display that sizes its height to its text (`AutoSize` `csHeight`) is as tall as its lines,
    /// down from its top margin, whatever the margins leave it (FLAT DARK's tips: -38 px).
    ///
    /// One that sizes its width to its text (`csWidth`) is as wide as it, its picture's content
    /// margins and the 4 px AIMP sets text in on either side, from its left, or about its centre when
    /// it is centred: FLAT DARK's track-info lines (a 44-px box drawn "Psyc") and its player bar's
    /// title, centred over its seek bar.
    func autoSized(_ rect: CGRect, _ control: AIMPSkinControl, margins: AIMPSkinImage.Margins? = nil) -> CGRect {
        guard control.kind.key?.role == .textDisplay else { return rect }
        let text = control.text, name = control.name ?? ""
        // Measured in the font it is drawn in: through the resources a script repointed (a theme's
        // larger caption), as the painter resolves it (`AIMPSkinPainter.font`).
        let font = text.font.resolved(in: skin.resources, links: flow.state.script.resourceLinks)
        // A fixed label (no bindings, left-aligned, one line) is as wide as its text: AIMP sized it
        // so where it was drawn (Red Bias 2.0's 39-px " Вид:" box reads " Layout:" in English).
        if !control.bindings.declared, !text.declaresAutoSize, !text.declaresAlignment, !text.wraps, flow.state.script[name].text == nil {
            let width = AIMPSkinText.width(flow.displayText(control), font: font, shelf: skin.fontShelf) + 8
            if width > rect.width { return CGRect(x: rect.minX, y: rect.minY, width: width, height: rect.height) }
            return rect
        }
        guard text.sizesHeight || text.sizesWidth else { return rect }
        let shown = flow.state.script[name].text.map { AIMPSkinTemplate.format($0, host: flow.host) } ?? flow.displayText(control)
        var sized = CGRect(x: rect.origin.x, y: rect.origin.y, width: abs(rect.width), height: rect.height)
        // A text of several lines (`\n`, as Soot's caption templates write it) is as wide as its widest.
        let lines = shown.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        if text.sizesWidth, !text.wraps {
            let widest = AIMPSkinText.widestLine(shown, font: font, shelf: skin.fontShelf)
            let width = shown.isEmpty ? 0 : widest + 8 + CGFloat(margins.map { max(0, $0.left) + max(0, $0.right) } ?? 0)
            sized.origin.x = text.alignment == .center ? (sized.midX - width / 2).rounded() : sized.minX
            sized.size.width = width
        }
        if text.sizesHeight {
            let lines = shown.isEmpty ? 0 : text.wraps ? AIMPSkinText.lines(shown, font: font, width: sized.width, shelf: skin.fontShelf).count : lines.count
            sized.size.height = CGFloat(lines) * AIMPSkinText.lineHeight(font, shelf: skin.fontShelf)
        }
        return sized
    }

    // MARK: What a control shows and does

    /// How `control` looks at `rect`, all the painter needs to draw it, and the click targets it offers.
    private func look(_ control: AIMPSkinControl, image: AIMPSkinImage?, in rect: CGRect) -> (Look, [AIMPSkinTarget]) {
        let name = control.name ?? ""
        let host = flow.host, state = flow.state
        func target(_ name: String, _ kind: AIMPSkinTarget.Kind, rect: CGRect = rect) -> [AIMPSkinTarget] {
            [AIMPSkinTarget(control: control.id, name: name, kind: kind, rect: rect)]
        }
        let frames = max(1, image?.frameCount ?? 1)
        switch control.kind {
        case .key(let key):
            return self.key(control, key, image: image, name: name, in: rect)
        // As AIMP 5.40 draws one: a cell a frame wide for each page, from the control's top left,
        // the shown page's in its second frame, the others in its first; a click on a cell shows
        // its page.
        case .pageSelector(let group):
            guard let group, let pages = flow.skin.index.groups[group], !pages.isEmpty, let image else { return (.pageSelector(count: 0, shown: 0), []) }
            let size = image.frameSize
            let fits = size.width > 0 ? min(pages.count, Int(rect.width / size.width)) : 0
            let cells = (0..<fits).flatMap { i in
                target(name, .page(group: group, step: AIMPSkinStep(String(i))),
                       rect: CGRect(x: rect.minX + CGFloat(i) * size.width, y: rect.minY, width: size.width, height: min(size.height, rect.height)))
            }
            return (.pageSelector(count: fits, shown: flow.activePage(group)), cells)
        // The track's rating, five stars across (`AIMPSkinPainter.ratingCells`); without a picture, a key's.
        case .rating(let key, let indent):
            guard image != nil else { return self.key(control, key, image: image, name: name, in: rect) }
            return (.rating(AIMPSkinFormat.integer(flow.boundValue(control, "DisplayValue") ?? 0), indent: indent), [])
        // The standard playlist a skin places in its own frame: rows from the top, the first the quick
        // search and scrolling leave.
        case .playlist(let style):
            let shown = host.playlistIndices(matching: state.lists.playlistSearch)
            let tracks = host.player.playlist.rows
            // AIMP's two lines a track, a header over each group.
            let headerPicture = flow.image(style.headerPicture).flatMap { $0.hasPixels ? $0.frameSize.height : nil } ?? 0
            let metrics = AIMPSkinPlaylistMetrics(style, headerPicture: headerPicture)
            let group = { (position: Int) in tracks[shown[position]].group }
            let rows = Rows(top: state.lists.playlistTop, count: shown.count, room: rect.height, metrics: metrics,
                            generation: host.player.playlist.generation, search: state.lists.playlistSearch) { position in
                let starts = AIMPSkinPlaylistMetrics.opensGroup(group, at: position)
                return (starts ? metrics.header : 0, metrics.item)
            }
            // Each header in view totals its own run of rows, not every group of its name.
            var headers: [Int: GroupHeader] = [:]
            for slot in rows.slots where slot.header > 0 {
                let name = group(slot.row)
                let run = (slot.row..<shown.count).prefix { group($0) == name }
                headers[slot.row] = GroupHeader(name: name, count: run.count, seconds: run.reduce(0) { $0 + tracks[shown[$1]].seconds })
            }
            return (.playlist(style, rows: rows, shown: shown, headers: headers),
                    target(AIMPSkinList.playlist.rawValue, .playlist(rows)))
        // The library window's group tree and table: the area NullPlayer's library browser sits over,
        // in the list's fill.
        // Its colours as the theme now gives them (M5's light and dark lists).
        case .libraryTree(let style):
            let style = style.resolved(flow.visibleColor)
            return (.libraryArea(fill: style.fill), target(AIMPSkinList.libraryTree.rawValue, .libraryArea(style)))
        case .libraryTable(let style):
            let style = style.resolved(flow.visibleColor)
            return (.libraryArea(fill: style.fill), target(AIMPSkinList.libraryTable.rawValue, .libraryArea(style)))
        // Sized once its list or view is laid out (`withScrollBars`).
        case .playlistScrollBar, .viewScrollBar:
            return (.scrollBar(thumb: nil, length: 0, share: nil, track: rect, arrows: nil), [])
        // A list's quick search box: a click types into it; while the window's field types over
        // it, the field shows the text.
        // The library's search boxes have no stand-in: the library browser over the lists has its own.
        case .search(let list, let declaredFill, let declared, let textAlign, let color):
            // None where the colour is transparent (Soot's, Liada's): AIMP draws none there.
            let hint = declared.flatMap { flow.visibleColor($0.color) == nil ? nil : $0 }
            // A `SearchEdit`'s `Color` fills it only where its picture is empty, as an AIMP 3 box's
            // (`AIMPSkinAIMP3.aimpObject`): AIMP 5.40 fills Equinox's and Koyna RN's (no picture) and not
            // Tristania_AIO's or UrbanStyle's, whose texture shows instead.
            let pictured = image.map { $0.frameSize.width > 0 && $0.frameSize.height > 0 } ?? false
            let fill = declaredFill ?? (pictured ? nil : flow.visibleColor(color))
            // In the theme's font (the field that types over it takes it too): Soot's dark text in its light scheme.
            let font = control.text.font.resolved(in: skin.resources, links: state.script.resourceLinks)
            guard list == .playlist else { return (.search(nil, font: font, fill: fill), []) }
            let search = state.lists.search(list)
            // Empty and not being typed into, it shows its caption where it has one (AIMP 3.0's
            // "Quick search", `AIMPSkinAIMP3.aimpObject`), and AIMP's own "Quick search" in an XML
            // `.acs3`'s `<control link="PlaylistSearch">` (MediaTower, in AIMP 5.40). An `.acs4`'s
            // `SearchEdit` shows it too, but in a weight and alignment of AIMP's own not yet worked
            // out (backlog row 46): drawn in the box's font it moved 58 renders farther from AIMP.
            // A `SearchEdit` that declares a `HintTextColor` (AIMP 5.40's "Quick search", in that colour,
            // aligned as `TextAlign` says; none where the colour is transparent, as Soot's and Liada's)
            // shows the same placeholder whether or not it is linked; the hint only restyles it.
            let caption = flow.displayText(control)
            let linked = control.className == nil && control.styleKey == "PlaylistSearch"
            let placeholder = caption.isEmpty && (linked || hint != nil) ? "Quick search" : caption
            let editing = state.lists.isEditing(list)
            let shown = editing ? nil : search.isEmpty ? (placeholder.isEmpty ? nil : placeholder) : search
            // Typing into it replaces the hint, and so does a caption.
            let hinted = search.isEmpty && !editing && caption.isEmpty ? hint : nil
            // Left-aligned text starts past its picture's left content margin, 4 px at least: AIMP 5.40
            // starts A4 Negative's "Quick search" 26 px in, clear of the magnifier its `SearchEdit.Skin`
            // draws there. A centred or right box keeps 4 px: no AIMP measurement puts its text elsewhere.
            let minIndent = AIMPSkinLayout.searchMinIndent
            let indent = textAlign == .center || textAlign == .right ? minIndent : image?.textIndent(minimum: minIndent) ?? minIndent
            return (.search(shown, font: font, fill: fill, hint: hinted, indent: indent),
                    target(name.isEmpty ? list.rawValue + "Search" : name, .search(list: list, indent: indent)))
        case .tabControl(let tabs, let manager):
            return (.tabControl(tabs, library: manager == "prvMusicLibraryManager", playing: host.player.playState == .playing), [])
        case .playlistTabs(let tabs):
            return (.playlistTabs(tabs, playing: host.player.playState == .playing), [])
        // As AIMP 5.40 draws Bliss_AIO's: a tab per page from the row's start, each its caption's width
        // plus `TextOffsetsActive` either side (at least its picture's, at most `AutoSizeMaxWidth`), at its
        // picture's height, the shown page's lit; a click on one shows its page.
        case .pageTabs(let tabs, let group):
            let pages = flow.skin.index.groups[group] ?? []
            guard let row = tabs.row(in: rect), !pages.isEmpty else { return (.pageTabs(tabs, []), []) }
            let picture = flow.image(tabs.picture) ?? flow.image(tabs.optionsPicture)
            let size = picture?.frameSize ?? CGSize(width: 0, height: row.height)
            let shown = flow.activePage(group)
            let links = flow.state.script.resourceLinks
            var x = row.minX, y = row.minY
            var pageTabs: [AIMPSkinPageTab] = []
            for (i, page) in pages.enumerated() {
                let caption = skin.index.pageCaptions[page] ?? page
                let font = ((i == shown ? tabs.activeFont : tabs.idleFont) ?? tabs.activeFont).resolved(in: skin.resources, links: links)
                let box: CGRect
                if tabs.isVertical {
                    box = CGRect(x: row.minX, y: y, width: row.width, height: size.height)
                    y += size.height
                } else {
                    let text = AIMPSkinText.width(caption, font: font, shelf: skin.fontShelf) + (tabs.offsets.map { CGFloat($0.left + $0.right) } ?? 12)
                    let width = min(tabs.maxWidth ?? .greatestFiniteMagnitude, max(size.width, text.rounded(.up)))
                    box = CGRect(x: x, y: row.minY, width: width, height: min(size.height, row.height))
                    x += width
                }
                pageTabs.append(AIMPSkinPageTab(rect: box, caption: caption, font: font, lit: i == shown))
            }
            let cells = pageTabs.enumerated().flatMap { i, tab in
                target(name, .page(group: group, step: AIMPSkinStep(String(i))), rect: tab.rect.intersection(row))
            }
            return (.pageTabs(tabs, pageTabs), cells)
        case .playlistBox(let font, let centred):
            return (.playlistBox(font: font, centred: centred), [])
        // A filmstrip of needle positions; `DisplayValue` runs 0–100. Where the skin gives it
        // reaction speeds the window eases it (Denon Classic Style's peak bars fall slowly).
        case .gauge:
            let value = host.feedback.gaugeLevels[control.id] ?? flow.boundValue(control, "DisplayValue") ?? 0
            let index = (value / 100 * Double(frames - 1)).rounded()
            return (.frame(AIMPSkinFormat.integer(min(max(index, 0), Double(frames - 1)))), [])
        case .animator:
            // A free-running animator's flat last frame is its mask, not a picture (RealPlayer 11's
            // cover-column glows: a picture and a solid block, which cycled as a white flash).
            let bound = control.bindings["AnimationFrameIndex"] != nil
            let shown = !bound && frames > 1 && image?.lastFrameFlat == true ? frames - 1 : frames
            return (.frame(flow.animatorFrame(control, frames: shown)), [])
        case .stateDisplay:
            // The frame its `State` names: a script's (`Counter1.Set('State', …)`), else its binding's,
            // `State` or `DisplayValue` (Technics RS-1700 4K's drums and tape bands, on counters).
            let state = state.animation[name].frame
                ?? AIMPSkinFormat.integer(flow.boundValue(control, "State") ?? flow.boundValue(control, "DisplayValue") ?? 0)
            return (.frame(min(max(state, 0), frames - 1)), [])
        case .time(let digits):
            let link = control.bindings["DisplayValue"]
            var seconds = max(0, AIMPSkinFormat.integer(link.map { flow.value(of: $0) } ?? Double(host.player.elapsedSeconds)))
            // A clock (`prvSystemTime`) reads hours and minutes where a track time reads minutes and
            // seconds: in fewer than eight places, its minutes of the day, so 14:05 is not 05:00.
            if case .player(.timeOfDay)? = link?.read, (digits.places ?? 0) < 8 { seconds /= 60 }
            // Its colons hide while its `Flashing` reads non-zero: the blink phase of what it is bound
            // to (`PlayerPin.clockFlash`, `.sleepTimerFlash`), as AIMP 5.40 blinks them.
            let colons = (flow.boundValue(control, "Flashing") ?? 0) == 0
            return (.time(seconds: seconds, digits, colons: colons), [])
        case .digits(let digits):
            return self.digits(control, digits, image: image, name: name, in: rect)
        case .equalizer(let preamp, let curve): return (.equalizer(preamp: preamp, curve: curve), [])
        // A cover that names an `Action` does it on a click, as a key does: SocueLyricSkin's swaps its
        // playlist for its lyrics page (`MainFormLayoutContainer.Visibility`).
        case .coverArt(let cover): return (.coverArt(cover), control.input.press.map { target(name, $0) } ?? [])
        case .glass(let blur, let tint): return (.glass(blur: blur, tint: tint), [])
        case .waveform(let background, let content):
            return (.trackWaveform(peaks: host.player.waveform, played: host.player.position, background: flow.color(background),
                              content: flow.color(content)),
                    target(name, .seek))
        case .waveForm(let trace): return (.spectrumWaves(trace), [])
        case .spectrogram(let spectrogram):
            return (.spectrogram(background: flow.color(spectrogram.background), content: flow.color(spectrogram.content) ?? 0xFFFF_FFFF), [])
        case .visualization(let spectrum, let cover): return (.visualization(spectrum, cover: cover), [])
        case .spectrum(let spectrum): return (.spectrum(spectrum), [])
        case .selector:
            return selector(control, image: image, name: name, in: rect)
        // A seek bar, or any slider, bound to the track's `Waveform` draws it, once NullPlayer has
        // worked it out (M5's wave progress bars; DEFIX Hi-End's `SliderHorizontal2`, a plain slider
        // bound to the track's position): played part in `ColorProgress`, else AIMP's orange; the
        // rest in `Color`, else a half-clear grey the bar's times read over; its thumb, a line, where
        // it plays.
        case .slider(let slider) where control.bindings["Waveform"]?.source == "prvPlayingFileInfo" && !host.player.waveform.isEmpty:
            return (.trackWaveform(peaks: host.player.waveform, played: host.player.position, background: nil,
                              content: flow.visibleColor(slider.progressColor) ?? 0xFFFF_970A,
                              rest: flow.visibleColor(slider.color) ?? 0x8080_8080,
                              thumb: flow.image(slider.thumb)), target(name, .seek))
        case .slider(let slider):
            let fraction = slider.isSeek ? host.player.position
                : control.input.source.flatMap { p in skin.index.counterModule(p).map { flow.value(p, "Position") / Double($0 - 1) } }
                ?? host.player.value(for: flow.provider(control))
            let kind: AIMPSkinTarget.Kind = slider.isSeek ? .seek : .slider(provider: flow.provider(control), vertical: slider.isVertical)
            // Stopped, a seek bar has nothing to seek and AIMP draws no thumb on it, a `SeekBar` or a
            // slider moving the position (Golden Lady's and Bliss_AIO's `prvPlayerState` sliders).
            let seeks = slider.isSeek || flow.provider(control) == .position
            let thumb = seeks && host.player.playState == .stopped ? nil : flow.image(slider.thumb)
            return (.slider(slider, fraction: fraction, thumb: thumb), target(name, kind))
        }
    }

    /// The playlist's scroll bar: the thumb as long as the share of the playlist's rows in view.
    /// Its range ends at the last row that can be at the top (`lastTop`); without a list laid out
    /// before it, where `playlistRows` rows leave it.
    /// An AIMP 3.0 bar's arrow keys sit at its ends, the thumb running between them; a click on one
    /// scrolls a row.
    private func scrollBar(_ control: AIMPSkinControl, thumb: String?, arrows names: AIMPControlClass.ScrollArrowNames?, in rect: CGRect,
                           playlistRows: Int, lastTop: Int?) -> (Look, [AIMPSkinTarget]) {
        let lists = flow.state.lists
        let total = flow.host.playlistIndices(matching: lists.playlistSearch).count
        let maxTop = lastTop ?? max(0, total - playlistRows)
        let picture = flow.image(thumb)
        let arrows = names.flatMap { picked in
            flow.image(picked.top).flatMap { top in flow.image(picked.foot).map { ScrollArrowPlacement(top: top, foot: $0, in: rect) } }
        }
        let track = arrows?.track ?? rect
        let top = min(max(0, lists.playlistTop), maxTop)
        let (length, share) = Self.thumb(picture, length: track.height, visible: CGFloat(playlistRows), total: CGFloat(total),
                                         top: CGFloat(top), maxTop: CGFloat(maxTop))
        var targets = [AIMPSkinTarget(control: control.id, name: "PlaylistScrollBar", kind: .playlistScroll(maxTop: maxTop, thumb: length),
                                      rect: track)]
        if let arrows {
            targets += [AIMPSkinTarget(control: control.id, name: "PlaylistScrollUp", kind: .playlistStep(rows: -1, maxTop: maxTop), rect: arrows.topRect),
                        AIMPSkinTarget(control: control.id, name: "PlaylistScrollDown", kind: .playlistStep(rows: 1, maxTop: maxTop), rect: arrows.footRect)]
        }
        return (.scrollBar(thumb: picture, length: length, share: share, track: track, arrows: arrows), targets)
    }

    /// A scroll view's bar: the thumb as long as the share of the view in sight, where it is scrolled.
    private func viewScrollBar(_ control: AIMPSkinControl, view: String, scroll: Scroll, thumb: String?,
                               in rect: CGRect) -> (Look, [AIMPSkinTarget]) {
        let picture = flow.image(thumb)
        let (length, share) = Self.thumb(picture, length: rect.height, visible: scroll.visible, total: scroll.content,
                                         top: scroll.top, maxTop: scroll.maxTop)
        return (.scrollBar(thumb: picture, length: length, share: share, track: rect, arrows: nil),
                [AIMPSkinTarget(control: control.id, name: view + "ScrollBar",
                                kind: .viewScroll(view: view, maxTop: scroll.maxTop, thumb: length), rect: rect)])
    }

    /// A scroll bar's thumb on a track `length` long: as long as the share in view (`visible` of
    /// `total`), no shorter than its picture (else 8), no longer than the track; and how far along
    /// it is (`top` of `maxTop`), nil when there is nowhere to scroll. A picture with nothing to
    /// stretch by (no slice margins, no stretch rows, nine-sliced) keeps its own height: AIMP 5.40
    /// draws CyberLink PowerPlayer's 31-px thumb 31 px over a 42-row playlist, and the same picture
    /// sliced 6 and 6 about twice that.
    static func thumb(_ picture: AIMPSkinImage?, length: CGFloat, visible: CGFloat, total: CGFloat,
                      top: CGFloat, maxTop: CGFloat) -> (length: CGFloat, share: CGFloat?) {
        let share = maxTop > 0 ? top / maxTop : nil
        if let picture, picture.fill == .stretch, picture.margins == .init(), picture.stretchRows == nil, picture.frameSize.height > 0 {
            return (min(length, picture.frameSize.height), share)
        }
        return (min(length, max(picture?.frameSize.height ?? 8, length * visible / max(1, total))), share)
    }

    /// `tree` with each playlist scroll bar sized by the rows of the playlist laid out last before
    /// it, in drawing order (ten before any): the bar may sit in another item than its list (21 of
    /// the gate set's playlist windows).
    func withScrollBars(_ tree: Item) -> Item {
        var shown = 10, lastTop: Int?
        func resized(_ control: Control) -> Control {
            var control = control
            if case .playlist(_, let rows, _, _) = control.look { (shown, lastTop) = (rows.visible, rows.lastTop) }
            if case .playlistScrollBar(let thumb, let arrows) = control.control.kind {
                (control.look, control.targets) = scrollBar(control.control, thumb: thumb, arrows: arrows, in: control.rect,
                                                            playlistRows: shown, lastTop: lastTop)
            }
            if case .viewScrollBar(let view, let thumb) = control.control.kind, let scroll = scrolls[view] {
                (control.look, control.targets) = viewScrollBar(control.control, view: view, scroll: scroll, thumb: thumb, in: control.rect)
                if let clip = control.hitClip { control.targets = Self.stopped(control.targets, at: clip) }
            }
            control.controls = control.controls.map(resized)
            return control
        }
        func resized(_ item: Item) -> Item {
            var item = item
            item.controls = item.controls.map(resized)
            item.items = item.items.map(resized)
            return item
        }
        return resized(tree)
    }

    /// A digit strip; a key drawn as one (Sony TC-RX80's EQ, MUTE, RANDOM and LOOP: out, latched,
    /// held) shows its last frame while held down.
    private func digits(_ control: AIMPSkinControl, _ digits: AIMPControlClass.Digits, image: AIMPSkinImage?, name: String,
                        in rect: CGRect) -> (Look, [AIMPSkinTarget]) {
        let input = control.input
        let look = Look.digits(value: flow.boundValue(control, "DisplayValue") ?? 0, digits)
        func target(_ kind: AIMPSkinTarget.Kind, rect: CGRect = rect) -> [AIMPSkinTarget] {
            [AIMPSkinTarget(control: control.id, name: name, kind: kind, rect: rect)]
        }
        if input.isActionKey, interaction.pressed == control.id, let image, image.frameCount > 2 {
            return (.frame(image.frameCount - 1), input.press.map { target($0) } ?? [])
        }
        // A display bound to an `Action` is a key whose value picks its picture (Onkyo TA-2066's
        // AMPLIFIER, MUSIC LIBRARY and TAPE SELECTOR keys).
        if input.isActionKey, let kind = input.press { return (look, target(kind)) }
        // A lamp that picks its counter's position; the LEDs are a few pixels, so the click lands
        // within a margin of them.
        if let lamp = input.lamp {
            return (look, target(.counter(name: lamp.counter, step: AIMPSkinStep(String(lamp.position))), rect: rect.insetBy(dx: -10, dy: -10)))
        }
        return (look, [])
    }

    /// A filmstrip slider: its position, and what a click or drag on it does.
    private func selector(_ control: AIMPSkinControl, image: AIMPSkinImage?, name: String, in rect: CGRect) -> (Look, [AIMPSkinTarget]) {
        let source = control.input.source
        let frames = max(1, image?.frameCount ?? 1)
        // A last frame the skin names its `HitTestMask` is the mask, as many positions as frames
        // or not: K-2's record-size switch, three sizes over its two pictures and the mask, which
        // AIMP 5.40 draws down for 17 cm and up for 25 and 30, and sets by where it is pressed.
        let namedMask = frames > 1 && control.hitTestMask == frames - 1
        func target(_ kind: AIMPSkinTarget.Kind) -> [AIMPSkinTarget] { [AIMPSkinTarget(control: control.id, name: name, kind: kind, rect: rect)] }
        // One whose last frame is a grey mask is set where it is pressed: AIMP 5.40 reads the
        // position from the mask's grey under the pointer, white the last, and takes a press only
        // on the mask's drawn pixels (Sharp GF-777's function switch, Pioneer CT-F1000's TAPE,
        // Akai CS-F33's levers and REV SELECTOR knob, #944). The wheel still steps it a notch.
        // Its last frame is a mask grey by angle or along the lever, not one more picture of it
        // (`AIMPSkinPixels.Strip.lastFrameGrey`). A named mask one flat colour is only never drawn: K-2's
        // glass-lid sliders, a black mask over two pages, step the lid (read for its grey, black
        // picked the page the lid was already on, and the lid never opened).
        let masked = image.map { $0.lastFrameGrey && !$0.lastFrameFlat } ?? false
        // Read untinted: a skin colour (`AllowColoration`) would shift the grey a selector reads.
        let mask = masked ? AIMPAlphaMask.shared(image?.untintedFrame(frames - 1)).map { $0.flipped(x: control.flipX, y: control.flipY) } : nil
        // The pictures before its mask, for `positions`: a strip of one per position has no mask
        // frame, however grey its last, unless the skin names it.
        func pictures(_ positions: Int) -> Int { frames == positions && !namedMask ? frames : max(1, frames - 1) }
        func picked(_ selection: AIMPSkinTarget.Kind.Selection, of positions: Int, else stepped: AIMPSkinTarget.Kind) -> [AIMPSkinTarget] {
            guard let mask, pictures(positions) != frames else { return target(stepped) }
            var picker = AIMPSkinTarget(control: control.id, name: name, kind: .pick(selection, positions: positions), rect: rect, mask: mask)
            picker.wheel = stepped
            return [picker]
        }
        // A selector over a tabbed group (Pioneer's TAPE switch): its page picks the position.
        if let group = source, let pages = skin.index.groups[group], pages.count > 1 {
            return (.frame(Self.frame(of: flow.activePage(group), among: pages.count, pictures: pictures(pages.count))),
                    picked(.page(group: group), of: pages.count, else: .page(group: group, step: AIMPSkinStep("(value+1) mod \(pages.count)"))))
        }
        // A selector over a skin counter (Akai CS-F33's TAPE SELECTOR, DISPLAY MODE and REV
        // SELECTOR): its position picks the frame. A few positions are picked by press (or step,
        // with no mask); a knob's many (the GX-F90's and Teac's bass and treble, 121 quarter-dB
        // steps) turn by dragging.
        if let counter = source, let module = skin.index.counterModule(counter) {
            let position = min(max(AIMPSkinFormat.integer(flow.value(counter, "Position")), 0), module - 1)
            // One with its own press handlers runs them on a click, the wheel stepping the counter
            // (`Input.wheel`: Soot's play/pause).
            let stepped: AIMPSkinTarget.Kind = module > 12 ? .knob(provider: .named(counter)) : .counter(name: counter, step: AIMPSkinStep("Value + 1"))
            let press = control.input.wheel != nil ? control.input.press ?? stepped : stepped
            return (.frame(Self.frame(of: position, among: module, pictures: pictures(module))),
                    press == stepped && module <= 12 ? picked(.counter(name: counter), of: module, else: stepped) : target(press))
        }
        // A filmstrip of a player value (a knob's rotation): the value picks the frame. Its last
        // frame is its mask (grey by angle: AIMP reads a turn from it), not a position
        // (Mayak-120's knobs: 101 positions and a mask).
        let provider = flow.provider(control)
        let positions = max(1, frames - 1)
        let frame = AIMPSkinFormat.integer((flow.host.player.value(for: provider) * Double(positions - 1)).rounded())
        // A strip whose last frame is no mask grey by angle (in colour, or flat) is drawn, not turned: a level icon,
        // every frame a picture (WMP12 SB's speaker over its volume, laid over its mute switch,
        // which takes the click).
        guard let provider, provider != .position, masked,
              source.flatMap(AIMPSkinProvider.init(player:)) != nil else { return (.frame(frame), []) }
        // Hit only on its mask's drawn pixels, as AIMP reads a turn only there: a ring's clear middle
        // lets clicks through to the keys inside it (Crysis 2 Nanosuite's transport cluster, ringed
        // by its 150-px volume knob).
        return (.frame(frame), [AIMPSkinTarget(control: control.id, name: name, kind: .knob(provider: provider), rect: rect, mask: mask)])
    }

    /// The frame showing `position` of `count` over a strip's `pictures` (its frames before any
    /// mask, never drawn): one picture per position maps straight; otherwise the positions spread
    /// over them (Technicss' tape selector: 7 over 90; the GX-F90's tone knobs: 121 over 100; K-2's
    /// record-size switch: 3 over 2).
    static func frame(of position: Int, among count: Int, pictures: Int) -> Int {
        guard pictures != count else { return position }
        return Int((Double(position) / Double(max(1, count - 1)) * Double(pictures - 1)).rounded())
    }

    /// The frames each state of a counter-driven button takes, four: a picture of exactly `4 * module`
    /// frames over a counter of `module` positions gives each position its run, the whole picture
    /// (AIMPshield's material overlays: `colormain`'s 28 frames over a 7-position counter, the white
    /// shield at its default 3). Nil for no counter, one of a single position, or any other count.
    static func counterRunLength(count: Int, module: Int?) -> Int? {
        // Divided, not multiplied: a skin's `Module` may be any Int, and `4 * module` traps past Int.max.
        guard let module, module > 1, count % 4 == 0, count / 4 == module else { return nil }
        return 4
    }

    /// A key's or picture's frame and caption, and the click target a key offers.
    private func key(_ control: AIMPSkinControl, _ key: AIMPControlClass.Key, image: AIMPSkinImage?, name: String,
                     in rect: CGRect) -> (Look, [AIMPSkinTarget]) {
        // Buttons stack normal, hot, pressed (and disabled) frames. A switch has a run of
        // `FramesPerState` of them per state, off then on; it is on while its action's `State` is.
        // `Frame` fixes the picture (an AIMP 3.0 skin's lit playlist tab).
        let input = control.input, interaction = interaction
        let caption = key.showsText ? flow.text(control) : ""
        // A left-aligned key whose caption opens with spaces leaves them for its centred glyph
        // (Unsquareable's radios: a 22-px circle, then "       Light", in a box as wide as its words).
        let glyph = image.map { $0.fill == .center && $0.margins == .init() && $0.drawnStretch == nil } ?? false
        let glyphFirst = key.isKey && glyph && control.text.isLeftJustified && flow.displayText(control).first == " "
        func look(_ frame: Int) -> Look { .key(key, frame: frame, caption: caption, glyphFirst: glyphFirst) }
        var frame = key.fixedFrame
        // Off, in its disabled frame (the fourth of four), and not clicked.
        if key.isKey, scrollsFittingTabs(control), let count = image?.frameCount, count >= 4 { return (look(3), []) }
        // A key no click works still shows its `State` (below): Web Player's REPEAT, SHUFFLE and
        // EQUALIZER lamps, switches bound only to their actions' `State`, light in AIMP 5.40 as its
        // keys turn those on, and take no click.
        let press = input.press
        // Only keys have hot and pressed frames: a display a click or right-click works (SL-1200's
        // `Menu_Mask` over its label, whose menu the right button opens) keeps its picture under
        // the pointer.
        if key.isKey, press != nil {
            frame = interaction.pressed == control.id ? 2 : interaction.hovered == control.id ? 1 : 0
        }
        // A switch, or a button with a strip per state (SL-1200's shuffle and repeat keys, GX-R60's
        // slide switches over a counter), shows the run of frames for its `State`: its binding,
        // else its action's.
        let isButton = key.role == .button
        // `FramesPerState` of none or fewer is not a run: read as undeclared (0 trapped the mask's
        // remainder below), and no run is longer than a picture may have frames.
        let declaredPerState = key.framesPerState.flatMap { (1...AIMPSkinPolicy.imageSide).contains($0) ? $0 : nil }
        var perStateFrames = declaredPerState ?? (key.role == .switch ? 3 : 0)
        var state = flow.boundValue(control, "State")
        // A key bound to a `State` with a switch's seven frames (three off, three on, the mask)
        // is a switch: Aiwa AD-M700's PLAYLIST lever stays at SHOW while the playlist is.
        // One that also turns itself off (`Accessibility`) is a radio key instead: off it shows its
        // first three frames, chosen it is off and shows the fourth, lit (M5's skin-settings dots).
        if perStateFrames == 0, isButton, state != nil, image?.frameCount == 7, control.bindings["Accessibility"] == nil {
            perStateFrames = 3
        }
        // Eight frames bound to a `State`: a key's four (normal, hot, pressed, disabled) off,
        // then on (Unsquareable's customize radios; Kantaris-Teyp's settings check boxes, switches,
        // which as three a state showed their disabled box checked and their checked one hovered).
        // More, in whole runs of four and not of three, over a tabbed group's page, are a run per
        // page: Kantaris-Teyp's numbered keys, 01 to 29 (116 frames).
        let count = image?.frameCount ?? 0
        let onPage = control.bindings["State"]?.pin == "ActivePage"
        // Nine are the same two runs and the hit mask (MediaTower's window lamps, lit green in AIMP
        // 5.40 while the player and equalizer windows show).
        if isButton || key.role == .switch, state != nil, declaredPerState == nil,
           count == 8 || count == 9 || (onPage && count > 8 && count % 4 == 0 && count % 3 != 0) { perStateFrames = 4 }
        // Six: three (normal, hot, pressed) off, then on (Bento's shuffle and repeat, their glyphs
        // lit blue).
        if perStateFrames == 0, isButton, state != nil, image?.frameCount == 6 { perStateFrames = 3 }
        if perStateFrames == 0, isButton,
           let run = Self.counterRunLength(count: count, module: control.bindings["State"]?.source.flatMap(skin.index.counterModule)) {
            perStateFrames = run
        }
        if state == nil, case .action(let action)? = press { state = flow.host.pin(action.name, "State") }
        // A script's `State` may be any number: held to a million, so the run it names cannot overflow.
        let stateIndex = min(max(0, AIMPSkinFormat.integer(state ?? 0)), 1_000_000)
        // The first frame of the run its `State` shows (0 where it shows none).
        // A key no click works shows a run only where its picture has it: past its last frame it
        // would land on its hit mask (a lamp bound to a value above 1).
        let stateFrame = perStateFrames > 0 && stateIndex > 0
            && ((key.role == .switch && press != nil) || (image?.frameCount ?? 0) >= (stateIndex + 1) * perStateFrames)
            ? stateIndex * perStateFrames : 0
        frame += stateFrame
        // A key its `Accessibility` turns off (Kenwood KX-800's PLAY while playing) shows its
        // disabled frame and does nothing. One drawn in runs of three a state (normal, hot, pressed)
        // has no disabled frame: it shows its state's own. M5's radio dots switch themselves off once
        // chosen, and frame 3 is the first lit one: every dot lit. In runs of four or more, the
        // disabled frame is the fourth of its state's run: an on key turned off keeps its lit glyph.
        let turnedOff = key.isKey && flow.boundValue(control, "Accessibility") == 0
        func disabledFrame() -> Int {
            isButton && count >= 4 ? (perStateFrames == 3 ? stateFrame : perStateFrames >= 4 ? stateFrame + 3 : 3) : frame
        }
        // One with a fixed `Frame` keeps it, as it did. One no click works is turned off all the same:
        // Soot's quick-search box (`cafSearchBackground`) shows its empty fourth frame until the box
        // is focused or typed in, as AIMP 5.40 draws it (ad-repo/nullplayer#1040). A key switched off
        // shows its disabled frame over a fixed `Frame` too (`turnedOff` is checked first).
        guard let press else {
            if turnedOff { return (look(disabledFrame()), []) }
            return (look(key.fixedFrame != 0 ? key.fixedFrame : frame), [])
        }
        // A frame left over after whole runs of state frames is the hit mask: `FramesPerState`
        // per state (4 by default: normal, hot, pressed, disabled), plus one. Pioneer CT-F1000's
        // REW and FF share one rect, each opaque only on its half of the mask.
        let perState = declaredPerState ?? 4
        // Not a running line's: its frames are pictures under and over its text, never a mask.
        var mask: Int? = key.role != .runningLine && count > perState && (count - 1) % perState == 0 ? count - 1 : nil
        // Four frames are a key's whole set: the last is its disabled glyph, not a mask (W10's
        // toolbar keys hit only on their 54-px glyphs). So are whole runs of them, off then on: Bliss
        // Compact Dark's eight-frame Stop, Play and Pause hit only on their glyphs.
        let wholeRuns = count % perState == 0 || (perStateFrames > 0 && count % perStateFrames == 0)
        if mask == nil, isButton, count > 2, !wholeRuns, image?.lastFrameFlat == true { mask = count - 1 }
        // AIMP hits a key on its pixels: one whose resting picture is empty lets clicks through
        // to a key under it (RealPlayer 11's 209-px A-B key over its whole transport row: its
        // `pixels`, below), and takes them where none is (AIMP 5.40: FLAT DARK's "Got It!" and
        // transport keys, drawn only while pressed, answer a click). Of four frames, two empty,
        // the last drawn is where it is hit: the key drawn in the deck's picture, outlined for the
        // pointer (Akai CS-F33's RESET, an 89-px pressed picture over a 22-px key). Not a key on an
        // AIMP action that draws nothing even pressed: its fourth frame is the action's disabled
        // look, not where it is hit. RealPlayer 10's A-B key (192 px over Play, Stop, Prev, Next,
        // Rew and FF; the transport row greyed out in its fourth frame) took every click on them,
        // which AIMP 5.40 gives to the keys under it; so do the WMP 11 and 12 skins' A-B keys.
        let disabledLook = image?.pressedFrameBlank == true && { if case .action = press { true } else { false } }()
        if mask == nil, isButton, image?.firstFrameBlank == true, count == 4, image?.lastFrameBlank == false, !disabledLook {
            mask = count - 1
        }
        // A key with fewer pictures than its hot and pressed frames would ask for keeps its resting
        // one: the frame after its pictures is its hit mask, never drawn (K-2's ПОИСК knob, one
        // frame a state and a white half-disc mask for each of its two halves; Electronica-302's
        // mute key, a black fan: both look the same under the pointer in AIMP 5.40).
        if isButton, let mask, mask > 0, frame >= mask, mask != count - 1 || image?.lastFrameBlank != true { frame = stateFrame }
        if case .hold = press, !isButton, count > 0 {
            // A reel or record a press seeks on (Tascam 32's, SL-1200's) is hit only on its tape or
            // grooves, the picture's last frame (its hover highlight, lit like AIMP's); its square
            // would cover the keys beside it.
            mask = count - 1
            if count > 1, interaction.hovered == control.id, image?.firstFrameBlank == false { frame = count - 1 }
        }
        if turnedOff { return (look(disabledFrame()), []) }
        // One bound to an AIMP action by its `Action` pin, four frames drawn only in the fourth
        // (nothing at rest or pressed), is no key at all: a press where no key is under it
        // moves the window (AIMP 5.40: RealPlayer 11's A-B key, in the gaps of the transport row it
        // lies over). Astra-205's switch, drawn the same but run by its script, takes the click; so
        // do keys in runs of states, drawn in a lit run (MMD3's shuffle and repeat lamps).
        if disabledLook, input.isActionKey, count == 4, image?.firstFrameBlank == true, mask == nil, isButton { return (look(frame), []) }
        // A last frame with nothing drawn in it is no mask: the whole key hits (M5's radio dots and
        // switches, seven frames, the last blank).
        let blankMask = mask == count - 1 && image?.lastFrameBlank == true
        // Hit as drawn: a mirrored key's pixels are mirrored too (`AIMPSkinControl.flipX`).
        func drawn(_ mask: AIMPAlphaMask?) -> AIMPAlphaMask? { mask?.flipped(x: control.flipX, y: control.flipY) }
        let hitMask = blankMask ? nil : drawn(AIMPAlphaMask.shared(mask.flatMap { image?.frame($0) }))
        // A mask or the key's pixels map onto its picture as drawn: at its own size where the picture
        // is not squeezed into the key (`AIMPSkinPainter.ownSizeRect`).
        let pixelsHit = mask == nil && isButton
        // Mirrored with the key, as the painter mirrors its picture about the key's rect.
        let hitRect = (hitMask != nil || pixelsHit ? AIMPSkinPainter.ownSizeRect(control, key, image: image, in: rect) : nil).map { own in
            CGRect(x: control.flipX ? rect.minX + rect.maxX - own.maxX : own.minX,
                   y: control.flipY ? rect.minY + rect.maxY - own.maxY : own.minY, width: own.width, height: own.height)
        } ?? rect
        var target = AIMPSkinTarget(control: control.id, name: name, kind: press, rect: hitRect, mask: hitMask)
        if pixelsHit { target.pixels = drawn(AIMPAlphaMask.shared(image?.frame(frame))) }
        target.holdAction = input.holdAction
        target.longClick = input.longClick
        switch press {
        case .action, .menu, .maximize: target.releaseHandler = input.onMouseUp
        default: break
        }
        return (look(frame), [target])
    }

    /// A spectrum's peak lines: each column's gauge rises with its bar at once, holds `peakHold` seconds
    /// after its bar drops, then falls at the painter's `peakFallStep` of the display's height a
    /// thirtieth of a second, so the value is the bar and the down speed is the fall.
    private func layoutPeaks(_ spectrum: AIMPControlClass.Spectrum, id: AIMPSkinControl.ID, height: CGFloat,
                             into gauges: inout [AIMPSkinControl.ID: AIMPSkinGauges.Gauge]) {
        let levels = flow.host.feedback.spectra[spectrum.source]
        let fall = AIMPSkinPainter.peakFallStep(height: height)
        for column in 0..<spectrum.columns {
            gauges[id.peak(column)] = AIMPSkinGauges.Gauge(value: AIMPSkinPainter.band(column, of: spectrum.columns, in: levels), up: .infinity, down: fall,
                                                       holdSeconds: AIMPSkinPainter.peakHold)
        }
    }
}

/// A playlist scroll bar's arrow keys, placed: each its picture at an end of the bar, the track between
/// them, which the thumb runs over.
struct ScrollArrowPlacement {
    let top: AIMPSkinImage
    let topRect: CGRect
    let foot: AIMPSkinImage
    let footRect: CGRect
    let track: CGRect

    /// Each arrow its picture's height (at most half the bar) at its end of `rect`.
    init(top: AIMPSkinImage, foot: AIMPSkinImage, in rect: CGRect) {
        let topHeight = min(top.frameSize.height, rect.height / 2), footHeight = min(foot.frameSize.height, rect.height / 2)
        self.top = top
        self.foot = foot
        topRect = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: topHeight)
        footRect = CGRect(x: rect.minX, y: rect.maxY - footHeight, width: rect.width, height: footHeight)
        track = CGRect(x: rect.minX, y: rect.minY + topHeight, width: rect.width, height: rect.height - topHeight - footHeight)
    }
}
