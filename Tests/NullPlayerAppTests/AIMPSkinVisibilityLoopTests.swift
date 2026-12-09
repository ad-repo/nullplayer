import XCTest
@testable import NullPlayer

/// Items whose `Visibility` bindings read each other (ad-repo/nullplayer#949). AIMP 5.40 runs such
/// bindings once, in document order: each reads the other item as it stands then, its
/// `InitialVisible` until its own binding has run. Measured on Loreen's two panels, each shown only
/// while the other is hidden (`Expression="value=0"`).
final class AIMPSkinVisibilityLoopTests: XCTestCase {
    private func panel(_ name: String, reads other: String, expression: String = "value=0", saved: Bool = false) -> String {
        """
        <item class="LayoutContainer" name="\(name)"><properties>
          <property name="Alignment" value="laClient"/>
          <property name="Bindings"><link Source="\(other)" SourcePin="Visibility" TargetPin="Visibility" Expression="\(expression)"/></property>
          \(saved ? "" : #"<property name="InitialVisible" value="False"/>"#)
        </properties></item>
        """
    }

    private func skin(_ items: String) throws -> AIMPSkin {
        try AIMPTestProject.skin([("AIMPMainForm.xml", Data("<layout><items>\(items)</items></layout>".utf8))])
    }

    /// Each item's visibility, as the painter shows it (`isShown`) and as a binding reads it
    /// (`value(_:_:)`): the two must agree.
    private func shown(_ skin: AIMPSkin, _ names: [String], state: AIMPSkinState = .init(),
                       file: StaticString = #filePath, line: UInt = #line) throws -> [Bool] {
        let flow = AIMPSkinDataflow(skin: skin, host: .init(), state: state)
        return try names.map { name in
            let item = try XCTUnwrap(skin.index.form(nil)?.item(named: name), file: file, line: line)
            let painted = flow.isShown(item), read = flow.value(name, "Visibility") != 0
            XCTAssertEqual(painted, read, "\(name): drawn and read alike", file: file, line: line)
            return painted
        }
    }

    func testAPairOfOppositesShowsOneByDocumentOrderAndStartingState() throws {
        // (first in the document, which starts shown) → which shows, as AIMP 5.40 showed it.
        let cases: [(first: String, saved: Set<String>, shows: String, note: String)] = [
            ("Playlist", [], "Playlist", "stock Loreen: the first reads the other's starting hidden"),
            ("Equalizer", [], "Equalizer", "order swapped"),
            ("Playlist", ["Equalizer"], "Equalizer", "the first reads the other's starting shown"),
            ("Playlist", ["Playlist"], "Playlist", "the first's own start plays no part: its binding reads the second's"),
            ("Playlist", ["Playlist", "Equalizer"], "Equalizer", "both start shown"),
            ("Equalizer", ["Playlist"], "Playlist", "order swapped, the second starts shown"),
        ]
        for c in cases {
            let second = c.first == "Playlist" ? "Equalizer" : "Playlist"
            let skin = try skin(panel(c.first, reads: second, saved: c.saved.contains(c.first))
                                + panel(second, reads: c.first, saved: c.saved.contains(second)))
            let result = try shown(skin, ["Playlist", "Equalizer"])
            XCTAssertEqual(result, [c.shows == "Playlist", c.shows == "Equalizer"], c.note)
        }
    }

    func testAPairThatShowsTogetherFollowsTheFirstsReading() throws {
        // Both bound to show with the other: the first copies the second's start, the second the first.
        let together = try skin(panel("A", reads: "B", expression: "value", saved: false) + panel("B", reads: "A", expression: "value", saved: true))
        XCTAssertEqual(try shown(together, ["A", "B"]), [true, true])
        let apart = try skin(panel("A", reads: "B", expression: "value", saved: true) + panel("B", reads: "A", expression: "value", saved: false))
        XCTAssertEqual(try shown(apart, ["A", "B"]), [false, false])
    }

    func testAKeyShowingEitherSideHoldsOverTheLoop() throws {
        // Loreen's equalizer key sets `_equalizer` shown over its binding; the playlist then hides,
        // and `_equalizer`'s binding, reading that, must not count as a move that hands it back.
        let skin = try skin(panel("Playlist", reads: "Equalizer") + panel("Equalizer", reads: "Playlist"))
        for (name, value, expected) in [("Equalizer", true, [false, true]), ("Playlist", false, [false, true]),
                                        ("Playlist", true, [true, false])] {
            var state = AIMPSkinState()
            state.override(.visible, of: name, to: value, flow: AIMPSkinDataflow(skin: skin, host: .init(), state: state))
            state.handBack(.visible, flow: AIMPSkinDataflow(skin: skin, host: .init(), state: state))
            XCTAssertEqual(state.script[name].visible, value, "\(name) set \(value) still held after a settle")
            XCTAssertEqual(try shown(skin, ["Playlist", "Equalizer"], state: state), expected, "\(name) set \(value)")
        }
    }

