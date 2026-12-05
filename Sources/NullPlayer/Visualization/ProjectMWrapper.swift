import Foundation
import OpenGL.GL3

// Import the C projectM library when available
#if canImport(CProjectM)
import CProjectM
#endif

/// Swift wrapper around libprojectM v4 for ProjectM visualization
///
/// This class manages a projectM instance for rendering ProjectM presets
/// with real-time audio visualization.
class ProjectMWrapper: VisualizationEngine {
    
    // MARK: - Types
    
    /// Notification posted when preset changes
    static let presetDidChangeNotification = Notification.Name("ProjectMPresetDidChange")
    
    // MARK: - Properties
    
    #if canImport(CProjectM)
    /// The projectM instance handle
    private var handle: projectm_handle?
    #endif
    
    /// Whether projectM is available (library loaded)
    private(set) var isAvailable: Bool = false

    /// Display name for the visualization engine
    var displayName: String {
        return "ProjectM"
    }

    /// Current viewport dimensions
    private var viewportWidth: Int = 0
    private var viewportHeight: Int = 0
    
    /// List of preset file paths
    private var presetFiles: [String] = []
    
    /// Current preset index
    private var _currentPresetIndex: Int = 0
    
    /// Pending preset index to load on the next render frame (protected by renderLock)
    /// Preset loading requires an active OpenGL context, so it must happen on the
    /// CVDisplayLink render thread where the context is always current.
    private var _pendingPresetIndex: Int? = nil

    /// Texture search paths from the latest scan, applied on the render thread before the next
    /// preset load (protected by renderLock).
    private var _pendingTexturePaths: [String]? = nil

    /// The latest preset scan that landed (main thread). Nil until the first one does.
    private var lastScan: ProjectMPresetScan?

    /// A preset index to select once the first scan lands (main thread): `restoreSelection`.
    private var selectionAfterScan: Int?

    /// Where `reloadPresets` scans, one at a time and in order.
    private let presetScanQueue = DispatchQueue(label: "ProjectMWrapper.presetScan", qos: .userInitiated)
    
    /// Lock for thread-safe PCM updates
    private let pcmLock = NSLock()
    
    /// Lock for thread-safe rendering and preset switching
    private let renderLock = NSLock()
    
    // MARK: - Computed Properties
    
    /// Number of presets in the playlist
    var presetCount: Int {
        return presetFiles.count
    }
    
    /// Currently selected preset index
    var currentPresetIndex: Int {
        return _currentPresetIndex
    }
    
    /// Name of the currently selected preset
    var currentPresetName: String {
        return presetName(at: _currentPresetIndex)
    }
    
    /// Whether the current preset is locked (no auto-switching)
    var isPresetLocked: Bool {
        get {
            #if canImport(CProjectM)
            guard let h = handle else { return false }
            return projectm_get_preset_locked(h)
            #else
            return false
            #endif
        }
        set {
            #if canImport(CProjectM)
            guard let h = handle else { return }
            projectm_set_preset_locked(h, newValue)
            #endif
        }
    }
    
    /// Preset duration in seconds (0 = no auto-switching)
    var presetDuration: Double {
        get {
            #if canImport(CProjectM)
            guard let h = handle else { return 30.0 }
            return projectm_get_preset_duration(h)
            #else
            return 30.0
            #endif
        }
        set {
            #if canImport(CProjectM)
            guard let h = handle else { return }
            projectm_set_preset_duration(h, newValue)
            #endif
        }
    }
    
    /// Soft cut (blend) duration in seconds
    var softCutDuration: Double {
        get {
            #if canImport(CProjectM)
            guard let h = handle else { return 3.0 }
            return projectm_get_soft_cut_duration(h)
            #else
            return 3.0
            #endif
        }
        set {
            #if canImport(CProjectM)
            guard let h = handle else { return }
            projectm_set_soft_cut_duration(h, newValue)
            #endif
        }
    }
    
    /// Whether hard cuts on beats are enabled
    var hardCutEnabled: Bool {
        get {
            #if canImport(CProjectM)
            guard let h = handle else { return true }
            return projectm_get_hard_cut_enabled(h)
            #else
            return true
            #endif
        }
        set {
            #if canImport(CProjectM)
            guard let h = handle else { return }
            projectm_set_hard_cut_enabled(h, newValue)
            #endif
        }
    }
    
    /// Beat sensitivity (0.0-2.0, default 1.0)
    var beatSensitivity: Float {
        get {
            #if canImport(CProjectM)
            guard let h = handle else { return 1.0 }
            return projectm_get_beat_sensitivity(h)
            #else
            return 1.0
            #endif
        }
        set {
            #if canImport(CProjectM)
            guard let h = handle else { return }
            projectm_set_beat_sensitivity(h, max(0, min(2.0, newValue)))
            #endif
        }
    }
    
    // MARK: - Initialization
    
