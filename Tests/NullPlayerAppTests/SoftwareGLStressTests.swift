import XCTest
@testable import NullPlayer

/// The real view in a real window on the software renderer, through preset changes, engine
/// switches and the resizes they cause. Only with `SOFTWARE_GL_STRESS=<seconds>`.
final class SoftwareGLStressTests: XCTestCase {
    func testPresetsAndResizes() throws {
        guard let seconds = ProcessInfo.processInfo.environment["SOFTWARE_GL_STRESS"].flatMap(Double.init) else {
            throw XCTSkip("set SOFTWARE_GL_STRESS=<seconds>")
        }
        UserDefaults.standard.set(true, forKey: VisualizationGLView.forceSoftwareRendererKey)
        defer { UserDefaults.standard.removeObject(forKey: VisualizationGLView.forceSoftwareRendererKey) }
        let window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 540, height: 570),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let view = try XCTUnwrap(VisualizationGLView(frame: NSRect(x: 0, y: 0, width: 540, height: 570), pixelFormat: nil))
        window.contentView = view
        window.orderFrontRegardless()
        view.startRendering()
        defer { view.stopRendering(); window.close() }
        let end = Date().addingTimeInterval(seconds)
        var step = 0
        while Date() < end {
            view.updatePCM((0..<512).map { 0.7 * sin(Float($0 + step) * 0.07) })
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            step += 1
            if step % 7 == 0 {
                let sizes = [(540, 570), (300, 200), (900, 300), (150, 120), (700, 700), (320, 600)]
                let size = sizes[step / 7 % sizes.count]
                window.setContentSize(NSSize(width: size.0, height: size.1))
            }
            if step % 60 == 0 { view.stepEnginePreset(by: 1) }
            if step % 400 == 0 { view.switchEngine(to: .projectM, forceReload: true, persistPreference: false) }
        }
    }
}
