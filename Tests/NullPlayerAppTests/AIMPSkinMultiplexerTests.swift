import XCTest
@testable import NullPlayer

/// `LogicalOperatorMultiplexer`: its `Result` is the value its `Switch` picks, `Value1` at 1 (FLAT
/// DARK's time read-out shows the track's length, or what is left of it, by a counter).
final class AIMPSkinMultiplexerTests: XCTestCase {
    /// The time left is negative, so a deck's clock key tells it from the elapsed time by its sign
    /// (Romantik-201's `CommutatorTime`), and a clock shows the time left through a provider too.
    @MainActor func testTheTimeLeftIsTheLesserOfTheTwo() throws {
        func clock(_ expression: String) throws -> Int? {
            let skin = try AIMPScriptFixtures.skin(form: """
            <layout><items><item class="LayoutContainer" name="Main"><properties><property name="SizeMinimal" value="100,20"/></properties>
              <controls><control class="TimeDisplay" name="Clock"><properties><property name="Bindings">
                <link Source="Time" SourcePin="Result" TargetPin="DisplayValue"/></property>
                <property name="Digits" value="6"/><property name="PlaceInfo" margins="0,0,0,0" Size="48,7"/></properties></control></controls>
            </item></items></layout>
            """, schema: """
            <providers><provider name="Time" class="LogicalOperatorCommutator"><properties>
              <property name="Bindings"><link Source="prvPlayerState" SourcePin="TrackPosition" TargetPin="Value1"/>
                <link Source="prvPlayerState" SourcePin="TrackPositionRemaining" TargetPin="Value2"/></property>
              <property name="Expression" value="\(expression)"/></properties></provider></providers>
            """)
            var host = AIMPSkinHostState()
            (host.player.durationSeconds, host.player.elapsedSeconds) = (200, 50)
            let tree = try XCTUnwrap(AIMPSkinLayout(flow: AIMPSkinDataflow(skin: skin, host: host, state: .init())).tree(size: CGSize(width: 100, height: 20)))
            guard case .time(let seconds, _, _)? = layoutControl(named: "Clock", in: tree.root)?.look else { return nil }
            return seconds
        }
        XCTAssertEqual(try clock("max(value1,value2)"), 50, "the time played")
        XCTAssertEqual(try clock("abs(min(value1,value2))"), 150, "the time left, unsigned")
        XCTAssertEqual(try clock("value2"), -150, "the time left")
    }

    func testTheSwitchPicksTheValue() throws {
        let schema = """
        <schema><forms><form name="AIMPMainForm"/></forms><providers>
          <provider name="Mode" class="LogicalOperatorCounter"><properties><property name="Module" value="3"/></properties></provider>
          <provider name="Pick" class="LogicalOperatorMultiplexer"><properties><property name="Bindings">
            <link Source="Mode" SourcePin="Position" TargetPin="Switch" Expression="Value + 1"/>
            <link Source="prvPlayerState" SourcePin="TrackDuration" TargetPin="Value1"/>
            <link Source="prvPlayerState" SourcePin="TrackPositionRemaining" TargetPin="Value2"/>
          </property></properties></provider>
        </providers></schema>
        """
        let main = """
        <layout><items><item name="Body"><properties><property name="Size" value="120,60"/>
          <property name="Color" value="-1"/></properties></item></items></layout>
        """
        let skin = try AIMPSkinLoader.load(data: AIMPTestProject.data([("AIMPMainForm.xml", main), ("Schema.xml", schema)]))
        XCTAssertEqual(skin.index.providers["Pick"]?.kind, .multiplexer)
        var host = AIMPSkinHostState()
        host.player.durationSeconds = 200
        host.player.elapsedSeconds = 50
        var state = AIMPSkinState()
        let result = { AIMPSkinDataflow(skin: skin, host: host, state: state).value("Pick", "Result") }
        XCTAssertEqual(result(), 200, "Switch 1: Value1, the length")
        state.script["Mode"].counter = 1
        XCTAssertEqual(result(), -150, "Switch 2: Value2, what is left, counted down")
        state.script["Mode"].counter = 2
        XCTAssertEqual(result(), 0, "Switch 3: no Value3")
    }
}
