import Foundation
import XCTest
@testable import NullPlayer

/// What the dataflow reads: display text by link, and when a concatenator's text changes.
final class AIMPSkinDataflowTests: XCTestCase {
    // MARK: - Text and triggers

    /// A display's number reads by what its link reads, not by matching the names again: the
    /// volume's `Position` is a number, not a time.
    @MainActor func testDisplayNumbersFormatByWhatTheLinkReads() throws {
        func text(_ value: Double, _ source: String, _ pin: String) -> String {
            AIMPSkinDataflow.text(of: value, read: AIMPSkinSource(source, pin, names: .init()))
        }
        XCTAssertEqual(text(1, "prvVolume", "Position"), "1")
        XCTAssertEqual(text(75, "prvPlayerState", "TrackPosition"), "1:15")
        XCTAssertEqual(text(75, "prvPlayingFileInfo", "Duration"), "1:15")
        XCTAssertEqual(text(3_723, "prvSystemTime", "Time"), "01:02")
        XCTAssertEqual(text(3_725, "Playlist", "Duration"), "00:01:02:05", "AIMP 5.40's status line, with days")
        XCTAssertEqual(text(1_048_576, "MLTable", "Size"), "1.00 MB")
        XCTAssertEqual(text(15_872, "MLTable", "Size"), "15.50 KB", "AIMP 5.40's unit for the size")
        XCTAssertEqual(text(0, "Playlist", "Size"), "0 B")
        XCTAssertEqual(text(42.4, "prvBalance", "Position"), "42")
        XCTAssertEqual(text(0, "prvSleepTime", "Time"), "0:00", "no sleep timer, still a time")
        var host = AIMPSkinHostState()
        host.player.eqPreset = "Rock"
        let flow = AIMPSkinDataflow(skin: try AIMPScriptFixtures.skin(), host: host, state: .init())
        XCTAssertEqual(flow.hostText(of: 0, read: AIMPSkinSource("prvEqualizer", "Preset", names: .init())), "Rock",
                       "the EQ preset's name, not its number")
        var names = AIMPSkinIndex.Names()
        names.items.insert("Playlist")
        XCTAssertEqual(AIMPSkinDataflow.text(of: 3_725, read: AIMPSkinSource("Playlist", "Duration", names: names)), "00:01:02:05",
                       "the list's total, though an item is named after it")
        XCTAssertEqual(AIMPSkinSource("Playlist", "count", names: names), .player(.playlistCount), "the pin in either case")
        XCTAssertEqual(AIMPSkinSource("MLTable", "count", names: names), .table(.count))
        // Soot reads `CurrentDPI` of each form, a companion's name among the items.
        names.items.insert("PlaylistFrame")
        XCTAssertEqual(AIMPSkinSource("PlaylistFrame", "CurrentDPI", names: names), .value(96))
        XCTAssertEqual(AIMPSkinSource("PlaylistFrame", "Visible", names: names), .item("PlaylistFrame"))
    }

