import Foundation

/// The installed-skins folder and the selection preference (`SkinFileCatalogue`). A skin is one file,
/// a `.plexampskin` bundle or a bare `skin.json` (`plexamp-skin-guide/reference/format.md`
/// § *Containers*), loaded, expanded and compiled off the main thread as it is committed.
struct PlexampSkinImporter: SkinFileCatalogue {
    static let family = "Plexamp"
    static let fileExtensions = ["plexampskin", "json"]

    let folder: SkinInstallFolder
    let selection: SkinSelection

    init(directoryURL: URL? = nil, defaults: UserDefaults = .standard, fileManager: FileManager = .default) {
        selection = SkinSelection(key: "plexampSkinName", defaults: defaults)
        folder = SkinInstallFolder("PlexampSkins", at: directoryURL, fileManager: fileManager)
    }

    /// Installs a skin, replacing one of the same name, and selects it unless the caller has
    /// cancelled it, as a newer pick does: the install is kept, the selection is not written.
    @discardableResult
    func importSkin(from source: URL) async throws -> InstalledSkinFile {
        let installed = try await Task.detached(priority: .userInitiated) { [folder] in
            try await Self.install(source, into: folder) { _ = try PlexampSkin(url: $0) }
        }.value
        try Task.checkCancellation()
        selection.select(installed.name)
        return installed
    }
}
