import Foundation
import Metal

/// The memory of the pictures let go, for the next of their size: shaders' results, layers and the window's own
/// canvas. Fresh memory is mapped page by page as it is first touched, some 1.3 ms for a full 3600x2260 window, twice
/// what blending it takes, and a frame makes a dozen. What waits here is volatile, so the system can take it back.
final class PlexampBufferPool: @unchecked Sendable {
    static let shared = PlexampBufferPool()
    static let device = MTLCreateSystemDefaultDevice()
    /// About five full 3600x2260 pictures.
    private static let limit = 160 << 20
    private let lock = NSLock()
    private var free: [MTLBuffer] = []

    /// A buffer of `length` bytes, holding whatever was last in it, or nothing once the system has discarded it (a volatile
    /// buffer's `.empty`): a caller that doesn't clear it must overwrite all of it.
    func take(_ length: Int, _ device: MTLDevice) -> MTLBuffer? {
        let kept = lock.withLock { free.lastIndex { $0.length == length && $0.device === device }.map { free.remove(at: $0) } }
        guard let kept else { return device.makeBuffer(length: length, options: .storageModeShared) }
        kept.setPurgeableState(.nonVolatile)
        return kept
    }

    /// Takes a buffer nothing reads any more; the ones let go longest ago make room, as a resize's sizes don't come back.
    func give(_ buffer: MTLBuffer) {
        buffer.setPurgeableState(.volatile)
        lock.withLock {
            free.append(buffer)
            var bytes = free.reduce(0) { $0 + $1.length }
            while bytes > Self.limit { bytes -= free.removeFirst().length }
        }
    }
}
