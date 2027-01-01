import CoreGraphics
import Foundation

/// A frame laid out, before anything is drawn: every shown item placed by AIMP's docking rules
/// (`reference/layout.md` § Items, `AIMPSkinAlignment`), and in each the controls it shows, placed, with
/// what a key shows and what the pointer can do to it. The painter draws the tree
/// (`AIMPSkinPainter.paint`); the frame's click targets, tooltips, named rects and handlers are read
/// from it (`Tree.offers`), and a window's natural size from it alone.
final class AIMPSkinLayout {
    /// What an unsupported key's tooltip says (`Control.unavailable`), and a skin menu's item.
    static let unavailableNote = "Not available in NullPlayer"
    /// A quick search box's text starts at least this far in from its left edge (`Look.search`'s `indent`).
    static let searchMinIndent: CGFloat = 4
    /// An item placed, the controls it shows in drawing order, and the items it holds.
    struct Item {
        let item: AIMPSkinItem
        let rect: CGRect
        var controls: [Control]
        var items: [Item]
        /// A scroll view's own rect, which `rect`, its whole content, scrolls through, and how far.
        var visible: CGRect? = nil
        var maxTop: CGFloat = 0
    }

    /// A control placed: where `PlaceInfo` puts it (an animator grown to its frames' size), where it
    /// draws (a display grown to its text), how it looks and what it offers the pointer, and the
    /// controls placed in it.
    struct Control {
        /// As a script restyled it.
        let control: AIMPSkinControl
        let image: AIMPSkinImage?
        let placed: CGRect
        let rect: CGRect
        /// The item's rect its window cuts it at (W10's cover strip).
        let cut: CGRect?
        var look: Look
        /// Its click targets, topmost last, and its tooltip.
        var targets: [AIMPSkinTarget]
        /// Its item's rect, where the clicks of a target `withScrolling` gives it stop (`controls(of:in:)`).
        var hitClip: CGRect? = nil
        let hint: String?
        /// A key wired to what NullPlayer does not do: dimmed, and its tooltip says so.
        var unavailable = false
        /// A key its `Accessibility` turns off: it takes no clicks, a right-click included.
        var disabled = false
        /// What the window eases from frame to frame, by the id it is eased under: a gauge's needle,
        /// the VU meters' two needles (`AIMPSkinControl.ID.meter`).
        let gauges: [AIMPSkinControl.ID: AIMPSkinGauges.Gauge]
        var controls: [Control]
        /// The frame of its picture drawn over it and the controls it holds: a panel's `CoverFrame`
        /// (1 or more) where it is not the frame the panel shows (the Onkyo M-504's VU dial over its
        /// backlight), or an AIMP 3.0 running line's second frame (`AIMPControlClass.Key.coverFrame`).
        var cover: Int? = nil
    }