    /// Creates a new projectM wrapper
    /// - Parameters:
    ///   - width: Initial viewport width
    ///   - height: Initial viewport height
    required init(width: Int = 512, height: Int = 512) {
        viewportWidth = width
        viewportHeight = height
        
        #if canImport(CProjectM)
        handle = projectm_create()
        isAvailable = handle != nil
        
        if let h = handle {
            projectm_set_window_size(h, size_t(viewportWidth), size_t(viewportHeight))
            
            // Set reasonable defaults
            // NOTE: Auto-switching is disabled by default to prevent race conditions
            // projectM's internal timer-based switching can cause crashes when it
            // switches presets while we're in the middle of rendering a frame.
            // Users can enable auto-switching via the UI if desired.
            projectm_set_preset_duration(h, 0.0)  // 0 = no auto-switching
            projectm_set_soft_cut_duration(h, 0.0)  // No blending (hard cuts only)
            projectm_set_hard_cut_enabled(h, false)  // No beat-triggered switches
            projectm_set_beat_sensitivity(h, 1.0)
            projectm_set_fps(h, 60)
            projectm_set_aspect_correction(h, true)
            projectm_set_preset_locked(h, true)  // Lock preset to prevent internal switching
            
            NSLog("ProjectMWrapper: Initialized projectM instance (auto-switching disabled for stability)")
        } else {
            NSLog("ProjectMWrapper: Failed to create projectM instance")
        }
        #else
        isAvailable = false
        NSLog("ProjectMWrapper: CProjectM module not available - libprojectM not installed")
        #endif
    }
    
    deinit {
        #if canImport(CProjectM)
        if let h = handle {
            projectm_destroy(h)
        }
        #endif
        // Disarm crash detection on clean teardown (engine switch / window close): no preset
        // is on screen anymore, so a fault elsewhere must not be attributed to one. No file to
        // remove: the sentinel is only written by the signal handler, which then ends the
        // process, and the next launch's scan (`checkAndHandlePreviousCrash`) removes it off main.
        Self.disarmCrashSentinel()
    }
    
    // MARK: - Viewport
    
    /// Updates the viewport size
    /// - Parameters:
    ///   - width: New width in pixels
    ///   - height: New height in pixels
    func setViewportSize(width: Int, height: Int) {
        #if canImport(CProjectM)
        guard let h = handle else { return }
        
        // Non-blocking lock attempt - skip if locked (during preset switch)
        guard renderLock.try() else { return }
        defer { renderLock.unlock() }
        
        // Check inside the lock to avoid race conditions
        guard width != viewportWidth || height != viewportHeight else { return }

        // Don't resize during preset loading or before preset is ready. The size is recorded only
        // once applied, so a resize that lands mid-load is retried on a later frame, not lost.
        guard !_presetLoadInProgress && _presetLoaded && _framesAfterLoad >= framesRequiredAfterLoad else { return }

        viewportWidth = width
        viewportHeight = height
        projectm_set_window_size(h, size_t(width), size_t(height))
        #else
        viewportWidth = width
        viewportHeight = height
        #endif
    }
    
    // MARK: - Audio Input
    
    /// Adds mono PCM audio data for visualization
    /// - Parameters:
    ///   - samples: Array of float samples (-1.0 to 1.0)
    func addPCMMono(_ samples: [Float]) {
        #if canImport(CProjectM)
        guard let h = handle, !samples.isEmpty else { return }
        
        samples.withUnsafeBufferPointer { ptr in
            projectm_pcm_add_float(h, ptr.baseAddress, UInt32(samples.count), PROJECTM_MONO)
        }
        #endif
    }
    
    /// Adds stereo PCM audio data for visualization (interleaved LRLRLR)
    /// - Parameters:
    ///   - samples: Interleaved stereo samples
    ///   - sampleCount: Number of samples per channel
    func addPCMStereo(_ samples: [Float], sampleCount: Int) {
        #if canImport(CProjectM)
        guard let h = handle, !samples.isEmpty else { return }
        
        samples.withUnsafeBufferPointer { ptr in
            projectm_pcm_add_float(h, ptr.baseAddress, UInt32(sampleCount), PROJECTM_STEREO)
        }
        #endif
    }
    
    // MARK: - Rendering
    
    /// Whether a valid preset is currently loaded (thread-safe check)
    var hasValidPreset: Bool {
        renderLock.lock()
        defer { renderLock.unlock() }
        // A pending preset is queued but not yet loaded on the render thread — not ready yet
        guard _pendingPresetIndex == nil else { return false }
        let timeSinceChange = CFAbsoluteTimeGetCurrent() - _lastPresetChangeTime
        return presetCount > 0 && _currentPresetIndex >= 0 && _presetLoaded && !_presetLoadInProgress && _framesAfterLoad >= framesRequiredAfterLoad && timeSinceChange >= minTimeAfterPresetChange
    }
    
    /// Flag indicating a preset has been successfully loaded
    private var _presetLoaded: Bool = false
    
    /// Flag indicating a preset load is currently in progress
    private var _presetLoadInProgress: Bool = false
    
    /// Counter for frames rendered since last preset load
    /// Used to give projectM time to fully initialize internal state
    private var _framesAfterLoad: Int = 0
    
