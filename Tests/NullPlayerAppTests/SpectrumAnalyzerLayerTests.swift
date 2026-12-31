import AppKit
import XCTest
@testable import NullPlayer

/// vis_classic copies its frame into the drawable, which a `framebufferOnly` layer refuses: one such frame and it never draws again.
final class SpectrumAnalyzerLayerTests: XCTestCase {
    func testAFrameLeavesTheLayerOpenToWhatCopiesIt() throws {
        _ = NSApplication.shared
        let view = SpectrumAnalyzerView(frame: NSRect(x: 0, y: 0, width: 64, height: 32))
        view.isEmbedded = true  // So the mode is not saved.
        view.layoutSubtreeIfNeeded()
        guard let layer = view.layer?.sublayers?.compactMap({ $0 as? CAMetalLayer }).first else { throw XCTSkip("no Metal device") }
        /// Stopping draws a black frame.
        func frame() {
            NotificationCenter.default.post(name: .audioPlaybackStateChanged, object: nil, userInfo: ["state": PlaybackState.stopped])
        }
        view.qualityMode = .visClassicExact
        frame()
        XCTAssertFalse(layer.framebufferOnly, "vis_classic")
        view.qualityMode = .flame
        frame()
        XCTAssertTrue(layer.framebufferOnly, "nothing copies it")
        view.frameTap.isOn = true
        frame()
        XCTAssertFalse(layer.framebufferOnly, "a marble's picture")
        view.frameTap.isOn = false
        view.qualityMode = .visClassicExact
        frame()
        XCTAssertFalse(layer.framebufferOnly, "vis_classic after a marble")
    }
}
