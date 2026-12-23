import Foundation
import ZIPFoundation

enum AIMPSkinImportError: LocalizedError {
    case noSkinInZip(String)
    /// A file whose name starts with a dot: the catalogue lists no hidden file, so it could not be
    /// chosen again once installed.
    case hiddenName(String)
    /// A symbolic link: installed, it would stay a link to a file outside the catalogue.
    case symbolicLink(String)
    /// The skins of a zip need more room than the skins folder's volume has.
    case noRoom(needed: Int64, available: Int64)
    /// A file whose name is not a skin's extension: the catalogue lists skins by it, so a file of another
    /// name is not installed, whatever it holds.
    case notASkin(String)

    var errorDescription: String? {
        switch self {
        case let .noSkinInZip(name):
            return "“\(name)” holds no \(AIMPSkinImporter.extensionsList) skin."
        case let .hiddenName(name):
            return "“\(name)” is a hidden file; rename it so its name does not start with a dot."
        case let .symbolicLink(name):
            return "“\(name)” is a link; import the skin file it points to."
        case let .noRoom(needed, available):
            let format = { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) }
            return "The skins need \(format(needed)) of disk space; \(format(available)) is free."
        case let .notASkin(name):
            return "“\(name)” is not an AIMP skin; import a \(AIMPSkinImporter.extensionsList) file or a .zip of them."
        }
    }
}

/// The installed-skins folder and the selection preference (`SkinFileCatalogue`). A skin is one
/// `.acs5`, `.acs4`, `.acs3`, `.acs` or `.acs2` file, validated through `AIMPSkinLoader` off the
/// main thread as it is committed (`SkinInstallFolder`); of two files with one name, the first of
/// `fileExtensions` is the skin. `.acs2` is AIMP 2's skin file; the committed corpus manifest
/// (`docs/aimp/corpus-manifest.tsv`) names it `.acs`, the name `scripts/aimp_corpus_crawl.py`
/// (`skin_name`) renamed it to. The AIMP catalog ships each skin in a `.zip`; importing one installs
/// every skin inside it.
struct AIMPSkinImporter: SkinFileCatalogue {
    static let family = "AIMP"
    static let fileExtensions = ["acs5", "acs4", "acs3", "acs", "acs2"]
    /// `fileExtensions` as a message lists them: ".acs5, .acs4, .acs3, .acs, .acs2".
    static var extensionsList: String { fileExtensions.map { ".\($0)" }.joined(separator: ", ") }

    let folder: SkinInstallFolder
    let selection: SkinSelection

    init(directoryURL: URL? = nil, defaults: UserDefaults = .standard, fileManager: FileManager = .default) {
        selection = SkinSelection(key: "aimpSkinName", defaults: defaults)
        folder = SkinInstallFolder("AIMPSkins", at: directoryURL, fileManager: fileManager)
    }