    /// Number of frames to wait after preset load before rendering
    /// This gives projectM time to fully initialize textures and shaders
    private let framesRequiredAfterLoad: Int = 10
    
    /// Timestamp of last preset change (for time-based delay)
    private var _lastPresetChangeTime: CFAbsoluteTime = 0
    
    /// Minimum time (seconds) to wait after preset change before rendering
    /// This ensures textures are fully initialized even if frame timing is inconsistent
    private let minTimeAfterPresetChange: CFAbsoluteTime = 0.25

    /// Minimum time (seconds) between preset changes (rate limiting)
    /// Prevents crashes from rapid clicking by ignoring requests that are too close together
    private let minTimeBetweenPresetChanges: CFAbsoluteTime = 0.35
    
    /// Flag indicating we're currently inside renderFrame
    /// Used to detect and prevent re-entry
    private var _isRendering: Bool = false

    /// Renders a single frame of visualization.
    /// Must be called with a valid OpenGL context active (CVDisplayLink render thread).
    func renderFrame() {
        #if canImport(CProjectM)
        guard let h = handle else { return }
        
        // Non-blocking lock attempt - skip frame if locked (during preset switch)
        // This prevents the CVDisplayLink thread from blocking
        guard renderLock.try() else { return }
        defer { renderLock.unlock() }
        
        // Prevent re-entry (shouldn't happen, but defensive)
        guard !_isRendering else { return }
        _isRendering = true
        defer { _isRendering = false }
        
        // Execute any pending preset load now that we're on the render thread with
        // the OpenGL context current. libprojectM creates shaders and loads textures
        // during preset loading, so the GL context MUST be active on this thread.
        if let texturePaths = _pendingTexturePaths {
            _pendingTexturePaths = nil
            setTexturePaths(texturePaths)
        }
        if let pendingIndex = _pendingPresetIndex {
            _pendingPresetIndex = nil
            
            let path = presetFiles[pendingIndex]
            let name = presetName(at: pendingIndex)
            NSLog("ProjectMWrapper: Loading preset %d on render thread: %@", pendingIndex, name)
            
            _presetLoadInProgress = true

            // Arm the crash-detection sentinel for this preset BEFORE any risky libprojectM
            // call. This records the preset path in a signal-handler-readable buffer and stays
            // armed for the ENTIRE time the preset is displayed. The sentinel FILE is only
            // written from the SIGSEGV/SIGBUS handler, so it materializes only if libprojectM
            // actually faults — during load, the first frame, OR minutes into steady state
            // (e.g. the null-texture deref in FinalComposite::LoadVariables reported in #328,
            // which references a texture that no longer exists long after init). A clean quit,
            // a force quit, or a dev build script's SIGKILL raises no catchable signal, so no
            // sentinel is written and no good preset is ever blacklisted by mistake.
            Self.armCrashSentinel(presetPath: path)

            projectm_load_preset_file(h, path, false)  // Always use hard cut for safety

            // Reset all GL textures after each preset load. libprojectM can free the 3D
            // noise volume texture (sampler_noisevol_hq) when switching to presets that
            // don't reference it, leaving a dangling pointer that crashes the next preset
            // rendering call for any preset that does use it.
            projectm_reset_textures(h)

            _presetLoaded = true
            _presetLoadInProgress = false

            NSLog("ProjectMWrapper: Preset loaded and textures reset on render thread")
            
            // Clear to black this frame and let the warmup period begin
            glViewport(0, 0, GLsizei(viewportWidth), GLsizei(viewportHeight))
            glClearColor(0.0, 0.0, 0.0, 1.0)
            glClear(GLbitfield(GL_COLOR_BUFFER_BIT))
            return
        }
        
        // Don't render until a preset is fully loaded - projectM crashes without one
        guard _presetLoaded && !_presetLoadInProgress else { return }
        
        // Wait for BOTH frame count AND time delay after preset load
        // This gives projectM time to fully initialize shaders and textures
        // Time-based delay handles cases where frame timing is inconsistent
        let timeSinceChange = CFAbsoluteTimeGetCurrent() - _lastPresetChangeTime
        if _framesAfterLoad < framesRequiredAfterLoad || timeSinceChange < minTimeAfterPresetChange {
            _framesAfterLoad += 1
            // Clear to black while waiting
            glViewport(0, 0, GLsizei(viewportWidth), GLsizei(viewportHeight))
            glClearColor(0.0, 0.0, 0.0, 1.0)
            glClear(GLbitfield(GL_COLOR_BUFFER_BIT))
            return
        }
        
        // Update viewport
        glViewport(0, 0, GLsizei(viewportWidth), GLsizei(viewportHeight))

        // The crash-detection sentinel stays armed for the preset's entire display lifetime.
        // If projectm_opengl_render_frame SIGSEGVs/SIGBUSes on ANY frame — the first or the
        // ten-thousandth, including the #328 late null-texture deref — the signal handler
        // writes the sentinel naming this preset, and it is blacklisted on the next launch.
        let target = DancerOverlay.currentTarget()  // before the render, which leaves 0 bound
        projectm_opengl_render_frame(h)
        present(into: target, width: viewportWidth, height: viewportHeight)
        #endif
    }
    
