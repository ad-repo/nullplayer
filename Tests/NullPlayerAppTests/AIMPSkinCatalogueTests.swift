import XCTest
@testable import NullPlayer

/// The installed AIMP skins (`AIMPSkinImporter`): what the selection resolves to, the errors' wording,
/// and that a name is one skin across AIMP's extensions.
final class AIMPSkinCatalogueTests: XCTestCase {
    private var folder: URL!
    private var defaults: UserDefaults!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("aimp-catalogue-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defaults = scopedDefaults()
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func touch(_ names: String...) throws {
        for name in names { try Data("x".utf8).write(to: folder.appendingPathComponent(name)) }
    }

    private var files: [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { !$0.hasPrefix(".") }.sorted()
    }

    /// A zip's skins are copied in beside the staged ones: they are checked against the room the
    /// skins folder's volume has first, and refused with what they need when they do not fit.
    func testAZipsSkinsNeedingMoreRoomThanIsFreeAreRefused() throws {
        try touch("A.acs5", "B.acs5")
        let skins = ["A.acs5", "B.acs5"].map { folder.appendingPathComponent($0) }
        XCTAssertNoThrow(try AIMPSkinImporter.checkRoom(for: skins, available: 2))
        XCTAssertThrowsError(try AIMPSkinImporter.checkRoom(for: skins, available: 1)) { error in
            guard case let .noRoom(needed, available)? = error as? AIMPSkinImportError else { return XCTFail("\(error)") }
            XCTAssertEqual([needed, available], [2, 1])
        }
    }

    func testAMissingSelectionAndAnUnknownRemovalNameTheFamily() async throws {
        let importer = AIMPSkinImporter(directoryURL: folder, defaults: defaults)
        importer.selection.select("Gone")
        XCTAssertThrowsError(try importer.selectedSkinURL()) { error in
            XCTAssertEqual(error.localizedDescription,
                           "The selected AIMP skin “Gone” is no longer installed. Load it again or choose another skin.")
        }
        do {
            try await importer.removeSkin(named: "Gone")
            XCTFail("removed nothing")
        } catch {
            XCTAssertEqual(error.localizedDescription, "No AIMP skin named “Gone” is installed.")
        }
    }

    /// Two files of one name were two menu rows called the same, and the selection and removal took
    /// whichever came first. The name is one skin: `.acs5` ahead of `.acs4`, both removed together.
    func testANameIsOneSkinAcrossExtensions() async throws {
        try touch("Deck.acs4", "Deck.acs5", "Other.acs3", ".hidden.acs5", "notes.txt")
        let importer = AIMPSkinImporter(directoryURL: folder, defaults: defaults)
        XCTAssertEqual(importer.installedSkins().map(\.name), ["Deck", "Other"])
        XCTAssertNil(importer.skin(named: "../Deck"))
        importer.selection.select("Deck")
        XCTAssertEqual(try importer.selectedSkinURL()?.lastPathComponent, "Deck.acs5")
        try await importer.removeSkin(named: "Deck")
        XCTAssertEqual(files, ["Other.acs3", "notes.txt"])
        XCTAssertNil(importer.selection.name)
    }

    func testInstallingASkinUnderAnotherExtensionReplacesIt() async throws {
        try touch("Deck.acs5")
        let source = FileManager.default.temporaryDirectory.appendingPathComponent("aimp-catalogue-source-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: source) }
        let file = source.appendingPathComponent("Deck.acs4")
        try AIMPSkinSurfaceRoutingTests.skinWithOwnPlaylist().write(to: file)

        let importer = AIMPSkinImporter(directoryURL: folder, defaults: defaults)
        let installed = try await importer.importSkins(from: file)
        XCTAssertEqual(installed.map(\.url.lastPathComponent), ["Deck.acs4"])
        XCTAssertEqual(files, ["Deck.acs4"])
        XCTAssertNil(importer.selection.name, "selecting is the caller's, once no later choice superseded the import")
    }

    /// A standalone file the catalogue could not list again, a hidden name, or a link to a file
    /// outside it, is not installed: an import reporting success would leave a skin that cannot be
    /// chosen, or one that changes or goes with a file elsewhere.
    func testAStandaloneImportRefusesHiddenNamesAndLinks() async throws {
        let importer = AIMPSkinImporter(directoryURL: folder, defaults: defaults)
        do {
            _ = try await importer.importSkins(from: try skinFile(named: ".Deck.acs5"))
            XCTFail("a hidden name installed")
        } catch AIMPSkinImportError.hiddenName {}
        let target = try skinFile(named: "Real.acs5")
        let link = target.deletingLastPathComponent().appendingPathComponent("Linked.acs5")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        do {
            _ = try await importer.importSkins(from: link)
            XCTFail("a link installed")
        } catch AIMPSkinImportError.symbolicLink {}
        XCTAssertEqual(files, [])
        let installed = try await importer.importSkins(from: target)
        XCTAssertEqual(installed.map(\.name), ["Real"], "the file itself installs")
    }

    private func skinFile(named name: String) throws -> URL {
        let source = FileManager.default.temporaryDirectory.appendingPathComponent("aimp-catalogue-source-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: source) }
        let file = source.appendingPathComponent(name)
        try AIMPSkinSurfaceRoutingTests.skinWithOwnPlaylist().write(to: file)
        return file
    }

    private var volumeIsCaseInsensitive: Bool {
        !((try? folder.resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey]))?.volumeSupportsCaseSensitiveNames ?? true)
    }

    /// On a case-insensitive volume `theme` and `Theme` are one name: one menu row, and installing
    /// `theme.acs4` replaces `Theme.acs5` rather than leaving both.
    func testANameDifferingOnlyInCaseIsOneSkinOnACaseInsensitiveVolume() async throws {
        try XCTSkipUnless(volumeIsCaseInsensitive, "the temporary folder's volume tells case apart")
        try touch("Theme.acs5", "theme.acs3")
        let importer = AIMPSkinImporter(directoryURL: folder, defaults: defaults)
        XCTAssertEqual(importer.installedSkins().map(\.url.lastPathComponent), ["Theme.acs5"])
        let installed = try await importer.importSkins(from: try skinFile(named: "theme.acs4"))
        XCTAssertEqual(installed.map(\.name), ["theme"])
        XCTAssertEqual(files, ["theme.acs4"])
        XCTAssertEqual(importer.installedSkins().map(\.name), ["theme"])
        importer.selection.select("theme")
        XCTAssertEqual(try importer.selectedSkinURL()?.lastPathComponent, "theme.acs4")
    }

    /// A file of the name that would still be the skin (`.acs5` over the `.acs4` installed) and will
    /// not go fails the install, rather than reporting success while the old skin is what loads; and
    /// fails it all or none, as a zip's does: the `.acs4` is not left installed beside it.
    func testAnInstallFailsWhenAPreferredFileOfTheNameWillNotGo() async throws {
        let stuck = folder.appendingPathComponent("Deck.acs5")
        try Data("x".utf8).write(to: stuck)
        try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: stuck.path)
        addTeardownBlock { try? FileManager.default.setAttributes([.immutable: false], ofItemAtPath: stuck.path) }
        let importer = AIMPSkinImporter(directoryURL: folder, defaults: defaults)
        do {
            _ = try await importer.importSkins(from: try skinFile(named: "Deck.acs4"))
            XCTFail("the .acs5 that still wins was left and the install reported success")
        } catch CocoaError.fileWriteNoPermission {}   // the stuck .acs5; any other failure fails the test
        XCTAssertNil(importer.selection.name)
        XCTAssertEqual(files, ["Deck.acs5"], "the folder as it was")
    }

    /// Two imports at once of one name under two extensions: they run one after the other, so one
    /// file of the name is left installed, not none (each cleanup removing the other's file).
    func testOverlappingImportsOfOneNameLeaveOneSkin() async throws {
        let importer = AIMPSkinImporter(directoryURL: folder, defaults: defaults)
        let first = try skinFile(named: "Deck.acs5"), second = try skinFile(named: "Deck.acs4")
        for _ in 0..<5 {
            async let a = importer.importSkins(from: first)
            async let b = importer.importSkins(from: second)
            _ = try await (a, b)
            XCTAssertEqual(files.count, 1, "\(files)")
        }
    }
}
