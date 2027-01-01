import AppKit
import XCTest
@testable import NullPlayer

/// The player's window as a skin is presented in it.
@MainActor
final class PlexampSkinMainWindowTests: XCTestCase {
    private func skin(_ name: String, _ more: [String: Any] = [:]) throws -> (skin: PlexampPresentedSkin, url: URL) {
        let json: [String: Any] = ["format": 0, "name": name, "root": ["type": "box", "style": ["flex": 1]]].merging(more) { $1 }
        let url = URL(fileURLWithPath: "/\(name).json")
        return (PlexampPresentedSkin(skin: try PlexampSkin(package: PlexampSkinPackage(url: url, name: name, json: json, root: nil))), url)
    }

    /// The skin worn at launch that fails is only logged, by the window's own load and by the restore's; picked again, it is told.
    func testALaunchSkinsFailureIsOnlyLogged() throws {
        let defaults = UserDefaults.standard, key = "plexampSkinName", saved = defaults.string(forKey: key)
        defer { if let saved { defaults.set(saved, forKey: key) } else { defaults.removeObject(forKey: key) } }
        defaults.set("No such skin", forKey: key)
        var isLaunching = true
        let controller = PlexampSkinMainWindowController(isLaunching: { isLaunching })
        XCTAssertNil(controller.untold)
        controller.reloadSelectedSkin()
        XCTAssertNil(controller.untold)
        isLaunching = false
        controller.reloadSelectedSkin(switching: true)
        XCTAssertEqual(controller.untold?.name, "No such skin")
    }

    /// A portrait-only skin makes a wide window tall, once, and the next skin with a landscape gets the wide one back.
    func testAPortraitOnlySkinIsGivenATallWindow() throws {
        let controller = PlexampSkinMainWindowController()
        controller.prepareForUITeardown()
        let window = try XCTUnwrap(controller.window)
        let wide = try skin("wide", ["landscape": "root"]), tall = try skin("tall")
        controller.present(wide, error: nil)
        let before = window.frame.size
        XCTAssertGreaterThan(before.width, before.height)

        controller.present(tall, error: nil)
        XCTAssertGreaterThanOrEqual(window.frame.height, window.frame.width * 1.6)
        controller.present(wide, error: nil)
        XCTAssertEqual(window.frame.size, before)

        // Sized by the user since: neither the same skin presented again nor the next one takes it from them.
        controller.present(tall, error: nil)
        window.setFrame(NSRect(origin: window.frame.origin, size: NSSize(width: 500, height: 400)), display: false)
        controller.present(tall, error: nil)
        XCTAssertEqual(window.frame.size, NSSize(width: 500, height: 400))
        controller.present(wide, error: nil)
        XCTAssertEqual(window.frame.size, NSSize(width: 500, height: 400))
    }

    func testATallWindowIsKeptAndANewOneStaysOnTheScreen() throws {
        let screen = NSRect(x: 0, y: 0, width: 1200, height: 700)
        XCTAssertNil(PlexampSkinMainWindowController.tallFrame(for: NSRect(x: 0, y: 0, width: 400, height: 660), on: screen))
        let made = try XCTUnwrap(PlexampSkinMainWindowController.tallFrame(for: NSRect(x: 1000, y: 300, width: 960, height: 640), on: screen))
        XCTAssertTrue(screen.contains(made), "\(made)")
    }

    /// The other windows follow a colour the listener changes with the skin's own key.
    func testTheWindowsFollowAKeyThatChangesTheSkinsColour() async throws {
        let name = "PlexampKeyTest"
        defer { UserDefaults.standard.removeObject(forKey: PlexampSkinSettingsStore.key(name)) }
        let controller = PlexampSkinMainWindowController()
        controller.prepareForUITeardown()
        controller.present(try skin(name, ["program": "state float red = 0; void main() {}",
                                           "root": ["type": "box", "style": ["flex": 1], "fill": "=red > 0.5 ? #802020 : #204080"]]), error: nil)
        let before = controller.surfaceStyle.background
        let view = try XCTUnwrap(controller.window?.contentView?.subviews.compactMap { $0 as? PlexampSkinMainView }.first)
        view.change { XCTAssertTrue($0.machine.keep("red", 1)) }
        for _ in 0..<50 where controller.surfaceStyle.background == before { try await Task.sleep(nanoseconds: 100_000_000) }
        let after = try XCTUnwrap(controller.surfaceStyle.background.usingColorSpace(.sRGB))
        XCTAssertGreaterThan(after.redComponent, after.blueComponent)
    }

    /// A key's colour change reaches the other windows while the program moves another kept value on every frame.
    func testAKeyReachesTheWindowsWhileAnotherKeptValueMovesEveryFrame() async throws {
        let name = "PlexampKeyBusyTest"
        defer { UserDefaults.standard.removeObject(forKey: PlexampSkinSettingsStore.key(name)) }
        let controller = PlexampSkinMainWindowController()
        controller.prepareForUITeardown()
        controller.present(try skin(name, ["program": "state float red = 0; state float ticker = 0; void main() { ticker = ticker + 1; }",
                                           "root": ["type": "box", "style": ["flex": 1], "fill": "=red > 0.5 ? #802020 : #204080"]]), error: nil)
        let view = try XCTUnwrap(controller.window?.contentView?.subviews.compactMap { $0 as? PlexampSkinMainView }.first)
        view.change { XCTAssertTrue($0.machine.keep("ticker", 0)) }
        view.change { XCTAssertTrue($0.machine.keep("red", 1)) }
        let deadline = Date().addingTimeInterval(3)
        var after = try XCTUnwrap(controller.surfaceStyle.background.usingColorSpace(.sRGB))
        while after.redComponent <= after.blueComponent, Date() < deadline {
            view.drawFrame(waiting: true)
            try await Task.sleep(nanoseconds: 50_000_000)
            after = try XCTUnwrap(controller.surfaceStyle.background.usingColorSpace(.sRGB))
        }
        XCTAssertGreaterThan(after.redComponent, after.blueComponent)
    }

    /// A skin's missing files and broken shaders are told, and it is worn all the same.
    func testASkinsProblemsAreListedAndItIsStillWorn() throws {
        let broken = try skin("broken", ["landscape": "root", "shaders": ["bad": "half4 main(float2 p) { return nonsense; }"],
                                         "root": ["type": "text", "text": "a", "font": "fonts/a.ttf", "images": ["atlas": "pictures/b.png"]]])
        XCTAssertEqual(broken.skin.problems.prefix(2), ["'fonts/a.ttf' is missing", "'pictures/b.png' is missing"])
        if MTLCreateSystemDefaultDevice() != nil {
            XCTAssertTrue(broken.skin.problems.last?.hasPrefix("shader 'bad' doesn't compile") == true, "\(broken.skin.problems)")
        }
        let controller = PlexampSkinMainWindowController()
        controller.prepareForUITeardown()
        controller.present(broken, error: nil)
        XCTAssertEqual(controller.loadedSkinURL, broken.url)
        XCTAssertEqual(try skin("sound").skin.problems, [])
    }
}
