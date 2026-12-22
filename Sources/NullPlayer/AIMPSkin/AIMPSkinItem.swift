import CoreGraphics
import Foundation

/// What items and controls share as the layout shows or hides them: a name scripts and bindings
/// find them by, their `Visibility` bindings, and whether the editor saved them shown.
protocol AIMPSkinElement: AnyObject {
    /// The node's `name`, as the skin wrote it (it may be empty).
    var name: String? { get }
    /// Its `class`, `Tag` and `PlaceInfo` margins as the skin wrote them, which a script reads.
    var className: String? { get }
    var tag: String? { get }
    var writtenMargins: [Double] { get }
    /// `Visibility` bindings: the element hides while any reads 0.
    var gates: [AIMPSkinLink] { get }
    /// Not saved hidden (`Visible`/`InitialVisible` False), or with `AutoHide`, which shows it
    /// whenever it fits whatever the editor saved (Soot's all-in-one trigger, saved hidden, shows
    /// once the window is 550 px wide).
    var savedShown: Bool { get }
}

/// A layout `item` of a form (or the form's root `layout`), read once as the skin loads
/// (`AIMPSkinIndex`): how it docks in its parent, its picture and colour, and the items and controls
/// it holds as the skin wrote them (a script may move some elsewhere: `AIMPSkinLayout.heldItems`).
final class AIMPSkinItem: AIMPSkinElement, Sendable {
    let name: String?
    let className: String?
    /// `Tag` and the `PlaceInfo` margins as the skin wrote them, which a script reads
    /// (`AIMPSkinIndex.Element`).
    let tag: String?
    let writtenMargins: [Double]
    let bindings: AIMPSkinBindings
    let gates: [AIMPSkinLink]
    let savedShown: Bool
    /// An `item`, not the form's root.
    let isItem: Bool
    let isTabbedGroup: Bool
    /// A `LayoutDockSite`, which holds a form of the skin's (`AIMPSkinDockSites`).
    let isDockSite: Bool
    /// A `LayoutScrollView`: what it holds is laid out at full height and scrolled through it (M5's
    /// skin settings, a 1,200-px page of options).
    let isScrollView: Bool
    /// A `LayoutSplitView`: its panes share it as written, whatever their `AlignmentLevel`
    /// (`AIMPSkinAlignment.share`).
    let isSplitView: Bool
    /// `ClipChildren` is not False: its controls draw and take clicks only within it, and one wholly
    /// outside it does not show (`AIMPSkinLayout.controls(of:in:)`). AIMP's default: AIMP 5.40's own
    /// conversions of older skins write True on all but 54 of 8,129 items that leave it unsaid. It draws Unity 2016's title
    /// past its False `liTrackInfo` and Liada's separator lines past their False rows.
    let clipsChildren: Bool
    let layout: Layout
    /// The `Texture` its picture fills it with, and the `Color` under it.
    let texture: String?
    let color: AIMPSkinColor?
    /// Whether it names a colour at all (an item showing nothing has none: `AIMPSkinLayout.isHollow`).
    let declaresColor: Bool
    let items: [AIMPSkinItem]
    let controls: [AIMPSkinControl]
    /// Whether the skin wrote its items before its controls: the first of a name is found in that
    /// order (`AIMPSkinIndex.byName`).
    let itemsFirst: Bool
    /// The event handler it runs as its laid-out size changes (`OnResize`), if it names one.
    let resizeHandler: String?

    /// `isItem`: an `item`, not a form's root; `className` says whether it is a dock site, tabbed
    /// group or scroll view.
    init(name: String?, className: String?, isItem: Bool = true, layout: Layout, bindings: AIMPSkinBindings,
         texture: String? = nil, color: AIMPSkinColor? = nil, declaresColor: Bool = false,
         items: [AIMPSkinItem] = [], controls: [AIMPSkinControl] = [], itemsFirst: Bool = true,
         tag: String? = nil, writtenMargins: [Double] = [], clipsChildren: Bool = true, resizeHandler: String? = nil) {
        self.name = name
        self.clipsChildren = clipsChildren
        self.className = className
        self.tag = tag
        self.writtenMargins = writtenMargins
        self.layout = layout
        self.bindings = bindings
        gates = bindings.all("Visibility")
        savedShown = layout.savedShown
        self.isItem = isItem
        isTabbedGroup = layout.isTabbedGroup
        isDockSite = className == "LayoutDockSite"
        isScrollView = className == "LayoutScrollView"
        isSplitView = className == "LayoutSplitView"
        self.texture = texture
        self.color = color
        self.declaresColor = declaresColor
        self.items = items
        self.controls = controls
        self.itemsFirst = itemsFirst
        self.resizeHandler = resizeHandler
    }

