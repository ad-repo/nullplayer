import Foundation
import ZIPFoundation

/// A loading failure, by the decision record's stable code (`docs/plexamp/phase-0-decision-record.md`
/// § *Loading limits*).
struct PlexampSkinLoadError: Error, CustomStringConvertible {
    var code: String
    var message: String
    var description: String { "\(code): \(message)" }
}

/// A skin as it was opened: its `skin.json`, and the package its pictures, fonts and sounds come from.
struct PlexampSkinPackage {
    var url: URL
    var name: String
    var json: [String: Any]
    /// The package's root, when it has one (a folder, or a bundle unpacked); nil for a bare `skin.json`.
    var root: URL?

    /// A file the skin names by its path inside the package (`pictures/key.png`), held to the package
    /// and to `limit` bytes (PLX0005, PLX0006). Nil when it is missing; a warning is the caller's.
    func file(_ path: String, limit: Int) throws -> Data? {
        guard let root else { return nil }
        let components = path.split(separator: "/").map(String.init)
        guard !path.hasPrefix("/"), !path.contains("\\"), !components.contains(".."), !components.isEmpty else {
            throw PlexampSkinLoadError(code: "PLX0006", message: "'\(path)' would reach outside the skin")
        }
        let url = components.reduce(root) { $0.appendingPathComponent($1) }
        let values = try? url.resourceValues(forKeys: [.isSymbolicLinkKey, .fileSizeKey, .isRegularFileKey])
        guard values?.isRegularFile == true else { return nil }
        guard values?.isSymbolicLink != true else {
            throw PlexampSkinLoadError(code: "PLX0006", message: "'\(path)' is a link")
        }
        guard (values?.fileSize ?? 0) <= limit else {
            throw PlexampSkinLoadError(code: "PLX0005", message: "'\(path)' is over \(limit) bytes")
        }
        return try Data(contentsOf: url)
    }

    var shaders: [String: String] { (json["shaders"] as? [String: String]) ?? [:] }
}

enum PlexampSkinLoader {
    static let extensions: Set<String> = ["plexampskin", "json"]

    static let zipLimits = SkinZipLimits(entries: 256, totalBytes: 64 * 1_024 * 1_024, entryBytes: 32 * 1_024 * 1_024,
                                         ratio: 100, ratioFloorBytes: 1_024 * 1_024)
    static let archiveBytes = 32 * 1_024 * 1_024
    static let jsonBytes = 4 * 1_024 * 1_024
    static let sourceBytes = 512 * 1_024

    /// Opens a `.plexampskin`, a `skin.json` or a skin folder. A bundle is unpacked into
    /// `unpackRoot` (a folder the caller owns and discards). Off the main thread.
    static func load(_ url: URL, unpackRoot: URL? = nil) throws -> PlexampSkinPackage {
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder) else {
            throw PlexampSkinLoadError(code: "PLX0002", message: "'\(url.lastPathComponent)' doesn't exist")
        }
        if isFolder.boolValue { return try loadFolder(url, source: url) }
        if url.pathExtension.lowercased() == "json" {
            var package = try loadFolder(url.deletingLastPathComponent(), source: url, jsonURL: url)
            if url.lastPathComponent.lowercased() != "skin.json" { package.root = nil }
            return package
        }
        let destination = unpackRoot ?? FileManager.default.temporaryDirectory
            .appendingPathComponent("PlexampSkin-\(UUID().uuidString)", isDirectory: true)
        try unpack(url, into: destination)
        return try loadFolder(try skinFolder(in: destination), source: url)
    }

    private static func loadFolder(_ folder: URL, source: URL, jsonURL: URL? = nil) throws -> PlexampSkinPackage {
        let jsonURL = jsonURL ?? folder.appendingPathComponent("skin.json")
        let size = (try? jsonURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size > 0, size <= jsonBytes else {
            throw PlexampSkinLoadError(code: "PLX0002", message: "skin.json is missing or over \(jsonBytes) bytes")
        }
        let data = try Data(contentsOf: jsonURL)
        guard var json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], json["root"] is [String: Any] else {
            throw PlexampSkinLoadError(code: "PLX0002", message: "skin.json isn't a skin: an object with a root")
        }
        var package = PlexampSkinPackage(url: source, name: (json["name"] as? String) ?? source.deletingPathExtension().lastPathComponent,
                                         json: json, root: folder)
        // A shader in `shaders/<name>.sksl`; an inline one wins (skins.md § *Skin files*).
        var shaders = (json["shaders"] as? [String: String]) ?? [:]
        let shaderFolder = folder.appendingPathComponent("shaders")
        if jsonURL.lastPathComponent.lowercased() == "skin.json",
           let files = try? FileManager.default.contentsOfDirectory(at: shaderFolder, includingPropertiesForKeys: nil) {
            for file in files where file.pathExtension.lowercased() == "sksl" {
                let name = file.deletingPathExtension().lastPathComponent
                guard shaders[name] == nil, let text = try package.file("shaders/\(file.lastPathComponent)", limit: sourceBytes) else { continue }
                shaders[name] = String(decoding: text, as: UTF8.self)
            }
        }
        for (name, text) in shaders where text.utf8.count > sourceBytes {
            throw PlexampSkinLoadError(code: "PLX0004", message: "shader '\(name)' is over \(sourceBytes) bytes")
        }
        for key in ["program", "library"] where ((json[key] as? String)?.utf8.count ?? 0) > sourceBytes {
            throw PlexampSkinLoadError(code: "PLX0004", message: "\(key) is over \(sourceBytes) bytes")
        }
        json["shaders"] = shaders
        package.json = json
        return package
    }

    private static func unpack(_ zip: URL, into destination: URL) throws {
        let size = (try? zip.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size <= archiveBytes else {
            throw PlexampSkinLoadError(code: "PLX0001", message: "the bundle is over \(archiveBytes) bytes")
        }
        let archive: Archive
        do {
            archive = try Archive(url: zip, accessMode: .read)
        } catch {
            throw PlexampSkinLoadError(code: "PLX0001", message: "'\(zip.lastPathComponent)' isn't a readable zip")
        }
        do {
            _ = try SkinZipExtraction.extract(archive, limits: zipLimits) { entry in
                guard !entry.path.hasPrefix("__MACOSX/") else { return nil }
                guard entry.type != .symlink else {
                    throw PlexampSkinLoadError(code: "PLX0006", message: "'\(entry.path)' is a link")
                }
                let components = entry.path.split(separator: "/").map(String.init)
                guard !entry.path.hasPrefix("/"), !entry.path.contains("\\"), !components.contains(".."), !components.isEmpty else {
                    throw PlexampSkinLoadError(code: "PLX0006", message: "'\(entry.path)' would land outside the skin")
                }
                guard entry.type == .file else { return nil }
                return components.reduce(destination) { $0.appendingPathComponent($1) }
            }
        } catch let rejection as SkinZipExtraction.Rejection {
            throw PlexampSkinLoadError(code: "PLX0001", message: "the bundle is refused: \(rejection)")
        }
    }

    /// `skin.json` at the bundle's top, or in its one folder.
    private static func skinFolder(in root: URL) throws -> URL {
        if FileManager.default.fileExists(atPath: root.appendingPathComponent("skin.json").path) { return root }
        let children = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        if let only = children.first(where: { FileManager.default.fileExists(atPath: $0.appendingPathComponent("skin.json").path) }) {
            return only
        }
        throw PlexampSkinLoadError(code: "PLX0002", message: "the bundle holds no skin.json")
    }
}