    // MARK: - Preset Management
    
    /// Sets the texture search paths
    /// - Parameter paths: Array of directory paths containing textures
    func setTexturePaths(_ paths: [String]) {
        #if canImport(CProjectM)
        guard let h = handle else { return }
        
        var cStrings = paths.map { strdup($0) }
        defer {
            for ptr in cStrings {
                free(ptr)
            }
        }
        
        cStrings.withUnsafeMutableBufferPointer { buffer in
            let ptrs = buffer.baseAddress!.withMemoryRebound(to: UnsafePointer<CChar>?.self, capacity: buffer.count) { $0 }
            projectm_set_texture_search_paths(h, ptrs, paths.count)
        }
        #endif
    }
    
    /// Gets the name of a preset at the given index (filename without extension)
    /// - Parameter index: Preset index
    /// - Returns: Preset name, or empty string if invalid
    func presetName(at index: Int) -> String {
        guard index >= 0 && index < presetFiles.count else { return "" }
        
        let url = URL(fileURLWithPath: presetFiles[index])
        return url.deletingPathExtension().lastPathComponent
    }

    /// Gets the full file path of a preset at the given index.
    /// - Parameter index: Preset index
    /// - Returns: Full preset path, or empty string if invalid
    func presetPath(at index: Int) -> String {
        guard index >= 0 && index < presetFiles.count else { return "" }
        return presetFiles[index]
    }
    
    /// Persists the current preset as the startup default.
    func setCurrentPresetAsDefault() {
        guard _currentPresetIndex >= 0 && _currentPresetIndex < presetFiles.count else { return }
        
        let path = presetFiles[_currentPresetIndex]
        let name = presetName(at: _currentPresetIndex)
        Self.defaultPresetPath = path
        Self.defaultPresetName = name
        NSLog("ProjectMWrapper: Set default preset to %@", name)
    }
    
    /// Returns preferred preset index for startup if a saved default can be resolved.
    private func preferredDefaultPresetIndex() -> Int? {
        if let defaultPath = Self.defaultPresetPath,
           let index = presetFiles.firstIndex(of: defaultPath) {
            return index
        }
        
        if let defaultName = Self.defaultPresetName,
           !defaultName.isEmpty,
           let index = presetFiles.firstIndex(where: { filePath in
               let name = URL(fileURLWithPath: filePath).deletingPathExtension().lastPathComponent
               return name.caseInsensitiveCompare(defaultName) == .orderedSame
           }) {
            return index
        }
        
        return nil
    }
    
    /// Queues a preset to load by index.
    ///
    /// The actual `projectm_load_preset_file` call is deferred to the CVDisplayLink
    /// render thread (via `renderFrame()`), where the OpenGL context is always current.
    /// Calling libprojectM GL functions from the main thread without an active context
    /// corrupts GL state and causes crashes after a few preset changes.
    ///
    /// - Parameters:
    ///   - index: Preset index
    ///   - smoothTransition: Ignored (always hard-cut for safety); kept for API compatibility
    func loadPreset(at index: Int, smoothTransition: Bool = true) {
        guard index >= 0 && index < presetFiles.count else {
            NSLog("ProjectMWrapper: Invalid preset index %d (count: %d)", index, presetFiles.count)
            return
        }
        
        #if canImport(CProjectM)
        guard handle != nil else {
            NSLog("ProjectMWrapper: No projectM handle available")
            return
        }
        
        // Rate limiting: ignore preset changes that are too close together
        let timeSinceLastChange = CFAbsoluteTimeGetCurrent() - _lastPresetChangeTime
        if timeSinceLastChange < minTimeBetweenPresetChanges && _presetLoaded {
            return
        }
        
        let name = presetName(at: index)
        NSLog("ProjectMWrapper: Queuing preset %d: %@ (will load on render thread)", index, name)
        
        renderLock.lock()
        
        // Double-check rate limiting inside the lock (in case of concurrent calls)
        let timeSinceLastChangeLocked = CFAbsoluteTimeGetCurrent() - _lastPresetChangeTime
        if timeSinceLastChangeLocked < minTimeBetweenPresetChanges && _presetLoaded {
            renderLock.unlock()
            return
        }
        
        // Queue the preset for loading on the render thread (where GL context is current).
        // Reset rendering state so frames are suppressed until the load completes.
        _pendingPresetIndex = index
        _presetLoaded = false
        _presetLoadInProgress = false
        _framesAfterLoad = 0
        _lastPresetChangeTime = CFAbsoluteTimeGetCurrent()
        
        // Optimistic update so UI (preset name, index) reflects the selection immediately
        _currentPresetIndex = index
        
        renderLock.unlock()
        
        postPresetChangeNotification()
        #endif
    }
    
    /// Selects a preset by index
    /// - Parameters:
    ///   - index: Preset index
    ///   - hardCut: If true, switch immediately; if false, blend smoothly
    func selectPreset(at index: Int, hardCut: Bool = false) {
        loadPreset(at: index, smoothTransition: !hardCut)
    }
    
