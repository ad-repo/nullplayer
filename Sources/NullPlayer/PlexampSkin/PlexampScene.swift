import CoreGraphics
import CYoga
import Foundation

/// The row a repeat's item stands for: a queue's entry by its place in the queue, a line or word of lyrics, or an entry of one
/// of the library's lists.
enum PlexampRowSource {
    case queue(Int)
    case lyric(PlexampLyricEntry)
    case album(list: String, index: Int, id: String)

    /// What a row's parts carry: a line of lyrics without the row's own tap (`PlexampLyricEntry.inside`).
    var inside: PlexampRowSource { if case .lyric(let entry) = self { return .lyric(entry.inside) } else { return self } }
}

/// One node as laid out for a frame: a tree node, the queue entry it stands for inside a repeat,
/// and where it sits, in the skin's points from its top left.
final class PlexampSceneNode {
    let node: PlexampNode
    /// The entry, as `item` reads it, for a node inside a repeat's item.
    let entry: PlexampValue?
    /// What the repeat's item stands for; nil outside a repeat's item.
    let source: PlexampRowSource?
    /// The entry's place in the queue; nil outside a queue repeat's item.
    var queueIndex: Int? { if case .queue(let index) = source { return index } else { return nil } }
    /// The line or word of the lyrics it stands for; nil outside a lyrics repeat's item.
    var lyric: PlexampLyricEntry? { if case .lyric(let entry) = source { return entry } else { return nil } }
    /// A row of a held list that lies outside it, or a node under a screen: drawn, but a press there isn't its.
    /// Two flags, as the list's is set every frame and the screen's once: neither may overwrite the other.
    var outOfList = false, outOfScreen = false
    var isOutOfReach: Bool { outOfList || outOfScreen }
    /// Its control isn't taken now (`PlexampNode.controlState`): a press on it does nothing, and it looks it unless it is an entry's.
    var isDisabled = false
    /// How far the list it holds is scrolled, and how much of it shows, while that isn't all of it (`PlexampRenderer.drawScrollBar`).
    var scrolled: (share: CGFloat, page: CGFloat)?
    /// How far its `stroke`, centred on its edge, paints past its frame.
    var strokeReach: CGFloat = 0
    /// Which entry it stands for, for what is kept of it from frame to frame: nil outside a repeat's item.
    var entryKey: Int? {
        switch source {
        case .queue(let index): return index
        case .lyric(let entry): return entry.key
        // Past any queue's.
        case .album(_, let index, _): return 1 << 40 + index
        case nil: return nil
        }
    }
    /// A text's words as they are sung, with a `sung`, `eachWord` or `glyphs` to show it.
    var sung: [PlexampLyricsMoment.Sung]?
    var children: [PlexampSceneNode] = []
    var frame: CGRect = .zero
    /// A text node's words, set for this frame.
    var text: PlexampTextLayout?
    var textStyle = PlexampTextStyle()
    var textWords = ""
    /// The names in them that open a page; none in a repeat's item, whose words aren't the playing track's.
    var links: [PlexampTextLink] = []
    /// The words between credited artists, in UTF-16.
    var joins: [Range<Int>] = []
    /// Where each of `links` was drawn this frame (`PlexampRenderer.drawText`), for the pointer to hit: empty until it is drawn.
    var drawnLinks: [(link: Int, rect: CGRect)] = []
    var textColor: UInt32 = 0xFFFF_FFFF
    var yoga: YGNodeRef?
    /// A `contain` node's children are laid out again inside the box it fits (`skins.md` § `contain`), and a held list of
    /// lyrics's (`holdsLyrics`) as tall as they are.
    fileprivate var innerRoot: YGNodeRef?
    /// How the node was moved as it was drawn (`PlexampRenderer.applyTransform`), or would have been (`placeUndrawn`).
    var drawnMove: PlexampDrawnMove?

    /// `source`: the row it is of; a queue's, read from `entry`, unless given.
    init(node: PlexampNode, entry: PlexampValue?, source: PlexampRowSource? = nil) {
        self.node = node
        self.entry = entry
        self.source = source ?? entry.map { .queue(PlexampBuiltins.member($0, "queueIndex").whole) }
    }

    var type: String { node.type }

