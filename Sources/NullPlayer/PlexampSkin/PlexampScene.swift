import CoreGraphics
import CYoga
import Foundation

/// One node as laid out for a frame: a tree node, the queue entry it stands for inside a repeat,
/// and where it sits, in the skin's points from its top left.
final class PlexampSceneNode {
    let node: PlexampNode
    /// The entry, as `item` reads it, for a node inside a repeat's item.
    let entry: PlexampValue?
    var children: [PlexampSceneNode] = []
    var frame: CGRect = .zero
    /// A text node's words, set for this frame.
    var text: PlexampTextLayout?
    var textStyle = PlexampTextStyle()
    var textWords = ""
    var textColor: UInt32 = 0xFFFF_FFFF
    var yoga: YGNodeRef?
    /// A `contain` node's children are laid out again inside the box it fits (`skins.md` § `contain`).
    fileprivate var innerRoot: YGNodeRef?

    init(node: PlexampNode, entry: PlexampValue?) {
        self.node = node
        self.entry = entry
    }

    var type: String { node.type }
}

/// A frame's tree: built from a skin's tree for its window, every runtime `when` decided, each repeat
/// given its entries, each text set, then laid out by Yoga.
final class PlexampScene {
    let skin: PlexampSkin
    let root: PlexampSceneNode
    /// The skin's own size, in its points.
    let size: CGSize
    private var yogaNodes: [YGNodeRef] = []
    private let config: YGConfigRef

    /// The queue entry whose row the pointer is over (`item.hovered`).
    private let hoveredEntry: Int?

    init(skin: PlexampSkin, tree: PlexampNode, size: CGSize, content: PlexampSkinContent, pixelRatio: Double,
         hoveredEntry: Int? = nil) {
        self.skin = skin
        self.size = size
        self.hoveredEntry = hoveredEntry
        config = YGConfigNew()
        YGConfigSetPointScaleFactor(config, Float(pixelRatio))
        root = PlexampSceneNode(node: tree, entry: nil)
        build(root, content: content)
        if let y = root.yoga {
            YGNodeStyleSetWidth(y, Float(size.width))
            // A `below` tree is as tall as it lays out (`height` nan); the player is the window's height.
            if size.height.isFinite { YGNodeStyleSetHeight(y, Float(size.height)) }
            layout(y, origin: .zero, scene: root)
            // `step` and `baselineGrid` move texts by margins worked out from this layout; one more lays them out.
            if PlexampBaselines.adjust(root) { layout(y, origin: .zero, scene: root) }
        }
    }

    /// How tall the tree laid out: the window's height for the player, its rows' for a `below` tree.
    var contentHeight: CGFloat { root.frame.height }

    deinit {
        for n in yogaNodes { YGNodeFree(n) }
        YGConfigFree(config)
    }

    private func newYoga(_ scene: PlexampSceneNode) -> YGNodeRef {
        let y = YGNodeNewWithConfig(config)!
        yogaNodes.append(y)
        YGNodeSetContext(y, Unmanaged.passUnretained(scene).toOpaque())
        return y
    }

    // MARK: - Building

    /// Whether a node shows: its runtime `when`s all hold for its entry.
    func shows(_ node: PlexampNode, entry: PlexampValue?) -> Bool {
        guard !node.when.isEmpty else { return true }
        let machine = skin.machine
        if let entry { machine.externals["item"] = entry }
        return node.when.allSatisfy { node.condition($0, machine: machine) }
    }

