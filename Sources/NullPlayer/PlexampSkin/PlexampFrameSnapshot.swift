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

    /// Where the links of each text that has some are drawn, each with its action: the same frame's, so a press never mixes them.
    private let links: [PlexampRenderer.ControlKey: [(link: Int, rect: CGRect, action: PlexampAction)]]

    /// Which of a text's links is at `p`.
    func link(at p: CGPoint, in n: PlexampSceneNode) -> Int? { links[PlexampRenderer.key(n)]?.first { $0.rect.contains(p) }?.link }

    /// What the link at `p` does, as the frame that drew it has it.
    func action(at p: CGPoint, in n: PlexampSceneNode) -> PlexampAction? { links[PlexampRenderer.key(n)]?.first { $0.rect.contains(p) }?.action }

    /// Each of a text's links as this frame drew it: its index in `n.links`, its rect in the node's frame, and its action.
    func linkPlaces(of n: PlexampSceneNode) -> [(link: Int, rect: CGRect, action: PlexampAction)] { links[PlexampRenderer.key(n)] ?? [] }

    /// A node's `label` or `action`, as written or as this frame worked it out.
    func text(_ key: String, of n: PlexampSceneNode) -> String? {
        words[PlexampRenderer.key(n)]?[key] ?? n.node.properties[key] as? String
    }

    /// From where layout put `n` and all in it to where a press finds them. A drag follows a `rotate`; a tap doesn't, and lands
    /// on a turned key's box as it lies unturned (both measured in Plexamp 5.1.0-beta.6).
    func placement(of n: PlexampSceneNode, turned: Bool) -> CGAffineTransform {
        n.drawnMove?.transform(about: n.frame, turned: turned) ?? .identity
    }

    /// Each node with the placement it is drawn through, its ancestors' included, root first.
    func visitPlaced(_ body: (PlexampSceneNode, CGAffineTransform) -> Void) {
        func walk(_ n: PlexampSceneNode, _ above: CGAffineTransform) {
            let t = placement(of: n, turned: false).concatenating(above)
            body(n, t)
            n.children.forEach { walk($0, t) }
        }
        walk(scene.root, .identity)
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
        var links: [PlexampRenderer.ControlKey: [(link: Int, rect: CGRect, action: PlexampAction)]] = [:]
        for scene in [scene, stage.lastBelow].compactMap({ $0 }) {
            scene.visit { n in
                if !n.links.isEmpty {
                    // None for a text this frame had no need to draw again, as in a `feedback` that has settled.
                    if n.drawnLinks.isEmpty { stage.renderer.bind(n) }
                    let places = n.drawnLinks.isEmpty ? stage.renderer.linkPlaces(n) : n.drawnLinks
                    links[PlexampRenderer.key(n)] = places.map { ($0.link, $0.rect, n.links[$0.link].action) }
                }
                for key in ["label", "action"] where (n.node.properties[key] as? String)?.hasPrefix("=") == true {
                    stage.renderer.bind(n)
                    words[PlexampRenderer.key(n), default: [:]][key] = n.node.value(key, machine: machine)?.text ?? ""
                }
            }
        }
        self.words = words
        self.links = links
    }
}
