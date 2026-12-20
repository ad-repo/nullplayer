import XCTest
@testable import NullPlayer

/// How AIMP 3 skins write some markup, which AIMP 5.40 reads as it does its own (AyonPlayer Black,
/// Black Glass, ICS, Paline, Anime Gold VI).
final class AIMPSkinAIMP3MarkupTests: XCTestCase {
    /// A control anchored to neither side keeps its distance from the middle as its parent grows:
    /// Elabore's play and EQ keys, 28 px, 13 and 193 px in on a 236-px deck, stay 180 px apart
    /// on a 760-px one, as AIMP 5.40 draws them (#871).
    func testAControlAnchoredToNeitherSideKeepsItsDistanceFromTheMiddle() {
        func x(_ margins: [Int], _ width: CGFloat) -> CGFloat? {
            AIMPPlacement.rect(anchors: [0, 0, 0, 1], margins: margins + [14], size: CGSize(width: 28, height: 28),
                               in: CGRect(x: 0, y: 0, width: width, height: 168))?.minX
        }
        XCTAssertEqual(x([13, 126, 193], 234), 13, "at the size its margins were set for, where they say")
        XCTAssertEqual(x([13, 126, 193], 236), 14, "Elabore's 236-px deck: a pixel in")
        XCTAssertEqual(x([13, 126, 193], 760), 276)
        XCTAssertEqual(x([193, 126, 13], 760), 456)
        XCTAssertEqual(x([0, 126, 0], 118), 45, "no margins: the middle")
    }

    /// A BMP picture stretches by its `TLC` and `TRC` columns whatever its `StretchMode`: AIMP 5.40
    /// keeps aero_style's oval (`texture1`, `StretchMode=0`) its own width as the deck widens, so
    /// its unanchored keys stay on it and its time clear of it.
    func testABitmapStretchesByItsColumnsWhateverItsStretchMode() {
        let ini = INIFile("[texture1]\nStretchMode=0\nTLC=0,0,5,0\nTRC=552,0,553,0\n[Plain]\nStretchMode=0\n"
            + "[Framed]\nStretchMode=0\nMargins=1,2,3,4\nTLC=10,0,15,0\nTRC=20,0,21,0\n[Empty]\nTLC=0,0,0,0\nTRC=0,0,0,0\n")
        let layouts = AIMPSkinAIMP3.bitmapLayouts(ini)
        XCTAssertEqual(layouts["texture1"]?.columns, AIMPSkinImage.StretchColumns((0, 5), (552, 1)))
        XCTAssertNil(layouts["plain"]?.columns)
        // The parse keeps both; the image drops the margins where columns stretch (`AIMPSkinImage`).
        XCTAssertEqual(layouts["framed"]?.margins, AIMPSkinImage.Margins(left: 1, top: 2, right: 3, bottom: 4))
        XCTAssertEqual(layouts["framed"]?.columns, AIMPSkinImage.StretchColumns((10, 5), (20, 1)))
        XCTAssertNil(layouts["empty"]?.columns, "two zero-width columns are none")
    }

    /// A control anchored to neither side is judged parked where its margins put it, not where a
    /// smaller item moves it: in an item narrower than its design size it still shows, while one
    /// whose margins put it left of the item is still parked (#871).
    func testAControlAnchoredToNeitherSideIsParkedOnlyWhereItsMarginsPutIt() {
        func parked(_ margins: [Int], in width: CGFloat) -> Bool {
            AIMPPlacement.isParked(anchors: [0, 0, 0, 1], margins: margins + [14], size: CGSize(width: 28, height: 28),
                                   in: CGSize(width: width, height: 168))
        }
        XCTAssertFalse(parked([13, 126, 193], in: 234), "at its design size")
        XCTAssertFalse(parked([13, 126, 193], in: 40), "in an item too small for its margins")
        XCTAssertFalse(parked([13, 126, 193], in: 0), "in an item not sized yet")
        XCTAssertTrue(parked([-500, 126, 193], in: 760), "margins left of the item")
        XCTAssertTrue(AIMPPlacement.isParked(anchors: [0, 0, 0], margins: [0, 0, 0, 0], size: CGSize(width: 28, height: 28),
                                             in: CGSize(width: 100, height: 100)), "anchors that are not four numbers")
    }

    /// `PlaceInfo`'s `size` in lower case still sizes the control.
    func testAttributeNamesMatchWhateverTheirCase() {
        let place = AIMPNode.element("property", ["name": "PlaceInfo", "anchors": "1,1,0,0", "margins": "252,71,66,96", "size": "31,31"])
        XCTAssertEqual(place["Size"], "31,31")
        XCTAssertEqual(AIMPPlacement.Info(place).size, CGSize(width: 31, height: 31))
        let both = AIMPNode.element("property", ["Size": "10,10", "size": "31,31"])
        XCTAssertEqual(both["Size"], "10,10", "an exact match wins")
    }

    /// A link that names only an action binds the control's Action and State to it.
    func testALinkNamingOnlyAnActionBindsItsActionAndState() {
        let button = AIMPNode.element("control", ["class": "Button", "name": "PlayPauseBtn"], [
            AIMPNode.propertyList([AIMPNode.bindings(AIMPNode.element("link", ["Source": "acPlayerPlayPause"]))]),
        ])
        let bindings = AIMPSkinBindings(button, names: .init())
        XCTAssertEqual(bindings["Action"]?.source, "acPlayerPlayPause")
        XCTAssertEqual(bindings["Action"]?.pin, "Action")
        XCTAssertEqual(bindings["State"]?.pin, "State")

        let provider = AIMPNode.element("control", ["class": "Button"], [
            AIMPNode.propertyList([AIMPNode.bindings(AIMPNode.element("link", ["Source": "MyCounter"]))]),
        ])
        XCTAssertNil(AIMPSkinBindings(provider, names: .init())["Action"], "only actions are expanded")
    }
}
