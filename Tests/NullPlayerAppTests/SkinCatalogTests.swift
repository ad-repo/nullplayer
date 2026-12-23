import XCTest
@testable import NullPlayer

final class SkinCatalogTests: XCTestCase {
    /// Slugs as nullplayer.fyi spells them in `_data/skins.json`.
    func testSlugMatchesTheSite() {
        XCTAssertEqual(SkinCatalog.slug(mode: .classic, name: "Christmas 2 by mickey"), "classic-christmas-2-by-mickey")
        XCTAssertEqual(SkinCatalog.slug(mode: .classic, name: "Base 2.91"), "classic-base-2-91")
        XCTAssertEqual(SkinCatalog.slug(mode: .winampModern, name: "cPro Metallica  Death Magnetic"),
                       "modern-cpro-metallica-death-magnetic")
        XCTAssertEqual(SkinCatalog.slug(mode: .sonique, name: "Heavy Metal Cobalt Blue"), "sonique-heavy-metal-cobalt-blue")
        XCTAssertEqual(SkinCatalog.slug(mode: .metal, name: "ArcticMinimal"), "original-arcticminimal")
        XCTAssertEqual(SkinCatalog.slug(mode: .audion, name: "+++iBALL+++"), "audion-iball")
    }

    func testCatalogRowsIgnoreExtraColumns() throws {
        let json = #"[["classic-aj", "Aj", "Winamp Classic", 368, 169], ["wmp-x", "X", "Windows Media Player"]]"#
        XCTAssertEqual(try SkinCatalog.decodeCatalog(Data(json.utf8)), [
            .init(slug: "classic-aj", name: "Aj", family: "Winamp Classic"),
            .init(slug: "wmp-x", name: "X", family: "Windows Media Player"),
        ])
    }
}