    /// Selects the next preset in the playlist
    /// - Parameter hardCut: If true, switch immediately; if false, blend smoothly
    func nextPreset(hardCut: Bool = false) {
        guard !presetFiles.isEmpty else { return }
        
        let newIndex = (_currentPresetIndex + 1) % presetFiles.count
        loadPreset(at: newIndex, smoothTransition: !hardCut)
    }
    
    /// Selects the previous preset in the playlist
    /// - Parameter hardCut: If true, switch immediately; if false, blend smoothly
    func previousPreset(hardCut: Bool = false) {
        guard !presetFiles.isEmpty else { return }
        
        let newIndex = (_currentPresetIndex - 1 + presetFiles.count) % presetFiles.count
        loadPreset(at: newIndex, smoothTransition: !hardCut)
    }
    
    var presetIndex: Int? { presetFiles.isEmpty ? nil : _currentPresetIndex }

    func stepPreset(forward: Bool, hardCut: Bool) {
        forward ? nextPreset(hardCut: hardCut) : previousPreset(hardCut: hardCut)
    }

    /// Selects a random preset
    /// - Parameter hardCut: If true, switch immediately; if false, blend smoothly
    func randomPreset(hardCut: Bool = false) {
        guard presetFiles.count > 1 else { return }
        
        var newIndex: Int
        repeat {
            newIndex = Int.random(in: 0..<presetFiles.count)
        } while newIndex == _currentPresetIndex
        
        loadPreset(at: newIndex, smoothTransition: !hardCut)
    }
    
    // MARK: - Private Helpers
    
    private func postPresetChangeNotification() {
        DispatchQueue.main.async {
            NotificationCenter.default.post(
                name: Self.presetDidChangeNotification,
                object: self,
                userInfo: [
                    "index": self._currentPresetIndex,
                    "name": self.currentPresetName
                ]
            )
        }
    }
}

// MARK: - Custom Presets Folder

extension ProjectMWrapper {
    
    static let customPresetsFolder = RememberedFolder(pathKey: "customPresetsFolder")
    
    /// UserDefaults key for default preset path selected by the user.
    fileprivate static let defaultPresetPathKey = "projectMDefaultPresetPath"
    
    /// UserDefaults key for default preset display name as fallback when path changes.
    fileprivate static let defaultPresetNameKey = "projectMDefaultPresetName"
    
    
    /// Full path of the user-selected startup default preset.
    static var defaultPresetPath: String? {
        get {
            return UserDefaults.standard.string(forKey: defaultPresetPathKey)
        }
        set {
            if let path = newValue, !path.isEmpty {
                UserDefaults.standard.set(path, forKey: defaultPresetPathKey)
            } else {
                UserDefaults.standard.removeObject(forKey: defaultPresetPathKey)
            }
        }
    }
    
    /// Display name of the user-selected startup default preset.
    /// Used when the absolute preset path changes between launches.
    static var defaultPresetName: String? {
        get {
            return UserDefaults.standard.string(forKey: defaultPresetNameKey)
        }
        set {
            if let name = newValue, !name.isEmpty {
                UserDefaults.standard.set(name, forKey: defaultPresetNameKey)
            } else {
                UserDefaults.standard.removeObject(forKey: defaultPresetNameKey)
            }
        }
    }
    
}

// MARK: - Preset scan

/// What one scan of the preset folders found. Every disk read behind ProjectM's preset list — the
/// crash sentinel, the bundled folder, the user's folder and its bookmark, the `Textures` check and
/// the `.milk` walk — happens in `make()`, which never runs on the main thread: a user's folder can
/// be huge or on a network volume.
struct ProjectMPresetScan: Sendable {
    let presets: [String]       // sorted, crash-blacklisted presets left out
    let texturePaths: [String]
    let bundledCount: Int
    let customCount: Int
    let customPath: String?

    static func make() -> ProjectMPresetScan {
        dispatchPrecondition(condition: .notOnQueue(.main))
        // Before the walk, so a preset that crashed the last run is blacklisted out of it.
        ProjectMWrapper.checkAndHandlePreviousCrash()
        let customPath = ProjectMWrapper.customPresetsFolder.path
        let bundled = ProjectMWrapper.bundledPresetsPath.map(milkFiles) ?? []
        let custom = customPath.map(milkFiles) ?? []  // a folder that is gone walks to nothing
        var texturePaths = [ProjectMWrapper.bundledTexturesPath].compactMap { $0 }
        if let customTextures = customPath.map({ ($0 as NSString).appendingPathComponent("Textures") }),
           FileManager.default.fileExists(atPath: customTextures) {
            texturePaths.append(customTextures)
        }
        NSLog("ProjectMWrapper: Scanned %d bundled and %d custom presets", bundled.count, custom.count)
        return ProjectMPresetScan(presets: (bundled + custom).sorted(), texturePaths: texturePaths,
                                  bundledCount: bundled.count, customCount: custom.count, customPath: customPath)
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
                NSLog("ProjectMWrapper: Skipping blacklisted preset (crashed on previous render): %@", url.lastPathComponent)
            } else {
                found.append(url.path)
            }
        }
        return found
    }
}

