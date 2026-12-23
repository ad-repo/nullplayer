import CoreGraphics
import XCTest
@testable import NullPlayer

/// `AIMPSkinStore`: what AIMP mode keeps of each installed skin, by its installed name, so two skins
/// that embed one name (or none) never share a record.
final class AIMPSkinStoreTests: XCTestCase {
    /// Hidden and never recorded are different answers: only the first overrides a skin's default.
    func testVisibilityTellsClosedFromNeverRecorded() {
        let store = AIMPSkinStore(defaults: scopedDefaults())
        let a = store.skin("A"), b = store.skin("B")
        XCTAssertEqual(a.visibility, [:])
        a.setVisibility(false, window: "Speakers")
        a.setVisibility(true, window: "Amp")
        b.setVisibility(true, window: "Speakers")
        XCTAssertEqual(a.visibility, ["speakers": false, "amp": true])
        XCTAssertEqual(b.visibility, ["speakers": true])
        XCTAssertNil(a.visibility["remote"])
    }

    /// A size is kept per skin and form, the main form apart from the others; an empty one is none.
    func testSizesArePerSkinAndForm() {
        let store = AIMPSkinStore(defaults: scopedDefaults())
        let a = store.skin("A")
        XCTAssertNil(a.size(form: nil))
        a.setSize(CGSize(width: 400, height: 300), form: nil)
        a.setSize(CGSize(width: 200, height: 100), form: "Playlist")
        store.skin("B").setSize(CGSize(width: 0, height: 100), form: nil)
        XCTAssertEqual(a.size(form: nil), CGSize(width: 400, height: 300))
        XCTAssertEqual(a.size(form: "playlist"), CGSize(width: 200, height: 100))
        XCTAssertNil(store.skin("B").size(form: nil), "an empty size is none")
        XCTAssertNil(store.skin("").size(form: nil), "a skin's records are its installed name's alone")
    }

    /// AIMP shows a playlist's details by default; the choice is the player's, not a skin's.
    func testPlaylistDetailsShowUntilTurnedOff() {
        let defaults = scopedDefaults()
        XCTAssertTrue(AIMPSkinStore(defaults: defaults).playlistShowsDetails)
        AIMPSkinStore(defaults: defaults).playlistShowsDetails = false
        XCTAssertFalse(AIMPSkinStore(defaults: defaults).playlistShowsDetails)
        AIMPSkinStore(defaults: defaults).playlistShowsDetails = true
        XCTAssertTrue(AIMPSkinStore(defaults: defaults).playlistShowsDetails)
    }

    func testTheVisualizationModeIsKeptPerSkin() {
        let store = AIMPSkinStore(defaults: scopedDefaults())
        XCTAssertNil(store.skin("A").visualMode)
        store.skin("A").setVisualMode(.vu)
        XCTAssertEqual(store.skin("A").visualMode, .vu)
        XCTAssertNil(store.skin("B").visualMode)
    }

    /// A form's place is kept as its offset from the deck, under a key of its own (screen origins
    /// kept before under `aimpViewOrigins` are not read as offsets).
    func testOffsetsAreTheFamilysWindowStore() {
        let defaults = scopedDefaults()
        defaults.set(["4:deck|speaker": [900, 900]], forKey: "aimpViewOrigins")
        AIMPSkinStore(defaults: defaults).skin("Deck").setOffset(CGPoint(x: 1, y: -2), window: "Speaker")
        XCTAssertEqual(AIMPSkinStore(defaults: defaults).skin("Deck").offset(window: "Speaker"), CGPoint(x: 1, y: -2))
        XCTAssertEqual(defaults.dictionary(forKey: "aimpFormCanvasPlaces") as? [String: [Double]], ["4:deck|speaker": [1, -2]])
    }

    /// What a skin's scripts keep with `ConfigSet` is kept per skin, as AIMP keeps it; a skin's first
    /// show is told once.
    func testScriptConfigAndTheFirstShowArePerSkin() {
        let store = AIMPSkinStore(defaults: scopedDefaults())
        XCTAssertEqual(store.skin("Flo").config, [:])
        store.skin("Flo").setConfig(["Display_Ok": "1", "Display_Width": "1800"])
        XCTAssertEqual(store.skin("Flo").config, ["Display_Ok": "1", "Display_Width": "1800"])
        XCTAssertEqual(store.skin("Other").config, [:])
        XCTAssertTrue(store.skin("Flo").takeFirstShow())
        XCTAssertFalse(store.skin("Flo").takeFirstShow())
        XCTAssertTrue(store.skin("Other").takeFirstShow())
    }

