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

    /// Marble Mode's hidden windows go on drawing, which every view decides by its window's `occlusionState`; Tamagotchi
    /// Mode's rest. Either way the windows are told to look again, and answer for themselves once back.
    func testOnlyAStandInThatShowsTheWindowsKeepsThemDrawing() throws {
        SoundEffectWindowController.show(.flanger)
        defer { SoundEffectWindowController.openWindows.forEach { $0.close() } }
        let window = try XCTUnwrap(SoundEffectWindowController.openWindows.first)
        let other = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 10, height: 10), styleMask: [], backing: .buffered, defer: true)
        other.isReleasedWhenClosed = false
        for keepsDrawing in [true, false] {
            let standIn = try XCTUnwrap(WindowStandIn.begin(keepsDrawing: keepsDrawing, onRestore: {}))
            defer { standIn.abandon() }
            var told = 0
            let observer = NotificationCenter.default.addObserver(
                forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: nil) { _ in told += 1 }
            defer { NotificationCenter.default.removeObserver(observer) }
            standIn.hide()
            XCTAssertEqual(window.alphaValue, 0)
            XCTAssertFalse(other.occlusionState.contains(.visible), "a window that is not hidden by the stand-in")
            if keepsDrawing {
                XCTAssertTrue(window.occlusionState.contains(.visible))
                XCTAssertEqual(told, 1)
            }
            // The window server has not looked yet: drop the window, so its own answer is known.
            window.orderOut(nil)
            XCTAssertEqual(window.occlusionState.contains(.visible), keepsDrawing)
            standIn.abandon()
            XCTAssertFalse(window.occlusionState.contains(.visible), "it answers for itself again")
            window.orderFront(nil)
        }
    }
}
