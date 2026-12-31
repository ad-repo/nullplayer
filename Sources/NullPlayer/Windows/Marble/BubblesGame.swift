import AppKit
import SceneKit

/// **Bubble Pop**: toss a marble through the drifting bubbles. Each one more in the same toss is worth one more.
final class BubblesGame: MarbleGame {
    private static let count = 6
    private static let regrowth: TimeInterval = 1.5

    struct Bubble {
        let node: SCNNode
        /// As a share of the largest marble's radius.
        let share: CGFloat
        var centre = CGPoint.zero
        var velocity = CGVector.zero
        /// Until it is there again; nil while it is.
        var wait: TimeInterval? = 0
    }

    let node = SCNNode()
    private let effects: GameEffects
    private let isCalm: Bool
    private(set) var score = 0
    private(set) var bubbles: [Bubble]
    private let size: CGSize
    private var radius: CGFloat
    /// The bubbles each marble has popped since it was tossed; none for one that was not.
    private var pops: [Int: Int] = [:]
    private var last: [Int: CGPoint] = [:]

    init(size: CGSize, radius: CGFloat, isCalm: Bool = false) {
        effects = GameEffects(size: size, isCalm: isCalm)
        self.isCalm = isCalm
        self.size = size
        self.radius = radius
        bubbles = (0..<Self.count).map { index in
            // Behind the marbles, and none on another's plane.
            let bubble = SCNNode(geometry: SCNPlane(width: 1, height: 1))
            bubble.position.z = -2.5 - CGFloat(index) * 0.1
            bubble.geometry?.materials = [Self.soap]
            bubble.isHidden = true
            return Bubble(node: bubble, share: 0.8 + 0.4 * CGFloat(index) / CGFloat(Self.count - 1))
        }
        bubbles.forEach { node.addChildNode($0.node) }
        node.addChildNode(effects.node)
        fit()
    }

    func radius(of bubble: Bubble) -> CGFloat { radius * bubble.share }

    func toss(_ index: Int, from place: CGPoint) {
        pops[index] = 0
        last[index] = place
    }

    func resize(radius: CGFloat) {
        self.radius = radius
        fit()
        // The marbles were moved by the resize: no sweep may run from where they were.
        last = [:]
        // A bubble that is up stays on the screen at its new size, as drift would not bring it back while the marbles rest.
        for index in bubbles.indices where bubbles[index].wait == nil {
            let r = self.radius(of: bubbles[index]), x = columns(r), y = rows(r), c = bubbles[index].centre
            bubbles[index].centre = CGPoint(x: min(max(c.x, x.lowerBound), x.upperBound), y: min(max(c.y, y.lowerBound), y.upperBound))
            put(bubbles[index])
        }
    }

    private func fit() {
        for bubble in bubbles {
            let plane = bubble.node.geometry as? SCNPlane, side = radius(of: bubble) * 2 / MarbleWorld.scale
            plane?.width = side
            plane?.height = side
        }
    }

    func step(_ marbles: [GameMarble], elapsed: TimeInterval) -> (award: String?, isBusy: Bool) {
        let before = bubbles.map(\.centre), wasUp = bubbles.map { $0.wait == nil }
        for index in bubbles.indices { drift(index, clearOf: marbles, elapsed: elapsed) }
        var points = 0, longest = 0
        for (index, marble) in marbles.enumerated() {
            let start = last[index] ?? marble.centre
            last[index] = marble.centre
            if marble.isHeld { pops[index] = nil }
            // One that lies still hits nothing, whatever drifts onto it.
            guard var popped = pops[index], hypot(marble.centre.x - start.x, marble.centre.y - start.y) > 0.2 else { continue }
            // A bubble that regrew this frame was not there for the way, so it is hit from the next frame.
            for hit in bubbles.indices where bubbles[hit].wait == nil && wasUp[hit] {
                // The way is the marble's against the bubble's, both as they moved this frame.
                let centre = bubbles[hit].centre, was = before[hit]
                let reach = radius(of: bubbles[hit]) + marble.radius
                let from = CGPoint(x: start.x - was.x, y: start.y - was.y), to = CGPoint(x: marble.centre.x - centre.x, y: marble.centre.y - centre.y)
                guard GameGeometry.hitsBubble(from: from, to: to, centre: .zero, reach: reach) else { continue }
                popped += 1
                pop(hit, combo: popped)
                points += popped * 100
                longest = max(longest, popped)
            }
            pops[index] = popped
        }
        score += points
        // Drifting is not being busy: the bubbles stand still once the marbles do, and the drawing pauses.
        return (points > 0 ? "+\(points) \(longest > 1 ? "COMBO x\(longest)!" : "POP!")" : nil, bubbles.contains { $0.wait != nil })
    }

    private func drift(_ index: Int, clearOf marbles: [GameMarble], elapsed: TimeInterval) {
        if let wait = bubbles[index].wait {
            bubbles[index].wait = wait - elapsed
            if wait <= elapsed { grow(index, clearOf: marbles) }
            return
        }
        var bubble = bubbles[index]
        let r = radius(of: bubble), x = columns(r), y = rows(r)
        bubble.centre.x += bubble.velocity.dx * elapsed
        bubble.centre.y += bubble.velocity.dy * elapsed
        // Turned back by where it is, not flipped: a resize may leave it well outside.
        if bubble.centre.x < x.lowerBound { bubble.velocity.dx = abs(bubble.velocity.dx) }
        if bubble.centre.x > x.upperBound { bubble.velocity.dx = -abs(bubble.velocity.dx) }
        if bubble.centre.y < y.lowerBound { bubble.velocity.dy = abs(bubble.velocity.dy) }
        if bubble.centre.y > y.upperBound { bubble.velocity.dy = -abs(bubble.velocity.dy) }
        bubbles[index] = bubble
        put(bubble)
    }

