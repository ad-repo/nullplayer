import Foundation
import XCTest
@testable import NullPlayer

extension AIMPSkinScriptTests {
    // MARK: - Host calls

    /// A runaway loop of host calls, the costliest steps skins take, stops at the step limit within
    /// a frame at 30 fps: a frame waits on its scripts, which run on the AIMP queue. Timed in an
    /// optimized build only (`swift test -Xswiftc -O`); a debug build runs it about ten times slower.
    func testRunawayHostCallsStopWithinAFrame() throws {
        let engine = try AIMPScriptFixtures.engine()
        let program = try AIMPSkinScript.compile(AIMPTestProject.node("""
        <program><procedure><name text="Execute"/><compoundstmt>
          <whilestmt><expr><number text="1"/></expr><compoundstmt>
            <assignstmt><dsgn><node text="Where"/></dsgn><expr><dsgn><node text="BindingsGetDataAsText3"/>
              <expr><string text="'prvPlayingFileInfo'"/></expr><expr><string text="'FileInfo'"/></expr>
              <expr><string text="''"/></expr><expr><string text="'%R'"/></expr></dsgn></expr></assignstmt>
          </compoundstmt></whilestmt>
        </compoundstmt></procedure></program>
        """))
        let began = CFAbsoluteTimeGetCurrent()
        XCTAssertThrowsError(try engine.run(program)) { XCTAssertTrue($0 is AIMPSkinScript.Budget.Spent) }
        let spent = (CFAbsoluteTimeGetCurrent() - began) * 1_000
        XCTAssertEqual(engine.budget.steps, AIMPSkinScript.Budget.stepLimit)
        // The time is reported, not asserted: a pause of the test runner between the two clock reads
        // is not the interpreter's (the frame deadline is `Budget`'s sizing note, measured).
        print("AIMP script budget: \(AIMPSkinScript.Budget.stepLimit) host-call steps spent in \(Int(spent)) ms")
    }

    /// `BindingsGetDataAsText3(source, pin, expression, format)` formats the playing file's tags.
    func testBindingsGetDataAsText3FormatsFileInfo() throws {
        let engine = try AIMPScriptFixtures.run("""
        <program><procedure><name text="Execute"/><compoundstmt>
          <assignstmt><dsgn><node text="Where"/></dsgn><expr><dsgn><node text="BindingsGetDataAsText3"/>
            <expr><string text="'prvPlayingFileInfo'"/></expr><expr><string text="'FileInfo'"/></expr>
            <expr><string text="''"/></expr><expr><string text="'%R'"/></expr></dsgn></expr></assignstmt>
        </compoundstmt></procedure></program>
        """)
        XCTAssertEqual(engine.state.script.variables["where"], AIMPSkinPlayerSnapshot.probe.artist)
    }

    /// `BindingsGetDataAsText` reads a pin as the skin's displays write it: a concatenator's text
    /// (Soot reads its `LocalOff` and `LocalAutoJump` labels so), not the number that text spells;
    /// the track's position as minutes and seconds.
    func testBindingsGetDataAsTextReadsAConcatenatorsTextAndATime() throws {
        let schema = """
        <providers><provider name="Label" class="StringOperatorConcatenator">
          <properties><property name="Expression" value="Auto jump"/></properties></provider></providers>
        """
        func read(_ source: String, _ pin: String, player: AIMPSkinPlayerSnapshot = .probe) throws -> String? {
            let engine = AIMPSkinScript.Engine(skin: try AIMPScriptFixtures.skin(schema: schema), host: AIMPSkinHostState(player: player),
                                               state: AIMPSkinState())
            try engine.run(AIMPSkinScript.compile(AIMPTestProject.node("""
            <program><procedure><name text="Execute"/><compoundstmt>
              <assignstmt><dsgn><node text="Where"/></dsgn><expr><dsgn><node text="BindingsGetDataAsText"/>
                <expr><string text="'\(source)'"/></expr><expr><string text="'\(pin)'"/></expr></dsgn></expr></assignstmt>
            </compoundstmt></procedure></program>
            """)))
            return engine.state.script.variables["where"]
        }
        XCTAssertEqual(try read("Label", "Result"), "Auto jump")
        var playing = AIMPSkinPlayerSnapshot.probe
        playing.elapsedSeconds = 73
        XCTAssertEqual(try read("prvPlayerPosition", "Position", player: playing),
                       AIMPSkinDataflow.text(of: 73, read: .player(.elapsed)), "as a time display shows it")
        XCTAssertNotEqual(try read("prvPlayerPosition", "Position", player: playing), "73")
    }

    /// Calls for player features NullPlayer lacks finish with a neutral answer: the colour dialog
    /// reads as cancelled, switching skins and seeding `Random` do nothing.
    func testHostCallsNullPlayerLacksAreNeutral() throws {
        let engine = try AIMPScriptFixtures.run("""
        <program><procedure><name text="Execute"/><compoundstmt>
          <callstmt><dsgn><node text="Randomize"/></dsgn></callstmt>
          <callstmt><dsgn><node text="ApplySkin"/><expr><string text="'Other'"/></expr></dsgn></callstmt>
          <assignstmt><dsgn><node text="Seen"/></dsgn>
            <expr><dsgn><node text="ExecuteColorPicker"/><expr><number text="0"/></expr></dsgn></expr></assignstmt>
        </compoundstmt></procedure></program>
        """)
        XCTAssertEqual(engine.state.script.variables["seen"], "0")
        XCTAssertTrue(engine.actions.isEmpty)
    }

    /// A link handle is the link, not the pin it was added under: `L` moved to pin `B` and a second
    /// `LinkAdd('A')` are two links, and setting `L` afterwards does not reach the second one.
    func testALinkHandleKeepsItsLinkWhenItsPinIsReused() throws {
        func get(_ object: String, _ attribute: String) -> String { AIMPScriptFixtures.call(object, "Get", attribute) }
        let engine = try AIMPScriptFixtures.run("""
        <program><procedure><name text="Execute"/><compoundstmt>
          \(AIMPScriptFixtures.assign("B", "<dsgn><node text=\"TASEBindings\"/><node text=\"Create\"/></dsgn>"))
          \(AIMPScriptFixtures.assign("L", AIMPScriptFixtures.call("B", "LinkAdd", "A")))
          <callstmt>\(AIMPScriptFixtures.call("L", "Set", "TargetPin", "B"))</callstmt>
          \(AIMPScriptFixtures.assign("M", AIMPScriptFixtures.call("B", "LinkAdd", "A")))
          <callstmt>\(AIMPScriptFixtures.call("M", "Set", "Source", "Second"))</callstmt>
          <callstmt>\(AIMPScriptFixtures.call("L", "Set", "Source", "First"))</callstmt>
          \(AIMPScriptFixtures.assign("N", AIMPScriptFixtures.call("B", "LinkFind", "B")))
          \(AIMPScriptFixtures.assign("Where", get("L", "TargetPin") + "<op text=\"+\"/>" + get("L", "Source") + "<op text=\"+\"/>"
              + get("M", "TargetPin") + "<op text=\"+\"/>" + get("M", "Source") + "<op text=\"+\"/>" + get("N", "Source")))
        </compoundstmt></procedure></program>
        """)
        XCTAssertEqual(engine.state.script.variables["where"], "BFirstASecondFirst")
    }

