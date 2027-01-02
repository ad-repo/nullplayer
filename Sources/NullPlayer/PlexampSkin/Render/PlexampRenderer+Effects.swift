import CoreGraphics
import Foundation
import simd

/// What a renderer keeps from frame to frame for its skin: each `feedback` node's last frame and the
/// pictures worth keeping, by tree node and queue entry. A skin switch makes a new renderer, so a
/// new skin starts with none.
final class PlexampEffectsStore {
    /// Each `feedback` node's last frame, and the density it was drawn at.
    var frames: [String: (image: CGImage, density: Double)] = [:]
    /// What each `feedback` node with `settle` last read, since when, and the names it reads (`isSettled`).
    var settling: [String: (reading: PlexampSettleReading, since: Double)] = [:]
    var settleNames: [ObjectIdentifier: [String]] = [:]
    /// Each picture with a `focus: face` and its face, by picture: the pictures on screen at once all keep theirs.
    var faces: [ObjectIdentifier: (image: CGImage, found: CGRect?)] = [:]
    /// Each shadowed group's last layer, the shadow it was cast with, and that shadow alone (`drawShadowed`).
    var shadows: [String: (layer: CGContext, shadow: PlexampShadow, cast: CGContext)] = [:]
    /// The bytes the shadows hold: each layer's and each cast's.
    var shadowBytes: Int { shadows.values.reduce(0) { $0 + $1.layer.bytesPerRow * $1.layer.height + $1.cast.bytesPerRow * $1.cast.height } }
    /// Each turned node's flat picture, how it was turned, and the turned picture (`drawTurned`).
    var turns: [String: (flat: CGImage, map: simd_float3x3, picture: CGImage)] = [:]
    /// The fade over the scrolling box's foot, and where in its rows' pixels it lies (`drawRows`).
    var fade: (place: String, picture: CGImage)?
    /// Each wide blur's small layer and what the GPU made of it (`drawWideBlur`), by the node and where it lands.
    var wideBlurs: [String: (layer: CGImage, blurred: CGImage)] = [:]
    /// The root's leading backdrop layers as one picture, by what they were drawn with (`drawBackdropGroup`).
    var backdrops: [String: (signature: PlexampBackdropSignature, picture: (image: CGImage, opaque: Bool)?)] = [:]
}

/// `feedback` (its last frame zoomed, spun and faded under its children, or moved by a `warp`, or run
/// through its `shader` as `previous`), `blur` and `backdropBlur` (skins.md § node types, § A warp).
extension PlexampRenderer {
    /// The skin's frames so far, at 60 a second: `decay`, `zoom` and `spin` are per frame at 60 fps, and on
    /// the skin's clock, so a trail holds still while the music is paused.
    private var frameSteps: Double { machine.inputs["dt"].number * 60 }

