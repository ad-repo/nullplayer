import XCTest
@testable import NullPlayer

/// Alpha Media Player X5's report (2026-10-21): "sliders do not all work", and the EQ and Mute switch
/// levers disappear. The sliders are `WinampModernPhase51Tests`' event space; these are the switches.
final class WinampModernAlphaMediaPlayerTests: XCTestCase {
    /// The lever script: on is `setTargetY(getXmlParam("y") - 17)`, off is `setTargetY(getXmlParam("y"))`.
    /// Both only work while `getXmlParam("y")` answers the declared 20 after the lever has moved.
    func testATargetAnimationLeavesTheXMLParamAsDeclared() throws {
        let (runtime, lever) = try makeRuntime()
        let program = Self.emptyProgram()
        try move(lever, toY: 3, runtime, program)
        XCTAssertEqual(lever.attributes["y"], "3", "the lever moved")
        XCTAssertEqual(try runtime.invokeGUI(method: "getxmlparam", object: lever,
                                             arguments: [.string("y")], program: program).stringValue,
                       "20", "its XML param did not")
        try move(lever, toY: 20, runtime, program)
        try move(lever, toY: 3, runtime, program)
        XCTAssertEqual(try runtime.invokeGUI(method: "getxmlparam", object: lever,
                                             arguments: [.string("y")], program: program).stringValue,
                       "20", "a second move keeps the first declared value")
    }

    /// `setXmlParam` *is* the XML, so it replaces the declared value an animation kept.
    func testSetXmlParamReplacesTheKeptValue() throws {
        let (runtime, lever) = try makeRuntime()
        let program = Self.emptyProgram()
        try move(lever, toY: 3, runtime, program)
        _ = try runtime.invokeGUI(method: "setxmlparam", object: lever,
                                  arguments: [.string("y"), .string("8")], program: program)
        XCTAssertEqual(try runtime.invokeGUI(method: "getxmlparam", object: lever,
                                             arguments: [.string("y")], program: program).stringValue, "8")
    }

    /// The skin's own `setVolume` is announced once, by `setVolume`. The window's poll compares
    /// against what was last announced, so it must see this level as already told.
    func testSetVolumeRecordsTheLevelItAnnounced() throws {
        let (runtime, _) = try makeRuntime()
        try runtime.withSimulatedEventForTesting { try setVolume(to: 51, in: runtime) }
        XCTAssertEqual(runtime.announcedVolume.level, WinampModernScriptRuntime.volumeLevel(runtime.host.volume))
    }

    /// Winamp 5.9.2 tells a skin of its own `setVolume` once the handler that called it is done. This is
    /// Quinto Black CT's mute: the flag its `onVolumeChanged` reads is set **after** `setVolume(0)`, and an
    /// `onVolumeChanged` without it is the user moving the volume, which ends the mute.
    func testSetVolumeIsAnnouncedAfterTheHandlerThatCalledIt() throws {
        let (runtime, button) = try makeRuntime()
        let (muted, own, saved, zero, one) = (2, 3, 4, 5, 6)
        let click = [push(muted), step(17, .instruction(12)),
                     push(0), call(2), pop(into: saved)]
            + set(muted, to: one) + setVolume(zero)
            + [step(18, .instruction(18))]
            + set(muted, to: zero) + setVolume(saved)
            + set(own, to: one) + [step(33)]
        let changed = [step(2), push(own), step(17, .instruction(click.count + 5))]
            + set(muted, to: zero) + set(own, to: zero) + [step(33)]
        bind(click: click, volumeChanged: changed, integers: [0, 0, 0, 0, 1], to: button, in: runtime)

        runtime.host.volume = 200.0 / 255
        try runtime.dispatch(object: button, event: "onleftclick")
        XCTAssertEqual(runtime.host.volume, 0, "muted")
        try runtime.dispatch(object: button, event: "onleftclick")
        XCTAssertEqual(runtime.host.volume, 200.0 / 255, accuracy: 1.5 / 255, "and back where it was")
    }

