import CoreGraphics
import IOSurface
import Metal

/// Draws the player's planes on a shape's meshes, into the surface the window shows.
///
/// Off-screen, and never through a `CAMetalLayer`: a window with one takes every click on its clear parts too, where one
/// that shows an `IOSurface` as its content view's own `layer.contents` lets them through (`plexamp-skin-guide/reference/shapes.md`).
final class PlexampShapeRenderer {
    private let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private static let samples = 4
    /// The multisampled picture the edges are smoothed in, kept while the window keeps its size.
    private var smooth: MTLTexture?

    init?() {
        guard let device = PlexampBufferPool.device, let queue = device.makeCommandQueue(),
              let pipeline = PlexampShaderPipelines.shared.shapePipeline(device, samples: Self.samples) else { return nil }
        self.device = device
        self.queue = queue
        self.pipeline = pipeline
    }

    /// Draws `planes` over a clear `surface` standing for a window of `window` points, and waits for it: on the frame
    /// thread only. False where the GPU could not.
    func draw(_ planes: PlexampPlanes, on meshes: [PlexampShapeMesh], player: CGSize, window: CGSize, into surface: IOSurface) -> Bool {
        let format = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: surface.width, height: surface.height, mipmapped: false)
        format.usage = .renderTarget
        guard let target = device.makeTexture(descriptor: format, iosurface: surface, plane: 0), let smooth = smoothTexture(like: format),
              let commands = queue.makeCommandBuffer() else { return false }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = smooth
        pass.colorAttachments[0].resolveTexture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
        pass.colorAttachments[0].storeAction = .multisampleResolve
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return false }
        encoder.setRenderPipelineState(pipeline)
        var sizes = SIMD4(Float(window.width), Float(window.height), Float(player.width), Float(player.height))
        encoder.setVertexBytes(&sizes, length: MemoryLayout.size(ofValue: sizes), index: 1)
        for mesh in meshes {
            guard let plane = planes[mesh.plane], !mesh.indices.isEmpty,
                  let vertices = device.makeBuffer(bytes: mesh.vertices, length: MemoryLayout<PlexampShapeMesh.Vertex>.stride * mesh.vertices.count),
                  let indices = device.makeBuffer(bytes: mesh.indices, length: MemoryLayout<UInt32>.stride * mesh.indices.count) else { continue }
            encoder.setVertexBuffer(vertices, offset: 0, index: 0)
            encoder.setFragmentTexture(plane.texture, index: 0)
            encoder.drawIndexedPrimitives(type: .triangle, indexCount: mesh.indices.count, indexType: .uint32, indexBuffer: indices, indexBufferOffset: 0)
        }
        encoder.endEncoding()
        commands.commit()
        commands.waitUntilCompleted()
        return commands.status == .completed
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
