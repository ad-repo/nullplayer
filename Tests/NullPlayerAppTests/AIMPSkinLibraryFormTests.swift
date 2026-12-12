import XCTest
@testable import NullPlayer

/// An AIMP skin's library form never opens a window of its own: NullPlayer's library window serves
/// (the skin's frame often carries file and transport keys). Docked in the deck, it stays the skin's.
final class AIMPSkinLibraryFormTests: XCTestCase {
    private static func skin(site: String?) throws -> AIMPSkin {
        let siteItem = site.map { #"<item class="LayoutDockSite" name="LibrarySite"><properties><property name="ControlName" value="MusicLibraryFrame"/>\#($0)</properties></item>"# } ?? ""
        let main = #"<layout><items><item name="Deck"><properties><property name="Size" value="100,40"/></properties></item>\#(siteItem)</items></layout>"#
        let library = #"<layout><items><item name="Lists"/><item name="Deck"><properties><property name="Size" value="100,80"/></properties></item></items><controls><control class="Button" name="Open"/><control name="Table" link="MLTable"/></controls></layout>"#
        let schema = #"<schema><forms><form name="MusicLibraryFrame" master="AIMPMainForm"/></forms></schema>"#
        return try AIMPSkinLoader.load(data: AIMPTestProject.data([("AIMPMainForm.xml", main), ("Schema.xml", schema), ("MusicLibraryFrame.xml", library)]))
    }

    func testStandaloneLibraryFormOpensNoWindow() throws {
        let skin = try Self.skin(site: nil)
        XCTAssertTrue(skin.companions(.library).isEmpty)
        guard case .none = AIMPSkinSurfaceSource(.library, of: skin) else { return XCTFail("NullPlayer's library window serves") }
    }

    func testStandaloneLibraryFormIsInertAndDoesNotShadowTheMainForm() throws {
        let skin = try Self.skin(site: nil)
        XCTAssertTrue(skin.index.elsewhere.contains("MusicLibraryFrame"))
        XCTAssertTrue(skin.index.elsewhere.contains("Open"))
        XCTAssertFalse(skin.index.elsewhere.contains("Deck"), "the main form's name is not shadowed by the unopened form")
    }

    func testDockedLibraryFormStaysInTheDeck() throws {
        let skin = try Self.skin(site: "")
        XCTAssertEqual(skin.companions(.library).map(\.opensWindow), [false])
        XCTAssertEqual(AIMPSkinSurfaceSource(.library, of: skin).forms.map(\.name), ["MusicLibraryFrame"])
    }

    func testLibrarySiteStartingUndockedLeavesNullPlayersWindow() throws {
        let skin = try Self.skin(site: #"<property name="InitialDocked" value="False"/>"#)
        guard case .none = AIMPSkinSurfaceSource(.library, of: skin) else { return XCTFail("NullPlayer's library window serves") }
    }
}
