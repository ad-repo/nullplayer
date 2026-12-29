import AppKit
import Metal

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
                if !newValue { frame = nil }
            }
        }
    }

    var latest: CGImage? { lock.withLock { frame } }

    /// Whether to copy the frame being drawn now. True counts it as taken.
    func wantsFrame() -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        return lock.withLock {
            // A little early is on time: a 60 Hz clock would otherwise miss every other turn by a hair.
            guard on, now - lastTaken > 0.9 / Self.rate else { return false }
            lastTaken = now
            return true
        }
    }

    /// `rows` are 8-bit BGRA, the top one first.
    func store(_ rows: Data, width: Int, height: Int, rowBytes: Int) {
        guard let provider = CGDataProvider(data: rows as CFData) else { return }
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue).union(.byteOrder32Little)
        let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: rowBytes,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: info, provider: provider, decode: nil,
                            shouldInterpolate: true, intent: .defaultIntent)
        lock.withLock { if on { frame = image } }
    }

    /// Copies a finished `.bgra8Unorm` drawable, in `commandBuffer`'s last pass. Its layer must not be `framebufferOnly`.
    func copy(_ texture: MTLTexture, in commandBuffer: MTLCommandBuffer) {
        guard isOn, !texture.isFramebufferOnly, wantsFrame() else { return }
        let width = texture.width, height = texture.height, rowBytes = width * 4
        guard let buffer = commandBuffer.device.makeBuffer(length: rowBytes * height, options: .storageModeShared),
              let blit = commandBuffer.makeBlitCommandEncoder() else { return }
        blit.copy(from: texture, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
                  sourceSize: MTLSize(width: width, height: height, depth: 1),
                  to: buffer, destinationOffset: 0, destinationBytesPerRow: rowBytes, destinationBytesPerImage: rowBytes * height)
        blit.endEncoding()
        commandBuffer.addCompletedHandler { [weak self] _ in
            self?.store(Data(bytes: buffer.contents(), count: rowBytes * height), width: width, height: height, rowBytes: rowBytes)
        }
    }
}
