import XCTest
@testable import NullPlayer

/// A one-file-per-skin family's installed skins (`SkinFileCatalogue`): what the selection resolves to,
/// the errors' wording, and that a name is one skin across the family's extensions.
final class SkinFileCatalogueTests: XCTestCase {
    /// A family of two extensions, the first preferred.
    private struct Catalogue: SkinFileCatalogue {
        static let family = "Test"
        static let fileExtensions = ["new", "old"]
        let folder: SkinInstallFolder
        let selection: SkinSelection
    }

    private var folder: URL!
    private var catalogue: Catalogue!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("skin-catalogue-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "SkinFileCatalogueTests-\(UUID().uuidString)"))
        catalogue = Catalogue(folder: SkinInstallFolder("unused", at: folder), selection: SkinSelection(key: "skin", defaults: defaults))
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

    func testAMissingSelectionAndAnUnknownRemovalNameTheFamily() async throws {
        catalogue.selection.select("Gone")
        XCTAssertThrowsError(try catalogue.selectedSkinURL()) { error in
            XCTAssertEqual(error.localizedDescription,
                           "The selected Test skin “Gone” is no longer installed. Load it again or choose another skin.")
        }
        do {
            try await catalogue.removeSkin(named: "Gone")
            XCTFail("removed nothing")
        } catch {
            XCTAssertEqual(error.localizedDescription, "No Test skin named “Gone” is installed.")
        }
    }

    func testANameIsOneSkinAcrossExtensions() async throws {
        try touch("Deck.old", "Deck.NEW", "Other.old", ".hidden.new", "notes.txt")
        XCTAssertEqual(catalogue.installedSkins().map(\.name), ["Deck", "Other"])
        XCTAssertNil(catalogue.skin(named: "../Deck"))
        catalogue.selection.select("Deck")
        XCTAssertEqual(try catalogue.selectedSkinURL()?.lastPathComponent, "Deck.NEW")
        try await catalogue.removeSkin(named: "Deck")
        XCTAssertEqual(files, ["Other.old", "notes.txt"])
        XCTAssertNil(catalogue.selection.name)
    }

    func testInstallingUnderAnotherExtensionReplacesTheSkinAndAForeignOneTakesTheFirst() async throws {
        try touch("Deck.new")
        let source = FileManager.default.temporaryDirectory.appendingPathComponent("skin-catalogue-source-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: source) }
        for name in ["Deck.OLD", "Plain.bin"] { try Data("y".utf8).write(to: source.appendingPathComponent(name)) }

        var validated: [String] = []
        let deck = try await Catalogue.install(source.appendingPathComponent("Deck.OLD"), into: catalogue.folder) {
            validated.append($0.pathExtension)
        }
        XCTAssertEqual(deck.url.lastPathComponent, "Deck.old")
        _ = try await Catalogue.install(source.appendingPathComponent("Plain.bin"), into: catalogue.folder) { _ in }
        XCTAssertEqual(files, ["Deck.old", "Plain.new"])
        XCTAssertEqual(validated, ["old"], "the copy validated carries the extension a loader may read")
        XCTAssertNil(catalogue.selection.name, "selecting is the caller's")
    }

    /// Two files of one skin name in a batch, in any case, install as one skin, the first: the
    /// cleanup of one must not delete the other.
    func testInstallAllTakesTheFirstFileOfAName() async throws {
        let source = folder.deletingLastPathComponent().appendingPathComponent("src-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: source) }
        let first = source.appendingPathComponent("Theme.\(Catalogue.fileExtensions[1])")
        let second = source.appendingPathComponent("Theme.\(Catalogue.fileExtensions[0])")
        let other = source.appendingPathComponent("sub", isDirectory: true)
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        let third = other.appendingPathComponent("theme.\(Catalogue.fileExtensions[1])")
        try Data("1".utf8).write(to: first)
        try Data("2".utf8).write(to: second)
        try Data("3".utf8).write(to: third)
        let skins = try await Catalogue.installAll([first, second, third], into: catalogue.folder) { _ in }
        XCTAssertEqual(skins.map(\.name), ["Theme"])
        XCTAssertEqual(files, [first.lastPathComponent])
        XCTAssertEqual(try String(contentsOf: skins[0].url, encoding: .utf8), "1")
    }

    /// A batch whose cleanup cannot remove a file its name prefers puts everything back: the skin it
    /// replaced, the file it could not remove, and none of its own files.
    func testInstallAllUndoesItselfWhenACleanupFails() async throws {
        try Data("oldA".utf8).write(to: folder.appendingPathComponent("Alpha.new"))
        try Data("oldB".utf8).write(to: folder.appendingPathComponent("Beta.new"))
        let source = folder.deletingLastPathComponent().appendingPathComponent("src-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: source) }
        let alpha = source.appendingPathComponent("Alpha.new"), beta = source.appendingPathComponent("Beta.old")
        try Data("newA".utf8).write(to: alpha)
        try Data("newB".utf8).write(to: beta)
        let stuck = SkinInstallFolder("unused", at: folder, fileManager: StuckFile("Beta.new"))
        do {
            _ = try await Catalogue.installAll([alpha, beta], into: stuck) { _ in }
            XCTFail("the batch should have thrown")
        } catch { assertRefusedByStuckFile(error) }
        XCTAssertEqual(files, ["Alpha.new", "Beta.new"])
        XCTAssertEqual(try String(contentsOf: folder.appendingPathComponent("Alpha.new"), encoding: .utf8), "oldA")
        XCTAssertEqual(try String(contentsOf: folder.appendingPathComponent("Beta.new"), encoding: .utf8), "oldB")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasPrefix(".") }, [],
                       "nothing left set aside or staged")
    }

    /// One file installed is all or none too: a cleanup that cannot remove the file its name prefers
    /// takes the new file out again, and a removal that cannot take one file of a name puts the rest back.
    func testInstallAndRemoveUndoThemselvesWhenAFileWillNotGo() async throws {
        try touch("Beta.new")
        let source = folder.deletingLastPathComponent().appendingPathComponent("src-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: source) }
        let beta = source.appendingPathComponent("Beta.old")
        try Data("newB".utf8).write(to: beta)
        do {
            _ = try await Catalogue.install(beta, into: SkinInstallFolder("unused", at: folder, fileManager: StuckFile("Beta.new"))) { _ in }
            XCTFail("the install should have thrown")
        } catch { assertRefusedByStuckFile(error) }
        XCTAssertEqual(files, ["Beta.new"])

        try touch("Beta.old")
        let stuck = Catalogue(folder: SkinInstallFolder("unused", at: folder, fileManager: StuckFile("Beta.old")), selection: catalogue.selection)
        do {
            try await stuck.removeSkin(named: "Beta")
            XCTFail("the removal should have thrown")
        } catch { assertRefusedByStuckFile(error) }
        XCTAssertEqual(files, ["Beta.new", "Beta.old"])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasPrefix(".") }, [],
                       "nothing left set aside or staged")
    }

    /// A batch whose cleanup succeeds removes the other files of each name, set aside, then gone.
    func testInstallAllRemovesTheOtherFilesOfEachName() async throws {
        try Data("oldB".utf8).write(to: folder.appendingPathComponent("Beta.old"))
        let source = folder.deletingLastPathComponent().appendingPathComponent("src-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: source) }
        let beta = source.appendingPathComponent("Beta.new")
        try Data("newB".utf8).write(to: beta)
        _ = try await Catalogue.installAll([beta], into: catalogue.folder) { _ in }
        XCTAssertEqual(files, ["Beta.new"])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasPrefix(".") }, [])
    }