    /// `nil` compares with a link handle by identity: `LinkFind` of a pin with a link is not `nil`,
    /// of one without is.
    func testLinkFindComparesWithNilByIdentity() throws {
        let isNil = { (pin: String) in AIMPScriptFixtures.call("B", "LinkFind", pin) + "<op text=\"=\"/><dsgn><node text=\"nil\"/></dsgn>" }
        let engine = try AIMPScriptFixtures.run("""
        <program><procedure><name text="Execute"/><compoundstmt>
          \(AIMPScriptFixtures.assign("B", "<dsgn><node text=\"TASEBindings\"/><node text=\"Create\"/></dsgn>"))
          \(AIMPScriptFixtures.assign("L", AIMPScriptFixtures.call("B", "LinkAdd", "A")))
          \(AIMPScriptFixtures.assign("Given", isNil("A")))
          \(AIMPScriptFixtures.assign("Seen", isNil("Missing")))
        </compoundstmt></procedure></program>
        """)
        XCTAssertEqual(engine.state.script.variables["given"], "0", "a link that exists is not nil")
        XCTAssertEqual(engine.state.script.variables["seen"], "1", "a missing link is nil")
    }

    /// A length a server sends out of `Int`'s range is held, not trapped on.
    @MainActor func testATrackLengthOutOfRangeIsBounded() {
        XCTAssertEqual(AIMPSkinAudioEngineHost.seconds(9.3e18), 31_536_000_000)
        XCTAssertEqual(AIMPSkinAudioEngineHost.seconds(.infinity), 0)
        XCTAssertEqual(AIMPSkinAudioEngineHost.seconds(-3), 0)
        XCTAssertEqual(AIMPSkinAudioEngineHost.seconds(61.9), 61)
    }

    /// The effect resets set speed and tempo to 1 and pitch to 0: tempo moves NullPlayer's speed,
    /// pitch its pitch shift, and each value is the knob's middle (normal speed, no shift).
    func testTempoMovesTheSpeedAndPitchThePitchShift() throws {
        let engine = try AIMPScriptFixtures.run("""
        <program><procedure><name text="Execute"/><compoundstmt>
          <callstmt><dsgn><node text="FindObject"/><expr><string text="'prvTempo'"/></expr><node text="Set"/>
            <expr><string text="'Position'"/></expr><expr><number text="1"/></expr></dsgn></callstmt>
          <callstmt><dsgn><node text="FindObject"/><expr><string text="'prvPitch'"/></expr><node text="Set"/>
            <expr><string text="'Position'"/></expr><expr><number text="0"/></expr></dsgn></callstmt>
        </compoundstmt></procedure></program>
        """)
        XCTAssertEqual(engine.actions, [.set(.speed, 0.5), .set(.pitch, 0.5)])
    }

    /// AIMP bands that share a NullPlayer band are asked for once, at their mean; a band written
    /// twice counts as its latest.
    func testEqualizerWritesAreAskedForOncePerBand() throws {
        let band = { (aimp: Int) in AIMPSkinPlayerSnapshot.probe.eqBand(aimp: aimp, aimp5: false) }
        let one = try XCTUnwrap((1..<18).first { band($0) == band($0 + 1) }, "no two AIMP bands share a NullPlayer band")
        let first = try XCTUnwrap(band(one)), shared = one + 1
        func write(_ aimp: Int, _ dB: Int) -> String {
            """
            <callstmt><dsgn><node text="FindObject"/><expr><string text="'prvEqualizer'"/></expr><node text="Set"/>
              <expr><string text="'BandValue\(aimp)'"/></expr><expr><number text="\(dB)"/></expr></dsgn></callstmt>
            """
        }
        let engine = try AIMPScriptFixtures.run("""
        <program><procedure><name text="Execute"/><compoundstmt>
          \(write(one, 2)) \(write(one, 4)) \(write(shared, 8))
        </compoundstmt></procedure></program>
        """)
        XCTAssertEqual(engine.actions, [.set(.equalizerBand(first), 0.75)], "6 dB")
    }

    /// `Insert` is held to the text limit `+` is, so a loop doubling a string stops the run; a
    /// `FormatFloat` pattern of thousands of zeros gives at most `formatWidthLimit` decimals.
    func testInsertAndFormatFloatAreBounded() throws {
        let half = String(repeating: "a", count: AIMPSkinScript.Run.textLimit / 2 + 1)
        XCTAssertThrowsError(try AIMPSkinScript.Builtin.insert.call([.string(half), .string(half), .number(1)]))
        let small = try AIMPSkinScript.Builtin.insert.call([.string("b"), .string("ac"), .number(2)])
        XCTAssertEqual(small.outputs[1]?.string, "abc")
        let pattern = "0." + String(repeating: "0", count: 100_000)
        let formatted = try AIMPSkinScript.Builtin.formatFloat.call([.string(pattern), .number(1)])
        XCTAssertLessThanOrEqual(formatted.value.string.count, 2 + AIMPSkinScript.formatWidthLimit)
        XCTAssertTrue(formatted.value.string.hasPrefix("1.000"))
        for (pattern, number, text) in [("00.0", 5.25, "05.2"), ("0.0", 12.5, "12.5"), ("#,##0.0", 3, "3.0"), ("000", 7, "007"), ("00.0", -5, "-05.0")] {
            XCTAssertEqual(try AIMPSkinScript.Builtin.formatFloat.call([.string(pattern), .number(number)]).value.string, text, pattern)
        }
        // Only the positive section is the pattern: a negative or zero one's zeros are not its decimals or digits.
        XCTAssertEqual(try AIMPSkinScript.Builtin.formatFloat.call([.string("00;00.0"), .number(5.25)]).value.string, "05")
        XCTAssertEqual(try AIMPSkinScript.Builtin.formatFloat.call([.string("0.0;-0.00"), .number(-2.5)]).value.string, "-2.5")
    }

