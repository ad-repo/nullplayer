import XCTest
@testable import NullPlayer

/// AIMP 5's own conversion of an older skin, the copy it writes into its profile folder, is refused
/// with its own finding, naming the original as the file to import (backlog row 124): its main form is
/// an `<item class="Item">`, which no published skin's is.
final class AIMPSkinConversionTests: XCTestCase {
    func testAIMPsConvertedCopyIsRefusedWithItsOwnFinding() throws {
        let converted = #"<item class="Item"><items><item class="DockSite"/></items></item>"#
        XCTAssertThrowsError(try AIMPTestProject.skin([("AIMPMainForm.xml", Data(converted.utf8))])) {
            XCTAssertEqual(($0 as? AIMPSkinFinding)?.code, .aimpConversion)
            XCTAssertTrue(($0 as? AIMPSkinFinding)?.message.contains("Import the original skin file") == true)
        }
    }

    func testAPublishedSkinsLayoutStillLoads() throws {
        let published = #"<layout><items><item class="LayoutContainer" name="Main"/></items></layout>"#
        XCTAssertNoThrow(try AIMPTestProject.skin([("AIMPMainForm.xml", Data(published.utf8))]))
    }
}
