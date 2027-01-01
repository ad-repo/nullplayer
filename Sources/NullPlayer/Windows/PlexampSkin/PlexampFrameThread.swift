import Accelerate
import AppKit
import CoreVideo
import Foundation
import IOSurface

/// What the frame thread works with: the stage it draws, handed over as a frame starts; the last frame's
/// pixels, to tell a skin at rest; and the frame drawn and not yet shown, which the main thread's tick
/// looks for without waiting (locked).
final class PlexampFrameState: @unchecked Sendable {
    typealias Finished = (image: IOSurface?, same: Bool, shown: PlexampFrameSnapshot?, planes: PlexampPlanes?, actions: [PlexampAction])
    var stage: PlexampSkinStage?
    var lastPixels: [CFData?] = []
    var lastMeshes: [PlexampShapeMesh] = []
    /// Made with the first frame a shape is worn for, and tried once: a lazy optional would make it again every frame it failed.
    private var shapeRenderer: PlexampShapeRenderer?
    private var isShapeRendererTried = false
    private var shapes: PlexampShapeRenderer? {
        if !isShapeRendererTried { isShapeRendererTried = true; shapeRenderer = PlexampShapeRenderer() }
        return shapeRenderer
    }
    let log: PlexampFrameLog
    init(log: String = "PLEXAMP_LIVE") { self.log = PlexampFrameLog(log) }
    /// The surfaces frames are shown in, reused once the window server is done with one, and the two handed
    /// out last, which may not be on screen yet.
    private var surfaces: [IOSurface] = []
    private var handedOut: [IOSurface] = []
    private let lock = NSLock()
    private var finished: Finished?

    var isFinished: Bool { lock.withLock { finished != nil } }
    func finish(_ frame: Finished) { lock.withLock { finished = frame } }
    func take() -> Finished? {
        lock.withLock {
            defer { finished = nil }
            return finished
        }
    }

    /// A frame copied into a surface the layer shows as it is: in BGRA, Core Animation's order, and tagged
    /// sRGB, so the window server matches its colours to the screen's on the GPU. Given a picture, Core
    /// Animation converts and colour-matches it on the main thread as the layer commits (6 ms of a Glass frame).
    func surface(_ image: CGImage) -> IOSurface? {
        guard let data = image.dataProvider?.data, let bytes = CFDataGetBytePtr(data),
              let surface = freeSurface(width: image.width, height: image.height) else { return nil }
        surface.lock(options: [], seed: nil)
        defer { surface.unlock(options: [], seed: nil) }
        var source = vImage_Buffer(data: UnsafeMutableRawPointer(mutating: bytes), height: vImagePixelCount(image.height),
                                   width: vImagePixelCount(image.width), rowBytes: image.bytesPerRow)
        var target = vImage_Buffer(data: surface.baseAddress, height: source.height, width: source.width, rowBytes: surface.bytesPerRow)
        guard vImagePermuteChannels_ARGB8888(&source, &target, [2, 1, 0, 3], vImage_Flags(kvImageNoFlags)) == kvImageNoError else { return nil }
        return surface
    }

    /// A frame in planes drawn on a shape's meshes, for a window of `window` points round a player of `player`.
    func surface(_ planes: PlexampPlanes, on meshes: [PlexampShapeMesh], player: CGSize, window: CGSize, pixelRatio: Double) -> IOSurface? {
        guard let shapes, let surface = freeSurface(width: PlexampValue.pixels((window.width * pixelRatio).rounded()), height: PlexampValue.pixels((window.height * pixelRatio).rounded())),
              shapes.draw(planes, on: meshes, player: player, window: window, into: surface) else { return nil }
        return surface
    }

    private func freeSurface(width: Int, height: Int) -> IOSurface? {
        surfaces.removeAll { $0.width != width || $0.height != height }
        guard let surface = surfaces.first(where: { s in !s.isInUse && !handedOut.contains { $0 === s } }) ?? makeSurface(width: width, height: height)
        else { return nil }
        handedOut = [surface] + handedOut.prefix(1)
        return surface
    }

    private func makeSurface(width: Int, height: Int) -> IOSurface? {
        guard surfaces.count < 4, let surface = IOSurface(properties: [.width: width, .height: height, .bytesPerElement: 4,
                                                                    .pixelFormat: kCVPixelFormatType_32BGRA]) else { return nil }
        if let icc = CGColorSpace(name: CGColorSpace.sRGB)?.copyICCData() {
            IOSurfaceSetValue(unsafeBitCast(surface, to: IOSurfaceRef.self), kIOSurfaceColorSpace, icc)
        }
        surfaces.append(surface)
        return surface
    }
}

/// With `PLEXAMP_FRAME_LOG` set, the frame thread logs `PLEXAMP_LIVE fps=… ms=…` (a shape's frames between the skin's: `PLEXAMP_TURN`) every two seconds: frames
/// drawn a second and the mean time each took (`plexamp-skin-guide/reference/harness.md` § *Frame cost*).
final class PlexampFrameLog {
    private let on = ProcessInfo.processInfo.environment["PLEXAMP_FRAME_LOG"] != nil
    private let name: String
    init(_ name: String) { self.name = name }
    private var since = CFAbsoluteTimeGetCurrent(), frames = 0, busy = 0.0, dropped = 0, same = 0, longest = 0.0, last = 0.0

    /// A frame drawn in `seconds`; `dropped` when no surface was free to show it in, `same` when it came out like the last.
    func note(_ seconds: Double, dropped wasDropped: Bool = false, same isSame: Bool = false) {
        guard on else { return }
        if isSame { same += 1 }
        frames += 1
        busy += seconds
        if wasDropped { dropped += 1 }
        let now = CFAbsoluteTimeGetCurrent()
        if last > 0 { longest = max(longest, now - last) }
        last = now
        guard now - since >= 2 else { return }
        NSLog("%@ fps=%.1f ms=%.2f dropped=%d same=%d gap=%.0f", name, Double(frames) / (now - since), busy * 1000 / Double(frames), dropped, same, longest * 1000)
        since = now; frames = 0; busy = 0; dropped = 0; same = 0; longest = 0
    }
}
