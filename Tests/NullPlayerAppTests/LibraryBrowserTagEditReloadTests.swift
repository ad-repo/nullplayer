import XCTest
@testable import NullPlayer

/// Saving a tag edit reloads the local rows; the folders, artists and albums the user had open stay open.
@MainActor
final class LibraryBrowserTagEditReloadTests: XCTestCase {
    func testATagEditKeepsOpenRowsOpen() {
        let model = LibraryBrowserModel(keyPrefix: "TagEditReloadTests")
        model.currentSource = .local
        let open: Set<LibraryBrowserModel.ExpansionKey> = [
            .init(kind: .localFolder, id: "/Music/Singles"), .init(kind: .localArtist, id: "Artist"),
        ]
        model.expanded = open

        model.reloadLocalBrowserAfterMetadataEdit()

        XCTAssertEqual(model.expanded, open)
    }
}
