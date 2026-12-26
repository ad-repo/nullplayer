import CoreGraphics

/// A frame as it was drawn, for the main thread: what is where, and the words the skin works out for its controls.
/// The stage goes on to the next frame on the frame thread, so hover, clicks, accessibility and the menus read this
/// and never the stage. A frame's scenes are built afresh and nothing changes them once it is drawn.
struct PlexampFrameSnapshot {
    let scene: PlexampScene
    /// The skin's queue, under the player or in its column.
    let below: PlexampScene?
    let metrics: PlexampSkinMetrics
    let playerRect: CGRect
    let columnRect: CGRect?
    let scroll: CGFloat
    let columnScroll: CGFloat
    let scrollsBox: (node: PlexampNode, frame: CGRect)?
    let hostCloseRect: CGRect?
    let hasQueue: Bool
    /// How far through the track the skin's seek bar is, 0–1.
    let progress: Double
    /// Each of the skin's settings, as it reads them.
    let settings: [String: Double]
    /// The `label` and `action` a node writes as an expression, worked out for this frame.
    private let words: [PlexampRenderer.ControlKey: [String: String]]

    var scale: CGFloat { CGFloat(metrics.scale) }

    /// A node's `label` or `action`, as written or as this frame worked it out.
    func text(_ key: String, of n: PlexampSceneNode) -> String? {
        words[PlexampRenderer.key(n)]?[key] ?? n.node.properties[key] as? String
    }

    /// The last frame `stage` drew; nil before its first.
    init?(_ stage: PlexampSkinStage) {
        guard let scene = stage.lastScene, let metrics = stage.lastMetrics else { return nil }
        self.scene = scene
        self.metrics = metrics
        below = stage.lastBelow
        playerRect = stage.playerRect
        columnRect = stage.columnRect
        scroll = stage.scroll
        columnScroll = stage.columnScroll
        scrollsBox = stage.scrollsBox
        hostCloseRect = stage.hostCloseRect
        hasQueue = stage.hasQueue
        let machine = stage.machine
        progress = machine.inputs["progress"].number
        settings = Dictionary(stage.skin.settings.map { ($0.key, machine[$0.key].number) }, uniquingKeysWith: { $1 })
        var words: [PlexampRenderer.ControlKey: [String: String]] = [:]
        for scene in [scene, stage.lastBelow].compactMap({ $0 }) {
            scene.visit { n in
                for key in ["label", "action"] where (n.node.properties[key] as? String)?.hasPrefix("=") == true {
                    machine.externals["item"] = n.entry ?? .void
                    words[PlexampRenderer.key(n), default: [:]][key] = n.node.value(key, machine: machine)?.text ?? ""
                }
            }
        }
        self.words = words
    }
}
