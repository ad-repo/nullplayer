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
        runtime.keepCounters()
        XCTAssertEqual(records.counters, ["Scripted": 5, "Shrunk": 1, "Zeroed": 0])
    }
}
