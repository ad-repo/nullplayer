import AppKit
import SceneKit

/// **Hoops**: toss a marble down through the hoop, which then moves.
final class HoopsGame: MarbleGame {
    /// Let go nearer than this, a marble was put in, not tossed.
    static let leastToss: CGFloat = 150
    /// The effects have their time before it goes.
    private static let moveDelay = GameEffects.length

    let node = SCNNode()
    private(set) var score = 0
    /// The hoop's middle; nil until the first frame, which has the marbles to keep clear of.
    private(set) var hoop: CGPoint?
    /// Half its width inside, by the largest marble's radius, whatever the marble size. 2 was too hard in playtesting.
    var halfWidth: CGFloat { radius * 3.5 }

    private struct Toss {
        let start: CGPoint
        var isBanked = false
    }

    /// The rim, the net and the rim's ends; the net alone.
    private let stand = SCNNode(), effects: GameEffects
    private var rim = SCNNode(), net = SCNNode()
    private let isCalm: Bool
    private let size: CGSize
    private var radius: CGFloat
    private var pipe: CGFloat { max(radius * 0.11, 3) }
    private var tosses: [Int: Toss] = [:]
    /// Each marble's last place, and how far it went to it in free flight.
    private var last: [Int: (place: CGPoint, move: CGVector)] = [:]
    private var untilMove: TimeInterval?

    init(size: CGSize, radius: CGFloat, isCalm: Bool = false) {
        self.size = size
        self.radius = radius
        self.isCalm = isCalm
        effects = GameEffects(size: size, isCalm: isCalm)
        node.addChildNode(stand)
        node.addChildNode(effects.node)
    }

    func toss(_ index: Int, from place: CGPoint) { tosses[index] = Toss(start: place) }

    func resize(radius: CGFloat) {
        self.radius = radius
        // The marbles were moved by the resize: no crossing may be counted from where they were.
        last = [:]
        guard let hoop else { return }
        let x = columns, y = rows
        build(at: CGPoint(x: min(max(hoop.x, x.lowerBound), x.upperBound), y: min(max(hoop.y, y.lowerBound), y.upperBound)))
    }

    func step(_ marbles: [GameMarble], elapsed: TimeInterval) -> (award: String?, isBusy: Bool) {
        if hoop == nil { move(clearOf: marbles) }
        var points = 0, isBanked = false, isClean = false
        for (index, marble) in marbles.enumerated() {
            let before = last[index]
            guard !marble.isHeld else {
                tosses[index] = nil
                last[index] = (marble.centre, .zero)
                continue
            }
            guard let before else {
                // Nothing to measure from after a resize: this frame scores nothing, and the toss goes on.
                last[index] = (marble.centre, .zero)
                continue
            }
            let move = CGVector(dx: marble.centre.x - before.place.x, dy: marble.centre.y - before.place.y)
            last[index] = (marble.centre, move)
            if GameGeometry.bounces(before: before.move, after: move, at: before.place, radius: marble.radius, in: size) { tosses[index]?.isBanked = true }
            guard let toss = tosses[index], let hoop, untilMove == nil,
                  GameGeometry.crossesHoop(from: before.place, to: marble.centre, hoop: hoop, halfWidth: halfWidth),
                  hypot(toss.start.x - hoop.x, toss.start.y - hoop.y) >= Self.leastToss else { continue }
            points += toss.isBanked ? 200 : 100
            // Clear of the rim's ends.
            isClean = isClean || abs(marble.centre.x - hoop.x) < halfWidth - marble.radius
            isBanked = isBanked || toss.isBanked
            tosses[index] = nil
        }
        let words = isBanked ? "BANK SHOT!" : isClean ? "SWISH!" : "BASKET!"
        if points > 0 {
            score += points
            celebrate(words, points: points, isBanked: isBanked)
            untilMove = Self.moveDelay
        } else if let left = untilMove {
            untilMove = left > elapsed ? left - elapsed : nil
            if untilMove == nil { move(clearOf: marbles) }
        }
        return (points > 0 ? "+\(points) \(words)" : nil, untilMove != nil)
    }

    /// Room for a marble to fall between the hoop and the wall.
    private var columns: ClosedRange<CGFloat> {
        let margin = halfWidth + pipe * 2 + radius * 2.4
        return GameGeometry.range(margin, size.width - margin)
    }

    private var rows: ClosedRange<CGFloat> { GameGeometry.range(size.height * 0.35, size.height * 0.55) }

    private func move(clearOf marbles: [GameMarble]) {
        let old = hoop, reach = halfWidth + pipe * 2
        build(at: GameGeometry.place(x: columns, y: rows) { place in
            let farFromOld = (old.map { hypot($0.x - place.x, $0.y - place.y) > 200 }) ?? true
            let clearOfMarbles = marbles.allSatisfy { hypot($0.centre.x - place.x, $0.centre.y - place.y) > reach + $0.radius }
            return farFromOld && clearOfMarbles
        })
        stand.opacity = 0
        stand.runAction(.fadeIn(duration: 0.15))
        guard !isCalm else { return }
        rim.scale = SCNVector3(0.1, 0.1, 0.1)
        rim.runAction(.sequence([.scale(to: 1.15, duration: 0.16), .scale(to: 1, duration: 0.1)]))
    }

