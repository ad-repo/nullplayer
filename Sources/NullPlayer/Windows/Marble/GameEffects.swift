import AppKit
import SceneKit

/// The games' lettering: Silkscreen, the pixel font the app comes with.
enum ArcadeFont {
    private static let descriptor: CTFontDescriptor? = BundleHelper.url(forResource: "Silkscreen-Regular", withExtension: "ttf", subdirectory: "Fonts")
        .flatMap { CTFontManagerCreateFontDescriptorsFromURL($0 as CFURL) as? [CTFontDescriptor] }?.first

    /// Its pixels are whole at multiples of 8.
    static func font(_ size: CGFloat) -> NSFont {
        descriptor.map { CTFontCreateWithFontDescriptor($0, size, nil) as NSFont } ?? .monospacedSystemFont(ofSize: size, weight: .heavy)
    }
}

/// What a score sets off: sparks, a shock ring and words that jump up. Each piece takes itself away within `length`. Render thread only; in points.
final class GameEffects {
    static let length: TimeInterval = 0.9

    let node = SCNNode()
    private let size: CGSize
    /// Reduce Motion: the words only, and they stand still.
    private let isCalm: Bool

    init(size: CGSize, isCalm: Bool) {
        self.size = size
        self.isCalm = isCalm
    }

    /// Sparks that fly from `centre` and fall, the fastest at `speed` points a second, towards every side or only upwards.
    func sparks(at centre: CGPoint, count: Int, speed: CGFloat, dot: CGFloat, colours: [NSColor], upwards: Bool = false) {
        guard !isCalm else { return }
        for index in 0..<count {
            let spark = plane(dot * .random(in: 0.6...1.4), colour: colours[index % colours.count])
            let way = upwards ? CGFloat.random(in: 0.2 * .pi...0.8 * .pi) : 2 * .pi * CGFloat(index) / CGFloat(count) + .random(in: -0.2...0.2)
            let pace = speed * .random(in: 0.45...1), vx = cos(way) * pace, vy = sin(way) * pace
            let length = Self.length * .random(in: 0.6...1)
            let z = CGFloat.random(in: 3...3.5)
            spark.position = place(centre, z)
            spark.runAction(.sequence([.customAction(duration: length) { [weak self] node, time in
                guard let self else { return }
                node.position = self.place(CGPoint(x: centre.x + vx * time, y: centre.y + vy * time - 900 * time * time), z)
                node.eulerAngles.z = time * 9
                node.opacity = 1 - pow(time / length, 3)
            }, .removeFromParentNode()]))
            node.addChildNode(spark)
        }
    }

    /// A ring that goes out from `centre` to `radius`.
    func shock(at centre: CGPoint, radius: CGFloat, colour: NSColor) {
        guard !isCalm else { return }
        let ring = plane(radius * 2, colour: colour, picture: Self.ring)
        ring.position = place(centre, 2.8)
        ring.scale = SCNVector3(0.25, 0.25, 1)
        let out = SCNAction.group([.scale(to: 1, duration: 0.35), .fadeOut(duration: 0.35)])
        out.timingMode = .easeOut
        ring.runAction(.sequence([out, .removeFromParentNode()]))
        node.addChildNode(ring)
    }

    /// Streaks that rush down through a hoop at `centre`.
    func rush(at centre: CGPoint, halfWidth: CGFloat, colour: NSColor) {
        guard !isCalm else { return }
        for index in 0..<9 {
            let streak = plane(1, colour: colour)
            streak.scale = SCNVector3(0.04, halfWidth * .random(in: 0.5...1.1) / MarbleWorld.scale, 1)
            let x = centre.x + halfWidth * 0.8 * (CGFloat(index) / 4 - 1)
            streak.position = place(CGPoint(x: x, y: centre.y + halfWidth * 0.7), 2.6)
            streak.opacity = 0
            let fall = SCNAction.move(to: place(CGPoint(x: centre.x + (x - centre.x) * 0.6, y: centre.y - halfWidth * 1.8), 2.6), duration: 0.32)
            fall.timingMode = .easeIn
            streak.runAction(.sequence([.wait(duration: .random(in: 0...0.12)), .fadeOpacity(to: 0.85, duration: 0.02),
                                        .group([fall, .sequence([.wait(duration: 0.16), .fadeOut(duration: 0.16)])]), .removeFromParentNode()]))
            node.addChildNode(streak)
        }
    }

