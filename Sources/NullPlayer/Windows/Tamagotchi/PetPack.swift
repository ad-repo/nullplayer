import AppKit
import ImageIO
import ZIPFoundation

/// What a pet can be seen doing: the rows of a Codex pet's sheet.
enum PetAnimation: Int, CaseIterable {
    case idle, runningRight, runningLeft, waving, jumping, failed, waiting, running, review

    /// The most frames its row holds, and how long one round takes.
    var frames: Int { [6, 8, 8, 4, 5, 8, 6, 6, 6][rawValue] }
    var duration: TimeInterval { [1.1, 1.06, 1.06, 0.7, 0.84, 1.22, 1.01, 0.82, 1.03][rawValue] }
}

/// How a pet looks: a folder in the Codex pet format, `pet.json` beside a sheet of 8 columns and 9 rows (11 in
/// version 2, whose last two are not used) of 192x208 cells, or the same scaled.
struct PetPack {
    struct Failure: LocalizedError, Equatable {
        let message: String
        var errorDescription: String? { message }
    }

    private struct Manifest: Decodable {
        let displayName: String?
        let spritesheetPath: String?
    }

    static let cell = CGSize(width: 192, height: 208)
    private static let columns = 8
    private static let largestScale = 4

    let name: String
    let sheet: URL
    private let animations: [PetAnimation: [CGImage]]

    func frames(_ animation: PetAnimation) -> [CGImage] { animations[animation] ?? animations[.idle] ?? [] }

    init(folder: URL) throws {
        let found = try Self.files(in: folder)
        name = found.name
        sheet = found.sheet
        guard let source = CGImageSourceCreateWithURL(sheet as CFURL, nil),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Int, let height = info[kCGImagePropertyPixelHeight] as? Int
        else { throw Failure(message: "its sprite sheet is not an image") }
        // By its size alone, before any pixel is decoded.
        guard let rows = Self.rows(width: width, height: height) else {
            throw Failure(message: "its sprite sheet is \(width)×\(height); a pet's is 1536×1872 or 1536×2288")
        }
        guard let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw Failure(message: "its sprite sheet could not be read") }
        let size = CGSize(width: width / Self.columns, height: height / rows)
        var animations: [PetAnimation: [CGImage]] = [:]
        for animation in PetAnimation.allCases {
            var frames = (0..<animation.frames).compactMap {
                image.cropping(to: CGRect(origin: CGPoint(x: CGFloat($0) * size.width, y: CGFloat(animation.rawValue) * size.height), size: size))
            }
            // A row may be shorter than the format allows.
            while let last = frames.last, last.isClear { frames.removeLast() }
            if !frames.isEmpty { animations[animation] = frames }
        }
        guard animations[.idle] != nil else { throw Failure(message: "its sprite sheet has no idle animation") }
        self.animations = animations
    }

    /// 9 or 11, or nil for a sheet of the wrong shape or an unreasonable size.
    static func rows(width: Int, height: Int) -> Int? {
        guard width > 0, height > 0, width <= columns * Int(cell.width) * largestScale else { return nil }
        return [9, 11].first {
            width % columns == 0 && height % $0 == 0 && width / columns * Int(cell.height) == height / $0 * Int(cell.width)
        }
    }

    /// The pet's name and its sheet, which must lie in its own folder.
    private static func files(in folder: URL) throws -> (name: String, sheet: URL) {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("pet.json")) else { throw Failure(message: "it has no pet.json") }
        guard let manifest = try? JSONDecoder().decode(Manifest.self, from: data) else { throw Failure(message: "its pet.json could not be read") }
        let root = folder.resolvingSymlinksInPath().standardizedFileURL.path + "/"
        for path in manifest.spritesheetPath.map({ [$0] }) ?? ["spritesheet.webp", "spritesheet.png"] {
            let sheet = folder.appendingPathComponent(path).resolvingSymlinksInPath().standardizedFileURL
            guard sheet.path.hasPrefix(root) else { throw Failure(message: "its pet.json names a file outside its folder") }
            if FileManager.default.fileExists(atPath: sheet.path) { return (manifest.displayName ?? folder.lastPathComponent, sheet) }
        }
        throw Failure(message: "its sprite sheet is missing")
    }
}

// MARK: - The user's pets

