import AppKit
import XCTest
import ZIPFoundation
@testable import NullPlayer

/// Reading and adding pets in the Codex pet format (`PetPack.swift`).
final class PetPackTests: XCTestCase {
    private var root: URL!
    private var pets: URL { root.appendingPathComponent("Pets") }

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("PetPackTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: root) }

    /// A sheet with `filled` cells painted in every row.
    private func sheet(width: Int, height: Int, rows: Int = 9, filled: Int = 8) -> Data {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(.black)
        for row in 0..<rows { context.fill(CGRect(x: 0, y: row * height / rows, width: filled * width / 8, height: height / rows / 2)) }
        return NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
    }

    @discardableResult
    private func pet(_ path: String, json: String = #"{"displayName":"Boba","spritesheetPath":"spritesheet.png"}"#, sheet: Data? = nil) throws -> URL {
        let folder = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(json.utf8).write(to: folder.appendingPathComponent("pet.json"))
        try (sheet ?? self.sheet(width: 1536, height: 1872)).write(to: folder.appendingPathComponent("spritesheet.png"))
        return folder
    }

    private func zip(_ folder: URL) throws -> URL {
        let file = root.appendingPathComponent("\(folder.lastPathComponent).zip")
        try FileManager.default.zipItem(at: folder, to: file)
        return file
    }

    func testSheetShapes() {
        XCTAssertEqual(PetPack.rows(width: 1536, height: 1872), 9)
        XCTAssertEqual(PetPack.rows(width: 1536, height: 2288), 11)
        XCTAssertEqual(PetPack.rows(width: 768, height: 936), 9)
        XCTAssertNil(PetPack.rows(width: 1536, height: 1536))
        XCTAssertNil(PetPack.rows(width: 0, height: 0))
        XCTAssertNil(PetPack.rows(width: 1536 * 8, height: 1872 * 8), "a sheet this large is refused undecoded")
    }

    func testReadsBothVersionsAndDropsBlankFrames() throws {
        XCTAssertEqual(try PetPack(folder: pet("one")).frames(.runningRight).count, 8)
        let two = try PetPack(folder: pet("two", sheet: sheet(width: 1536, height: 2288, rows: 11, filled: 3)))
        XCTAssertEqual(two.name, "Boba")
        XCTAssertEqual(two.frames(.idle).count, 3)
        XCTAssertEqual(two.frames(.idle)[0].height, 208)
    }

    func testRefusesWhatIsNotAPet() throws {
        XCTAssertThrowsError(try PetPack(folder: pet("shape", sheet: sheet(width: 800, height: 800))))
        XCTAssertThrowsError(try PetPack(folder: pet("empty", sheet: sheet(width: 1536, height: 1872, filled: 0))))
        XCTAssertThrowsError(try PetPack(folder: pet("json", json: "nonsense")))
        XCTAssertThrowsError(try PetPack(folder: root))
    }

    func testRefusesASheetOutsideItsFolder() throws {
        try pet("victim")
        let escape = try pet("escape", json: #"{"spritesheetPath":"../victim/spritesheet.png"}"#)
        XCTAssertThrowsError(try PetPack(folder: escape)) { XCTAssertEqual($0 as? PetPack.Failure, .init(message: "its pet.json names a file outside its folder")) }
        let link = try pet("link")
        try FileManager.default.removeItem(at: link.appendingPathComponent("spritesheet.png"))
        try FileManager.default.createSymbolicLink(at: link.appendingPathComponent("spritesheet.png"),
                                                   withDestinationURL: root.appendingPathComponent("victim/spritesheet.png"))
        XCTAssertThrowsError(try PetPack(folder: link))
    }

    func testAddsAFolderAndAZipWithoutReplacing() throws {
        let boba = try pet("Boba")
        try Data("x".utf8).write(to: boba.appendingPathComponent("extra.sh"))
        XCTAssertEqual(try PetPack.add(boba, to: pets), ["boba"])
        XCTAssertEqual(try PetPack.add(zip(boba), to: pets), ["boba-2"])
        XCTAssertEqual(PetPack.added(in: pets).map(\.folder).sorted(), ["boba", "boba-2"])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: pets.appendingPathComponent("boba").path).sorted(), ["pet.json", "spritesheet.png"])
        XCTAssertNoThrow(try PetPack(folder: pets.appendingPathComponent("boba-2")))
    }