    private func build(_ scene: PlexampSceneNode, content: PlexampSkinContent) {
        let y = newYoga(scene)
        scene.yoga = y
        PlexampYogaStyle.apply(scene.node.style, to: y)
        let machine = skin.machine
        if let entry = scene.entry { machine.externals["item"] = entry }

        if scene.type == "text" {
            setText(scene, content: content)
            YGNodeSetMeasureFunc(y) { node, width, widthMode, _, _ in
                guard let node, let context = YGNodeGetContext(node) else { return YGSize(width: 0, height: 0) }
                let scene = Unmanaged<PlexampSceneNode>.fromOpaque(context).takeUnretainedValue()
                return scene.measure(width: widthMode == YGMeasureModeUndefined ? nil : CGFloat(width))
            }
            return
        }
        if scene.type == "rating" || scene.type == "spinner" {
            let s = scene.node.number("size", machine: machine) ?? (scene.type == "rating" ? 9 : 22)
            let g = scene.node.number("gap", machine: machine) ?? 2
            if YGNodeStyleGetWidth(y).unit == YGUnitUndefined || YGNodeStyleGetWidth(y).unit == YGUnitAuto {
                YGNodeStyleSetWidth(y, Float(scene.type == "rating" ? s * 5 + g * 4 : s))
            }
            if YGNodeStyleGetHeight(y).unit == YGUnitUndefined || YGNodeStyleGetHeight(y).unit == YGUnitAuto {
                YGNodeStyleSetHeight(y, Float(s))
            }
        }

        var kids: [PlexampSceneNode] = []
        if scene.type == "repeat", let item = scene.node.item {
            for entry in entries(scene.node, content: content) where shows(item, entry: entry) {
                kids.append(PlexampSceneNode(node: item, entry: entry))
            }
        } else {
            for child in scene.node.children where shows(child, entry: scene.entry) {
                kids.append(PlexampSceneNode(node: child, entry: scene.entry))
            }
        }
        scene.children = kids
        let parent: YGNodeRef
        if scene.node.properties["contain"] as? Bool == true {
            let inner = newYoga(scene)
            PlexampYogaStyle.apply(scene.node.style, to: inner, inner: true)
            scene.innerRoot = inner
            parent = inner
        } else {
            parent = y
        }
        for (i, kid) in kids.enumerated() {
            build(kid, content: content)
            if let k = kid.yoga { YGNodeInsertChild(parent, k, UInt32(i)) }
        }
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
        style.lines = Int(node.number("lines", machine: machine) ?? 0)
        if node.properties["scroll"] is String { style.lines = 1 }
        style.textCase = node.properties["case"] as? String
        scene.textStyle = style
        let words = node.renderText(content: content, entry: scene.entry, machine: machine, words: skin.words)
        let color = node.color("color", machine: machine) ?? 0xFFFF_FFFF
        scene.textWords = words
        scene.textColor = color
        scene.text = nil
    }

    /// The entries a repeat draws (`skins.md` § `repeat`: `from`, `count`, `order`).
    private func entries(_ node: PlexampNode, content: PlexampSkinContent) -> [PlexampValue] {
        guard (node.properties["of"] as? String ?? "queue") == "queue" else { return [] }
        let machine = skin.machine
        let current = content.current ?? 0
        var start = current + 1
        var end = content.queue.count
        switch node.properties["from"] {
        case "current" as String: start = current
        case "start" as String: start = 0
        case "previous" as String: start = 0; end = current
        case "next" as String, nil: start = current + 1
        case let n as NSNumber: start = current + n.intValue
        case let s as String where s.hasPrefix("="):
            start = current + Int((try? PlexampProperty.compile(s, machine: machine))?.value(machine).number ?? 0)
        default: break
        }
        var indices = Array(max(0, start)..<max(max(0, start), end))
        if node.properties["from"] as? String == "previous" { indices.reverse() }
        if let count = node.number("count", machine: machine) { indices = Array(indices.prefix(max(0, Int(count)))) }
        if node.properties["order"] as? String == "reversed" { indices.reverse() }
        return indices.enumerated().map { drawn, index in
            let entry = content.record(index, drawnAt: drawn, count: indices.count)
            return index == hoveredEntry ? PlexampBuiltins.setMember(entry, "hovered", .bool(true)) : entry
        }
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
        if let inner = scene.innerRoot {
            let fitted = PlexampYogaStyle.contained(frame, style: scene.node.style, properties: scene.node.properties,
                                                    artAspect: skin.machine.inputs["artAspect"].number)
            scene.frame = fitted
            YGNodeStyleSetWidth(inner, Float(fitted.width))
            YGNodeStyleSetHeight(inner, Float(fitted.height))
            YGNodeCalculateLayout(inner, Float(fitted.width), Float(fitted.height), YGDirectionLTR)
            for kid in scene.children { place(kid, origin: fitted.origin) }
            return
        }
        for kid in scene.children { place(kid, origin: frame.origin) }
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
    fileprivate func measure(width: CGFloat?) -> YGSize {
        let layout = PlexampFrameClock.measure("text") { PlexampText.layout(textWords, textStyle, maxWidth: width) }
        text = layout
        return YGSize(width: Float(width.map { min(layout.size.width, $0) } ?? layout.size.width), height: Float(layout.size.height))
    }
}
