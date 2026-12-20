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
}
