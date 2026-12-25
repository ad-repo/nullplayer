import XCTest
@testable import NullPlayerCore

final class PlexModelsTests: XCTestCase {
    func testSmartPlaylistDecodingPreservesContentAndLibrarySectionID() throws {
        let json = """
        {
          "MediaContainer": {
            "size": 1,
            "Metadata": [
              {
                "ratingKey": "42",
                "key": "/playlists/42/items",
                "type": "playlist",
                "title": "Smart Mix",
                "playlistType": "audio",
                "smart": true,
                "content": "/library/sections/15/all?type=10&sort=random",
                "leafCount": 12
              }
            ]
          }
        }
        """

        let response = try JSONDecoder().decode(PlexResponse<PlexMetadataResponse>.self, from: Data(json.utf8))
        let playlist = try XCTUnwrap(response.mediaContainer.metadata?.first?.toPlaylist())

        XCTAssertTrue(playlist.smart)
        XCTAssertEqual(playlist.content, "/library/sections/15/all?type=10&sort=random")
        XCTAssertEqual(playlist.librarySectionID, "15")
    }

    private func playlist(content: String?) -> PlexPlaylist {
        PlexPlaylist(
            id: "42",
            key: "/playlists/42/items",
            title: "Mix",
            summary: nil,
            playlistType: "audio",
            smart: content != nil,
            content: content,
            thumb: nil,
            composite: nil,
            duration: nil,
            leafCount: 0,
            addedAt: nil,
            updatedAt: nil
        )
    }

    func testLibrarySectionIDReturnsNilWhenContentHasNoSectionPath() {
        XCTAssertNil(playlist(content: nil).librarySectionID)
        XCTAssertNil(playlist(content: "library://x/directory/%2Fplaylists%2F7").librarySectionID)
        XCTAssertNil(playlist(content: "/library/sections/").librarySectionID)
    }

    /// A smart playlist's content as a server gives it: a URI, the section's path escaped in it.
    func testLibrarySectionIDReadsAnEscapedPath() {
        XCTAssertEqual(playlist(content: "library://x/directory/%2Flibrary%2Fsections%2F15%2Fall%3Ftype%3D10").librarySectionID, "15")
        XCTAssertEqual(playlist(content: "library://x/directory/%2Flibrary%2Fsections%2F15%3Ftype%3D10").librarySectionID, "15")
    }
}