    /// Winamp 5.9.2: `setVolume(40); setVolume(90)` in one handler is one `onVolumeChanged`, with 90. It
    /// also announces the 120 set inside that `onVolumeChanged`, which we do not (B501).
    func testAHandlersLastVolumeIsAnnouncedAndOneSetInsideTheAnnouncementIsNot() throws {
        let (runtime, button) = try makeRuntime()
        runtime.recordsDispatchedEventsForTesting = true
        bind(click: setVolume(2) + setVolume(3) + [step(33)],
             volumeChanged: [step(2)] + setVolume(4) + [step(33)],
             integers: [40, 90, 120], to: button, in: runtime)

        try runtime.dispatch(object: button, event: "onleftclick")
        XCTAssertEqual(announced(in: runtime), [90])
        XCTAssertEqual(runtime.host.volume, 120.0 / 255, accuracy: 0.001)
        runtime.announceVolumeIfChanged()
        XCTAssertEqual(announced(in: runtime), [90], "the window's poll does not announce it either")
    }

    /// A handler that opens a popup menu keeps the window's poll running. A volume the user moves
    /// meanwhile is announced by the poll, and the handler's older level must not follow it.
    func testAVolumeMovedWhileTheHandlerRunsReplacesTheOneItSet() throws {
        let (runtime, _) = try makeRuntime()
        runtime.recordsDispatchedEventsForTesting = true
        try runtime.withSimulatedEventForTesting {
            try setVolume(to: 40, in: runtime)
            runtime.announceVolumeIfChanged()
            XCTAssertEqual(announced(in: runtime), [], "the poll leaves the handler's own level waiting")
            runtime.host.volume = 150.0 / 255
            runtime.announceVolumeIfChanged()
        }
        XCTAssertEqual(announced(in: runtime), [150])

        try runtime.withSimulatedEventForTesting {
            runtime.host.volume = 200.0 / 255
            runtime.announceVolumeIfChanged()
            try setVolume(to: 60, in: runtime)
        }
        XCTAssertEqual(announced(in: runtime), [150, 200, 60], "one set after the poll still goes out")
    }

