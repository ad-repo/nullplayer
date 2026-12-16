import CoreGraphics
import Foundation

/// How AIMP docks an item's children by their `Alignment` (`reference/layout.md` § Items), as pure
/// functions of the item tree: which children take part, the room they add up to, the order each
/// edge takes them in, and how clients share what is left. `AIMPSkinLayout` lays a frame out and
/// measures an item's least size by them, the renderer a form's natural size, and AIMP 3.0's
/// translator its items; each says only how it sizes a child and which of a tabbed group's pages count.
/// (Dock *sites*, items that hold a whole form, are `AIMPSkinDockSites`.)
enum AIMPSkinAlignment {
    /// Whether an item shows before anything has run: saved shown, or a tabbed group's page, which
    /// shows while it is the active one whatever it was saved as.
    static func startsShown(_ element: AIMPSkinElement, in index: AIMPSkinIndex) -> Bool {
        element.savedShown || element.name.map { index.tabOf[$0] != nil } == true
    }

    /// Which of a tabbed group's pages take part.
    enum Pages {
        /// Every shown one, as alternatives: the group is as big as its biggest page.
        case every
        /// Every shown one, else its first: a group none of whose pages counts still measures one.
        case everyElseFirst
        /// The one at the place among its tabs (`AIMPSkinIndex.tabOf`) a group, by name, shows; a
        /// group with no name shows every shown page.
        case active((String) -> Int)
    }

    /// The children of `node`, from `items`, that take part: those `isShown` passes, of a tabbed
    /// group only the `pages` asked for.
    static func participants(_ items: [AIMPSkinItem], of item: AIMPSkinItem, pages: Pages, index: AIMPSkinIndex,
                             isShown: (AIMPSkinItem) -> Bool) -> [AIMPSkinItem] {
        let shown = items.filter(isShown)
        guard item.isTabbedGroup else { return shown }
        switch pages {
        case .every: return shown
        case .everyElseFirst: return shown.isEmpty ? Array(items.prefix(1)) : shown
        case .active(let page):
            guard let group = item.name else { return shown }
            let active = page(group)
            return shown.filter { $0.name.flatMap { index.tabOf[$0]?.index } == active }
        }
    }

    /// How several clients fill their item: side by side along its row (down it), or each the whole
    /// of it, as a tabbed group's pages (and AIMP 3.0's clients) do.
    enum Clients {
        /// `gap`: the room a split view's splitter takes between each two clients.
        case share(row: Bool, gap: CGFloat)
        case overlap
    }

    /// The room `children` take docked in one item: top and bottom bars, and items with no
    /// `Alignment`, stack; left and right panels sit in a row beside the clients.
    static func aggregate(_ children: [(dock: AIMPSkinDock?, size: CGSize)], clients: Clients) -> CGSize {
        var stacked = CGSize.zero, sides = CGSize.zero, client = CGSize.zero
        let clientCount = children.filter { $0.dock == .client }.count
        let sharing = clientCount > 1
        for (dock, s) in children {
            switch dock {
            case .left?, .right?:
                sides = CGSize(width: sides.width + s.width, height: max(sides.height, s.height))
            case .client?:
                switch clients {
                case .share(row: true, _) where sharing: client = CGSize(width: client.width + s.width, height: max(client.height, s.height))
                case .share(row: false, _) where sharing: client = CGSize(width: max(client.width, s.width), height: client.height + s.height)
                default: client = CGSize(width: max(client.width, s.width), height: max(client.height, s.height))
                }
            default:
                stacked = CGSize(width: max(stacked.width, s.width), height: stacked.height + s.height)
            }
        }
        // The splitters between the sharing clients, added once the clients are measured.
        if sharing, case .share(let row, let gap) = clients {
            let gaps = gap * CGFloat(clientCount - 1)
            if row { client.width += gaps } else { client.height += gaps }
        }
        return CGSize(width: max(stacked.width, sides.width + client.width), height: stacked.height + max(sides.height, client.height))
    }

    /// The most room `children` docked in one item let it take, each at most `size` (a side
    /// `.infinity`: unbounded), as `aggregate` adds up the least: top and bottom bars and items with
    /// no `Alignment` each span the item, so its width is the narrowest of theirs, and stack; side
    /// panels and clients share one row, its width theirs added, its height the lowest of theirs, as
    /// each fills the row's height. Room nothing docked fills does not grow the item: Flo 4K's Mode 2
    /// page holds one 272x100 picture with no `Alignment`, at most 272x100. A `laNone` item lies over
    /// the room and bounds nothing; an item with none other is unbounded.
    static func most(_ children: [(dock: AIMPSkinDock?, size: CGSize)], row: Bool) -> CGSize {
        let unbounded = CGFloat.infinity
        var stacked: CGSize?, sides: CGSize?, client: CGSize?
        let sharing = children.filter { $0.dock == .client }.count > 1
        for (dock, s) in children {
            switch dock {
            case .left?, .right?:
                sides = sides.map { CGSize(width: $0.width + s.width, height: min($0.height, s.height)) } ?? s
            case .client?:
                guard let shared = client, sharing else { client = s; continue }
                client = row ? CGSize(width: shared.width + s.width, height: min(shared.height, s.height))
                    : CGSize(width: min(shared.width, s.width), height: shared.height + s.height)
            case .none?:
                continue
            default:
                stacked = stacked.map { CGSize(width: min($0.width, s.width), height: $0.height + s.height) } ?? s
            }
        }
        let middle: CGSize? = sides == nil && client == nil ? nil
            : CGSize(width: (sides?.width ?? 0) + (client?.width ?? 0), height: min(sides?.height ?? unbounded, client?.height ?? unbounded))
        switch (stacked, middle) {
        case let (stacked?, middle?):
            return CGSize(width: min(stacked.width, middle.width), height: stacked.height + middle.height)
        case let (one?, nil), let (nil, one?):
            return one
        case (nil, nil):
            return CGSize(width: unbounded, height: unbounded)
        }
    }

