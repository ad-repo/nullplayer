import CoreGraphics
import Foundation

/// The scene walk's output, kept so the next walk copies every subtree nothing has touched instead
/// of re-solving it (B488).
///
/// The renderer's layout and scene caches are all-or-nothing: one write anywhere in the window and
/// the next caller re-solves the whole tree, hidden tabs included. ClassicPro's beat meter (the
/// `beatvisB` bars of any skin whose beat artwork is 90px tall or less) writes two widths every
/// 10 ms, so `main` was re-laid out 100 times a second to move two bars — a third of the main
/// thread on its own. With this the walk re-solves the path from the root to what moved, and copies
/// the rest.
///
/// **What a subtree's layout reads**, and so what has to be unchanged for a copy to be right: the
/// arguments its parent passes in (frame, clip, masks, alpha — compared on the node), the graph
/// state of its own subtree (`sceneSubtreeStamp`), and its parent's and siblings' attributes — a
/// splitter pane reads its frame's divider, a pane of Big Bento's content view reads the other
/// panes (`sceneFamilyStamp`). Nothing in the walk reads further up the tree than the parent.
/// Host state (playback artwork, UI Size, theme, settings) is not graph state; it reaches the walk
/// through `invalidateSceneCache()`, which drops these snapshots with the rest.
struct WasabiWalkSnapshot {
    /// The graph's `sceneGeneration` when the walk ran.
    let stamp: UInt64
    let nodes: [WasabiSceneNode]
    /// How many nodes each node's subtree spans, itself included — so a copied subtree carries its
    /// own descendants' spans and stays reusable by the walk after.
    let spans: [Int]
    /// False where an **ancestor** clipped the node after the node's own subtree was laid out (a
    /// target aperture, the before-origin cull). The stored node is then not what laying out its
    /// subtree alone produces, and copying it would carry the old clip into the new scene.
    let reusable: [Bool]
}

/// The walk in progress: the snapshot it may copy from, and the bookkeeping for the one it leaves.
/// `spans` and `reusable` stay index-aligned with the walk's `nodes`.
final class WasabiWalkRecorder {
    let previous: WasabiWalkSnapshot?
    private(set) var spans: [Int] = []
    private(set) var reusable: [Bool] = []
    /// Each node's index in `previous`: where it was copied from, or the node the walk matched it to
    /// when it laid it out itself; -1 for one with no counterpart. Read by `damage(_:)`.
    private var origins: [Int] = []

    /// `WINAMP_MODERN_NO_WALK_MEMO=1` re-solves every subtree, as before B488: the A/B switch.
    static let isDisabled = ProcessInfo.processInfo.environment["WINAMP_MODERN_NO_WALK_MEMO"] == "1"

    init(previous: WasabiWalkSnapshot?) {
        self.previous = previous
        let capacity = previous?.nodes.count ?? 0
        spans.reserveCapacity(capacity)
        reusable.reserveCapacity(capacity)
        origins.reserveCapacity(capacity)
    }

    /// The previous walk's nodes for `object`'s subtree, when nothing they were laid out from has
    /// changed.
    func reusableSpan(of object: WasabiObject, at index: Int?, frame: CGRect, clip: CGRect,
                      masks: [WasabiMaskClip], inheritedAlpha: CGFloat) -> Range<Int>? {
        guard let previous, let index, index < previous.nodes.count, previous.reusable[index] else { return nil }
        let node = previous.nodes[index]
        guard node.object === object,
              object.sceneSubtreeStamp <= previous.stamp,
              (object.parent?.sceneFamilyStamp ?? 0) <= previous.stamp,
              node.parentFrame == frame, node.inheritedAlpha == inheritedAlpha,
              node.clipping.isSame(as: WasabiClip(rect: clip, masks: masks))
        else { return nil }
        return index..<(index + previous.spans[index])
    }

    func copy(_ span: Range<Int>, into nodes: inout [WasabiSceneNode]) {
        guard let previous else { return }
        nodes.append(contentsOf: previous.nodes[span])
        spans.append(contentsOf: previous.spans[span])
        reusable.append(contentsOf: previous.reusable[span])
        origins.append(contentsOf: span)
    }

    /// A node the walk just laid out itself, matched to `previousIndex` in the previous walk. Its span
    /// is closed by `close(_:nodeCount:)` once its children are in.
    func recordNode(previousIndex: Int?) {
        spans.append(1)
        reusable.append(true)
        origins.append(previousIndex ?? -1)
    }

    func close(_ index: Int, nodeCount: Int) {
        spans[index] = nodeCount - index
    }

    func markUnreusable(_ range: Range<Int>) {
        for index in range { reusable[index] = false }
    }

    /// Where `parent`'s children start in the previous walk, to be matched in order by
    /// `previousIndex(of:cursor:)`.
    func childCursor(of parent: WasabiObject, at index: Int?) -> (next: Int, end: Int)? {
        guard let previous, let index, index < previous.nodes.count,
              previous.nodes[index].object === parent else { return nil }
        return (index + 1, index + previous.spans[index])
    }

    /// The previous walk's index for `child`, when it is the next subtree there. The previous walk
    /// placed the children in the same order, minus any that produced no node, so a mismatch is a
    /// child that had none — it is re-solved and the cursor waits for the next.
    func previousIndex(of child: WasabiObject, cursor: inout (next: Int, end: Int)?) -> Int? {
        guard let previous, let current = cursor, current.next < current.end,
              previous.nodes[current.next].object === child else { return nil }
        cursor = (current.next + previous.spans[current.next], current.end)
        return current.next
    }

    /// What draws differently from the previous walk, in skin coordinates: the old and the new box
    /// of every node that moved or changed its clip, the box of every node that appeared, and the old
    /// box of every node that went away. Nil with no previous walk to compare with, which is all of it.
    ///
    /// This is what lets a script's geometry write repaint what it moved instead of the window: on
    /// cPro's beat meter, two bars 100 times a second (B488).
    ///
    /// The walk matches the previous one in order (copies and `previousIndex(of:cursor:)` both only
    /// move forward), so a previous node nothing matched is one the origins skip over.
    func damage(_ nodes: [WasabiSceneNode]) -> CGRect? {
        guard let previous else { return nil }
        let old = previous.nodes
        var damage = CGRect.null
        var unmatched = 0
        for (node, origin) in zip(nodes, origins) {
            guard origin >= unmatched, origin < old.count else {
                damage = damage.union(node.paintedBox)
                continue
            }
            for gone in old[unmatched..<origin] { damage = damage.union(gone.paintedBox) }
            unmatched = origin + 1
            let was = old[origin]
            if was.object === node.object, was.frame == node.frame, was.clipping.isSame(as: node.clipping),
               was.inheritedAlpha == node.inheritedAlpha, was.bitmapID == node.bitmapID { continue }
            damage = damage.union(was.paintedBox).union(node.paintedBox)
        }
        for gone in old[min(unmatched, old.count)...] { damage = damage.union(gone.paintedBox) }
        return damage
    }
}

/// The renderer's memoized walks: one per kind, plus the walk in progress (nil while an unmemoized
/// walk — a hypothetical canvas — runs, so that one neither copies nor records).
final class WasabiWalkMemo {
    var layout: WasabiWalkSnapshot?
    var scene: WasabiWalkSnapshot?
    var recorder: WasabiWalkRecorder?

    func drop() {
        layout = nil
        scene = nil
    }
}
