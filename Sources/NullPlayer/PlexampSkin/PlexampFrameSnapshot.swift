import CoreGraphics

/// A frame as it was drawn, for the main thread: what is where, and the words the skin works out for its controls.
/// The stage goes on to the next frame on the frame thread, so hover, clicks, accessibility and the menus read this
/// and never the stage. A frame's scenes are built afresh and nothing changes them once it is drawn.
struct PlexampFrameSnapshot {
    let scene: PlexampScene
    /// The skin's queue, under the player or in its column.
    let below: PlexampScene?
    let layout: PlexampWindowLayout
    let scroll: CGFloat
    let columnScroll: CGFloat
    let scrollsBox: (node: PlexampNode, frame: CGRect)?
    let hostCloseRect: CGRect?
    let hasQueue: Bool
    /// How far through the track the skin's seek bar is, 0–1.
    let progress: Double
    /// Where a shape put the player in its window; empty for Boxed.
    var meshes: [PlexampShapeMesh]
    /// Each of the skin's settings, as it reads them.
    let settings: [String: Double]
    /// The `label` and `action` a node writes as an expression, worked out for this frame.
    private let words: [PlexampRenderer.ControlKey: [String: String]]
    /// The nodes drawn moved from where layout put them, and how (`PlexampRenderer.applyTransform`).
    private let moves: [ObjectIdentifier: Move]
    private struct Move { var by: CGPoint, turns: CGFloat, scale: CGFloat }

    /// A node's `label` or `action`, as written or as this frame worked it out.
    func text(_ key: String, of n: PlexampSceneNode) -> String? {
        words[PlexampRenderer.key(n)]?[key] ?? n.node.properties[key] as? String
    }

    /// From where layout put `n` and all in it to where a press finds them. A drag follows a `rotate`; a tap doesn't, and lands
    /// on a turned key's box as it lies unturned (both measured in Plexamp 5.1.0-beta.6).
    func placement(of n: PlexampSceneNode, turned: Bool) -> CGAffineTransform {
        guard let m = moves[ObjectIdentifier(n)] else { return .identity }
        return CGAffineTransform(translationX: n.frame.midX + m.by.x, y: n.frame.midY + m.by.y)
            .rotated(by: turned ? m.turns * 2 * .pi : 0).scaledBy(x: m.scale, y: m.scale)
            .translatedBy(x: -n.frame.midX, y: -n.frame.midY)
    }

    /// The last frame `stage` drew; nil before its first.
    init?(_ stage: PlexampSkinStage, meshes: [PlexampShapeMesh] = []) {
        guard let scene = stage.lastScene, let layout = stage.layout else { return nil }
        self.scene = scene
        self.layout = layout
        self.meshes = meshes
        below = stage.lastBelow
        scroll = stage.scroll
        columnScroll = stage.columnScroll
        scrollsBox = stage.scrollsBox
        hostCloseRect = stage.hostCloseRect
        hasQueue = stage.hasQueue
        let machine = stage.machine
        progress = machine.inputs["progress"].number
        settings = Dictionary(stage.skin.settings.map { ($0.key, machine[$0.key].number) }, uniquingKeysWith: { $1 })
        var words: [PlexampRenderer.ControlKey: [String: String]] = [:]
        var moves: [ObjectIdentifier: Move] = [:]
        for scene in [scene, stage.lastBelow].compactMap({ $0 }) {
            scene.visit { n in
                for key in ["label", "action"] where (n.node.properties[key] as? String)?.hasPrefix("=") == true {
                    machine.externals["item"] = n.entry ?? .void
                    words[PlexampRenderer.key(n), default: [:]][key] = n.node.value(key, machine: machine)?.text ?? ""
                }
                if ["translateX", "translateY", "rotate", "scale"].contains(where: { n.node.properties[$0] != nil }) {
                    machine.externals["item"] = n.entry ?? .void
                    func number(_ key: String) -> CGFloat? { n.node.number(key, machine: machine).map { CGFloat($0) } }
                    moves[ObjectIdentifier(n)] = Move(by: CGPoint(x: number("translateX") ?? 0, y: number("translateY") ?? 0),
                                                      turns: number("rotate") ?? 0, scale: number("scale") ?? 1)
                }
            }
        }
        self.words = words
        self.moves = moves
    }
}
