import CoreGraphics
import CYoga
import Foundation

/// A node's `style` given to Yoga (`skins.md` § *Every node*: "Yoga: flex, sizes, padding, position…").
enum PlexampYogaStyle {
    private enum Length {
        case points(Float), percent(Float), auto
    }

    private static func length(_ v: Any?) -> Length? {
        switch v {
        case let n as NSNumber: return .points(n.floatValue)
        case let s as String:
            let t = s.trimmingCharacters(in: .whitespaces)
            if t == "auto" { return .auto }
            if t.hasSuffix("%"), let n = Float(t.dropLast()) { return .percent(n) }
            if let n = Float(t) { return .points(n) }
            return nil
        default: return nil
        }
    }

    private static func float(_ v: Any?) -> Float? {
        if let n = v as? NSNumber { return n.floatValue }
        if let s = v as? String { return Float(s) }
        return nil
    }

    private static let edges: [(String, YGEdge)] = [("Left", YGEdgeLeft), ("Right", YGEdgeRight), ("Top", YGEdgeTop),
                                                    ("Bottom", YGEdgeBottom), ("Start", YGEdgeStart), ("End", YGEdgeEnd),
                                                    ("Horizontal", YGEdgeHorizontal), ("Vertical", YGEdgeVertical)]

    /// The keys that lay out a node's children, which a `contain` node's inner root takes.
    private static let childLayoutKeys: Set<String> = ["flexDirection", "justifyContent", "alignItems", "alignContent",
                                                       "flexWrap", "gap", "rowGap", "columnGap"]

    /// `pictureAspect`: the width over height of the picture the node shows, which `"aspectRatio": "art"` takes.
    static func apply(_ style: [String: Any], to y: YGNodeRef, inner: Bool = false, pictureAspect: Double = 1) {
        for (key, value) in style {
            if inner, !childLayoutKeys.contains(key), !key.hasPrefix("padding") { continue }
            switch key {
            case "flexDirection":
                YGNodeStyleSetFlexDirection(y, ["row": YGFlexDirectionRow, "row-reverse": YGFlexDirectionRowReverse,
                                                "column-reverse": YGFlexDirectionColumnReverse][value as? String ?? ""] ?? YGFlexDirectionColumn)
            case "justifyContent":
                YGNodeStyleSetJustifyContent(y, ["center": YGJustifyCenter, "flex-end": YGJustifyFlexEnd,
                                                 "space-between": YGJustifySpaceBetween, "space-around": YGJustifySpaceAround,
                                                 "space-evenly": YGJustifySpaceEvenly][value as? String ?? ""] ?? YGJustifyFlexStart)
            case "alignItems": YGNodeStyleSetAlignItems(y, align(value) ?? YGAlignStretch)
            case "alignSelf": YGNodeStyleSetAlignSelf(y, align(value) ?? YGAlignAuto)
            case "alignContent": YGNodeStyleSetAlignContent(y, align(value) ?? YGAlignFlexStart)
            case "flexWrap":
                YGNodeStyleSetFlexWrap(y, ["wrap": YGWrapWrap, "wrap-reverse": YGWrapWrapReverse][value as? String ?? ""] ?? YGWrapNoWrap)
            case "position":
                YGNodeStyleSetPositionType(y, value as? String == "absolute" ? YGPositionTypeAbsolute : YGPositionTypeRelative)
            case "display":
                YGNodeStyleSetDisplay(y, value as? String == "none" ? YGDisplayNone : YGDisplayFlex)
            case "overflow":
                YGNodeStyleSetOverflow(y, ["hidden": YGOverflowHidden, "scroll": YGOverflowScroll][value as? String ?? ""] ?? YGOverflowVisible)
            case "flex": if let f = float(value) { YGNodeStyleSetFlex(y, f) }
            case "flexGrow": if let f = float(value) { YGNodeStyleSetFlexGrow(y, f) }
            case "flexShrink": if let f = float(value) { YGNodeStyleSetFlexShrink(y, f) }
            case "flexBasis":
                switch length(value) {
                case .points(let p): YGNodeStyleSetFlexBasis(y, p)
                case .percent(let p): YGNodeStyleSetFlexBasisPercent(y, p)
                case .auto: YGNodeStyleSetFlexBasisAuto(y)
                case nil: break
                }
            case "aspectRatio":
                // A `contain` node keeps it too: Yoga gives the space, the fit then keeps the shape in it.
                // `"art"`: the shape of the picture the box shows (skins.md § `aspectRatio`), square until one is known.
                if (value as? String) == "art" { YGNodeStyleSetAspectRatio(y, Float(pictureAspect > 0 ? pictureAspect : 1)) }
                else if let f = float(value) { YGNodeStyleSetAspectRatio(y, f) }
            case "width": dimension(value, y, YGNodeStyleSetWidth, YGNodeStyleSetWidthPercent, YGNodeStyleSetWidthAuto)
            case "height": dimension(value, y, YGNodeStyleSetHeight, YGNodeStyleSetHeightPercent, YGNodeStyleSetHeightAuto)
            case "minWidth": dimension(value, y, YGNodeStyleSetMinWidth, YGNodeStyleSetMinWidthPercent, nil)
            case "minHeight": dimension(value, y, YGNodeStyleSetMinHeight, YGNodeStyleSetMinHeightPercent, nil)
            case "maxWidth": dimension(value, y, YGNodeStyleSetMaxWidth, YGNodeStyleSetMaxWidthPercent, nil)
            case "maxHeight": dimension(value, y, YGNodeStyleSetMaxHeight, YGNodeStyleSetMaxHeightPercent, nil)
            case "gap": if let f = float(value) { YGNodeStyleSetGap(y, YGGutterAll, f) }
            case "rowGap": if let f = float(value) { YGNodeStyleSetGap(y, YGGutterRow, f) }
            case "columnGap": if let f = float(value) { YGNodeStyleSetGap(y, YGGutterColumn, f) }
            case "left", "right", "top", "bottom", "start", "end":
                let edge = ["left": YGEdgeLeft, "right": YGEdgeRight, "top": YGEdgeTop, "bottom": YGEdgeBottom,
                            "start": YGEdgeStart, "end": YGEdgeEnd][key]!
                switch length(value) {
                case .points(let p): YGNodeStyleSetPosition(y, edge, p)
                case .percent(let p): YGNodeStyleSetPositionPercent(y, edge, p)
                default: break
                }
            default:
                if key.hasPrefix("margin") { edge(key.dropFirst(6), value, y, margin: true) }
                if key.hasPrefix("padding") { edge(key.dropFirst(7), value, y, margin: false) }
            }
        }
    }