    /// How an item docks in its parent (`reference/layout.md` § Items), as `AIMPSkinAlignment` reads it.
    struct Layout: Sendable {
        let isTabbedGroup: Bool
        /// `Alignment`, read once; nil where the item has none: it runs down from the top.
        var dock: AIMPSkinDock?
        /// The room the item takes in its parent as `dock` places it.
        var room: AIMPSkinDockRoom {
            switch dock {
            case .left?, .right?: return .across
            case .top?, .bottom?, nil: return .down
            case .client?: return .shares
            case .none?: return .over
            }
        }
        /// `AlignmentLevel`: lower docks first, against its edge.
        let level: Int
        /// `AlignmentMargins` (l, t, r, b), which sit outside the item. A script may set them (`scripted`).
        var margins: AIMPSkinImage.Margins?
        /// `Size`, `SizeMinimal` and `SizeMaximal`, read once; nil unless two numbers are given. A
        /// script may set the last two (`scripted`).
        let size: CGSize?
        var sizeMinimal: CGSize?
        var sizeMaximal: CGSize?
        let autoHide: Bool
        /// `AutoHideParentSizeThreshold`, when one is given above 0.
        var autoHideThreshold: Double?
        /// `AutoSize` is not False: a docked item's size follows what it holds.
        let autoSize: Bool
        /// Its clients share it along its row, else down it: its `LayoutDirection`, or by how it docks.
        let isRow: Bool
        /// Not saved hidden (`Visible` or `InitialVisible` False), or `AutoHide` (`AIMPSkinElement.savedShown`).
        let savedShown: Bool
        /// `AllowResizeByWidth` False: the user cannot widen or narrow it (Bento's 346-px basic view).
        let fixedWidth: Bool
        /// `AllowResizeByHeight` False: the user cannot make it taller or shorter (Arctur's top bar).
        let fixedHeight: Bool
        /// A `LayoutSplitView`'s `TextureSplitter`: the picture AIMP draws between its clients, which
        /// takes its width (its height, down a column) between each two.
        let splitter: String?

        /// Whether its size follows what it holds; measuring the `least` a form takes, a client's
        /// still counts, its size being its parent's (Unsquareable's six cover sizes, one shown at a
        /// time, say `AutoSize` False).
        func sizesToContent(least: Bool = false) -> Bool { autoSize || (least && room == .shares) }

        /// `size` grown by its `AlignmentMargins`: the slot it takes.
        func slot(_ size: CGSize) -> CGSize {
            guard let m = margins else { return size }
            return CGSize(width: size.width + CGFloat(m.left + m.right), height: size.height + CGFloat(m.top + m.bottom))
        }

        /// `width` grown by its side `AlignmentMargins`: the width of its slot.
        func slotWidth(_ width: CGFloat) -> CGFloat { width + CGFloat((margins?.left ?? 0) + (margins?.right ?? 0)) }

        /// `rect` inset by its `AlignmentMargins`.
        func inset(_ rect: CGRect) -> CGRect { margins?.inset(rect) ?? rect }

        /// `size` no smaller than its `SizeMinimal`, side by side.
        func floored(_ size: CGSize) -> CGSize {
            guard let minimal = sizeMinimal else { return size }
            return CGSize(width: max(size.width, minimal.width), height: max(size.height, minimal.height))
        }

        /// Along `vertical` or across, one of its sizes when it is given and above 0.
        static func extent(_ size: CGSize?, vertical: Bool) -> CGFloat? {
            guard let size else { return nil }
            let extent = vertical ? size.height : size.width
            return extent > 0 ? extent : nil
        }
    }
}

/// An item's `Alignment`: the edge it docks to, or the room the docked ones leave (`laClient`). Any
/// other value (`laNone`) docks it nowhere: it lies over the room left, where an item with no
/// `Alignment` at all runs down from the top.
enum AIMPSkinDock: Hashable, Sendable {
    case top, bottom, left, right, client, none

    init(_ value: String?) {
        switch value {
        case "laTop": self = .top
        case "laBottom": self = .bottom
        case "laLeft": self = .left
        case "laRight": self = .right
        case "laClient": self = .client
        default: self = .none
        }
    }
}

