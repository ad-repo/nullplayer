import XCTest
@testable import NullPlayer

final class WebampMuseumTests: XCTestCase {
    private let md5 = "c076f3c8e4ac98d2969bd68c36bd66c1"

    /// The museum's reply: `.zip`/`.wsz` come off the name, and a row without a well-formed MD5 is
    /// dropped, since the MD5 becomes a file name and the URLs.
    func testSearchReplyDropsBadMD5sAndStripsSkinExtensions() throws {
        let json = """
        {"data":{"search_classic_skins":[
          {"filename":"kakarin_christmas.zip","md5":"\(md5)"},
          {"filename":"Merry Christmas.WSZ","md5":"9554cb37ed7484dee8a5294e1da631e0"},
          {"filename":"other.bmp","md5":"0123456789abcdef0123456789abcdef"},
          {"filename":"evil.wsz","md5":"../../../etc/passwd"},
          {"filename":"upper.wsz","md5":"C076F3C8E4AC98D2969BD68C36BD66C1"},
          {"filename":null,"md5":null}
        ]}}
        """
        XCTAssertEqual(try WebampMuseum.decodeSearch(Data(json.utf8)), [
            .init(name: "kakarin_christmas", md5: md5),
            .init(name: "Merry Christmas", md5: "9554cb37ed7484dee8a5294e1da631e0"),
            .init(name: "other.bmp", md5: "0123456789abcdef0123456789abcdef"),
        ])
    }

    func testPictureAndDownloadAreBuiltFromTheMD5() {
        let skin = WebampMuseum.Skin(name: "X", md5: md5)
        XCTAssertEqual(skin.screenshotURL.absoluteString, "https://r2.webampskins.org/screenshots/\(md5).png")
        XCTAssertEqual(skin.downloadURL.absoluteString, "https://r2.webampskins.org/skins/\(md5).wsz")
    }

    /// Importing replaces a file of the same name, so a different skin with that name gets the MD5's start.
    func testInstallNameAvoidsReplacingADifferentSkin() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let data = Data("skin bytes".utf8)
        let skin = WebampMuseum.Skin(name: "Base/2:91", md5: WebampMuseum.md5(of: data))

        XCTAssertEqual(WebampMuseum.installFileName(for: skin, in: folder), "Base-2-91.wsz")
        try data.write(to: folder.appendingPathComponent("Base-2-91.wsz"))
        XCTAssertEqual(WebampMuseum.installFileName(for: skin, in: folder), "Base-2-91.wsz", "the same skin again")
        try Data("another skin".utf8).write(to: folder.appendingPathComponent("Base-2-91.wsz"))
        XCTAssertEqual(WebampMuseum.installFileName(for: skin, in: folder), "Base-2-91 (\(skin.md5.prefix(6))).wsz")
        XCTAssertEqual(WebampMuseum.installFileName(for: .init(name: "..", md5: md5), in: folder), "\(md5).wsz")
    }

    func testMD5MatchesKnownDigestAndCacheSeesChanges() throws {
        XCTAssertEqual(WebampMuseum.md5(of: Data("abc".utf8)), "900150983cd24fb0d6963f7d28e17f72")
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).wsz")
        defer { try? FileManager.default.removeItem(at: file) }
        try Data("abc".utf8).write(to: file)
        XCTAssertEqual(WebampMuseum.md5s(of: [file])[file], "900150983cd24fb0d6963f7d28e17f72")
        try Data("abcd".utf8).write(to: file)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(60)], ofItemAtPath: file.path)
        XCTAssertEqual(WebampMuseum.md5s(of: [file])[file], WebampMuseum.md5(of: Data("abcd".utf8)))
    }
}
