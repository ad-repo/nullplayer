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

    /// A snapshot's file name is `previewKey` plus `.png`, which must fit in the 255 bytes a file name allows.
    @MainActor
    func testPreviewKeyStaysWithinAFileName() {
        let long = String(repeating: "skin ", count: 80)
        let key = SkinCatalog.LocalSkin(mode: .winampModern, row: NSMenuItem(title: long, action: nil, keyEquivalent: ""),
                                        classicFile: nil).previewKey
        XCTAssertLessThanOrEqual(key.utf8.count + 4, 255)
    }

    func testCatalogRowsIgnoreExtraColumns() throws {
        let json = #"[["classic-aj", "Aj", "Winamp Classic", 368, 169], ["wmp-x", "X", "Windows Media Player"]]"#
        XCTAssertEqual(try SkinCatalog.decodeCatalog(Data(json.utf8)), [
            .init(slug: "classic-aj", name: "Aj", family: "Winamp Classic"),
            .init(slug: "wmp-x", name: "X", family: "Windows Media Player"),
        ])
    }

    /// A slug becomes a file name under SkinPreviews, so anything but lowercase ASCII, digits and hyphens is dropped.
    func testCatalogSkipsRowsWhoseSlugIsNotAFileNameSafeSlug() throws {
        let json = #"[["classic-ok", "Ok", "Winamp Classic"], ["../../victim", "X", "Winamp Classic"], ["Classic-Up", "Y", "Winamp Classic"], ["", "Z", "Winamp Classic"]]"#
        XCTAssertEqual(try SkinCatalog.decodeCatalog(Data(json.utf8)).map(\.slug), ["classic-ok"])
    }

    /// `localhost:8000` parses as a URL with a scheme of `localhost`; only an absolute http(s) URL with a host overrides.
    func testSiteOverrideNeedsAnAbsoluteHTTPURL() {
        XCTAssertEqual(SkinCatalog.resolveSiteURL("http://localhost:8000").absoluteString, "http://localhost:8000")
        XCTAssertEqual(SkinCatalog.resolveSiteURL("https://nullplayer.fyi").absoluteString, "https://nullplayer.fyi")
        for bad in ["nullplayer.fyi", "localhost:8000", "ftp://nullplayer.fyi", "http://", ""] {
            XCTAssertEqual(SkinCatalog.resolveSiteURL(bad).absoluteString, "https://nullplayer.fyi", bad)
        }
        XCTAssertEqual(SkinCatalog.resolveSiteURL(nil).absoluteString, "https://nullplayer.fyi")
    }

    @MainActor
    func testSearchCardsMergeInstalledAndListedSkinsAndFilterByName() {
        let installed = [SkinCatalog.LocalSkin(mode: .wmp, row: NSMenuItem(title: "Base 2.91", action: nil, keyEquivalent: ""), classicFile: nil)]
        let listed = [SkinCatalog.ServerSkin(slug: "wmp-base-2-91", name: "Base 2.91", family: "Windows Media Player"),
                      SkinCatalog.ServerSkin(slug: "wmp-x", name: "X", family: "Windows Media Player")]

        let local = SkinSearchWindowController.localCards(installed, serverSlugs: ["wmp-base-2-91"], matching: "")
        XCTAssertEqual(local.map(\.installed), [true])
        XCTAssertEqual(local.map(\.thumbnail?.lastPathComponent), ["wmp-base-2-91.webp"],
                       "a listed skin can show the site's thumbnail on This Mac")
        XCTAssertEqual(local.map(\.mayDownload), [true])
        let offline = SkinSearchWindowController.localCards(installed, serverSlugs: [], matching: "")
        XCTAssertEqual(offline.map(\.mayDownload), [false], "nothing is downloaded before the catalog has loaded")
        XCTAssertEqual(offline.map(\.thumbnail?.lastPathComponent), ["wmp-base-2-91.webp"],
                       "a thumbnail saved on an earlier launch shows before the catalog has loaded")

        let server = SkinSearchWindowController.serverCards(listed, installed: installed, matching: "")
        XCTAssertEqual(server.map(\.installed), [true, false])
        XCTAssertEqual(SkinSearchWindowController.serverCards(listed, installed: installed, matching: "BASE").map(\.name),
                       ["Base 2.91"])
        XCTAssertEqual(SkinSearchWindowController.serverCards(listed, installed: [], matching: "").map(\.installed),
                       [false, false])
    }

    /// One filter over both lists: Original stands for Original-Metal too, and the site's own family names don't matter.
    @MainActor
    func testFamilyFilterCoversInstalledAndListedSkins() {
        let installed = [(PlayerUIMode.wmp, "A"), (.modern, "B"), (.metal, "C")].map { mode, name in
            SkinCatalog.LocalSkin(mode: mode, row: NSMenuItem(title: name, action: nil, keyEquivalent: ""), classicFile: nil)
        }
        let listed = [SkinCatalog.ServerSkin(slug: "wmp-a", name: "A", family: "Windows Media Player"),
                      SkinCatalog.ServerSkin(slug: "modern-d", name: "D", family: "Winamp Modern")]
        func local(_ family: PlayerUIMode?) -> [String] {
            SkinSearchWindowController.localCards(installed, serverSlugs: [], family: family, matching: "").map(\.name)
        }
        func site(_ family: PlayerUIMode?) -> [String] {
            SkinSearchWindowController.serverCards(listed, installed: [], family: family, matching: "").map(\.name)
        }
        XCTAssertEqual(local(nil), ["A", "B", "C"])
        XCTAssertEqual(local(.wmp), ["A"])
        XCTAssertEqual(local(.modern), ["B", "C"])
        XCTAssertEqual(site(nil), ["A", "D"])
        XCTAssertEqual(site(.winampModern), ["D"])
        XCTAssertEqual(site(.aimp), [])
    }

    /// A skin that draws one colour, or nothing, keeps its icon.
    func testOneColourPictureIsBlank() throws {
        let context = try XCTUnwrap(CGContext(data: nil, width: 200, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        XCTAssertTrue(SkinHeadlessRenderer.isBlank(try XCTUnwrap(context.makeImage())))
        context.setFillColor(CGColor(red: 1, green: 1, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 200, height: 100))
        XCTAssertTrue(SkinHeadlessRenderer.isBlank(try XCTUnwrap(context.makeImage())))
        context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 20, y: 20, width: 60, height: 40))
        XCTAssertFalse(SkinHeadlessRenderer.isBlank(try XCTUnwrap(context.makeImage())))
    }

    /// Classic skins come from the Webamp museum, so the nullplayer.fyi tab leaves them out.
    @MainActor
    func testSiteTabLeavesOutClassicSkins() {
        let listed = [SkinCatalog.ServerSkin(slug: "classic-aj", name: "Aj", family: "Winamp Classic"),
                      SkinCatalog.ServerSkin(slug: "wmp-x", name: "X", family: "Windows Media Player")]
        XCTAssertEqual(SkinSearchWindowController.serverCards(listed, installed: [], matching: "").map(\.name), ["X"])
    }

    /// A museum skin is matched to an installed one by the MD5 of its file, and its picture is the museum's.
    @MainActor
    func testMuseumCardsMatchInstalledSkinsByMD5() {
        let file = URL(fileURLWithPath: "/Skins/Mine.wsz")
        let local = SkinCatalog.LocalSkin(mode: .classic, row: NSMenuItem(title: "Mine", action: nil, keyEquivalent: ""), classicFile: file)
        let a = WebampMuseum.Skin(name: "A", md5: String(repeating: "a", count: 32))
        let b = WebampMuseum.Skin(name: "B", md5: String(repeating: "b", count: 32))
        let cards = SkinSearchWindowController.museumCards([a, b], installedByMD5: [a.md5: file], installed: [local])
        XCTAssertEqual(cards.map(\.installed), [true, false])
        XCTAssertEqual(cards[0].local?.classicFile, file)
        XCTAssertEqual(cards[1].thumbnail?.absoluteString, "https://r2.webampskins.org/screenshots/\(b.md5).png")
        XCTAssertEqual(cards[1].museum, b)
    }
}
