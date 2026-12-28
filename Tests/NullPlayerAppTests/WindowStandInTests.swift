import XCTest
@testable import NullPlayer

final class WindowStandInTests: XCTestCase {
    /// Before sleep and power-off main waits for the state save, which writes defaults on its own queue: a settings
    /// observer that makes the writer wait for main hangs the app (#1292).
    func testASettingsWriteDoesNotWaitForMain() throws {
        // A stand-in needs a window to stand in for.
        SoundEffectWindowController.show(.flanger)
        defer { SoundEffectWindowController.openWindows.forEach { $0.close() } }
        let standIn = try XCTUnwrap(WindowStandIn.begin(onRestore: {}))
        defer { standIn.abandon() }
        let key = "WindowStandInTests.\(UUID().uuidString)"
        defer { UserDefaults.standard.removeObject(forKey: key) }
        let written = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            UserDefaults.standard.set(true, forKey: key)
            written.signal()
        }
        XCTAssertEqual(written.wait(timeout: .now() + 3), .success, "the write waits for the main thread")
    }
}
