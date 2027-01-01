import CoreGraphics
import Foundation

/// Which nodes can be bounded from the tree alone: whether one paints with one drawing, which of its properties
/// move what it paints, and where a turned, blurred or shadowed node paints (`layerArea` bounds its layer by these).
extension PlexampRenderer {
    static func sets(_ node: PlexampNode, _ key: String) -> Bool {
        node.properties[key] != nil || node.blocks.values.contains { $0[key] != nil }
    }

    /// Whether a node with nothing in it paints with one drawing: a filled box, a picture or a shader's result.
    static func paintsOnce(_ node: PlexampNode) -> Bool {
        guard ["box", "art", "shader"].contains(node.type), node.children.isEmpty,
              !sets(node, "stroke"), !sets(node, "backdropBlur") else { return false }
        return node.type == "box" || !sets(node, "fill")
    }

    /// Whether a node's shadow takes the node along as it falls: one that paints with a single drawing, a fill or a stroke or an
    /// icon, and blends with nothing. Art, a shader, a slider and a group cast theirs apart (measured in Plexamp 5.1.0-beta.6,
    /// `probes/shadow.json` and `probes/knobs.json`).
    static func fallsWithShadow(_ node: PlexampNode) -> Bool {
        guard node.children.isEmpty, !sets(node, "blend"), !sets(node, "backdropBlur") else { return false }
        let paints = ["fill", "stroke"].filter { sets(node, $0) }.count
        switch node.type {
        case "text", "icon", "spinner": return paints == 0
        case "box": return paints == 1
        case "path": return paints <= 1
        case "button": return !["shuffle", "repeat"].contains(node.properties["action"] as? String) && paints + (sets(node, "icon") ? 1 : 0) == 1
        default: return false
        }
    }

    /// Whether a `particles` node paints its particles and nothing else.
    static func onlyParticles(_ node: PlexampNode) -> Bool {
        node.children.isEmpty && !["fill", "stroke", "blur", "backdropBlur"].contains { sets(node, $0) }
    }

    static let movers: Set<String> = ["translateX", "translateY", "rotate", "scale", "rotateX", "rotateY", "animate", "shadow", "blur"]

    /// Where a node that turns, blurs or casts a shadow paints, from `area` unturned: every angle's circle about its centre, so the
    /// bound holds whatever the angle is as the node is drawn. Nil when it can't be told from the tree: an entrance's
    /// slide, a blur, a shadow or a perspective worked out by an expression, or a turn that comes near the eye.
    static func spread(_ area: CGRect, _ m: PlexampSceneNode) -> CGRect? {
        let node = m.node, blocks = Array(node.blocks.values)
        func has(_ key: String) -> Bool { sets(node, key) }
        /// The widest `key` is in any state, 0 unset; nil when an expression works it out.
        func widest(_ key: String) -> CGFloat? {
            let raw = ([node.properties[key]] + blocks.map { $0[key] }).compactMap { $0 }
            let numbers = raw.compactMap { ($0 as? NSNumber).map { CGFloat(abs($0.doubleValue)) } }
            return numbers.count == raw.count ? numbers.max() ?? 0 : nil
        }
        guard !has("animate"), let blur = widest("blur") else { return nil }
        // Three sigmas of its blur, then its shadow's: that blur twice over, and the offset.
        var reach = blur * 3
        if has("shadow") {
            guard let spread = widest("shadowBlur"), let x = widest("shadowX"), let y = widest("shadowY") else { return nil }
            reach += spread * 2 + x + y
        }
        let area = area.insetBy(dx: -reach, dy: -reach)
        let turns = has("rotateX") || has("rotateY")
        guard turns || has("rotate") else { return area }
        let c = CGPoint(x: m.frame.midX, y: m.frame.midY)
        // Drawn `stretch` times wider before it turns; an expression's is not known from the tree.
        guard let stretch = turns ? widest("stretch") : 1 else { return nil }
        var radius = hypot(max(abs(area.minX - c.x), abs(area.maxX - c.x)) * max(1, stretch), max(abs(area.minY - c.y), abs(area.maxY - c.y)))
        if turns {
            let raw = node.properties["perspective"]
            guard !blocks.contains(where: { $0["perspective"] != nil }),
                  let eye = raw == nil ? PlexampPerspective.defaultEye : (raw as? NSNumber)?.doubleValue, radius <= eye / 2 else { return nil }
            // The nearest a point comes to the eye is its distance from the centre (`PlexampPerspective.project`).
            radius *= eye / (eye - radius)
        }
        return CGRect(x: c.x - radius, y: c.y - radius, width: radius * 2, height: radius * 2)
    }
}