    /// A skin installed over a file of its name in another case (`Deck.NEW`, put there by hand) is
    /// kept: on a case-insensitive disk the two are one file, which the cleanup must not delete.
    func testInstallingOverAnotherCaseKeepsTheSkin() async throws {
        try Data("old".utf8).write(to: folder.appendingPathComponent("Deck.NEW"))
        let source = folder.deletingLastPathComponent().appendingPathComponent("src-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: source) }
        let file = source.appendingPathComponent("Deck.new")
        try Data("new".utf8).write(to: file)
        let skin = try await Catalogue.install(file, into: catalogue.folder) { _ in }
        XCTAssertEqual(files.count, 1)
        XCTAssertEqual(try String(contentsOf: skin.url, encoding: .utf8), "new", "the installed skin is still there")
        XCTAssertEqual(catalogue.installedSkins().map(\.name), ["Deck"])
    }
}

/// The error a `StuckFile` throws, which the install and removal rethrow: any other error fails the test.
private func assertRefusedByStuckFile(_ error: Error, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual((error as? CocoaError)?.code, .fileWriteNoPermission, "unexpected error: \(error)", file: file, line: line)
}

/// A file manager that refuses to move or delete one file name.
private final class StuckFile: FileManager, @unchecked Sendable {
    let stuck: String
    init(_ stuck: String) {
        self.stuck = stuck
        super.init()
    }
    override func moveItem(at srcURL: URL, to dstURL: URL) throws {
        if srcURL.lastPathComponent == stuck { throw CocoaError(.fileWriteNoPermission) }
        try super.moveItem(at: srcURL, to: dstURL)
    }
    override func removeItem(at url: URL) throws {
        if url.lastPathComponent == stuck { throw CocoaError(.fileWriteNoPermission) }
        try super.removeItem(at: url)
    }
}