    /// Installs an `.acs5`/`.acs4`, or every one inside a `.zip`, replacing any of the same name.
    /// Selecting one is the caller's, once it knows no later choice superseded the import
    /// (`AIMPSkinMainWindowController.importFromPanel`): imports run one at a time, but their callers
    /// resume in no set order.
    @discardableResult
    func importSkins(from source: URL) async throws -> [InstalledSkinFile] {
        try await Self.imports.enqueue { [folder] in
            // One file goes the zip's way too, all or none: the other files of its name are set aside
            // and put back if one will not go, rather than the import failing with the skin replaced.
            guard source.pathExtension.lowercased() == "zip" else {
                // As a zip's entries are held (`unzipSkins`): a name the catalogue lists, a file of its own.
                guard Self.fileExtensions.contains(source.pathExtension.lowercased()) else {
                    throw AIMPSkinImportError.notASkin(source.lastPathComponent)
                }
                guard !source.lastPathComponent.hasPrefix(".") else { throw AIMPSkinImportError.hiddenName(source.lastPathComponent) }
                guard (try? source.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink != true else {
                    throw AIMPSkinImportError.symbolicLink(source.lastPathComponent)
                }
                return try await Self.installAll([source], into: folder, validate: Self.validate)
            }
            let staging = FileManager.default.temporaryDirectory.appendingPathComponent("aimp-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: staging) }
            // Every skin of the zip loads, as the copy being committed, before any is installed: one
            // that does not leaves the installed skins as they were, not some of them replaced.
            let files = try Self.unzipSkins(source, into: staging)
            // Each is copied in beside its destination while the staging folder still holds it: a zip
            // at its 4 GiB limit takes that twice, so the copies are checked against the room left.
            try folder.ensureExists()
            if let available = try? folder.url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
                .volumeAvailableCapacityForImportantUsage {
                try Self.checkRoom(for: files, available: available)
            }
            let skins = try await Self.installAll(files, into: folder, validate: Self.validate)
            guard !skins.isEmpty else { throw AIMPSkinImportError.noSkinInZip(source.lastPathComponent) }
            return skins
        }.value
    }

    /// One import at a time: a later import starts once the one before has committed and cleaned up,
    /// so neither's cleanup of the other extensions of a name removes the file the other installed.
    /// Cancelling a load does not stop its import, so the order is kept here, not by cancellation.
    private static let imports = ImportQueue()

    private actor ImportQueue {
        private var last: Task<Void, Never>?

        func enqueue<Value: Sendable>(_ work: @escaping @Sendable () async throws -> Value) -> Task<Value, Error> {
            let previous = last
            let task = Task.detached(priority: .userInitiated) {
                await previous?.value
                return try await work()
            }
            last = Task.detached { _ = try? await task.value }
            return task
        }
    }

    /// Throws `noRoom` when `files` together are larger than `available` bytes.
    static func checkRoom(for files: [URL], available: Int64) throws {
        let needed = files.reduce(Int64(0)) { $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
        guard needed <= available else { throw AIMPSkinImportError.noRoom(needed: needed, available: available) }
    }

    /// A copy being committed is a skin when it loads.
    @Sendable private static func validate(_ url: URL) async throws { _ = try await AIMPSkinLoader.load(file: url) }

    /// The skins of a zip, flattened into `directory` by file name, through `SkinZipExtraction` with
    /// AIMP's limits. A name is one skin, whatever its extension or folder in the zip: the first entry
    /// of a name is taken, so no skin is written, or installed, twice. A bound past `entryBytes` is
    /// `AM0002`, any other rejection `AM0012`. Off the main thread; a zip that fails a check part-way
    /// can leave files in `directory`, which the caller discards.
    static func unzipSkins(_ zip: URL, into directory: URL, limits: SkinZipLimits = .aimpSkins) throws -> [URL] {
        let archive = try Archive(url: zip, accessMode: .read)
        var names = Set<String>()
        do {
            return try SkinZipExtraction.extract(archive, limits: limits) { entry in
                let name = (entry.path as NSString).lastPathComponent
                let stem = (name as NSString).deletingPathExtension.lowercased()
                guard entry.type == .file, !name.hasPrefix("."), fileExtensions.contains((name as NSString).pathExtension.lowercased()),
                      names.insert(stem).inserted else { return nil }
                return directory.appendingPathComponent(name)
            }
        } catch let rejection as SkinZipExtraction.Rejection {
            throw try finding(rejection)
        }
    }

    /// AIMP's finding for a rejected zip; a failure that is not a bound is rethrown as it came.
    static func finding(_ rejection: SkinZipExtraction.Rejection) throws -> AIMPSkinFinding {
        switch rejection {
        case let .tooManyEntries(limit):
            return AIMPSkinFinding(.zipRejected, "More than \(limit) entries.")
        case let .entryTooLarge(path, bytes, limit):
            return AIMPSkinFinding(.fileTooLarge, "'\(path)' expands to \(bytes) bytes, more than \(limit).")
        case let .totalTooLarge(limit):
            return AIMPSkinFinding(.zipRejected, "The zip's skins expand past \(limit) bytes.")
        case let .compressionRatio(path, ratio, limit):
            return AIMPSkinFinding(.zipRejected, "'\(path)' expands \(ratio):1, past \(limit):1.")
        case let .inflatesPastDeclaredSize(path):
            // Its declared size is a lie: the entry fails its size check (`zipRejected`), not a size bound.
            return AIMPSkinFinding(.zipRejected, "'\(path)' inflates past its declared size.")
        case let .failsCRCOrSize(path):
            return AIMPSkinFinding(.zipRejected, "'\(path)' fails its CRC or size check.")
        case let .unpackFailed(_, underlying):
            throw underlying
        }
    }
}
