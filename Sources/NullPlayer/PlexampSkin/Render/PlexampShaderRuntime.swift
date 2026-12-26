import CoreGraphics
import Foundation
import Metal
import MetalPerformanceShaders
import simd

/// Runs a skin's translated shaders on the GPU, each into a shared-storage texture handed to the
/// compositor as a premultiplied `CGImage`. Pipelines are shared by every runtime on a device (`PlexampShaderPipelines`).
///
/// A `live` runtime (the window's) never holds up its thread: a shader not yet compiled is compiled in the
/// background and its node draws once it is, and a node's shader result is taken as the GPU finishes it, a
/// frame late at most, instead of being waited for. Headless renders (the default) wait, so they are exact.
final class PlexampShaderRuntime {
    struct Compiled {
        var shader: PlexampTranslatedShader
        var pipeline: MTLComputePipelineState
    }

    /// A texture a shader samples: its picture and how the node's points map onto its pixels.
    struct Input {
        var image: CGImage?
        /// Pixels per point and the offset in pixels (`uv_px = p * scale + offset`).
        var scale = CGSize(width: 1, height: 1)
        var offset = CGPoint.zero
        var nearest = false
        /// A picture that lasts (a cover, a skin's picture) keeps its texture; one drawn each frame
        /// (a `post` node's children) is uploaded and let go.
        var lasting = true
    }

    let device: MTLDevice
    private let queue: MTLCommandQueue
    private let linear: MTLSamplerState
    var live = false
    /// A live runtime's shader runs by the node they draw: the one the GPU is on, and the last it finished.
    private var running: [String: (commands: MTLCommandBuffer, image: CGImage?, tag: [PlexampValue])] = [:]
    private var finished: [String: (image: CGImage, tag: [PlexampValue])] = [:]
    /// Each node's newest finished result, at whatever size it was run (`latest`).
    private var newest: [String: (image: CGImage, tag: [PlexampValue])] = [:]
    /// By the picture, which the entry keeps alive, so a freed picture's address is never taken for a new one's.
    private var textureCache: [ObjectIdentifier: (image: CGImage, texture: MTLTexture)] = [:]
    private lazy var blank: MTLTexture = makeTexture(width: 1, height: 1)!

    init?(device: MTLDevice? = MTLCreateSystemDefaultDevice()) {
        guard let device, let queue = device.makeCommandQueue() else { return nil }
        self.device = device
        self.queue = queue
        let d = MTLSamplerDescriptor()
        d.minFilter = .linear
        d.magFilter = .linear
        d.sAddressMode = .clampToEdge
        d.tAddressMode = .clampToEdge
        guard let s = device.makeSamplerState(descriptor: d) else { return nil }
        linear = s
    }

    /// Compiles a shader once, by its source (skins share names: every skin may have a `meter`); one
    /// that doesn't translate or compile is remembered as failed. A live runtime compiles a new one in the
    /// background and throws `pending` until it is ready (`PlexampShaderPipelines.lookup`).
    func compile(_ name: String, source: String, library: String?) throws -> Compiled {
        switch PlexampShaderPipelines.shared.lookup(source: source, library: library, device: device, background: live) {
        case .ready(let c): return c
        case .pending: throw PlexampShaderError.pending
        case .failed(let message): throw PlexampShaderError(message: "\(name): \(message)")
        }
    }

