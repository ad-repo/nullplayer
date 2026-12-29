import AppKit
import XCTest
@testable import NullPlayer

/// The wheel over a `.wal` skin's player window is the volume, by Classic's step, where no list wants it.
final class WinampModernWheelVolumeTests: XCTestCase {
    private let host = WinampModernStubHost()
    private let queue = QueueHost()

    func testANotchOverThePlayerIsAVolumeStep() throws {
        let view = try player()
        try turn(1, over: view, x: 150, y: 10)
        XCTAssertEqual(host.volume, 0.55, accuracy: 0.001)
        try turn(-1, over: view, x: 150, y: 10)
        try turn(-1, over: view, x: 150, y: 10)
        XCTAssertEqual(host.volume, 0.45, accuracy: 0.001)
    }

    /// At once, not on the next clock tick, which a stopped player never has.
    func testTheSkinIsToldOfTheNewVolumeAtOnce() throws {
        let view = try player()
        try turn(1, over: view, x: 150, y: 10)
        XCTAssertEqual(view.scripts.announcedVolume, WinampModernScriptRuntime.volumeLevel(0.55))
    }

    func testATrackpadSwipeIsSummedIntoSteps() throws {
        let view = try player()
        try turn(5, precise: true, over: view, x: 150, y: 10)
        XCTAssertEqual(host.volume, 0.5, accuracy: 0.001, "less than a step so far")
        try turn(8, precise: true, over: view, x: 150, y: 10)
        XCTAssertEqual(host.volume, 0.55, accuracy: 0.001)
    }

    func testListsKeepTheWheel() throws {
        let view = try player()
        try turn(-1, over: view, x: 50, y: 50)
        XCTAssertEqual(view.renderer.playlistScrollOffsetForTesting, 1)
        let list = try XCTUnwrap(view.renderer.guiList(at: CGPoint(x: 50, y: 180)))
        WasabiGuiList.setItems((0..<50).map(String.init), on: list)
        try turn(-1, over: view, x: 50, y: 180)
        XCTAssertEqual(WasabiGuiList.scrollOffset(of: list), 1)
        try turn(-1, over: view, x: 50, y: 120)
        XCTAssertEqual(host.volume, 0.5, accuracy: 0.001, "the library's too")
    }

    /// The skin's other windows hand the wheel on, as before.
    func testOnlyThePlayersOwnWindowTakesIt() throws {
        let view = try player()
        let next = WheelResponder()
        view.nextResponder = next
        try turn(1, over: view, x: 150, y: 10)
        XCTAssertEqual(next.turns, 0)
        view.isPlayerView = false
        try turn(1, over: view, x: 150, y: 10)
        XCTAssertEqual(next.turns, 1)
        XCTAssertEqual(host.volume, 0.55, accuracy: 0.001)
    }

    /// The ClassicPro engine and Big Bento Modern run a handler on every notch, wherever the pointer is.
    /// Only one that acts keeps the volume where it is.
    func testASkinsScriptKeepsTheWheelOnlyWhenItActs() throws {
        for (calls, volume) in [([], 0.55), (["isMouseOverRect"], 0.55),
                                (["isMouseOverRect", "hide"], 0.5)] as [([String], Double)] {
            host.volume = 0.5
            let view = try player()
            bindWheel(in: view, calling: calls)
            try turn(1, over: view, x: 150, y: 10)
            XCTAssertEqual(host.volume, volume, accuracy: 0.001, "a script calling \(calls)")
        }
    }

    // MARK: - Fixture

