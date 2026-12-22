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
        /// Its item's rect, which a view scroll bar's clicks stop at once `withScrollBars` gives it
        /// its target (`controls(of:in:)`).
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
        /// `library`: the tab is the music library's, not the playlist's; `playing`: NullPlayer is playing.
        case tabControl(AIMPSkinControl.Tabs, library: Bool, playing: Bool)
        case playlistTabs(AIMPSkinControl.Tabs, playing: Bool)
        /// A `TabControl`'s tabs over a tabbed group's pages (`AIMPControlClass.pageTabs`).
        case pageTabs(AIMPSkinControl.Tabs, [AIMPSkinPageTab])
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
    /// it is in sight and how tall its content is (`withScrollBars` sizes its bar by it).
    private(set) var scrolls: [String: Scroll] = [:]

    struct Scroll {
        let top: CGFloat
        let maxTop: CGFloat
        let visible: CGFloat
        let content: CGFloat
    }
    /// What this frame measured, by item and what was asked: each subtree is measured once however
    /// often docking asks (an item's slot, its `AutoHide` test and a pulled item's height all ask for
    /// its size; a row's clients for what they hold and whether they are hollow). Frame sizes are
    /// kept by depth too, as the measure stops at a depth (`size`).
    private var sizes: [Measured: CGSize] = [:]
    private var hollow: [Hollow: Bool] = [:]
    private struct Hollow: Hashable { let item: ObjectIdentifier, horizontal: Bool }
    /// The items and controls being laid out now, from the form down: none is laid out again inside
    /// itself. A skin can make one hold itself, by an item in a docked form named like the site that
    /// holds that form, or by a script moving something (`Parent :=`) onto a same-named item inside
    /// what it holds; either would lay the form out inside itself without end.
    private var laying: Set<ObjectIdentifier> = []
    /// The controls `place` is placing now, as `laying` (a script can move one into a same-named
    /// control it holds).
    var layingControls: Set<AIMPSkinControl.ID> = []
    private struct Measured: Hashable {
        let item: ObjectIdentifier
        let measure: Measure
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
    let leastByEveryPage: Bool

    init(flow: AIMPSkinDataflow, interaction: AIMPSkinInteraction = .init(), leastByEveryPage: Bool = false,
         leastWindow: CGSize? = nil) {
        self.flow = flow
        self.interaction = interaction
        self.leastByEveryPage = leastByEveryPage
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
        AIMPSkinLayout(flow: flow, leastByEveryPage: leastByEveryPage, leastWindow: leastSize(root)).leastSize(root)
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
        return Tree(root: withScrollBars(tree(root, in: CGRect(origin: .zero, size: size))), rootIsItem: rootName != nil,
                    autoHidden: autoHidden)
    }

    /// `item` placed at `rect`, its controls, then the items it holds, placed in turn: the order the
    /// painter draws them in.
    func tree(_ item: AIMPSkinItem, in rect: CGRect) -> Item {
        let entered = laying.insert(ObjectIdentifier(item)).inserted
        defer { if entered { laying.remove(ObjectIdentifier(item)) } }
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
        var held = moved(item.items, holder: item.name) { if case .item(let item) = $0 { item } else { nil } }
        if item.isDockSite, let name = item.name, let site = skin.index.sites[name], flow.isDocked(site.form),
           let holder = skin.index.holders[name] {
            held.append(holder)
        }
        return laying.isEmpty ? held : held.filter { !laying.contains(ObjectIdentifier($0)) }
    }

    /// The controls an item or control holds now (`own`), as `heldItems`.
    func heldControls(_ element: AIMPSkinElement, own: [AIMPSkinControl]) -> [AIMPSkinControl] {
        let held = moved(own, holder: element.name) { if case .control(let control) = $0 { control } else { nil } }
        return layingControls.isEmpty ? held : held.filter { !layingControls.contains($0.id) }
    }

    /// `own` less any a script moved out of `holder`, plus any it moved in, by name.
    private func moved<Element: AIMPSkinElement>(_ own: [Element], holder name: String?,
                                                 as kind: (AIMPSkinIndex.Element) -> Element?) -> [Element] {
        let moved = flow.state.script.parents
        guard !moved.isEmpty else { return own }
        // An unnamed holder (a form's root) keeps none it lost either, so an item moved under its own
        // descendant is not reached twice, round and round.
        let kept = own.filter { child in child.name.flatMap { moved[$0] }.map { $0 == name } ?? true }
        guard let name else { return kept }
        return kept + moved.filter { $0.value == name && skin.index.parentOf[$0.key] != name }.keys.sorted()
            .compactMap { skin.index.byName[$0].flatMap(kind) }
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
        items = items.filter { item in
            guard autoHides(item, in: rect, row: horizontal) else { return true }
            if let name = item.name { autoHidden.insert(name) }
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
                let ih = size(child).height
                // Once a page down it has been turned, at least as tall as what it then holds needs:
                // Kantaris-Teyp's 37-px `Ana2` holds its cassette page, and the track-info and wave
                // bars its settings show under it; at 37 px those piled up over the cassette.
                var run = h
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
        // A client with nothing to show takes no share of the row beside one that has (RealPlayer
        // 11's empty `EqualizerFrame` held 300 px of its info strip open on the desktop), unless each of
        // those stops at a size of its own: it then takes what they leave. Soot's side pane keeps its
        // version and credits (`SizeMaximal` 19 and 130 tall) at its foot by an empty client over them.
        if clients.count > 1, clients.contains(where: { !isHollow(items[$0], horizontal: horizontal) && isUnbounded(items[$0], horizontal: horizontal) }) {
            for i in clients where isHollow(items[i], horizontal: horizontal) {
                shared[i] = horizontal ? CGRect(x: free.minX, y: free.minY, width: 0, height: free.height)
                    : CGRect(x: free.minX, y: free.minY, width: free.width, height: 0)
            }
            clients.removeAll { shared[$0] != nil }
        }
        if clients.count > 1 {
            // Laid out in `AlignmentLevel` order, level 0 first (Soot's Prev, PlayPause and Next, written the
            // other way round), or as written where they are a split view's panes: AIMP 5.40 sets
            // AndroEvolution's playlist pane (level 1) left of its file-info pane (level 0).
            if !item.isSplitView { clients.sort { (layout(of: items[$0]).level, $0) < (layout(of: items[$1]).level, $1) } }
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
            let shares = AIMPSkinAlignment.share(free, among: clients.map { layout(of: items[$0]) }, vertical: !horizontal,
                                            minimums: fits ? zip(least, frames).map(max) : least, gap: flow.splitterGap(item))
            for (i, rect) in zip(clients, shares) { shared[i] = rect }
        }
        return items.enumerated().map { i, item in
            if let rect = placed[i] { return (item, rect) }
            // An item laid in what is left, inset by more margin than that has, has no room either,
            // not a flipped rect.
            let rect = layout(of: item).inset(shared[i] ?? free)
            return (item, CGRect(origin: rect.origin, size: CGSize(width: max(0, rect.size.width), height: max(0, rect.size.height))))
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
    /// once a frame (`sizes`).
    func size(_ item: AIMPSkinItem, depth: Int = 0) -> CGSize { measured(item, .frame(depth: depth)) }

    /// What `item`'s parts add up to as docked, the size AIMP 5.40 opens a main window at
    /// (ad-repo/nullplayer#948, black-box on W8 Light's variants under Wine): each part its declared
    /// size, else its picture's, else what it holds, clients included (side by side, they add up:
    /// Loreen with both its 650-px panels shown opened 1300 wide). An `AutoHide` part takes no room
    /// across its dock: a client none, a top bar or one with no `Alignment` no height, a side strip
    /// no width but its height. A `laNone` tile takes none.
    func openingSize(_ item: AIMPSkinItem) -> CGSize { measured(item, .opening(depth: 0)) }

    /// What an item's `SizeMinimal`s add up to as AIMP docks them (`AIMPSkinAlignment.content`), each
    /// with its `AlignmentMargins`; a tabbed group's saved-shown pages are alternatives. An item that
    /// declares none and holds none counts its picture when it is a tabbed group's page and the
    /// picture a real one (`AIMPSkinPolicy.pictureSide`: RealPlayer 11's 210-px cover page): a page is
    /// sized by what it shows. It reads which items count from the skin as written and from where
    /// its forms dock, not from the frame's other state: a row's clients take at least this (LX-tix's
    /// cover beside its info panel), and a window opens no smaller. Tile strips docked at an item's
    /// edges count their room across their dock (`stripRoom`). Pictures and strips are read as the
    /// frame shows them (`picture(of:)`, `isStrip`), following any resource a script repointed.
    func leastSize(_ item: AIMPSkinItem, page: Bool = false) -> CGSize { measured(item, .least(page: page)) }

    /// `item`'s texture as the frame shows it, when it is a picture (`AIMPSkinPolicy.isPicture`).
    func picture(of item: AIMPSkinItem) -> AIMPSkinImage? {
        texture(of: item).flatMap { AIMPSkinPolicy.isPicture($0) ? $0 : nil }
    }

    /// Whether `item` is a tile strip: its texture, as the frame shows it, a tile too thin to size a
    /// window by (`AIMPSkinPolicy.isPicture`).
    func isStrip(_ item: AIMPSkinItem) -> Bool {
        texture(of: item).map { !AIMPSkinPolicy.isPicture($0) } ?? false
    }

    /// `item`'s texture as the frame shows it, when it has pixels; nil for a form's root.
    private func texture(of item: AIMPSkinItem) -> AIMPSkinImage? {
        guard item.isItem, let image = flow.image(item.texture), image.hasPixels else { return nil }
        return image
    }

    /// The room a tile strip takes across its dock as the layout gives it, 0 the other way and for
    /// anything else: BLACK ONIX's 51-px `BaseLeft` and `BaseRight` beside its 899-px middle, which
    /// AIMP 5.40 opens at 1001 px. One that hides itself when its window is too small (`AutoHide`)
    /// takes none: the window may shrink past it; nor does one hidden by where a form docks
    /// (`hiddenByDocking`). Either still counts what it holds, as any item: leaving a playlist's
    /// undocked-only bars out whole, with what they hold, shrank 18 playlist windows.
    private func stripRoom(_ item: AIMPSkinItem) -> CGSize {
        let laid = layout(of: item)
        guard isStrip(item), !laid.autoHide, !hiddenByDocking(item) else { return .zero }
        return laid.room.project(size(item))
    }

    /// `item`'s size as `measure` asks, measured once a frame.
    private func measured(_ item: AIMPSkinItem, _ measure: Measure) -> CGSize {
        let key = Measured(item: ObjectIdentifier(item), measure: measure)
        if let size = sizes[key] { return size }
        let entered = laying.insert(ObjectIdentifier(item)).inserted
        defer { if entered { laying.remove(ObjectIdentifier(item)) } }
        var size = self.measure(item, measure)
        // A scroll view asks for no height but its own `SizeMinimal`: it scrolls what it holds
        // (`scrolledHeight`). AIMP 5.40 opens a 45-px bar over one holding 400 px at 45, and at 105
        // with a 60-px minimum; M5's options, their pane's 394-px minimum around one, at 526.
        if item.isScrollView { size.height = layout(of: item).sizeMinimal?.height ?? 0 }
        sizes[key] = size
        return size
    }

    /// The one sizing rule both measures follow, each with its own children and pictures: what the
    /// item holds docked (`AIMPSkinAlignment.content`: every child in its slot, as `layout` places it),
    /// no smaller than its `SizeMinimal`, as a script set it (`layout(of:)`): AIMP 5.40 sizes Soot's
    /// settings window to the least its script's row widths add up to.
    private func measure(_ item: AIMPSkinItem, _ measure: Measure) -> CGSize {
        switch measure {
        case .least(let pageItem):
            let layout = self.layout(of: item)
            let holds = layout.sizesToContent(least: true)
            let tabbed = item.isTabbedGroup
            let shown = AIMPSkinAlignment.participants(item.items, of: item, pages: .everyElseFirst, index: skin.index) {
                holds && $0.savedShown && !self.hiddenWithPage($0) && !self.hiddenBySkinState($0) && self.siteHolds($0)
                    && !self.yieldsWhenSmall($0)
            }
            // A tabbed group showing an empty page, an "off" page beside a panel, takes no room, as
            // AIMP sizes the window to what it shows: Kantaris-Teyp's track-info and wave-bar panels
            // are such pages (`ParcaBilgino`, `SeekBarno`); their 178-px panel opened the window that
            // much taller, a see-through gap over its transport bar. A group showing a page with
            // content is as big as its biggest page (Easiness 2's and BLACK ONIX's views), as is one
            // whose shown page is so only by state not yet run, or under `leastByEveryPage`.
            let active = tabbed && !leastByEveryPage ? item.name.map { flow.activePage($0) } : nil
            let page = active.flatMap { active in shown.first { $0.name.flatMap { skin.index.tabOf[$0]?.index } == active } }
            // Once turned (by a key or a script), the page shown alone: Kantaris-Teyp's mini player
            // page gives back the cassette's height, its info panel takes its own.
            let turned = item.name.map { flow.state.script[$0].activePage != nil } ?? false
            // An empty page is "off" only beside a page with content (Prolux Revolution's one page,
            // `G1`, holds nothing but its picture, which sizes it).
            let off = { (page: AIMPSkinItem) in page.items.isEmpty && page.controls.isEmpty && shown.count > 1 }
            let children = page.map { off($0) ? [] : turned ? [$0] : shown } ?? shown
            // Its strips take their room (`stripRoom`), unless it has a picture of its own: the picture
            // sizes it and holds them (Cloudy Dreams' 30- and 50-px bars in its 800×400 `MyMaster`,
            // which AIMP 5.40 opens at 800×400).
            let picture = self.picture(of: item)
            var size = layout.floored(AIMPSkinAlignment.content(item, children: children, gap: flow.splitterGap(item), layoutOf: self.layout(of:)) { child in
                let least = measured(child, .least(page: tabbed))
                guard picture == nil else { return least }
                let strip = stripRoom(child)
                return CGSize(width: max(least.width, strip.width), height: max(least.height, strip.height))
            })
            // One the user cannot size by height keeps the height its pictures give it: Arctur's top
            // bar (`Main`, its 61-px picture on the bar inside it) over its playlist site's 220-px
            // minimum, which AIMP 5.40 opens at 281; Protoss's whole 644-px face.
            if layout.fixedHeight, item.isItem {
                size.height = max(size.height, measured(item, .frame(depth: 0)).height)
            }
            if pageItem, layout.sizeMinimal == nil, size == .zero, let picture {
                return picture.frameSize
            }
            return size
        case .frame(let depth), .opening(let depth):
            let layout = self.layout(of: item)
            let opening: Bool = { if case .opening = measure { return true } else { return false } }()
            // One that sizes to its content takes its picture's size before its `SizeMinimal`, which
            // is then only a floor: Aurorae's 238-px `MainClient` (minimum 230) holds its seek bar at
            // 224, and its `MainDock` (8 to 16) shows its 16-px frame, as AIMP 5.40 lays them out.
            // `AutoSize` `False` keeps the minimum as its size (Crysis 2 Nanosuite's `MainClient`).
            var size = layout.autoSize ? (layout.size ?? .zero) : layout.floored(layout.size ?? .zero)
            // Opening, a texture that is no picture (a nine-slice frame, a tile) around parts is only a
            // floor: it stretches around them. Euphoria Lux Compact's 206-px shadow frame around its
            // deck, which AIMP 5.40 opens at what the deck's parts add up to (`stretchesAround`).
            var stretchesAround = false
            if size.width == 0 || size.height == 0, let picture = flow.image(item.texture), picture.hasPixels {
                stretchesAround = opening && !AIMPSkinPolicy.isPicture(picture) && !heldItems(item).isEmpty
                if size.width == 0 { size.width = picture.frameSize.width }
                if size.height == 0 { size.height = picture.frameSize.height }
            }
            if layout.autoSize { size = layout.floored(size) }
            // `SizeMinimal` is only a minimum: the item grows to hold its children, their margins included
            // (RealPlayer 11's 60-px `Conta` holds a 210-px cover 17 px down, above the equalizer).
            let grows = layout.size == nil && (layout.sizeMinimal != nil || stretchesAround)
            // `AutoSize` `False` keeps a size the item has; one with none at all still holds its children
            // (Unsquareable's cover column, 0 px wide, let its 192-px cover lie under the title). Eight
            // levels down the measure stops: a script may have moved an item into its own child.
            // Opening, one that keeps its minimum still holds its parts: AIMP 5.40 opens Dual C 846's
            // 1194-px `Main_Container` (`AutoSize` `False`, at most 1194) at the 1196 of its decks.
            guard size.width == 0 || size.height == 0 || grows, depth < 8,
                  layout.sizesToContent() || size == .zero || (opening && grows) else { return size }
            // Children as `layout` places them (FLAT DARK's 48-px top: a 24-px caption over a 24-px
            // menu); of a tabbed group, the page it shows (Bento's 155-px basic view, not its 161-px
            // advanced ones, whose height would stretch the basic one's picture).
            // A dock site holding no form takes no room, as `shownItems` lays it out (`siteHolds`):
            // Telos's hidden equalizer site left a 110-px gap over its playlist, which AIMP 5.40
            // draws straight under the top panel.
            let shown = AIMPSkinAlignment.participants(heldItems(item), of: item, pages: .active { self.flow.activePage($0) },
                                                       index: skin.index) { siteHolds($0) && flow.isShown($0) }
            // Opening, a `laNone` tile and an `AutoHide` client take no room, margins and all; an
            // `AutoHide` bar none across its dock, its margins there given back (`slot` adds them).
            // A tabbed group's page is the group's whole room, whatever its own `Alignment`.
            let tabbed = item.isTabbedGroup
            let parts = opening && !tabbed
                ? shown.filter { child in !(child.layout.dock == AIMPSkinDock.none || (child.layout.dock == .client && child.layout.autoHide)) }
                : shown
            let content = AIMPSkinAlignment.content(item, children: parts, gap: flow.splitterGap(item), layoutOf: self.layout(of:)) { child in
                guard opening else { return measured(child, .frame(depth: depth + 1)) }
                var size = measured(child, .opening(depth: depth + 1))
                guard !tabbed, child.layout.autoHide else { return size }
                let m = self.layout(of: child).margins
                switch child.layout.dock {
                case .left?, .right?: size.width = -CGFloat((m?.left ?? 0) + (m?.right ?? 0))
                default: size.height = -CGFloat((m?.top ?? 0) + (m?.bottom ?? 0))
                }
                return size
            }
            if size.width == 0 { size.width = content.width } else if grows { size.width = max(size.width, content.width) }
            if size.height == 0 { size.height = content.height } else if grows { size.height = max(size.height, content.height) }
            return size
        }
    }

    /// Whether `item` shows only with a tabbed group's page that group is not on: Bento's tab
    /// strips, one per view (`La`, `La2`, `La3`), side by side in one row, each the room of its own.
    private func hiddenWithPage(_ item: AIMPSkinItem) -> Bool {
        item.gates.contains { gate in
            guard gate.pin == "Visibility", let page = gate.source, skin.index.tabOf[page] != nil else { return false }
            return !flow.isOnActivePage(page)
        }
    }

    /// Whether `item` is hidden by the skin's own state at its start: a `Visibility` binding that reads
    /// 0 from what only the skin moves (`isSkinState`). Lux & Nox's player (`master`, shown at
    /// position 2 of the counter `skinWelcomeScreenProvider`) sits under its 550-px welcome screen,
    /// shown at 0 and 1: AIMP 5.40 opens the 870×550 welcome screen alone, and counting both opened
    /// an 870×1100 window, its bottom half empty. Messa's dock area (`mwDockSites`) shows while its
    /// playlist site does, through a commutator; AIMP opens the 562×247 player alone. Bindings to the
    /// player (its state, the track) are not read here: they change as it plays, and the window is
    /// sized for them. Nor are any in a skin whose format sizes without them (`AIMPSkinDialect`).
    private func hiddenBySkinState(_ item: AIMPSkinItem) -> Bool {
        guard skin.index.dialect.sizesBySkinState else { return false }
        return item.gates.contains { gate in
            guard let source = gate.source, isSkinState(source, pin: gate.pin) else { return false }
            // One that `AutoHide` hides at the window's least size reads hidden (`leastWindowSize`).
            if case .item(let other)? = skin.index.byName[source], hiddenAtLeastWindow(other) { return gate.shaped(0) == 0 }
            return flow.value(of: gate, gating: item.name) == 0
        }
    }

    /// Whether `item` is hidden by where a form docks: a `Visibility` binding to a form's `Docked` pin
    /// that reads 0, as `siteHolds` reads the dock sites. Retrix's 5-px `Basic_downpanel` shows only
    /// while its playlist is undocked; AIMP 5.40 opens Retrix, its playlist docked, at 629×480. Only a
    /// strip's own room reads it (`stripRoom`): items count as written, as they did, so a playlist's
    /// undocked-only bars still size its own window (Glass AIMP's, Trident 4's).
    private func hiddenByDocking(_ item: AIMPSkinItem) -> Bool {
        item.gates.contains { gate in
            guard case .docked = gate.read else { return false }
            return flow.value(of: gate) == 0
        }
    }

    /// Whether `source`'s `pin` moves only with the skin's own state: a counter, scripted or not (both
    /// start at their default position in AIMP: M5's scripted panels open its 752×511 window, which
    /// counting them shown opened at 1001×772), an item's or control's `Visibility`, or a commutator
    /// over such values.
    private func isSkinState(_ source: String, pin: String?, depth: Int = 0) -> Bool {
        guard depth < 8 else { return false }
        if skin.index.byName[source] != nil { return pin == "Visibility" }
        guard let provider = skin.index.providers[source] else { return false }
        switch provider.kind {
        case .counter: return true
        case .commutator, .multiplexer:
            let links = provider.bindings.links
            return !links.isEmpty && links.allSatisfy { link in
                link.source.map { isSkinState($0, pin: link.pin, depth: depth + 1) } ?? false
            }
        default: return false
        }
    }

    /// Whether `item` takes the height its parent gives it beyond its own, as `layout` places what it
    /// shows: one holding nothing shown fills its rect; else a shown client or side panel that does
    /// (a tabbed group's page with no size of its own fills the group, as `layout` places it). An item
    /// down from the top, or a top or bottom bar, keeps its own height. RealPlayer 10's form with its
    /// `LCon` client hidden has only its caption and its 90-px transport bar left: nothing takes more.
    /// `excludes`: the children that take none of the height, none by default. A window beside the
    /// deck (`AIMPSkinRenderer.placedSize`) excludes `AllowResizeByHeight` False and a `SizeMaximal`
    /// height: AIMP 5.40 opens Smoke_And_Flame's equalizer, a locked client, at its 131 px beside a
    /// 534-px deck, Sambakati's (a client capped at 377) at its 231 beside 420, and a synthetic client
    /// capped at 400 at its 169 beside 281, where one capped only across stretches. Whether a deck held to what is left
    /// (`collapsedHeight`) reads them so is unmeasured.
    func stretchesDown(_ item: AIMPSkinItem, excludes: (AIMPSkinItem.Layout) -> Bool = { _ in false }, depth: Int = 0) -> Bool {
        guard !holdsStretchedList(item) else { return true }
        let shown = shownItems(of: item)
        guard !shown.isEmpty, depth < 8 else { return true }
        return shown.contains { child in
            guard !excludes(child.layout) else { return false }
            let fills = child.layout.room == .shares || child.layout.room == .across
                || (item.isTabbedGroup && shown.count == 1 && !hasOwnSize(child))
            return fills && stretchesDown(child, excludes: excludes, depth: depth + 1)
        }
    }

    /// Whether `item` holds a playlist or library list anchored to its top and bottom: the list takes
    /// what height the item gets, so the item does too.
    private func holdsStretchedList(_ item: AIMPSkinItem) -> Bool {
        heldControls(item, own: item.controls).contains { control in
            switch control.kind {
            case .playlist, .libraryTree, .libraryTable:
                return control.placement.flatMap { AIMPPlacement.anchoring($0.anchors)?.y } == .stretch
            default: return false
            }
        }
    }

    /// Whether an item shows nothing in a row (a column when not `horizontal`): no size along it,
    /// picture or colour of its own, no control shown, and only items like it inside. M5's fallback
    /// title panel (`LayoutContainer13`: 100 px tall at least, its one panel shown only while the full
    /// title is not) takes no room beside the full title in AIMP 5.40.
    func isHollow(_ item: AIMPSkinItem, horizontal: Bool) -> Bool {
        let key = Hollow(item: ObjectIdentifier(item), horizontal: horizontal)
        if let known = hollow[key] { return known }
        // Taken as hollow while it is asked, so an item that holds itself (`laying`) is asked once.
        hollow[key] = true
        let isHollow = !hasOwnSize(item, along: horizontal) && !item.declaresColor
            && !heldControls(item, own: item.controls).contains(where: flow.isShown)
            && heldItems(item).allSatisfy { self.isHollow($0, horizontal: horizontal) }
        hollow[key] = isHollow
        return isHollow
    }

    /// Whether an item declares a size (or a script gave it a minimum) or shows a picture with one.
    func hasOwnSize(_ item: AIMPSkinItem) -> Bool { hasOwnSize(item, along: true) || hasOwnSize(item, along: false) }

    /// Whether an item declares a size across a row (down a column when not `horizontal`), or a
    /// script gave it a minimum there, or it shows a picture with one.
    func hasOwnSize(_ item: AIMPSkinItem, along horizontal: Bool) -> Bool {
        let layout = self.layout(of: item)
        let declared = [layout.size, layout.sizeMinimal].compactMap { $0 }
        return declared.contains { horizontal ? $0.width > 0 : $0.height > 0 } || flow.image(item.texture)?.hasPixels == true
    }

    /// `item`'s layout as a script set its `SizeMinimal`, `SizeMaximal` and `AlignmentMargins`
    /// (`AIMPSkinItem.Layout.scripted`), else as the skin wrote it. A frame lays it out so, and is laid
    /// out again when a script sets one (`AIMPSkinState.layoutMoved`); both measures read it, and a
    /// fixed window takes the least it then adds up to (`AIMPSkinRenderer.scriptedNatural`).
    func layout(of item: AIMPSkinItem) -> AIMPSkinItem.Layout {
        guard let name = item.name, case let set = flow.state.script[name].properties, !set.isEmpty else { return item.layout }
        return item.layout.scripted(set)
    }

    /// Whether `AutoHide` hides `item` in a parent `rect`: the parent is smaller than its
    /// `AutoHideParentSizeThreshold` along the item's axis (across for a side panel, or for a client
    /// of a `row`; down for a bar), or, with none given, too small for the item itself. A client
    /// whose own `Visibility` binding decides it (`decidesOwnVisibility`) is not hidden by its
    /// threshold: AIMP 5.40 shows A4 Negative's compact player (`liPlaybackControl`, threshold 800,
    /// shown while the full one is not) at 460, 751 and 830 px, dragged down across 800 too;
    /// NullPlayer left the deck's player blank below 800. Clients with a threshold and no binding
    /// (Soot's triggers) and bound side panels (Soot's pills dock left and right) keep it.
    func autoHides(_ item: AIMPSkinItem, in rect: CGRect, row: Bool) -> Bool {
        let laid = layout(of: item)
        guard laid.autoHide else { return false }
        let across = laid.room == .across || (laid.room == .shares && row)
        let room = across ? rect.width : rect.height
        // At the threshold a script set (Soot's all-in-one tab column, 500 px), else the skin's.
        if let threshold = laid.autoHideThreshold {
            return !decidesOwnVisibility(item) && Double(room) < threshold
        }
        let size = size(item)
        return (across ? size.width : size.height) > room
    }
}

extension AIMPSkinLayout {
    /// A form (or one item of it) laid out at `bounds`: the tree, whether its root is an item drawn
    /// with its own picture rather than the form itself, and what `AutoHide` hid.
    struct Tree {
        let root: Item
        let rootIsItem: Bool
        let autoHidden: Set<String>

        /// What a frame drawn from the tree offers the pointer and the window, read in the order the
        /// painter draws the controls: an item's rect, then its controls (each's targets, rect, hint
        /// and handlers, then those nested in it), then its items.
        var offers: Offers {
            var offers = Offers()
            offers.read(root, isItem: rootIsItem)
            return offers
        }
    }

    struct Offers {
        /// Topmost last, as drawn.
        var targets: [AIMPSkinTarget] = []
        var hints: [AIMPSkinFrame.Hint] = []
        var namedRects: [String: CGRect] = [:]
        var mouseHandlers: [AIMPSkinFrame.MouseHandlers] = []
        var gauges: [AIMPSkinControl.ID: AIMPSkinGauges.Gauge] = [:]
        var searchFont: AIMPSkinFont?
        /// The visualization displays' rects, as far as they draw (`AIMPSkinMainView+Effects`).
        var visualizations: [CGRect] = []

        fileprivate mutating func read(_ placed: Item, isItem: Bool) {
            if isItem, let name = placed.item.name { namedRects[name] = placed.visible ?? placed.rect }
            // A scroll view takes the wheel under all it holds; what it holds takes clicks only where
            // it is in sight.
            let visible = placed.item.name == nil ? nil : placed.visible
            // A dock site keeps what it holds inside it, as the painter clips it there.
            let clip = visible ?? (placed.item.isDockSite ? placed.rect : nil)
            if let visible, let name = placed.item.name {
                targets.append(AIMPSkinTarget(control: .init(value: Int.min + targets.count), name: name,
                                              kind: .viewScroll(view: name, maxTop: placed.maxTop, thumb: 0), rect: visible))
            }
            let first = targets.count, firstHint = hints.count, firstHandlers = mouseHandlers.count, firstVisualization = visualizations.count
            placed.controls.forEach { read($0) }
            placed.items.forEach { read($0, isItem: true) }
            guard let clip else { return }
            // Within a scroll view inside another, a target keeps the inner one's clip as well; so do
            // the tooltips and pointer handlers of what it holds.
            targets.replaceSubrange(first..., with: Self.clipped(Array(targets[first...]), to: clip))
            hints.replaceSubrange(firstHint..., with: hints[firstHint...].compactMap { hint in
                let shown = hint.rect.intersection(clip)
                return shown.isNull || shown.isEmpty ? nil : AIMPSkinFrame.Hint(rect: shown, text: hint.text, control: hint.control)
            })
            mouseHandlers.replaceSubrange(firstHandlers..., with: Self.clipped(Array(mouseHandlers[firstHandlers...]), to: clip))
            visualizations.replaceSubrange(firstVisualization..., with: visualizations[firstVisualization...].compactMap { rect in
                let shown = rect.intersection(clip)
                return shown.isNull || shown.isEmpty ? nil : shown
            })
        }

        /// `areas` (click targets, mouse handlers) heard only within `clip` too, over any clip each
        /// has; those it hides wholly go. Each keeps its `rect`, for its mask and its `X` and `Y`.
        private static func clipped<Area: AIMPSkinClippedArea>(_ areas: [Area], to clip: CGRect) -> [Area] {
            areas.compactMap { area in
                let shown = (area.visibleRect ?? area.rect).intersection(clip)
                guard !shown.isNull, !shown.isEmpty else { return nil }
                var area = area
                if shown != area.rect { area.visibleRect = shown }
                return area
            }
        }

        private mutating func read(_ placed: Control) {
            let control = placed.control, input = control.input
            // A control held in another takes clicks only where it draws, within what holds it
            // (`place`'s `cut`), as AIMP's child windows do.
            targets += placed.cut.map { Self.clipped(placed.targets, to: $0) } ?? placed.targets
            gauges.merge(placed.gauges) { $1 }
            if case .search(_, let font, _, _, _) = placed.look { searchFont = font }
            if case .visualization = placed.look {
                let shown = placed.cut.map { placed.rect.intersection($0) } ?? placed.rect
                if !shown.isNull, !shown.isEmpty { visualizations.append(shown) }
            }
            if let name = control.name {
                namedRects[name] = placed.rect
                // What a right-click does goes on the control's last target (`ContextMenu`). A control
                // with none (a visualization display whose `ContextMenu` is `prvVisual`'s) takes the
                // right-click as its bare face (`face`), a left press moving the window as before.
                if let index = targets.lastIndex(where: { $0.control == control.id }) {
                    if let click = input.rightClick { targets[index].rightClick = click }
                    if let wheel = input.wheel { targets[index].wheel = wheel }
                } else if let click = input.rightClick, !placed.disabled {
                    var face = AIMPSkinTarget(control: control.id, name: name, kind: .face, rect: placed.rect)
                    face.rightClick = click
                    targets += placed.cut.map { Self.clipped([face], to: $0) } ?? [face]
                }
            }
            // Its tooltip shows only where it draws, within what holds it (`cut`), as its clicks do.
            let shown = placed.cut.map { placed.rect.intersection($0) } ?? placed.rect
            let note = AIMPSkinLayout.unavailableNote
            let hint = placed.unavailable ? placed.hint.map { $0.isEmpty ? note : $0 + " (\(note.lowercased()))" } ?? note : placed.hint
            if let hint, !hint.isEmpty, !shown.isNull, !shown.isEmpty { hints.append(.init(rect: shown, text: hint, control: control.id)) }
            // Its pointer handlers hear the pointer only where it draws too.
            if let name = control.name, input.onMouseEnter != nil || input.onMouseMove != nil || input.onMouseLeave != nil {
                let handlers = AIMPSkinFrame.MouseHandlers(name: name, rect: placed.rect, enter: input.onMouseEnter, move: input.onMouseMove,
                                                           leave: input.onMouseLeave)
                mouseHandlers += placed.cut.map { Self.clipped([handlers], to: $0) } ?? [handlers]
            }
            placed.controls.forEach { read($0) }
        }
    }
}

extension AIMPSkinFrame {
    /// `image`, drawn from `layout` at `scale` pixels per skin pixel, and what it offers.
    init(image: CGImage, layout: AIMPSkinLayout.Tree, scale: CGFloat = 1) {
        let offers = layout.offers
        self.init(image: image, targets: offers.targets, alpha: AIMPAlphaMask(image), hints: offers.hints, namedRects: offers.namedRects,
                  mouseHandlers: offers.mouseHandlers, gauges: offers.gauges, searchFont: offers.searchFont,
                  autoHidden: layout.autoHidden, visualizations: offers.visualizations, scale: scale)
    }
}

/// What a holder's clip cuts down to the part in sight (`AIMPSkinLayout`'s `clipped`).
protocol AIMPSkinClippedArea {
    var rect: CGRect { get }
    var visibleRect: CGRect? { get set }
}

extension AIMPSkinTarget: AIMPSkinClippedArea {}
extension AIMPSkinFrame.MouseHandlers: AIMPSkinClippedArea {}
