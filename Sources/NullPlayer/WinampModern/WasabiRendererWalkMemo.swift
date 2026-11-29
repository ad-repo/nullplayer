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
/// through `invalidateSceneCache()`, which drops these snapshots with the rest. The one host input
/// that does not is the text a width is measured from — a sizeless song title or clock — so each
/// walk re-reads those (`sizingTexts`) and copies nothing when one moved on.
///
/// **Matching is by object.** A node of the previous walk is found by its object, not by its place
/// in the order, so a subtree copies from wherever it stood last time.
struct WasabiWalkSnapshot {
    /// The graph's `sceneGeneration` when the walk ran: what the per-object stamps compare with.
    let stamp: UInt64
    /// The container's share of it (`sceneGeneration(under:)`) and the canvas: while both hold, the
    /// walk is current and is served as it stands.
    let generation: UInt64
    let canvas: CGSize
    let nodes: [WasabiSceneNode]
    /// How many nodes each node's subtree spans, itself included — so a copied subtree carries its
    /// own descendants' spans and stays reusable by the walk after.
    let spans: [Int]
    /// False where an **ancestor** clipped the node after the node's own subtree was laid out (a
    /// target aperture, the before-origin cull). The stored node is then not what laying out its
    /// subtree alone produces, and copying it would carry the old clip into the new scene.
    let reusable: [Bool]
    /// Per node, the text its width was measured from (`sizingText(of:)`); nil for the rest.
    let sizingTexts: [String?]

    func isCurrent(generation: UInt64, canvas: CGSize) -> Bool {
        self.generation == generation && self.canvas == canvas
    }
}

/// The walk in progress: the snapshot it may copy from, and the bookkeeping for the one it leaves.
/// `spans`, `reusable` and `sizingTexts` stay index-aligned with the walk's `nodes`.
final class WasabiWalkRecorder {
    let previous: WasabiWalkSnapshot?
    /// Whether subtrees may be copied from `previous`; when not, it is only diffed against.
    private let copies: Bool
    /// Where each object's node sits in `previous`. Built once per walk.
    private let previousIndex: [ObjectIdentifier: Int]
    private(set) var spans: [Int] = []
    private(set) var reusable: [Bool] = []
    private(set) var sizingTexts: [String?] = []

    /// `WINAMP_MODERN_NO_WALK_MEMO=1` re-solves every subtree, as before B488: the A/B switch.
    static let isDisabled = ProcessInfo.processInfo.environment["WINAMP_MODERN_NO_WALK_MEMO"] == "1"

    init(previous: WasabiWalkSnapshot?, copies: Bool) {
        self.previous = previous
        self.copies = copies
        let capacity = previous?.nodes.count ?? 0
        var index: [ObjectIdentifier: Int] = [:]
        index.reserveCapacity(capacity)
        for (position, node) in (previous?.nodes ?? []).enumerated() {
            index[ObjectIdentifier(node.object)] = position
        }
        previousIndex = index
        spans.reserveCapacity(capacity)
        reusable.reserveCapacity(capacity)
        sizingTexts.reserveCapacity(capacity)
    }

    /// The previous walk's nodes for `object`'s subtree, when nothing they were laid out from has
    /// changed.
    func reusableSpan(of object: WasabiObject, frame: CGRect, clip: CGRect,
                      masks: [WasabiMaskClip], inheritedAlpha: CGFloat) -> Range<Int>? {
        guard copies, let previous, let index = previousIndex[ObjectIdentifier(object)], previous.reusable[index]
        else { return nil }
        let node = previous.nodes[index]
        guard object.sceneSubtreeStamp <= previous.stamp,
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
        sizingTexts.append(contentsOf: previous.sizingTexts[span])
    }

    /// A node the walk just laid out itself. Its span is closed by `close(_:nodeCount:)` once its
    /// children are in.
    func recordNode(sizingText: String?) {
        spans.append(1)
        reusable.append(true)
        sizingTexts.append(sizingText)
    }

    func close(_ index: Int, nodeCount: Int) {
        spans[index] = nodeCount - index
    }

    func markUnreusable(_ range: Range<Int>) {
        for index in range { reusable[index] = false }
    }

