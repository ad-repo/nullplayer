import Foundation
import XCTest
@testable import NullPlayer

/// The AIMP corpus a test reads: `AIMP_CORPUS_PATH` when set, else the installed skins
/// (`Application Support/NullPlayer/AIMPSkins`). A test is skipped when the skin it needs is not there.
enum AIMPCorpusSkin {
    /// The corpus folder, whether or not it exists.
    static func root() -> URL? {
        if let path = ProcessInfo.processInfo.environment["AIMP_CORPUS_PATH"] { return URL(fileURLWithPath: path, isDirectory: true) }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("NullPlayer/AIMPSkins", isDirectory: true)
    }

    static func load(_ name: String) throws -> AIMPSkin {
        guard let file = root()?.appendingPathComponent(name), FileManager.default.fileExists(atPath: file.path) else {
            throw XCTSkip("\(name) is not installed")
        }
        return try AIMPSkinLoader.load(contentsOf: file)
    }
}

extension AIMPSkin {
    /// The main form and every companion's, read again from the archive.
    var allForms: [AIMPNode] {
        let documents = AIMPSkinDocuments(archive)
        return (["AIMPMainForm"] + companions.map(\.name)).compactMap { documents.node($0 + ".xml") }
    }
}
