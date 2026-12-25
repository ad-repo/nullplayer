import CoreGraphics
import Foundation
import simd

/// How big a skin is laid out for a window, and how much it is then scaled (`skins.md` § `scale`, `fit`).
struct PlexampSkinMetrics {
    /// The skin's own size, in its points.
    var layoutSize: CGSize
    /// Window points per skin point.
    var scale: Double

    static func compute(_ json: [String: Any], window: CGSize) -> PlexampSkinMetrics {
        let w = max(Double(window.width), 1), h = max(Double(window.height), 1)
        if let fit = json["fit"] as? [NSNumber], fit.count == 2 {
            let fw = fit[0].doubleValue, fh = fit[1].doubleValue
            let s = min(w / fw, h / fh)
            return PlexampSkinMetrics(layoutSize: CGSize(width: w / s, height: h / s), scale: s)
        }
        if json["scale"] as? Bool == false { return PlexampSkinMetrics(layoutSize: window, scale: 1) }
        let config = (json["scale"] as? [String: Any]) ?? [:]
        func value(_ k: String, _ d: Double) -> Double { (config[k] as? NSNumber)?.doubleValue ?? d }
        let reference = value("reference", 600), maxScale = value("max", 2.5)
        let below = value("below", 360), minScale = value("min", 0.75)
        let belowLong = value("belowLong", below * 16 / 9)
        let shorter = min(w, h), longer = max(w, h)
        var s = 1.0
        if shorter > reference {
            s = min(shorter / reference, maxScale)
        } else if shorter < below || longer < belowLong {
            s = max(min(shorter / below, longer / belowLong, 1), minScale)
        }
        return PlexampSkinMetrics(layoutSize: CGSize(width: w / s, height: h / s), scale: s)
    }
}

/// The cover's palette, as the inputs `art0`…`art3`, `artAccent` and `artAspect` read it.
enum PlexampArtPalette {
    static func compute(_ image: CGImage?) -> (colors: [UInt32], accent: UInt32, aspect: Double) {
        guard let image else { return ([0xFF20_2020, 0xFF40_4040, 0xFF60_6060, 0xFF80_8080], 0xFF80_8080, 1) }
        let n = 24
        var bytes = [UInt8](repeating: 0, count: n * n * 4)
        guard let ctx = CGContext(data: &bytes, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return ([0xFF80_8080], 0xFF80_8080, 1)
        }
        ctx.interpolationQuality = .medium
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: n, height: n))
        var buckets: [Int: (count: Int, sum: SIMD3<Double>)] = [:]
        for i in 0..<(n * n) {
            let r = Int(bytes[i * 4]), g = Int(bytes[i * 4 + 1]), b = Int(bytes[i * 4 + 2])
            let key = (r >> 5) << 6 | (g >> 5) << 3 | (b >> 5)
            var e = buckets[key] ?? (0, .zero)
            e.count += 1
            e.sum += SIMD3(Double(r), Double(g), Double(b)) / 255
            buckets[key] = e
        }
        let ranked = buckets.values.sorted { $0.count > $1.count }.map { $0.sum / Double($0.count) }
        var picked: [SIMD3<Double>] = []
        for c in ranked where picked.allSatisfy({ simd_distance($0, c) > 0.18 }) {
            picked.append(c)
            if picked.count == 4 { break }
        }
        while picked.count < 4 { picked.append(picked.last ?? SIMD3(repeating: 0.5)) }
        let colors = picked.map { PlexampColor.pack(SIMD4($0.x, $0.y, $0.z, 1)) }
        let vivid = ranked.prefix(16).max { a, b in
            let ha = PlexampColor.toHSV(SIMD4(a.x, a.y, a.z, 1)), hb = PlexampColor.toHSV(SIMD4(b.x, b.y, b.z, 1))
            return ha.y * ha.z < hb.y * hb.z
        } ?? picked[0]
        var hsv = PlexampColor.toHSV(SIMD4(vivid.x, vivid.y, vivid.z, 1))
        hsv.z = max(hsv.z, 0.55)
        let accent = PlexampColor.hsv(hsv.x, hsv.y, hsv.z)
        return (colors, PlexampColor.pack(SIMD4(accent.x, accent.y, accent.z, 1)), Double(image.width) / Double(max(image.height, 1)))
    }
}

/// Draws a skin's frames: the window's size worked out to the skin's, the program run, the tree
/// laid out and painted. The host sets the player's inputs and the content before each frame.
final class PlexampSkinStage {
    let skin: PlexampSkin
    let renderer: PlexampRenderer
    var content = PlexampSkinContent() {
        didSet { if content.cover !== oldValue.cover { applyPalette() } }
    }
    /// A desktop window wears the landscape tree once it is this much wider than tall, unless the skin says.
    var landscapeAt = 1.3
    private(set) var lastScene: PlexampScene?
    /// The skin's queue, laid out under the player when it is scrolled into (`below`); nil while it isn't shown.
    private(set) var lastBelow: PlexampScene?
    private(set) var lastMetrics: PlexampSkinMetrics?
    /// How far the page is scrolled up into the queue, in the skin's points.
    var scroll: CGFloat = 0
    /// The queue's height as last laid out: how far the page can scroll.
    private(set) var belowHeight: CGFloat = 0