    /// Whether this node or anything in it reads what is drawn under it (`backdropBlur`), found once: the
    /// tree is built whole before anything draws it.
    private(set) lazy var readsBackdrop: Bool = node.properties["backdropBlur"] != nil
        || node.blocks.values.contains { $0["backdropBlur"] != nil } || children.contains { $0.readsBackdrop }
}

/// A node's `translateX`/`translateY`, `rotate` (turns) and `scale` as drawn, about its centre.
struct PlexampDrawnMove {
    var by: CGPoint
    var turns: CGFloat
    var scale: CGFloat

    /// From where layout put a node of `frame` to where it was drawn: a press follows a `rotate` only when `turned`.
    func transform(about frame: CGRect, turned: Bool) -> CGAffineTransform {
        CGAffineTransform(translationX: frame.midX + by.x, y: frame.midY + by.y)
            .rotated(by: turned ? turns * 2 * .pi : 0).scaledBy(x: scale, y: scale)
            .translatedBy(x: -frame.midX, y: -frame.midY)
    }
}

/// The Yoga config a frame's trees are made with, one per pixel ratio. Every scene that holds its nodes keeps it alive.
final class PlexampYogaConfig {
    let ref: YGConfigRef

    init(pixelRatio: Double) {
        ref = YGConfigNew()
        YGConfigSetPointScaleFactor(ref, Float(pixelRatio))
    }

    deinit { YGConfigFree(ref) }
}

/// A frame's tree: built from a skin's tree for its window, every runtime `when` decided, each repeat
/// given its entries, each text set, then laid out by Yoga.
final class PlexampScene {
    let skin: PlexampSkin
    let root: PlexampSceneNode
    /// The skin's own size, in its points.
    let size: CGSize
    /// The padding at the foot of the tree, in its points: where a list running to the column's foot stops.
    var footPadding: CGFloat { root.yoga.map { CGFloat(YGNodeLayoutGetPadding($0, YGEdgeBottom)) } ?? 0 }
    /// The lists of lyrics that hold the line being sung in its place (`PlexampSkinStage.holdLyrics`).
    private(set) var lyricLists: [PlexampSceneNode] = []
    /// The library's lists the listener scrolls (`PlexampSkinStage.placeLibraryRows`), and every one something showing reads.
    private(set) var libraryLists: [PlexampSceneNode] = []
    private(set) var listsRead: Set<String> = []
    /// The nodes that scroll a list whose entries the skin places, and the tracks of scroll bars.
    private(set) var shelves: [PlexampSceneNode] = []
    private(set) var scrollBars: [PlexampSceneNode] = []
    /// From the first to the last entry drawn of each list: whose covers are wanted.
    private(set) var libraryRows: [String: Range<Int>] = [:]
    private let listViews: [String: PlexampListView]
    private var yogaNodes: [YGNodeRef] = []
    private let yogaConfig: PlexampYogaConfig

    /// The queue entry whose row the pointer is over (`item.hovered`).
    private let hoveredEntry: Int?
    /// Only the root and its layers that cover it are built (the backdrop drawn behind the queue's column): nothing
    /// else would be drawn, and nothing else moves them.
    private let backdropOnly: Bool

    /// `topInset`: the band at the window's top a `safe` node keeps clear of, in the tree's points (on the
    /// desktop the traffic lights'); `padsTop` pads the whole tree clear of it (the queue's column).
    /// `isOnOwnFace`: the column is a shape's face, so its side margins are alike: beside the player most skins leave out the left one.
    init(skin: PlexampSkin, tree: PlexampNode, size: CGSize, content: PlexampSkinContent, pixelRatio: Double,
         hoveredEntry: Int? = nil, topInset: CGFloat = 0, padsTop: Bool = false, isOnOwnFace: Bool = false, backdropOnly: Bool = false,
         listViews: [String: PlexampListView] = [:], yogaConfig: PlexampYogaConfig? = nil) {
        self.skin = skin
        self.size = size
        self.hoveredEntry = hoveredEntry
        self.backdropOnly = backdropOnly
        self.listViews = listViews
        self.yogaConfig = yogaConfig ?? PlexampYogaConfig(pixelRatio: pixelRatio)
        root = PlexampSceneNode(node: tree, entry: nil)
        noteListReads(tree, entry: nil)   // the rest are noted as their parents are built
        build(root, content: content)
        holdPresses(content)
        if let y = root.yoga {
            YGNodeStyleSetWidth(y, Float(size.width))
            // A `below` tree is as tall as it lays out (`height` nan); the player is the window's height.
            if size.height.isFinite { YGNodeStyleSetHeight(y, Float(size.height)) }
            if padsTop, topInset > 0 { Self.addPadding(y, topInset) }
            layout(y, origin: .zero, scene: root)
            if isOnOwnFace {
                let side = max(YGNodeLayoutGetPadding(y, YGEdgeLeft), YGNodeLayoutGetPadding(y, YGEdgeRight))
                for edge in [YGEdgeLeft, YGEdgeRight] { YGNodeStyleSetPadding(y, edge, side) }
                layout(y, origin: .zero, scene: root)
            }
            if !padsTop, topInset > 0, Self.clearTopInset(root, inset: topInset) { layout(y, origin: .zero, scene: root) }
            // `step` and `baselineGrid` move texts by margins worked out from this layout; one more lays them out.
            if PlexampBaselines.adjust(root) {
                layout(y, origin: .zero, scene: root)
                if PlexampBaselines.adjust(root, settling: true) { layout(y, origin: .zero, scene: root) }
            }
        }
    }

