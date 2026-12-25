import CoreGraphics
import CoreImage
import Foundation

/// What a renderer keeps from frame to frame for its skin: each `feedback` node's last frame and each
/// warp's compiled program, by tree node and queue entry. A skin switch makes a new renderer, so a
/// new skin starts with none.
final class PlexampEffectsStore {
    var frames: [String: CGImage] = [:]
    var warps: [ObjectIdentifier: PlexampCompiledFunction] = [:]
    /// Warps that don't compile, so each is tried once.
    var brokenWarps: Set<ObjectIdentifier> = []
}

/// `feedback` (its last frame zoomed, spun and faded under its children, or moved by a `warp`, or run
/// through its `shader` as `previous`), `blur` and `backdropBlur` (skins.md § node types, § A warp).
extension PlexampRenderer {
    private static let ciContext = CIContext(options: [.cacheIntermediates: false])

    private func feedbackKey(_ n: PlexampSceneNode) -> String {
        "\(ObjectIdentifier(n.node))/\(Self.key(n).entry)"
    }

    /// The skin's frames so far, at 60 a second: `decay`, `zoom` and `spin` are per frame at 60 fps, and on
    /// the skin's clock, so a trail holds still while the music is paused.
    private var frameSteps: Double { machine.inputs["dt"].number * 60 }

    func drawFeedback(_ n: PlexampSceneNode, frame: CGRect, shape: CGPath, radius: CGFloat, _ ctx: CGContext) {
        let density = num(n, "density").map { min($0, pixelScale) } ?? pixelScale
        let key = feedbackKey(n)
        let w = Int((frame.width * density).rounded(.up)), h = Int((frame.height * density).rounded(.up))
        // A resized node starts afresh: its last frame no longer lines up with it.
        let previous = effects.frames[key].flatMap { $0.width == w && $0.height == h ? $0 : nil }
        var base: CGImage?
        if n.node.properties["warp"] is String {
            base = warped(n, frame: frame, density: density, previous: previous)
        } else if n.node.properties["shader"] != nil {
            base = previous
            for _ in 0..<max(1, min(64, Int(num(n, "iterations") ?? 1))) {
                let input = PlexampShaderRuntime.Input(image: base, scale: CGSize(width: density, height: density), lasting: false)
                base = shaderImage(n, frame: frame, image: content.cover, extra: ["previous": input]) ?? base
            }
        } else {
            base = transformed(n, frame: frame, density: density, previous: previous)
        }
        // The children are drawn over what it returns, and are part of the frame the next one starts from.
        let composed = offscreen(frame, scale: density) { c in
            if let base { c.draw(flipped: base, in: frame) }
            for child in self.ordered(n.children) { self.draw(child, in: c) }
        }
        effects.frames[key] = composed
        if let composed { clipped(ctx, shape, radius) { ctx.draw(flipped: composed, in: frame) } }
    }

    /// The last frame faded by `decay`, zoomed by `zoom` and turned by `spin` (turns) about the node's centre.
    private func transformed(_ n: PlexampSceneNode, frame: CGRect, density: Double, previous: CGImage?) -> CGImage? {
        guard let previous else { return nil }
        let steps = frameSteps
        let decay = pow(max(0, num(n, "decay") ?? 1), steps)
        let zoom = pow(max(0.01, num(n, "zoom") ?? 1), steps)
        let spin = (num(n, "spin") ?? 0) * steps
        return offscreen(frame, scale: density) { c in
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
        let cells = max(2, min(96, Int(num(n, "warpGrid") ?? 32)))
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
    func drawBlurred(frame: CGRect, amount: Double, _ ctx: CGContext, _ body: (CGContext) -> Void) {
        let pad = CGFloat(amount * 3)
        let padded = frame.insetBy(dx: -pad, dy: -pad)
        // ponytail: a blur is drawn again every frame; cache a still one by what it reads if it shows in a profile.
        guard let layer = offscreen(padded, body) else { body(ctx); return }
        let ci = CIImage(cgImage: layer).applyingGaussianBlur(sigma: amount * pixelScale)
        guard let blurred = Self.ciContext.createCGImage(ci, from: CGRect(x: 0, y: 0, width: layer.width, height: layer.height)) else {
            body(ctx)
            return
        }
        ctx.draw(flipped: blurred, in: padded)
    }

    /// What is already drawn under the node, blurred `amount` points and drawn back inside its shape:
    /// frosted glass. It reads the drawing so far, so the context must be a bitmap one, as every
    /// surface here is.
    func drawBackdropBlur(frame: CGRect, radius: CGFloat, amount: Double, _ ctx: CGContext) {
        guard let under = ctx.makeImage() else { return }
        // The node's box in the drawing's pixels; the image's rows run top down, the device's y up.
        let device = frame.applying(ctx.userSpaceToDeviceSpaceTransform)
        let crop = CGRect(x: device.minX, y: CGFloat(under.height) - device.maxY, width: device.width, height: device.height)
            .integral.intersection(CGRect(x: 0, y: 0, width: under.width, height: under.height))
        guard !crop.isEmpty else { return }
        let sigma = amount * Double(device.width / max(frame.width, 1))
        let ci = CIImage(cgImage: under).clampedToExtent().applyingGaussianBlur(sigma: sigma)
            .cropped(to: CGRect(x: crop.minX, y: CGFloat(under.height) - crop.maxY, width: crop.width, height: crop.height))
        guard let blurred = Self.ciContext.createCGImage(ci, from: ci.extent) else { return }
        ctx.saveGState()
        ctx.addPath(CGPath(roundedRect: frame, cornerWidth: radius, cornerHeight: radius, transform: nil))
        ctx.clip()
        ctx.draw(flipped: blurred, in: frame)
        ctx.restoreGState()
    }
}