    /// What draws differently from the previous walk, in skin coordinates: the old and the new box
    /// of every node that moved or changed its clip, the box of every node that appeared, and the old
    /// box of every node that went away. Nil with no previous walk to compare with, which is all of it.
    ///
    /// This is what lets a script's geometry write repaint what it moved instead of the window: on
    /// cPro's beat meter, two bars 100 times a second (B488).
    func damage(_ nodes: [WasabiSceneNode]) -> CGRect? {
        guard let previous else { return nil }
        let old = previous.nodes
        var matched = [Bool](repeating: false, count: old.count)
        var damage = CGRect.null
        for node in nodes {
            guard let origin = previousIndex[ObjectIdentifier(node.object)] else {
                damage = damage.union(node.paintedBox)
                continue
            }
            matched[origin] = true
            let was = old[origin]
            if was.frame == node.frame, was.clipping.isSame(as: node.clipping),
               was.inheritedAlpha == node.inheritedAlpha, was.bitmapID == node.bitmapID { continue }
            damage = damage.union(was.paintedBox).union(node.paintedBox)
        }
        for (index, was) in old.enumerated() where !matched[index] {
            damage = damage.union(was.paintedBox)
        }
        return damage
    }
}

/// The renderer's memoized walks and what they last served: the drawn scene, the active layout with
/// what the resize diff reads from it, and the damage the scene walks have built since it was taken.
final class WasabiWalkMemo {
    /// The drawn walk, and its nodes as served (stray text dropped).
    var scene: (walk: WasabiWalkSnapshot, nodes: [WasabiSceneNode])?
    /// The layout walk (hidden objects included), and the objects in it that report to `onResize`
    /// with their parent-relative frames (`resizeTargets()`). Built and dropped together, so a layout
    /// never answers with resize targets from another walk.
    var layout: (walk: WasabiWalkSnapshot, resizeTargets: [(object: WasabiObject, frame: CGRect)])?
    /// What the scene walks since the last `takeSceneDamage()` changed (`WasabiWalkRecorder.damage`),
    /// in skin coordinates; infinite after a walk with nothing to compare against.
    var sceneDamage = CGRect.infinite

    func drop() {
        scene = nil
        layout = nil
    }
}

/// The walk driver: the memoized scene and layout, served from the walks above. The renderer's
/// geometry and its drawing read these; the walk itself (`append`) stays with the renderer.
extension WasabiSceneRenderer {
    /// The scene as last walked, walked again first if the graph has moved under it.
    func currentScene() -> [WasabiSceneNode] {
        fitCanvasToContentIfNeeded()
        let generation = loadedSkin.runtime.graph.sceneGeneration(under: container)
        if let scene = walkMemo.scene, scene.walk.isCurrent(generation: generation, canvas: canvasSize) {
            return scene.nodes
        }
        WasabiMutationTrace.recordResolve("scene")
        let (walk, damage) = memoizedWalk(generation: generation, includingHidden: false,
                                          previous: walkMemo.scene?.walk)
        walkMemo.sceneDamage = walkMemo.sceneDamage.union(damage ?? .infinite)
        let nodes = droppingStrayText(from: walk.nodes)
        walkMemo.scene = (walk, nodes)
        return nodes
    }

    /// The part of the window that draws differently since the last call, in skin coordinates: null
    /// when nothing does, infinite when it cannot be told. Walks the scene if it is out of date.
    func takeSceneDamage() -> CGRect {
        _ = currentScene()
        defer { walkMemo.sceneDamage = .null }
        return walkMemo.sceneDamage
    }

    /// The active layout at the current canvas, walked again if the graph or the canvas moved, and
    /// the resize targets read from it.
    func currentLayout() -> (walk: WasabiWalkSnapshot, resizeTargets: [(object: WasabiObject, frame: CGRect)]) {
        fitCanvasToContentIfNeeded()
        let generation = loadedSkin.runtime.graph.sceneGeneration(under: container)
        if let layout = walkMemo.layout, layout.walk.isCurrent(generation: generation, canvas: canvasSize) {
            return layout
        }
        WasabiMutationTrace.recordResolve("layout")
        let walk = memoizedWalk(generation: generation, includingHidden: true,
                                previous: walkMemo.layout?.walk).snapshot
        let targets = walk.nodes.compactMap { node -> (object: WasabiObject, frame: CGRect)? in
            guard isResizeTarget(node.object) else { return nil }
            return (node.object, node.frame.offsetBy(dx: -node.parentFrame.minX, dy: -node.parentFrame.minY))
        }
        walkMemo.layout = (walk, targets)
        return (walk, targets)
    }