    private static func addPadding(_ y: YGNodeRef, _ amount: CGFloat) {
        YGNodeStyleSetPadding(y, YGEdgeTop, top(y, YGNodeStyleGetPadding) + Float(amount))
    }

    /// A node's own points at its top, said of that edge, of both (`paddingVertical`) or of all.
    static func top(_ y: YGNodeRef, _ edge: (YGNodeRef, YGEdge) -> YGValue) -> Float {
        for e in [YGEdgeTop, YGEdgeVertical, YGEdgeAll] {
            let value = edge(y, e)
            if value.unit != YGUnitUndefined { return value.unit == YGUnitPoint ? value.value : 0 }
        }
        return 0
    }

    /// `safe` (skins.md § *Every node*) pads the outermost safe node clear of the top band as far as it reaches
    /// into it, and a `spill: top` node inside one reaches back up over that padding. On the desktop the band
    /// is the traffic lights' (28 window points, measured with a probe skin); the side and bottom insets are 0.
    private static func clearTopInset(_ root: PlexampSceneNode, inset: CGFloat) -> Bool {
        var changed = false
        func visit(_ n: PlexampSceneNode, padded: CGFloat) {
            var padded = padded
            if padded == 0, let y = n.yoga, safeAtTop(n.node.properties["safe"]) {
                let overlap = max(0, inset - n.frame.minY)
                if overlap > 0 { addPadding(y, overlap); padded = overlap; changed = true }
            } else if padded > 0, n.node.properties["spill"] as? String == "top", let y = n.yoga {
                YGNodeStyleSetMargin(y, YGEdgeTop, top(y, YGNodeStyleGetMargin) - Float(padded))
                changed = true
                padded = -1   // what is inside it spills with it
            }
            n.children.forEach { visit($0, padded: padded) }
        }
        visit(root, padded: 0)
        return changed
    }

    /// `"safe": true` is none of its values, and pads nothing: Plexamp centres GBA SP's device in the whole window.
    private static func safeAtTop(_ v: Any?) -> Bool { v as? String == "both" || v as? String == "top" }

    /// How tall the tree laid out: the window's height for the player, its rows' for a `below` tree.
    var contentHeight: CGFloat { root.frame.height }

    deinit {
        for n in yogaNodes { YGNodeFree(n) }
    }

    private func newYoga(_ scene: PlexampSceneNode) -> YGNodeRef {
        let y = YGNodeNewWithConfig(yogaConfig.ref)!
        yogaNodes.append(y)
        YGNodeSetContext(y, Unmanaged.passUnretained(scene).toOpaque())
        return y
    }

    // MARK: - Building

    /// Whether a node shows: its runtime `when`s all hold for its entry.
    func shows(_ node: PlexampNode, entry: PlexampValue?) -> Bool {
        // A key the player has nothing for leaves the layout (skins.md § *Transport controls*): its `…Control` is 2.
        if node.properties["keepPlace"] as? Bool != true, node.controlState(skin.machine, inEntry: entry != nil) == 2 { return false }
        guard !node.when.isEmpty else { return true }
        let machine = skin.machine
        if let entry { machine.externals["item"] = entry }
        return node.when.allSatisfy { node.condition($0, machine: machine) }
    }