    /// `HSLToColor` takes hue, saturation and lightness as 0–1: AIMP 5.40 saved a click on DEFIX
    /// Hi-End's picker (`HSLToColor(X / (ActualWidth - 1), 1, 1 - Y / (ActualHeight - 1))`) as
    /// 7FFF06, a hue of 0.252 at lightness 0.512 (row 144). Read as `HSVToColorA` it was dark red.
    func testHSLColoursAreFractionsOfAHueAndALightness() throws {
        func hsl(_ h: Double, _ s: Double, _ l: Double) throws -> UInt32 {
            UInt32(try AIMPSkinScript.Builtin.hslToColor.call([.number(h), .number(s), .number(l)]).value.number)
        }
        let picked = try hsl(0.25235, 1, 0.5118)
        XCTAssertEqual(Double((picked >> 16) & 0xFF), 127, accuracy: 1)
        XCTAssertEqual((picked >> 8) & 0xFF, 255)
        XCTAssertEqual(Double(picked & 0xFF), 6, accuracy: 1)
        XCTAssertEqual(try hsl(0, 1, 0.5), 0xFFFF_0000, "red")
        XCTAssertEqual(try hsl(0.5, 1, 0.5), 0xFF00_FFFF, "cyan")
        XCTAssertEqual(try hsl(0.3, 1, 1), 0xFFFF_FFFF, "the picker's top row, white")
        XCTAssertEqual(try hsl(0.3, 1, 0), 0xFF00_0000, "its bottom row, black")
        XCTAssertEqual(try hsl(0.7, 0, 0.5), 0xFF80_8080, "no saturation, grey")
    }

    /// `StringToColor` reads `$` hex, eight bare hex digits (DEFIX Hi-End's swatches start from
    /// `'FF006464'`, teal in AIMP 5.40), or six, opaque (its default `'AFA78D'`); any other text is
    /// decimal, so `255` stays 255.
    func testStringToColorReadsHexAndDecimal() throws {
        func color(_ text: String) throws -> UInt32 {
            UInt32(try AIMPSkinScript.Builtin.stringToColor.call([.string(text)]).value.number)
        }
        XCTAssertEqual(try color("FF006464"), 0xFF00_6464)
        XCTAssertEqual(try color("$FF7FFF06"), 0xFF7F_FF06)
        XCTAssertEqual(try color("AFA78D"), 0xFFAF_A78D, "six digits: RRGGBB, opaque")
        XCTAssertEqual(try color("+12345"), 12345, "a leading sign is decimal, not hex")
        XCTAssertEqual(try color("255"), 255, "decimal, not 0x255")
        XCTAssertEqual(try color("1234567"), 1_234_567, "decimal")
        XCTAssertEqual(try color("nonsense"), 0)
    }

    /// `ColorToString` writes `AARRGGBB`, bare: DEFIX Hi-End saves `Copy(ColorToString(c), 3, 6)` and
    /// reads it back with `StringToColor`, and AIMP 5.40 shows its five swatches in those colours
    /// (`AIMPOracle/pairs/2026-12-21-shot-list/144/picker.png`; with a `$` they read back black).
    func testColorToStringRoundTripsThroughDEFIXsCopy() throws {
        let string = try AIMPSkinScript.Builtin.colorToString.call([.number(Double(0xFF00_C8C8))]).value
        guard case .string(let text) = string else { return XCTFail("not a string") }
        XCTAssertEqual(text, "FF00C8C8")
        let saved = String(text.dropFirst(2).prefix(6))
        XCTAssertEqual(UInt32(try AIMPSkinScript.Builtin.stringToColor.call([.string(saved)]).value.number), 0xFF00_C8C8)
    }

    /// `HSVToColor` takes saturation and value as 0–1, as every corpus call passes them: the Onkyo
    /// M-504's backlight script asks `HSVToColor(140, 1, 0.99)` and AIMP 5.40 lights it green,
    /// `$FF00FC54`, the colour its form writes. `ColorToHSV` gives them back the same way, of the
    /// same ARGB colour.
    func testHSVColoursAreFractionsAndRoundTrip() throws {
        let green = try AIMPSkinScript.Builtin.hsvToColor.call([.number(140), .number(1), .number(0.99)])
        XCTAssertEqual(UInt32(green.value.number), 0xFF00_FC54)
        let back = try AIMPSkinScript.Builtin.colorToHSV.call([.number(Double(0xFF00_FC54))])
        XCTAssertEqual(back.outputs[1]?.number ?? -1, 140, accuracy: 1)
        XCTAssertEqual(back.outputs[2]?.number ?? -1, 1, accuracy: 0.01)
        XCTAssertEqual(back.outputs[3]?.number ?? -1, 0.99, accuracy: 0.01)
        // Red and blue keep their places: a blue (hue 240) reads as blue, not red.
        let blue = try AIMPSkinScript.Builtin.colorToHSV.call([.number(Double(0xFF00_00FF))])
        XCTAssertEqual(blue.outputs[1]?.number ?? -1, 240, accuracy: 1)
        // A value past 1 is full, not carried into the next byte; one below 0 is black, alpha kept.
        let bright = try AIMPSkinScript.Builtin.hsvToColor.call([.number(0), .number(1), .number(1.5)])
        XCTAssertEqual(UInt32(bright.value.number), 0xFFFF_0000)
        let dark = try AIMPSkinScript.Builtin.hsvToColor.call([.number(0), .number(1), .number(-0.5)])
        XCTAssertEqual(UInt32(dark.value.number), 0xFF00_0000)
    }

    /// Text work is charged by the byte: a loop copying a long text over and over, each pass under
    /// the text limit, spends the budget long before its steps do, so one tick cannot move
    /// gigabytes a step at a time.
    func testCopyingLongTextSpendsTheBudget() throws {
        let skin = try AIMPScriptFixtures.skin(scripts: ["Churn": """
        <program><procedure><name text="Execute"/><compoundstmt>
          <assignstmt><dsgn><node text="Where"/></dsgn><expr><string text="'ab'"/></expr></assignstmt>
          <whilestmt><expr><number text="1"/></expr><compoundstmt>
            <assignstmt><dsgn><node text="Where"/></dsgn>
              <expr><dsgn><node text="Copy"/>
                <expr><dsgn><node text="Where"/></dsgn><op text="+"/><dsgn><node text="Where"/></dsgn></expr>
                <expr><number text="1"/></expr><expr><number text="30000"/></expr></dsgn></expr></assignstmt>
          </compoundstmt></whilestmt>
        </compoundstmt></procedure></program>
        """])
        let budget = AIMPSkinScript.Budget()
        let engine = AIMPSkinScript.Engine(skin: skin, host: AIMPSkinHostState(player: .probe), state: AIMPSkinState(), budget: budget)
        XCTAssertTrue(engine.handle("Churn", sender: "Churn"), "stopped on a limit")
        XCTAssertTrue(budget.isSpent)
        XCTAssertLessThan(budget.steps, 500, "spent by bytes, not steps")
    }