    func testAZipOfSeveralAddsAllOrNone() throws {
        try pet("many/a")
        try pet("many/b")
        XCTAssertEqual(try PetPack.add(zip(root.appendingPathComponent("many")), to: pets), ["a", "b"])
        try pet("mixed/c")
        try pet("mixed/d", json: "nonsense")
        XCTAssertThrowsError(try PetPack.add(root.appendingPathComponent("mixed"), to: pets))
        XCTAssertEqual(PetPack.added(in: pets).count, 2)
    }

    func testRefusesAZipThatEscapes() throws {
        let file = root.appendingPathComponent("evil.zip")
        let archive = try Archive(url: file, accessMode: .create)
        let data = Data("{}".utf8)
        try archive.addEntry(with: "../../pet.json", type: .file, uncompressedSize: Int64(data.count)) { position, size in
            data.subdata(in: Int(position)..<Int(position) + size)
        }
        // The entry's ".." reaches past the unpacking folder, to the temporary folder's parent.
        let escaped = FileManager.default.temporaryDirectory.deletingLastPathComponent().appendingPathComponent("pet.json")
        // Only a file this test made is removed: one that was already there is somebody else's.
        let existed = FileManager.default.fileExists(atPath: escaped.path)
        defer { if !existed { try? FileManager.default.removeItem(at: escaped) } }
        XCTAssertThrowsError(try PetPack.add(file, to: pets)) {
            XCTAssertEqual($0 as? PetPack.Failure, .init(message: "it holds a file outside itself"))
        }
        XCTAssertEqual(FileManager.default.fileExists(atPath: escaped.path), existed)
        XCTAssertThrowsError(try PetPack.add(root.appendingPathComponent("nothing.zip"), to: pets))
    }

    func testAFolderIsReservedOnce() throws {
        try FileManager.default.createDirectory(at: pets, withIntermediateDirectories: true)
        XCTAssertEqual(try PetPack.reserveFolder("boba", in: pets), "boba")
        XCTAssertEqual(try PetPack.reserveFolder("boba", in: pets), "boba-2")
    }

    func testSharedNamesGetTheirFolderInTheMenu() {
        XCTAssertEqual(PetPack.menuTitles([("boba", "Boba"), ("boba-2", "Boba"), ("pip", "Pip")]), ["Boba (boba)", "Boba (boba-2)", "Pip"])
    }

    func testAMenuTitleNeverRepeatsEvenWithAFolderSuffixInTheName() {
        XCTAssertEqual(PetPack.menuTitles([("boba", "Boba"), ("boba-2", "Boba"), ("x", "Boba (boba)")]),
                       ["Boba (boba)", "Boba (boba-2)", "Boba (boba) 2"])
    }

    func testAFolderOfTooManyPetsIsRefusedBeforeAnyCopy() throws {
        for i in 0...50 { try pet("bulk/p\(i)", sheet: sheet(width: 768, height: 936)) }
        XCTAssertThrowsError(try PetPack.add(root.appendingPathComponent("bulk"), to: pets)) {
            XCTAssertEqual($0 as? PetPack.Failure, .init(message: "the folder holds more than 50 pets or is too large"))
        }
        XCTAssertEqual(PetPack.added(in: pets).count, 0)
    }

    func testOurOwnPetsAreWhole() throws {
        for name in ["baby", "adult"] {
            let pack = try PetPack(folder: XCTUnwrap(PetPack.bundled(name)))
            for animation in PetAnimation.allCases { XCTAssertEqual(pack.frames(animation).count, animation.frames, "\(name) \(animation)") }
        }
        for name in ["egg.png", "grave.png"] { XCTAssertNotNil(NSImage(contentsOf: try XCTUnwrap(PetPack.bundled(name)))) }
    }
}
