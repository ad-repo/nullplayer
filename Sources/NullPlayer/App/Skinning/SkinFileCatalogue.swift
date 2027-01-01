import Foundation

/// An installed skin of a family whose skin is one file.
struct InstalledSkinFile: Hashable {
    /// The file name without its extension.
    let name: String
    let url: URL
}

enum SkinFileCatalogueError: LocalizedError {
    case selectionMissing(family: String, name: String)
    case notInstalled(family: String, name: String)

    var errorDescription: String? {
        switch self {
        case let .selectionMissing(family, name):
            return "The selected \(family) skin “\(name)” is no longer installed. Load it again or choose another skin."
        case let .notInstalled(family, name):
            return "No \(family) skin named “\(name)” is installed."
        }
    }
}

/// A family whose skin is one file (Sonique's `.sgf`): its installed-skins folder, by name, and the
/// selection preference. A name is one skin, whatever its extension: of two files with one name, the
/// first of `fileExtensions` is the skin, removing the skin removes both, and installing one under
/// another extension replaces the skin of that name. The family keeps its own loader check and naming
/// of what it imports; `install` commits one file through `SkinInstallFolder`. Its `folder`,
/// `selection` and `removeSkin(named:)` are what the Skins menu asks of it (`SkinFileImporting`).
protocol SkinFileCatalogue: SkinFileImporting {
    /// The family as its messages name it ("Sonique").
    static var family: String { get }
    /// A skin file's extensions, lowercased, the one a name prefers first.
    static var fileExtensions: [String] { get }
}