    private func celebrate(_ words: String, points: Int, isBanked: Bool) {
        guard let hoop else { return }
        let gold = NSColor.systemYellow, hot = NSColor(srgbRed: 1, green: 0.45, blue: 0.1, alpha: 1)
        effects.shock(at: hoop, radius: halfWidth * (isBanked ? 2.4 : 1.8), colour: isBanked ? gold : .white)
        effects.rush(at: hoop, halfWidth: halfWidth, colour: .white)
        effects.sparks(at: hoop, count: isBanked ? 44 : 26, speed: isBanked ? 1700 : 1350, dot: 11, colours: [gold, hot, .white], upwards: true)
        effects.shout(words, at: CGPoint(x: hoop.x, y: hoop.y + halfWidth * 0.9 + 50), height: isBanked ? 64 : 56, colour: isBanked ? gold : .white)
        effects.shout("+\(points)", at: CGPoint(x: hoop.x, y: hoop.y + halfWidth * 0.9 - 20), height: 40, colour: hot)
        guard !isCalm else { return }
        // The net is dragged down by the marble and whips back; the rim gives and springs.
        // Each stretch starts where the last ended (width, then length; the depth goes with the width).
        func stretch(from: CGSize, to: CGSize, time: TimeInterval) -> SCNAction {
            .customAction(duration: time) { node, now in
                let share = now / time, ease = share * (2 - share)
                let wide = from.width + (to.width - from.width) * ease
                node.scale = SCNVector3(wide, from.height + (to.height - from.height) * ease, wide)
            }
        }
        let stretches = [CGSize(width: 0.72, height: 1.75), CGSize(width: 1.18, height: 0.6), CGSize(width: 0.92, height: 1.25),
                         CGSize(width: 1.04, height: 0.92), CGSize(width: 1, height: 1)]
        let times: [TimeInterval] = [0.13, 0.12, 0.11, 0.1, 0.1]
        var from = CGSize(width: 1, height: 1)
        var steps: [SCNAction] = []
        for (to, time) in zip(stretches, times) {
            steps.append(stretch(from: from, to: to, time: time))
            from = to
        }
        self.net.runAction(.sequence(steps))
        rim.runAction(.sequence([.moveBy(x: 0, y: -0.14, z: 0, duration: 0.07), .moveBy(x: 0, y: 0.2, z: 0, duration: 0.09), .moveBy(x: 0, y: -0.06, z: 0, duration: 0.08)]))
    }

    /// Built anew each time: a body that is moved there in one step would hit what it meets as hard as it went.
    private func build(at place: CGPoint) {
        hoop = place
        stand.childNodes.forEach { $0.removeFromParentNode() }
        let scale = MarbleWorld.scale
        let middle = SCNVector3(place.x / scale, place.y / scale, 0), pipe = pipe / scale, half = halfWidth / scale

        // Around the plane the marbles move in, and leaning to the viewer: they fall behind its front and before its back.
        let ring = SCNTorus(ringRadius: half + pipe, pipeRadius: pipe)
        ring.ringSegmentCount = 96
        ring.materials = [Self.rim]
        rim = SCNNode(geometry: ring)
        rim.position = middle
        rim.eulerAngles.x = 0.3
        stand.addChildNode(rim)

        let depth = half * 0.8
        let cone = SCNCone(topRadius: half + pipe, bottomRadius: half * 0.72, height: depth)
        cone.radialSegmentCount = 64
        cone.materials = [Self.net, Self.nothing, Self.nothing]
        net = SCNNode(geometry: cone)
        // It hangs, and so stretches, from the rim.
        net.pivot = SCNMatrix4MakeTranslation(0, depth / 2, 0)
        rim.addChildNode(net)

        // The physics has the marbles in one plane, where a hoop is its two ends.
        for side in [-1, 1] as [CGFloat] {
            let end = SCNNode()
            end.position = SCNVector3(middle.x + side * (half + pipe), middle.y, 0)
            let body = SCNPhysicsBody(type: .static, shape: SCNPhysicsShape(geometry: SCNSphere(radius: pipe)))
            // Nearly dead: a marble that hits the rim tends to drop in, not to spring away.
            body.restitution = 0.15
            body.friction = 0.2
            end.physicsBody = body
            stand.addChildNode(end)
        }
    }

    private static let rim: SCNMaterial = {
        let material = SCNMaterial()
        material.lightingModel = .physicallyBased
        material.diffuse.contents = NSColor(red: 1, green: 0.32, blue: 0.05, alpha: 1)
        material.roughness.contents = 0.35
        material.metalness.contents = 0
        // The studio alone leaves it brown.
        material.emission.contents = NSColor(red: 0.75, green: 0.2, blue: 0.02, alpha: 1)
        return material
    }()

    private static let net: SCNMaterial = {
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.diffuse.contents = mesh
        material.diffuse.wrapS = .repeat
        material.diffuse.wrapT = .repeat
        material.diffuse.contentsTransform = SCNMatrix4MakeScale(14, 4, 1)
        material.isDoubleSided = true
        material.writesToDepthBuffer = false
        return material
    }()

    /// One diamond of the net: white cord with a dark edge, to be seen on any desktop.
    private static let mesh: CGImage? = {
        let side: CGFloat = 64
        guard let context = CGContext(data: nil, width: Int(side), height: Int(side), bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        for (width, colour) in [(11, NSColor(white: 0, alpha: 0.35)), (6, NSColor(white: 1, alpha: 1))] as [(CGFloat, NSColor)] {
            context.setStrokeColor(colour.cgColor)
            context.setLineWidth(width)
            // Past the corners, so the cords meet from one tile to the next.
            context.strokeLineSegments(between: [CGPoint(x: -side, y: -side), CGPoint(x: side * 2, y: side * 2),
                                                 CGPoint(x: -side, y: side * 2), CGPoint(x: side * 2, y: -side)])
        }
        return context.makeImage()
    }()

    /// The cone's two ends.
    private static let nothing: SCNMaterial = {
        let material = SCNMaterial()
        material.colorBufferWriteMask = []
        material.writesToDepthBuffer = false
        return material
    }()
}
