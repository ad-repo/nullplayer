import Foundation
import XCTest
@testable import NullPlayer

/// A skin's `.lng` captions: which language is read, and how its files and strings read.
final class AIMPSkinLanguageTests: XCTestCase {
    // MARK: - Languages

    func testPreferredLanguagesMapToAIMPFileNames() {
        XCTAssertEqual(AIMPSkinLanguage.fileNames(for: "ru-RU"), ["russian"])
        XCTAssertEqual(AIMPSkinLanguage.fileNames(for: "pt-BR"), ["brazilian", "portuguese"])
        XCTAssertEqual(AIMPSkinLanguage.fileNames(for: "es-AR").first, "espanol-ar")
        XCTAssertEqual(AIMPSkinLanguage.fileNames(for: "es").first, "espanol-es")
        XCTAssertEqual(AIMPSkinLanguage.fileNames(for: "zh-Hans-CN"), ["simplified_chinese"])
        XCTAssertEqual(AIMPSkinLanguage.fileNames(for: "zh-Hant-HK").first, "hongkongese")
        XCTAssertEqual(AIMPSkinLanguage.fileNames(for: "zh-Hant-TW").first, "traditional_chinese")
        XCTAssertEqual(AIMPSkinLanguage.fileNames(for: "uk"), ["ukrainian", "ukranian"], "a misspelling skins ship")
        XCTAssertEqual(AIMPSkinLanguage.fileNames(for: "xx"), [])
    }

    /// The first preferred language the skin has wins; none, and English alone is read.
    func testTheFirstPreferredLanguageTheSkinHasWins() {
        let skin: Set<String> = ["english", "russian", "polish"]
        XCTAssertEqual(AIMPSkinLanguage.choose(available: skin, preferred: ["de-DE", "pl-PL", "ru"]), "polish")
        XCTAssertEqual(AIMPSkinLanguage.choose(available: skin, preferred: ["en-US", "ru"]), "english")
        XCTAssertNil(AIMPSkinLanguage.choose(available: skin, preferred: ["fr-FR"]))
    }

    func testPlayerStringsReadAsWords() {
        XCTAssertEqual(AIMPSkinLanguage.playerString(#"Actions\QuickSearch"#), "Quick search")
        XCTAssertEqual(AIMPSkinLanguage.playerString(#"AIMP\acPlayerRepeat"#), "Player repeat")
        XCTAssertEqual(AIMPSkinLanguage.playerString(#"AIMPML\Duration"#), "Duration")
        // A numbered key reads as nothing, not its number; Soot's off and on labels are known.
        XCTAssertNil(AIMPSkinLanguage.playerString(#"AIMP\N40"#))
        XCTAssertNil(AIMPSkinLanguage.playerString(#"MSG\3"#))
        XCTAssertEqual(AIMPSkinLanguage.playerString(#"MSG\17"#), "Off|On")
        XCTAssertNil(AIMPSkinLanguage.playerString("10"), "the skin's own strings are numbered")
    }

    func testLngFilesReadAsAIMPWritesThem() throws {
        let text = "[SkinCustoms]\r\n1=МЕНЮ\r\n2=Плейлист=x\r\n"
        let data = try XCTUnwrap(text.data(using: .utf16LittleEndian).map { Data([0xFF, 0xFE]) + $0 })
        XCTAssertEqual(try AIMPSkinLanguage.strings(data), ["1": "МЕНЮ", "2": "Плейлист=x"])
    }

    /// One rule for every `@Lng:key;`, wherever it stands: the skin's string, else AIMP's own; a key
    /// neither has reads as nothing.
    func testLanguageStringsExpandOneWay() {
        let strings = ["10": "Main", "36": "Playlist"]
        XCTAssertEqual(AIMPSkinLanguage.expanded("@Lng:10;", strings: strings), "Main")
        XCTAssertEqual(AIMPSkinLanguage.expanded("Akai GX-635D - @Lng:10;", strings: strings), "Akai GX-635D - Main")
        XCTAssertEqual(AIMPSkinLanguage.expanded("@Lng:10; - @Lng:36;", strings: strings), "Main - Playlist")
        XCTAssertEqual(AIMPSkinLanguage.expanded(#"@Lng:Actions\QuickSearch;"#, strings: strings), "Quick search")
        XCTAssertEqual(AIMPSkinLanguage.expanded("@Lng:99;", strings: strings), "", "no raw key on screen")
        XCTAssertEqual(AIMPSkinLanguage.expanded("x @Lng:99; @Lng:10;", strings: strings), "x  Main")
    }

    /// A `.lng` that does not read is a finding of the load, not silently no strings.
    func testAnUnreadableLanguageFileIsAFinding() throws {
        let skin = try AIMPTestProject.skin([("AIMPMainForm.xml", Data(#"<form name="AIMPMainForm"/>"#.utf8)),
                                     ("English.lng", Data([0xFF, 0xFE, 0x00, 0xD8]))], languages: ["en"])
        XCTAssertEqual(skin.strings, [:])
        XCTAssertTrue(skin.findings.contains { $0.code == .entryUnreadable && $0.message.contains("English.lng") })
    }
}