    /// Words that jump up at `centre`, blink and go. `height` is the letters', best a multiple of 8.
    func shout(_ words: String, at centre: CGPoint, height: CGFloat, colour: NSColor) {
        guard let picture = Self.lettering(words, height: height, colour: colour) else { return }
        let width = CGFloat(picture.width) / 2, tall = CGFloat(picture.height) / 2
        let sign = plane(1, colour: .white, picture: picture)
        (sign.geometry as? SCNPlane)?.width = width / MarbleWorld.scale
        (sign.geometry as? SCNPlane)?.height = tall / MarbleWorld.scale
        // On the screen, and below the scoreboard.
        let x = GameGeometry.range(width / 2, size.width - width / 2), y = GameGeometry.range(tall / 2, size.height - MarbleScoreboard.height - tall / 2)
        let spot = CGPoint(x: min(max(centre.x, x.lowerBound), x.upperBound), y: min(max(centre.y, y.lowerBound), y.upperBound))
        sign.position = place(spot, 4)
        if isCalm {
            sign.runAction(.sequence([.wait(duration: Self.length), .removeFromParentNode()]))
        } else {
            sign.scale = SCNVector3(0.2, 0.2, 1)
            let jump = SCNAction.sequence([.scale(to: 1.35, duration: 0.1), .scale(to: 0.92, duration: 0.07), .scale(to: 1, duration: 0.05)])
            let blink = SCNAction.repeat(.sequence([.fadeOpacity(to: 0.25, duration: 0.05), .fadeOpacity(to: 1, duration: 0.05)]), count: 3)
            let rise = SCNAction.moveBy(x: 0, y: 0.35, z: 0, duration: Self.length)
            rise.timingMode = .easeOut
            sign.runAction(.sequence([.group([rise, .sequence([jump, .wait(duration: 0.28), blink])]), .removeFromParentNode()]))
        }
        node.addChildNode(sign)
    }

    private func place(_ point: CGPoint, _ z: CGFloat) -> SCNVector3 { SCNVector3(point.x / MarbleWorld.scale, point.y / MarbleWorld.scale, z) }

    private func plane(_ side: CGFloat, colour: NSColor, picture: CGImage? = nil) -> SCNNode {
        let length = side == 1 ? 1 : side / MarbleWorld.scale
        let shape = SCNPlane(width: length, height: length), material = SCNMaterial()
        material.lightingModel = .constant
        material.diffuse.contents = picture ?? colour
        if picture != nil { material.multiply.contents = colour }
        material.writesToDepthBuffer = false
        shape.materials = [material]
        return SCNNode(geometry: shape)
    }

    private static func canvas(_ width: Int, _ height: Int, draw: (CGContext) -> Void) -> CGImage? {
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        draw(context)
        return context.makeImage()
    }

    private static let ring = canvas(256, 256) { context in
        context.setStrokeColor(.white)
        context.setLineWidth(14)
        context.strokeEllipse(in: CGRect(x: 8, y: 8, width: 240, height: 240))
    }

    /// The words at two pixels a point, with the dark drop an arcade gives them: read on any desktop.
    private static func lettering(_ words: String, height: CGFloat, colour: NSColor) -> CGImage? {
        let font = ArcadeFont.font(height * 2), step = height / 4
        func line(_ colour: NSColor) -> CTLine {
            CTLineCreateWithAttributedString(NSAttributedString(string: words, attributes: [.font: font, .foregroundColor: colour]))
        }
        let front = line(colour), back = line(.black), width = CTLineGetTypographicBounds(front, nil, nil, nil)
        let low = -font.descender + step
        return canvas(Int(width + step * 3), Int(font.ascender + low + step * 2)) { context in
            for (dx, dy) in [(-1, 0), (1, 0), (0, -1), (0, 1), (1, -1), (2, -2)] as [(CGFloat, CGFloat)] {
                context.textPosition = CGPoint(x: step + dx * step / 2, y: low + dy * step / 2)
                CTLineDraw(back, context)
            }
            context.textPosition = CGPoint(x: step, y: low)
            CTLineDraw(front, context)
        }
    }
}