    /// How a control looks this frame, all the painter needs to draw it: its class's settings and
    /// what the frame's state makes of them. The painter switches on it once.
    enum Look {
        /// A key, or a control drawn as one: this frame of its picture, a panel's fill, and its caption.
        case key(AIMPControlClass.Key, frame: Int, caption: KeyCaption)
        /// A key's caption: its text, `glyphFirst` (its centred glyph at its left, before the spaces the
        /// text opens with) and the font of its state (`AIMPSkinControl.Text.captionFont(_:)`).
        struct KeyCaption {
            let text: String
            let glyphFirst: Bool
            let font: AIMPSkinFont
        }
        /// Its picture, as it is (a library list with no library to list).
        case picture
        /// One frame of its filmstrip: a gauge's needle, an animator's step, a selector's position,
        /// a state display's state, a digit key held down.
        case frame(Int)
        /// A bar gauge lit `fraction` (0–1) of the way from its `edge`.
        case bar(fraction: Double, AIMPControlClass.Gauge.Edge)
        case digits(value: Double, AIMPControlClass.Digits)
        /// A time display's value; `colons` false while its `Flashing` reads non-zero.
        case time(seconds: Int, AIMPControlClass.Digits, colons: Bool)
        /// A slider's or seek bar's value, 0–1, and its thumb.
        case slider(AIMPControlClass.Slider, fraction: Double, thumb: AIMPSkinImage?)
        case rating(Int, indent: Int)
        /// A page selector's cells, `count` of them, `shown` lit.
        case pageSelector(count: Int, shown: Int)
        /// A spectrogram's background, and what its picture of the spectrum over time is drawn in:
        /// the painter rasterises it (`AIMPSkinSpectrogram.image`), the layout only says how.
        case spectrogram(background: UInt32?, content: UInt32)
        /// NullPlayer's playlist, the rows the quick search leaves (`shown`), and those in view.
        case playlist(AIMPSkinControl.Playlist, rows: Rows, shown: [Int], headers: [Int: GroupHeader])
        /// The library's tree or table: only the list's fill, which NullPlayer's library browser
        /// covers in the window (`AIMPSkinTarget.Kind.libraryArea`).
        case libraryArea(fill: UInt32?)
        /// The playlist's scroll bar: its thumb, `length` long, `share` of the way down the `track` (nil:
        /// all the rows are in view), and an AIMP 3.0 bar's arrow keys at its ends.
        case scrollBar(thumb: AIMPSkinImage?, length: CGFloat, share: CGFloat?, track: CGRect, arrows: ScrollArrowPlacement?)
        /// A quick search box and the search shown in it, if any, over its `fill` (ARGB). `hint` is set
        /// when the text shown is the empty box's hint (a `SearchEdit`'s), drawn in its colour and alignment.
        /// Left-aligned text starts `indent` in from the box's left edge.
        case search(String?, font: AIMPSkinFont, fill: UInt32? = nil, hint: AIMPSkinSearchHint? = nil, indent: CGFloat = AIMPSkinLayout.searchMinIndent)
        /// The tabs in view of a `TabControl` (over the playlists, the library or a tabbed group's pages) or
        /// of `PlaylistTabs`, each `picture`'s first frame, its second where lit, drawn within `clip`.
        case tabs([AIMPSkinTab], picture: AIMPSkinImage?, clip: CGRect?)
        case playlistBox(font: AIMPSkinFont?, centred: Bool)
        case equalizer(preamp: UInt32?, curve: UInt32?)
        case coverArt(AIMPControlClass.Cover)
        case glass(blur: Double?, tint: AIMPSkinColor?)
        /// The track's waveform, `played` (0–1) of it lit, in ARGB colours (a `WaveformDisplay`,
        /// or a seek bar bound to `Waveform`).
        case trackWaveform(peaks: [UInt16], played: Double, background: UInt32?, content: UInt32?, rest: UInt32? = nil,
                           thumb: AIMPSkinImage? = nil)
        /// The spectrum's bands drawn as moving waves (a `WaveFormDisplay`).
        case spectrumWaves(AIMPControlClass.Trace)
        case visualization(AIMPControlClass.Spectrum, cover: Int?)
        case spectrum(AIMPControlClass.Spectrum)
    }

    /// A group's header over the rows the quick search leaves: its name, and the count and length of
    /// the run of rows under it, up to the next group.
    struct GroupHeader: Equatable, Sendable {
        let name: String
        let count: Int
        let seconds: Int
    }

    /// The rows of the playlist in view: from row `first` (of those the quick search leaves), each a
    /// slot down from the list's top, a group's header band above the track that starts it.
    /// `visible` are the rows wholly in view, as scrolling and the scroll bar count them.
    struct Rows: Equatable, Sendable {
        struct Slot: Equatable, Sendable {
            /// The row, a position in the rows the quick search leaves.
            let row: Int
            /// Down from the list's top; the header band's height (0 with none) and the whole slot's.
            let top: CGFloat
            let header: CGFloat
            let height: CGFloat
        }

        let first: Int
        let visible: Int
        /// The last row that can be at the top: the first of the rows that fit at the bottom.
        let lastTop: Int
        let slots: [Slot]
        /// The playlist and quick search they were laid out for: a click is resolved only against the
        /// rows it saw drawn (`AIMPSkinPlayerSnapshot.Playlist.generation`).
        let generation: Int
        let search: String
        let room: CGFloat
        let metrics: AIMPSkinPlaylistMetrics

