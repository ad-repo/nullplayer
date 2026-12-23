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
        // Each key's lamp is drawn inside the key's own rect, found by its control name.
        let names = ["Btn_VU", "Btn_PM1", "Btn_PM2"]
        let rects = try Dictionary(uniqueKeysWithValues: names.map { name -> (String, CGRect) in
            (name, try XCTUnwrap(view.drawnFrame?.targets.first { $0.name == name }).rect)
        })
        /// The lit pixels inside `rect`: a lamp draws green where the key's other lamps stay dark.
        func litCount(in rect: CGRect) throws -> Int {
            let image = try XCTUnwrap(view.drawnFrame?.image)
            let rep = NSBitmapImageRep(cgImage: image)
            var count = 0
            for y in Int(rect.minY)..<Int(rect.maxY) {
                for x in Int(rect.minX)..<Int(rect.maxX) {
                    let color = try XCTUnwrap(rep.colorAt(x: x * image.width / Int(size.width), y: y * image.height / Int(size.height)))
                    if color.greenComponent - color.redComponent > 0.5 { count += 1 }
                }
            }
            return count
        }
        for (page, name) in names.enumerated().reversed() {
            let key = try XCTUnwrap(view.drawnFrame?.targets.first { $0.name == name })
            view.activate(key, at: .zero)
            runtime.tick()
            XCTAssertEqual(runtime.flow.activePage("Indicator"), page, name)
            XCTAssertGreaterThan(try litCount(in: try XCTUnwrap(rects[name])), 0, "\(name) lamp")
            for other in names where other != name {
                XCTAssertEqual(try litCount(in: try XCTUnwrap(rects[other])), 0, "\(other) lamp, \(name) chosen")
            }
        }
    }
}
