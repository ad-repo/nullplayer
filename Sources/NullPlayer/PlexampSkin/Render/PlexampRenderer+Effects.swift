import CoreGraphics
import Foundation
import simd

/// What a renderer keeps from frame to frame for its skin: each `feedback` node's last frame and each
/// warp's compiled program, by tree node and queue entry. A skin switch makes a new renderer, so a
/// new skin starts with none.
final class PlexampEffectsStore {
    var frames: [String: CGImage] = [:]
    /// Each shadowed group's last picture, the shadow it was cast with, and that shadow alone (`drawShadowed`).
    var shadows: [String: (layer: Data, shadow: PlexampShadow, cast: CGImage)] = [:]
    /// The bytes the shadows hold: each layer's copy and each cast picture.
    var shadowBytes: Int { shadows.values.reduce(0) { $0 + $1.layer.count + $1.cast.bytesPerRow * $1.cast.height } }
    /// Each wide blur's small layer and what the GPU made of it (`drawWideBlur`), by the node and where it lands.
    var wideBlurs: [String: (layer: Data, blurred: CGImage)] = [:]
    /// The root's leading backdrop layers as one picture, by what they were drawn with (`drawBackdropGroup`).
    var backdrops: [String: (signature: [String], picture: (image: CGImage, opaque: Bool)?)] = [:]
    var warps: [ObjectIdentifier: PlexampCompiledFunction] = [:]
    /// Warps that don't compile, so each is tried once.
    var brokenWarps: Set<ObjectIdentifier> = []
}

/// `feedback` (its last frame zoomed, spun and faded under its children, or moved by a `warp`, or run
/// through its `shader` as `previous`), `blur` and `backdropBlur` (skins.md § node types, § A warp).
extension PlexampRenderer {
    private func feedbackKey(_ n: PlexampSceneNode) -> String {
        "\(ObjectIdentifier(n.node))/\(Self.key(n).entry)"
    }

    /// The skin's frames so far, at 60 a second: `decay`, `zoom` and `spin` are per frame at 60 fps, and on
    /// the skin's clock, so a trail holds still while the music is paused.
    private var frameSteps: Double { machine.inputs["dt"].number * 60 }

    func drawFeedback(_ n: PlexampSceneNode, frame: CGRect, shape: CGPath, radius: CGFloat, _ dc: PlexampDrawContext) {
        let ctx = dc.cg, density = density(n, dc)
        let key = feedbackKey(n)
        let w = PlexampValue.pixels((frame.width * density).rounded(.up)), h = PlexampValue.pixels((frame.height * density).rounded(.up))
        // A resized node starts afresh: its last frame no longer lines up with it.
        let previous = effects.frames[key].flatMap { $0.width == w && $0.height == h ? $0 : nil }
        var base: CGImage?
        if n.node.properties["warp"] is String {
            base = warped(n, frame: frame, density: density, previous: previous)
        } else if n.node.properties["shader"] != nil {
            base = previous
            for _ in 0..<max(1, min(64, PlexampValue.whole(num(n, "iterations") ?? 1))) {
                let input = PlexampShaderRuntime.Input(image: base, scale: CGSize(width: density, height: density), lasting: false)
                base = shaderImage(n, frame: frame, image: content.cover, dc, extra: ["previous": input], atDensity: true) ?? base
            }
        } else {
            base = transformed(n, frame: frame, density: density, previous: previous, dc)
        }
        // The children are drawn over what it returns, and are part of the frame the next one starts from.
        let composed = offscreen(frame, dc, scale: density) { c in
            if let base { c.cg.draw(flipped: base, in: frame) }
            for child in self.ordered(n.children) { self.draw(child, in: c) }
        }
        effects.frames[key] = composed
        if let composed { clipped(ctx, shape, radius) { ctx.draw(flipped: composed, in: frame) } }
    }

