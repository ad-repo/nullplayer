import CoreGraphics
import CYoga
import Foundation

/// A baseline grid and stepped texts (`skins.md` § *A baseline grid*): a text with `step` puts its first
/// baseline that far below the last baseline of the text above it in its column; `baselineGrid` moves
/// each text inside a node down until its first baseline sits on a multiple of the grid from the node's
/// top. Both become top margins on the texts, worked out from a first layout.
enum PlexampBaselines {
    private static func number(_ v: Any?) -> CGFloat? { (v as? NSNumber).map { CGFloat($0.doubleValue) } }

    /// Where a text's first and last baselines stand, in its `text` as laid out (set once by the caller).
    private static func first(_ n: PlexampSceneNode, _ text: PlexampTextLayout) -> CGFloat {
        n.frame.minY + text.inset(in: n.frame.height) + text.firstBaseline
    }

    private static func last(_ n: PlexampSceneNode, _ text: PlexampTextLayout) -> CGFloat {
        first(n, text) + CGFloat(max(text.lines.count - 1, 0)) * text.lineHeight
    }

    /// Adds the margins; true when any moved, so the caller lays the tree out again. `settling`: on that second layout, only the steps
    /// that missed by a point or more, as what follows a box of a set height isn't pushed by the texts in it.
    static func adjust(_ root: PlexampSceneNode, settling: Bool = false) -> Bool {
        var moved = false
        func shift(_ n: PlexampSceneNode, by delta: CGFloat) {
            guard abs(delta) > (settling ? 1 : 0.25), let y = n.yoga else { return }
            YGNodeStyleSetMargin(y, YGEdgeTop, PlexampScene.top(y, YGNodeStyleGetMargin) + Float(delta))
            moved = true
        }
        /// Walks a subtree in reading order, given the last baseline above it and how far what is above has pushed it down since
        /// it was laid out; returns its own last, and how far what comes after it is pushed.
        func walk(_ n: PlexampSceneNode, above: CGFloat?, grid: (CGFloat, CGFloat)?, pushed: CGFloat) -> (last: CGFloat?, pushed: CGFloat) {
            var grid = grid
            if let g = number(n.node.properties["baselineGrid"]), g > 0 { grid = (g, n.frame.minY + pushed) }
            if n.type == "text" {
                let text = n.textLayout, base = first(n, text) + pushed
                var delta: CGFloat = 0
                if let step = number(n.node.properties["step"]), n.textStyle.lineHeight != nil, let above {
                    delta = above + step - base
                } else if !settling, let (g, top) = grid {
                    let b = base - top
                    delta = (b / g).rounded(.up) * g - b
                }
                shift(n, by: delta)
                return (last(n, text) + pushed + delta, pushed + delta)
            }
            let row = (n.node.style["flexDirection"] as? String)?.hasPrefix("row") == true
            var running = above, after = pushed
            var rowLast: CGFloat?
            for child in n.children {
                let (end, push) = walk(child, above: row ? above : running, grid: grid, pushed: row ? pushed : after)
                if row { rowLast = rowLast == nil ? end : max(rowLast!, end ?? rowLast!) } else { running = end ?? running }
                // One out of the flow pushes nothing.
                if child.node.style["position"] as? String != "absolute" { after = row ? max(after, push) : push }
            }
            // A box of a set height keeps its size, so what is pushed inside it doesn't push what follows it.
            let fixed = n.node.style["height"].map { ($0 as? String) != "auto" } ?? false
            return (row ? (rowLast ?? above) : running, fixed ? pushed : after)
        }
        _ = walk(root, above: nil, grid: nil, pushed: 0)
        return moved
    }
}
