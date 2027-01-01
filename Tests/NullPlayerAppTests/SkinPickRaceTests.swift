import XCTest
@testable import NullPlayer

/// The skin picked last is the one remembered, whatever import or removal was still running when it was picked: in each
/// family whose importer selects (Plexamp's is in `PlexampSkinImporterTests`; AIMP's leaves it to its caller).
@MainActor
final class SkinPickRaceTests: XCTestCase {
    private var root: URL!
    private var defaults: UserDefaults!
    private let suite = "SkinPickRaceTests-\(UUID().uuidString)"

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("skins"), withIntermediateDirectories: true)
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: root)
    }

    /// Starts an import, cancels it as a newer pick does, and expects the newer pick still selected.
    private func expectKept(_ selection: SkinSelection, _ work: @escaping @Sendable () async throws -> Void) async throws {
        selection.select("Newer")
        let task = Task { try await work() }
        task.cancel()
        do {
            try await task.value
            XCTFail("a cancelled import should throw")
        } catch is CancellationError {}
        XCTAssertEqual(selection.name, "Newer")
    }

    func testACancelledSoniqueImportLeavesTheNewerPick() async throws {
        let importer = SoniqueSkinImporter(directoryURL: root.appendingPathComponent("skins"), defaults: defaults)
        let source = root.appendingPathComponent("Deck.sgf")
        try SoniqueSkinFixture.sgf(SoniqueSkinFixture.complete).write(to: source)
        try await expectKept(importer.selection) { try await importer.importSkin(from: source) }
    }

    func testACancelledAudionImportLeavesTheNewerPick() async throws {
        let importer = AudionFaceImporter(directoryURL: root.appendingPathComponent("skins"), defaults: defaults)
        let fixture = try AudionFaceFixture()
        let source = fixture.folder
        try await expectKept(importer.selection) { try await importer.importFaces(from: source) }
    }

    func testACancelledWMPImportLeavesTheNewerPick() async throws {
        let importer = WMPSkinImporter(directoryURL: root.appendingPathComponent("skins"), defaults: defaults)
        let source = try WMPSkinTestSupport.makeArchive([
            WMPTestArchiveEntry("skin.wms", data: Data("<THEME><VIEW id=\"one\" width=\"10\" height=\"10\"/></THEME>".utf8))
        ], filename: "Player.wmz")
        try await expectKept(importer.selection) { _ = try await importer.importSkin(from: source) }
    }

    /// The shared half, for Audion, Sonique, AIMP and Plexamp.
    func testARemovalResetsOnlyWhenNothingIsPicked() {
        let importer = AIMPSkinImporter(directoryURL: root.appendingPathComponent("skins"), defaults: defaults)
        let controller = AIMPSkinMainWindowController(importer: importer, store: AIMPSkinStore(defaults: defaults), loader: nil)
        defer { controller.prepareForUITeardown() }
        importer.selection.select("Newer")
        controller.skinWasRemoved()
        XCTAssertEqual(importer.selection.name, "Newer")
        importer.selection.forget("Newer")
        controller.skinWasRemoved()
        XCTAssertNil(importer.selection.name)
    }

    func testAWMPRemovalResetsOnlyWhenNothingIsPicked() {
        let importer = WMPSkinImporter(directoryURL: root.appendingPathComponent("skins"), defaults: defaults)
        let controller = WMPMainWindowController(importer: importer)
        defer { controller.prepareForUITeardown() }
        importer.selection.select("Newer")
        controller.skinWasRemoved()
        XCTAssertEqual(importer.selection.name, "Newer")
        importer.resetSelection()
        controller.skinWasRemoved()
        XCTAssertNil(importer.selection.name)
    }
}