    /// The last frame faded by `decay`, zoomed by `zoom` and turned by `spin` (turns) about the node's centre.
    private func transformed(_ n: PlexampSceneNode, frame: CGRect, density: Double, previous: CGImage?, _ dc: PlexampDrawContext) -> CGImage? {
        guard let previous else { return nil }
        let steps = frameSteps
        let decay = pow(max(0, num(n, "decay") ?? 1), steps)
        let zoom = pow(max(0.01, num(n, "zoom") ?? 1), steps)
        let spin = (num(n, "spin") ?? 0) * steps
        return offscreen(frame, dc, scale: density) {
            let c = $0.cg
            c.setAlpha(decay)
            c.translateBy(x: frame.midX, y: frame.midY)
            if spin != 0 { c.rotate(by: spin * 2 * .pi) }
            c.scaleBy(x: zoom, y: zoom)
            c.translateBy(x: -frame.midX, y: -frame.midY)
            c.draw(flipped: previous, in: frame)
        }
    }

    // MARK: - Warp

    private static let warpFields = ["zoom", "spin", "cx", "cy", "sx", "sy", "dx", "dy", "gain"]

    private func warpProgram(_ n: PlexampSceneNode) -> PlexampCompiledFunction? {
        let id = ObjectIdentifier(n.node)
        if let hit = effects.warps[id] { return hit }
        guard !effects.brokenWarps.contains(id), let source = n.node.properties["warp"] as? String else { return nil }
        do {
            let items = try PlexampParser.program(source)
            guard case .function(let f)? = items.first(where: { if case .function(let f) = $0 { return f.name == "item" } else { return false } }) else {
                throw PlexampSyntaxError(message: "a warp has no item()", position: .init(line: 1, column: 1))
            }
            var compiler = PlexampCompiler(machine: machine, externals: PlexampSkinProgram.externals)
            let fn = try compiler.compileFunction(f)
            effects.warps[id] = fn
            return fn
        } catch {
            NSLog("PlexampSkin: warp doesn't compile: %@", "\(error)")
            effects.brokenWarps.insert(id)
            return nil
        }
    }

    /// The warp's program run at each point of its grid, and the last frame moved by it on the GPU.
    private func warped(_ n: PlexampSceneNode, frame: CGRect, density: Double, previous: CGImage?) -> CGImage? {
        guard let previous, let shaders, let program = warpProgram(n), frame.width > 0, frame.height > 0 else { return nil }
        let cells = max(2, min(96, PlexampValue.whole(num(n, "warpGrid") ?? 32)))
        let long = max(frame.width, frame.height)
        let gx = (frame.width >= frame.height ? cells : max(2, Int((Double(cells) * Double(frame.width / long)).rounded()))) + 1
        let gy = (frame.height > frame.width ? cells : max(2, Int((Double(cells) * Double(frame.height / long)).rounded()))) + 1
        let defaults: [String: PlexampValue] = [
            "zoom": .float(num(n, "zoom") ?? 1), "spin": .float(num(n, "spin") ?? 0), "cx": .float(0.5), "cy": .float(0.5),
            "sx": .float(1), "sy": .float(1), "dx": .float(0), "dy": .float(0), "gain": .float(1),
        ]
        machine.externals["nw"] = .float(Double(frame.width))
        machine.externals["nh"] = .float(Double(frame.height))
        var grid: [Double] = []
        grid.reserveCapacity(gx * gy * Self.warpFields.count)
        for j in 0..<gy {
            for i in 0..<gx {
                let x = Double(i) / Double(gx - 1), y = Double(j) / Double(gy - 1)
                machine.externals["x"] = .float(x)
                machine.externals["y"] = .float(y)
                machine.externals["rad"] = .float(((x - 0.5) * (x - 0.5) + (y - 0.5) * (y - 0.5)).squareRoot() / 0.5.squareRoot())
                machine.externals["ang"] = .float(atan2(0.5 - y, x - 0.5))
                let (_, locals) = program.callReturningFrame(machine, [.record(defaults)])
                let point = locals.slots.first ?? .record(defaults)
                for field in Self.warpFields {
                    var v = PlexampBuiltins.member(point, field)
                    if case .record(let r) = point, r[field] == nil { v = defaults[field]! }
                    grid.append(PlexampValue.clean(v.number))
                }
            }
        }
        let wrap = n.node.properties["warpWrap"] as? Bool == true
        let source = Self.warpShader(count: grid.count)
        guard let compiled = try? shaders.compile("warp", source: source, library: nil) else { return nil }
        let decay = pow(max(0, num(n, "decay") ?? 1), frameSteps)
        let pixels = CGSize(width: (frame.width * density).rounded(.up), height: (frame.height * density).rounded(.up))
        return shaders.run(compiled, pixels: pixels, scale: density, value: { u in
            switch u.name {
            case "resolution": return .vector(SIMD4(frame.width, frame.height, 0, 0), 2)
            case "grid": return .vector(SIMD4(Double(gx), Double(gy), 0, 0), 2)
            case "wrap": return .float(wrap ? 1 : 0)
            case "decay": return .float(decay)
            case "cells": return .array(grid)
            default: return .float(0)
            }
        }, inputs: ["previous": .init(image: previous, scale: CGSize(width: density, height: density), lasting: false)])
    }

