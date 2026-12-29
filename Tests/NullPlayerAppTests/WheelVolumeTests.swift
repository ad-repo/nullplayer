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

    func testASoniqueSkinTurnsItsKnob() throws {
        let view = SoniqueSkinMainView(frame: frame)
        view.state.host.volume = 0.5
        view.onDial = { control, value in
            XCTAssertEqual(control, .volume)
            view.state.host.volume = value
        }
        try turnWheel(1, over: view)
        try turnWheel(1, over: view)
        XCTAssertEqual(view.state.host.volume, 0.6, accuracy: 0.001)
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
        try turnWheel(-1, over: view)
        XCTAssertEqual(asked.count, 2)
        XCTAssertEqual(asked[0], 1, accuracy: 0.001, "no louder than full")
        XCTAssertEqual(asked[1], 0.93, accuracy: 0.001)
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
}

extension XCTestCase {
    /// A mouse wheel's notches, or a trackpad's points, at a point in `view`: its middle, unless given.
    func turnWheel(_ amount: Int32, precise: Bool = false, over view: NSView, at point: NSPoint? = nil) throws {
        let event = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: precise ? .pixel : .line,
                                          wheelCount: 1, wheel1: amount, wheel2: 0, wheel3: 0))
        if precise { event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1) }
        // With no window an event's place in one is its place on the screen.
        let place = view.convert(point ?? NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
        event.location = CGPoint(x: place.x, y: CGDisplayBounds(CGMainDisplayID()).height - place.y)
        view.scrollWheel(with: try XCTUnwrap(NSEvent(cgEvent: event)))
    }
}