    private func columns(_ r: CGFloat) -> ClosedRange<CGFloat> { GameGeometry.range(r, size.width - r) }
    private func rows(_ r: CGFloat) -> ClosedRange<CGFloat> { GameGeometry.range(size.height * 0.35 + r, size.height - r) }

    private func put(_ bubble: Bubble) {
        bubble.node.position = SCNVector3(bubble.centre.x / MarbleWorld.scale, bubble.centre.y / MarbleWorld.scale, bubble.node.position.z)
    }

    private func grow(_ index: Int, clearOf marbles: [GameMarble]) {
        let r = radius(of: bubbles[index])
        let others = bubbles.filter { $0.wait == nil }.map { ($0.centre, radius(of: $0)) } + marbles.map { ($0.centre, $0.radius) }
        bubbles[index].wait = nil
        bubbles[index].centre = GameGeometry.place(x: columns(r), y: rows(r)) { place in
            others.allSatisfy { hypot($0.0.x - place.x, $0.0.y - place.y) > $0.1 + r + 10 }
        }
        let way = CGFloat.random(in: 0..<2 * .pi), speed = CGFloat.random(in: 18...40)
        bubbles[index].velocity = CGVector(dx: cos(way) * speed, dy: sin(way) * speed)
        put(bubbles[index])
        let shown = bubbles[index].node
        shown.removeAllActions()
        shown.isHidden = false
        shown.opacity = 1
        if isCalm {
            shown.scale = SCNVector3(1, 1, 1)
        } else {
            shown.scale = SCNVector3(0.01, 0.01, 1)
            shown.runAction(.scale(to: 1, duration: 0.25))
        }
    }

    /// The `combo`th of its toss: each is louder than the one before.
    private func pop(_ index: Int, combo: Int) {
        let centre = bubbles[index].centre, r = radius(of: bubbles[index]), rank = min(combo, 6)
        let colour = Self.heat[rank - 1]
        effects.shock(at: centre, radius: r * (2 + 0.35 * CGFloat(rank)), colour: colour)
        effects.sparks(at: centre, count: 16 + rank * 6, speed: 380 + 90 * CGFloat(rank), dot: 9, colours: [.white, colour, .systemPink, .systemTeal])
        effects.shout("+\(combo * 100)", at: centre, height: 24 + 8 * CGFloat(rank), colour: colour)
        // Under the points where the scoreboard leaves no room over them.
        let isHigh = centre.y > size.height - MarbleScoreboard.height - 120
        if combo > 1 { effects.shout("COMBO x\(combo)!", at: CGPoint(x: centre.x, y: centre.y + (isHigh ? -110 : 66)), height: 24 + 8 * CGFloat(rank), colour: .white) }
        bubbles[index].wait = Self.regrowth
        let shown = bubbles[index].node
        shown.removeAllActions()
        if isCalm {
            shown.isHidden = true
        } else {
            shown.runAction(.group([.scale(to: 1.4, duration: 0.15), .fadeOut(duration: 0.15)]))
        }
    }

    private static let heat: [NSColor] = [.cyan, .green, .yellow, .orange, NSColor(srgbRed: 1, green: 0.3, blue: 0.2, alpha: 1), .magenta]

    private static let soap: SCNMaterial = {
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.diffuse.contents = picture
        material.writesToDepthBuffer = false
        return material
    }()

    /// A film that is clear in the middle and coloured to the rim, with a window's light on it.
    private static let picture: CGImage? = {
        let side = 256, space = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        func glow(_ colours: [NSColor], _ stops: [CGFloat], at centre: CGPoint, radius: CGFloat) {
            guard let gradient = CGGradient(colorsSpace: space, colors: colours.map(\.cgColor) as CFArray, locations: stops) else { return }
            context.drawRadialGradient(gradient, startCenter: centre, startRadius: 0, endCenter: centre, endRadius: radius, options: [])
        }
        func film(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ alpha: CGFloat) -> NSColor { NSColor(deviceRed: red, green: green, blue: blue, alpha: alpha) }
        glow([film(0.7, 0.9, 1, 0.08), film(0.7, 0.9, 1, 0.14), film(0.45, 0.85, 1, 0.45), film(1, 0.55, 0.9, 0.7), film(1, 1, 1, 0.95), film(1, 1, 1, 0)],
             [0, 0.6, 0.82, 0.91, 0.965, 1], at: CGPoint(x: 128, y: 128), radius: 127)
        glow([film(1, 1, 1, 0.95), film(1, 1, 1, 0)], [0, 1], at: CGPoint(x: 86, y: 176), radius: 30)
        glow([film(1, 1, 1, 0.5), film(1, 1, 1, 0)], [0, 1], at: CGPoint(x: 172, y: 78), radius: 18)
        return context.makeImage()
    }()
}