    /// The room `children` take docked in `item`, each `sizeOf` big: a tabbed group's pages are
    /// alternatives, any other item's clients share it along its `LayoutDirection`.
    static func aggregate(_ item: AIMPSkinItem, children: [AIMPSkinItem], gap: CGFloat, sizeOf: (AIMPSkinItem) -> CGSize) -> CGSize {
        let tabbed = item.isTabbedGroup
        return aggregate(children.map { (tabbed ? .client : $0.layout.dock, sizeOf($0)) },
                         clients: tabbed ? .overlap : .share(row: item.layout.isRow, gap: gap))
    }

    /// What `item` holds: `children` docked in it, each in its slot (`sizeOf` it, its
    /// `AlignmentMargins` around), as `AIMPSkinLayout.layout` places them. The one measure of an
    /// item's content, whichever size is asked (`AIMPSkinLayout.Measure`).
    /// `layoutOf` gives a child's margins as a script set them (`AIMPSkinLayout.layout(of:)`).
    static func content(_ item: AIMPSkinItem, children: [AIMPSkinItem], gap: CGFloat,
                        layoutOf: (AIMPSkinItem) -> AIMPSkinItem.Layout = { $0.layout },
                        sizeOf: (AIMPSkinItem) -> CGSize) -> CGSize {
        aggregate(item, children: children, gap: gap) { layoutOf($0).slot(sizeOf($0)) }
    }

    /// The order AIMP 5.40 docks `items` in: top bars and items with no `Alignment` (one queue), then
    /// bottom bars, then left and right panels, whatever the document order or `AlignmentLevel`, so
    /// top and bottom bars span the item and the panels stand between them (BLACK ONIX's title row,
    /// no `Alignment`, first in its screen, over the two side panels: ad-repo/nullplayer#896). Each
    /// by `AlignmentLevel`, level 0 first, so against its edge (Denon Classic Style's amplifier under
    /// its equalizer under its deck; a playlist's tool bar under its captions), then in document
    /// order. Tops before bottoms and left with right in one queue are unmeasured: they tell only
    /// where bars overflow. Clients and `laNone` items, laid in what is left, come last.
    static func dockOrder(_ items: [AIMPSkinItem.Layout]) -> [Int] {
        func phase(_ dock: AIMPSkinDock?) -> Int {
            switch dock {
            case .top?, nil: return 0
            case .bottom?: return 1
            case .left?, .right?: return 2
            case .client?, .none?: return 3
            }
        }
        func key(_ i: Int) -> (Int, Int, Int) { (phase(items[i].dock), items[i].level, i) }
        return items.indices.sorted { key($0) < key($1) }
    }

    /// Several `laClient` items share `rect`, side by side (one above another when `vertical`), in
    /// `AlignmentLevel` order. Each takes its `Size`, else the larger of its `SizeMinimal` and
    /// `minimums` (what it holds needs) along the axis, with its `AlignmentMargins`; those whose
    /// `SizeMaximal` lets them grow split what is left evenly, a capped one's surplus going to the
    /// rest (Office 2016's ribbon groups, Play Music AIO's header areas). The slots, in `items` order.
    static func share(_ rect: CGRect, among items: [AIMPSkinItem.Layout], vertical: Bool, minimums: [CGFloat]? = nil,
                      gap: CGFloat) -> [CGRect] {
        let gaps = gap * CGFloat(max(0, items.count - 1))
        func extent(_ size: CGSize?) -> CGFloat? { AIMPSkinItem.Layout.extent(size, vertical: vertical) }
        func margins(_ item: AIMPSkinItem.Layout) -> CGFloat {
            item.margins.map { CGFloat(vertical ? $0.top + $0.bottom : $0.left + $0.right) } ?? 0
        }
        var lengths = items.indices.map { i in
            max(extent(items[i].size) ?? extent(items[i].sizeMinimal) ?? 0, minimums?[i] ?? 0) + margins(items[i])
        }
        let caps = items.map { item in extent(item.size).map { $0 + margins(item) } ?? extent(item.sizeMaximal).map { $0 + margins(item) } }
        func grows(_ i: Int) -> Bool { caps[i].map { cap in lengths[i] < cap } ?? true }
        var growing = items.indices.filter(grows)
        var left = (vertical ? rect.height : rect.width) - gaps - lengths.reduce(0, +)
        while left > 0.5, !growing.isEmpty {
            let each = left / CGFloat(growing.count)
            left = 0
            for i in growing {
                let grown = min(lengths[i] + each, caps[i] ?? .infinity)
                left += lengths[i] + each - grown
                lengths[i] = grown
            }
            growing = growing.filter(grows)
        }
        let levels = items.map(\.level)
        let order = items.indices.sorted { (levels[$0], $0) < (levels[$1], $1) }
        var slots = [CGRect](repeating: .zero, count: items.count)
        var start = vertical ? rect.minY : rect.minX
        for i in order {
            slots[i] = vertical ? CGRect(x: rect.minX, y: start, width: rect.width, height: lengths[i])
                : CGRect(x: start, y: rect.minY, width: lengths[i], height: rect.height)
            start += lengths[i] + gap
        }
        return slots
    }
}