    /// Where a skin's counters were left is kept per skin, as given: which are kept is the runtime's.
    func testCountersArePerSkin() {
        let store = AIMPSkinStore(defaults: scopedDefaults())
        XCTAssertEqual(store.skin("Denon").counters, [:])
        store.skin("Denon").setCounters(["ProgressVisible_Counter": 1, "Dur_Counter": 0])
        XCTAssertEqual(store.skin("Denon").counters, ["ProgressVisible_Counter": 1, "Dur_Counter": 0])
        XCTAssertEqual(store.skin("Onkyo").counters, [:])
        store.skin("Denon").setCounters([:])
        XCTAssertEqual(store.skin("Denon").counters, [:])
    }

    /// The page each of a skin's groups was left on is kept per skin, as given: which are kept is the runtime's.
    func testPagesArePerSkin() {
        let store = AIMPSkinStore(defaults: scopedDefaults())
        XCTAssertEqual(store.skin("Analogue").pages, [:])
        store.skin("Analogue").setPages(["SW_AboutView": "SW_About_Hide"])
        XCTAssertEqual(store.skin("Analogue").pages, ["SW_AboutView": "SW_About_Hide"])
        XCTAssertEqual(store.skin("Alchemy").pages, [:])
        store.skin("Analogue").setPages([:])
        XCTAssertEqual(store.skin("Analogue").pages, [:])
    }

