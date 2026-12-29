import AppKit
import XCTest
@testable import NullPlayer

/// The wheel over the player window is the volume, 5% a step, in the families whose skins have no use for it.
/// Classic, AIMP and `.wal` (`WinampModernWheelVolumeTests`) have more to decide.
@MainActor
final class WheelVolumeTests: XCTestCase {
    private var engine: AudioEngine { WindowManager.shared.audioEngine }
    private let frame = NSRect(x: 0, y: 0, width: 200, height: 200)

    override func setUp() async throws {
        let volume = engine.volume
        addTeardownBlock { @MainActor in WindowManager.shared.audioEngine.volume = volume }
        engine.volume = 0.5
    }

    func testOriginalAndAudion() throws {
        for view in [ModernMainWindowView(frame: frame), AudionFaceMainView(frame: frame)] {
            engine.volume = 0.5
            try turnWheel(1, over: view)
            XCTAssertEqual(engine.volume, 0.55, accuracy: 0.001, "\(type(of: view))")
            try turnWheel(-24, precise: true, over: view)
            XCTAssertEqual(engine.volume, 0.45, accuracy: 0.001, "\(type(of: view))")
        }
    }

    func testAnAudionFacesOpenPopupFollows() throws {
        let view = AudionFaceMainView(frame: frame)
        view.volumeSlider.value = 0.5
        try turnWheel(1, over: view)
        XCTAssertEqual(view.volumeSlider.value, 0.55, accuracy: 0.001)
    }

    /// From the engine's volume: the arrow keys leave the skin's own behind while nothing plays.
    func testASoniqueSkinTurnsItsKnob() throws {
        let view = SoniqueSkinMainView(frame: frame)
        view.state.host.volume = 0.9
        view.onDial = { [engine] control, value in
            XCTAssertEqual(control, .volume)
            engine.volume = Float(value)
        }
        try turnWheel(1, over: view)
        try turnWheel(1, over: view)
        XCTAssertEqual(engine.volume, 0.6, accuracy: 0.001)
    }

    func testAWMPSkinAsksItsHost() throws {
        let view = WMPMainView(frame: frame)
        var snapshot = WMPHostSnapshot()
        snapshot.volume = 0.98
        view.refreshHostState(snapshot)
        var asked: [Double] = []
        view.onAction = { action, value in
            XCTAssertEqual(action, .volume)
            asked.append(value?.finiteNumber ?? -1)
        }
        try turnWheel(1, over: view)
        XCTAssertEqual(asked, [], "a window the skin opened beside its player")
        view.isPlayerView = true
        try turnWheel(1, over: view)
        try turnWheel(-1, over: view)
        XCTAssertEqual(asked.count, 2)
        XCTAssertEqual(asked[0], 1, accuracy: 0.001, "no louder than full")
        XCTAssertEqual(asked[1], 0.93, accuracy: 0.001)
    }

    /// With nothing playing there is no clock tick to settle the skin's own volume control.
    func testAStoppedWMPSkinsControlFollows() async throws {
        let suite = "WheelVolumeTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let importer = WMPSkinImporter(directoryURL: try WMPSkinTestSupport.temporaryDirectory(), defaults: defaults)
        _ = try await importer.importSkin(from: try WMPSkinTestSupport.makeArchive([WMPTestArchiveEntry("skin.wms", data: Data("""
        <THEME><VIEW id="main" width="120" height="80">
          <CUSTOMSLIDER id="volume" left="0" top="0" width="100" height="10" min="0" max="100"
                        value="wmpprop:player.settings.volume" value_onchange="theme.savePreference('shown', String(value));"/>
        </VIEW></THEME>
        """.utf8))], filename: "Wheel.wmz"))
        let controller = WMPMainWindowController(importer: importer)
        func shown() -> Double? {
            defaults.dictionaryRepresentation().filter { $0.key.hasPrefix("wmp.preferences.") }
                .compactMap { ($0.value as? [String: String])?["shown"] }.first.flatMap(Double.init)
        }
        func wait(for value: Double) async throws {
            for _ in 0..<300 where abs((shown() ?? -1) - value) > 0.5 { try await Task.sleep(for: .milliseconds(10)) }
            XCTAssertEqual(shown() ?? -1, value, accuracy: 0.5)
        }
        try await wait(for: 50)
        try turnWheel(1, over: try XCTUnwrap(controller.window?.contentView as? WMPMainView))
        XCTAssertEqual(engine.volume, 0.55, accuracy: 0.001)
        try await wait(for: 55)
    }