    /// A set's ranges are charged to the budget as they are made: one statement assigning a set of
    /// many whole ranges stops on the budget in a step, before its millions of members are made.
    func testASetOfManyRangesSpendsTheBudget() throws {
        let range = #"<expr><number text="0"/></expr><range/><expr><number text="255"/></expr>"#
        let ranges = AIMPSkinScript.Budget.byteLimit / 256 + 1
        let budget = AIMPSkinScript.Budget()
        let engine = AIMPSkinScript.Engine(skin: try AIMPScriptFixtures.skin(), host: AIMPSkinHostState(player: .probe), state: AIMPSkinState(), budget: budget)
        let program = try AIMPSkinScript.compile(AIMPTestProject.node("""
        <program><procedure><name text="Execute"/><compoundstmt>
          \(AIMPScriptFixtures.assign("S", "<set>" + String(repeating: range, count: ranges) + "</set>"))
        </compoundstmt></procedure></program>
        """))
        XCTAssertThrowsError(try engine.run(program)) { XCTAssertTrue($0 is AIMPSkinScript.Budget.Spent) }
        XCTAssertLessThan(budget.steps, 10, "spent by the set's members, not steps")
        // A small set still holds every member.
        let small = try AIMPScriptFixtures.run("""
        <program><procedure><name text="Execute"/><compoundstmt>
          \(AIMPScriptFixtures.assign("S", "<set><expr><number text=\"1\"/></expr><range/><expr><number text=\"3\"/></expr></set>"))
          \(AIMPScriptFixtures.assign("Seen", "<number text=\"2\"/><op text=\"in\"/><dsgn><node text=\"S\"/></dsgn>"))
        </compoundstmt></procedure></program>
        """)
        XCTAssertEqual(small.state.script.variables["seen"], "1")
    }

    /// A handler the text limit stops is undone as one the step budget stops is, though the tick's
    /// step budget is not spent: what it set before the limit does not stay. It is not run again
    /// on a later tick, as a spent budget's is: the limit would stop it the same way.
    func testAHandlerStoppedByTheTextLimitIsUndone() throws {
        let skin = try AIMPScriptFixtures.skin(scripts: ["Grow": """
        <program><procedure><name text="Execute"/><compoundstmt>
          <assignstmt><dsgn><node text="Given"/></dsgn><expr><number text="1"/></expr></assignstmt>
          <assignstmt><dsgn><node text="Where"/></dsgn><expr><string text="'ab'"/></expr></assignstmt>
          <whilestmt><expr><number text="1"/></expr><compoundstmt>
            <assignstmt><dsgn><node text="Where"/></dsgn>
              <expr><dsgn><node text="Where"/></dsgn><op text="+"/><dsgn><node text="Where"/></dsgn></expr></assignstmt>
          </compoundstmt></whilestmt>
        </compoundstmt></procedure></program>
        """])
        let budget = AIMPSkinScript.Budget()
        let engine = AIMPSkinScript.Engine(skin: skin, host: AIMPSkinHostState(player: .probe), state: AIMPSkinState(), budget: budget)
        XCTAssertFalse(engine.handle("Grow", sender: "Grow"), "a cap it always hits: not retried")
        XCTAssertFalse(budget.isSpent, "the text limit, not the step budget")
        XCTAssertEqual(engine.state.script.variables["given"] ?? "0", "0")
    }

    /// A form docks and undocks into the site that holds it, and a name no site holds is not kept;
    /// an item moves only into an item of the skin, never under what it holds; a control moves into
    /// an item or a control. Each refused move is checked on its own.
    func testDockingAndMovingItems() throws {
        func site(_ form: String) -> String {
            "<item class=\"LayoutDockSite\" name=\"\(form)Site\"><properties><property name=\"ControlName\" value=\"\(form)\"/></properties></item>"
        }
        let skin = try AIMPScriptFixtures.skin(form: """
        <layout><items><item name="AioHost"/><item name="Table"><items><item name="Inner"/></items></item>
          \(site("LibraryForm"))\(site("PlaylistForm"))</items>
          <controls><control name="Knob" class="Button"/><control name="Holder" class="Button"/></controls></layout>
        """, entries: ["LibraryForm", "PlaylistForm"].map { ("\($0).xml", "<form name=\"\($0)\"/>") })
        let engine = AIMPSkinScript.Engine(skin: skin, host: AIMPSkinHostState(player: .probe), state: AIMPSkinState())
        func find(_ name: String) -> String { "<dsgn><node text=\"FindObject\"/><expr><string text=\"'\(name)'\"/></expr></dsgn>" }
        func run(_ statements: String) throws {
            try engine.run(AIMPSkinScript.compile(AIMPTestProject.node(
                "<program><procedure><name text=\"Execute\"/><compoundstmt>\(statements)</compoundstmt></procedure></program>")))
        }
        func move(_ name: String, into parent: String) throws {
            try run("""
            <assignstmt><dsgn><node text="FindObject"/><expr><string text="'\(name)'"/></expr><node text="Parent"/></dsgn>
              <expr>\(find(parent))</expr></assignstmt>
            """)
        }

        try move("Table", into: "Missing")
        XCTAssertEqual(engine.state.script.parents, [:], "a holder the skin lacks")
        try move("Table", into: "Inner")
        XCTAssertEqual(engine.state.script.parents, [:], "under what it holds")
        try move("Table", into: "Knob")
        XCTAssertEqual(engine.state.script.parents, [:], "an item into a control")

        try run("""
        <callstmt><dsgn><node text="FindObject"/><expr><string text="'LibraryForm'"/></expr><node text="Undock"/></dsgn></callstmt>
        <callstmt><dsgn><node text="FindObject"/><expr><string text="'PlaylistForm'"/></expr><node text="Dock"/></dsgn></callstmt>
        <callstmt><dsgn><node text="FindObject"/><expr><string text="'NoSuchForm'"/></expr><node text="Dock"/></dsgn></callstmt>
        """)
        XCTAssertEqual(engine.state.script.objects.values(\.docked), ["LibraryForm": false, "PlaylistForm": true])

        try move("Table", into: "AioHost")
        XCTAssertEqual(engine.state.script.parents, ["Table": "AioHost"])
        try move("Knob", into: "Holder")
        XCTAssertEqual(engine.state.script.parents, ["Table": "AioHost", "Knob": "Holder"], "a control into a control")
        try run("""
        <assignstmt><dsgn><node text="Where"/></dsgn>
          <expr><dsgn><node text="FindObject"/><expr><string text="'Table'"/></expr><node text="Parent"/></dsgn></expr></assignstmt>
        """)
        XCTAssertEqual(engine.state.script.variables["where"], "AioHost")
    }

