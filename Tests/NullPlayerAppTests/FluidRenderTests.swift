import XCTest
import OpenGL.GL3
@testable import NullPlayer

/// NullPlayer-Fluid in an offscreen GL 3.2 core context, the host's profile: every pass compiles
/// and the pours paint something on the canvas, in every palette. With `FLUID_RENDER_DIR` set,
/// each palette runs for
/// `FLUID_SECONDS` (default 4) of simulated 120 BPM music and writes PNG frames there
/// (the `fluid-vis` skill).
final class FluidRenderTests: XCTestCase {
    private let size = (width: 640, height: 360)

    func testEveryPalettePaintsAPour() throws {
        let context = try Self.makeContext()
        defer { CGLSetCurrentContext(nil); CGLDestroyContext(context) }

        var fbo: GLuint = 0, colour: GLuint = 0
        glGenFramebuffers(1, &fbo)
        glGenRenderbuffers(1, &colour)
        glBindRenderbuffer(GLenum(GL_RENDERBUFFER), colour)
        glRenderbufferStorage(GLenum(GL_RENDERBUFFER), GLenum(GL_RGBA8), GLsizei(size.width), GLsizei(size.height))
        glBindFramebuffer(GLenum(GL_FRAMEBUFFER), fbo)
        glFramebufferRenderbuffer(GLenum(GL_FRAMEBUFFER), GLenum(GL_COLOR_ATTACHMENT0), GLenum(GL_RENDERBUFFER), colour)
        defer { glDeleteFramebuffers(1, &fbo); glDeleteRenderbuffers(1, &colour) }

        let outDir = ProcessInfo.processInfo.environment["FLUID_RENDER_DIR"].map(URL.init(fileURLWithPath:))
        let seconds = outDir == nil ? 1.0 : ProcessInfo.processInfo.environment["FLUID_SECONDS"].flatMap(Double.init) ?? 4

        let savedFinish = UserDefaults.standard.object(forKey: FluidEngine.finishKey)
        defer { UserDefaults.standard.set(savedFinish, forKey: FluidEngine.finishKey) }
        for finish in FluidFinish.allCases {
        UserDefaults.standard.set(finish.rawValue, forKey: FluidEngine.finishKey)
        for (index, palette) in FluidPalette.all.enumerated() {
            let name = "\(palette.name)-\(finish)"
            let engine = FluidEngine(width: size.width, height: size.height)
            XCTAssertTrue(engine.isAvailable)
            defer { engine.cleanup() }
            engine.selectPreset(at: index, hardCut: true)
            let start = CACurrentMediaTime()
            var lastPost = start, frame = 0, nextBeat = start
            var baseline: [UInt8]?
            while CACurrentMediaTime() - start < seconds {
                let now = CACurrentMediaTime()
                let isBeat = now >= nextBeat
                if isBeat { nextBeat += 0.5 }
                NotificationCenter.default.post(name: .audioBeatsUpdated, object: nil,
                                                userInfo: ["beats": [isBeat], "hopMs": (now - lastPost) * 1000])
                lastPost = now
                let kick = Float(max(0, 1 - (now - (nextBeat - 0.5)) * 4))
                engine.setSpectrum((0..<256).map { $0 < 4 ? 0.2 + 0.8 * kick : $0 < 24 ? 0.4 : 0.15 })
                glBindFramebuffer(GLenum(GL_FRAMEBUFFER), fbo)
                engine.renderFrame()
                glFinish()
                if baseline == nil { baseline = pixels() }
                frame += 1
                if let outDir, frame % 30 == 0 {
                    try write(to: outDir.appendingPathComponent("\(name)-\(frame).png"))
                }
            }
            XCTAssertEqual(glGetError(), GLenum(GL_NO_ERROR), name)
            // The first frame is the baseline, so the studio's gradient and lighting do not count as paint.
            let first = try XCTUnwrap(baseline)
            XCTAssertGreaterThan(changedPixels(since: first), size.width * size.height / 100, "\(name) poured nothing")
        }
        }
    }