    /// A script that calls `calls` on the layout, in order, on every wheel-up notch there.
    private func bindWheel(in view: WinampModernMainView, calling calls: [String]) {
        let scripts = view.scripts, layout = view.renderer.layout
        let steps = calls.indices.flatMap { index in
            [MakiInstruction(opcode: 1, argument: .variable(0), byteOffset: 0),
             MakiInstruction(opcode: 24, argument: .method(index + 1), byteOffset: 0)]
        }
        scripts.programs.append(MakiProgram(
            version: 0x0403, classes: [], methods: (["onmousewheelup"] + calls).map { MakiMethod(classIndex: 0, name: $0) },
            variables: [MakiVariable(declaredKind: .object, value: scripts.objectValue(layout))],
            bindings: [MakiBinding(variableIndex: 0, methodIndex: 0, instructionIndex: 0)],
            instructions: steps + [MakiInstruction(opcode: 33, argument: .none, byteOffset: 0)],
            source: WalSourceLocation(path: "/Skins/Synthetic/wheel.maki"), ownerID: nil, parameter: nil))
    }

    /// A 200x200 player with a playlist at y 30...80 and a library at y 100...150 and a `<list>` at
    /// y 160...200, each 100 wide.
    private func player() throws -> WinampModernMainView {
        let loaded = try makeWinampModernSkin(xml: """
        <WasabiXML>
          <container id="main">
            <layout id="normal" w="200" h="200">
              <component id="pl" param="guid:pl" x="0" y="30" w="100" h="50"/>
              <component id="ml" param="guid:ml" x="0" y="100" w="100" h="50"/>
              <list id="list" x="0" y="160" w="100" h="40"/>
            </layout>
          </container>
        </WasabiXML>
        """)
        let renderer = try WasabiSceneRenderer(loadedSkin: loaded, host: host)
        let scripts = try WinampModernScriptRuntime(loadedSkin: loaded, host: host)
        let view = WinampModernMainView(renderer: renderer, scripts: scripts, host: host, componentHost: queue)
        view.isPlayerView = true
        view.setFrameSize(renderer.canvasSize)
        addTeardownBlock { view.teardown(); scripts.teardown(); renderer.teardown() }
        XCTAssertEqual(renderer.componentHolder(at: CGPoint(x: 50, y: 50))?.kind, .playlist)
        XCTAssertEqual(renderer.componentHolder(at: CGPoint(x: 50, y: 120))?.kind, .library)
        return view
    }

    /// A mouse wheel's notches, or a trackpad's points, at a point in skin coordinates.
    private func turn(_ amount: Int32, precise: Bool = false, over view: WinampModernMainView,
                      x: CGFloat, y: CGFloat) throws {
        let event = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: precise ? .pixel : .line,
                                          wheelCount: 1, wheel1: amount, wheel2: 0, wheel3: 0))
        if precise { event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1) }
        // With no window an event's place in one is its place on the screen.
        let point = view.convert(NSPoint(x: x, y: view.isFlipped ? y : view.bounds.height - y), to: nil)
        event.location = CGPoint(x: point.x, y: CGDisplayBounds(CGMainDisplayID()).height - point.y)
        view.scrollWheel(with: try XCTUnwrap(NSEvent(cgEvent: event)))
    }

    private final class WheelResponder: NSResponder {
        var turns = 0
        override func scrollWheel(with event: NSEvent) { turns += 1 }
    }

    private final class QueueHost: WinampModernComponentHost {
        func playlistSnapshot() -> WinampModernPlaylistSnapshot {
            WinampModernPlaylistSnapshot(
                rows: (0..<50).map { WinampModernPlaylistRow(title: "Track \($0)", duration: 100, isCurrent: false) },
                currentIndex: -1, selectedIndex: -1)
        }
        func playlistSelect(row: Int) {}
        func playlistPlay(row: Int) {}
        func playlistRemove(row: Int) {}
        func equalizerSnapshot() -> WinampModernEQSnapshot { .flat }
        func equalizerSetBandGainDB(_ band: Int, gainDB: Float) {}
        func equalizerSetPreampDB(_ gainDB: Float) {}
        func equalizerSetEnabled(_ enabled: Bool) {}
        func equalizerSetAuto(_ enabled: Bool) {}
        func equalizerApplyPreset(named name: String) {}
        func toggleClassicWindow(for kind: WinampModernComponentKind) {}
    }
}