    /// The sleep timer's read-outs are NullPlayer's sleep timer (A4's scheduler key and countdown,
    /// 4X's `SleepTime`), and `Source` tells a stream from a file (A4 Negative's rating and stream
    /// label).
    func testSleepTimerAndSourcePinsReadThePlayer() {
        var host = AIMPSkinHostState()
        func pin(_ source: String, _ pin: String) -> Double? { host.pin(source, pin) }
        for (source, name) in [("prvSleepTime", "Time"), ("prvScheduler", "Time"), ("prvScheduler", "DisplayValue"),
                               ("prvSleepTime", "Flashing"), ("prvScheduler", "Flashing"), ("acOptionShutdown", "State"),
                               ("prvPlayingFileInfo", "Source")] {
            XCTAssertEqual(pin(source, name), 0, "\(source).\(name) at rest")
        }
        host.player.sleepTimerOn = true
        host.player.sleepTimerSeconds = 900
        host.player.isStream = true
        XCTAssertEqual(pin("prvSleepTime", "Time"), 900)
        XCTAssertEqual(pin("prvScheduler", "DisplayValue"), 900, "A4 shows its countdown while it is above 0")
        XCTAssertEqual(pin("prvSleepTime", "Flashing"), 1, "the dark half of the blink, on an even second")
        host.player.sleepTimerSeconds = 899
        XCTAssertEqual(pin("prvSleepTime", "Flashing"), 0, "lit on an odd one")
        host.player.sleepTimerSeconds = 0
        XCTAssertEqual(pin("prvSleepTime", "Flashing"), 0, "set to the track's end: no seconds, steady colons")
        XCTAssertEqual(pin("acOptionShutdown", "Checked"), 1, "the scheduler key is lit")
        XCTAssertEqual(pin("prvPlayingFileInfo", "Source"), 1)
        XCTAssertEqual(AIMPSkinDataflow.text(of: 900, read: AIMPSkinSource("prvSleepTime", "Time", names: .init())), "15:00")
        XCTAssertEqual(AIMPSkinDataflow.text(of: -50, read: AIMPSkinSource("prvPlayerState", "TrackPositionRemaining", names: .init())), "-0:50")
    }

    /// `prvPlayerState.Action` as a value is on while a track plays or is paused, as AIMP 5.40 shows
    /// Golden Lady's cover art and visualization displays bound to it (row 96).
    func testPlayerStateActionIsOnWhileATrackIsLoaded() {
        var host = AIMPSkinHostState()
        XCTAssertEqual(host.pin("prvPlayerState", "Action"), 0, "stopped")
        host.player.playState = .playing
        XCTAssertEqual(host.pin("prvPlayerState", "Action"), 1, "playing")
        host.player.playState = .paused
        XCTAssertEqual(host.pin("prvPlayerState", "action"), 1, "paused, the pin in either case")
    }