    /// A failed allocation leaves the host's framebuffer bound and reports the frame undrawn, and
    /// going back to the size that last worked allocates again rather than drawing into the
    /// deleted targets.
    func testFailedAllocationRetriesAtTheEarlierSize() throws {
        let context = try Self.makeContext()
        defer { CGLSetCurrentContext(nil); CGLDestroyContext(context) }
        var fbo: GLuint = 0, colour: GLuint = 0
        glGenFramebuffers(1, &fbo)
        glGenRenderbuffers(1, &colour)
        glBindRenderbuffer(GLenum(GL_RENDERBUFFER), colour)
        glRenderbufferStorage(GLenum(GL_RENDERBUFFER), GLenum(GL_RGBA8), GLsizei(size.width), GLsizei(size.height))
        glBindFramebuffer(GLenum(GL_FRAMEBUFFER), fbo)
        glFramebufferRenderbuffer(GLenum(GL_FRAMEBUFFER), GLenum(GL_COLOR_ATTACHMENT0), GLenum(GL_RENDERBUFFER), colour)
        defer { glDeleteFramebuffers(1, &fbo); glDeleteRenderbuffers(1, &colour) }

        let engine = FluidEngine(width: size.width, height: size.height)
        XCTAssertTrue(engine.isAvailable)
        defer { engine.cleanup() }
        func frame() {
            glBindFramebuffer(GLenum(GL_FRAMEBUFFER), fbo)
            engine.renderFrame()
            glFinish()
        }
        frame()
        XCTAssertTrue(engine.drewLastFrame)

        engine.setViewportSize(width: size.width / 2, height: size.height / 2)
        engine.failsNextAllocationForTesting = true
        frame()
        XCTAssertFalse(engine.drewLastFrame, "a failed allocation reported a drawn frame")
        var bound: GLint = 0
        glGetIntegerv(GLenum(GL_DRAW_FRAMEBUFFER_BINDING), &bound)
        XCTAssertEqual(GLuint(bound), fbo, "a failed allocation left the engine's framebuffer bound")
        while glGetError() != GLenum(GL_NO_ERROR) {}

        engine.setViewportSize(width: size.width, height: size.height)
        frame()
        XCTAssertTrue(engine.drewLastFrame)
        XCTAssertEqual(glGetError(), GLenum(GL_NO_ERROR), "drew into the deleted targets")
    }

    private func pixels() -> [UInt8] {
        var data = [UInt8](repeating: 0, count: size.width * size.height * 4)
        glReadPixels(0, 0, GLsizei(size.width), GLsizei(size.height), GLenum(GL_RGBA), GLenum(GL_UNSIGNED_BYTE), &data)
        return data
    }

    /// Pixels that have moved, in 16-level steps per channel, away from the baseline frame.
    private func changedPixels(since baseline: [UInt8]) -> Int {
        let data = pixels()
        return stride(from: 0, to: data.count, by: 4).filter { i in
            (0..<3).reduce(0) { $0 + abs(Int(data[i + $1]) / 16 - Int(baseline[i + $1]) / 16) } > 3
        }.count
    }

    private func write(to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = pixels()
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size.width, pixelsHigh: size.height,
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: size.width * 4, bitsPerPixel: 32)!
        // GL rows run bottom-up.
        for y in 0..<size.height {
            let src = (size.height - 1 - y) * size.width * 4
            for i in 0..<size.width * 4 { rep.bitmapData![y * size.width * 4 + i] = i % 4 == 3 ? 255 : data[src + i] }
        }
        try rep.representation(using: .png, properties: [:])!.write(to: url)
    }

    private static func makeContext() throws -> CGLContextObj {
        let attributes: [CGLPixelFormatAttribute] = [
            kCGLPFAOpenGLProfile, CGLPixelFormatAttribute(UInt32(kCGLOGLPVersion_3_2_Core.rawValue)),
            kCGLPFAAllowOfflineRenderers, CGLPixelFormatAttribute(0),
        ]
        var format: CGLPixelFormatObj?
        var count: GLint = 0
        CGLChoosePixelFormat(attributes, &format, &count)
        guard let format else { throw XCTSkip("no GL 3.2 core pixel format") }
        defer { CGLDestroyPixelFormat(format) }
        var context: CGLContextObj?
        CGLCreateContext(format, nil, &context)
        guard let context else { throw XCTSkip("no GL context") }
        CGLSetCurrentContext(context)
        return context
    }
}
