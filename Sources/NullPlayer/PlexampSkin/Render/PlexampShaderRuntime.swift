import CoreGraphics
import Foundation
import Metal
import MetalPerformanceShaders
import simd

/// Runs a skin's translated shaders on the GPU, each into a shared-storage texture handed to the
/// compositor as a premultiplied `CGImage`. One runtime per skin; pipelines are cached by shader name.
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
    private var compiled: [String: Compiled] = [:]
    private var failures: [String: String] = [:]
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
    /// that doesn't translate or compile is remembered as failed.
    func compile(_ name: String, source: String, library: String?) throws -> Compiled {
        let key = (library ?? "") + "\u{1}" + source
        if let hit = compiled[key] { return hit }
        if let failed = failures[key] { throw PlexampShaderError(message: "\(name): \(failed)") }
        do {
            let shader = try PlexampShaderTranslator.translate(source, library: library)
            let lib = try device.makeLibrary(source: shader.source, options: nil)
            guard let fn = lib.makeFunction(name: "plexamp_kernel") else { throw PlexampShaderError(message: "no kernel") }
            let pipeline = try device.makeComputePipelineState(function: fn)
            let c = Compiled(shader: shader, pipeline: pipeline)
            compiled[key] = c
            return c
        } catch {
            failures[key] = "\(error)"
            throw error
        }
    }

    private func makeTexture(width: Int, height: Int) -> MTLTexture? {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: max(width, 1), height: max(height, 1), mipmapped: false)
        d.usage = [.shaderRead, .shaderWrite]
        d.storageMode = .shared
        return device.makeTexture(descriptor: d)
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

    /// Runs a compiled shader over `pixels`; `value` gives each uniform by name, `inputs` each texture.
    func run(_ c: Compiled, pixels: CGSize, scale: Double, value: (PlexampTranslatedShader.Uniform) -> PlexampValue,
             inputs: [String: Input]) -> CGImage? {
        let w = Int(pixels.width.rounded()), h = Int(pixels.height.rounded())
        guard w > 0, h > 0, w * h <= 16_000_000, let (out, pixelsBuffer, rowBytes) = makeOutput(width: w, height: h),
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
        commands.commit()
        PlexampFrameClock.measure("sh.gpu") { commands.waitUntilCompleted() }
        return PlexampFrameClock.measure("sh.readback") { Self.image(pixelsBuffer, width: w, height: h, bytesPerRow: rowBytes) }
    }

    // MARK: - The compositor's own GPU work

    private lazy var warpPipeline: MTLComputePipelineState? = {
        let source = """
        #include <metal_stdlib>
        using namespace metal;
        kernel void plexamp_warp(texture2d<float, access::write> out [[texture(0)]], texture2d<float> flat [[texture(1)]],
                                 sampler s [[sampler(0)]], constant float3x3 &map [[buffer(0)]], uint2 gid [[thread_position_in_grid]]) {
            if (gid.x >= out.get_width() || gid.y >= out.get_height()) return;
            float3 q = map * float3(float2(gid) + 0.5, 1.0);
            if (q.z <= 0.0) { out.write(float4(0.0), gid); return; }
            out.write(flat.sample(s, q.xy / q.z / float2(flat.get_width(), flat.get_height())), gid);
        }
        """
        guard let lib = try? device.makeLibrary(source: source, options: nil), let fn = lib.makeFunction(name: "plexamp_warp") else { return nil }
        return try? device.makeComputePipelineState(function: fn)
    }()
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
        guard w > 0, h > 0, w * h <= 16_000_000, let pipeline = warpPipeline, let sampler = clampToZero,
              let flat = texture(for: image, lasting: false), let (out, buffer, rowBytes) = makeOutput(width: w, height: h),
              let commands = queue.makeCommandBuffer(), let encoder = commands.makeComputeCommandEncoder() else { return nil }
        var m = map
        encoder.setComputePipelineState(pipeline)
        encoder.setTexture(out, index: 0)
        encoder.setTexture(flat, index: 1)
        encoder.setSamplerState(sampler, index: 0)
        encoder.setBytes(&m, length: MemoryLayout<simd_float3x3>.size, index: 0)
        let tw = pipeline.threadExecutionWidth, th = max(1, pipeline.maxTotalThreadsPerThreadgroup / tw)
        encoder.dispatchThreads(MTLSize(width: w, height: h, depth: 1), threadsPerThreadgroup: MTLSize(width: tw, height: th, depth: 1))
        encoder.endEncoding()
        commands.commit()
        commands.waitUntilCompleted()
        return Self.image(buffer, width: w, height: h, bytesPerRow: rowBytes)
    }

    /// `image` under a Gaussian blur `sigma` pixels wide, past its edges transparent or, with `clamp`, its
    /// edge pixels again; blurred as its bytes stand (gamma-encoded, premultiplied).
    func blur(_ image: CGImage, sigma: Double, clamp: Bool = false) -> CGImage? {
        let w = image.width, h = image.height
        guard sigma > 0.01, let source = texture(for: image, lasting: false), let (out, buffer, rowBytes) = makeOutput(width: w, height: h),
              let commands = queue.makeCommandBuffer() else { return nil }
        let key = "\(Float(sigma))/\(clamp)"
        let kernel = blurs[key] ?? MPSImageGaussianBlur(device: device, sigma: Float(sigma))
        kernel.edgeMode = clamp ? .clamp : .zero
        if blurs.count > 16 { blurs.removeAll() }
        blurs[key] = kernel
        kernel.encode(commandBuffer: commands, sourceTexture: source, destinationTexture: out)
        commands.commit()
        commands.waitUntilCompleted()
        return Self.image(buffer, width: w, height: h, bytesPerRow: rowBytes)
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
            p.storeBytes(of: Int32(clamping: Int(v.number)), as: Int32.self)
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