extension PetPack {
    static var userDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("NullPlayer/Pets", isDirectory: true)
    }

    static func bundled(_ name: String) -> URL? {
        BundleHelper.url(forResource: "Pets", withExtension: nil)?.appendingPathComponent(name)
    }

    /// The pets the user has added, by name: (folder, name).
    static func added(in directory: URL = userDirectory) -> [(folder: String, name: String)] {
        folders(under: directory, depth: 1).compactMap { folder in
            (try? files(in: folder)).map { (folder.lastPathComponent, $0.name) }
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private static let zipLimits = SkinZipLimits(entries: 2000, totalBytes: 256 << 20, entryBytes: 64 << 20, ratio: 200, ratioFloorBytes: 8 << 20)
    private static let folderPetLimit = 50

    private static func bytes(under folder: URL) -> Int {
        let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.fileSizeKey])?.allObjects as? [URL] ?? []
        return files.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) }
    }

    /// Copies the pets in `source`, a pet's folder or a zip of one or more, into `directory`; returns their folders.
    static func add(_ source: URL, to directory: URL = userDirectory) throws -> [String] {
        let manager = FileManager.default
        var isFolder: ObjCBool = false
        guard manager.fileExists(atPath: source.path, isDirectory: &isFolder) else { throw Failure(message: "it is not there") }
        if isFolder.boolValue {
            let pets = folders(under: source, depth: 2)
            // A folder has no archive limits: every pet's sheet is decoded and held until the copy, so it gets the zip's byte budget and a pet count.
            guard pets.count <= folderPetLimit, pets.reduce(0, { $0 + bytes(under: $1) }) <= zipLimits.totalBytes else {
                throw Failure(message: "the folder holds more than \(folderPetLimit) pets or is too large")
            }
            return try add(folders: pets, to: directory)
        }

        let unpacked = manager.temporaryDirectory.appendingPathComponent("pet-\(UUID().uuidString)", isDirectory: true)
        defer { try? manager.removeItem(at: unpacked) }
        guard let archive = try? Archive(url: source, accessMode: .read) else { throw Failure(message: "it is not a zip") }
        do {
            _ = try SkinZipExtraction.extract(archive, limits: zipLimits) { entry in
                let parts = entry.path.split(separator: "/").map(String.init)
                guard entry.type == .file, !parts.contains("__MACOSX"),
                      ["json", "webp", "png"].contains((entry.path as NSString).pathExtension.lowercased()) else { return nil }
                guard !parts.contains("..") else { throw Failure(message: "it holds a file outside itself") }
                return parts.reduce(unpacked) { $0.appendingPathComponent($1) }
            }
        } catch is SkinZipExtraction.Rejection {
            throw Failure(message: "the zip is damaged or too large")
        }
        return try add(folders: folders(under: unpacked, depth: 3), to: directory,
                       fallbackName: source.deletingPathExtension().lastPathComponent)
    }

    /// `folder` and those under it that hold a `pet.json`.
    private static func folders(under folder: URL, depth: Int) -> [URL] {
        if FileManager.default.fileExists(atPath: folder.appendingPathComponent("pet.json").path) { return [folder] }
        guard depth > 0 else { return [] }
        return ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter(\.hasDirectoryPath).sorted { $0.path < $1.path }.flatMap { folders(under: $0, depth: depth - 1) }
    }

    /// The menu's names for added pets: two pets with one name get their folder after it, so each row's title is its own.
    static func menuTitles(_ pets: [(folder: String, name: String)]) -> [String] {
        let counts = Dictionary(pets.map { ($0.name, 1) }, uniquingKeysWith: +)
        var used: Set<String> = []
        return pets.map { pet in
            let base = counts[pet.name, default: 0] > 1 ? "\(pet.name) (\(pet.folder))" : pet.name
            // A name that already holds a folder suffix can equal another pet's title: a counter keeps every row distinct.
            var title = base, n = 2
            while used.contains(title) { title = "\(base) \(n)"; n += 1 }
            used.insert(title)
            return title
        }
    }

    /// A new folder called `base`, or `base-2`, `base-3`…: made without its parents, so a name another import has just
    /// made fails and is passed over, and no two imports share a folder.
    static func reserveFolder(_ base: String, in directory: URL) throws -> String {
        var name = base, n = 2
        while true {
            do {
                try FileManager.default.createDirectory(at: directory.appendingPathComponent(name, isDirectory: true), withIntermediateDirectories: false)
                return name
            } catch let error as CocoaError where error.code == .fileWriteFileExists {
                name = "\(base)-\(n)"
                n += 1
            }
        }
    }

    private static func add(folders: [URL], to directory: URL, fallbackName: String? = nil) throws -> [String] {
        guard !folders.isEmpty else { throw Failure(message: "it holds no pet.json") }
        // All are read before any is copied, so a bad one leaves nothing behind.
        let packs = try folders.map { ($0, try PetPack(folder: $0)) }
        let manager = FileManager.default
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        var made: [URL] = []
        do {
            return try packs.map { folder, pack in
                let base = folderName(folders.count == 1 ? fallbackName ?? folder.lastPathComponent : folder.lastPathComponent)
                // Reserved before anything is copied in: the folders this import made are its own to remove.
                let name = try reserveFolder(base, in: directory)
                let target = directory.appendingPathComponent(name, isDirectory: true)
                made.append(target)
                // Only the two files that make a pet, under the names the format gives them.
                let sheet = "spritesheet." + pack.sheet.pathExtension.lowercased()
                try manager.copyItem(at: pack.sheet, to: target.appendingPathComponent(sheet))
                try JSONEncoder().encode(["displayName": pack.name, "spritesheetPath": sheet]).write(to: target.appendingPathComponent("pet.json"))
                return name
            }
        } catch {
            // A copy that fails part way leaves no half-imported pet behind.
            made.forEach { try? manager.removeItem(at: $0) }
            throw error
        }
    }

    private static func folderName(_ name: String) -> String {
        let kept = name.lowercased().map { $0.isLetter || $0.isNumber ? $0 : "-" }
        return kept.contains { $0 != "-" } ? String(kept.prefix(60)) : "pet"
    }
}

private extension CGImage {
    /// Nothing to see in it, at a sixteenth of the size.
    var isClear: Bool {
        let w = max(1, width / 4), h = max(1, height / 4)
        var alpha = [UInt8](repeating: 0, count: w * h)
        return alpha.withUnsafeMutableBytes { bytes in
            guard let context = CGContext(data: bytes.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue) else { return false }
            context.draw(self, in: CGRect(x: 0, y: 0, width: w, height: h))
            return bytes.allSatisfy { $0 < 16 }
        }
    }
}