extension SkinFileCatalogue {
    func installedSkins() -> [InstalledSkinFile] {
        Self.skinFilesByName(in: folder).values.compactMap { files in
            files.first.map { InstalledSkinFile(name: $0.deletingPathExtension().lastPathComponent, url: $0) }
        }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// The installed skin of that name; a name that is not a plain visible file name never resolves
    /// outside the directory.
    func skin(named name: String) -> InstalledSkinFile? {
        guard !name.isEmpty, !name.contains("/"), !name.hasPrefix(".") else { return nil }
        return installedSkins().first { $0.name == name }
    }

    /// The selected skin's file, nil when nothing is selected; throws when the selection is gone.
    func selectedSkinURL() throws -> URL? {
        guard let name = selection.name, !name.isEmpty else { return nil }
        guard let skin = skin(named: name) else { throw SkinFileCatalogueError.selectionMissing(family: Self.family, name: name) }
        return skin.url
    }

    /// Deletes an installed skin, every file of its name, off the main thread, all or none (`removeAll`).
    /// Removing the selected one clears the selection; returns whether it did.
    @discardableResult @MainActor
    func removeSkin(named name: String) async throws -> Bool {
        guard let skin = skin(named: name) else { throw SkinFileCatalogueError.notInstalled(family: Self.family, name: name) }
        let files = Self.skinFiles(named: skin.name, in: folder)
        let folder = folder
        try await Task.detached(priority: .userInitiated) { try folder.removeAll(files) }.value
        return selection.forget(name)
    }

    /// Installs `file` under its own name, replacing the skin of that name, once `validate` passes the
    /// copy being committed. Its extension is kept when it is one of the family's, else the first.
    /// Selecting it is the caller's. All or none, as `installAll`: a cleanup that fails puts the
    /// installed skin back.
    static func install(_ file: URL, into folder: SkinInstallFolder,
                        validate: (URL) async throws -> Void) async throws -> InstalledSkinFile {
        try await installAll([file], into: folder, validate: validate)[0]
    }

    /// `install` for several files at once, all or none (a zip's skins): each copy committed is
    /// validated, and none replaces an installed skin until every one has passed. Of several files
    /// with one skin name (`Theme.acs4`, `Theme.acs5`), the first is the skin and the rest are left
    /// out, so the cleanup of one cannot delete another. The other files of each skin's name are
    /// removed in the same all or none: one that must go and will not puts every skin back.
    static func installAll(_ files: [URL], into folder: SkinInstallFolder,
                           validate: (URL) async throws -> Void) async throws -> [InstalledSkinFile] {
        var names = Set<String>()
        // As the folder's volume tells names apart (`nameKey`): on a case-insensitive one `Theme.acs4`
        // and `theme.acs4` are one file.
        let key = nameKey(in: folder)
        let files = files.filter { names.insert(key($0.deletingPathExtension().lastPathComponent)).inserted }
        let skins = files.map { destination(of: $0, in: folder) }
        try await folder.commitAll(zip(files, skins).map { ($0, $1.url, "." + $1.url.pathExtension) }, validate: validate) { setAside in
            for skin in skins { try removeOtherFiles(of: skin, in: folder, setAside: setAside) }
        }
        return skins
    }

    /// Where `file` installs: under its own name, with its extension when that is one of the
    /// family's, else the first.
    private static func destination(of file: URL, in folder: SkinInstallFolder) -> InstalledSkinFile {
        let name = file.deletingPathExtension().lastPathComponent
        let own = file.pathExtension.lowercased()
        let ext = fileExtensions.contains(own) ? own : fileExtensions[0]
        return InstalledSkinFile(name: name, url: folder.url.appendingPathComponent("\(name).\(ext)"))
    }

    /// Removes the files of an installed skin's name other than its own, so the name stays one skin.
    /// One whose extension the name prefers to the skin's would still be the skin, so failing to
    /// remove it fails the install; one it does not prefer is left if it will not go.
    private static func removeOtherFiles(of skin: InstalledSkinFile, in folder: SkinInstallFolder,
                                         setAside: (URL) throws -> Void) throws {
        let files = skinFiles(named: skin.name, in: folder)
        let ownRank = rank(of: skin.url)
        for other in files where !isSameFile(other, skin.url) {
            if rank(of: other) < ownRank { try setAside(other) } else { try? setAside(other) }
        }
    }

    private static func rank(of file: URL) -> Int {
        fileExtensions.firstIndex(of: file.pathExtension.lowercased()) ?? fileExtensions.count
    }

    /// A skin name as the folder's volume tells names apart: on a case-insensitive volume `Theme` and
    /// `theme` are one name, so `theme.acs4` replaces `Theme.acs5`. The volume is asked once, here.
    private static func nameKey(in folder: SkinInstallFolder) -> (String) -> String {
        let caseSensitive = (try? folder.url.resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey]))?
            .volumeSupportsCaseSensitiveNames ?? false
        return caseSensitive ? { $0 } : { $0.lowercased() }
    }

    /// Whether `a` and `b` are one file on disk: on a case-insensitive volume `Deck.SGF` and
    /// `Deck.sgf` are, and the skin just installed under one must not be removed as the other.
    private static func isSameFile(_ a: URL, _ b: URL) -> Bool {
        if a.lastPathComponent == b.lastPathComponent { return true }
        let key = URLResourceKey.fileResourceIdentifierKey
        guard let first = (try? a.resourceValues(forKeys: [key]))?.fileResourceIdentifier,
              let second = (try? b.resourceValues(forKeys: [key]))?.fileResourceIdentifier else { return false }
        return first.isEqual(second)
    }

    /// The visible skin files of one skin name in `folder`, in `fileExtensions` order.
    private static func skinFiles(named name: String, in folder: SkinInstallFolder) -> [URL] {
        skinFilesByName(in: folder)[nameKey(in: folder)(name)] ?? []
    }

    /// The visible skin files in `folder` by skin name (`nameKey`), each name's in `fileExtensions` order.
    private static func skinFilesByName(in folder: SkinInstallFolder) -> [String: [URL]] {
        var ranked: [String: [(rank: Int, url: URL)]] = [:]
        let key = nameKey(in: folder)
        for file in (try? folder.fileManager.contentsOfDirectory(atPath: folder.url.path)) ?? [] where !file.hasPrefix(".") {
            let url = folder.url.appendingPathComponent(file)
            guard let rank = fileExtensions.firstIndex(of: url.pathExtension.lowercased()) else { continue }
            ranked[key(url.deletingPathExtension().lastPathComponent), default: []].append((rank, url))
        }
        return ranked.mapValues { $0.sorted { $0.rank < $1.rank }.map(\.url) }
    }
}
