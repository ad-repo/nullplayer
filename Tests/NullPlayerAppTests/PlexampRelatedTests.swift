import XCTest
@testable import NullPlayer

/// What the Related tab finds (`PlexampSkinRelated`), and how a skin's repeats and expressions read it.
@MainActor
final class PlexampRelatedTests: XCTestCase {
    private typealias Item = PlexampSkinLibrary.Item

    private func song(_ title: String, by artist: String = "A", album: String = "") -> Item {
        .song(Track(url: URL(fileURLWithPath: "/\(title).mp3"), title: title, artist: artist, album: album, duration: 61), year: nil)
    }
    private func track(_ title: String) -> Track { Track(url: URL(fileURLWithPath: "/\(title).mp3"), title: title, artist: "A", album: "One") }

    /// Follows a song, waits for what is found, and gives the frame it makes.
    private func content(_ related: PlexampSkinRelated, _ now: Track) async -> PlexampSkinContent {
        related.follow(now, onChange: nil)
        await related.lookup?.value
        var content = PlexampSkinContent()
        related.show(&content) { _ in nil }
        return content
    }

    private func found() -> PlexampSkinRelated.Found {
        .init(similar: [(song("Near", album: "One"), 93), (song("Far", by: "B"), 71)],
              rows: [[song("Hit"), song("Second")], [], [song("Theirs", by: "B")]])
    }

    func testASkinReadsTheListsTheirRowsAndTheirLengths() async throws {
        let related = PlexampSkinRelated { _ in self.found() }
        related.isRead = true
        func list(_ of: String, _ extra: [String: Any] = [:]) -> [String: Any] {
            ["type": "repeat", "of": of, "item": ["type": "text", "text": "{item.title}|{item.similarity}|{item.sameArtist}|{item.sameAlbum}|{item.duration}"]].merging(extra) { $1 }
        }
        let skin = try PlexampSkin(package: PlexampSkinPackage(url: URL(fileURLWithPath: "/s.json"), name: "s", json: ["name": "s", "scale": ["fit": [600, 600]], "root": ["type": "box", "children": [
            list("similarTracks"), list("relatedTracks"), list("relatedTracks", ["group": 0]), list("relatedTracks", ["group": 1]), list("relatedTracks", ["group": 7]), list("discoverTracks"),
        ]]]))
        XCTAssertTrue(skin.readsRecommendations)
        let stage = PlexampSkinStage(skin: skin, shaders: nil)
        stage.content = await content(related, track("Now"))
        XCTAssertNotNil(stage.frame(window: CGSize(width: 600, height: 600), pixelRatio: 1))
        let root = try XCTUnwrap(stage.lastScene).root
        var texts: [String] = []
        func walk(_ n: PlexampSceneNode) {
            if let entry = n.entry, n.type == "text" {
                texts.append(["title", "similarity", "sameArtist", "sameAlbum", "duration"].map { PlexampBuiltins.member(entry, $0).text }.joined(separator: "|"))
            }
            n.children.forEach(walk)
        }
        walk(root)
        XCTAssertEqual(texts, ["Near|93|1|1|1:01", "Far|71|0|0|1:01", "Hit|-1|1|0|1:01", "Theirs|-1|0|0|1:01",
                               "Hit|-1|1|0|1:01", "Second|-1|1|0|1:01", "Theirs|-1|0|0|1:01"])
        XCTAssertTrue(skin.holds("=relatedTracks.length == 2 && relatedTracks.0.length == 2 && relatedTracks.1.length == 1 && relatedTracks.7.length == 0 && similarTracks.length == 2 && discoverTracks.length == 0"))
    }

    /// A song queued from a list says so from then on, in every list and after the next song's are found.
    func testAnAddedSongSaysSoFromThenOn() async {
        let related = PlexampSkinRelated { _ in self.found() }
        related.isRead = true
        let name = PlexampNode.recommendation("similarTracks")
        let first = await content(related, track("Now"))
        XCTAssertEqual(first.lists[name]?.entries.map(\.added), [false, false])
        related.noteAdded(song("Near").id)
        let next = await content(related, track("Next"))
        XCTAssertEqual(next.lists[name]?.entries.map(\.added), [true, false])
    }

    /// Asked once a song, and not at all for a skin that reads none; a press on an entry that has gone does nothing.
    func testEachSongIsAskedAboutOnceAndOnlyForASkinThatReadsThem() async {
        var asked: [String] = []
        let related = PlexampSkinRelated { asked.append($0.title); return self.found() }
        let now = track("Now"), name = PlexampNode.recommendation("relatedTracks")
        _ = await content(related, now)
        XCTAssertEqual(asked, [])
        related.isRead = true
        _ = await content(related, now)
        _ = await content(related, now)
        _ = await content(related, track("Next"))
        XCTAssertEqual(asked, ["Now", "Next"])
        XCTAssertTrue(related.perform("play", on: name, 0, id: "gone"))
        XCTAssertFalse(related.perform("play", on: "shelf", 0, id: "gone"), "a library list's")
    }

    func testADistanceReadsAsThePercentageOfTheTab() {
        XCTAssertEqual([0, 0.066, 0.5, 2].map(PlexampSkinRelated.similarity), [100, 93, 50, 0])
        XCTAssertEqual(PlexampSkinRelated.similarity(nil), -1)
    }
}
