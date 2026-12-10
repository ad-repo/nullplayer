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
}
