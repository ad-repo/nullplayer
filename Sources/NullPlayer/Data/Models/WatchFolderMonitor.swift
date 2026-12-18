import CoreServices
import Foundation

/// Watches the library's watch folders with FSEvents, so a file added, changed or removed in
/// Finder or by another app (or by Write Tags to File) reaches the library without a Rescan (#361).
/// A burst of changes rescans the folders it touched once it settles; a scan already running
/// defers it. The rescan is the ordinary incremental one: unchanged files are skipped by their
/// signature, and its cleanup keeps the guard that an unmounted share never empties the library.
final class WatchFolderMonitor {
    private let queue = DispatchQueue(label: "NullPlayer.WatchFolderMonitor")
    private var stream: FSEventStreamRef?
    /// The watch folders' real paths (`MediaLibrary.realPath`): FSEvents reports, and discovery
    /// stores, `/private/tmp/x` for a folder the library names `/tmp/x`.
    private var roots: [String] = []
    /// Advances only when the watched roots change: a rescan queued for the old roots is dropped.
    private var generation = 0
    /// Changed directories not yet rescanned.
    private var pending = Set<String>()
    private let rescan: ([URL]) -> Bool

    /// `rescan` runs on the main thread and returns false when it could not start (a scan is running).
    init(rescan: @escaping ([URL]) -> Bool) {
        self.rescan = rescan
    }

    /// The path with every symlink resolved, as discovery reports files and FSEvents reports
    /// changes: `/tmp/x` is `/private/tmp/x`. Not `MediaLibrary.normalizedPath`, whose
    /// `resolvingSymlinksInPath` maps `/private/tmp` back to `/tmp`, so a folder under such a link
    /// never matched its files.
    static func realPath(_ path: String) -> String {
        guard let resolved = realpath(path, nil) else { return path }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    /// Watches exactly `folders` from now on; the stream is running when this returns.
    func watch(_ folders: [URL]) {
        queue.sync { [self] in
            if let stream {
                FSEventStreamStop(stream)
                FSEventStreamInvalidate(stream)
                FSEventStreamRelease(stream)
                self.stream = nil
            }
            let newRoots = folders.map { Self.realPath($0.path) }
            if newRoots != roots { generation += 1 }
            roots = newRoots
            guard !roots.isEmpty else { return }
            var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                               retain: nil, release: nil, copyDescription: nil)
            let callback: FSEventStreamCallback = { _, info, _, paths, _, _ in
                guard let info else { return }
                let monitor = Unmanaged<WatchFolderMonitor>.fromOpaque(info).takeUnretainedValue()
                monitor.changed(Unmanaged<CFArray>.fromOpaque(paths).takeUnretainedValue() as? [String] ?? [])
            }
            // 3 s latency: a Finder copy of an album arrives as one burst, not one scan per file.
            guard let created = FSEventStreamCreate(nil, callback, &context, roots as CFArray,
                                                    FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 3.0,
                                                    FSEventStreamCreateFlags(kFSEventStreamCreateFlagUseCFTypes))
            else { return }
            FSEventStreamSetDispatchQueue(created, queue)
            FSEventStreamStart(created)
            stream = created
        }
    }

    /// On `queue`.
    private func changed(_ paths: [String]) {
        pending.formUnion(paths.compactMap(folderToScan))
        flush()
    }

    /// The deepest existing directory at or above `path` inside a present watch folder: a deleted
    /// folder's rows are cleaned by rescanning its parent. Nil outside every root, or when the root
    /// itself is gone (an unmounted volume), which the volume-mount rescan handles.
    private func folderToScan(_ path: String) -> String? {
        let trimmed = path.hasSuffix("/") ? String(path.dropLast()) : path
        guard let root = roots.first(where: { trimmed == $0 || trimmed.hasPrefix($0 + "/") }),
              FileManager.default.fileExists(atPath: root) else { return nil }
        var folder = trimmed
        var isDirectory: ObjCBool = false
        while folder != root,
              !(FileManager.default.fileExists(atPath: folder, isDirectory: &isDirectory) && isDirectory.boolValue) {
            folder = (folder as NSString).deletingLastPathComponent
        }
        return folder
    }

    /// On `queue`: rescans the pending folders, dropping any inside another (the scan is
    /// recursive); while a scan runs, tries again in a few seconds.
    private func flush() {
        let folders = pending.filter { folder in !pending.contains { folder.hasPrefix($0 + "/") } }
        guard !folders.isEmpty else { return }
        pending.removeAll()
        let urls = folders.map { URL(fileURLWithPath: $0, isDirectory: true) }
        let batch = generation
        DispatchQueue.main.async { [self] in
            // The roots changed after this batch was queued (a watch folder was removed): its folders
            // may no longer be watched, so they are not rescanned.
            guard queue.sync(execute: { batch == generation }) else { return }
            guard !rescan(urls) else { return }
            queue.asyncAfter(deadline: .now() + 5) { [self] in
                guard batch == generation else { return }
                // Re-resolved now: a root that went away during the wait is dropped, not replayed.
                pending.formUnion(folders.compactMap(folderToScan))
                flush()
            }
        }
    }
}
