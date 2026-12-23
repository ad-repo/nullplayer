import XCTest
@testable import NullPlayer

/// A form with no picture and no `SizeMinimal` opens at its first bar (`AIMPSkinPolicy.isBar`):
/// AimpModern's Mini Player, a tabbed group of 596x25 and 401x25 bars, opened at the unskinned
/// 360x96 with its art stretched down it (ad-repo/nullplayer#1157).
final class AIMPSkinBarSizeTests: XCTestCase {
    /// AimpModern's `TrayControl` shape: a `laClient` tabbed group of `laClient` pages, each a bar
    /// texture `page` big.
    private func skin(page: (Int, Int)) throws -> AIMPSkin {
        let deck = """
        <layout><items><item name="Deck"><properties><property name="Size" value="100,40"/>
          <property name="Color" value="-1"/></properties></item></items></layout>
        """
        let mini = """
        <layout><items><item class="LayoutTabbedGroup" name="Group"><properties><property name="Alignment" value="laClient"/></properties><items>
          <item class="LayoutContainer" name="Wide"><properties><property name="AllowResizeByHeight" value="False"/>
            <property name="Alignment" value="laClient"/><property name="Texture" value="Wide"/></properties></item>
          <item class="LayoutContainer" name="Narrow"><properties><property name="AllowResizeByHeight" value="False"/>
            <property name="Alignment" value="laClient"/><property name="Texture" value="Narrow"/></properties></item>
        </items></item></items></layout>
        """
        let schema = #"<schema><forms><form name="AIMPMainForm"/><form name="TrayControl"/></forms></schema>"#
        return try AIMPTestProject.skin([("AIMPMainForm.xml", Data(deck.utf8)), ("Schema.xml", Data(schema.utf8)),
                                         ("TrayControl.xml", Data(mini.utf8)),
                                         ("Wide.img", AIMPTestProject.picture(page.0, page.1)),
                                         ("Narrow.img", AIMPTestProject.picture(401, page.1))])
    }

    func testAFormOfBarsOpensAtItsStartPagesBar() throws {
        XCTAssertEqual(try skin(page: (596, 25)).naturalSize(form: AIMPFormRole.miniPlayerForm), CGSize(width: 596, height: 25))
    }

    /// A 1-px strip is a tile, not a bar: the form still has no size of its own.
    func testAOnePixelStripIsNoBar() throws {
        XCTAssertNil(try skin(page: (596, 1)).naturalSize(form: AIMPFormRole.miniPlayerForm))
    }
}
