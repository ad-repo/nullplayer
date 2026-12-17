import XCTest
@testable import NullPlayer

/// Sonique's import and removal through the shared one-file catalogue (`SkinFileCatalogue`): a valid
/// `.sgf` replaces the skin of its name and is selected, an invalid one leaves it as it was, and a
/// removal takes the skin and the selection, leaving nothing set aside.
final class SoniqueSkinImporterTests: XCTestCase {
    private var root: URL!
    private var importer: SoniqueSkinImporter!

    private var installed: URL { root.appendingPathComponent("skins") }

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("sonique-importer-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root.appendingPathComponent("src"), withIntermediateDirectories: true)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "SoniqueSkinImporterTests-\(UUID().uuidString)"))
        importer = SoniqueSkinImporter(directoryURL: installed, defaults: defaults)
        try importer.folder.ensureExists()
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func source(_ data: Data) throws -> URL {
        let url = root.appendingPathComponent("src/Deck.sgf")
        try data.write(to: url)
        return url
    }

    func testImportReplacesValidatesAndRemoves() async throws {
        let skin = installed.appendingPathComponent("Deck.sgf")
        try Data("old".utf8).write(to: skin)
        let valid = SoniqueSkinFixture.sgf(SoniqueSkinFixture.complete)

        try await importer.importSkin(from: source(valid))
        XCTAssertEqual(try Data(contentsOf: skin), valid)
        XCTAssertEqual(importer.selection.name, "Deck")

        do {
            try await importer.importSkin(from: source(Data("not a skin".utf8)))
            XCTFail("an invalid skin should not install")
        } catch {}
        XCTAssertEqual(try Data(contentsOf: skin), valid, "the installed skin stays")

        try await importer.removeSkin(named: "Deck")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: installed.path), [], "nothing left, set aside or staged")
        XCTAssertNil(importer.selection.name)
    }
}