    /// A commutator's input with nothing bound to it reads 0: Luminescence's playlist backing shows by
    /// `Value1 = Value2 =Value3`, no `Value1` bound (#1383).
    func testACommutatorsUnboundInputReadsZero() throws {
        let schema = """
        <schema><providers><provider name="A" class="LogicalOperatorCounter"/><provider name="B" class="LogicalOperatorCounter"/>
          <provider name="Tab" class="LogicalOperatorCommutator"><properties><property name="Bindings">
            <link Source="A" SourcePin="Position" TargetPin="Value2"/><link Source="B" SourcePin="Position" TargetPin="Value3"/>
          </property><property name="Expression" value="Value1 = Value2 =Value3"/></properties></provider>
        </providers></schema>
        """
        let skin = try AIMPTestProject.skin([("AIMPMainForm.xml", Data(#"<form name="AIMPMainForm"/>"#.utf8)), ("Schema.xml", Data(schema.utf8))])
        func shown(equalizer: Int, playlist: Int) -> Double? {
            var state = AIMPSkinState()
            (state.script["A"].counter, state.script["B"].counter) = (equalizer, playlist)
            return AIMPSkinDataflow(skin: skin, host: AIMPSkinHostState(player: .probe), state: state).value("Tab", "Result")
        }
        XCTAssertEqual(shown(equalizer: 0, playlist: 1), 1)
        XCTAssertEqual(shown(equalizer: 1, playlist: 0), 1)
        XCTAssertEqual(shown(equalizer: 0, playlist: 0), 0)
    }

    /// A concatenator triggers on its inputs as they are: (1, 0) and (0, 1000) are different texts.
    /// One reading another reads its text, and triggers on its inputs.
    func testConcatenatorTriggersOnItsInputs() throws {
        let schema = """
        <schema><providers>
          <provider name="A" class="LogicalOperatorCounter"/><provider name="B" class="LogicalOperatorCounter"/>
          <provider name="Join" class="StringOperatorConcatenator"><properties><property name="Bindings">
            <link Source="A" SourcePin="Position" TargetPin="Value1"/><link Source="B" SourcePin="Position" TargetPin="Value2"/>
          </property><property name="Expression" value="%TextValue1-%TextValue2"/></properties></provider>
          <provider name="Outer" class="StringOperatorConcatenatorNotificator"><properties><property name="Bindings">
            <link Source="Join" SourcePin="Result" TargetPin="Value1"/>
          </property><property name="Expression" value="[%TextValue1]"/></properties></provider>
          <provider name="Digit" class="StringOperatorConcatenator"><properties><property name="Bindings">
            <link Source="A" SourcePin="Position" TargetPin="Value1"/>
          </property><property name="Expression" value="%Value1"/></properties></provider>
        </providers></schema>
        """
        let skin = try AIMPTestProject.skin([("AIMPMainForm.xml", Data(#"<form name="AIMPMainForm"/>"#.utf8)), ("Schema.xml", Data(schema.utf8))])
        let link = AIMPSkinLink(try AIMPTestProject.node(#"<link Source="Join" SourcePin="Result" TargetPin="Handler"/>"#), names: skin.index.names)
        func inputs(_ a: Int, _ b: Int) -> [AIMPSkinDataflow.Trigger] {
            var state = AIMPSkinState()
            (state.script["A"].counter, state.script["B"].counter) = (a, b)
            return AIMPSkinDataflow(skin: skin, host: AIMPSkinHostState(player: .probe), state: state).inputs(of: link)
        }
        XCTAssertEqual(Array(inputs(1, 0).prefix(2)), [.value(1), .value(0)], "its inputs, then its own expression")
        XCTAssertNotEqual(inputs(1, 0), inputs(0, 1_000))
        XCTAssertEqual(inputs(1, 0), inputs(1, 0))

        var state = AIMPSkinState()
        (state.script["A"].counter, state.script["B"].counter) = (3, 4)
        let flow = AIMPSkinDataflow(skin: skin, host: AIMPSkinHostState(player: .probe), state: state)
        let outer = try XCTUnwrap(skin.index.providers["Outer"]).bindings.links
        XCTAssertEqual(flow.concatenation(outer, template: "[%TextValue1]"), "[3-4]")
        XCTAssertEqual(flow.value("Digit", "Result"), 3, "a text read as a number is the number it spells")
        XCTAssertEqual(flow.value("Outer", "Result"), 1, "other text 1: Soot's title shows while its artist line has any (AIMP 5.40)")
        state.script["Join"].expression = "%Value2"
        XCTAssertEqual(AIMPSkinDataflow(skin: skin, host: AIMPSkinHostState(player: .probe), state: state).concatenatorText("Outer"), "[4]",
                       "an `Expression` a script set")
        let outerLink = AIMPSkinLink(try AIMPTestProject.node(#"<link Source="Outer" SourcePin="Result" TargetPin="Handler"/>"#), names: skin.index.names)
        XCTAssertEqual(Array(flow.inputs(of: outerLink).prefix(2)), [.value(3), .value(4)])
        // A script's new `Expression` on the inner one is a change to the outer one's trigger, its
        // inputs unmoved.
        XCTAssertNotEqual(AIMPSkinDataflow(skin: skin, host: AIMPSkinHostState(player: .probe), state: state).inputs(of: outerLink),
                          flow.inputs(of: outerLink))
    }

    /// A trigger on the EQ preset's name moves with the name: its number is 0 whatever the preset,
    /// so the name itself is what it watches. The same name stays unseen.
    @MainActor func testAnEqualizerPresetTriggerMovesWithTheName() throws {
        let skin = try AIMPScriptFixtures.skin()
        let link = AIMPSkinLink(try AIMPTestProject.node(#"<link Source="prvEqualizer" SourcePin="Preset" TargetPin="Handler"/>"#), names: skin.index.names)
        func inputs(_ preset: String) -> [AIMPSkinDataflow.Trigger] {
            var host = AIMPSkinHostState()
            host.player.eqPreset = preset
            return AIMPSkinDataflow(skin: skin, host: host, state: .init()).inputs(of: link)
        }
        XCTAssertNotEqual(inputs("Flat"), inputs("Rock"), "Flat to Rock moves the trigger")
        XCTAssertEqual(inputs("Rock"), inputs("Rock"), "an unchanged name does not")
    }

    /// A concatenator whose own expression shows the clock triggers as the clock moves; one that
    /// shows only its inputs does not.
    func testAConcatenatorShowingTheClockTriggersOnIt() throws {
        let join = { (name: String, expression: String) in
            """
            <provider name="\(name)" class="StringOperatorConcatenator"><properties><property name="Bindings">
              <link Source="prvPlayingFileInfo" SourcePin="FileInfo" TargetPin="Value1"/>
            </property><property name="Expression" value="\(expression)"/></properties></provider>
            """
        }
        let schema = "<schema><providers>\(join("Clock", "%TC %TextValue1"))\(join("Title", "%TextValue1"))</providers></schema>"
        let skin = try AIMPTestProject.skin([("AIMPMainForm.xml", Data(#"<form name="AIMPMainForm"/>"#.utf8)), ("Schema.xml", Data(schema.utf8))])
        func inputs(_ name: String, at time: Int) throws -> [AIMPSkinDataflow.Trigger] {
            var player = AIMPSkinPlayerSnapshot.probe
            player.timeOfDay = time
            let link = AIMPSkinLink(try AIMPTestProject.node(#"<link Source="\#(name)" SourcePin="Result" TargetPin="Handler"/>"#), names: skin.index.names)
            return AIMPSkinDataflow(skin: skin, host: AIMPSkinHostState(player: player), state: AIMPSkinState()).inputs(of: link)
        }
        XCTAssertNotEqual(try inputs("Clock", at: 60), try inputs("Clock", at: 120))
        XCTAssertEqual(try inputs("Title", at: 60), try inputs("Title", at: 120))
    }

    /// Concatenators that each read the next one four times over, eight deep, finish, and their text
    /// stops at `AIMPSkinTemplate.textLimit`. The reads are not counted: a regression to 4^7 reads
    /// would still finish, so this checks the result, not the work.
    func testAConcatenatorLadderFinishesAndItsTextIsCapped() throws {
        let fan = 4, levels = 8
        let template = (1...fan).map { "%TextValue\($0)" }.joined()
        let providers = (0..<levels).map { level -> String in
            let links = level == levels - 1
                ? ""
                : (1...fan).map { #"<link Source="C\#(level + 1)" SourcePin="Result" TargetPin="Value\#($0)"/>"# }.joined()
            let expression = level == levels - 1 ? String(repeating: "x", count: 1_000) : template
            return #"<provider name="C\#(level)" class="StringOperatorConcatenator"><properties><property name="Bindings">\#(links)"#
                + #"</property><property name="Expression" value="\#(expression)"/></properties></provider>"#
        }.joined()
        let schema = "<schema><providers>\(providers)</providers></schema>"
        let skin = try AIMPTestProject.skin([("AIMPMainForm.xml", Data(#"<form name="AIMPMainForm"/>"#.utf8)), ("Schema.xml", Data(schema.utf8))])
        let flow = AIMPSkinDataflow(skin: skin, host: AIMPSkinHostState(player: .probe), state: AIMPSkinState())
        let text = flow.concatenatorText("C0")
        XCTAssertEqual(text.count, AIMPSkinTemplate.textLimit)
        XCTAssertEqual(flow.value("C0", "Result"), 0)
    }

    /// Antares v1.7's play key, shown by `NOT Value = 1` on the player state, shows while stopped
    /// and paused and hides while playing, as AIMP 5.40 draws it (#894: it hid while paused).
    func testAKeyShownWhileNotPlayingShowsWhilePaused() throws {
        let main = """
        <layout><items><item class="LayoutContainer" name="Main"><controls><control class="Button" name="Play">
          <properties>
            <property name="Bindings">
              <link Source="prvPlayerState" SourcePin="State" TargetPin="Visibility" Expression=" NOT Value = 1"/>
            </property>
            <property name="PlaceInfo" anchors="1,1,0,0" margins="0,0,0,0" Size="10,10"/>
          </properties>
        </control></controls></item></items></layout>
        """
        let skin = try AIMPTestProject.skin([("AIMPMainForm.xml", Data(main.utf8))])
        guard case .control(let play)? = skin.index.byName["Play"] else { return XCTFail("no Play key") }
        let states: [(AIMPSkinPlayerSnapshot.PlayState, Bool)] = [(.stopped, true), (.playing, false), (.paused, true)]
        for (state, shown) in states {
            var host = AIMPSkinHostState()
            host.player.playState = state
            XCTAssertEqual(AIMPSkinDataflow(skin: skin, host: host, state: .init()).isShown(play), shown, "\(state)")
        }
    }
}

// MARK: - Captions and file tags in concatenations

extension AIMPSkinDataflowTests {
    /// A concatenator's `@Lng:N;` whose caption holds `%TC` shows the clock: it triggers as the clock
    /// moves, as one with `%TC` written in does.
    func testAConcatenatorWhoseCaptionShowsTheClockTriggersOnIt() throws {
        let schema = """
        <schema><providers><provider name="Clock" class="StringOperatorConcatenator"><properties><property name="Bindings"/>
          <property name="Expression" value="@Lng:42;"/></properties></provider></providers></schema>
        """
        let lng = try XCTUnwrap("[Skin]\r\n42=Now %TC\r\n".data(using: .utf16LittleEndian).map { Data([0xFF, 0xFE]) + $0 })
        let skin = try AIMPTestProject.skin([("AIMPMainForm.xml", Data(#"<form name="AIMPMainForm"/>"#.utf8)), ("Schema.xml", Data(schema.utf8)),
                                             ("English.lng", lng)])
        let link = AIMPSkinLink(try AIMPTestProject.node(#"<link Source="Clock" SourcePin="Result" TargetPin="Handler"/>"#), names: skin.index.names)
        func inputs(at time: Int) -> [AIMPSkinDataflow.Trigger] {
            var player = AIMPSkinPlayerSnapshot.probe
            player.timeOfDay = time
            return AIMPSkinDataflow(skin: skin, host: AIMPSkinHostState(player: player), state: AIMPSkinState()).inputs(of: link)
        }
        XCTAssertNotEqual(inputs(at: 60), inputs(at: 120))
    }

    /// A file's tags through a concatenator's input are shaped by the link's `Expression`, as a
    /// display bound to them shows them; without one they stay as formatted.
    func testAConcatenatorsFileInputIsShapedByItsLink() throws {
        let skin = try AIMPTestProject.skin([("AIMPMainForm.xml", Data(#"<form name="AIMPMainForm"/>"#.utf8))])
        var player = AIMPSkinPlayerSnapshot.probe
        player.trackNumber = 3
        let flow = AIMPSkinDataflow(skin: skin, host: AIMPSkinHostState(player: player), state: AIMPSkinState())
        func input(_ expression: String?) -> AIMPSkinLink {
            AIMPSkinLink(source: "prvPlayingFileInfo", pin: "FileInfo", target: "Value1", expression: expression, textFormat: "%TN",
                         names: skin.index.names)
        }
        XCTAssertEqual(flow.concatenation([input("Value * 10")], template: "[%TextValue1]"), "[30]")
        XCTAssertEqual(flow.concatenation([input(nil)], template: "[%TextValue1]"), "[3]")
    }
}