extension ProjectMWrapper {
    /// Posted (any thread is fine) when the preset folders change: every view running ProjectM
    /// rescans. `object` is the view that already rescans itself, or nil.
    static let presetFoldersDidChangeNotification = Notification.Name("ProjectMPresetFoldersDidChange")

    /// Rescans the preset folders off the main thread, then swaps the new list in on main and loads
    /// the startup preset (or the one `restoreSelection` asked for). Callable from any thread. Scans
    /// run in order on one serial queue, so the newest scan is the one that lands last.
    func reloadPresets(completion: (@MainActor (ProjectMPresetScan) -> Void)? = nil) {
        _ = ProjectMPresetRatingsStore.shared  // starts its off-main load ahead of the first menu
        presetScanQueue.async { [weak self] in
            let scan = ProjectMPresetScan.make()
            DispatchQueue.main.async { self?.apply(scan, completion: completion) }
        }
    }

    /// Selects `index` once a scan has landed, or now if one already has. Callable from any thread.
    func restoreSelection(_ index: Int) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if self.lastScan == nil {
                self.selectionAfterScan = index
            } else if self.presetFiles.indices.contains(index) {
                self.selectPreset(at: index, hardCut: true)
            }
        }
    }

    private func apply(_ scan: ProjectMPresetScan, completion: (@MainActor (ProjectMPresetScan) -> Void)?) {
        dispatchPrecondition(condition: .onQueue(.main))
        // The render thread reads `presetFiles` under `renderLock`, so the swap happens under it.
        renderLock.lock()
        presetFiles = scan.presets
        _pendingPresetIndex = nil
        _pendingTexturePaths = scan.texturePaths
        _currentPresetIndex = 0
        _presetLoaded = false
        _framesAfterLoad = 0
        renderLock.unlock()
        lastScan = scan
        NSLog("ProjectMWrapper: Loaded %d presets total", presetFiles.count)

        let restore = selectionAfterScan.flatMap { presetFiles.indices.contains($0) ? $0 : nil }
        selectionAfterScan = nil
        if let index = restore ?? preferredDefaultPresetIndex() ?? (presetFiles.isEmpty ? nil : 0) {
            _currentPresetIndex = index
            loadPreset(at: index, smoothTransition: false)
        }
        MainActor.assumeIsolated { completion?(scan) }  // apply runs on main (precondition above)
    }
}

// MARK: - Bundle Paths

extension ProjectMWrapper {
    
    /// Gets the path to the bundled presets directory
    static var bundledPresetsPath: String? {
        // For SPM, resources are in a separate bundle named NullPlayer_NullPlayer.bundle
        // Look for it next to the executable
        let executablePath = Bundle.main.executablePath ?? ""
        let executableDir = (executablePath as NSString).deletingLastPathComponent
        
        // SPM resource bundle path
        let spmBundlePath = (executableDir as NSString).appendingPathComponent("NullPlayer_NullPlayer.bundle/Resources/Presets")
        if FileManager.default.fileExists(atPath: spmBundlePath) {
            NSLog("ProjectMWrapper: Found presets at SPM bundle path: %@", spmBundlePath)
            return spmBundlePath
        }
        
        // Try standard app bundle path
        if let resourcePath = Bundle.main.resourcePath {
            let presetsPath = (resourcePath as NSString).appendingPathComponent("Presets")
            if FileManager.default.fileExists(atPath: presetsPath) {
                NSLog("ProjectMWrapper: Found presets at bundle resource path: %@", presetsPath)
                return presetsPath
            }
            
            // Also try Resources/Presets
            let altPresetsPath = (resourcePath as NSString).appendingPathComponent("Resources/Presets")
            if FileManager.default.fileExists(atPath: altPresetsPath) {
                NSLog("ProjectMWrapper: Found presets at alt bundle path: %@", altPresetsPath)
                return altPresetsPath
            }
        }
        
        // Development path - look relative to executable for source directory
        #if DEBUG
        let devPath = (executableDir as NSString).appendingPathComponent("../../../Sources/NullPlayer/Resources/Presets")
        let normalizedDevPath = (devPath as NSString).standardizingPath
        if FileManager.default.fileExists(atPath: normalizedDevPath) {
            NSLog("ProjectMWrapper: Found presets at dev path: %@", normalizedDevPath)
            return normalizedDevPath
        }
        #endif
        
        NSLog("ProjectMWrapper: Could not find presets directory")
        return nil
    }
    
