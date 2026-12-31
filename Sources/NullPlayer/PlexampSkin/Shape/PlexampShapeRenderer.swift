import CoreGraphics
import IOSurface
import Metal
import MetalPerformanceShaders

/// Draws the player's planes on a shape's meshes, into the surface the window shows.
///
/// Off-screen, and never through a `CAMetalLayer`: a window with one takes every click on its clear parts too, where one
/// that shows an `IOSurface` as its content view's own `layer.contents` lets them through (`plexamp-skin-guide/reference/shapes.md`).
final class PlexampShapeRenderer {
    private let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipelines: [PlexampShaderPipelines.ShapeFragment: MTLRenderPipelineState]
    private static let samples = 4
    /// The multisampled picture the edges are smoothed in, kept while the window keeps its size.
    private var smooth: MTLTexture?
    /// Each plane blurred at each sigma it is drawn with (a halo's and a shadow's), kept as `smooth` is.
    private var blurs: [Blur: MTLTexture] = [:]
    private struct Blur: Hashable { let plane: PlexampPlane.Kind, sigma: CGFloat }
    /// The halo's and the shadow's blur, in window points (its sigma): under words, a sharper shadow reads as the words again.
    private static let haloBlur: CGFloat = 4, shadowBlur: CGFloat = 8

    init?() {
        guard let device = PlexampBufferPool.device, let queue = device.makeCommandQueue() else { return nil }
        self.device = device
        self.queue = queue
        var pipelines: [PlexampShaderPipelines.ShapeFragment: MTLRenderPipelineState] = [:]
        for fragment in PlexampShaderPipelines.ShapeFragment.allCases {
            guard let made = PlexampShaderPipelines.shared.shapePipeline(device, samples: Self.samples, fragment) else { return nil }
            pipelines[fragment] = made
        }
        self.pipelines = pipelines
    }

