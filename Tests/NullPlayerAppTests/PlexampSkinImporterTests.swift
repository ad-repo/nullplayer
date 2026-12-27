import XCTest
@testable import NullPlayer

/// A Plexamp import that a newer load has cancelled installs its skin but does not select it, so the
/// selection keeps the newer pick (`PlexampSkinImporter.importSkin`).
final class PlexampSkinImporterTests: XCTestCase {
    private var root: URL!
    private var importer: PlexampSkinImporter!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("plexamp-importer-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root.appendingPathComponent("src"), withIntermediateDirectories: true)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "PlexampSkinImporterTests-\(UUID().uuidString)"))
        importer = PlexampSkinImporter(directoryURL: root.appendingPathComponent("skins"), defaults: defaults)
        try importer.folder.ensureExists()
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    func testCancelledImportDoesNotSelectItsSkin() async throws {
        let source = root.appendingPathComponent("src/Deck.json")
        try Data(#"{"name":"Deck","root":{}}"#.utf8).write(to: source)
        importer.selection.select("Other")

        let task = Task { try await importer.importSkin(from: source) }
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("a cancelled import should throw")
        } catch is CancellationError {}

        XCTAssertEqual(importer.selection.name, "Other", "the newer pick stays selected")
    }
}