    /// Once either limit of a shared budget is spent, a later run on it stops at its first step: a
    /// job after one that spent the text budget commits nothing.
    func testASpentTextBudgetStopsTheNextRunsSteps() throws {
        let budget = AIMPSkinScript.Budget()
        XCTAssertThrowsError(try budget.charge(AIMPSkinScript.Budget.byteLimit))
        XCTAssertThrowsError(try budget.step(), "the text budget is spent")
        let skin = try AIMPScriptFixtures.skin(scripts: ["Count": """
        <program><procedure><name text="Execute"/><compoundstmt>
          <assignstmt><dsgn><node text="Given"/></dsgn><expr><number text="1"/></expr></assignstmt>
        </compoundstmt></procedure></program>
        """])
        let engine = AIMPSkinScript.Engine(skin: skin, host: AIMPSkinHostState(player: .probe), state: AIMPSkinState(), budget: budget)
        XCTAssertTrue(engine.handle("Count", sender: "Count"), "stopped on the limit")
        XCTAssertEqual(engine.state.script.variables["given"] ?? "0", "0")
    }

    /// `FindResource(id).Set('ID', …)` keeps as many aliases as `ConfigSet` keeps keys: a loop of
    /// fresh names stops growing the state; an alias already kept can still be repointed.
    func testResourceAliasesAreHeldToTheStoreLimit() throws {
        let engine = try AIMPScriptFixtures.engine()
        func repoint(_ id: String, to target: String) throws {
            try engine.run(AIMPSkinScript.compile(AIMPTestProject.node("""
            <program><procedure><name text="Execute"/><compoundstmt>
              <callstmt><dsgn><node text="FindResource"/><expr><string text="'\(id)'"/></expr><node text="Set"/>
                <expr><string text="'ID'"/></expr><expr><string text="'\(target)'"/></expr></dsgn></callstmt>
            </compoundstmt></procedure></program>
            """)))
        }
        let limit = AIMPSkinScript.Run.storedKeyLimit
        for index in 0..<(limit + 5) { try repoint("Skin.Alias\(index)", to: "Skin.Face") }
        XCTAssertEqual(engine.state.script.resourceLinks.count, limit)
        try repoint("Skin.Alias0", to: "Skin.Face_7")
        XCTAssertEqual(engine.state.script.resourceLinks["Skin.Alias0"], "Skin.Face_7")
        try repoint("Skin.Alias1", to: String(repeating: "x", count: AIMPSkinScript.Run.longestPropertyPath + 1))
        XCTAssertEqual(engine.state.script.resourceLinks["Skin.Alias1"], "Skin.Face", "a target too long is not kept")
    }

    /// A cleared binding set's links stay gone: a new link takes a fresh id, so a handle the script
    /// kept to an old one finds nothing.
    func testAClearedBindingSetKeepsOldHandlesInvalid() {
        var set = AIMPSkinScript.BindingSet()
        let old = set.add(AIMPSkinLink(source: "A", pin: "Position", target: "Value", names: AIMPSkinIndex.Names()))
        set.removeAll()
        let new = set.add(AIMPSkinLink(source: "B", pin: "Position", target: "Value", names: AIMPSkinIndex.Names()))
        XCTAssertNotEqual(old, new)
        XCTAssertNil(set[old])
        XCTAssertEqual(set[new]?.source, "B")
    }