    /// Gets the path to the bundled textures directory
    static var bundledTexturesPath: String? {
        let executablePath = Bundle.main.executablePath ?? ""
        let executableDir = (executablePath as NSString).deletingLastPathComponent
        
        // SPM resource bundle path
        let spmBundlePath = (executableDir as NSString).appendingPathComponent("NullPlayer_NullPlayer.bundle/Resources/Textures")
        if FileManager.default.fileExists(atPath: spmBundlePath) {
            return spmBundlePath
        }
        
        if let resourcePath = Bundle.main.resourcePath {
            let texturesPath = (resourcePath as NSString).appendingPathComponent("Textures")
            if FileManager.default.fileExists(atPath: texturesPath) {
                return texturesPath
            }
            
            let altTexturesPath = (resourcePath as NSString).appendingPathComponent("Resources/Textures")
            if FileManager.default.fileExists(atPath: altTexturesPath) {
                return altTexturesPath
            }
        }
        
        #if DEBUG
        let devPath = (executableDir as NSString).appendingPathComponent("../../../Sources/NullPlayer/Resources/Textures")
        let normalizedDevPath = (devPath as NSString).standardizingPath
        if FileManager.default.fileExists(atPath: normalizedDevPath) {
            return normalizedDevPath
        }
        #endif
        
        return nil
    }
}

// MARK: - Crash Detection

// Signal-handler state for ProjectM crash detection (file-scope so the @convention(c) handler
// can reach it without capturing context).
//
// The sentinel file is written ONLY from the fatal-signal handler below, so it materializes
// only when libprojectM actually faults (SIGSEGV/SIGBUS) — at ANY point in a preset's life,
// from load to minutes into steady state (e.g. the #328 null-texture deref that references a
// texture freed long after init). A clean quit, a force quit, or a dev build script's SIGKILL
// raises no catchable signal and so never writes the file — which is exactly what stops
// healthy presets from being blacklisted by mistake. Everything the handler touches must be
// async-signal-safe: it only reads these globals and calls open/write/close/sigaction/raise.

/// C string of the sentinel file path, populated once when handlers are installed.
private var _pmSentinelPathC: UnsafeMutablePointer<CChar>?
/// Buffer holding the armed preset's path bytes (length excludes any null terminator).
private var _pmPresetPathC: UnsafeMutablePointer<CChar>?
private let _pmPresetPathCap = 4096
private var _pmPresetPathLen = 0
/// Nonzero while a preset is on screen and a fault should be recorded against it.
private var _pmSentinelArmed: sig_atomic_t = 0
/// Prior signal dispositions, restored before re-raising so the real crash still surfaces.
private var _pmOldSegvAction = sigaction()
private var _pmOldBusAction = sigaction()

