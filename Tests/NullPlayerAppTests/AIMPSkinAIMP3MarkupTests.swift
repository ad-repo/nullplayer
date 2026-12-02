import XCTest
@testable import NullPlayer

/// How AIMP 3 skins write some markup, which AIMP 5.40 reads as it does its own (AyonPlayer Black,
/// Black Glass, ICS, Paline, Anime Gold VI).
final class AIMPSkinAIMP3MarkupTests: XCTestCase {
    /// `PlaceInfo`'s `size` in lower case still sizes the control.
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
