import Foundation

/// One skin family's folder of installed skins in Application Support, and the one way a skin gets
/// into it: copied in beside its destination as a hidden `.incoming-<UUID>`, validated as that copy
/// (the bytes that get committed, not the source), then committed with one same-directory move or
/// replace, so a failed import leaves the installed skin untouched. Each family keeps its own file
/// test, loader, naming and selection (WMP's view id, `.wal`'s bundled fallback).
struct SkinInstallFolder {
    let url: URL
    let fileManager: FileManager

    /// `Application Support/NullPlayer/<name>`, unless a test passes its own folder.
    init(_ name: String, at url: URL? = nil, fileManager: FileManager = .default) {
        self.fileManager = fileManager
        self.url = url ?? (fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true))
            .appendingPathComponent("NullPlayer", isDirectory: true)
            .appendingPathComponent(name, isDirectory: true)
    }

    func ensureExists() throws {
        try fileManager.createDirectory(at: url, withIntermediateDirectories: true)
    }

    /// Installs `source` as `destination` inside the folder. `suffix` ends the staging copy's name,
    /// for a loader that reads the extension.
    func commit(_ source: URL, to destination: URL, suffix: String = "",
                validate: (URL) async throws -> Void) async throws {
        let incoming = try stage(source, suffix: suffix)
        defer { try? fileManager.removeItem(at: incoming) }
        try await validate(incoming)
        try place(incoming, at: destination)
    }

    /// Several commits, all or none: every source is copied in and `validate`d as that copy, and only
    /// once all have passed are they placed (an archive of skins: one that fails leaves every
    /// installed skin as it was). Each installed skin a placement replaces is set aside until every
    /// placement has succeeded, and put back if one fails. `targets` pairs each source with its
    /// destination and staging suffix; a destination named twice is a programming error.
    ///
    /// `cleanup` runs once everything is placed, inside the same all or none: each file it hands to
    /// `setAside` is moved out of the way, deleted once `cleanup` returns, and put back with every
    /// replaced skin if it throws (the other files of an installed skin's name).
    func commitAll(_ targets: [(source: URL, destination: URL, suffix: String)],
                   validate: (URL) async throws -> Void,
                   cleanup: (_ setAside: (URL) throws -> Void) async throws -> Void = { _ in }) async throws {
        precondition(Set(targets.map(\.destination.standardizedFileURL)).count == targets.count, "one destination per target")
        var staged: [(incoming: URL, destination: URL)] = []
        defer { for copy in staged { try? fileManager.removeItem(at: copy.incoming) } }
        for target in targets {
            staged.append((try stage(target.source, suffix: target.suffix), target.destination))
            try await validate(staged[staged.count - 1].incoming)
        }
        var placed: [(destination: URL, original: URL?)] = []
        var removed: [(file: URL, aside: URL)] = []
        do {
            for copy in staged {
                var original: URL?
                if fileManager.fileExists(atPath: copy.destination.path) { original = try setAside(copy.destination) }
                placed.append((copy.destination, original))
                try fileManager.moveItem(at: copy.incoming, to: copy.destination)
            }
            try await cleanup { file in removed.append((file, try setAside(file))) }
        } catch {
            for entry in placed.reversed() {
                try? fileManager.removeItem(at: entry.destination)
                if let original = entry.original { try? fileManager.moveItem(at: original, to: entry.destination) }
            }
            for entry in removed.reversed() { try? fileManager.moveItem(at: entry.aside, to: entry.file) }
            throw error
        }
        for entry in placed { if let original = entry.original { try? fileManager.removeItem(at: original) } }
        for entry in removed { try? fileManager.removeItem(at: entry.aside) }
    }

    /// The same commit for a family that validated the source already and imports synchronously.
    func commit(_ source: URL, to destination: URL, suffix: String = "") throws {
        let incoming = try stage(source, suffix: suffix)
        defer { try? fileManager.removeItem(at: incoming) }
        try place(incoming, at: destination)
    }

    /// Deletes an installed skin off the main thread.
    func remove(_ installed: URL) async throws {
        try await Task.detached(priority: .userInitiated) { [fileManager] in
            try fileManager.removeItem(at: installed)
        }.value
    }

    /// Deletes several installed files all or none: each is set aside, then all are deleted; one that
    /// will not move puts the ones already set aside back.
    func removeAll(_ files: [URL]) throws {
        var removed: [(file: URL, aside: URL)] = []
        do {
            for file in files { removed.append((file, try setAside(file))) }
        } catch {
            for entry in removed.reversed() { try? fileManager.moveItem(at: entry.aside, to: entry.file) }
            throw error
        }
        for entry in removed { try? fileManager.removeItem(at: entry.aside) }
    }

    /// Moves `file` out of the way, hidden beside it, and returns where it went.
    private func setAside(_ file: URL) throws -> URL {
        let aside = url.appendingPathComponent(".replaced-\(UUID().uuidString)")
        try fileManager.moveItem(at: file, to: aside)
        return aside
    }

    private func stage(_ source: URL, suffix: String) throws -> URL {
        try ensureExists()
        let incoming = url.appendingPathComponent(".incoming-\(UUID().uuidString)\(suffix)")
        try fileManager.copyItem(at: source, to: incoming)
        return incoming
    }

    private func place(_ incoming: URL, at destination: URL) throws {
        if fileManager.fileExists(atPath: destination.path) {
            _ = try fileManager.replaceItemAt(destination, withItemAt: incoming, backupItemName: nil, options: [])
        } else {
            try fileManager.moveItem(at: incoming, to: destination)
        }
    }
}
