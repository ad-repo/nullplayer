import XCTest
@testable import NullPlayer

@MainActor
final class PlexampLibraryTests: XCTestCase {
    private typealias Album = PlexampSkinLibrary.Album

    private func album(_ title: String, _ artist: String, _ year: Int?, added: Double = 0) -> Album {
        Album(id: "\(artist)|\(title)", title: title, artist: artist, year: year, tracks: 1, rating: -1, plays: 0, added: added,
              playable: .tracks([]), track: { nil })
    }

    private func request(_ json: [String: Any]) throws -> PlexampListRequest { try XCTUnwrap(PlexampListRequest(json)) }

    func testAListHoldsWhatItAsksFor() async throws {
        let all = [album("B", "Cult", 1987, added: 1), album("Other", "Pelican", 2019, added: 9), album("A", "cult", 1984, added: 5), album("C", "Cult", nil)]
        // The song names a guest; its album's artist counts.
        let playing = (title: "b", artist: "Cult feat. Guest")
        func titles(_ json: [String: Any]) async throws -> [String]? {
            try await PlexampSkinLibrary.make(request(json), playing: playing, from: all)?.map(\.title)
        }
        let added = try await titles(["of": "albums", "sort": "added"])
        XCTAssertEqual(added, ["Other", "A", "B", "C"])
        let byArtist = try await titles(["of": ["moods", "albums"], "by": "artist", "sort": "year"])
        XCTAssertEqual(byArtist, ["A", "B", "C"], "oldest first, those without a year last")
        let moods = try await titles(["of": "moods"])
        XCTAssertNil(moods, "can't be had, which is not the same as empty")
        let similar = try await titles(["of": "albums", "similar": "album"])
        XCTAssertNil(similar, "only Plex knows what sounds alike")
    }

    // MARK: - On a stage

    private func stage(_ nodes: String, albums: Int, program: String = "") throws -> PlexampSkinStage {
        let json = #"""
        { "name": "l", "scale": { "fit": [400, 400] }, "lists": { "all": { "of": "albums" }, "other": { "of": "albums" } },
          "program": "\#(program)", "root": { "type": "box", "style": { "flex": 1 }, "children": [\#(nodes)] } }
        """#
        let package = PlexampSkinPackage(url: URL(fileURLWithPath: "/l.json"), name: "l",
                                         json: try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]))
        let stage = PlexampSkinStage(skin: try PlexampSkin(package: package), shaders: nil)
        stage.content.hasLibrary = true
        stage.content.lists["all"] = PlexampLibraryList(state: .ready, entries: (0..<albums).map { .init(title: "Album \($0)") })
        return stage
    }

    private func draw(_ stage: PlexampSkinStage) throws -> PlexampSceneNode {
        XCTAssertNotNil(stage.frame(window: CGSize(width: 400, height: 400), pixelRatio: 1))
        return try XCTUnwrap(stage.lastScene).root
    }

    private func index(_ node: PlexampSceneNode) -> Int? {
        if case .album(_, let index)? = node.source { return index } else { return nil }
    }

    func testABrowsedListOfThousandsLaysOutOnlyTheRowsInView() throws {
        let list = #"{ "type": "repeat", "of": "lists.all", "browse": true, "style": { "flex": 1 }, "item": { "type": "button", "action": "open", "style": { "height": 50, "marginBottom": 10 } } }"#
        let stage = try stage(list, albums: 6000)
        _ = try draw(stage)
        stage.browseLibrary(try draw(stage).children[0], by: -60 * 100 - 5)
        var rows = try draw(stage).children[0].children
        XCTAssertLessThan(rows.count, 12)
        XCTAssertEqual(rows.first { index($0) == 100 }?.frame.minY ?? 0, -5, accuracy: 0.01)
        XCTAssertEqual(rows.first?.frame.height, 50)
        // Held at both ends.
        stage.browseLibrary(try draw(stage).children[0], by: -1_000_000)
        rows = try draw(stage).children[0].children
        XCTAssertEqual(rows.last.flatMap(index), 5999)
        XCTAssertEqual(rows.last?.frame.maxY ?? 0, 390, accuracy: 0.5)
        stage.browseLibrary(try draw(stage).children[0], by: 1_000_000)
        XCTAssertEqual(try draw(stage).children[0].children.first?.frame.minY, 0)
    }

    func testAListIsAskedForOnlyWhileSomethingShowingReadsIt() throws {
        func asked(_ nodes: String, program: String = "") throws -> Set<String> {
            let stage = try stage(nodes, albums: 0, program: program)
            _ = try draw(stage)
            return stage.askedLists
        }
        let other = #"{ "type": "repeat", "of": "lists.other", "item": { "type": "box" } }"#
        XCTAssertEqual(try asked(other), ["other"])
        XCTAssertEqual(try asked(#"{ "type": "box", "when": "=lists.available > 5", "children": [\#(other)] }"#), [])
        XCTAssertEqual(try asked(#"{ "type": "box", "when": "=lists.all.state == 1 && playing" }"#), ["all"], "it waits for its own list")
    }
}
