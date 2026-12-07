import XCTest
@testable import NullPlayer

final class ProjectMPresetScanTests: XCTestCase {
    /// The walk finds `.milk` files at any depth, whatever their case, and nothing else. It refuses
    /// the main thread, so the test runs it on a global queue.
    func testMilkFilesWalksSubfoldersAndSkipsOtherFiles() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let sub = dir.appendingPathComponent("Pack/Deeper")
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        for name in ["a.milk", "Pack/b.MILK", "Pack/Deeper/c.milk", "notes.txt", "Pack/cover.jpg"] {
            try Data().write(to: dir.appendingPathComponent(name))
        }

        let found = offMain { ProjectMPresetScan.milkFiles(in: dir.path) }
        XCTAssertEqual(Set(found.map { ($0 as NSString).lastPathComponent }), ["a.milk", "b.MILK", "c.milk"])
        XCTAssertEqual(offMain { ProjectMPresetScan.milkFiles(in: dir.appendingPathComponent("gone").path) }, [])
    }

    /// An async hop and a wait: a `sync` from the main queue still counts as on it for
    /// `dispatchPrecondition`.
    private func offMain<T>(_ work: @escaping @Sendable () -> T) -> T {
        let done = expectation(description: "off main")
        nonisolated(unsafe) var result: T?
        DispatchQueue.global().async { result = work(); done.fulfill() }
        wait(for: [done], timeout: 10)
        return result!
    }
}
