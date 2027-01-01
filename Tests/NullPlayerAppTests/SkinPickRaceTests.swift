import XCTest
@testable import NullPlayer

/// The skin picked last is the one remembered, whatever import or removal was still running when it
/// was picked, in each family whose importer selects. Plexamp's is in `PlexampSkinImporterTests`;
/// AIMP's leaves the selection to its caller.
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

    /// A removal reports that it cleared the selection only when the removed skin was the selected one,
    /// so the menu resets the player for that case alone (the shared path; WMP has its own).
    func testARemovalClearsTheSelectionOnlyWhenItWasThatSkin() async throws {
        let importer = SoniqueSkinImporter(directoryURL: root.appendingPathComponent("skins"), defaults: defaults)
        let deck = root.appendingPathComponent("Deck.sgf")
        let other = root.appendingPathComponent("Other.sgf")
        try SoniqueSkinFixture.sgf(SoniqueSkinFixture.complete).write(to: deck)
        try SoniqueSkinFixture.sgf(SoniqueSkinFixture.complete).write(to: other)
        try await importer.importSkin(from: deck)
        try await importer.importSkin(from: other)
        let clearedDeck = try await importer.removeSkin(named: "Deck")
        XCTAssertFalse(clearedDeck)
        XCTAssertEqual(importer.selection.name, "Other")
        let clearedOther = try await importer.removeSkin(named: "Other")
        XCTAssertTrue(clearedOther)
        XCTAssertNil(importer.selection.name)
    }

    func testAWMPRemovalClearsTheSelectionOnlyWhenItWasThatSkin() async throws {
        let importer = WMPSkinImporter(directoryURL: root.appendingPathComponent("skins"), defaults: defaults)
        for name in ["Deck", "Other"] {
            try await importer.importSkin(from: WMPSkinTestSupport.makeArchive([
                WMPTestArchiveEntry("skin.wms", data: Data("<THEME><VIEW id=\"one\" width=\"10\" height=\"10\"/></THEME>".utf8))
            ], filename: name + ".wmz"))
        }
        let clearedDeck = try await importer.removeSkin(named: "Deck")
        XCTAssertFalse(clearedDeck)
        XCTAssertEqual(importer.selection.name, "Other")
        let clearedOther = try await importer.removeSkin(named: "Other")
        XCTAssertTrue(clearedOther)
        XCTAssertNil(importer.selection.name)
    }
}