        /// `count` rows, each `height(row)` tall with its header, in `room`, from row `top`, or as
        /// near it as lets the last row show at the bottom.
        init(top: Int, count: Int, room: CGFloat, metrics: AIMPSkinPlaylistMetrics, generation: Int = 0, search: String = "",
             height: (Int) -> (header: CGFloat, item: CGFloat)) {
            (self.generation, self.search, self.room, self.metrics) = (generation, search, room, metrics)
            var lastFirst = count, used: CGFloat = 0
            while lastFirst > 0 {
                let next = height(lastFirst - 1)
                guard used + next.header + next.item <= room else { break }
                used += next.header + next.item
                lastFirst -= 1
            }
            lastTop = max(0, min(lastFirst, count - 1))
            first = min(max(0, top), lastTop)
            var slots: [Slot] = [], y: CGFloat = 0, whole = 0, row = first
            while row < count, y < room {
                let size = height(row)
                slots.append(Slot(row: row, top: y, header: size.header, height: size.header + size.item))
                y += size.header + size.item
                if y <= room { whole += 1 }
                row += 1
            }
            self.slots = slots
            visible = max(1, whole)
        }

        /// The rows shown and the room and measures they were laid out in, for a follow to a row (`AIMPSkinRuntime`).
        var viewport: AIMPSkinPlaylistViewport { .init(rows: visible, room: room, metrics: metrics) }

        /// The row whose track is at `y` down from the list's top; nil over a header or below the rows.
        func row(at y: CGFloat) -> Int? {
            slots.first { y >= $0.top + $0.header && y < $0.top + $0.height }?.row
        }
    }

    let flow: AIMPSkinDataflow
    let interaction: AIMPSkinInteraction
    var skin: AIMPSkin { flow.skin }
    /// Items this layout hid by their `AutoHide` (`autoHides`).
    private(set) var autoHidden: Set<String> = []
    /// Each scroll view laid out, by name: how far it is scrolled, how far it can be, how much of
    /// it is in sight and how tall its content is (`withScrolling` sizes its bar by it).
    private(set) var scrolls: [String: Scroll] = [:]
    /// Each playlist tab control laid out, by name: which of its tabs are in view (`withScrolling`
    /// turns on the keys that scroll them where some are not).
    var tabScrolls: [String: AIMPSkinTabScroll] = [:]

    struct Scroll {
        let top: CGFloat
        let maxTop: CGFloat
        let visible: CGFloat
        let content: CGFloat
    }
    /// The frame's measure caches and the items laid out now (`measures`), changed only through `MeasureCache`.
    var measures = MeasureCache()
    /// The controls `place` is placing now, as `MeasureCache.laying` (a script can move one into a same-named
    /// control it holds).
    var layingControls: Set<AIMPSkinControl.ID> = []
    struct Measured: Hashable {
        let item: ObjectIdentifier
        let measure: Measure
    }
    struct Hollow: Hashable { let item: ObjectIdentifier, horizontal: Bool }

    /// What this frame measured, by item and what was asked: each subtree is measured once however
    /// often docking asks (an item's slot, its `AutoHide` test and a pulled item's height all ask for
    /// its size; a row's clients for what they hold and whether they are hollow). Frame sizes are
    /// kept by depth too, as the measure stops at a depth (`size`). The items laid out now, from the
    /// form down, are kept too: none is laid out again inside itself. A skin can make one hold itself,
    /// by an item in a docked form named like the site that holds that form, or by a script moving
    /// something (`Parent :=`) onto a same-named item inside what it holds; either would lay the form
    /// out inside itself without end.
    struct MeasureCache {
        private(set) var sizes: [Measured: CGSize] = [:]
        private(set) var hollow: [Hollow: Bool] = [:]
        private(set) var laying: Set<ObjectIdentifier> = []

        /// Marks `item` as laid out now; false when it already was (nothing is entered twice).
        mutating func enter(_ item: ObjectIdentifier) -> Bool { laying.insert(item).inserted }
        mutating func leave(_ item: ObjectIdentifier) { laying.remove(item) }
        mutating func store(_ size: CGSize, for key: Measured) { sizes[key] = size }
        mutating func setHollow(_ value: Bool, for key: Hollow) { hollow[key] = value }
    }