    /// The warp as a shader of the engine's own, in the skin language like every other: each pixel takes
    /// its grid square's motion, between the four points round it, and samples the last frame there.
    static func warpShader(count: Int) -> String {
        """
        uniform shader previous;
        uniform float2 resolution;
        uniform float2 grid;
        uniform float wrap;
        uniform float decay;
        uniform float cells[\(count)];
        float field(int i, int j, int f) { return cells[(j * int(grid.x) + i) * 9 + f]; }
        float lerp4(int i0, int j0, int i1, int j1, float2 t, int f) {
          return mix(mix(field(i0, j0, f), field(i1, j0, f), t.x), mix(field(i0, j1, f), field(i1, j1, f), t.x), t.y);
        }
        half4 main(float2 p) {
          float2 uv = p / resolution;
          float2 g = clamp(uv, 0.0, 1.0) * (grid - 1.0);
          int i0 = int(min(floor(g.x), grid.x - 2.0));
          int j0 = int(min(floor(g.y), grid.y - 2.0));
          float2 t = g - float2(float(i0), float(j0));
          float zoom = lerp4(i0, j0, i0 + 1, j0 + 1, t, 0);
          float spin = lerp4(i0, j0, i0 + 1, j0 + 1, t, 1);
          float2 c = float2(lerp4(i0, j0, i0 + 1, j0 + 1, t, 2), lerp4(i0, j0, i0 + 1, j0 + 1, t, 3)) * resolution;
          float2 s = float2(lerp4(i0, j0, i0 + 1, j0 + 1, t, 4), lerp4(i0, j0, i0 + 1, j0 + 1, t, 5));
          float2 d = float2(lerp4(i0, j0, i0 + 1, j0 + 1, t, 6), lerp4(i0, j0, i0 + 1, j0 + 1, t, 7)) * resolution;
          float gain = lerp4(i0, j0, i0 + 1, j0 + 1, t, 8);
          float2 q = (p - c) / max(zoom * s, float2(0.0001));
          float a = -spin * 6.2831853;
          q = float2(q.x * cos(a) - q.y * sin(a), q.x * sin(a) + q.y * cos(a));
          float2 src = c + q - d;
          if (wrap > 0.5) {
            src = src - resolution * floor(src / resolution);
          } else if (src.x < 0.0 || src.y < 0.0 || src.x > resolution.x || src.y > resolution.y) {
            return half4(0.0);
          }
          return previous.eval(src) * half(clamp(gain, 0.0, 2.0) * decay);
        }
        """
    }

    // MARK: - Blur

    /// `body` drawn into a layer `amount` points of Gaussian blur wide (as CSS's `blur()`, the standard
    /// deviation), the layer padded so the blur spreads past the node's edges, then drawn in place.
    func drawBlurred(frame: CGRect, amount: Double, key: String, _ dc: PlexampDrawContext, _ body: (PlexampDrawContext) -> Void) {
        let pad = CGFloat(amount * 3)
        let padded = frame.insetBy(dx: -pad, dy: -pad)
        if drawWideBlur(padded, amount: amount, key: key, dc, body) { return }
        // ponytail: a blur is drawn again every frame; cache a still one by what it reads if it shows in a profile.
        guard let layer = offscreen(padded, dc, body), let blurred = shaders?.blur(layer, sigma: amount * dc.pixelScale, key: key) else { body(dc); return }
        dc.cg.draw(flipped: blurred, in: padded)
    }