    func drawFeedback(_ n: PlexampSceneNode, frame: CGRect, shape: CGPath, radius: CGFloat, _ dc: PlexampDrawContext) {
        let key = slot(n, dc), last = effects.frames[key], persists = n.node.properties["persist"] as? Bool == true
        // One that `persist`s goes on at the density it has: a live resize draws at a lower one, and what was painted once would stay as coarse.
        let density = PlexampValue.fittingScale(max(density(n, dc), persists ? last?.density ?? 0 : 0), width: Double(frame.width), height: Double(frame.height))
        let w = PlexampValue.pixels((frame.width * density).rounded(.up)), h = PlexampValue.pixels((frame.height * density).rounded(.up))
        // Resized, it takes its last frame stretched (Marble pours its sheet once a track, and lost it with every new size of the
        // window); any other starts afresh, as its frame no longer lines up.
        let previous = last.flatMap { last in
            last.image.width == w && last.image.height == h ? last.image
                : persists ? offscreen(frame, dc, scale: density) { $0.cg.draw(flipped: last.image, in: frame) } : nil
        }
        if let previous, isSettled(n, key: key) { return clipped(dc, shape, radius) { $0.draw(previous, in: frame) } }
        var base: CGImage?
        if n.node.properties["warp"] is String {
            base = warped(n, frame: frame, density: density, previous: previous)
        } else if n.node.properties["shader"] != nil {
            base = previous
            for _ in 0..<max(1, min(64, PlexampValue.whole(num(n, "iterations") ?? 1))) {
                let input = PlexampShaderRuntime.Input.picture(.init(image: base, scale: CGSize(width: density, height: density), lasting: false))
                base = shaderImage(n, frame: frame, image: content.cover, dc, extra: ["previous": input], atDensity: density) ?? base
            }
        } else {
            base = transformed(n, frame: frame, density: density, previous: previous, dc)
        }
        // The children are drawn over what it returns, and are part of the frame the next one starts from.
        let composed = offscreen(frame, dc, scale: density) { c in
            if let base { c.cg.draw(flipped: base, in: frame) }
            for child in self.ordered(n.children) { self.draw(child, in: c) }
        }
        effects.frames[key] = composed.map { ($0, density) }
        if let composed { clipped(dc, shape, radius) { $0.draw(composed, in: frame) } }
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

    /// The warp's program run at each point of its grid, and the last frame moved by it on the GPU.
    private func warped(_ n: PlexampSceneNode, frame: CGRect, density: Double, previous: CGImage?) -> CGImage? {
        guard let previous, let shaders, let source = n.node.properties["warp"] as? String,
              let program = n.node.itemProgram(source, machine: machine), frame.width > 0, frame.height > 0 else { return nil }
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
        program.begin(machine)
        var grid: [Double] = []
        grid.reserveCapacity(gx * gy * Self.warpFields.count)
        for j in 0..<gy {
            for i in 0..<gx {
                let x = Double(i) / Double(gx - 1), y = Double(j) / Double(gy - 1)
                machine.externals["x"] = .float(x)
                machine.externals["y"] = .float(y)
                machine.externals["rad"] = .float(((x - 0.5) * (x - 0.5) + (y - 0.5) * (y - 0.5)).squareRoot() / 0.5.squareRoot())
                machine.externals["ang"] = .float(atan2(0.5 - y, x - 0.5))
                let point = program.item(j * gx + i, of: gx * gy, record: defaults, machine: machine)
                for field in Self.warpFields { grid.append(PlexampValue.clean((point[field] ?? defaults[field]!).number)) }
            }
        }
        let wrap = n.node.properties["warpWrap"] as? Bool == true
        guard let compiled = try? shaders.compile("warp", source: Self.warpShader(count: grid.count), library: nil) else { return nil }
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
        }, inputs: ["previous": .picture(.init(image: previous, scale: CGSize(width: density, height: density), lasting: false))])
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
    /// deviation), the layer padded so the blur spreads past `frame`, what the node and its children paint, then drawn in place.
    func drawBlurred(frame: CGRect, amount: Double, key: String, _ dc: PlexampDrawContext, _ body: (PlexampDrawContext) -> Void) {
        let pad = CGFloat(amount * 3)
        let padded = frame.insetBy(dx: -pad, dy: -pad)
        if drawWideBlur(padded, amount: amount, key: key, dc, body) { return }
        // ponytail: a blur is drawn again every frame; cache a still one by what it reads if it shows in a profile.
        guard let layer = offscreen(padded, dc, body), let blurred = shaders?.blur(layer, sigma: amount * dc.pixelScale, key: key) else { body(dc); return }
        dc.draw(blurred, in: padded, opacity: dc.opacity)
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
        let device = ctx.shownPixels(of: padded)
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
        // Where the box's corners fall in the layer too, as spaces that scale or reverse differently can cover the same device
        // pixels; to a quarter of its pixels, at most 2 levels under a blur 16 of them wide: a cover pulsing with the music
        // moves by less every frame, and blurring it again each time cost Crossbar 1 ms.
        let near = map.columns.2, far = near + SIMD3(Float(sx * device.width), Float(sy * device.height), 0)
        let corners = [near.x, near.y, far.x, far.y].map { ($0 * 4).rounded() }
        let cacheKey = "\(key)@\(device)/\(corners)/\(padded)/\(amount)"
        let blurred: CGImage
        if let kept = effects.wideBlurs[cacheKey], kept.layer.looksLike(layer) {
            blurred = kept.blurred
        } else {
            guard let made = shaders.blurNow(layer, sigma: amount * scale, output: (Int(device.width), Int(device.height), map))
            else { return false }
            blurred = made
            if effects.wideBlurs.count > 16 { effects.wideBlurs.removeAll() }
            effects.wideBlurs[cacheKey] = (layer, made)
        }
        dc.drawDevice(blurred, at: device, opacity: dc.opacity)
        return true
    }

    /// What is already drawn under the node, blurred `amount` points and drawn back inside its shape:
    /// frosted glass. It reads the drawing so far, so the context must be a bitmap one, as every
    /// surface here is.
    func drawBackdropBlur(frame: CGRect, radius: CGFloat, amount: Double, key: String, _ dc: PlexampDrawContext) {
        let ctx = dc.cg
        guard let under = ctx.picture() else { return }
        // The node's box in the drawing's pixels: a bitmap's device space runs down from its top left, as the image's rows do.
        let t = ctx.userSpaceToDeviceSpaceTransform, device = frame.applying(t)
        let crop = device.integral.intersection(CGRect(x: 0, y: 0, width: under.width, height: under.height))
        guard !crop.isEmpty else { return }
        let sigma = amount * Double(hypot(t.a, t.b))
        // The box and three sigmas round it, blurred with its edge pixels repeated past the drawing's own edge.
        let reach = CGFloat(sigma * 3).rounded(.up)
        let around = crop.insetBy(dx: -reach, dy: -reach).intersection(CGRect(x: 0, y: 0, width: under.width, height: under.height))
        guard let region = under.cropping(to: around), let wide = shaders?.blur(region, sigma: sigma, clamp: true, key: key, place: around),
              let blurred = wide.cropping(to: crop.offsetBy(dx: -around.minX, dy: -around.minY)) else { return }
        ctx.saveGState()
        ctx.addPath(CGPath(roundedRect: frame, cornerWidth: radius, cornerHeight: radius, transform: nil))
        ctx.clip()
        // Onto the pixels it was cut from: stretched over the node's frame it moved where the window cuts the node off.
        dc.covered.drawDevice(blurred, at: crop)
        ctx.restoreGState()
    }