    /// A flat chain of operands deeper than evaluation goes does not compile, so its tree is never
    /// built (freeing one a million levels deep overflowed the stack); one within the limit does.
    func testAnExpressionDeeperThanTheLimitDoesNotCompile() throws {
        func program(operands: Int) throws -> AIMPNode {
            let chain = Array(repeating: #"<number text="1"/>"#, count: operands).joined(separator: #"<op text="+"/>"#)
            return try AIMPTestProject.node("""
            <program><procedure><name text="Execute"/><compoundstmt>
              <assignstmt><dsgn><node text="Given"/></dsgn><expr>\(chain)</expr></assignstmt>
            </compoundstmt></procedure></program>
            """)
        }
        // Each fixture parsed first, so what is rejected is the compiler's, for its depth.
        func rejectsForDepth(_ node: AIMPNode, _ label: String) {
            XCTAssertThrowsError(try AIMPSkinScript.compile(node), label) {
                XCTAssertTrue("\($0)".contains("expression deeper than \(AIMPSkinScript.Run.expressionDepthLimit)"), "\(label): \($0)")
            }
        }
        let limit = AIMPSkinScript.Run.expressionDepthLimit
        rejectsForDepth(try program(operands: 100_000), "a million-level chain")
        rejectsForDepth(try program(operands: limit + 1), "one past the limit")
        XCTAssertNoThrow(try AIMPSkinScript.compile(program(operands: 100)))
        let unary = String(repeating: #"<op text="-"/>"#, count: 10_000) + #"<number text="1"/>"#
        rejectsForDepth(try AIMPTestProject.node("""
        <program><procedure><name text="Execute"/><compoundstmt>
          <assignstmt><dsgn><node text="Given"/></dsgn><expr>\(unary)</expr></assignstmt>
        </compoundstmt></procedure></program>
        """), "ten thousand unary minuses")
    }

    /// A property path no skin writes, thousands of names long, is not kept (laying it over the
    /// control nested a property per name); a skin's own dotted path is.
    func testAPropertyPathTooLongIsNotKept() throws {
        let skin = try AIMPScriptFixtures.skin(form: #"<layout><controls><control name="Knob" class="Button"/></controls></layout>"#)
        let engine = AIMPSkinScript.Engine(skin: skin, host: AIMPSkinHostState(player: .probe), state: AIMPSkinState())
        func set(_ path: String) throws {
            try engine.run(AIMPSkinScript.compile(AIMPTestProject.node("""
            <program><procedure><name text="Execute"/><compoundstmt>
              <callstmt><dsgn><node text="FindObject"/><expr><string text="'Knob'"/></expr><node text="Set"/>
                <expr><string text="'\(path)'"/></expr><expr><number text="1"/></expr></dsgn></callstmt>
            </compoundstmt></procedure></program>
            """)))
        }
        try set(Array(repeating: "a", count: 20_000).joined(separator: "."))
        try set(String(repeating: "b", count: 1_000))
        XCTAssertEqual(engine.state.script["Knob"].properties, [:])
        try set("Resources.ItemBackgroundColors.Playing")
        XCTAssertEqual(Array(engine.state.script["Knob"].properties.keys), ["Resources.ItemBackgroundColors.Playing"])
    }

    // MARK: - Bindings and counters

    /// `BindingsGetDataAsText3` shapes a numeric file field through its expression, as a display
    /// does: `%IN` through `Value MOD 10000` is 1, not "01".
    func testBindingsGetDataAsText3ShapesANumericField() throws {
        var player = AIMPSkinPlayerSnapshot.probe
        player.playlistIndex = 0
        let engine = AIMPSkinScript.Engine(skin: try AIMPScriptFixtures.skin(), host: AIMPSkinHostState(player: player), state: AIMPSkinState())
        try engine.run(AIMPSkinScript.compile(AIMPTestProject.node("""
        <program><procedure><name text="Execute"/><compoundstmt>
          <assignstmt><dsgn><node text="Where"/></dsgn><expr><dsgn><node text="BindingsGetDataAsText3"/>
            <expr><string text="'prvPlayingFileInfo'"/></expr><expr><string text="'FileInfo'"/></expr>
            <expr><string text="'Value MOD 10000'"/></expr><expr><string text="'%IN'"/></expr></dsgn></expr></assignstmt>
        </compoundstmt></procedure></program>
        """)))
        XCTAssertEqual(engine.state.script.variables["where"], "1")
    }

    /// `ExecuteAction` on a link `Source` the skin declares (its counter `acMode`) moves that, not
    /// AIMP's action of the name; one on a page group's `ActivePage` wraps as a click does.
    func testExecuteActionPrefersTheSkinsNamesAndWrapsPages() throws {
        let page = { (name: String) in #"<item class="LayoutContainer" name="\#(name)"/>"# }
        let skin = try AIMPScriptFixtures.skin(form: """
        <layout><items><item class="LayoutContainer" name="Main"><items>
          <item class="LayoutTabbedGroup" name="Info"><items>\(page("First"))\(page("Second"))\(page("Third"))</items></item>
        </items></item></items></layout>
        """, schema: #"<providers><provider name="acMode" class="LogicalOperatorCounter"><properties><property name="Module" value="3"/></properties></provider></providers>"#)
        let execute = { (source: String, pin: String, expression: String) in
            AIMPScriptFixtures.assign("B", "<dsgn><node text=\"TASEBindings\"/><node text=\"Create\"/></dsgn>")
                + AIMPScriptFixtures.assign("L", AIMPScriptFixtures.call("B", "LinkAdd", "Action"))
                + "<callstmt>\(AIMPScriptFixtures.call("L", "Set", "Source", source))</callstmt>"
                + "<callstmt>\(AIMPScriptFixtures.call("L", "Set", "SourcePin", pin))</callstmt>"
                + "<callstmt>\(AIMPScriptFixtures.call("L", "Set", "Expression", expression))</callstmt>"
                + "<callstmt>\(AIMPScriptFixtures.call("B", "ExecuteAction", "Action"))</callstmt>"
        }
        let engine = AIMPSkinScript.Engine(skin: skin, host: AIMPSkinHostState(), state: AIMPSkinState())
        try engine.run(AIMPSkinScript.compile(AIMPTestProject.node("""
        <program><procedure><name text="Execute"/><compoundstmt>
          \(execute("acMode", "Position", "Value + 1"))\(execute("Info", "ActivePage", "Value - 1"))
        </compoundstmt></procedure></program>
        """)))
        XCTAssertEqual(engine.flow.value("acMode", "Position"), 1)
        XCTAssertTrue(engine.actions.isEmpty, "\(engine.actions)")
        XCTAssertEqual(engine.flow.activePage("Info"), 2)
    }

    /// A key named after the action it runs (`acPlayerPlay`): a script's `ExecuteAction` on that name
    /// runs AIMP's action, as a click on the key does. A control's own name is not one the skin declares.
    func testExecuteActionOnAControlsNameRunsTheActionAsAClickDoes() throws {
        let skin = try AIMPScriptFixtures.skin(form: """
        <layout><controls><control name="acPlayerPlay" class="Button"><properties><property name="Bindings">
          <link Source="acPlayerPlay" SourcePin="Visibility" TargetPin="Action"/></property></properties></control></controls></layout>
        """)
        guard case .control(let key)? = skin.index.byName["acPlayerPlay"] else { return XCTFail() }
        XCTAssertEqual(key.input.press, .action(.playerPlay))
        let engine = AIMPSkinScript.Engine(skin: skin, host: AIMPSkinHostState(), state: AIMPSkinState())
        try engine.run(AIMPSkinScript.compile(AIMPTestProject.node("""
        <program><procedure><name text="Execute"/><compoundstmt>
          \(AIMPScriptFixtures.assign("B", "<dsgn><node text=\"TASEBindings\"/><node text=\"Create\"/></dsgn>"))
          \(AIMPScriptFixtures.assign("L", AIMPScriptFixtures.call("B", "LinkAdd", "Action")))
          <callstmt>\(AIMPScriptFixtures.call("L", "Set", "Source", "acPlayerPlay"))</callstmt>
          <callstmt>\(AIMPScriptFixtures.call("L", "Set", "SourcePin", "Visibility"))</callstmt>
          <callstmt>\(AIMPScriptFixtures.call("B", "ExecuteAction", "Action"))</callstmt>
        </compoundstmt></procedure></program>
        """)))
        XCTAssertEqual(engine.actions, [.action(.playerPlay)])
    }

    /// A counter holds what a script sets through its `Module`: 4 of 3 positions is 1.
    func testCounterPositionsAreHeldThroughTheModule() throws {
        let module = #"<property name="Module" value="3"/>"#
        let skin = try AIMPScriptFixtures.skin(scripts: ["Keep": "<program><procedure><name text=\"Execute\"/><compoundstmt/></procedure></program>"],
                                 schema: """
        <providers><provider name="Plain" class="LogicalOperatorCounter"><properties>\(module)</properties></provider>
          <provider name="Scripted" class="ScriptableOperatorCounter"><properties>\(module)
            <property name="PositionDefault" value="4"/><property name="Script" value="Keep"/></properties></provider></providers>
        """)
        let engine = AIMPSkinScript.Engine(skin: skin, host: AIMPSkinHostState(), state: AIMPSkinState())
        try engine.run(AIMPSkinScript.compile(AIMPTestProject.node("""
        <program><procedure><name text="Execute"/><compoundstmt><callstmt><dsgn><node text="FindObject"/><expr><string text="'Plain'"/></expr><node text="Set"/>
          <expr><string text="'Position'"/></expr><expr><number text="4"/></expr></dsgn></callstmt>
        <callstmt><dsgn><node text="FindObject"/><expr><string text="'Scripted'"/></expr><node text="Set"/>
          <expr><string text="'Position'"/></expr><expr><number text="5"/></expr></dsgn></callstmt>
        </compoundstmt></procedure></program>
        """)))
        XCTAssertEqual(engine.state.script["Plain"].counter, 1)
        XCTAssertEqual(engine.state.script["Scripted"].counter, 2, "a scripted counter's too, its script run on the wrapped position")
    }

    /// A window that follows a counter follows where the counter's script leaves it: moved to 1 (the
    /// window shown) and put back to 0 by its script, the window is hidden again.
    func testAWindowFollowsWhereTheCountersScriptLeavesIt() throws {
        let window = #"<layout><items><item name="Unit"><properties><property name="Size" value="20,20"/></properties></item></items></layout>"#
        let skin = try AIMPScriptFixtures.skin(entries: [("PlaylistForm.xml", window)], scripts: ["Back": """
        <program><procedure><name text="Execute"/>
          <parameters><varparams/><var><ident text="State"/><type text="Integer"/></var></parameters>
          <compoundstmt><assignstmt><dsgn><node text="State"/></dsgn><expr><number text="0"/></expr></assignstmt></compoundstmt>
        </procedure></program>
        """], schema: """
        <forms><form name="AIMPMainForm"/><form name="PlaylistForm" master="AIMPMainForm"><properties><property name="Bindings">
          <link Source="Win" SourcePin="Position" TargetPin="Visibility"/></property>
          <property name="InitialVisible" value="False"/></properties></form></forms>
        <providers><provider name="Win" class="ScriptableOperatorCounter"><properties><property name="Module" value="2"/>
          <property name="Script" value="Back"/></properties></provider></providers>
        """)
        XCTAssertEqual(skin.index.windowCounters.keys.sorted(), ["Win"])
        let engine = AIMPSkinScript.Engine(skin: skin, host: AIMPSkinHostState(), state: AIMPSkinState())
        try engine.movingCounter("Win", to: 1)
        XCTAssertEqual(engine.state.script["Win"].counter, 0)
        XCTAssertFalse(engine.flow.isVisible("PlaylistForm"))
    }

    /// A counter script that always runs past the call depth fails as a script error does: it runs
    /// once for its input, not again on every pass of every tick, spending the budget the skin's
    /// other scripts run on. Only a spent budget puts its input back to run on a later tick.
    func testAScriptStoppedByACapItAlwaysHitsIsNotRetried() throws {
        let skin = try AIMPScriptFixtures.skin(scripts: ["Deep": """
        <program>
          <procedure><name text="F"/><compoundstmt><callstmt><dsgn><node text="F"/></dsgn></callstmt></compoundstmt></procedure>
          <procedure><name text="Execute"/><compoundstmt><callstmt><dsgn><node text="F"/></dsgn></callstmt></compoundstmt></procedure>
        </program>
        """], schema: """
        <providers><provider name="In" class="LogicalOperatorCounter"/>
          <provider name="Deep" class="ScriptableOperatorCounter"><properties><property name="Script" value="Deep"/>
            <property name="Bindings"><link Source="In" SourcePin="Position" TargetPin="Position"/></property></properties></provider></providers>
        """)
        let first = AIMPSkinScript.Budget()
        let engine = AIMPSkinScript.Engine(skin: skin, host: AIMPSkinHostState(), state: AIMPSkinState(), budget: first)
        engine.settle()
        XCTAssertGreaterThan(first.steps, 0, "it ran")
        XCTAssertFalse(first.isSpent)
        XCTAssertNotNil(engine.state.animation["Deep"].scriptInputs, "its input is seen")
        let once = first.steps
        let next = AIMPSkinScript.Budget()
        AIMPSkinScript.Engine(skin: skin, host: AIMPSkinHostState(), state: engine.state, budget: next).settle()
        XCTAssertEqual(next.steps, 0, "the next tick does not run it again")
        // One run, not one per settle pass.
        let alone = AIMPSkinScript.Budget()
        let rerun = AIMPSkinScript.Engine(skin: skin, host: AIMPSkinHostState(), state: AIMPSkinState(), budget: alone)
        XCTAssertThrowsError(try rerun.run(try XCTUnwrap(skin.scripts.programs["deep"])))
        XCTAssertLessThanOrEqual(once, alone.steps + 1)
    }

    /// A timer a script switches off keeps off while its `Accessibility` gate stays as it stood when
    /// the script wrote it, though the gate moved since the timers last fired.
    func testATimerSwitchedOffHoldsAgainstTheGateAsWritten() throws {
        let skin = try AIMPScriptFixtures.skin(schema: """
        <providers><provider name="G" class="LogicalOperatorCounter"><properties><property name="Module" value="2"/></properties></provider>
          <provider name="T" class="LogicalOperatorTimer"><properties><property name="Bindings">
            <link Source="G" SourcePin="Position" TargetPin="Accessibility"/></property></properties></provider></providers>
        """)
        let engine = AIMPSkinScript.Engine(skin: skin, host: AIMPSkinHostState(), state: AIMPSkinState())
        engine.fireTimers()
        try engine.run(AIMPSkinScript.compile(AIMPTestProject.node("""
        <program><procedure><name text="Execute"/><compoundstmt>\(AIMPScriptFixtures.set("G", "Position", "1"))\(AIMPScriptFixtures.set("T", "Enabled", "0"))</compoundstmt></procedure></program>
        """)))
        engine.fireTimers()
        XCTAssertEqual(engine.state.script["T"].timerEnabled, false)
    }

    /// The right-click reset of a knob on `prvEqualizer.Preamp` resets the preamp its drag moves.
    func testThePreampKnobsResetIsThePreamp() throws {
        let bindings = AIMPSkinBindings(links: [AIMPSkinLink(source: "prvEqualizer", pin: "Preamp", target: "ContextMenu",
                                                             expression: "50", names: AIMPSkinIndex.Names())])
        let input = AIMPSkinControl.Input(className: "Slider", handlers: .init(), bindings: bindings, index: try AIMPScriptFixtures.skin().index)
        XCTAssertEqual(input.rightClick, .setValue(provider: .preamp, value: 0.5))
    }

    /// A form's window as Flo 4K's load script reads and sets it: `Get('Left')`… reads the place the
    /// window gives (`AIMPSkinHostState.places`), `Set` on a form asks the window to move or size it
    /// (an endless value is no place), and on anything else it stays a property; `CurrentDPI` is
    /// AIMP's 96, which Flo divides by.
    func testAFormsPlaceIsReadFromItsWindowAndSetThroughIt() throws {
        func get(_ object: String, _ property: String) -> String {
            "<dsgn><node text=\"FindObject\"/><expr><string text=\"'\(object)'\"/></expr><node text=\"Get\"/>"
                + "<expr><string text=\"'\(property)'\"/></expr></dsgn>"
        }
        var host = AIMPSkinHostState(player: .probe)
        host.places[AIMPFormRole.mainForm] = CGRect(x: 888, y: 500, width: 24, height: 22)
        let engine = AIMPSkinScript.Engine(skin: try AIMPScriptFixtures.skin(), host: host, state: AIMPSkinState())
        try engine.run(AIMPSkinScript.compile(AIMPTestProject.node("""
        <program><procedure><name text="Execute"/><compoundstmt>
          \(AIMPScriptFixtures.assign("Given", get("AIMPMainForm", "Left"))) \(AIMPScriptFixtures.assign("Seen", get("AIMPMainForm", "Width")))
          \(AIMPScriptFixtures.assign("Defaulted", "<dsgn><node text=\"BindingsGetDataAsInteger\"/><expr><string text=\"'AIMPMainForm'\"/></expr>"
              + "<expr><string text=\"'CurrentDPI'\"/></expr></dsgn>"))
          \(AIMPScriptFixtures.set("AIMPMainForm", "Width", "1800")) \(AIMPScriptFixtures.set("AIMPMainForm", "Left", "0"))
          \(AIMPScriptFixtures.set("Nothing", "Width", "5"))
        </compoundstmt></procedure></program>
        """)))
        XCTAssertEqual(engine.state.script.variables["given"], "888")
        XCTAssertEqual(engine.state.script.variables["seen"], "24")
        XCTAssertEqual(engine.state.script.variables["defaulted"], "96")
        XCTAssertEqual(engine.actions, [.place(form: AIMPFormRole.mainForm, .width, 1800), .place(form: AIMPFormRole.mainForm, .left, 0)],
                       "a name that is no form asks nothing")
    }

    /// A form window's `WindowState`: `wsNormal`, `wsMaximized` while maximized. A4's layout keys
    /// size the deck to the layout only while it reads `wsNormal`.
    func testAFormsWindowStateReadsWhetherItIsMaximized() throws {
        let read = "<dsgn><node text=\"FindObject\"/><expr><string text=\"'AIMPMainForm'\"/></expr><node text=\"Get\"/>"
            + "<expr><string text=\"'WindowState'\"/></expr></dsgn>"
        let program = try AIMPTestProject.node("""
        <program><procedure><name text="Execute"/><compoundstmt>\(AIMPScriptFixtures.assign("Given", read))</compoundstmt></procedure></program>
        """)
        var host = AIMPSkinHostState(player: .probe)
        host.places[AIMPFormRole.mainForm] = CGRect(x: 0, y: 0, width: 24, height: 22)
        for (maximized, expected) in [(false, "wsNormal"), (true, "wsMaximized")] {
            host.maximized = maximized ? [AIMPFormRole.mainForm] : []
            let engine = AIMPSkinScript.Engine(skin: try AIMPScriptFixtures.skin(), host: host, state: AIMPSkinState())
            try engine.run(AIMPSkinScript.compile(program))
            XCTAssertEqual(engine.state.script.variables["given"], expected)
        }
    }

    /// A counter's `Module` and `PositionDefault` read as the skin wrote them: Soot's settings place a
    /// tint's label by the one and reset every option to the other.
    func testAScriptReadsACountersModuleAndDefault() throws {
        let skin = try AIMPScriptFixtures.skin(schema: #"""
            <providers><provider class="LogicalOperatorCounter" name="Tint"><properties>
              <property name="Module" value="81"/><property name="PositionDefault" value="20"/></properties></provider></providers>
            """#)
        let engine = AIMPSkinScript.Engine(skin: skin, host: AIMPSkinHostState(), state: AIMPSkinState())
        func get(_ property: String) -> String {
            "<dsgn><node text=\"FindObject\"/><expr><string text=\"'Tint'\"/></expr><node text=\"Get\"/><expr><string text=\"'\(property)'\"/></expr></dsgn>"
        }
        let body = AIMPScriptFixtures.assign("Seen", get("Module")) + AIMPScriptFixtures.assign("Given", get("PositionDefault"))
        try engine.run(AIMPSkinScript.compile(AIMPTestProject.node("<program><compoundstmt>\(body)</compoundstmt></program>")))
        XCTAssertEqual(engine.state.script.variables["seen"], "81")
        XCTAssertEqual(engine.state.script.variables["given"], "20")

        // The counter's own script reads them of `Self`.
        let own = "<dsgn><node text=\"Self\"/><node text=\"Get\"/><expr><string text=\"'Module'\"/></expr></dsgn>"
        let scripted = try AIMPScriptFixtures.skin(scripts: ["Label": "<program><procedure><name text=\"Execute\"/><compoundstmt>\(AIMPScriptFixtures.assign("Seen", own))</compoundstmt></procedure></program>"],
                                     schema: #"""
            <providers><provider class="ScriptableOperatorCounter" name="Tint"><properties><property name="Module" value="81"/>
              <property name="Script" value="Label"/></properties></provider></providers>
            """#)
        let counters = AIMPSkinScript.Engine(skin: scripted, host: AIMPSkinHostState(), state: AIMPSkinState())
        counters.setCounter("Tint", to: 5)
        XCTAssertEqual(counters.state.script.variables["seen"], "81")
    }
}