/// Fatal-signal handler. Records the armed preset into the sentinel file, then restores the
/// previous disposition and re-raises so the process still crashes and the OS reports it.
private func _pmCrashSignalHandler(_ sig: Int32) {
    if _pmSentinelArmed != 0, _pmPresetPathLen > 0,
       let pathC = _pmSentinelPathC, let presetC = _pmPresetPathC {
        let fd = open(pathC, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
        if fd >= 0 {
            _ = write(fd, presetC, _pmPresetPathLen)
            close(fd)
        }
    }
    if sig == SIGSEGV {
        sigaction(SIGSEGV, &_pmOldSegvAction, nil)
    } else if sig == SIGBUS {
        sigaction(SIGBUS, &_pmOldBusAction, nil)
    } else {
        signal(sig, SIG_DFL)
    }
    raise(sig)
}

extension ProjectMWrapper {

    /// Path to the crash-detection sentinel file.
    ///
    /// Written only by the fatal-signal handler (`_pmCrashSignalHandler`) when libprojectM
    /// SIGSEGVs/SIGBUSes while a preset is armed — at any point in that preset's lifetime. On
    /// the next launch, `checkAndHandlePreviousCrash` reads the preset it names and blacklists
    /// it. Because the file is never written on a clean/killed exit, a normal quit, force quit,
    /// or dev-script SIGKILL never blacklists a good preset.
    static var crashSentinelPath: String {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("NullPlayer", isDirectory: true).path
        return (dir as NSString).appendingPathComponent("projectm_crash_sentinel.txt")
    }
    
    /// UserDefaults key for the set of preset file paths that have crashed on rendering.
    private static let crashedPresetsKey = "projectMCrashedPresets"
    
    /// The set of preset file paths that have previously crashed libprojectM on rendering.
    /// These are excluded when building the preset list.
    static var crashedPresetPaths: Set<String> {
        get {
            let arr = UserDefaults.standard.stringArray(forKey: crashedPresetsKey) ?? []
            return Set(arr)
        }
        set {
            UserDefaults.standard.set(Array(newValue), forKey: crashedPresetsKey)
        }
    }
    
    /// Serializes one-time signal-handler installation.
    private static let handlerInstallLock = NSLock()
    private static var handlersInstalled = false

    /// Installs the SIGSEGV/SIGBUS handlers once. Only these two are trapped: they are how
    /// libprojectM's bad-memory faults surface. SIGABRT/SIGILL are deliberately left alone so
    /// Swift runtime traps (precondition/fatalError) are never misread as preset crashes.
    static func installCrashHandlersIfNeeded() {
        handlerInstallLock.lock()
        defer { handlerInstallLock.unlock() }
        guard !handlersInstalled else { return }

        // The handler's open() is not allowed to create directories, so ensure the sentinel's
        // parent exists now and cache the path as a C string it can use without allocating.
        let dir = (crashSentinelPath as NSString).deletingLastPathComponent
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        _pmSentinelPathC = strdup(crashSentinelPath)
        _pmPresetPathC = UnsafeMutablePointer<CChar>.allocate(capacity: _pmPresetPathCap)

        var sa = sigaction()
        sigemptyset(&sa.sa_mask)
        sa.sa_flags = 0
        sa.__sigaction_u.__sa_handler = _pmCrashSignalHandler
        sigaction(SIGSEGV, &sa, &_pmOldSegvAction)
        sigaction(SIGBUS, &sa, &_pmOldBusAction)

        handlersInstalled = true
    }

    /// Arms crash detection for `presetPath`. Records the path in the handler-readable buffer
    /// and keeps it armed for the preset's entire display lifetime. No file is touched here —
    /// the sentinel is written only if the handler actually fires.
    static func armCrashSentinel(presetPath: String) {
        installCrashHandlersIfNeeded()
        guard let dst = _pmPresetPathC else { return }
        // Disarm across the buffer update so the handler can't observe a torn path.
        _pmSentinelArmed = 0
        let n = presetPath.withCString { src -> Int in
            let len = min(strlen(src), _pmPresetPathCap - 1)
            memcpy(dst, src, len)
            return len
        }
        _pmPresetPathLen = n
        _pmSentinelArmed = 1
    }

    /// Disarms crash detection — no preset is on screen, so a fault must not be attributed to
    /// one. Called on clean teardown (engine deinit / app quit).
    static func disarmCrashSentinel() {
        _pmSentinelArmed = 0
    }

    /// Removes the crash-detection sentinel file. Normally a no-op (the file only ever exists
    /// after a genuine crash); kept as a defensive clear and for the user-facing reset.
    static func clearCrashSentinel() {
        try? FileManager.default.removeItem(atPath: crashSentinelPath)
    }
    
    /// Serializes the once-per-process previous-crash check.
    private static let previousCrashCheckLock = NSLock()

    /// Whether the previous-run crash sentinel has already been evaluated this launch.
    private static var didCheckPreviousCrash = false

    /// Checks whether a *previous* run crashed during preset rendering.
    ///
    /// If a sentinel file exists, the preset it names crashed libprojectM. That preset
    /// is added to the persistent blacklist and the sentinel is removed.
    ///
    /// This runs at most once per process launch, during initial preset loading — before this
    /// session could ever write a sentinel (the file is only written by the crash handler, and
    /// if this session had crashed it would not be running). So any sentinel found here belongs
    /// to a genuine *previous*-run crash. The once guard also keeps an in-app "Reload Presets"
    /// rescan from re-reading it.
    static func checkAndHandlePreviousCrash() {
        previousCrashCheckLock.lock()
        if didCheckPreviousCrash {
            previousCrashCheckLock.unlock()
            return
        }
        didCheckPreviousCrash = true
        previousCrashCheckLock.unlock()

        // One-time recovery: earlier builds eagerly wrote the sentinel on preset load and
        // relied on a clean-teardown clear, so any non-render termination (force quit, a dev
        // build script's SIGKILL, an unrelated crash) left the sentinel behind and blacklisted
        // whatever preset happened to be on screen. Over many launches this silently
        // blacklisted good presets — for some users, all of them. Wipe that untrustworthy
        // accumulated list once. The signal-driven sentinel below no longer produces those
        // false positives, and a genuine crash from the run just before this launch is still
        // re-added from the sentinel.
        clearErroneousBlacklistOnce()

        guard let crashedPath = try? String(contentsOfFile: crashSentinelPath, encoding: .utf8),
              !crashedPath.isEmpty else { return }
        
        // Remove the sentinel so we don't re-process it on the next launch
        clearCrashSentinel()
        
        var crashed = crashedPresetPaths
        if !crashed.contains(crashedPath) {
            crashed.insert(crashedPath)
            crashedPresetPaths = crashed
            NSLog("ProjectMWrapper: Blacklisted preset that crashed libprojectM on render: %@",
                  (crashedPath as NSString).lastPathComponent)
        }
    }
    
    /// Clears the entire preset blacklist (for troubleshooting / user-facing "reset" action).
    static func clearCrashedPresetsBlacklist() {
        UserDefaults.standard.removeObject(forKey: crashedPresetsKey)
        clearCrashSentinel()
        NSLog("ProjectMWrapper: Cleared preset crash blacklist")
    }

    /// UserDefaults flag marking that the one-time erroneous-blacklist reset has run.
    private static let erroneousBlacklistResetKey = "projectMBlacklistErroneousResetDone"

    /// Wipes the accumulated crash blacklist exactly once, to recover installs where the old
    /// full-lifetime sentinel had erroneously blacklisted healthy presets. No-op after the
    /// first run.
    private static func clearErroneousBlacklistOnce() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: erroneousBlacklistResetKey) else { return }
        defaults.set(true, forKey: erroneousBlacklistResetKey)
        if defaults.object(forKey: crashedPresetsKey) != nil {
            defaults.removeObject(forKey: crashedPresetsKey)
            NSLog("ProjectMWrapper: Reset erroneously accumulated preset blacklist (one-time recovery)")
        }
    }
}
