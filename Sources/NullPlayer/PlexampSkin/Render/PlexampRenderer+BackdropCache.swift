import CoreGraphics
import Foundation

/// What a kept backdrop was drawn with: drawn again, it would come out the same while this holds.
struct PlexampBackdropSignature: Equatable {
    /// A picture is itself, and is held, so a freed one's address is never taken for a new one's.
    struct Picture: Equatable {
        let image: CGImage?
        static func == (a: Picture, b: Picture) -> Bool { a.image === b.image }
    }
    struct Layer: Equatable {
        let node: ObjectIdentifier
        let frame: CGRect
        let state: [PlexampValue?]
        let uniforms: [PlexampValue]
        let picture: Picture
    }
    let transform: CGAffineTransform
    let device: CGRect
    let clip: CGRect
    let pixelScale: Double
    var layers: [Layer] = []
}

/// A skin's backdrop (Canon's paper, its blurred cover at a fifth and its grain) is drawn the same frame after
/// frame, and blending it over the window cost half of a frame. The root's leading backdrop layers are drawn
/// once as a picture and that picture is put back while everything they are drawn with is unchanged. A backdrop that
/// changes every frame (Lava's) is never kept: making its picture cost 70 times drawing it.
extension PlexampRenderer {
    /// The node types a kept backdrop may hold: ones whose drawing their properties and the cover settle.
    private static let keptTypes: Set<String> = ["box", "art", "shader"]
    /// The properties that change how a kept node draws (the frame, its picture and its shader's values aside).
    private static let drawnKeys = ["opacity", "fill", "stroke", "strokeWidth", "radius", "blur", "scale", "translateX",
                                    "translateY", "rotate", "rotateX", "rotateY", "blend", "shadow", "shadowBlur",
                                    "shadowX", "shadowY", "density", "fit"]

    /// How far the scene's blurs spread past their frames, in points (`drawBlurred` and `drawBackdropBlur` pad by
    /// three sigmas): the widest of them, so a clip to the column and that reach keeps every one whole.
    func blurReach(_ scene: PlexampScene) -> CGFloat {
        var reach = 0.0
        scene.visit { n in
            for key in ["blur", "backdropBlur"] {
                if let amount = num(n, key), amount > 0.01 { reach = max(reach, amount * 3) }
            }
        }
        return CGFloat(reach)
    }

    /// Draws as many of `children` (the root's, in order) as lead with backdrop layers that can be kept, as one
    /// picture, and returns how many it drew.
    func drawBackdropGroup(_ children: [PlexampSceneNode], in dc: PlexampDrawContext) -> Int {
        let ctx = dc.cg
        let group = Array(children.prefix { Self.isBackdropLayer($0) && Self.keepable($0) })
        let t = ctx.userSpaceToDeviceSpaceTransform
        guard !group.isEmpty, t.b == 0, t.c == 0, shaders != nil else { return 0 }
        var area: CGRect?
        for n in group {
            guard let a = layerArea(n, reach: CGFloat((num(n, "blur") ?? 0) * 3), dc) else { return 0 }
            area = area.map { $0.union(a) } ?? a
        }
        let clip = ctx.boundingBoxOfClipPath
        guard let area, case let device = area.intersection(clip).applying(t).integral
            .intersection(CGRect(x: 0, y: 0, width: ctx.width, height: ctx.height)), !device.isEmpty else { return 0 }

        var signature = PlexampBackdropSignature(transform: t, device: device, clip: clip, pixelScale: dc.pixelScale)
        func sign(_ n: PlexampSceneNode) {
            let shader = compiledShader(n)?.shader
            let picture = n.type == "art" ? artImage(n) : shader?.textures.contains("image") == true ? content.cover : nil
            let arrays = shader?.textures.flatMap { (self.arrays(n, $0) ?? []).map(PlexampValue.array) } ?? []
            signature.layers.append(.init(node: ObjectIdentifier(n.node), frame: n.frame, state: Self.drawnKeys.map { stateValue(n, $0) },
                                          uniforms: (shader?.skinUniforms.map { uniform(n, $0.name).value } ?? []) + arrays, picture: .init(image: picture)))
            n.children.forEach(sign)
        }
        group.forEach(sign)

        // Kept only once a frame comes out as the one before: a backdrop that never stops moving is drawn straight, for
        // the cost of its signature.
        let key = slot(group[0], dc)
        guard let last = effects.backdrops[key], last.signature == signature else {
            if effects.backdrops.count > 8 { effects.backdrops.removeAll() }
            effects.backdrops[key] = (signature, nil)
            return 0
        }
        var kept = last.picture
        if kept == nil {
            guard let c = CGContext.premultipliedSRGB(width: Int(device.width), height: Int(device.height)) else { return 0 }
            // The window's device pixels, moved to the picture's corner, in its user space (as `drawShadowed`).
            c.concatenate(t.concatenating(CGAffineTransform(translationX: -device.minX, y: -device.minY))
                .concatenating(c.userSpaceToDeviceSpaceTransform.inverted()))
            if !clip.contains(area) { c.clip(to: clip) }
            for n in group { draw(n, in: dc.onto(c)) }
            guard let image = c.makeImage() else { return 0 }
            // A shader still showing an earlier frame's result (the window's GPU a frame behind) is drawn this frame
            // and not kept, or the picture would hold that result while nothing in its signature changed.
            var current = true
            func check(_ n: PlexampSceneNode) { if n.node.properties["shader"] != nil, !shaderDrawnCurrent(n, dc) { current = false }; n.children.forEach(check) }
            group.forEach(check)
            kept = (image, current && Self.isOpaque(c))
            if current { effects.backdrops[key]?.picture = kept }
        }
        guard let kept else { return 0 }
        ctx.saveGState()
        // Opaque, it replaces what is under it, as drawing it over would: a copy, not a blend.
        if kept.opaque { ctx.setBlendMode(.copy) }
        ctx.draw(flipped: kept.image, in: device.applying(t.inverted()))
        ctx.restoreGState()
        return group.count
    }

    /// Whether a node and all it holds can be kept: drawn the same for the same properties, nothing eased or
    /// entering, nothing reading what is under it or its own last frame.
    private static func keepable(_ n: PlexampSceneNode) -> Bool {
        let p = n.node.properties
        guard keptTypes.contains(n.type), p["transition"] == nil, n.node.blocks.isEmpty, p["waitFor"] == nil,
              p["backdropBlur"] == nil, PlexampMotionTiming.entrance(n.node) == nil else { return false }
        return n.children.allSatisfy(keepable)
    }

    /// Every pixel opaque: the picture is then copied over what is under it.
    private static func isOpaque(_ c: CGContext) -> Bool {
        guard let data = c.data else { return false }
        let bytes = data.assumingMemoryBound(to: UInt8.self)
        for y in 0..<c.height {
            let row = bytes + y * c.bytesPerRow
            for x in stride(from: 3, to: c.width * 4, by: 4) where row[x] != 255 { return false }
        }
        return true
    }
}
