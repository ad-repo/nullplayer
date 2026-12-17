import AppKit
import XCTest
@testable import NullPlayer

/// Sony ES-Style Silver 2's VU, PM1 and PM2 keys (AIMP 3, `Action` on a mode's `Visibility`) show
/// their meter's page, and their lamps follow, through a live window view.
@MainActor
final class AIMPSkinPageKeyTests: XCTestCase {
    func testTheMeterModeKeysTurnTheIndicatorAndLightTheirLamp() throws {
        let skin = try AIMPCorpusSkin.load("sony_es-style_silver_2.acs3")
        let size = try XCTUnwrap(AIMPSkinRenderer.naturalSize(skin))
        let view = AIMPSkinMainView(frame: CGRect(origin: .zero, size: size))
        view.scheduler.timing = .probe(clock: 1000)
        var player = AIMPSkinPlayerSnapshot.probe
        player.playState = .playing
        let runtime = AIMPSkinRuntime(skin: skin, player: player)
        runtime.scripts.timing = .inline
        view.runtime = runtime
        runtime.start()
        defer { runtime.stop() }
        runtime.tick()
        // Each key's lamp, left of its key's middle.
        let lamps = [("Btn_VU", 209), ("Btn_PM1", 263), ("Btn_PM2", 319)]
        func lit(_ x: Int) throws -> Bool {
            let image = try XCTUnwrap(view.drawnFrame?.image)
            let color = try XCTUnwrap(NSBitmapImageRep(cgImage: image).colorAt(x: x * image.width / Int(size.width),
                                                                                  y: 155 * image.height / Int(size.height)))
            return color.greenComponent - color.redComponent > 0.5
        }
        for (page, (name, lamp)) in lamps.enumerated().reversed() {
            let key = try XCTUnwrap(view.drawnFrame?.targets.first { $0.name == name })
            view.activate(key, at: .zero)
            runtime.tick()
            XCTAssertEqual(runtime.flow.activePage("Indicator"), page, name)
            XCTAssertTrue(try lit(lamp), "\(name) lamp")
            for (other, otherLamp) in lamps where other != name { XCTAssertFalse(try lit(otherLamp), "\(other) lamp, \(name) chosen") }
        }
    }
}