    /// Whether a node is there: one of a screen only from when that is asked for until it has left.
    private func isOnScreen(_ node: PlexampNode, _ content: PlexampSkinContent) -> Bool {
        guard let name = node.properties["screen"] as? String else { return true }
        return content.screens[name].map { $0.isUp || $0.shown > 0 } ?? false
    }

    /// Leaves only the screen that is up within a press's reach, and none of one that is leaving.
    private func holdPresses(_ content: PlexampSkinContent) {
        guard !skin.screens.isEmpty else { return }
        let up = content.screens.first { $0.value.isUp }?.key
        func walk(_ n: PlexampSceneNode, _ on: String?) {
            let on = n.node.properties["screen"] as? String ?? on
            if on != up { n.outOfScreen = true }
            n.children.forEach { walk($0, on) }
        }
        walk(root, nil)
    }

    private func build(_ scene: PlexampSceneNode, content: PlexampSkinContent) {
        let y = newYoga(scene)
        scene.yoga = y
        let machine = skin.machine
        PlexampYogaStyle.apply(scene.node.style, to: y,
                               pictureAspect: PlexampYogaStyle.pictureAspect(for: scene.node, machine: machine))
        if let entry = scene.entry { machine.externals["item"] = entry }
        scene.isDisabled = scene.node.controlState(machine, inEntry: scene.entry != nil) > 0
        // Its children's `when`s and text read `disabled` as the renderer will draw it; the siblings after it read their own.
        let outerDisabled = machine.inputs["disabled"]
        defer { machine.inputs["disabled"] = outerDisabled }
        if scene.isDisabled, scene.entryKey == nil { machine.inputs["disabled"] = .bool(true) }
        if scene.type != "path", PlexampRenderer.sets(scene.node, "stroke") { scene.strokeReach = scene.node.strokeHalfWidth(machine: machine) }
        if scene.node.shelf != nil { shelves.append(scene) }
        if scene.node.scrollBarList != nil { scrollBars.append(scene) }

        if scene.type == "text" {
            setText(scene, content: content)
            YGNodeSetMeasureFunc(y) { node, width, widthMode, _, _ in
                guard let node, let context = YGNodeGetContext(node) else { return YGSize(width: 0, height: 0) }
                let scene = Unmanaged<PlexampSceneNode>.fromOpaque(context).takeUnretainedValue()
                return scene.measure(width: widthMode == YGMeasureModeUndefined ? nil : CGFloat(width))
            }
            return
        }
        func sizeUnlessStyled(_ width: Double, _ height: Double) {
            if [YGUnitUndefined, YGUnitAuto].contains(YGNodeStyleGetWidth(y).unit) { YGNodeStyleSetWidth(y, Float(width)) }
            if [YGUnitUndefined, YGUnitAuto].contains(YGNodeStyleGetHeight(y).unit) { YGNodeStyleSetHeight(y, Float(height)) }
        }
        if scene.type == "rating" || scene.type == "spinner" {
            let s = scene.node.number("size", machine: machine) ?? (scene.type == "rating" ? 9 : 22)
            let g = scene.node.number("gap", machine: machine) ?? 2
            sizeUnlessStyled(scene.type == "rating" ? s * 5 + g * 4 : s, s)
        } else if scene.type == "button", scene.node.children.isEmpty, ["shuffle", "repeat"].contains(scene.node.properties["action"] as? String) {
            // The two keys Plexamp draws itself are a fingertip across, whatever their icon's `size` (measured in 5.1.0-beta.6).
            sizeUnlessStyled(44, 44)
        }

        var kids: [PlexampSceneNode] = []
        if scene.type == "repeat", let item = scene.node.item {
            // The item's own reads come before any entry is shown, which a `when` of its may wait on.
            noteListReads(item, entry: nil)
            if scene.node.listsLyrics {
                for (entry, lyric) in lyricEntries(scene.node, content: content) where shows(item, entry: entry) {
                    kids.append(PlexampSceneNode(node: item, entry: entry, source: .lyric(lyric)))
                }
                if scene.node.holdsLyrics { lyricLists.append(scene) }
            } else if let name = scene.node.libraryList {
                for (entry, index, id) in libraryEntries(scene.node, name, content: content) where shows(item, entry: entry) {
                    kids.append(PlexampSceneNode(node: item, entry: entry, source: .album(list: name, index: index, id: id)))
                }
                if scene.node.browsesLibrary { libraryLists.append(scene) }
            } else {
                for entry in entries(scene.node, content: content) where shows(item, entry: entry) {
                    kids.append(PlexampSceneNode(node: item, entry: entry))
                }
            }
        } else {
            for child in scene.node.children where isOnScreen(child, content) { noteListReads(child, entry: scene.entry) }
            for child in scene.node.children where isOnScreen(child, content) && (!backdropOnly || scene !== root || PlexampRenderer.coversParent(child)) && shows(child, entry: scene.entry) {
                kids.append(PlexampSceneNode(node: child, entry: scene.entry, source: scene.source?.inside))
            }
        }
        scene.children = kids
        let parent: YGNodeRef
        if scene.node.properties["contain"] as? Bool == true || scene.node.holdsRows {
            let inner = newYoga(scene)
            PlexampYogaStyle.apply(scene.node.style, to: inner, inner: true)
            scene.innerRoot = inner
            parent = inner
        } else {
            parent = y
        }
        for (i, kid) in kids.enumerated() {
            build(kid, content: content)
            guard let k = kid.yoga else { continue }
            // A `contain` box its style and this parent already size both ways fills that space, and its
            // contents take the largest box of its shape inside it (`contained`): its aspect ratio must not
            // size the box itself, or it is pinned to the start (Scope's screen, measured against the oracle).
            // One sized on one axis only (Cassette's deck, `width: 100%`) keeps it, for its other size.
            if kid.node.properties["contain"] as? Bool == true, Self.sizedBothWays(kid.node.style, in: scene.node.style) {
                YGNodeStyleSetAspectRatio(k, .nan)
            }
            YGNodeInsertChild(parent, k, UInt32(i))
        }
    }

