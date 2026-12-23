import XCTest
@testable import NullPlayer

final class SkinInstallFolderTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("SkinInstallFolderTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func file(_ name: String, _ text: String) throws -> URL {
        let url = root.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        return url
    }

    func testAFailedValidationLeavesTheInstalledSkinAndNoStagingCopy() async throws {
        let folder = SkinInstallFolder("Skins", at: root.appendingPathComponent("Skins"))
        let destination = folder.url.appendingPathComponent("a.skin")
        try await folder.commit(try file("good", "old"), to: destination) { _ in }
        struct Rejected: Error {}
        do {
            try await folder.commit(try file("bad", "new"), to: destination) { _ in throw Rejected() }
            XCTFail("the commit should have thrown")
        } catch is Rejected {}
        XCTAssertEqual(try String(contentsOf: destination, encoding: .utf8), "old")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.url.path), ["a.skin"])
    }

    func testValidationReadsTheCopyAndACommitReplaces() async throws {
        let folder = SkinInstallFolder("Skins", at: root.appendingPathComponent("Skins"))
        let destination = folder.url.appendingPathComponent("a.skin")
        try folder.commit(try file("one", "1"), to: destination)
        var validated: URL?
        try await folder.commit(try file("two", "2"), to: destination, suffix: ".skin") { validated = $0 }
        XCTAssertEqual(validated?.deletingLastPathComponent().standardizedFileURL, folder.url.standardizedFileURL)
        XCTAssertTrue(validated?.lastPathComponent.hasPrefix(".incoming-") == true)
        XCTAssertEqual(try String(contentsOf: destination, encoding: .utf8), "2")
        try await folder.remove(destination)
        XCTAssertFalse(FileManager.default.fileExists(atPath: destination.path))
    }

    /// A batch commits all or none: the second copy failing leaves the first skin as it was, and no
    /// staging copy behind; a batch that passes replaces both.
    func testCommitAllPlacesNothingUntilEveryCopyPasses() async throws {
        let folder = SkinInstallFolder("Skins", at: root.appendingPathComponent("Skins"))
        let a = folder.url.appendingPathComponent("a.skin"), b = folder.url.appendingPathComponent("b.skin")
        try folder.commit(try file("oldA", "old"), to: a)
        struct Rejected: Error {}
        do {
            try await folder.commitAll([(try file("newA", "new"), a, ".skin"), (try file("newB", "bad"), b, ".skin")]) { copy in
                if try String(contentsOf: copy, encoding: .utf8) == "bad" { throw Rejected() }
            }
            XCTFail("the batch should have thrown")
        } catch is Rejected {}
        XCTAssertEqual(try String(contentsOf: a, encoding: .utf8), "old")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.url.path), ["a.skin"])

        try await folder.commitAll([(try file("newA2", "new"), a, ".skin"), (try file("newB2", "b"), b, ".skin")]) { _ in }
        XCTAssertEqual(try String(contentsOf: a, encoding: .utf8), "new")
        XCTAssertEqual(try String(contentsOf: b, encoding: .utf8), "b")
    }

    /// A placement that fails after another succeeded puts the skin the first replaced back, and
    /// leaves nothing set aside.
    func testCommitAllRestoresWhatItReplacedWhenALaterPlacementFails() async throws {
        let folder = SkinInstallFolder("Skins", at: root.appendingPathComponent("Skins"))
        let a = folder.url.appendingPathComponent("a.skin")
        try folder.commit(try file("oldA", "old"), to: a)
        // A destination in a folder that is not there: staging and validation pass, placing fails.
        let unreachable = folder.url.appendingPathComponent("missing/b.skin")
        do {
            try await folder.commitAll([(try file("newA", "new"), a, ".skin"), (try file("newB", "b"), unreachable, ".skin")]) { _ in }
            XCTFail("the batch should have thrown")
        } catch {
            XCTAssertEqual((error as? CocoaError)?.code, .fileNoSuchFile, "unexpected error: \(error)")
        }
        XCTAssertEqual(try String(contentsOf: a, encoding: .utf8), "old")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.url.path), ["a.skin"])
    }
}