    /// Draws `planes` over a clear `surface` standing for a window of `window` points, and waits for it: on the frame
    /// thread only. False where the GPU could not.
    func draw(_ planes: PlexampPlanes, on meshes: [PlexampShapeMesh], player: CGSize, window: CGSize, into surface: IOSurface) -> Bool {
        let format = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: surface.width, height: surface.height, mipmapped: false)
        format.usage = .renderTarget
        guard let target = device.makeTexture(descriptor: format, iosurface: surface, plane: 0), let smooth = smoothTexture(like: format),
              let commands = queue.makeCommandBuffer() else { return false }
        let blurred = Set(meshes.filter { $0.paint.isSoft || $0.paint == .side }.map { Blur(plane: $0.plane, sigma: Self.sigma($0.paint)) })
        for key in blurred {
            guard let plane = planes[key.plane] else { continue }
            blur(plane, key, pixelRatio: CGFloat(plane.texture.width) / player.width, commands)
        }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = smooth
        pass.colorAttachments[0].resolveTexture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
        pass.colorAttachments[0].storeAction = .multisampleResolve
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return false }
        var sizes = SIMD4(Float(window.width), Float(window.height), Float(player.width), Float(player.height))
        encoder.setVertexBytes(&sizes, length: MemoryLayout.size(ofValue: sizes), index: 1)
        for mesh in meshes {
            let plane = planes[mesh.plane]
            guard !mesh.indices.isEmpty,
                  let vertices = device.makeBuffer(bytes: mesh.vertices, length: MemoryLayout<PlexampShapeMesh.Vertex>.stride * mesh.vertices.count),
                  let indices = device.makeBuffer(bytes: mesh.indices, length: MemoryLayout<UInt32>.stride * mesh.indices.count) else { continue }
            encoder.setVertexBuffer(vertices, offset: 0, index: 0)
            func use(_ fragment: PlexampShaderPipelines.ShapeFragment, _ textures: [MTLTexture], _ value: SIMD4<Float>, radius: Float = 0) {
                var value = value, radius = radius
                encoder.setRenderPipelineState(pipelines[fragment]!)
                for (i, texture) in textures.enumerated() { encoder.setFragmentTexture(texture, index: i) }
                encoder.setFragmentBytes(&value, length: MemoryLayout.size(ofValue: value), index: 0)
                encoder.setFragmentBytes(&radius, length: MemoryLayout.size(ofValue: radius), index: 1)
            }
            switch mesh.paint {
            case .halo, .shadow:
                guard let plane, let backdrop = planes[.backdrop], let blur = blurs[Blur(plane: mesh.plane, sigma: Self.sigma(mesh.paint))] else { continue }
                let margin = SIMD2(Float(blur.width) / Float(plane.texture.width), Float(blur.height) / Float(plane.texture.height)) / 2 - 0.5
                use(.halo, [backdrop.texture, blur], SIMD4(margin.x, margin.y, mesh.paint == .shadow ? 1 : 0, 0))
            case .plane, .ground:
                guard let plane else { continue }
                use(.plane, [plane.texture], .zero)
            case .side:
                guard let plane, let blur = blurs[Blur(plane: mesh.plane, sigma: Self.shadowBlur)] else { continue }
                let reach = SIMD2(8 / Float(player.width), 8 / Float(player.height)), margin = SIMD2(Float(blur.width) / Float(plane.texture.width), Float(blur.height) / Float(plane.texture.height)) / 2 - 0.5
                use(.side, [plane.texture, blur], SIMD4(lowHalf: margin, highHalf: reach))
            case .panel(let area, let radius):
                guard let plane else { continue }
                use(.panel, [plane.texture], SIMD4(Float(area.midX), Float(area.midY), Float(area.width / 2), Float(area.height / 2)), radius: radius)
            case .cast(let area, let radius):
                use(.cast, [], SIMD4(Float(area.midX), Float(area.midY), Float(area.width / 2), Float(area.height / 2)), radius: radius)
            case .edge:
                guard let plane else { continue }
                use(.panel, [plane.texture], .zero)
            case .label:
                guard let plane else { continue }
                use(.label, [plane.texture], .zero)
            case .colour(let colour, let isGlow):
                use(.colour, [], SIMD4(colour, isGlow ? 1 : 0))
            }
            encoder.drawIndexedPrimitives(type: .triangle, indexCount: mesh.indices.count, indexType: .uint32, indexBuffer: indices, indexBufferOffset: 0)
        }
        encoder.endEncoding()
        commands.commit()
        commands.waitUntilCompleted()
        return commands.status == .completed
    }

    private static func sigma(_ paint: PlexampShapeMesh.Paint) -> CGFloat { paint == .halo ? haloBlur : shadowBlur }

    /// A plane blurred into `blurs` under `key`, with `haloReach` round it.
    private func blur(_ plane: PlexampPlane, _ key: Blur, pixelRatio: CGFloat, _ commands: MTLCommandBuffer) {
        let margin = Int((PlexampShapeMesh.haloReach * pixelRatio).rounded())
        let width = plane.texture.width + margin * 2, height = plane.texture.height + margin * 2
        if blurs[key]?.width != width || blurs[key]?.height != height {
            let format = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: false)
            format.usage = [.shaderRead, .shaderWrite]
            format.storageMode = .private
            blurs[key] = device.makeTexture(descriptor: format)
        }
        guard let target = blurs[key] else { return }
        let gaussian = MPSImageGaussianBlur(device: device, sigma: Float(key.sigma * pixelRatio))
        gaussian.edgeMode = .zero
        gaussian.offset = MPSOffset(x: -margin, y: -margin, z: 0)
        gaussian.encode(commandBuffer: commands, sourceTexture: plane.texture, destinationTexture: target)
    }

    private func smoothTexture(like target: MTLTextureDescriptor) -> MTLTexture? {
        if let smooth, smooth.width == target.width, smooth.height == target.height { return smooth }
        let format = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: target.pixelFormat, width: target.width, height: target.height, mipmapped: false)
        format.textureType = .type2DMultisample
        format.sampleCount = Self.samples
        format.usage = .renderTarget
        format.storageMode = .private
        smooth = device.makeTexture(descriptor: format)
        return smooth
    }
}