    func testKeysForEitherSideKeepSwappingThem() throws {
        // Loreen's equalizer and playlist keys, each bound to its panel's `Visibility`, toggle it
        // (`override` to the opposite of what it reads, then a settle). Showing one hides the other
        // through its binding, as AIMP pushes a change on: a key's override of the other side does
        // not stand over it (both shown, the playlist drawn over the equalizer, the equalizer key
        // seemingly dead).
        let skin = try skin(panel("Playlist", reads: "Equalizer") + panel("Equalizer", reads: "Playlist"))
        var state = AIMPSkinState()
        for (key, expected) in [("Equalizer", [false, true]), ("Playlist", [true, false]), ("Equalizer", [false, true]),
                                ("Playlist", [true, false]), ("Playlist", [false, true]), ("Equalizer", [true, false])] {
            let flow = AIMPSkinDataflow(skin: skin, host: .init(), state: state)
            state.override(.visible, of: key, to: flow.value(key, "Visibility") == 0, flow: flow)
            state.handBack(.visible, flow: AIMPSkinDataflow(skin: skin, host: .init(), state: state))
            XCTAssertEqual(try shown(skin, ["Playlist", "Equalizer"], state: state), expected, "after the \(key) key")
        }
    }

    func testAScriptSettingOneSideAfterAKeyOnTheOtherHolds() throws {
        // The playlist key hides the playlist (the equalizer shows by its binding); a script then
        // sets the equalizer shown. Nothing moves, and nothing hands the script's set back.
        let skin = try skin(panel("Playlist", reads: "Equalizer") + panel("Equalizer", reads: "Playlist"))
        var state = AIMPSkinState()
        for (name, value) in [("Playlist", false), ("Equalizer", true)] {
            state.override(.visible, of: name, to: value, flow: AIMPSkinDataflow(skin: skin, host: .init(), state: state))
            state.handBack(.visible, flow: AIMPSkinDataflow(skin: skin, host: .init(), state: state))
            XCTAssertEqual(try shown(skin, ["Playlist", "Equalizer"], state: state), [false, true], "\(name) set \(value)")
        }
        XCTAssertEqual(state.script["Equalizer"].visible, true, "the script's set holds")
    }

    func testAKeyInALoopOfFourHandsBackTheWholeLoop() throws {
        // A = not D, B = not A, C = not B, D = not C: A and C are not neighbours, yet showing one
        // hands the other back, so the loop alternates from what was set last.
        let skin = try skin(panel("A", reads: "D") + panel("B", reads: "A") + panel("C", reads: "B") + panel("D", reads: "C"))
        var state = AIMPSkinState()
        for (name, value, expected) in [("A", true, [true, false, true, false]), ("C", false, [false, true, false, true])] {
            state.override(.visible, of: name, to: value, flow: AIMPSkinDataflow(skin: skin, host: .init(), state: state))
            state.handBack(.visible, flow: AIMPSkinDataflow(skin: skin, host: .init(), state: state))
            XCTAssertEqual(try shown(skin, ["A", "B", "C", "D"], state: state), expected, "\(name) set \(value)")
        }
    }

    func testAKeysOverrideIsHandedBackAsTheOtherSideMoves() throws {
        // The equalizer, shown by its key, goes back to its binding once a script hides the
        // playlist: its binding's reading moved (from hidden to shown) for a reason of its own.
        let skin = try skin(panel("Playlist", reads: "Equalizer") + panel("Equalizer", reads: "Playlist"))
        var state = AIMPSkinState()
        state.override(.visible, of: "Equalizer", to: true, flow: AIMPSkinDataflow(skin: skin, host: .init(), state: state))
        state.script["Playlist"].visible = false
        state.handBack(.visible, flow: AIMPSkinDataflow(skin: skin, host: .init(), state: state))
        XCTAssertNil(state.script["Equalizer"].visible, "handed back")
        XCTAssertEqual(try shown(skin, ["Playlist", "Equalizer"], state: state), [false, true])
    }

    func testAScriptShowingEitherSideHidesTheOther() throws {
        let skin = try skin(panel("Playlist", reads: "Equalizer") + panel("Equalizer", reads: "Playlist"))
        var state = AIMPSkinState()
        state.script["Equalizer"].visible = true
        XCTAssertEqual(try shown(skin, ["Playlist", "Equalizer"], state: state), [false, true], "the later one shown by a script")
        state = AIMPSkinState()
        state.script["Playlist"].visible = false
        XCTAssertEqual(try shown(skin, ["Playlist", "Equalizer"], state: state), [false, true], "the earlier one hidden by a script")
    }

    func testALoopOfThreeRunsInDocumentOrder() throws {
        // A = not C (C later: its start, hidden) → shown; B = not A → hidden; C = not B → shown.
        let skin = try skin(panel("A", reads: "C") + panel("B", reads: "A") + panel("C", reads: "B"))
        XCTAssertEqual(try shown(skin, ["A", "B", "C"]), [true, false, true])
    }

    func testAnItemOutsideALoopKeepsItsSavedHidden() throws {
        // Read by another binding, an item saved hidden stays hidden whatever its own binding reads
        // (unchanged): only a loop's items read their bindings over `InitialVisible`.
        let skin = try skin("""
        <item class="LayoutContainer" name="Source"/>
        \(panel("Saved", reads: "Source", expression: "value"))
        """)
        let flow = AIMPSkinDataflow(skin: skin, host: .init(), state: .init())
        XCTAssertEqual(flow.value("Saved", "Visibility"), 0)
        XCTAssertTrue(skin.index.loopReads.isEmpty, "no loop")
    }
}
