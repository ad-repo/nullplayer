import AppKit
import Metal
import MetalPerformanceShaders

/// A view the GPU draws on its own clock, which AppKit's snapshot of a window leaves blank.
protocol GPUPicturedView: NSView {
    var frameTap: FrameTap { get }
    /// A frame made on the spot, for a view whose tap has none yet.
    func frameNow(pixelWidth: Int, pixelHeight: Int) -> CGImage?
}

extension GPUPicturedView {
    func frameNow(pixelWidth: Int, pixelHeight: Int) -> CGImage? { nil }
}

/// The newest frame of a view the GPU draws, copied as the view draws it. Off until someone wants the frames, and then
/// at most `rate` a second. The drawing thread stores, any thread reads.
final class FrameTap {
    static let rate: Double = 30

    private let lock = NSLock()
    private var on = false
    private var frame: CGImage?
    private var lastTaken: TimeInterval = 0
    private var limit: CGFloat = .infinity
    private let now: () -> TimeInterval
    /// Counts each switching off, so a copy admitted before it cannot land after it.
    private(set) var generation = 0

    init(now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.now = now
    }

    /// The shorter side, in pixels, of the frames kept: the most a picture of them needs.
    var maxSide: CGFloat {
        get { lock.withLock { limit } }
        set { lock.withLock { limit = newValue } }
    }

    var isOn: Bool {
        get { lock.withLock { on } }
        set {
            lock.withLock {
                on = newValue
                if !newValue {
                    frame = nil
                    generation += 1
                }
            }
        }
    }

    var latest: CGImage? { lock.withLock { frame } }

    /// Admits a copy of the frame being drawn now, and returns the generation it must be stored under; nil when it
    /// is not wanted. An admitted copy starts the next wait; `final` skips the rate limit.
    func admit(final: Bool = false) -> Int? {
        let time = now()
        return lock.withLock {
            guard on else { return nil }
            if !final {
                // A little early is on time: a 60 Hz clock would otherwise miss every other turn by a hair.
                guard time - lastTaken > 0.9 / Self.rate else { return nil }
                lastTaken = time
            }
            return generation
        }
    }

    /// `rows` are 8-bit BGRA, the top one first. Dropped unless the tap is still on under `generation`.
    func store(_ rows: Data, width: Int, height: Int, rowBytes: Int, generation: Int) {
        guard let provider = CGDataProvider(data: rows as CFData) else { return }
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue).union(.byteOrder32Little)
        let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: rowBytes,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: info, provider: provider, decode: nil,
                            shouldInterpolate: true, intent: .defaultIntent)
        lock.withLock { if on, generation == self.generation { frame = image } }
    }

    /// Copies a finished `.bgra8Unorm` drawable, in `commandBuffer`'s last pass, at `maxSide`: scaled on the GPU first, so the
    /// readback is the picture's size and not the window's. Its layer must not be `framebufferOnly`. `final` skips the rate
    /// limit, for the last frame before a view goes still, so that frame cannot be the one left out.
    func copy(_ texture: MTLTexture, in commandBuffer: MTLCommandBuffer, final: Bool = false) {
        guard !texture.isFramebufferOnly, let generation = admit(final: final) else { return }
        let device = commandBuffer.device
        let ratio = min(1, Double(maxSide) / Double(min(texture.width, texture.height)))
        let width = max(1, Int(Double(texture.width) * ratio)), height = max(1, Int(Double(texture.height) * ratio))
        var source = texture
        if ratio < 1 {
            // ponytail: bilinear, as the GL path's blit is; a Lanczos scale is the upgrade if the thumbnails alias.
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: texture.pixelFormat, width: width, height: height, mipmapped: false)
            descriptor.usage = [.shaderWrite]
            descriptor.storageMode = .private
            guard let scaled = device.makeTexture(descriptor: descriptor) else { return }
            MPSImageBilinearScale(device: device).encode(commandBuffer: commandBuffer, sourceTexture: texture, destinationTexture: scaled)
            source = scaled
        }
        let rowBytes = width * 4
        guard let buffer = device.makeBuffer(length: rowBytes * height, options: .storageModeShared),
              let blit = commandBuffer.makeBlitCommandEncoder() else { return }
        blit.copy(from: source, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
                  sourceSize: MTLSize(width: width, height: height, depth: 1),
                  to: buffer, destinationOffset: 0, destinationBytesPerRow: rowBytes, destinationBytesPerImage: rowBytes * height)
        blit.endEncoding()
        commandBuffer.addCompletedHandler { [weak self] _ in
            self?.store(Data(bytes: buffer.contents(), count: rowBytes * height), width: width, height: height, rowBytes: rowBytes,
                        generation: generation)
        }
    }
}
