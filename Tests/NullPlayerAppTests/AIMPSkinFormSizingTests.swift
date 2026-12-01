import XCTest
@testable import NullPlayer

/// Which of a deck's own windows the user sizes, and how far, decided per form from what the skin
/// declares (`AIMPSkinIndex.sizing(main:companions:forms:schema:)`).
final class AIMPSkinFormSizingTests: XCTestCase {
    /// A skin whose every form carries a 4-px band (as Gilly's schema does), and a companion `name`
    /// whose root item has `root` properties.
    private func skin(_ name: String, root: String, content: String = "") throws -> AIMPSkin {
        let main = """
        <layout><items><item name="Deck"><properties><property name="Size" value="100,40"/>
          <property name="Color" value="-1"/></properties></item></items></layout>
        """
        let form = """
        <layout><items><item name="Root"><properties><property name="Size" value="100,50"/>
          <property name="Color" value="-1"/>\(root)</properties>\(content)</item></items></layout>
        """
        let band = #"<property name="SizingHitTestAreaWidth" value="4"/>"#
        let schema = """
        <schema><forms><form name="AIMPMainForm"><properties>\(band)</properties></form>
          <form name="\(name)" master="AIMPMainForm"><properties>\(band)<property name="InitialVisible" value="False"/></properties></form>
        </forms></schema>
        """
        return try AIMPSkinLoader.load(data: AIMPTestProject.data([("AIMPMainForm.xml", main), ("Schema.xml", schema), ("\(name).xml", form)]))
    }

    private func loaded(_ skin: AIMPSkin, _ form: String) -> AIMPSkinSizing {
        var sizing = AIMPSkinSizing()
        sizing.load(skin, form: form)
        return sizing
    }

    /// Gilly Matt&Glossy's `VIS`: a band and `SizeMaximal=600,500` on its root item. AIMP 5.40 sizes
    /// it both ways and stops its width at 600.
    func testAVisualizationWithAMaximumSizesUpToIt() throws {
        let skin = try skin("VIS", root: #"<property name="SizeMaximal" value="600,500"/>"#)
        XCTAssertEqual(skin.index.sizing["VIS"]?.maximum, CGSize(width: 600, height: 500))
        var sizing = loaded(skin, "VIS")
        XCTAssertNotNil(sizing.edge, "it shows a resize band")
        XCTAssertEqual(sizing.canvas, sizing.minimum, "it opens at its natural size")
        XCTAssertEqual(sizing.maximum, CGSize(width: 600, height: 500))
        XCTAssertEqual(sizing.clamped(CGSize(width: 900, height: 900)), CGSize(width: 600, height: 500), "the skin's maximum, not four times")
        sizing.drag = (NSPoint(x: 0, y: 0), sizing.canvas, true, true)
        XCTAssertEqual(sizing.dragged(to: NSPoint(x: 2000, y: -2000), scale: 1), CGSize(width: 600, height: 500))
        let natural = sizing.minimum
        XCTAssertEqual(sizing.dragged(to: NSPoint(x: 150, y: -100), scale: 1), CGSize(width: natural.width + 150, height: natural.height + 100))
    }

    /// A maximum of 0 on a side leaves that side to the usual four times the natural size.
    func testAZeroSideOfTheMaximumIsUnbounded() throws {
        let sizing = loaded(try skin("VIS", root: #"<property name="SizeMaximal" value="600,0"/>"#), "VIS")
        XCTAssertEqual(sizing.maximum, CGSize(width: 600, height: sizing.minimum.height * 4))
    }

    /// A photo-real deck's speaker: the schema's default band, no maximum: it keeps its size.
    func testASpeakerWithOnlyTheBandStaysFixed() throws {
        let skin = try skin("Speaker", root: "")
        XCTAssertNil(skin.index.sizing["Speaker"])
        let sizing = loaded(skin, "Speaker")
        XCTAssertNil(sizing.edge)
        XCTAssertNil(sizing.edges(at: NSPoint(x: sizing.canvas.width - 1, y: sizing.canvas.height - 1), in: NSRect(origin: .zero, size: sizing.canvas), scale: 1))
    }

    /// A maximum but both sides locked: fixed, as AIMP keeps Glass Elegant.
    func testAFormLockingBothSidesStaysFixed() throws {
        let locks = #"<property name="SizeMaximal" value="600,500"/><property name="AllowResizeByWidth" value="False"/>"#
            + #"<property name="AllowResizeByHeight" value="False"/>"#
        XCTAssertNil(try skin("VIS", root: locks).index.sizing["VIS"])
    }

    /// One side locked: the other sizes, the locked one keeps its natural size and has no band.
    func testAFormLockingOneSideSizesTheOther() throws {
        let locks = #"<property name="SizeMaximal" value="600,500"/><property name="AllowResizeByHeight" value="False"/>"#
        var sizing = loaded(try skin("VIS", root: locks), "VIS")
        XCTAssertEqual(sizing.maximum, CGSize(width: 600, height: sizing.minimum.height))
        let bounds = NSRect(origin: .zero, size: sizing.canvas)
        XCTAssertNil(sizing.edges(at: NSPoint(x: 50, y: bounds.maxY - 1), in: bounds, scale: 1), "no band along the locked side")
        XCTAssertEqual(sizing.edges(at: NSPoint(x: bounds.maxX - 1, y: 20), in: bounds, scale: 1)?.right, true)
        sizing.drag = (NSPoint(x: 0, y: 0), sizing.canvas, true, true)
        XCTAssertEqual(sizing.dragged(to: NSPoint(x: 100, y: -100), scale: 1), CGSize(width: bounds.width + 100, height: bounds.height))
    }

    /// A playlist form sizes from its band as before, capped at four times its natural size.
    func testAPlaylistFormStaysSizable() throws {
        let list = #"<controls><control class="Playlist" name="List"><properties><property name="Items" link="Playlist"/></properties></control></controls>"#
        let skin = try skin("PlaylistFrame", root: "", content: list)
        XCTAssertEqual(skin.companions.first?.role, .playlist)
        let sizing = loaded(skin, "PlaylistFrame")
        XCTAssertNotNil(sizing.edge)
        XCTAssertNil(skin.index.sizing["PlaylistFrame"]?.maximum)
        XCTAssertEqual(sizing.maximum, CGSize(width: sizing.minimum.width * 4, height: sizing.minimum.height * 4))
    }
}