/// The way an item takes room in its parent as its `Alignment` docks it: `across` it (a side
/// panel's width), `down` it (a bar's height, and an item with no `Alignment`, which runs down from
/// the top), a share of what the docked ones leave (`laClient`), or none, lying `over` it (`laNone`).
/// Tile strips take their room by it (`AIMPSkinLayout.leastSize`, `naturalSize`).
/// `AIMPSkinAlignment.aggregate` still stacks a `laNone` item's `SizeMinimal` down, as a bar's, as it
/// did before strips took room: changing that reaches every such skin and is not measured in AIMP.
enum AIMPSkinDockRoom: Sendable {
    case across, down, shares, over

    /// The part of `size` it takes: its width across, its height down, none otherwise.
    func project(_ size: CGSize) -> CGSize {
        switch self {
        case .across: return CGSize(width: size.width, height: 0)
        case .down: return CGSize(width: 0, height: size.height)
        case .shares, .over: return .zero
        }
    }
}

extension AIMPSkinImage.Margins {
    /// Four numbers, left, top, right, bottom (`AlignmentMargins` "0,4,0,4"); nil for anything else.
    init?(_ text: String?) {
        let m = AIMPNode.numbers(text)
        guard m.count == 4 else { return nil }
        self.init(left: m[0], top: m[1], right: m[2], bottom: m[3])
    }
}

/// A colour property, read one way wherever a skin gives one: an ARGB number of its own, as its
/// `value` (LX-tix's `-16777216`, black) or a nested `Value` (Unsquareable's items, the list styles),
/// else the resource its `ID` names, which a script may repoint (`AIMPSkin.color(_:links:)`).
/// `.acs3` and `.acs4` write some colours as Delphi colours instead (`delphi`).
enum AIMPSkinColor: Sendable, Equatable {
    case argb(UInt32)
    case resource(String)

    init?(_ property: AIMPNode?) {
        guard let property else { return nil }
        if let argb = Self.number(property) {
            // Delphi's `clNone` ($1FFFFFFF) and `clDefault` are no colour in an ARGB skin too, not a 12% white: AIMP 5.40
            // draws Bliss Dark SMod's library rows in `clNone` (`RowColor2`) as the pane behind.
            let raw = UInt32(truncatingIfNeeded: argb)
            self = .argb(AIMPSkinColor.isNoColour(raw) ? 0 : raw)
        } else if let name = property.reference {
            self = .resource(name)
        } else {
            return nil
        }
    }

    /// `property` read as its format writes it: with `delphi`, a flat `value` is a Delphi colour
    /// (`delphi(_:)`, opaque); anything else as `init?(_:)` reads it (ARGB, nested or flat, or a
    /// resource). The one rule the playlist's, the equalizer lines', the library lists' and the
    /// spectra's colours share; each passes its own dialect flag.
    init?(_ property: AIMPNode?, delphi: Bool) {
        if delphi, let value = Self.delphi(property) {
            self = .argb(value)
        } else {
            self.init(property)
        }
    }

    /// The property's own ARGB, nil for none or a clear one: what a list's rows and an equalizer
    /// display's lines are drawn in, where a clear colour draws nothing.
    static func visible(_ property: AIMPNode?) -> UInt32? {
        guard case .argb(let argb)? = AIMPSkinColor(property) else { return nil }
        return visible(argb: argb)
    }

    /// `argb`, nil for none or a clear one.
    static func visible(argb: UInt32?) -> UInt32? { argb.flatMap { $0 >> 24 != 0 ? $0 : nil } }

    /// `.acs3`'s colour, a Delphi number as the property's `value` (`ColorContent`, the playlist's
    /// `ItemHighlightColorPlaying`), as ARGB.
    static func delphi(_ property: AIMPNode?) -> UInt32? {
        // A value a script set (`AIMPNode.overriding`) is ARGB already: nil, so it reads as ARGB.
        guard property?["argb"] == nil else { return nil }
        return property?["value"].flatMap { Int64($0) }.map(argb(delphi:))
    }

    /// The number a property holds: its `value`, else a nested `Value`'s.
    static func number(_ property: AIMPNode) -> Int64? {
        (property["value"] ?? property.named["Value"]?["value"]).flatMap { Int64($0) }
    }
}

extension AIMPSkinItem {
    /// The first item called `name` in this one, itself included, depth first.
    func item(named name: String) -> AIMPSkinItem? {
        if isItem, self.name == name { return self }
        return items.lazy.compactMap { $0.item(named: name) }.first
    }
}