    // MARK: - Layers and shadow

    /// A group drawn into a layer of its own over `area` and put back at its opacity, under the blend `dc` holds, as a
    /// transparency layer is but faster (`draw(flipped:in:opacity:)`). False, having drawn nothing, in a turned space.
    func drawLayered(area: CGRect, opacity: Double, _ dc: PlexampDrawContext, _ content: (PlexampDrawContext) -> Void) -> Bool {
        guard let (c, device) = dc.cg.layer(over: area) else { return false }
        content(dc.onto(c))
        guard let image = c.picture() else { return false }
        dc.draw(image, in: device.applying(dc.cg.userSpaceToDeviceSpaceTransform.inverted()), opacity: opacity)
        return true
    }

    /// A shadowed group drawn into a layer of its own over `area`, on the device's pixels, its shadow kept: Core
    /// Graphics' shadow blur, a third of a heavy skin's frame (`PlexampFrameCostTests`), runs again only when the
    /// shadow changes, or round the part of the layer that comes out different (Crossbar's play key pulses in a row of still ones). The shadow and then the layer are drawn at the group's
    /// opacity, as a shadowed transparency layer composites them, and the layer is clipped as one would be, to
    /// the clip's bounds. False, having drawn nothing, where it can't be made on whole pixels (a turned or
    /// rotated space).
    func drawShadowed(key: String, area: CGRect, shadow: PlexampShadow, opacity: Double, _ dc: PlexampDrawContext,
                      _ content: (PlexampDrawContext) -> Void) -> Bool {
        guard let (c, device) = dc.cg.layer(over: area) else { return false }
        let t = dc.cg.userSpaceToDeviceSpaceTransform
        content(dc.onto(c))
        guard let image = c.picture() else { return false }
        // The shadow reaches its blur twice over past the layer, and its offset.
        let pad = (shadow.blur * 2 + max(abs(shadow.offset.width), abs(shadow.offset.height))).rounded(.up)
        let kept = effects.shadows[key].flatMap { $0.shadow == shadow ? $0 : nil }
        let changed: CGRect, cast: CGContext
        if let kept, let part = c.difference(from: kept.layer) {
            (changed, cast) = (part, kept.cast)
        } else {
            guard let fresh = CGContext.premultipliedSRGB(width: PlexampValue.pixels(device.width + 2 * pad), height: PlexampValue.pixels(device.height + 2 * pad))
            else { return false }
            (changed, cast) = (CGRect(origin: .zero, size: device.size), fresh)
        }
        if !changed.isEmpty {
            Self.castShadow(of: image, changed, shadow, pad: pad, in: cast)
            if effects.shadows.count > 64 || effects.shadowBytes > 128 << 20 { effects.shadows.removeAll() }
            effects.shadows[key] = (c, shadow, cast)
        }
        guard let cast = cast.picture() else { return false }
        dc.draw(cast, in: device.insetBy(dx: -pad, dy: -pad).applying(t.inverted()), opacity: opacity)
        dc.draw(image, in: device.applying(t.inverted()), opacity: opacity)
        return true
    }

    /// The shadow alone of `image`, `pad` pixels wider all round, cast again in `into` where `changed` (rows from the top)
    /// shows in it. The picture is drawn a whole width off to the left, its shadow cast back by as much.
    private static func castShadow(of image: CGImage, _ changed: CGRect, _ shadow: PlexampShadow, pad: CGFloat, in into: CGContext) {
        let whole = CGRect(x: 0, y: 0, width: image.width, height: image.height), away = CGFloat(into.width)
        let reached = changed.insetBy(dx: -pad, dy: -pad)
        // What casts onto those pixels, and no more: Core Graphics blurs all it is given, whatever the clip.
        let casting = reached.insetBy(dx: -pad, dy: -pad).intersection(whole)
        guard let part = image.cropping(to: casting) else { return }
        /// From rows counted down in `image` to `into`'s own pixels, counted up.
        func placed(_ r: CGRect) -> CGRect { CGRect(x: r.minX + pad, y: whole.height - r.maxY + pad, width: r.width, height: r.height) }
        into.saveGState()
        into.clip(to: placed(reached))
        into.clear(placed(reached))
        into.setShadow(offset: CGSize(width: shadow.offset.width + away, height: shadow.offset.height), blur: shadow.blur, color: shadow.color)
        into.draw(part, in: placed(casting).offsetBy(dx: -away, dy: 0))
        into.restoreGState()
    }
}

/// A node's `shadow` in the device's pixels, as Core Graphics casts it.
struct PlexampShadow: Equatable {
    var offset: CGSize
    var blur: CGFloat
    var color: CGColor
}