    private func makeTexture(width: Int, height: Int, shared: Bool = true) -> MTLTexture? {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: max(width, 1), height: max(height, 1), mipmapped: false)
        d.usage = [.shaderRead, .shaderWrite]
        d.storageMode = shared ? .shared : .private
        return device.makeTexture(descriptor: d)
    }

    /// A private texture a run works in before its result is stretched or blurred onto its output, one per size
    /// and shared by every run: command buffers on the one queue run in order, so a run never reads another's
    /// unfinished work.
    private var intermediates: [String: MTLTexture] = [:]
    private func intermediate(width: Int, height: Int) -> MTLTexture? {
        let key = "\(width)x\(height)"
        if let hit = intermediates[key] { return hit }
        guard let t = makeTexture(width: width, height: height, shared: false) else { return nil }
        if intermediates.count > 16 { intermediates.removeAll() }
        intermediates[key] = t
        return t
    }

    private func texture(for image: CGImage, lasting: Bool) -> MTLTexture? {
        let key = ObjectIdentifier(image)
        if let hit = textureCache[key], hit.image === image { return hit.texture }
        let w = image.width, h = image.height
        guard let t = makeTexture(width: w, height: h) else { return nil }
        // A cropped picture shares its parent's bytes, so only a picture that owns all of its bytes is taken as it is.
        if Self.isDeviceRGBA(image), let data = image.dataProvider?.data, CFDataGetLength(data) == image.bytesPerRow * h,
           let bytes = CFDataGetBytePtr(data) {
            // Already the texture's layout (a shader's own output): its bytes as they are, no redraw.
            t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: bytes, bytesPerRow: image.bytesPerRow)
        } else {
            var bytes = [UInt8](repeating: 0, count: w * h * 4)
            guard let ctx = CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: bytes, bytesPerRow: w * 4)
        }
        guard lasting else { return t }
        if textureCache.count > 64 { textureCache.removeAll() }
        textureCache[key] = (image, t)
        return t
    }

    /// A node's shader over `pixels`, with the uniform values it was run for (`tag`), its picture stretched on
    /// the GPU to `output` pixels when given (a `density` below the screen's, so Core Graphics copies the picture
    /// instead of resampling it). A live runtime runs it for `tag` and hands back the newest result the GPU has
    /// finished, waiting only for the node's first; a headless one waits for this run. `key` names the node.
    func run(_ c: Compiled, key: String, tag: [PlexampValue], pixels: CGSize, output: CGSize? = nil, scale: Double,
             value: (PlexampTranslatedShader.Uniform) -> PlexampValue, inputs: [String: Input]) -> (image: CGImage, tag: [PlexampValue])? {
        guard live else { return run(c, pixels: pixels, output: output, scale: scale, value: value, inputs: inputs).map { ($0, tag) } }
        let size = output ?? pixels
        return latest(key, tag: tag, width: PlexampValue.pixels(size.width.rounded()), height: PlexampValue.pixels(size.height.rounded())) {
            encode(c, pixels: pixels, output: output, scale: scale, value: value, inputs: inputs)
        }
    }

    /// A live runtime's GPU work for `key` (a node) at a size: `encode`d and committed unless the last is still
    /// running, and the newest finished result handed back, waited for only when there is none yet. By size too,
    /// as one node may be drawn twice a frame (the backdrop behind a queue beside, and the player).
    private func latest(_ node: String, tag: [PlexampValue], width w: Int, height h: Int,
                        _ encode: () -> (MTLCommandBuffer, CGImage?)?) -> (image: CGImage, tag: [PlexampValue])? {
        let key = "\(node)@\(w)x\(h)"
        if let job = running[key], job.commands.status.rawValue >= MTLCommandBufferStatus.completed.rawValue {
            if let image = job.image { record(key, node, image, job.tag) }
            running[key] = nil
        }
        if running[key] == nil {
            if running.count > 512 { running.removeAll(); finished.removeAll() }
            if let (commands, image) = encode() {
                commands.commit()
                running[key] = (commands, image, tag)
            }
        }
        if let done = finished[key] { return done }
        // This size's first result is on the GPU: the node's newest at another size stands in, stretched, so a
        // resize never waits on the GPU. Only a node's very first result is waited for.
        if let stale = newest[node] { return stale }
        guard let job = running[key] else { return nil }
        job.commands.waitUntilCompleted()
        running[key] = nil
        guard let image = job.image else { return nil }
        record(key, node, image, job.tag)
        return (image, job.tag)
    }

    /// Keeps a finished result by its size and as its node's newest.
    private func record(_ key: String, _ node: String, _ image: CGImage, _ tag: [PlexampValue]) {
        finished[key] = (image, tag)
        if newest.count > 512 { newest.removeAll() }
        newest[node] = (image, tag)
    }

    /// Runs a compiled shader over `pixels`, waiting for it; `value` gives each uniform by name, `inputs` each texture.
    func run(_ c: Compiled, pixels: CGSize, output: CGSize? = nil, scale: Double, value: (PlexampTranslatedShader.Uniform) -> PlexampValue,
             inputs: [String: Input]) -> CGImage? {
        guard let (commands, image) = encode(c, pixels: pixels, output: output, scale: scale, value: value, inputs: inputs) else { return nil }
        commands.commit()
        PlexampFrameClock.measure("sh.gpu") { commands.waitUntilCompleted() }
        return image
    }

    /// A shader's run encoded, not yet committed, and the picture it writes into: over `pixels`, then stretched
    /// to `output` when that is another size.
    private func encode(_ c: Compiled, pixels: CGSize, output: CGSize? = nil, scale: Double,
                        value: (PlexampTranslatedShader.Uniform) -> PlexampValue, inputs: [String: Input]) -> (MTLCommandBuffer, CGImage?)? {
        let w = PlexampValue.pixels(pixels.width.rounded()), h = PlexampValue.pixels(pixels.height.rounded())
        let ow = PlexampValue.pixels((output ?? pixels).width.rounded()), oh = PlexampValue.pixels((output ?? pixels).height.rounded())
        let stretched = ow != w || oh != h
        guard w > 0, h > 0, w * h <= 16_000_000, ow > 0, oh > 0, ow * oh <= 16_000_000,
              let (final, pixelsBuffer, rowBytes) = makeOutput(width: ow, height: oh),
              let out = stretched ? intermediate(width: w, height: h) : final,
              let buffer = device.makeBuffer(length: c.shader.bufferSize, options: .storageModeShared) else { return nil }
        let base = buffer.contents()
        for u in c.shader.uniforms {
            var v: PlexampValue
            if u.name == "_scale" {
                v = .float(scale)
            } else if u.name.hasSuffix("_xf"), let input = inputs[String(u.name.dropLast(3))] {
                v = .vector(SIMD4(Double(input.scale.width), Double(input.scale.height), Double(input.offset.x), Double(input.offset.y)), 4)
            } else if u.name.hasSuffix("_size"), let input = inputs[String(u.name.dropLast(5))] {
                v = .vector(SIMD4(Double(input.image?.width ?? 1), Double(input.image?.height ?? 1), 0, 0), 2)
            } else {
                v = value(u)
            }
            Self.write(v, as: u, into: base)
        }
        guard let commands = queue.makeCommandBuffer(), let encoder = commands.makeComputeCommandEncoder() else { return nil }
        encoder.setComputePipelineState(c.pipeline)
        encoder.setTexture(out, index: 0)
        encoder.setBuffer(buffer, offset: 0, index: 0)
        encoder.setSamplerState(linear, index: 0)
        for (i, name) in c.shader.textures.enumerated() {
            let t = PlexampFrameClock.measure("sh.upload") { inputs[name].flatMap { input in input.image.flatMap { texture(for: $0, lasting: input.lasting) } } ?? blank }
            encoder.setTexture(t, index: i + 1)
        }
        let tw = c.pipeline.threadExecutionWidth, th = max(1, c.pipeline.maxTotalThreadsPerThreadgroup / tw)
        encoder.dispatchThreads(MTLSize(width: w, height: h, depth: 1), threadsPerThreadgroup: MTLSize(width: tw, height: th, depth: 1))
        encoder.endEncoding()
        if stretched {
            let map = simd_float3x3(diagonal: SIMD3(Float(w) / Float(ow), Float(h) / Float(oh), 1))
            guard encodeWarp(out, into: final, map: map, sampler: linear, commands) else { return nil }
        }
        return (commands, Self.image(pixelsBuffer, width: ow, height: oh, bytesPerRow: rowBytes))
    }

    // MARK: - The compositor's own GPU work

    /// Bilinear, transparent past the picture's edge, so a turned picture's edges are smoothed.
    private lazy var clampToZero: MTLSamplerState? = {
        let d = MTLSamplerDescriptor()
        d.minFilter = .linear
        d.magFilter = .linear
        d.sAddressMode = .clampToZero
        d.tAddressMode = .clampToZero
        return device.makeSamplerState(descriptor: d)
    }()
    private var blurs: [String: MPSImageGaussianBlur] = [:]

    /// `image` mapped into a `width` x `height` picture: each output pixel's centre goes through `map` to
    /// the picture's pixels, transparent outside it (a node's 3D turn).
    func warp(_ image: CGImage, width w: Int, height h: Int, map: simd_float3x3) -> CGImage? {
        guard w > 0, h > 0, w * h <= 16_000_000, let sampler = clampToZero,
              let flat = texture(for: image, lasting: false), let (out, buffer, rowBytes) = makeOutput(width: w, height: h),
              let commands = queue.makeCommandBuffer(), encodeWarp(flat, into: out, map: map, sampler: sampler, commands) else { return nil }
        commands.commit()
        commands.waitUntilCompleted()
        return Self.image(buffer, width: w, height: h, bytesPerRow: rowBytes)
    }

    /// `source` mapped into `out` through `map` (an output pixel's centre to the source's pixels).
    private func encodeWarp(_ source: MTLTexture, into out: MTLTexture, map: simd_float3x3, sampler: MTLSamplerState,
                            _ commands: MTLCommandBuffer) -> Bool {
        guard let pipeline = PlexampShaderPipelines.shared.warpPipeline(device), let encoder = commands.makeComputeCommandEncoder() else { return false }
        var m = map
        encoder.setComputePipelineState(pipeline)
        encoder.setTexture(out, index: 0)
        encoder.setTexture(source, index: 1)
        encoder.setSamplerState(sampler, index: 0)
        encoder.setBytes(&m, length: MemoryLayout<simd_float3x3>.size, index: 0)
        let tw = pipeline.threadExecutionWidth, th = max(1, pipeline.maxTotalThreadsPerThreadgroup / tw)
        encoder.dispatchThreads(MTLSize(width: out.width, height: out.height, depth: 1), threadsPerThreadgroup: MTLSize(width: tw, height: th, depth: 1))
        encoder.endEncoding()
        return true
    }

    /// `image` under a Gaussian blur `sigma` pixels wide, past its edges transparent or, with `clamp`, its
    /// edge pixels again; blurred as its bytes stand (gamma-encoded, premultiplied). A live runtime hands back
    /// the node's (`key`) newest blur finished, a frame late at most; a headless one waits (`blurNow`).
    func blur(_ image: CGImage, sigma: Double, clamp: Bool = false, key: String) -> CGImage? {
        guard live else { return blurNow(image, sigma: sigma, clamp: clamp) }
        return latest("blur/" + key, tag: [], width: image.width, height: image.height) {
            encodeBlur(image, sigma: sigma, clamp: clamp)
        }?.image
    }

    /// `image` blurred and waited for. With `output`, the blur is mapped into a picture of that size (`map`: an
    /// output pixel's centre to the image's pixels, transparent outside it).
    func blurNow(_ image: CGImage, sigma: Double, clamp: Bool = false,
                 output: (width: Int, height: Int, map: simd_float3x3)? = nil) -> CGImage? {
        guard let (commands, picture) = encodeBlur(image, sigma: sigma, clamp: clamp, output: output) else { return nil }
        commands.commit()
        commands.waitUntilCompleted()
        return picture
    }

    private func encodeBlur(_ image: CGImage, sigma: Double, clamp: Bool,
                            output: (width: Int, height: Int, map: simd_float3x3)? = nil) -> (MTLCommandBuffer, CGImage?)? {
        let w = image.width, h = image.height
        let ow = output?.width ?? w, oh = output?.height ?? h
        guard sigma > 0.01, ow > 0, oh > 0, ow * oh <= 16_000_000, let source = texture(for: image, lasting: false),
              let (final, buffer, rowBytes) = makeOutput(width: ow, height: oh),
              let out = output == nil ? final : intermediate(width: w, height: h),
              let commands = queue.makeCommandBuffer() else { return nil }
        let key = "\(Float(sigma))/\(clamp)"
        let kernel = blurs[key] ?? MPSImageGaussianBlur(device: device, sigma: Float(sigma))
        kernel.edgeMode = clamp ? .clamp : .zero
        if blurs.count > 16 { blurs.removeAll() }
        blurs[key] = kernel
        kernel.encode(commandBuffer: commands, sourceTexture: source, destinationTexture: out)
        if let output {
            guard let sampler = clampToZero, encodeWarp(out, into: final, map: output.map, sampler: sampler, commands) else { return nil }
        }
        return (commands, Self.image(buffer, width: ow, height: oh, bytesPerRow: rowBytes))
    }

    /// 8-bit RGBA premultiplied in device RGB or sRGB, row by row: what `image(_:)` and the renderer's
    /// offscreen layers make, so its bytes are the texture's as they stand. Redrawing sRGB into device RGB
    /// leaves every byte as it was on macOS (measured), so this is the same texture, made without a redraw.
    private static let srgb = CGColorSpace(name: CGColorSpace.sRGB)
    private static func isDeviceRGBA(_ image: CGImage) -> Bool {
        image.bitsPerComponent == 8 && image.bitsPerPixel == 32 && image.alphaInfo == .premultipliedLast
            && image.bitmapInfo.intersection(.byteOrderMask).rawValue == 0
            && (image.colorSpace == CGColorSpaceCreateDeviceRGB() || image.colorSpace == srgb)
    }

    /// The output texture over a shared buffer of its own, so the picture handed back is the very bytes
    /// the shader wrote, with no copy (each run makes a new one: a picture made from it is never written again).
    private func makeOutput(width w: Int, height h: Int) -> (MTLTexture, MTLBuffer, Int)? {
        let align = device.minimumLinearTextureAlignment(for: .rgba8Unorm)
        let rowBytes = (w * 4 + align - 1) / align * align
        guard let buffer = device.makeBuffer(length: rowBytes * h, options: .storageModeShared) else { return nil }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: w, height: h, mipmapped: false)
        d.usage = [.shaderRead, .shaderWrite]
        d.storageMode = .shared
        guard let texture = buffer.makeTexture(descriptor: d, offset: 0, bytesPerRow: rowBytes) else { return nil }
        return (texture, buffer, rowBytes)
    }

    /// A picture over the buffer a shader wrote; the picture keeps the buffer alive.
    static func image(_ buffer: MTLBuffer, width w: Int, height h: Int, bytesPerRow: Int) -> CGImage? {
        let retained = Unmanaged.passRetained(buffer as AnyObject).toOpaque()
        guard let provider = CGDataProvider(dataInfo: retained, data: buffer.contents(), size: bytesPerRow * h,
                                            releaseData: { info, _, _ in if let info { Unmanaged<AnyObject>.fromOpaque(info).release() } })
        else { Unmanaged<AnyObject>.fromOpaque(retained).release(); return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: bytesPerRow,
                       space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    /// A value written into the uniform buffer in the layout `PlexampShaderTranslator.layout` gives.
    static func write(_ v: PlexampValue, as u: PlexampTranslatedShader.Uniform, into base: UnsafeMutableRawPointer) {
        let p = base + u.offset
        if let count = u.count {
            let values: [Double]
            if case .array(let a) = v { values = a } else { values = [v.number] }
            let (size, align) = PlexampShaderTranslator.layout(u.type)
            let stride = max(size, align)
            for i in 0..<count {
                let x = i < values.count ? values[i] : 0
                (p + i * stride).storeBytes(of: Float(x), as: Float.self)
            }
            return
        }
        switch u.type {
        case "int":
            p.storeBytes(of: Int32(clamping: v.whole), as: Int32.self)
        case "bool":
            p.storeBytes(of: UInt32(v.truth ? 1 : 0), as: UInt32.self)
        case "float2x2", "float3x3", "float4x4":
            break
        default:
            let n = PlexampCoercion.vectorWidth(u.type) ?? 1
            let c = v.components(n)
            for k in 0..<n { (p + k * 4).storeBytes(of: Float(PlexampValue.clean(c[k])), as: Float.self) }
        }
    }
}
