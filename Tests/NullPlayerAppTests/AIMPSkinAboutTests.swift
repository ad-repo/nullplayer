import XCTest
@testable import NullPlayer

/// The skin's credits behind "About This Skin…": offered only where the skin credits someone.
final class AIMPSkinAboutTests: XCTestCase {
    func testASkinThatCreditsNoOneOffersNoAbout() {
        XCTAssertNil(AIMPSkinAbout(name: "Bare", author: " ", about: "\r\n", preview: nil))
    }

    func testCreditsReadAuthorThenDescription() throws {
        let both = try XCTUnwrap(AIMPSkinAbout(name: " Soot ", author: "Jane ", about: "A dark skin.\r\n", preview: nil))
        XCTAssertEqual(both.name, "Soot")
        XCTAssertEqual(both.text, "by Jane\n\nA dark skin.")
        XCTAssertEqual(AIMPSkinAbout(name: "", author: "Jane", about: "", preview: nil)?.text, "by Jane")
        XCTAssertEqual(AIMPSkinAbout(name: "", author: "", about: "Only words.", preview: nil)?.text, "Only words.")
    }
}
