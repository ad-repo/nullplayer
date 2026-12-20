import CoreText
import XCTest
@testable import NullPlayer

/// A Windows face the Mac lacks is drawn in the nearest Mac face at the Windows face's size:
/// SocueLyricSkin's elapsed time, Microsoft YaHei (named 微软雅黑) at `Height` 17 in a 35-px box,
/// read "00..." in the system font.
final class AIMPSkinFontStandInTests: XCTestCase {
    func testMicrosoftYaHeiIsHeitiAtYaHeisSize() throws {
        // Installed, YaHei is drawn in itself (the installed face is preferred): the stand-in is for a Mac without it.
        let installed = CTFontCopyFamilyName(CTFontCreateWithName("Microsoft YaHei" as CFString, 10, nil)) as String
        try XCTSkipIf(installed == "Microsoft YaHei", "Microsoft YaHei is installed: its own face is drawn")
        for name in ["微软雅黑", "Microsoft YaHei"] {
            let font = AIMPSkinFont(name: name, height: 17, bold: false, color: 0xFFFF_FFFF).ctFont(on: nil)
            XCTAssertEqual(CTFontCopyFamilyName(font) as String, "Heiti SC", name)
            XCTAssertEqual(CTFontGetSize(font), 13, name)
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: "00:05 ", attributes: [.init(kCTFontAttributeName as String): font]))
            let ink = CTLineGetTypographicBounds(line, nil, nil, nil) - CTLineGetTrailingWhitespaceWidth(line)
            XCTAssertLessThanOrEqual(ink, 35, "the elapsed time fits SocueLyricSkin's box")
        }
    }

    /// Calibri is Seravek at Calibri's line: aero_style's catalogue screenshot sets its 15-px title line
    /// at a 12-px em and its 13-px lines at 11 (ad-repo/nullplayer#1051).
    func testCalibriIsSeravekAtCalibrisSize() throws {
        let installed = CTFontCopyFamilyName(CTFontCreateWithName("Calibri" as CFString, 10, nil)) as String
        try XCTSkipIf(installed == "Calibri", "Calibri is installed: its own face is drawn")
        for (height, em) in [(15, 12), (13, 11)] {
            let font = AIMPSkinFont(name: "Calibri", height: height, bold: false, color: 0xFFFF_FFFF).ctFont(on: nil)
            XCTAssertEqual(CTFontCopyFamilyName(font) as String, "Seravek")
            XCTAssertEqual(CTFontGetSize(font), CGFloat(em), "height \(height)")
        }
    }

    /// Lucida Console, a named Windows monospace face, is Andale Mono at its own 1.0 line, and bold
    /// is drawn emboldened (CMD's playing row, ad-repo/nullplayer#1054); a name nothing answers keeps
    /// the proportional system face, as GDI never hands back a fixed-pitch one (`.wal`'s B131).
    func testLucidaConsoleIsAMonospaceFaceAndAnUnknownNameIsNot() throws {
        let installed = CTFontCopyFamilyName(CTFontCreateWithName("Lucida Console" as CFString, 10, nil)) as String
        try XCTSkipIf(installed == "Lucida Console", "Lucida Console is installed: its own face is drawn")
        let console = AIMPSkinFont(name: "Lucida Console", height: 13, bold: false, color: 0xFFFF_FFFF).ctFont(on: nil)
        XCTAssertEqual(CTFontCopyFamilyName(console) as String, "Andale Mono")
        XCTAssertEqual(CTFontGetSize(console), 13)
        XCTAssertTrue(CTFontGetSymbolicTraits(console).contains(.traitMonoSpace))
        let bold = AIMPSkinFont(name: "Lucida Console", height: 13, bold: true, color: 0xFFFF_FFFF).drawn(on: nil)
        XCTAssertTrue(bold.standIn)
        XCTAssertTrue(AIMPSkinText.emboldens(bold.font, shelf: nil, standIn: bold.standIn), "Andale Mono has no bold: emboldened as Windows does")
        let unknown = AIMPSkinFont(name: "No Such Face", height: 13, bold: false, color: 0xFFFF_FFFF).drawn(on: nil)
        XCTAssertFalse(unknown.standIn)
        XCTAssertFalse(CTFontGetSymbolicTraits(unknown.font).contains(.traitMonoSpace))
        XCTAssertFalse(AIMPSkinText.emboldens(unknown.font, shelf: nil, standIn: unknown.standIn), "the system face has a bold of its own")
    }

    /// Only a name a stand-in answers is a stand-in: a skin naming Andale Mono itself gets no
    /// emboldening for being that face's family.
    func testANamedFaceIsNotAStandInByItsFamily() {
        XCTAssertFalse(AIMPSkinFont(name: "Andale Mono", height: 13, bold: true, color: 0).drawn(on: nil).standIn)
    }

    /// A height draws as small as it asks: 7themes' 1-px `ButtonMenu` caption over its logo, which
    /// AIMP 5.40 leaves unseen (ad-repo/nullplayer#1043), is not raised to a readable size; 0 is 8.
    func testAFontAsSmallAsItAsks() {
        XCTAssertEqual(CTFontGetSize(AIMPSkinFont(name: "Tahoma", height: 1, bold: false, color: 0).ctFont(on: nil)), 1)
        XCTAssertEqual(CTFontGetSize(AIMPSkinFont(name: "Tahoma", height: 0, bold: false, color: 0).ctFont(on: nil)), 8)
        XCTAssertEqual(CTFontGetSize(AIMPSkinFont(name: "Tahoma", height: -5, bold: false, color: 0).ctFont(on: nil)), 1, "a negative height draws as 1")
    }
}
