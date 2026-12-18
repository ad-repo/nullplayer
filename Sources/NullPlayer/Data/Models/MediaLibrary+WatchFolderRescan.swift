import Foundation

extension MediaLibrary {
    /// The watch-folder monitor's rescan, on main: the changed folders, with the cleanup limited to
    /// them. Returns false while a scan runs, so the monitor tries again.
    static func rescanChangedFolders(_ folders: [URL]) -> Bool {
        let library = shared
        guard !library.isScanning else { return false }
        library.importMedia(urls: folders, recursiveDirectories: true, includeVideo: true, isLibraryScan: true,
                            cleanMissingFolderPaths: folders.map(\.path))
        return true
    }
}
