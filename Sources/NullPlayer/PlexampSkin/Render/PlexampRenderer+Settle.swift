import CoreGraphics
import Foundation

/// What a `feedback` node with `settle` read for a frame: while it stays the same, nothing the node reads has changed.
struct PlexampSettleReading: Equatable {
    struct Part: Equatable {
        let frame: CGRect
        let words: String
        let entry: PlexampValue?
        /// The picture an `art` draws: a row's artist's arrives after the row has settled, with nothing else to show it.
        let picture: ObjectIdentifier?
    }
    let values: [PlexampValue]
    let parts: [Part]
    let cover: ObjectIdentifier?, artist: ObjectIdentifier?
}

/// skins.md § `feedback`: `settle: 3` holds its last frame once 3 seconds have passed since anything it reads last changed.
extension PlexampRenderer {
    /// Whether `n` holds its last frame now.
    func isSettled(_ n: PlexampSceneNode, key: String) -> Bool {
        guard let seconds = num(n, "settle"), seconds > 0 else { return false }
        let names = effects.settleNames[ObjectIdentifier(n.node)] ?? settleNames(n.node)
        effects.settleNames[ObjectIdentifier(n.node)] = names
        var parts: [PlexampSettleReading.Part] = []
        func add(_ m: PlexampSceneNode) {
            bind(m)
            parts.append(.init(frame: m.frame, words: m.textWords, entry: m.entry, picture: m.node.type == "art" ? artImage(m).map(ObjectIdentifier.init) : nil))
            m.children.forEach(add)
        }
        let enclosing = (machine.externals["item"], machine.externals["self"])
        add(n)
        (machine.externals["item"], machine.externals["self"]) = enclosing
        let reading = PlexampSettleReading(values: names.map { machine[$0] }, parts: parts, cover: content.cover.map(ObjectIdentifier.init),
                                           artist: content.artistCover.map(ObjectIdentifier.init))
        let now = machine.inputs["realTime"].number
        guard let last = effects.settling[key], last.reading == reading, last.since <= now else {
            effects.settling[key] = (reading, now)
            return false
        }
        return now - last.since >= seconds
    }

    /// The variables and inputs that `node`, what is in it, its shaders and the functions they call mention.
    private func settleNames(_ node: PlexampNode) -> [String] {
        var found: Set<String> = [], isSeen: Set<String> = []
        func scan(_ text: String, _ pattern: String) {
            for match in text.matches(of: try! Regex(pattern, as: (Substring, Substring).self)) { take(String(match.output.1)) }
        }
        func take(_ name: String) {
            guard isSeen.insert(name).inserted else { return }
            if machine.binding(for: name) != nil { found.insert(name) }
            if let function = machine.functionSources[name] { scan("\(function.body)", #"name\("(\w+)""#) }
        }
        func walk(_ v: Any) {
            switch v {
            case let s as String:
                scan(s, #"\b([A-Za-z_]\w*)"#)
                if let source = skin.package.shaders[s] { scan(source, #"\b([A-Za-z_]\w*)"#) }
            case let d as [String: Any]: d.values.forEach(walk)
            case let a as [Any]: a.forEach(walk)
            default: break
            }
        }
        node.visit { n in
            Self.drawnInputs(n).forEach(take)
            walk([n.properties, n.blocks, n.when])
        }
        return found.sorted()
    }

    /// The inputs a built-in node draws with that none of its properties names (`PlexampRenderer+Controls`).
    private static func drawnInputs(_ n: PlexampNode) -> [String] {
        switch n.type {
        case "seek": return ["progress"]
        case "seekprint": return ["progress", "seekprint"]
        case "volume": return ["volume"]
        case "rating": return ["rating", "ratingStyle"]
        case "spectrum": return ["spectrum", "peaks"]
        case "spinner": return ["dark", "realTime"]
        case "button":
            switch n.properties["action"] as? String {
            case "shuffle": return ["shuffled"]
            case "repeat": return ["repeat"]
            default: return []
            }
        default: return []
        }
    }
}
