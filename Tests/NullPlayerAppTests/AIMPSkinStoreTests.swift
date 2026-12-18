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

    /// Where a skin's counters were left is kept per skin, those away from 0 only, as AIMP 5.40 writes
    /// them to the skin's `.ini`: one set back to 0 since is dropped.
    func testCountersAwayFromZeroArePerSkin() {
        let store = AIMPSkinStore(defaults: scopedDefaults())
        XCTAssertEqual(store.skin("Denon").counters, [:])
        store.skin("Denon").setCounters(["ProgressBar_Counter": 1, "RunningLine_Counter": 0, "Frame_L_Counter": 7])
        XCTAssertEqual(store.skin("Denon").counters, ["ProgressBar_Counter": 1, "Frame_L_Counter": 7])
        XCTAssertEqual(store.skin("Onkyo").counters, [:])
        store.skin("Denon").setCounters(["ProgressBar_Counter": 0])
        XCTAssertEqual(store.skin("Denon").counters, [:], "a counter set back to 0 is no longer kept")
    }

    /// A runtime puts back the counters its skin still declares before its load scripts run, wrapped by
    /// their `Module`, skipping a name a skin update dropped or made something else, and keeps where
    /// they were left when asked.
    @MainActor func testARuntimeRestoresAndKeepsItsSkinsCounters() throws {
        let skin = try AIMPSkinScriptTests.skin(schema: """
        <providers><provider name="Shown" class="LogicalOperatorCounter"/><provider name="Scripted" class="ScriptableOperatorCounter"/>
          <provider name="Shrunk" class="LogicalOperatorCounter"><properties><property name="Module" value="3"/></properties></provider>
          <provider name="NowATimer" class="LogicalOperatorTimer"/></providers>
        """)
        let records = AIMPSkinStore(defaults: scopedDefaults()).skin("Denon")
        records.setCounters(["Shown": 1, "Scripted": 2, "NowATimer": 3, "Gone": 4, "Shrunk": 4])
        let runtime = AIMPSkinRuntime(skin: skin, player: AIMPSkinPlayerSnapshot(), records: records)
        XCTAssertEqual(runtime.state.script.objects.values(\.counter), ["Shown": 1, "Scripted": 2, "Shrunk": 1],
                       "a position past the skin's Module now is wrapped")
        runtime.state.script["Shown"].counter = 0
        runtime.state.script["Scripted"].counter = 5
        XCTAssertEqual(records.counters, ["Shown": 1, "Scripted": 2, "NowATimer": 3, "Gone": 4, "Shrunk": 4],
                       "kept only when asked, not as they move")
        runtime.keepCounters()
        XCTAssertEqual(records.counters, ["Scripted": 5, "Shrunk": 1])
    }
}