    /// Which size of an item is asked for (`measured`): as this frame shows it, `depth` levels down
    /// the measure (`size`); or the least it takes as the skin was saved, `page` as a tabbed group's
    /// page (`leastSize`).
    enum Measure: Hashable {
        case frame(depth: Int)
        case least(page: Bool)
        /// As `frame`, the size a main window opens at (`openingSize`): an `AutoHide` item takes no
        /// room across its dock, and a `laNone` tile, lying over the room, none at all.
        case opening(depth: Int)
    }

    /// Least sizes take every page of a tabbed group, not the one it shows (`leastSize`): for a
    /// window whose shown pages measure nothing before its scripts run (IpplePlay's). Fixed for the
    /// layout's life, as the sizes it keeps are measured by it.
    let leastPages: LeastPages

    /// Whether every control shows whole, clipped by no item (`controls(of:in:)`): the key measure reads what
    /// hangs under a clipping item's edge, which the clip would otherwise leave out of the placed controls.
    var keysOutlive = false

    /// Which of a tabbed group's pages its least size counts.
    enum LeastPages {
        /// Every page, unless it shows an "off" one or was turned to the one it shows.
        case unlessOff
        case every
        case shown
    }

    /// `form`: the form laid out, whose companion's page policy the layout takes (`AIMPSkin.leastPages(form:)`),
    /// so its measure and its placement agree; `leastPages` overrides it for a measure of its own.
    init(flow: AIMPSkinDataflow, form formName: String? = nil, interaction: AIMPSkinInteraction = .init(),
         leastPages: LeastPages? = nil, leastWindow: CGSize? = nil) {
        self.flow = flow
        self.interaction = interaction
        self.leastPages = leastPages ?? flow.skin.leastPages(form: formName)
        self.leastWindow = leastWindow
    }

    /// The window's least size as first measured (`leastWindowSize`): what `AutoHide` hides at that
    /// size reads hidden to the items bound to it.
    let leastWindow: CGSize?

    /// `leastSize` of a window's `root`, measured twice: as written, then knowing that size, so a
    /// part bound to one `AutoHide` hides there takes its room. A4's compact player shows while its
    /// full one (threshold 762) does not: AIMP 5.40 opens A4 at 428x516. Bliss Dark SMod's classic
    /// caption shows while its switcher (threshold 908) does not, which at 920 px it does: AIMP's
    /// least is 920x565.
    func leastWindowSize(_ root: AIMPSkinItem) -> CGSize {
        AIMPSkinLayout(flow: flow, leastPages: leastPages, leastWindow: leastSize(root)).leastSize(root)
    }

    /// A form, or its item `rootName`, laid out at `size`; nil for a form or item the skin lacks.
    func tree(size: CGSize, item rootName: String? = nil, form formName: String? = nil) -> Tree? {
        guard let form = skin.index.form(formName) else { return nil }
        skin.pixelBudget.beginFrame()
        let root: AIMPSkinItem
        if let rootName {
            guard let item = form.item(named: rootName) else { return nil }
            root = item
        } else {
            root = form
        }
        return Tree(root: withScrolling(tree(root, in: CGRect(origin: .zero, size: size))), rootIsItem: rootName != nil,
                    autoHidden: autoHidden)
    }

    /// `item` placed at `rect`, its controls, then the items it holds, placed in turn: the order the
    /// painter draws them in.
    func tree(_ item: AIMPSkinItem, in rect: CGRect) -> Item {
        let entered = measures.enter(ObjectIdentifier(item))
        defer { if entered { measures.leave(ObjectIdentifier(item)) } }
        if item.isScrollView, let name = item.name { return scrolledTree(item, named: name, in: rect) }
        let children = layout(item, in: rect)
        let controls = self.controls(of: item, in: rect)
        return Item(item: item, rect: rect, controls: controls, items: children.map { tree($0.0, in: $0.1) })
    }

    /// The height of all a scroll view holds, as docked: what it scrolls.
    func scrolledHeight(_ item: AIMPSkinItem) -> CGFloat {
        AIMPSkinAlignment.content(item, children: shownItems(of: item), gap: flow.splitterGap(item), layoutOf: layout(of:)) {
            measured($0, .frame(depth: 0))
        }.height
    }