    /// Whether a box's size is fixed on both axes without its aspect ratio: by `width`/`height`, `flex`
    /// along its parent's direction, or stretching across it (`alignSelf`, else the parent's `alignItems`).
    static func sizedBothWays(_ style: [String: Any], in parent: [String: Any]) -> Bool {
        func set(_ key: String) -> Bool { style[key].map { ($0 as? String) != "auto" } ?? false }
        let row = (parent["flexDirection"] as? String)?.hasPrefix("row") == true
        let flexes = ((style["flex"] ?? style["flexGrow"]) as? NSNumber).map { $0.doubleValue > 0 } ?? false
        let own = style["alignSelf"] as? String
        let align = (own == nil || own == "auto" ? parent["alignItems"] as? String : own) ?? "stretch"
        let stretches = align == "stretch"
        let wide = set("width") || (row ? flexes : stretches)
        let tall = set("height") || (row ? stretches : flexes)
        return wide && tall
    }

    private func setText(_ scene: PlexampSceneNode, content: PlexampSkinContent) {
        let node = scene.node, machine = skin.machine
        var style = PlexampTextStyle()
        if let f = node.properties["font"] as? String { style.font = skin.fontKey(f) }
        style.size = node.number("size", machine: machine) ?? style.size
        if let w = node.properties["weight"] { style.weight = Int(("\(w)" as NSString).intValue) }
        style.lineHeight = node.number("lineHeight", machine: machine)
        style.tracking = node.number("tracking", machine: machine) ?? 0
        style.align = (node.properties["align"] as? String) ?? "left"
        style.lines = node.lineLimit(machine: machine)
        style.textCase = node.properties["case"] as? String
        style.minSize = node.number("minSize", machine: machine)
        style.wrapsEvenly = node.properties["wrap"] as? String == "even"
        style.fallback = node.properties["fallback"] as? String
        scene.textStyle = style
        scene.drawnLinks = []
        // Plexamp drops the spaces at both ends, as an empty field leaves them (`scripts/probes/spaces.json`).
        func filled(_ content: PlexampSkinContent) -> String {
            node.renderText(content: content, entry: scene.entry, machine: machine, words: skin.words).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let words: String
        if node.hasLinks, scene.entry == nil {
            var marked = content
            marked.fields = PlexampTextLink.marking(content.fields, playingFrom: content.playingFromOpens, credits: content.credits)
            // In the case it is shown in, which the links' places are counted in.
            (words, scene.links, scene.joins) = PlexampTextLink.split(PlexampText.shown(filled(marked), style))
        } else {
            words = filled(content)
        }
        let color = node.color("color", machine: machine) ?? 0xFFFF_FFFF
        scene.textWords = words
        scene.textColor = color
        scene.text = nil
        scene.sung = sung(scene, content: content)
    }

    /// The entries a repeat draws (`skins.md` § `repeat`: `from`, `count`, `order`).
    private func entries(_ node: PlexampNode, content: PlexampSkinContent) -> [PlexampValue] {
        guard (node.properties["of"] as? String ?? "queue") == "queue" else { return [] }
        let machine = skin.machine
        // Only the loaded entries can be drawn.
        let indices = Self.places(node, current: content.current ?? 0, within: content.positions, machine: machine)
        return indices.enumerated().map { drawn, index in
            let entry = content.record(index, drawnAt: drawn, count: indices.count, plays: skin.readsPlays)
            return index == hoveredEntry ? PlexampBuiltins.setMember(entry, "hovered", .bool(true)) : entry
        }
    }

    /// The places of a list `node` draws, in order, as its `from`, `count` and `order` have it round the `current` one.
    /// `from`: where it begins when it doesn't say; by default with the one after the current.
    static func places(_ node: PlexampNode, current: Int, from: Int? = nil, within all: Range<Int>, machine: PlexampMachine) -> [Int] {
        var start = from ?? current + 1, end = all.upperBound
        switch node.properties["from"] {
        case "current" as String: start = current
        case "start" as String: start = 0
        case "previous" as String: start = 0; end = current
        case let n as NSNumber: start = current + n.intValue
        case let s as String where s.hasPrefix("="):
            start = current + (node.value("from", machine: machine)?.whole ?? 0)
        default: break
        }
        start = max(start, all.lowerBound)
        var indices = Array(start..<max(start, min(end, all.upperBound)))
        if node.properties["from"] as? String == "previous" { indices.reverse() }
        if let count = node.number("count", machine: machine) { indices = Array(indices.prefix(max(0, PlexampValue.whole(count)))) }
        if node.properties["order"] as? String == "reversed" { indices.reverse() }
        return indices
    }

    /// The entries of a library's list a repeat draws: those in view of one that is scrolled, else as a queue's, from its first
    /// unless it says.
    private func libraryEntries(_ node: PlexampNode, _ name: String, content: PlexampSkinContent) -> [(PlexampValue, Int, String)] {
        guard let list = content.lists[name] else { return [] }
        let all = list.entries.indices
        let shelf = node.browsesLibrary ? nil : listViews[name].flatMap { $0.shelf == nil ? nil : $0 }
        let shown: [Int]
        if node.browsesLibrary {
            shown = Array((listViews[name] ?? PlexampListView()).asRows.rows(of: all.count))
        } else if let shelf, node.properties["from"] == nil {
            // Round where the shelf has got to, `count` of them or what of those there are; a hundred without, which fills any window.
            let count = max(0, node.number("count", machine: skin.machine).map { PlexampValue.whole($0) } ?? 100)
            let first = Int(shelf.at.rounded()) - count / 2
            let window = (first..<first + count).clamped(to: all)
            shown = node.properties["order"] as? String == "reversed" ? Array(window.reversed()) : Array(window)
        } else {
            shown = Self.places(node, current: max(0, list.current), from: 0, within: all, machine: skin.machine)
        }
        if let first = shown.min(), let last = shown.max() {
            let held = libraryRows[name] ?? first..<last + 1
            libraryRows[name] = min(held.lowerBound, first)..<max(held.upperBound, last + 1)
        }
        return shown.enumerated().map { drawn, i in (list.record(i, drawnAt: drawn, count: shown.count, plays: skin.readsPlays, at: shelf.map { Double(i) - Double($0.at) }), i, list.entries[i].id) }
    }

    /// Notes the lists a node reads: one that shows, or that waits for its own list alone (language.md § *When it loads*).
    private func noteListReads(_ node: PlexampNode, entry: PlexampValue?) {
        let names = skin.listsRead(in: node.listText)
        guard !names.isSubset(of: listsRead) else { return }
        let machine = skin.machine
        if let entry { machine.externals["item"] = entry }
        if node.when.allSatisfy({ !skin.listsRead(in: $0).isEmpty || node.condition($0, machine: machine) }) { listsRead.formUnion(names) }
    }

    // MARK: - Layout

    private func layout(_ y: YGNodeRef, origin: CGPoint, scene: PlexampSceneNode) {
        YGNodeCalculateLayout(y, Float(size.width), size.height.isFinite ? Float(size.height) : .nan, YGDirectionLTR)
        place(scene, origin: origin)
    }

    private func place(_ scene: PlexampSceneNode, origin: CGPoint) {
        guard let y = scene.yoga else { return }
        let frame = CGRect(x: origin.x + CGFloat(YGNodeLayoutGetLeft(y)), y: origin.y + CGFloat(YGNodeLayoutGetTop(y)),
                           width: CGFloat(YGNodeLayoutGetWidth(y)), height: CGFloat(YGNodeLayoutGetHeight(y)))
        scene.frame = frame
        if let inner = scene.innerRoot, scene.node.holdsRows {
            if scene.node.browsesAcross {
                YGNodeStyleSetHeight(inner, Float(frame.height))
                YGNodeCalculateLayout(inner, .nan, Float(frame.height), YGDirectionLTR)
            } else {
                YGNodeStyleSetWidth(inner, Float(frame.width))
                YGNodeCalculateLayout(inner, Float(frame.width), .nan, YGDirectionLTR)
            }
            for kid in scene.children { place(kid, origin: frame.origin) }
            return
        }
        if let inner = scene.innerRoot {
            let fitted = PlexampYogaStyle.contained(frame, style: scene.node.style, properties: scene.node.properties,
                                                    pictureAspect: PlexampYogaStyle.pictureAspect(for: scene.node, machine: skin.machine))
            scene.frame = fitted
            YGNodeStyleSetWidth(inner, Float(fitted.width))
            YGNodeStyleSetHeight(inner, Float(fitted.height))
            YGNodeCalculateLayout(inner, Float(fitted.width), Float(fitted.height), YGDirectionLTR)
            for kid in scene.children { place(kid, origin: fitted.origin) }
            return
        }
        for kid in scene.children { place(kid, origin: frame.origin) }
    }

    /// Puts `whole`'s backdrop, laid out for the whole window, in this one's place, `offset` from where it lies there: beside its
    /// queue Plexamp draws the player's ground and each layer that covers it the window's size, each still in its turn among
    /// the player's own nodes (Apollonian's rings are centred in the window, Phosphor's scanlines lie over the keys).
    /// `whole` must be built with this scene's `yogaConfig`: its nodes move here, and this scene keeps the config they need.
    func takeBackdrop(of whole: PlexampScene, at offset: CGPoint) {
        let layers = Dictionary(whole.root.children.filter(PlexampRenderer.isBackdropLayer).map { (ObjectIdentifier($0.node), $0) }) { first, _ in first }
        func move(_ n: PlexampSceneNode) {
            n.frame = n.frame.offsetBy(dx: offset.x, dy: offset.y)
            n.children.forEach(move)
        }
        layers.values.forEach(move)
        root.children = root.children.map { layers[ObjectIdentifier($0.node)] ?? $0 }
        root.frame = CGRect(origin: offset, size: whole.size)
        yogaNodes += whole.yogaNodes
        whole.yogaNodes = []
    }

    /// Every scene node, painter's order.
    func visit(_ body: (PlexampSceneNode) -> Void) {
        func walk(_ n: PlexampSceneNode) {
            body(n)
            n.children.forEach(walk)
        }
        walk(root)
    }
}

extension PlexampSceneNode {
    /// Its words as they were measured, or set now in a box whose size asked for no measuring.
    var textLayout: PlexampTextLayout { text ?? set(in: frame.width) }

    /// A text that slides is set whole, however narrow its box: what runs past the box is what there is to slide.
    private func set(in width: CGFloat?) -> PlexampTextLayout {
        PlexampText.layout(textWords, textStyle, maxWidth: node.scrolls ? nil : width)
    }

    fileprivate func measure(width: CGFloat?) -> YGSize {
        let layout = set(in: width)
        text = layout
        return YGSize(width: Float(width.map { min(layout.size.width, $0) } ?? layout.size.width), height: Float(layout.size.height))
    }
}
