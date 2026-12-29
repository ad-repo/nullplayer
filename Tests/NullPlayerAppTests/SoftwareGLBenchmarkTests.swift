import XCTest
import OpenGL.GL3
@testable import NullPlayer

/// Every engine on Apple's software renderer at several sizes: ms per frame, wall and CPU.
/// Runs only with `SOFTWARE_GL_BENCH=1`; `SOFTWARE_GL_ENGINES` limits the engines.
final class SoftwareGLBenchmarkTests: XCTestCase {
    func testFrameCost() throws {
        let env = ProcessInfo.processInfo.environment
        guard env["SOFTWARE_GL_BENCH"] == "1" else { throw XCTSkip("set SOFTWARE_GL_BENCH=1") }
        let only = env["SOFTWARE_GL_ENGINES"]?.split(separator: ",").map(String.init)
        UserDefaults.standard.set(true, forKey: VisualizationGLView.forceSoftwareRendererKey)
        defer { UserDefaults.standard.removeObject(forKey: VisualizationGLView.forceSoftwareRendererKey) }

        for type in VisualizationType.allCases {
            guard only.map({ $0.contains("\(type)") }) ?? !type.needsGPU else { continue }
            // An explicit pick that needs the GPU would time its clear-and-readback path, not the engine.
            if type.needsGPU {
                print("BENCH SKIP \(type): needs a GPU, which this software renderer does not have")
                continue
            }
            for (width, height) in [(400, 225), (640, 360), (1280, 720)] {
                let view = try XCTUnwrap(VisualizationGLView(frame: NSRect(x: 0, y: 0, width: width, height: height),
                                                             pixelFormat: nil))
                XCTAssertTrue(view.isSoftwareRendered)
                view.switchEngine(to: type, forceReload: true, persistPreference: false)
                var phase: Float = 0
                func frame() -> CGImage? {
                    view.updatePCM((0..<512).map { 0.6 * sin(phase + Float($0) * 0.05) + 0.3 * sin(Float($0) * 0.31) })
                    phase += 0.7
                    return view.renderOffscreenImage(pixelWidth: width, pixelHeight: height)
                }
                // Warm-up: engine creation, projectM's preset scan and its first-frame delays.
                let ready = Date().addingTimeInterval(1)
                while Date() < ready { _ = frame(); RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }

                var usage = rusage()
                getrusage(RUSAGE_SELF, &usage)
                func cpu(_ u: rusage) -> Double {
                    Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6
                }
                let cpu0 = cpu(usage), start = CACurrentMediaTime()
                var frames = 0
                var last: CGImage?
                while CACurrentMediaTime() - start < 1 || frames < 3 { last = frame() ?? last; frames += 1 }
                let wall = CACurrentMediaTime() - start
                getrusage(RUSAGE_SELF, &usage)
                let bytes = last?.dataProvider?.data as Data? ?? Data()
                let lit = stride(from: 0, to: bytes.count, by: 4).filter { Int(bytes[$0]) + Int(bytes[$0 + 1]) + Int(bytes[$0 + 2]) > 60 }.count
                print(String(format: "BENCH %@ %dx%d wall=%.1fms cpu=%.1fms fps=%.0f lit=%d%%", "\(type)", width, height,
                             wall / Double(frames) * 1000, (cpu(usage) - cpu0) / Double(frames) * 1000,
                             Double(frames) / wall, 100 * lit / max(1, width * height)))
            }
        }
    }
}
