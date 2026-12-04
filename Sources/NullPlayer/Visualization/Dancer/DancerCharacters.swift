import AppKit
import CDancerCore

/// The dancer's characters (skills/dancer): folders of `Dancer/models` in the bundle, and the person's
/// own in Application Support - added from an FBX or GLB, or downloaded from Microsoft Rocketbox - both
/// made by the C core's converter (`DancerCore_convert`). A character is named by its folder.
enum DancerCharacters {
    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    static var bundledDirectory: URL? {
        BundleHelper.url(forResource: "Dancer", withExtension: nil)?.appendingPathComponent("models")
    }

    static var userDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("NullPlayer/Dancer/models", isDirectory: true)
    }

    /// Every character: (folder, label), by label. A user folder of a bundled name hides the bundled one.
    static func all() -> [(folder: String, label: String)] {
        let folders = [bundledDirectory, userDirectory].compactMap { $0 }.flatMap { directory in
            ((try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? [])
                .filter(\.hasDirectoryPath).map(\.lastPathComponent)
        }
        return Set(folders).map { ($0, label($0)) }.sorted { $0.label < $1.label }
    }

    /// The models directory that holds `folder`, the user's first; nil when neither does.
    static func directory(of folder: String) -> URL? {
        [userDirectory, bundledDirectory].compactMap { $0 }.first {
            FileManager.default.fileExists(atPath: $0.appendingPathComponent(folder).path)
        }
    }

    static func label(_ name: String) -> String {
        name.replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ").capitalized
    }

    // MARK: - Adding (background threads)

    /// Converts `file` (.fbx or .glb) into a new folder of the user's; returns the folder and any warning.
    static func add(_ file: URL) throws -> (folder: String, warning: String?) {
        let base = folderName(file.deletingPathExtension().lastPathComponent)
        var folder = base
        var n = 2
        while directory(of: folder) != nil { folder = "\(base)-\(n)"; n += 1 }
        return (folder, try convert(file, into: folder))
    }

    /// The Rocketbox avatars the app can fetch, as `Assets/Avatars` paths ("Adults/Female_Adult_01").
    static func rocketboxAvatars() -> [String] {
        guard let url = BundleHelper.url(forResource: "Dancer", withExtension: nil)?.appendingPathComponent("rocketbox.txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return text.split(separator: "\n").map(String.init).filter { !$0.hasPrefix("#") && !$0.isEmpty }
    }

    static func rocketboxFolder(_ path: String) -> String {
        "rocketbox-" + folderName((path as NSString).lastPathComponent)
    }

    /// Downloads one Rocketbox avatar's FBX and the color maps it names (about 40 MB) from Microsoft's
    /// repository, converts it into the user's folder with Rocketbox's MIT licence, and returns the folder.
    static func downloadRocketbox(_ path: String) async throws -> String {
        let name = (path as NSString).lastPathComponent
        guard let base = URL(string: "https://raw.githubusercontent.com/microsoft/Microsoft-Rocketbox/master/Assets/Avatars/\(path)/")
        else { throw Failure(message: "\(path) is not a Rocketbox avatar") }
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("dancer-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        try FileManager.default.createDirectory(at: temp.appendingPathComponent("Textures"), withIntermediateDirectories: true)
        let fbx = temp.appendingPathComponent("\(name).fbx")
        try await fetch(base.appendingPathComponent("Export/\(name).fbx"), to: fbx)
        var list = [CChar](repeating: 0, count: 4096)
        guard DancerCore_fbxTextureFiles(fbx.path, &list, list.count) == 1 else {
            throw Failure(message: "the downloaded \(name).fbx could not be read")
        }
        for file in String(cString: list).split(separator: "\n").map(String.init) {
            // A missing map leaves its cell the material's color; the character still dances.
            do { try await fetch(base.appendingPathComponent("Textures/\(file)"), to: temp.appendingPathComponent("Textures/\(file)")) }
            catch { NSLog("Dancer: %@: %@", file, error.localizedDescription) }
        }
        let folder = rocketboxFolder(path)
        _ = try convert(fbx, into: folder)
        if let licence = bundledDirectory?.appendingPathComponent("rocketbox-male-adult-01/LICENSE.txt") {
            try? FileManager.default.copyItem(at: licence, to: userDirectory.appendingPathComponent("\(folder)/LICENSE.txt"))
        }
        return folder
    }

    private static func fetch(_ url: URL, to destination: URL) async throws {
        let (file, response) = try await URLSession.shared.download(from: url)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw Failure(message: "\(url.lastPathComponent): HTTP \(status)") }
        try FileManager.default.moveItem(at: file, to: destination)
    }

    private static func convert(_ file: URL, into folder: String) throws -> String? {
        var note = [CChar](repeating: 0, count: 512)
        let out = userDirectory.appendingPathComponent(folder)
        guard DancerCore_convert(file.path, out.path, folder, 1024, &note, note.count) == 1 else {
            throw Failure(message: String(cString: note))
        }
        let warning = String(cString: note)
        return warning.isEmpty ? nil : warning
    }

    private static func folderName(_ name: String) -> String {
        let kept = name.lowercased().map { $0.isLetter || $0.isNumber ? $0 : "-" }
        return String(kept).split(separator: "-").joined(separator: "-")
    }

    // MARK: - Menu (main thread)

    struct Entry {
        let title: String
        let value: Any
        var state: NSControl.StateValue = .off
        var enabled = true
    }

    /// Menu items grouped by their title's first word (Business, Female, Rocketbox...), each group a
    /// submenu whose items drop that word; a group of one stays a plain item.
    static func grouped(_ entries: [Entry], action: Selector, target: AnyObject) -> [NSMenuItem] {
        let groups = Dictionary(grouping: entries) { String($0.title.split(separator: " ").first ?? "") }
        return groups.keys.sorted().map { group in
            let members = groups[group] ?? []
            func item(_ e: Entry, title: String) -> NSMenuItem {
                let item = NSMenuItem(title: title, action: e.enabled ? action : nil, keyEquivalent: "")
                item.target = target
                item.representedObject = e.value
                item.state = e.state
                return item
            }
            guard members.count > 1 else { return item(members[0], title: members[0].title) }
            let submenu = NSMenu()
            for e in members {
                let rest = e.title.split(separator: " ").dropFirst().joined(separator: " ")
                submenu.addItem(item(e, title: rest.isEmpty ? e.title : rest))
            }
            let groupItem = NSMenuItem(title: group, action: nil, keyEquivalent: "")
            groupItem.submenu = submenu
            groupItem.state = members.contains { $0.state == .on } ? .mixed : .off
            return groupItem
        }
    }
}