    /// A Plexamp skin's wheel scrolls to the queue below the player where it has one, and a trackpad pulls the player.
    func testAPlexampSkinsWheelIsTheVolumeOnlyWhereNothingScrolls() throws {
        for (below, precise, volume) in [(false, false, 0.55), (true, false, 0.5), (false, true, 0.5)] as [(Bool, Bool, Float)] {
            var json: [String: Any] = ["format": 0, "name": "Wheel", "program": "", "root": ["type": "box", "style": ["flex": 1]]]
            if below { json["below"] = ["type": "box", "style": ["height": 400]] }
            let view = PlexampSkinMainView(frame: frame)
            view.skin = try PlexampSkin(package: PlexampSkinPackage(url: URL(fileURLWithPath: "/wheel.json"), name: "Wheel",
                                                                    json: json, root: nil))
            view.drawFrame(waiting: true)
            engine.volume = 0.5
            try turnWheel(precise ? 24 : 1, precise: precise, over: view)
            view.drawFrame(waiting: true)
            XCTAssertEqual(engine.volume, volume, accuracy: 0.001, "a page below: \(below), a trackpad: \(precise)")
        }
    }

    /// The same turn of the wheel is louder over the skin's own volume control and beside it, natural scrolling or not.
    func testAPlexampSkinsWheelHasOneDirection() throws {
        let json: [String: Any] = ["format": 0, "name": "Wheel", "program": "", "root": [
            "type": "box", "style": ["flex": 1], "children": [["type": "volume", "style": ["height": 40]]]]]
        let view = PlexampSkinMainView(frame: frame)
        view.skin = try PlexampSkin(package: PlexampSkinPackage(url: URL(fileURLWithPath: "/wheel.json"), name: "Wheel",
                                                                json: json, root: nil))
        view.drawFrame(waiting: true)
        let places = stride(from: 0.5, to: 200, by: 10).map { NSPoint(x: 100, y: $0) }
        let control = try XCTUnwrap(places.first { view.hit($0)?.node.type == "volume" })
        let bare = try XCTUnwrap(places.last { view.hit($0) == nil })
        for (place, step) in [(control, 1.0 / 32), (bare, 0.05)] {
            for natural in [false, true] {
                engine.volume = 0.5
                try turnWheel(natural ? -1 : 1, natural: natural, over: view, at: place)
                view.drawFrame(waiting: true)
                XCTAssertEqual(Double(engine.volume), 0.5 + step, accuracy: 0.001, "natural scrolling: \(natural)")
            }
        }
    }
}

extension XCTestCase {
    /// A mouse wheel's notches, or a trackpad's points, at a point in `view`: its middle, unless given. `natural` says
    /// natural scrolling turned `amount` round.
    func turnWheel(_ amount: Int32, precise: Bool = false, natural: Bool = false, over view: NSView, at point: NSPoint? = nil) throws {
        let event = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: precise ? .pixel : .line,
                                          wheelCount: 1, wheel1: amount, wheel2: 0, wheel3: 0))
        if precise { event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1) }
        // The field `isDirectionInvertedFromDevice` reads, which has no public name.
        if natural { event.setIntegerValueField(try XCTUnwrap(CGEventField(rawValue: 137)), value: 1) }
        // With no window an event's place in one is its place on the screen.
        let place = view.convert(point ?? NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
        event.location = CGPoint(x: place.x, y: CGDisplayBounds(CGMainDisplayID()).height - place.y)
        let turn = try XCTUnwrap(NSEvent(cgEvent: event))
        XCTAssertEqual(turn.isDirectionInvertedFromDevice, natural)
        view.scrollWheel(with: turn)
    }
}
