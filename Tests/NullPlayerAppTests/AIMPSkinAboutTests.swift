import XCTest
@testable import NullPlayer

/// The skin's credits behind "About This Skin…": offered only where the skin credits someone.
final class AIMPSkinAboutTests: XCTestCase {
    @MainActor func testASkinThatCreditsNoOneOffersNoAbout() throws {
        let archive = try AIMPSkinArchive.read(AIMPSkinACSPTests.package(version: 2, name: "Bare", author: " ",
                                                                         entries: [("main.ini", AIMPSkinACSPTests.ini(""))]))
        XCTAssertNil(AIMPSkinAbout.menuItem(for: archive))
    }

    @MainActor func testAnAuthorOrADescriptionOffersAbout() throws {
        let archive = try AIMPSkinArchive.read(AIMPSkinACSPTests.package(version: 2, name: "Soot", author: "Jane ",
                                                                         entries: [("main.ini", AIMPSkinACSPTests.ini(""))]))
        XCTAssertEqual(archive.name, "Soot")
        XCTAssertEqual(archive.author, "Jane")
        XCTAssertNotNil(AIMPSkinAbout.menuItem(for: archive))
    }
}