    init(skin: PlexampSkin, shaders: PlexampShaderRuntime? = PlexampShaderRuntime()) {
        self.skin = skin
        renderer = PlexampRenderer(skin: skin, shaders: shaders)
        applyPalette()
    }

    var machine: PlexampMachine { skin.machine }

    private func applyPalette() {
        let palette = PlexampArtPalette.compute(content.cover)
        for (i, c) in palette.colors.enumerated() { machine.inputs["art\(i)"] = .color(c) }
        machine.inputs["artAccent"] = .color(palette.accent)
        machine.inputs["artAspect"] = .float(palette.aspect)
        for i in 0..<4 { machine.inputs["artist\(i)"] = machine.inputs["art\(i)"] }
        machine.inputs["artistAccent"] = .color(palette.accent)
        machine.inputs["artistAspect"] = .float(palette.aspect)
    }

    func variant(for layoutSize: CGSize) -> PlexampTreeVariant {
        let at = (skin.json["landscapeAt"] as? NSNumber)?.doubleValue ?? landscapeAt
        return PlexampTreeVariant(landscape: Double(layoutSize.width) > Double(layoutSize.height) * at,
                                  regular: min(layoutSize.width, layoutSize.height) >= 500)
    }

    /// Where each `as` node was laid out, as `<name>X`… and `nodes.<name>` (`skins.md` § `as`). The
    /// program and the expressions read it from the next frame on, as they read anything a frame lays out.
    private func publish(_ scene: PlexampScene) {
        var nodes: [String: PlexampValue] = [:]
        scene.visit { n in
            guard let name = n.node.properties["as"] as? String else { return }
            let r = n.frame
            machine[name + "X"] = .float(Double(r.minX))
            machine[name + "Y"] = .float(Double(r.minY))
            machine[name + "W"] = .float(Double(r.width))
            machine[name + "H"] = .float(Double(r.height))
            nodes[name] = .record(["rect": .vector(SIMD4(r.minX, r.minY, r.width, r.height), 4),
                                   "size": .vector(SIMD4(r.width, r.height, 0, 0), 2),
                                   "center": .vector(SIMD4(r.midX, r.midY, 0, 0), 2),
                                   "x": .float(r.minX), "y": .float(r.minY), "w": .float(r.width), "h": .float(r.height),
                                   "hovered": .bool(false), "held": .bool(false)])
        }
        machine.externals["nodes"] = .record(nodes)
    }

    /// Whether the skin's own queue goes under the player: its `queueAt` (skins.md § `below`) worked out
    /// for this window, `below` by default. Beside the player (1, 2) it goes under it too until a column
    /// is laid out (backlog); `none` (-1) and `app` (-2) leave it out.
    var hasBelow: Bool {
        guard skin.package.json["below"] != nil else { return false }
        let at: Double
        switch skin.package.json["queueAt"] {
        case let s as String where s.hasPrefix("="):
            at = (try? PlexampSkinProgram.compileExpression(String(s.dropFirst()), machine: machine))?(machine).number ?? 0
        case let s as String:
            at = PlexampBuiltins.namedConstant(s)?.number ?? 0
        default:
            at = 0
        }
        return at >= 0
    }

    /// One frame of the player for a window of `window` points at `pixelRatio` device pixels a point.
    func frame(window: CGSize, pixelRatio: Double) -> CGImage? {
        let metrics = PlexampSkinMetrics.compute(skin.json, window: window)
        lastMetrics = metrics
        let size = metrics.layoutSize
        let variant = variant(for: size)
        machine.inputs["width"] = .float(Double(size.width))
        machine.inputs["height"] = .float(Double(size.height))
        machine.inputs["landscape"] = .bool(variant.landscape)
        machine.inputs["portrait"] = .bool(!variant.landscape)
        machine.inputs["regular"] = .bool(variant.regular)
        machine.inputs["compact"] = .bool(!variant.regular)
        machine.beginFrame()
        machine.runMain()
        guard let tree = try? skin.tree(variant) else { return nil }
        let pixelScale = pixelRatio * metrics.scale
        let scene = PlexampScene(skin: skin, tree: tree.root, size: size, content: content, pixelRatio: pixelScale)
        lastScene = scene
        publish(scene)
        let w = Int((window.width * pixelRatio).rounded()), h = Int((window.height * pixelRatio).rounded())
        guard w > 0, h > 0, let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.setFillColor(CGColor(gray: 0, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: CGFloat(pixelScale), y: -CGFloat(pixelScale))
        renderer.pixelScale = pixelScale
        let below = hasBelow ? tree.below.map { PlexampScene(skin: skin, tree: $0, size: CGSize(width: size.width, height: .nan),
                                                              content: content, pixelRatio: pixelScale) } : nil
        belowHeight = below?.contentHeight ?? 0
        scroll = min(max(0, scroll), belowHeight)
        renderer.draw(scene, content: content, in: ctx, scroll: scroll)
        if let below, scroll > 0 {
            renderer.draw(below, content: content, in: ctx, scroll: scroll - size.height)
        }
        lastBelow = below
        return ctx.makeImage()
    }
}