    /// A scroll view: what it holds laid out at its full height, moved up by how far it is
    /// scrolled; the painter clips it to `rect`, and what it scrolled out of sight takes no clicks.
    private func scrolledTree(_ item: AIMPSkinItem, named name: String, in rect: CGRect) -> Item {
        let content = scrolledHeight(item)
        let height = max(rect.height, content), maxTop = height - rect.height
        let top = min(min(max(0, CGFloat(flow.state.script[name].scrollTop ?? 0)), maxTop).rounded(), maxTop)
        scrolls[name] = Scroll(top: top, maxTop: maxTop, visible: rect.height, content: height)
        let page = CGRect(x: rect.minX, y: rect.minY - top, width: rect.width, height: height)
        var placed = Item(item: item, rect: page, controls: controls(of: item, in: page),
                          items: layout(item, in: page).map { tree($0.0, in: $0.1) })
        placed.visible = rect
        placed.maxTop = maxTop
        return placed
    }

    // MARK: Items

    /// The items of `item` that show: a tabbed group's active page, else every shown child. A dock
    /// site shows while it holds its form, docked and shown (Telos's equalizer starts hidden, over
    /// its transport panel); one holding none takes no room (A4 3.2's library site, its library a
    /// window, leaves the split view to the playlist).
    func shownItems(of item: AIMPSkinItem) -> [AIMPSkinItem] {
        AIMPSkinAlignment.participants(heldItems(item), of: item, pages: .active { self.flow.activePage($0) }, index: skin.index) { item in
            siteHolds(item) && flow.isShown(item)
        }
    }

    /// Whether `item`, when it is a dock site, holds its form docked and shown, as `shownItems` lays
    /// it out: an empty site takes no room in the window's least size either. Lumin's split view holds
    /// a 603-px library site beside its 425-px playlist site; AIMP 5.40 opens the 443-px player over
    /// its playlist, the library a window of its own, where counting both opened it 1,046 px wide.
    /// A window's natural size counts it the same way (`AIMPSkinRenderer.naturalSize`).
    func siteHolds(_ item: AIMPSkinItem) -> Bool {
        guard item.isDockSite else { return true }
        guard let form = item.name.flatMap({ skin.index.sites[$0]?.form }) else { return false }
        return flow.isDocked(form) && flow.isVisible(form)
    }

    /// What `item` holds now: its own items, less any a script moved out, plus any it moved in
    /// (`Parent :=`); a dock site also holds its form while it is docked.
    func heldItems(_ item: AIMPSkinItem) -> [AIMPSkinItem] {
        var held = flow.items(in: item)
        if item.isDockSite, let name = item.name, let site = skin.index.sites[name], flow.isDocked(site.form),
           let holder = skin.index.holders[name] {
            held.append(holder)
        }
        return measures.laying.isEmpty ? held : held.filter { !measures.laying.contains(ObjectIdentifier($0)) }
    }

    /// The controls an item or control holds now (`own`), as `heldItems`.
    func heldControls(_ element: AIMPSkinElement, own: [AIMPSkinControl]) -> [AIMPSkinControl] {
        let held = flow.controls(in: element, own: own)
        return layingControls.isEmpty ? held : held.filter { !layingControls.contains($0.id) }
    }

