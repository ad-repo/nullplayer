import XCTest
@testable import NullPlayer

/// Discovery reports a folder it could not read, so a scan does not treat that folder's files as
/// deleted and clean their rows (#361).
final class LocalFileDiscoveryUnreadableTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("Open"), withIntermediateDirectories: true)
        try Data([0]).write(to: directory.appendingPathComponent("Open/a.mp3"))
    }

    override func tearDownWithError() throws {
        let locked = directory.appendingPathComponent("Locked")
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path)
        try? FileManager.default.removeItem(at: directory)
    }

    func testAReadableTreeIsNotFlagged() {
        let result = discover()
        XCTAssertFalse(result.unreadable)
        XCTAssertEqual(result.audioFiles.map(\.url.lastPathComponent), ["a.mp3"])
    }

    func testAnUnreadableSubfolderFlagsTheScan() throws {
        let locked = directory.appendingPathComponent("Locked")
        try FileManager.default.createDirectory(at: locked, withIntermediateDirectories: true)
        try Data([0]).write(to: locked.appendingPathComponent("b.mp3"))
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: locked.path)
        let result = discover()
        XCTAssertTrue(result.unreadable)
        XCTAssertEqual(result.audioFiles.map(\.url.lastPathComponent), ["a.mp3"])
    }

    private func discover() -> LocalFileDiscoveryResult {
        LocalFileDiscovery.discoverMediaStreaming(from: [directory], includeVideo: true, onAudioBatch: { _ in })
    }
}