    /// A handler that sets the volume and then moves a volume slider, which drives the host directly.
    func testAVolumeSliderMovedAfterSetVolumeIsWhatIsAnnounced() throws {
        let (runtime, button) = try makeRuntime(markup: #"<slider id="vol" action="VOLUME" w="50" h="10"/>"#)
        let slider = try XCTUnwrap(runtime.loadedSkin.runtime.graph.objects(xmlID: "vol").first)
        bind(click: [step(33)], volumeChanged: [step(2), step(33)], integers: [], to: button, in: runtime)
        runtime.recordsDispatchedEventsForTesting = true
        try runtime.withSimulatedEventForTesting {
            try setVolume(to: 40, in: runtime)
            _ = try runtime.invokeGUI(method: "setposition", object: slider, arguments: [.integer(150)],
                                      program: Self.emptyProgram())
        }
        XCTAssertEqual(runtime.host.volume, 150.0 / 255, accuracy: 1.5 / 255)
        XCTAssertEqual(announced(in: runtime), [WinampModernScriptRuntime.volumeLevel(runtime.host.volume)])
        runtime.announceVolumeIfChanged()
        XCTAssertEqual(announced(in: runtime).count, 1, "the window's poll does not repeat it")
    }

    /// The same when the handler calls `System.onVolumeChanged` itself and that sets another level.
    func testAVolumeSetByADirectOnVolumeChangedReplacesTheOneWaiting() throws {
        let (runtime, button) = try makeRuntime()
        bind(click: [step(33)], volumeChanged: [step(2)] + setVolume(2) + [step(33)],
             integers: [120], to: button, in: runtime)
        runtime.recordsDispatchedEventsForTesting = true
        try runtime.withSimulatedEventForTesting {
            try setVolume(to: 40, in: runtime)
            _ = try runtime.invokeSystem(method: "onvolumechanged", arguments: [.integer(7)],
                                         program: Self.emptyProgram())
        }
        XCTAssertEqual(announced(in: runtime), [7])
        XCTAssertEqual(runtime.announcedVolume.level, 120)
    }

    // MARK: - Fixtures

    private func setVolume(to level: Int32, in runtime: WinampModernScriptRuntime) throws {
        _ = try runtime.invokeSystem(method: "setvolume", arguments: [.integer(level)], program: Self.emptyProgram())
    }

    private func announced(in runtime: WinampModernScriptRuntime) -> [Int32] {
        runtime.dispatchedSystemEventsForTesting.filter { $0.event == "onvolumechanged" }
            .compactMap { $0.arguments.first?.integerValue }
    }

    private func step(_ opcode: UInt8, _ argument: MakiInstructionArgument = .none) -> MakiInstruction {
        MakiInstruction(opcode: opcode, argument: argument, byteOffset: 0)
    }
    private func push(_ variable: Int) -> MakiInstruction { step(1, .variable(variable)) }
    private func pop(into variable: Int) -> MakiInstruction { step(3, .variable(variable)) }
    private func call(_ method: Int) -> MakiInstruction { step(24, .method(method)) }
    private func set(_ variable: Int, to source: Int) -> [MakiInstruction] { [push(source), pop(into: variable)] }
    private func setVolume(_ variable: Int) -> [MakiInstruction] { [push(0), push(variable), call(3), step(2)] }

    /// A script with a handler for a click on `button` and one for `onVolumeChanged`. Variable 0 is
    /// `System`, 1 the button, and `integers` follow from 2. Methods 2 and 3 are `getVolume` and `setVolume`.
    private func bind(click: [MakiInstruction], volumeChanged: [MakiInstruction], integers: [Int32],
                      to button: WasabiObject, in runtime: WinampModernScriptRuntime) {
        runtime.programs.append(MakiProgram(
            version: 0x0403, classes: [],
            methods: ["onleftclick", "onvolumechanged", "getvolume", "setvolume"].map { MakiMethod(classIndex: 0, name: $0) },
            variables: [MakiVariable(declaredKind: .object, value: .object(MakiObjectReference(.system))),
                        MakiVariable(declaredKind: .object, value: runtime.objectValue(button))]
                + integers.map { MakiVariable(declaredKind: .integer, value: .integer($0)) },
            bindings: [MakiBinding(variableIndex: 1, methodIndex: 0, instructionIndex: 0),
                       MakiBinding(variableIndex: 0, methodIndex: 1, instructionIndex: click.count)],
            instructions: click + volumeChanged,
            source: WalSourceLocation(path: "/Skins/Synthetic/mute.maki"), ownerID: nil, parameter: nil))
    }

    private func move(_ lever: WasabiObject, toY y: Int32, _ runtime: WinampModernScriptRuntime,
                      _ program: MakiProgram) throws {
        _ = try runtime.invokeGUI(method: "settargety", object: lever, arguments: [.integer(y)], program: program)
        _ = try runtime.invokeGUI(method: "settargetspeed", object: lever, arguments: [.integer(0)], program: program)
        _ = try runtime.invokeGUI(method: "gototarget", object: lever, arguments: [], program: program)
    }

    private func makeRuntime(markup: String = "") throws -> (WinampModernScriptRuntime, WasabiObject) {
        let loaded = try makeWinampModernSkin(xml: """
        <WasabiXML>
          <container id="main">
            <layout id="normal" w="100" h="100">
              <layer id="crandle" x="3" y="20" w="20" h="10"/>
              \(markup)
            </layout>
          </container>
        </WasabiXML>
        """)
        let runtime = try WinampModernScriptRuntime(loadedSkin: loaded, host: WinampModernStubHost())
        addTeardownBlock { runtime.teardown() }
        return (runtime, try XCTUnwrap(loaded.runtime.graph.objects(xmlID: "crandle").first))
    }

    private static func emptyProgram() -> MakiProgram {
        MakiProgram(version: 0x0403, classes: [], methods: [], variables: [], bindings: [],
                    instructions: [], source: WalSourceLocation(path: "/Skins/Synthetic/alpha.maki"),
                    ownerID: nil, parameter: nil)
    }
}
