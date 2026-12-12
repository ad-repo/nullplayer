import AVFoundation

/// One effect's nodes: the local graph's, and one per AudioStreaming player — each player runs its
/// own AVAudioEngine, and a node belongs to one engine. Streaming nodes are held weakly so a retired
/// crossfade player is not kept alive. Every node is made here and configured as it is made.
final class AudioUnitFanout<Node: AVAudioUnitEffect> {
    private final class WeakNode {
        weak var node: Node?
        init(_ node: Node) { self.node = node }
    }

    private(set) var localNode: Node
    private var streams: [WeakNode] = []
    private let makeNode: () -> Node
    private let configure: (Node) -> Void

    init(makeNode: @escaping () -> Node, configure: @escaping (Node) -> Void) {
        self.makeNode = makeNode
        self.configure = configure
        localNode = makeNode()
        configure(localNode)
    }

    /// A fresh local node, for a replacement graph that reuses none of the failed one's units.
    func replaceLocalNode() {
        localNode = makeNode()
        configure(localNode)
    }

    func makeStreamingNode() -> Node {
        let node = makeNode()
        streams.removeAll { $0.node == nil }
        streams.append(WeakNode(node))
        configure(node)
        return node
    }

    /// Clears the internal state of every live node, so no delay or reverb tail rings on.
    func resetAll() {
        localNode.reset()
        streams.removeAll { $0.node == nil }
        for entry in streams { entry.node?.reset() }
    }

    /// Run `configure` again on every live node, after the state it reads changed.
    func configureAll() {
        configure(localNode)
        streams.removeAll { $0.node == nil }
        for entry in streams {
            if let node = entry.node { configure(node) }
        }
    }
}

/// An effect unit NullPlayer hosts: the component AVFoundation finds it by, and its name.
protocol HostedEffectUnit: AUAudioUnit {
    static var component: AudioComponentDescription { get }
    static var displayName: String { get }
}

/// Makes the node that hosts an effect unit. Each unit's subclass is registered with AVFoundation the
/// first time a node for it is made.
enum HostedEffectNode {
    private static let lock = NSLock()
    private static var registered: Set<ObjectIdentifier> = []

    static func make<Unit: HostedEffectUnit>(_ unit: Unit.Type) -> AVAudioUnitEffect {
        lock.withLock {
            if registered.insert(ObjectIdentifier(unit)).inserted {
                AUAudioUnit.registerSubclass(unit, as: unit.component, name: unit.displayName, version: 1)
            }
        }
        return AVAudioUnitEffect(audioComponentDescription: unit.component)
    }
}

extension AudioUnitFanout where Node == AVAudioUnitEffect {
    /// Nodes hosting one of NullPlayer's own units, configured through the unit: every node is made
    /// here, so its unit is always a `Unit`.
    convenience init<Unit: AUAudioUnit>(unitNode makeNode: @escaping () -> AVAudioUnitEffect,
                                        configure: @escaping (Unit) -> Void) {
        self.init(makeNode: makeNode) { configure($0.auAudioUnit as! Unit) }
    }
}