    /// A runtime puts back the page each group nothing but a key or script turns was left on, by
    /// its name, before its load scripts run, as AIMP 5.40 keeps Analogue's About closed (#1130); a
    /// page the skin no longer has, or a group it no longer has, is dropped. A group its `ActivePage`
    /// binding or its pages' own bindings turn follows them, as AIMP's does, so is neither restored
    /// nor kept; two groups that each take the other's page are turned by neither (`pageLink`), so
    /// both are. Kept when asked, not as they turn: those off the page the skin opens the group on,
    /// as the group shows it, a script's turn past its ends kept as the end.
    @MainActor func testARuntimeRestoresAndKeepsItsSkinsPages() throws {
        func group(_ name: String, _ pages: [String], bindings: String = "", pageBindings: String = "",
                   firstHidden: Bool = false) -> String {
            let items = pages.enumerated().map { index, page in
                let hidden = firstHidden && index == 0 ? #"<property name="Visible" value="False"/>"# : ""
                let bound = index == 0 ? pageBindings : ""
                return #"<item class="LayoutContainer" name="\#(page)"><properties>\#(hidden)\#(bound)</properties></item>"#
            }.joined()
            return #"<item class="LayoutTabbedGroup" name="\#(name)"><properties>\#(bindings)</properties><items>\#(items)</items></item>"#
        }
        let form = "<layout><items>"
            + group("Switch", ["Show", "Hide"])
            + group("Theme", ["Dark", "Light", "Blue"])
            + group("Opened", ["Off", "On"], firstHidden: true)
            + group("Bound", ["B0", "B1"],
                    bindings: #"<property name="Bindings"><link Source="Page" SourcePin="Position" TargetPin="ActivePage"/></property>"#)
            + group("Follows", ["F0", "F1"],
                    pageBindings: #"<property name="Bindings"><link Source="Page" SourcePin="Position" TargetPin="Visibility"/></property>"#)
            + group("PairL", ["L0", "L1"],
                    bindings: #"<property name="Bindings"><link Source="PairR" SourcePin="ActivePage" TargetPin="ActivePage"/></property>"#)
            + group("PairR", ["R0", "R1"],
                    bindings: #"<property name="Bindings"><link Source="PairL" SourcePin="ActivePage" TargetPin="ActivePage"/></property>"#)
            + "</items></layout>"
        let page = #"<provider name="Page" class="LogicalOperatorCounter"><properties><property name="Module" value="2"/></properties></provider>"#
        let skin = try AIMPSkinScriptTests.skin(form: form, scripts: [:], schema: "<providers>\(page)</providers>")
        let records = AIMPSkinStore(defaults: scopedDefaults()).skin("Analogue")
        let saved = ["Switch": "Hide", "Theme": "Purple", "Opened": "Off", "Bound": "B1", "Follows": "F1", "Gone": "X",
                     "PairL": "L1", "PairR": "R1"]
        records.setPages(saved)
        let runtime = AIMPSkinRuntime(skin: skin, player: AIMPSkinPlayerSnapshot(), records: records)
        XCTAssertEqual(runtime.state.script.objects.values(\.activePage), ["Switch": 1, "Opened": 0, "PairL": 1, "PairR": 1],
                       "a page the skin no longer has is dropped; a bound group is not restored")
        XCTAssertEqual(runtime.flow.activePage("Switch"), 1)
        XCTAssertEqual(runtime.flow.activePage("Opened"), 0)
        runtime.state.script["Switch"].activePage = 0
        runtime.state.script["Theme"].activePage = 7
        runtime.state.script["Opened"].activePage = -1
        runtime.state.script["Bound"].activePage = 1
        runtime.state.script["Follows"].activePage = 1
        XCTAssertEqual(records.pages, saved, "kept only when asked, not as they turn")
        runtime.keepRecords()
        XCTAssertEqual(records.pages, ["Theme": "Blue", "Opened": "Off", "PairL": "L1", "PairR": "R1"],
                       "each off the page the skin opens it on (Opened opens on On, its first page saved hidden), as shown")
    }

    /// A fixed window opens with a page restored bigger than the one it opens on as a turn to it
    /// sizes it: Flo 4K relaunched on its Mode 2 page stood clipped to its bar's 24x22, not 272x100
    /// (#1130). With nothing restored it opens as before.
    @MainActor func testAFixedWindowOpensAtARestoredPagesSize() throws {
        let skin = try AIMPSkinScriptTests.skin(form: """
        <layout><items><item class="LayoutTabbedGroup" name="Mode"><properties><property name="Alignment" value="laClient"/></properties><items>
          <item class="LayoutContainer" name="Bar"><properties><property name="SizeMinimal" value="40,20"/></properties></item>
          <item class="LayoutContainer" name="Panel"><properties><property name="Visible" value="False"/><property name="SizeMinimal" value="200,100"/></properties></item>
        </items></item></items></layout>
        """, scripts: [:])
        func launch(_ pages: [String: String]) throws -> CGSize {
            let records = AIMPSkinStore(defaults: scopedDefaults()).skin("Fixed")
            records.setPages(pages)
            let view = AIMPSkinMainView(frame: CGRect(origin: .zero, size: try XCTUnwrap(AIMPSkinRenderer.naturalSize(skin))))
            view.scheduler.timing = .probe(clock: nil)
            let runtime = AIMPSkinRuntime(skin: skin, player: AIMPSkinPlayerSnapshot(), records: records)
            runtime.scripts.timing = .inline
            view.runtime = runtime
            runtime.start()
            defer { runtime.stop() }
            return view.sizing.canvas
        }
        XCTAssertEqual(try launch([:]), CGSize(width: 40, height: 20), "opens on its bar")
        XCTAssertEqual(try launch(["Mode": "Panel"]), CGSize(width: 200, height: 100), "opens on the panel it was left on")
    }

    /// A runtime puts back the counters its skin still declares, bound to nothing, before its load
    /// scripts run, wrapped by their `Module`; it keeps, when asked and not as they move, those away
    /// from their `PositionDefault`, as AIMP 5.40 writes them: 0 kept where the default is 9, the
    /// default not kept. A bound counter takes its binding's value as the skin loads, so is neither.
    @MainActor func testARuntimeRestoresAndKeepsItsSkinsCounters() throws {
        let skin = try AIMPSkinScriptTests.skin(schema: """
        <providers><provider name="Shown" class="LogicalOperatorCounter"/><provider name="Scripted" class="ScriptableOperatorCounter"/>
          <provider name="Shrunk" class="LogicalOperatorCounter"><properties><property name="Module" value="3"/></properties></provider>
          <provider name="Zeroed" class="LogicalOperatorCounter"><properties><property name="Module" value="100"/>
            <property name="PositionDefault" value="9"/></properties></provider>
          <provider name="Rested" class="LogicalOperatorCounter"><properties><property name="Module" value="100"/>
            <property name="PositionDefault" value="9"/></properties></provider>
          <provider name="Bound" class="LogicalOperatorCounter"><properties>
            <property name="Bindings"><link Source="Shown" SourcePin="Position" TargetPin="Position"/></property></properties></provider>
          <provider name="NowATimer" class="LogicalOperatorTimer"/></providers>
        """)
        let records = AIMPSkinStore(defaults: scopedDefaults()).skin("Denon")
        let saved = ["Shown": 1, "Scripted": 2, "NowATimer": 3, "Gone": 4, "Shrunk": 4, "Zeroed": 0, "Bound": 1]
        records.setCounters(saved)
        let runtime = AIMPSkinRuntime(skin: skin, player: AIMPSkinPlayerSnapshot(), records: records)
        XCTAssertEqual(runtime.state.script.objects.values(\.counter), ["Shown": 1, "Scripted": 2, "Shrunk": 1, "Zeroed": 0],
                       "a position past the skin's Module now is wrapped; a bound counter is not restored")
        runtime.state.script["Shown"].counter = 0
        runtime.state.script["Scripted"].counter = 5
        runtime.state.script["Rested"].counter = 9
        runtime.state.script["Bound"].counter = 1
        XCTAssertEqual(records.counters, saved, "kept only when asked, not as they move")
        runtime.keepRecords()
        XCTAssertEqual(records.counters, ["Scripted": 5, "Shrunk": 1, "Zeroed": 0])
    }
}
