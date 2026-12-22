import Foundation
import AVFoundation
import AppKit
import SQLite

/// Backing the library up, restoring it, and showing it in Finder.
extension MediaLibrary {
    // MARK: - Backup & Restore

    /// Get the library directory URL
    var libraryDirectory: URL {
        libraryURL.deletingLastPathComponent()
    }
    
    /// Get the backups directory URL
    var backupsDirectory: URL {
        libraryDirectory.appendingPathComponent("Backups", isDirectory: true)
    }
    
    /// Create a backup of the library file
    /// - Parameter customName: Optional custom name for the backup (without extension)
    /// - Returns: URL of the created backup file
    @discardableResult
    func backupLibrary(customName: String? = nil) throws -> URL {
        let fileManager = FileManager.default

        // Ensure backups directory exists
        try fileManager.createDirectory(at: backupsDirectory, withIntermediateDirectories: true)

        // Generate backup filename with timestamp
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let timestamp = dateFormatter.string(from: Date())

        let backupName: String
        if let custom = customName, !custom.isEmpty {
            backupName = "\(custom)_\(timestamp).db"
        } else {
            backupName = "library_backup_\(timestamp).db"
        }

        let backupURL = backupsDirectory.appendingPathComponent(backupName)

        guard fileManager.fileExists(atPath: libraryURL.path) else {
            throw LibraryError.noLibraryFile
        }

        // Checkpoint WAL into main DB file so the backup contains all committed data.
        store.checkpoint()
        try fileManager.copyItem(at: libraryURL, to: backupURL)
        NSLog("MediaLibrary: Library backed up to: %@", backupURL.path)

        return backupURL
    }
    
    /// Restore library from a backup file (.db format)
    /// - Parameter backupURL: URL of the backup file to restore
    func restoreLibrary(from backupURL: URL) throws {
        let fileManager = FileManager.default

        guard fileManager.fileExists(atPath: backupURL.path) else {
            throw LibraryError.backupNotFound
        }

        // Validate: try to open the backup as a SQLite DB
        do {
            _ = try Connection(backupURL.path)
        } catch {
            throw LibraryError.invalidBackupFile
        }

        // Create auto-backup of current library before restoring
        if fileManager.fileExists(atPath: libraryURL.path) {
            _ = try? backupLibrary(customName: "pre_restore_auto_backup")
        }

        // Close DB, replace file, reopen
        store.close()

        if fileManager.fileExists(atPath: libraryURL.path) {
            try fileManager.removeItem(at: libraryURL)
        }
        try fileManager.copyItem(at: backupURL, to: libraryURL)

        store.open()
        loadLibrary()

        notifyChange()
        NSLog("MediaLibrary: Library restored from: %@", backupURL.path)
    }
    
    /// List available backup files
    /// - Returns: Array of backup file URLs sorted by date (newest first)
    func listBackups() -> [URL] {
        let fileManager = FileManager.default

        guard fileManager.fileExists(atPath: backupsDirectory.path) else {
            return []
        }

        do {
            let contents = try fileManager.contentsOfDirectory(at: backupsDirectory, includingPropertiesForKeys: [.creationDateKey])
            return contents
                .filter { $0.pathExtension == "db" }
                .sorted { url1, url2 in
                    let date1 = (try? url1.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? Date.distantPast
                    let date2 = (try? url2.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? Date.distantPast
                    return date1 > date2
                }
        } catch {
            NSLog("MediaLibrary: Failed to list backups: %@", error.localizedDescription)
            return []
        }
    }
    
    /// Delete a backup file
    func deleteBackup(at url: URL) throws {
        try FileManager.default.removeItem(at: url)
    }
    
    /// Show the library directory in Finder
    func showLibraryInFinder() {
        NSWorkspace.shared.selectFile(libraryURL.path, inFileViewerRootedAtPath: libraryDirectory.path)
    }
    
    /// Show the backups directory in Finder
    func showBackupsInFinder() {
        let fileManager = FileManager.default
        try? fileManager.createDirectory(at: backupsDirectory, withIntermediateDirectories: true)
        NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: backupsDirectory.path)
    }
    
}