    /// Where `item`'s shown items go in `rect`: docked edges in the order AIMP docks them
    /// (`AIMPSkinAlignment.dockOrder`), items with no `Alignment` down from the top with the top bars;
    /// clients sharing what is left; each inset by its margins.
    func layout(_ item: AIMPSkinItem, in rect: CGRect) -> [(AIMPSkinItem, CGRect)] {
        var items = shownItems(of: item)
        // A tab page with no size of its own fills its group, whatever its alignment: pages are
        // alternatives, not a stack (Kantaris-Teyp's deck pages say none, and stood 49 px tall in a
        // 250-px group). One with a picture keeps its size (Nakamichi BX's slider scales).
        if item.isTabbedGroup, items.count == 1, let page = items.first, !hasOwnSize(page) {
            return [(page, layout(of: page).inset(rect))]
        }
        // Clients share along the item's direction, which it need not write: a caption bar's icon,
        // title and keys sit across it, a side pane's parts down it.
        let horizontal = item.layout.isRow
        items = items.filter { child in
            guard autoHides(child, in: rect, row: horizontal) || neverShows(child, in: item) else { return true }
            if let name = child.name { autoHidden.insert(name) }
            return false
        }
        // What the docked items leave, as its four edges, not a `CGRect`: once bars overflow the item
        // its height goes negative, which a `CGRect` reads flipped (its `minY` above its origin), so
        // later bars were placed from the wrong edge and a client stood over the bars. Gilly AIO's
        // playlist, laid out in a 94-px window while its size was searched (190 px of bars on top),
        // read 190 px tall and stopped the search there. What is left is never less than none.
        var top = rect.minY, bottom = rect.maxY, left = rect.minX, right = rect.maxX
        func across() -> CGFloat { max(0, right - left) }
        func down() -> CGFloat { max(0, bottom - top) }
        // Docked and run items, placed in their slots; clients' shares of what is left, inset below.
        var placed: [Int: CGRect] = [:]
        var shared: [Int: CGRect] = [:]
        // An item's `AlignmentMargins` sit outside it: its slot is its size plus them (Sony TC-MR2's
        // cassette docks left with 85 px before it and 509 after), and it is inset from the slot.
        func slot(_ item: AIMPSkinItem) -> (CGFloat, CGFloat) {
            let slot = layout(of: item).slot(size(item))
            return (slot.width, slot.height)
        }
        // An item with no height of its own that keeps its size (`AutoSize` False), over a client, is as tall as
        // what it holds, not laid under the client: AIMP 5.40 stands Mizizi Twiga V3's deck (`MainObject`,
        // `SizeMinimal` 400,0) 158 px tall over its playlist. Otherwise its own height, and the run is its slot.
        func standingHeight(_ item: AIMPSkinItem, slotHeight: CGFloat) -> (ih: CGFloat, run: CGFloat) {
            let ih = size(item).height
            guard ih <= 0, !layout(of: item).autoSize, items.contains(where: { layout(of: $0).room == .shares }) else {
                return (ih, slotHeight)
            }
            let held = openingSize(item)
            return (held.height, layout(of: item).slot(held).height)
        }
        // The item in a slot at `x`, `y`, `width` by `height`, inset by its margins from those edges,
        // not from a `CGRect` of the slot: negative margins can leave a slot 0 or less (its size the
        // item's plus them), which a `CGRect` standardises, flipping the item over the run. Inset
        // from its edges, the item keeps its own size at its margins: hm Touch's 30-px title-bar fill
        // (margins 74,-227,14,0, a slot of -197) stood 424 px tall over its display.
        func inSlot(_ item: AIMPSkinItem, x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) -> CGRect {
            let m = layout(of: item).margins ?? AIMPSkinImage.Margins()
            return CGRect(x: x + CGFloat(m.left), y: y + CGFloat(m.top),
                          width: width - CGFloat(m.left + m.right), height: height - CGFloat(m.top + m.bottom))
        }
        for i in AIMPSkinAlignment.dockOrder(items.map(layout(of:))) {
            let child = items[i]
            let (w, h) = slot(child)
            switch layout(of: child).dock {
            case .top?:
                placed[i] = inSlot(child, x: left, y: top, width: across(), height: h)
                top += h
            case nil:
                // Items with no `Alignment` run down from the top with the top bars, in their turn, whatever
                // the parent's `LayoutDirection` (Soot's 50-px caption bar over its three transport keys, laid
                // side by side), and so over the side panels; one with no height of its own is left to fill
                // what remains once every edge has docked. Where negative margins pull one back over the run
                // (TEAC CD-RW890's NEXT key: 20 px tall with -20 above, beside PREV, 20 tall with -84 above),
                // its slot is 0 or less: it is placed all the same, sits at its margins (`inSlot`), and the run
                // moves on by the slot. A `laTop` bar, in the same queue, keeps its own height: the growth
                // below and the fill are seen only on items with no `Alignment`.
                let standing = standingHeight(child, slotHeight: h)
                let ih = standing.ih
                var run = standing.run
                // Once a page down it has been turned, at least as tall as what it then holds needs:
                // Kantaris-Teyp's 37-px `Ana2` holds its cassette page, and the track-info and wave
                // bars its settings show under it; at 37 px those piled up over the cassette.
                if run > 0, ih > 0, holdsTurnedPage(child) {
                    let least = leastSize(child).height
                    if least > ih { run += least - ih }
                }
                if run > 0 || ih > 0 {
                    placed[i] = inSlot(child, x: left, y: top, width: across(), height: run)
                    top += run
                }
            case .bottom?:
                placed[i] = inSlot(child, x: left, y: bottom - h, width: across(), height: h)
                bottom -= h
            case .left?:
                placed[i] = inSlot(child, x: left, y: top, width: w, height: down())
                left += w
            case .right?:
                placed[i] = inSlot(child, x: right - w, y: top, width: w, height: down())
                right -= w
            default:
                break
            }
        }
        let free = CGRect(x: left, y: top, width: across(), height: down())
        var clients = items.indices.filter { placed[$0] == nil && layout(of: items[$0]).room == .shares }
        // Whether item `i` has room in its slot `rect`: what its content gets once its `AlignmentMargins` are
        // applied, so a zero slot that negative margins widen still holds its content.
        func hasRoom(_ i: Int, _ rect: CGRect) -> Bool {
            let content = layout(of: items[i]).inset(rect)
            return (horizontal ? content.width : content.height) > 0
        }
        // A client with nothing to show takes no share of the row beside one that has (RealPlayer
        // 11's empty `EqualizerFrame` held 300 px of its info strip open on the desktop), unless each of
        // those stops at a size of its own: it then takes what they leave. Soot's side pane keeps its
        // version and credits (`SizeMaximal` 19 and 130 tall) at its foot by an empty client over them.
        var unseen = Set<Int>()
        if clients.count > 1, clients.contains(where: { !isHollow(items[$0], horizontal: horizontal) && isUnbounded(items[$0], horizontal: horizontal) }) {
            for i in clients where isHollow(items[i], horizontal: horizontal) {
                shared[i] = horizontal ? CGRect(x: free.minX, y: free.minY, width: 0, height: free.height)
                    : CGRect(x: free.minX, y: free.minY, width: free.width, height: 0)
            }
            clients.removeAll { shared[$0] != nil }
        }
        if clients.count > 1 {
            // Laid out in `AlignmentLevel` order, level 0 first (Soot's Prev, PlayPause and Next, written the
            // other way round). A split view's panes go as written, AIMP 5.40 sets AndroEvolution's playlist
            // pane (level 1) left of its file-info pane (level 0), but those that hide themselves (`AutoHide`)
            // follow the others, by threshold: M5's Mini Player writes its seek bar (from 500 px) before its
            // title (from 300), and AIMP 5.40 sets the title first.
            func place(_ i: Int) -> Double {
                let laid = layout(of: items[i])
                return !item.isSplitView ? Double(laid.level) : laid.autoHide ? laid.autoHideThreshold ?? 0 : -1
            }
            clients.sort { (place($0), $0) < (place($1), $1) }
            // Each at least what it holds needs (LX-tix's cover beside its 200-px info panel). In a
            // form the user cannot size, where the room holds every one at the size its pictures give
            // it, each starts there: AIMP 5.40 draws Himera's 885-px deck whole beside its 354-px
            // playlist site in a 1261-px window, whatever `SizeMaximal` its deck's picture says, and
            // gives the deck no room without one. A form the user sizes keeps the even split, unseen
            // in AIMP and with no jump at the size where every picture just fits.
            func extent(_ size: CGSize) -> CGFloat { horizontal ? size.width : size.height }
            let least = clients.map { extent(leastSize(items[$0])) }
            let fixed = skin.index.fixedItems.contains(ObjectIdentifier(item))
            let frames = fixed ? clients.map { extent(size(items[$0])) } : []
            let fits = fixed && clients.map { let sides = slot(items[$0]); return horizontal ? sides.0 : sides.1 }.reduce(0, +) <= extent(free.size) + 0.5
            // In a form the user sizes, one that can fill only so much (`usableRoom`) leaves the rest to
            // one that can fill any: AIMP 5.40 sets Red Bias's cover and track info at the right of the
            // spectrum. Groover's sidebar keeps its 320 px beside its page, unlike AIMP 5.40: that shares
            // by their minimums, and its Now playing page, with none, gets no room at all.
            let usable = fixed ? [] : clients.map { usableRoom(items[$0], horizontal: horizontal) }
            let takesRest = zip(clients, usable).contains { $1 == nil && isUnbounded(items[$0], horizontal: horizontal) }
            let limits = takesRest ? usable : []
            let minimums = fits ? zip(least, frames).map(max) : least
            func split(_ seats: [Int]) -> [CGRect] {
                AIMPSkinAlignment.share(free, among: seats.map { layout(of: items[clients[$0]]) }, vertical: !horizontal,
                                        limits: limits.isEmpty ? [] : seats.map { limits[$0] }, minimums: seats.map { minimums[$0] },
                                        byMinimum: item.isSplitView, gap: flow.splitterGap(item))
            }
            // A split view's pane given no room is not drawn, so it takes no splitter either: the rest share again without it.
            let all = clients.indices.map { $0 }
            let first = split(all)
            let seats = item.isSplitView ? all.filter { hasRoom(clients[$0], first[$0]) } : all
            for (seat, rect) in zip(seats, seats.count == all.count ? first : split(seats)) { shared[clients[seat]] = rect }
            unseen = Set(all.map { clients[$0] }).subtracting(seats.map { clients[$0] })
        }
        // A split view's pane left no room is not drawn: M5's second title and transport keys, beside its first.
        let roomless = !item.isSplitView ? [] : Set(shared.filter { !hasRoom($0.key, $0.value) }.keys).union(unseen)
        return items.enumerated().compactMap { i, slot in
            if let rect = placed[i] { return (slot, rect) }
            if roomless.contains(i) { return nil }
            // An item laid in what is left, inset by more margin than that has, has no room either,
            // not a flipped rect.
            let rect = layout(of: slot).inset(shared[i] ?? free)
            return (slot, CGRect(origin: rect.origin, size: CGSize(width: max(0, rect.size.width), height: max(0, rect.size.height))))
        }
    }