    private static func align(_ v: Any) -> YGAlign? {
        ["auto": YGAlignAuto, "flex-start": YGAlignFlexStart, "start": YGAlignFlexStart, "center": YGAlignCenter,
         "caps": YGAlignCenter, "flex-end": YGAlignFlexEnd, "end": YGAlignFlexEnd, "stretch": YGAlignStretch,
         "baseline": YGAlignBaseline, "space-between": YGAlignSpaceBetween, "space-around": YGAlignSpaceAround,
        ][v as? String ?? ""]
    }

    private static func dimension(_ value: Any, _ y: YGNodeRef,
                                  _ points: (YGNodeRef, Float) -> Void, _ percent: (YGNodeRef, Float) -> Void,
                                  _ auto: ((YGNodeRef) -> Void)?) {
        switch length(value) {
        case .points(let p): points(y, p)
        case .percent(let p): percent(y, p)
        case .auto: auto?(y)
        case nil: break
        }
    }

    private static func edge(_ suffix: Substring, _ value: Any, _ y: YGNodeRef, margin: Bool) {
        let edge = suffix.isEmpty ? YGEdgeAll : edges.first { $0.0 == suffix }?.1
        guard let edge else { return }
        switch length(value) {
        case .points(let p): margin ? YGNodeStyleSetMargin(y, edge, p) : YGNodeStyleSetPadding(y, edge, p)
        case .percent(let p): margin ? YGNodeStyleSetMarginPercent(y, edge, p) : YGNodeStyleSetPaddingPercent(y, edge, p)
        case .auto: if margin { YGNodeStyleSetMarginAuto(y, edge) }
        case nil: break
        }
    }

    /// The width over height of the picture a node shows, which `"aspectRatio": "art"` takes: the artist's
    /// where the node shows it (`image: "artist"`), else the cover's (`PlexampRenderer.artImage` resolves it alike).
    static func pictureAspect(for node: PlexampNode, machine: PlexampMachine) -> Double {
        let artist = node.value("image", machine: machine)?.text == "artist"
        return machine.inputs[artist ? "artistAspect" : "artAspect"].number
    }

    /// A `contain` node's box: the largest of its aspect ratio inside the one its style gave it, placed
    /// by `containAlign` (`start`, `center`, `end`, or one word per axis).
    static func contained(_ frame: CGRect, style: [String: Any], properties: [String: Any], pictureAspect: Double) -> CGRect {
        let raw = style["aspectRatio"] ?? properties["aspectRatio"]
        var aspect = (raw as? String) == "art" ? pictureAspect : Double(float(raw) ?? 0)
        if aspect <= 0 { aspect = (raw as? String) == "art" ? 1 : 0 }
        guard aspect > 0, frame.width > 0, frame.height > 0 else { return frame }
        var size = frame.size
        if frame.width / frame.height > CGFloat(aspect) { size.width = frame.height * CGFloat(aspect) } else { size.height = frame.width / CGFloat(aspect) }
        let words = ((style["containAlign"] ?? properties["containAlign"]) as? String ?? "center").split(separator: " ").map(String.init)
        func place(_ word: String, _ free: CGFloat) -> CGFloat { word == "start" ? 0 : word == "end" ? free : free / 2 }
        let x = place(words.first ?? "center", frame.width - size.width)
        let y = place(words.count > 1 ? words[1] : (words.first ?? "center"), frame.height - size.height)
        return CGRect(origin: CGPoint(x: frame.minX + x, y: frame.minY + y), size: size)
    }
}
