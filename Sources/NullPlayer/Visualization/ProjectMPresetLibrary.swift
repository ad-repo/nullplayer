import Foundation

/// What one scan of the preset folders found. Every disk read behind ProjectM's preset list — the
/// crash sentinel, the bundled folder, the user's presets folder, the `Textures` check and the `.milk`
/// walk — happens in `make()`, which never runs on the main thread: the user's folder can be huge.
struct ProjectMPresetScan: Sendable {
    let presets: [String]       // sorted, crash-blacklisted presets left out
    let texturePaths: [String]
    let bundledCount: Int
    let userCount: Int

    static func make() -> ProjectMPresetScan {
        dispatchPrecondition(condition: .notOnQueue(.main))
        // Before the walk, so a preset that crashed the last run is blacklisted out of it.
        ProjectMWrapper.checkAndHandlePreviousCrash()
        let userFolder = ProjectMWrapper.userPresetsFolder.path
        let bundled = ProjectMWrapper.bundledPresetsPath.map(milkFiles) ?? []
        let user = milkFiles(in: userFolder)  // a folder not made yet walks to nothing
        var texturePaths = [ProjectMWrapper.bundledTexturesPath].compactMap { $0 }
        let userTextures = (userFolder as NSString).appendingPathComponent("Textures")
        if FileManager.default.fileExists(atPath: userTextures) { texturePaths.append(userTextures) }
        NSLog("ProjectMPresetLibrary: Scanned %d bundled and %d user presets", bundled.count, user.count)
        return ProjectMPresetScan(presets: (bundled + user).sorted(), texturePaths: texturePaths,
                                  bundledCount: bundled.count, userCount: user.count)
    }

    /// The `.milk` files under `path`, recursively, less the crash-blacklisted ones.
    static func milkFiles(in path: String) -> [String] {
        dispatchPrecondition(condition: .notOnQueue(.main))
        guard let enumerator = FileManager.default.enumerator(
            at: URL(fileURLWithPath: path), includingPropertiesForKeys: [.isRegularFileKey]) else { return [] }
        let blacklist = ProjectMWrapper.crashedPresetPaths
        var found: [String] = []
        while let url = enumerator.nextObject() as? URL {
            guard url.pathExtension.lowercased() == "milk" else { continue }
            if blacklist.contains(url.path) {
                NSLog("ProjectMPresetLibrary: Skipping blacklisted preset (crashed on previous render): %@", url.lastPathComponent)
            } else {
                found.append(url.path)
            }
        }
        return found
    }
}

/// The one owner of ProjectM's preset list. The bundled folder, the user's presets folder and the crash
/// blacklist are app-wide, so they are scanned once, on one serial queue, and every engine applies
/// the published scan (`didChangeNotification`): a folder change walks the folder once, however many
/// views run ProjectM (the Visualizations window, a skin's window, the Viz Cube's faces).
/// Its menu items and actions are in `ProjectMPresetLibrary+Menu.swift`.
final class ProjectMPresetLibrary: NSObject {
    static let shared = ProjectMPresetLibrary()

    /// Posted on main, `object` the library, when a scan lands: read `scan`.
    static let didChangeNotification = Notification.Name("ProjectMPresetLibraryDidChange")

    /// The latest scan to land (main thread); nil until the first one does.
    private(set) var scan: ProjectMPresetScan?

    private let queue = DispatchQueue(label: "ProjectMPresetLibrary.scan", qos: .userInitiated)
    private var didStartFirstScan = false  // main thread

    /// Starts the launch scan the first time an engine asks; later engines start from `scan`.
    func scanIfNeeded() {
        dispatchPrecondition(condition: .onQueue(.main))
        guard !didStartFirstScan else { return }
        didStartFirstScan = true
        _ = ProjectMPresetRatingsStore.shared  // its off-main load starts beside the first scan, ahead of the first menu
        rescan()
    }

    /// Rescans on the queue, after `prepare` (disk work that must land first, such as clearing the
    /// blacklist), then publishes on main and calls `completion`. Scans run in order, so the newest
    /// lands last.
    func rescan(prepare: (@Sendable () -> Void)? = nil,
                completion: (@MainActor (ProjectMPresetScan) -> Void)? = nil) {
        queue.async { [self] in
            prepare?()
            publish(ProjectMPresetScan.make(), completion: completion)
        }
    }

    private func publish(_ scan: ProjectMPresetScan, completion: (@MainActor (ProjectMPresetScan) -> Void)?) {
        dispatchPrecondition(condition: .onQueue(queue))
        DispatchQueue.main.async { [self] in
            self.scan = scan
            NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
            MainActor.assumeIsolated { completion?(scan) }
        }
    }
}
