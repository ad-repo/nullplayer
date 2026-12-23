import Foundation
import XCTest
import ZIPFoundation
@testable import NullPlayer

/// A `.zip` of AIMP skins (`AIMPSkinImporter.unzipSkins`): bounded from its central directory before
/// anything is written, each skin held to its size and CRC, and a name taken once.
final class AIMPSkinZipImportTests: XCTestCase {
    func testOnlySkinsAreTakenAndANameOnce() throws {
        let files = try unzip([
            ZipEntry("A/Deck.acs4", data: Data("first".utf8)),
            ZipEntry("B/deck.acs5", data: Data("second".utf8)),
            ZipEntry("Other.acs", data: Data("other".utf8)),
            // AIMP 2's skins as the catalog ships them (`Minimal.zip`, catalog id 504).
            ZipEntry("Minimal.acs2", data: Data("aimp 2".utf8)),
            ZipEntry("readme.txt", data: Data("text".utf8)),
            ZipEntry("__MACOSX/A/._Deck.acs4", data: Data("junk".utf8)),
        ])
        XCTAssertEqual(files.map(\.lastPathComponent), ["Deck.acs4", "Other.acs", "Minimal.acs2"], "a second Deck, in another folder or extension, is not written over the first")
        XCTAssertEqual(try Data(contentsOf: files[0]), Data("first".utf8))
    }

    func testBoundsAreCheckedBeforeAnythingIsWritten() throws {
        let entries = [ZipEntry("One.acs4", data: Data(count: 100)), ZipEntry("Two.acs4", data: Data(count: 100))]
        var few = SkinZipLimits.aimpSkins
        few.entries = 1
        var small = SkinZipLimits.aimpSkins
        small.entryBytes = 99
        var tight = SkinZipLimits.aimpSkins
        tight.totalBytes = 150
        for (limits, code) in [(few, AIMPSkinDiagnosticCode.zipRejected), (small, .fileTooLarge), (tight, .zipRejected)] {
            let directory = try scratchFolder()
            XCTAssertEqual(try failure(entries, limits: limits, into: directory), code)
            XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), [], "a rejected zip writes nothing")
        }
    }

    /// Skins are compressed already: past the 1 MiB floor, a skin that squashes past 200:1 is a bomb.
    func testARatioPastItsFloorIsABomb() throws {
        XCTAssertNil(try failure([ZipEntry("Plain.acs4", data: Data(count: 64 * 1_024), compression: .deflate)]))
        XCTAssertEqual(try failure([ZipEntry("Bomb.acs4", data: Data(count: 2 * 1_024 * 1_024), compression: .deflate)]),
                       .zipRejected)
    }

    func testASkinThatFailsItsCRCIsRefused() throws {
        let payload = Data("a skin's bytes, stored".utf8)
        let url = try makeArchive([ZipEntry("Deck.acs4", data: payload)], filename: "skins.zip")
        var zip = try Data(contentsOf: url)
        let at = try XCTUnwrap(zip.range(of: payload)).lowerBound
        zip[at] ^= 0xFF
        try zip.write(to: url)
        XCTAssertEqual(try failure(url, limits: .aimpSkins), .zipRejected)
    }

    /// A file of another name is not installed, though it holds a skin: the catalogue lists skins by extension.
    func testANonZipFileNotNamedAsASkinIsRefusedBeforeItIsInstalled() async throws {
        let directory = try WMPSkinTestSupport.temporaryDirectory()
        let file = directory.appendingPathComponent("Deck.txt")
        try Data("a skin's bytes".utf8).write(to: file)
        let importer = AIMPSkinImporter(directoryURL: directory.appendingPathComponent("installed"))
        do {
            _ = try await importer.importSkins(from: file)
            XCTFail("a .txt file is installed")
        } catch let error as AIMPSkinImportError {
            guard case .notASkin(let name) = error else { return XCTFail("\(error)") }
            XCTAssertEqual(name, "Deck.txt")
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.appendingPathComponent("installed/Deck.txt").path))
    }

    /// An entry that inflates past its declared size fails its size check (AM0012), not the size bound (AM0002).
    func testAnEntryPastItsDeclaredSizeIsAZipRejection() throws {
        let finding = try AIMPSkinImporter.finding(.inflatesPastDeclaredSize(path: "Deck.acs4"))
        XCTAssertEqual(finding.code, .zipRejected)
    }

    // MARK: - Helpers

    /// One entry of a test `.zip`: its path, its bytes and how they are stored.
    private struct ZipEntry {
        let path: String
        let data: Data
        let compression: CompressionMethod

        init(_ path: String, data: Data = Data(), compression: CompressionMethod = .none) {
            self.path = path
            self.data = data
            self.compression = compression
        }
    }

    /// A fresh folder for this test's files, removed when it ends.
    private func scratchFolder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("aimp-zip-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    /// A `.zip` named `filename` in a fresh folder, holding `entries`.
    private func makeArchive(_ entries: [ZipEntry], filename: String) throws -> URL {
        let url = try scratchFolder().appendingPathComponent(filename)
        let archive = try Archive(url: url, accessMode: .create)
        for entry in entries {
            try archive.addEntry(with: entry.path, type: .file, uncompressedSize: Int64(entry.data.count),
                                 compressionMethod: entry.compression) { position, size in
                let start = Int(position)
                guard start < entry.data.count else { return Data() }
                return entry.data.subdata(in: start..<min(start + size, entry.data.count))
            }
        }
        return url
    }

    private func unzip(_ entries: [ZipEntry], limits: SkinZipLimits = .aimpSkins) throws -> [URL] {
        let url = try makeArchive(entries, filename: "skins.zip")
        return try AIMPSkinImporter.unzipSkins(url, into: try scratchFolder(), limits: limits)
    }

    /// The finding's code; an error that is not a finding is rethrown, never read as success.
    /// `directory`: where the skins are written, a fresh folder when nil.
    private func failure(_ entries: [ZipEntry], limits: SkinZipLimits = .aimpSkins,
                         into directory: URL? = nil) throws -> AIMPSkinDiagnosticCode? {
        try failure(try makeArchive(entries, filename: "skins.zip"), limits: limits, into: directory)
    }

    private func failure(_ url: URL, limits: SkinZipLimits, into directory: URL? = nil) throws -> AIMPSkinDiagnosticCode? {
        do {
            _ = try AIMPSkinImporter.unzipSkins(url, into: try directory ?? scratchFolder(), limits: limits)
            return nil
        } catch let finding as AIMPSkinFinding {
            return finding.code
        }
    }
}