    /// A blur wider than 16 device pixels (8 points at 2x; a cover blurred into a backdrop) keeps no detail
    /// a few pixels a point would show: its layer is drawn at 16 pixels to the blur's width, and the GPU maps the blurred layer
    /// straight onto the device pixels it covers, where the clip shows it, so Core Graphics copies it (a full
    /// layer resampled into a scaled space cost half of Glass's live frame). That small GPU run is waited for, as
    /// the device pixels it is mapped onto move with the node. False, having drawn nothing, where it doesn't
    /// apply (a narrow blur, a turned space).
    private func drawWideBlur(_ padded: CGRect, amount: Double, key: String, _ dc: PlexampDrawContext, _ body: (PlexampDrawContext) -> Void) -> Bool {
        let ctx = dc.cg
        let scale = 16 / amount, t = ctx.userSpaceToDeviceSpaceTransform
        guard scale < dc.pixelScale, t.b == 0, t.c == 0, let shaders else { return false }
        let device = padded.intersection(ctx.boundingBoxOfClipPath).applying(t).integral
            .intersection(CGRect(x: 0, y: 0, width: ctx.width, height: ctx.height))
        guard !device.isEmpty else { return true }
        var coarse = dc
        coarse.pixelScale = scale
        guard let layer = offscreen(padded, coarse, body) else { return false }
        // An output pixel's centre, a device point, back to user space and on into the layer's pixels.
        let sx = scale / t.a, sy = scale / t.d
        let map = simd_float3x3(columns: (SIMD3(Float(sx), 0, 0), SIMD3(0, Float(sy), 0),
                                          SIMD3(Float(((device.minX - t.tx) / t.a - padded.minX) * scale),
                                                Float(((device.minY - t.ty) / t.d - padded.minY) * scale), 1)))
        // A layer the same as last frame's blurs the same: a still cover's backdrop isn't blurred and waited for again.
        let cacheKey = "\(key)@\(device)/\(padded)/\(amount)", bytes = layer.dataProvider?.data as Data?
        let blurred: CGImage
        if let bytes, let kept = effects.wideBlurs[cacheKey], kept.layer == bytes {
            blurred = kept.blurred
        } else {
            guard let made = shaders.blurNow(layer, sigma: amount * scale, output: (Int(device.width), Int(device.height), map))
            else { return false }
            blurred = made
            if effects.wideBlurs.count > 16 { effects.wideBlurs.removeAll() }
            if let bytes { effects.wideBlurs[cacheKey] = (bytes, made) }
        }
        ctx.draw(flipped: blurred, in: device.applying(t.inverted()))
        return true
    }

    /// What is already drawn under the node, blurred `amount` points and drawn back inside its shape:
    /// frosted glass. It reads the drawing so far, so the context must be a bitmap one, as every
    /// surface here is.
    func drawBackdropBlur(frame: CGRect, radius: CGFloat, amount: Double, key: String, _ ctx: CGContext) {
        guard let under = ctx.makeImage() else { return }
        // The node's box in the drawing's pixels: a bitmap's device space runs down from its top left, as the image's rows do.
        let device = frame.applying(ctx.userSpaceToDeviceSpaceTransform)
        let crop = device.integral.intersection(CGRect(x: 0, y: 0, width: under.width, height: under.height))
        guard !crop.isEmpty else { return }
        let sigma = amount * Double(device.width / max(frame.width, 1))
        // The box and three sigmas round it, blurred with its edge pixels repeated past the drawing's own edge.
        let reach = CGFloat(sigma * 3).rounded(.up)
        let around = crop.insetBy(dx: -reach, dy: -reach).intersection(CGRect(x: 0, y: 0, width: under.width, height: under.height))
        guard let region = under.cropping(to: around), let wide = shaders?.blur(region, sigma: sigma, clamp: true, key: key, place: around),
              let blurred = wide.cropping(to: crop.offsetBy(dx: -around.minX, dy: -around.minY)) else { return }
        ctx.saveGState()
        ctx.addPath(CGPath(roundedRect: frame, cornerWidth: radius, cornerHeight: radius, transform: nil))
        ctx.clip()
        ctx.draw(flipped: blurred, in: frame)
        ctx.restoreGState()
    }

