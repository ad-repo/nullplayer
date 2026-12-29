import AppKit
import Metal
import XCTest
@testable import NullPlayer

/// The GPU frame tap: a frame is scaled before its readback, and the final frame is not left to the rate limit.
final class FrameTapTests: XCTestCase {
    private func texture(_ device: MTLDevice, width: Int, height: Int, bgra: [UInt8]) -> MTLTexture {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = [.shaderRead]
        descriptor.storageMode = .shared
        let texture = device.makeTexture(descriptor: descriptor)!
        let pixels = [UInt8](repeating: 0, count: width * height * 4).enumerated().map { bgra[$0.offset % 4] }
        texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: pixels, bytesPerRow: width * 4)
        return texture
    }

    /// Copies `texture` through `tap` and waits for the frame to land.
    private func copy(_ texture: MTLTexture, through tap: FrameTap, queue: MTLCommandQueue, final: Bool = false) -> CGImage? {
        let before = tap.latest
        let buffer = queue.makeCommandBuffer()!
        tap.copy(texture, in: buffer, final: final)
        buffer.commit()
        buffer.waitUntilCompleted()
        // The store runs on a completion handler, after the buffer is done.
        for _ in 0..<300 where tap.latest === before { Thread.sleep(forTimeInterval: 0.01) }
        return tap.latest
    }

    private func firstPixel(_ image: CGImage) -> [UInt8] {
        let data = image.dataProvider!.data! as Data
        return Array(data.prefix(4))
    }

    func testAFrameIsScaledBeforeTheReadback() throws {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice(), "no Metal device")
        let queue = try XCTUnwrap(device.makeCommandQueue())
        let tap = FrameTap()
        tap.isOn = true
        tap.maxSide = 100
        let frame = try XCTUnwrap(copy(texture(device, width: 800, height: 600, bgra: [0, 0, 255, 255]), through: tap, queue: queue))
        // The shorter side is 100 pixels, as `maxSide` asks, and the aspect is kept.
        XCTAssertEqual(frame.height, 100)
        XCTAssertEqual(frame.width, 133)
    }

    /// The clock is held still, so both copies fall in one rate window whatever the GPU takes: an ordinary copy is refused
    /// there, and the final one is still admitted and kept.
    func testTheFinalFrameIsNotLeftToTheRateLimit() throws {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice(), "no Metal device")
        let queue = try XCTUnwrap(device.makeCommandQueue())
        var time: TimeInterval = 100
        let tap = FrameTap(now: { time })
        tap.isOn = true
        let white = try XCTUnwrap(copy(texture(device, width: 64, height: 64, bgra: [255, 255, 255, 255]), through: tap, queue: queue))
        XCTAssertEqual(firstPixel(white), [255, 255, 255, 255])
        XCTAssertNil(tap.admit(), "an ordinary copy inside the window must be refused")
        let black = try XCTUnwrap(copy(texture(device, width: 64, height: 64, bgra: [0, 0, 0, 255]), through: tap, queue: queue, final: true))
        XCTAssertEqual(firstPixel(black), [0, 0, 0, 255])
        time += 1
        XCTAssertNotNil(tap.admit(), "the window passes once the clock moves on")
    }

    /// A copy admitted before the tap was switched off is dropped, not stored into the tap switched on again.
    func testACopyFromBeforeSwitchingOffIsDropped() throws {
        let tap = FrameTap()
        tap.isOn = true
        let admitted = try XCTUnwrap(tap.admit())
        tap.isOn = false
        tap.isOn = true
        let rows = Data(repeating: 0, count: 4 * 4 * 4)
        tap.store(rows, width: 4, height: 4, rowBytes: 16, generation: admitted)
        XCTAssertNil(tap.latest)
        tap.store(rows, width: 4, height: 4, rowBytes: 16, generation: tap.generation)
        XCTAssertNotNil(tap.latest)
    }
}

/// A GPU-drawn view that is drawn at its own `alphaValue` in a picture of its window.
final class PictureOpacityTests: XCTestCase {
    private final class PicturedStub: NSView, GPUPicturedView {
        let frameTap = FrameTap()
    }

    private func centre(_ image: CGImage) -> [UInt8] {
        let data = image.dataProvider!.data! as Data
        let offset = (image.height / 2 * image.width + image.width / 2) * 4
        return Array(data[offset..<offset + 4])
    }

    func testAGPUViewIsComposedAtItsOpacity() throws {
        for alpha: CGFloat in [1, 0.5] {
            let container = NSView(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
            let window = NSWindow(contentRect: container.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.contentView = container
            let stub = PicturedStub(frame: container.bounds)
            stub.alphaValue = alpha
            container.addSubview(stub)
            stub.frameTap.isOn = true
            // A white frame: premultiplied BGRA, so the composed alpha shows the opacity.
            stub.frameTap.store(Data(repeating: 255, count: 100 * 100 * 4), width: 100, height: 100, rowBytes: 400,
                                generation: stub.frameTap.generation)
            let picture = try XCTUnwrap(container.shownPicture())
            let expected = CGFloat(255) * alpha
            XCTAssertEqual(CGFloat(centre(picture)[3]), expected, accuracy: 2, "alpha \(alpha)")
            XCTAssertEqual(CGFloat(centre(picture)[0]), expected, accuracy: 2, "alpha \(alpha)")
        }
    }
}