    /// One walk of the active layout at the current canvas that copies, from `previous`, every subtree
    /// nothing has touched since (`WasabiWalkSnapshot`).
    func memoizedWalk(generation: UInt64, includingHidden: Bool,
                      previous: WasabiWalkSnapshot?) -> (snapshot: WasabiWalkSnapshot, damage: CGRect?) {
        let graph = loadedSkin.runtime.graph
        let stamp = graph.sceneGeneration
        let usable = previous.flatMap {
            !WasabiWalkRecorder.isDisabled && graph.wholeSceneStamp <= $0.stamp ? $0 : nil
        }
        // A width measured from text the host has since changed is stale wherever the subtree that
        // holds it is copied, and no stamp says which: walk everything, still diffing for the damage.
        let copies = usable.map { walk in
            zip(walk.nodes, walk.sizingTexts).allSatisfy { node, text in
                text == nil || sizingText(of: node.object) == text
            }
        } ?? false
        let recorder = WasabiWalkRecorder(previous: usable, copies: copies)
        let rootRect = CGRect(origin: .zero, size: canvasSize)
        var nodes: [WasabiSceneNode] = []
        nodes.reserveCapacity(usable?.nodes.count ?? 0)
        append(object: layout, frame: rootRect, clip: rootRect, into: &nodes, isRoot: true,
               includingHidden: includingHidden, recorder: recorder)
        let snapshot = WasabiWalkSnapshot(stamp: stamp, generation: generation, canvas: canvasSize,
                                          nodes: nodes, spans: recorder.spans, reusable: recorder.reusable,
                                          sizingTexts: recorder.sizingTexts)
        if Self.checksWalkMemo, copies { checkWalkMemo(snapshot.nodes, includingHidden: includingHidden) }
        // Only the drawn walk's damage means anything: the layout walk includes what is hidden.
        return (snapshot, includingHidden ? nil : recorder.damage(nodes))
    }

    /// `WINAMP_MODERN_WALK_MEMO_CHECK=1` re-solves every memoized walk from scratch and logs
    /// `WALK-MEMO MISMATCH` wherever the copy differs. The live check for `WasabiWalkSnapshot`.
    static let checksWalkMemo = ProcessInfo.processInfo.environment["WINAMP_MODERN_WALK_MEMO_CHECK"] == "1"

    func checkWalkMemo(_ memoized: [WasabiSceneNode], includingHidden: Bool) {
        let rootRect = CGRect(origin: .zero, size: canvasSize)
        var expected: [WasabiSceneNode] = []
        append(object: layout, frame: rootRect, clip: rootRect, into: &expected, isRoot: true,
               includingHidden: includingHidden)
        func describe(_ node: WasabiSceneNode) -> String {
            "\(node.object.xmlID ?? node.object.typeName) frame=\(node.frame) clip=\(node.clipping.rect) "
                + "masks=\(node.clipping.masks.count) parent=\(node.parentFrame) bitmap=\(node.bitmapID ?? "-")"
        }
        WasabiMutationTrace.recordResolve("memoCheck")
        guard memoized.count == expected.count else {
            NSLog("%@", "WALK-MEMO MISMATCH [\(container.xmlID ?? "?")] count \(memoized.count) != \(expected.count)")
            return
        }
        // The artwork the host decides is re-resolved on the way out of every walk, so it is compared
        // as the scene serves it.
        for (index, (a, b)) in zip(memoized.map(withRefreshedBitmapID), expected).enumerated()
        where describe(a) != describe(b) || a.object !== b.object {
            NSLog("%@", "WALK-MEMO MISMATCH [\(container.xmlID ?? "?")] #\(index) memo: \(describe(a)) fresh: \(describe(b))")
            return
        }
    }
}