    // MARK: - Shadow

    /// A shadowed group drawn into a layer of its own over `area`, on the device's pixels, its shadow kept: Core
    /// Graphics' shadow blur, a third of a heavy skin's frame (`PlexampFrameCostTests`), runs again only when the
    /// layer comes out different or the shadow changes. The shadow and then the layer are drawn at the group's
    /// opacity, as a shadowed transparency layer composites them, and the layer is clipped as one would be, to
    /// the clip's bounds. False, having drawn nothing, where it can't be made on whole pixels (a turned or
    /// rotated space).
    func drawShadowed(key: String, area: CGRect, shadow: PlexampShadow, opacity: Double, _ ctx: CGContext,
                      _ content: (CGContext) -> Void) -> Bool {
        let t = ctx.userSpaceToDeviceSpaceTransform
        guard t.b == 0, t.c == 0 else { return false }
        let clip = ctx.boundingBoxOfClipPath
        let device = area.intersection(clip).applying(t).integral.intersection(CGRect(x: 0, y: 0, width: ctx.width, height: ctx.height))
        guard !device.isEmpty, let c = CGContext.premultipliedSRGB(width: Int(device.width), height: Int(device.height)) else { return false }
        // The window's device pixels, moved to the layer's corner, in the layer's user space (y up over its own device's y down).
        c.concatenate(t.concatenating(CGAffineTransform(translationX: -device.minX, y: -device.minY))
            .concatenating(c.userSpaceToDeviceSpaceTransform.inverted()))
        if !clip.contains(area) { c.clip(to: clip) }
        content(c)
        guard let bytes = c.data, let image = c.makeImage() else { return false }
        let layer = Data(bytesNoCopy: bytes, count: c.bytesPerRow * c.height, deallocator: .none)
        var cast = effects.shadows[key].flatMap { $0.layer == layer && $0.shadow == shadow ? $0.cast : nil }
        // The shadow reaches its blur twice over past the layer, and its offset.
        let pad = (shadow.blur * 2 + max(abs(shadow.offset.width), abs(shadow.offset.height))).rounded(.up)
        let w = device.width + 2 * pad
        if cast == nil, let s = CGContext.premultipliedSRGB(width: PlexampValue.pixels(w), height: PlexampValue.pixels(device.height + 2 * pad)) {
            // The shadow alone: the layer drawn a whole picture's width off to the left, its shadow cast back by as much.
            s.setShadow(offset: CGSize(width: shadow.offset.width + w, height: shadow.offset.height), blur: shadow.blur, color: shadow.color)
            s.draw(image, in: CGRect(x: pad - w, y: pad, width: device.width, height: device.height))
            cast = s.makeImage()
            if effects.shadows.count > 64 || effects.shadowBytes > 128 << 20 { effects.shadows.removeAll() }
            if let cast { effects.shadows[key] = (Data(layer), shadow, cast) }
        }
        guard let cast else { return false }
        ctx.saveGState()
        ctx.setAlpha(opacity)
        ctx.draw(flipped: cast, in: device.insetBy(dx: -pad, dy: -pad).applying(t.inverted()))
        ctx.draw(flipped: image, in: device.applying(t.inverted()))
        ctx.restoreGState()
        return true
    }
}

/// A node's `shadow` in the device's pixels, as Core Graphics casts it.
struct PlexampShadow: Equatable {
    var offset: CGSize
    var blur: CGFloat
    var color: CGColor
}
