import CoreGraphics
import CYoga
import Foundation

/// A baseline grid and stepped texts (`skins.md` § *A baseline grid*): a text with `step` puts its first
/// baseline that far below the last baseline of the text above it in its column; `baselineGrid` moves
/// each text inside a node down until its first baseline sits on a multiple of the grid from the node's
/// top. Both become top margins on the texts, worked out from a first layout.
enum PlexampBaselines {
    private static func number(_ v: Any?) -> CGFloat? { (v as? NSNumber).map { CGFloat($0.doubleValue) } }

    private static func first(_ n: PlexampSceneNode) -> CGFloat? {
        n.text.map { n.frame.minY + $0.firstBaseline }
    }

    private static func last(_ n: PlexampSceneNode) -> CGFloat? {
        n.text.map { n.frame.minY + $0.firstBaseline + CGFloat(max($0.lines.count - 1, 0)) * $0.lineHeight }
    }

    /// Adds the margins; true when any moved, so the caller lays the tree out again.
    static func adjust(_ root: PlexampSceneNode) -> Bool {
        var moved = false
        func shift(_ n: PlexampSceneNode, by delta: CGFloat) {
            guard abs(delta) > 0.25, let y = n.yoga else { return }
            let old = YGNodeStyleGetMargin(y, YGEdgeTop)
            YGNodeStyleSetMargin(y, YGEdgeTop, (old.unit == YGUnitPoint ? old.value : 0) + Float(delta))
            moved = true
        }
        /// Walks a subtree in reading order, given the last baseline above it; returns its own last.
        func walk(_ n: PlexampSceneNode, above: CGFloat?, grid: (CGFloat, CGFloat)?) -> CGFloat? {
            var grid = grid
            if let g = number(n.node.properties["baselineGrid"]), g > 0 { grid = (g, n.frame.minY) }
            if n.type == "text" {
                guard let base = first(n) else { return above }
                var delta: CGFloat = 0
                if let step = number(n.node.properties["step"]), n.textStyle.lineHeight != nil, let above {
                    delta = above + step - base
                } else if let (g, top) = grid {
                    let b = base - top
                    delta = (b / g).rounded(.up) * g - b
                }
                shift(n, by: delta)
                return last(n).map { $0 + delta }
            }
            let row = (n.node.style["flexDirection"] as? String)?.hasPrefix("row") == true
            var running = above
            var rowLast: CGFloat?
            for child in n.children {
                let end = walk(child, above: row ? above : running, grid: grid)
                if row { rowLast = rowLast == nil ? end : max(rowLast!, end ?? rowLast!) } else { running = end ?? running }
            }
            return row ? (rowLast ?? above) : running
        }
        _ = walk(root, above: nil, grid: nil)
        return moved
    }
}