    /// Whether `item` stops at no size of its own along the row's direction: neither its `Size` nor its
    /// `SizeMaximal` bounds it there.
    private func isUnbounded(_ item: AIMPSkinItem, horizontal: Bool) -> Bool {
        let laid = layout(of: item)
        return [laid.size, laid.sizeMaximal].allSatisfy { AIMPSkinItem.Layout.extent($0, vertical: !horizontal) == nil }
    }

    /// Whether a panel in `item`'s tree has been turned on: a tabbed group with an empty "off" page,
    /// turned (by a key or a script) to a page with content (Kantaris-Teyp's track-info and wave
    /// bars). A group turned between two full pages is not (WMP12 SB's two toolbar rows).
    private func holdsTurnedPage(_ item: AIMPSkinItem) -> Bool {
        if item.isTabbedGroup, let name = item.name, let active = flow.state.script[name].activePage {
            func empty(_ page: AIMPSkinItem) -> Bool { page.items.isEmpty && page.controls.isEmpty }
            let pages = item.items.filter { $0.name.flatMap { skin.index.tabOf[$0] } != nil }
            let shown = pages.first { $0.name.flatMap { skin.index.tabOf[$0]?.index } == active }
            if let shown, !empty(shown), pages.contains(where: empty) { return true }
        }
        return item.items.contains { holdsTurnedPage($0) }
    }

    /// An item's declared size; a side it leaves at 0 takes its texture's (AIMP sizes such an item to
    /// its picture: Technicss docks a 0×0 `Deck` whose texture is the whole player), else its shown
    /// children's docked (Nakamichi BX docks a pictureless `Deck` around its 306-px face). Measured
    /// once a frame (`MeasureCache.sizes`).
    func size(_ item: AIMPSkinItem, depth: Int = 0) -> CGSize { measured(item, .frame(depth: depth)) }

    /// What `item`'s parts add up to as docked, the size AIMP 5.40 opens a main window at
    /// (ad-repo/nullplayer#948, black-box on W8 Light's variants under Wine): each part its declared
    /// size, else its picture's, else what it holds, clients included (side by side, they add up:
    /// Loreen with both its 650-px panels shown opened 1300 wide). An `AutoHide` part takes no room
    /// across its dock: a client none, a top bar or one with no `Alignment` no height, a side strip
    /// no width but its height. A `laNone` tile takes none.
    func openingSize(_ item: AIMPSkinItem) -> CGSize { measured(item, .opening(depth: 0)) }
}
