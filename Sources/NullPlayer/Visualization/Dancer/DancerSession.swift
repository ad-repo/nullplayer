import AppKit
import CDancerCore
import QuartzCore
import UniformTypeIdentifiers

/// MilkDrop 3.0.S's dancing figure (skills/dancer): one dance per process, shared by every
/// `VisualizationGLView`, so all the Viz Cube's faces and every open window show the same figure on
/// the same beat. Each view draws it with its own `DancerOverlay`; this owns the C core, its clock
/// and the skinned mesh. Render threads call `advance`; menus call the actions on main.
final class DancerSession: NSObject, @unchecked Sendable {  // `lock` guards every mutable member
    static let shared = DancerSession()

    static let enabledKey = "dancer.enabled"
    static let styleKey = "dancer.style"
    static let classicKey = "dancer.classic"
    static let characterKey = "dancer.character"
    /// On: the figure keeps its own colors. Off (the default): it is blended into the visualization.
    static let solidKey = "dancer.solid"
    /// "white" (the default) or "black" paints the whole figure that color (a mannequin); "own" keeps
    /// the model's texture.
    static let paintKey = "dancer.paint"
    static let preferenceKeys = [enabledKey, styleKey, classicKey, characterKey, solidKey, paintKey]
    /// Grey levels, not pure white and black, so the lighting still shapes the figure.
    private static let paints: [(title: String, id: String, grey: Float?)] =
        [("Model's Own", "own", nil), ("White", "white", 0.9), ("Black", "black", 0.06)]
    private static var chosenPaint: String { UserDefaults.standard.string(forKey: paintKey) ?? "white" }
    /// A character is a folder (`DancerCharacters`). The one default: `load` always names a folder
    /// that exists, so SURI's own fallback (`kDefaultFigureCharacter`) never runs.
    private static let defaultCharacter = "rocketbox-female-adult-01"
    private static var chosenCharacter: String {
        UserDefaults.standard.string(forKey: characterKey) ?? defaultCharacter
    }

    /// Faces of one Viz Cube turn render within microseconds of each other: a call this soon after
    /// the last one reuses its pose, so the clock and the tracker run on wall time.
    private static let minStep: CFTimeInterval = 1.0 / 120.0

    private enum State { case idle, loading, ready, failed }

    private let lock = NSLock()
    /// One per loaded character: a core loads once, so another character replaces it.
    private var core = DancerCore_create()
    private var state = State.idle
    /// Counts loads, so a view rebuilds its buffers and texture for a new character.
    private var loadGeneration = 0
    private var started = false
    private var lastAdvance: CFTimeInterval = 0
    /// Counts skins, so a view uploads the mesh only when it changed.
    private(set) var frameGeneration = 0
    /// The music as SURI's tracker was tuned on: MilkDrop's consecutive 576-sample chunks, played out
    /// at the audio's own rate. The views' PCM is one decimated slice per ~100 ms tap buffer.
    private let tap = WinampModernWaveformTap(consumerId: "dancer")
    private var lastChunk: Int?
    private var lastLevels: (Float, Float, Float) = (0, 0, 0)
    private let spectrum = HostSpectrum()
    /// Rocketbox avatars being fetched (main thread only), shown disabled in the menu.
    private var downloading = Set<String>()

    private override init() { super.init() }

    deinit { DancerCore_destroy(core) }

    var isEnabled: Bool { UserDefaults.standard.bool(forKey: Self.enabledKey) }
    var isBlended: Bool { !UserDefaults.standard.bool(forKey: Self.solidKey) }
    /// The paint's grey level, or nil for the model's own colors.
    var paint: Float? { Self.paints.first { $0.id == Self.chosenPaint }?.grey }

    /// Render thread, once per drawn frame of any view. Steps the dance through the music played out
    /// since the last step and skins it; true when there is a mesh to draw. The first call after the
    /// dancer is turned on starts loading in the background; a call after it is turned off stops it.
    func advance(now: CFTimeInterval) -> Bool {
        let enabled = isEnabled
        lock.lock()
        defer { lock.unlock() }
        guard enabled, let core else {
            if started, let core {
                DancerCore_stop(core)
                started = false
                DispatchQueue.main.async { self.tap.stop() }  // the consumer table is main's
            }
            return false
        }
        switch state {
        case .idle:
            state = .loading
            DispatchQueue.main.async { self.tap.start() }
            DispatchQueue.global(qos: .userInitiated).async { self.load() }
            return false
        case .loading, .failed:
            return false
        case .ready:
            break
        }
        if !started {
            DispatchQueue.main.async { self.tap.start() }  // a no-op unless turned off and on again
            lastChunk = nil
            let defaults = UserDefaults.standard
            DancerCore_setFlow(core, defaults.bool(forKey: Self.classicKey) ? 0 : 1)
            // 0.65: SURI's Medium activity (tuning.json activityLevels.medium), its default.
            DancerCore_start(core, defaults.string(forKey: Self.styleKey) ?? "", UInt64.random(in: 0...UInt64.max), 0.65)
            started = true
            lastAdvance = now
        }
        guard now - lastAdvance >= Self.minStep else { return true }
        let wallDt = Float(now - lastAdvance)
        lastAdvance = now
        let playout = tap.playout
        if let chunks = playout.chunksPlayed(after: lastChunk, at: ProcessInfo.processInfo.systemUptime) {
            // One tracker step per chunk, as MilkDrop fed it; a chunk the playout no longer holds
            // (a slow frame) repeats the last levels, so the tracker's clock stays on the music's.
            let chunkDt = Float(Double(WaveformPlayout.sampleCount) / playout.sampleRate)
            for chunk in chunks {
                let missed = lastChunk.map { min(max(chunk.number - $0 - 1, 0), 16) } ?? 0
                for _ in 0..<missed { DancerCore_update(core, lastLevels.0, lastLevels.1, lastLevels.2, chunkDt) }
                lastLevels = bands(left: chunk.left, right: chunk.right)
                DancerCore_update(core, lastLevels.0, lastLevels.1, lastLevels.2, chunkDt)
                lastChunk = chunk.number
            }
        } else {
            DancerCore_update(core, 0, 0, 0, wallDt)  // no music: the dance idles on wall time
        }
        DancerCore_skin(core)
        frameGeneration &+= 1
        return true
    }

    /// Bass, mid and treble of one chunk as MilkDrop sums them (SURI's `--dance-music` harness): the
    /// lower half of the spectrum in thirds, 0–3.7, 3.7–7.3 and 7.3–11 kHz, here over a 512-point
    /// spectrum (bins ~86 Hz apart). The tracker is scale-invariant. Measured offline on SURI's
    /// samples, narrow bands (86–344 Hz bass) read house at 124 as 82.7 after 20 s; these held 124.
    private func bands(left: [UInt8], right: [UInt8]) -> (Float, Float, Float) {
        let mono = zip(left, right).map { (Float($0) + Float($1) - 256) / 256 }
        var result: (Float, Float, Float) = (0, 0, 0)
        spectrum.compute(from: mono, gain: 1) { bins in
            func sum(_ range: Range<Int>) -> Float { bins[range].reduce(0, +) }
            result = (sum(0..<43), sum(43..<85), sum(85..<128))
        }
        return result
    }

    /// Runs `body` with the mesh under the lock: positions and normals (3 floats per vertex), UVs (2)
    /// and the indices. Nil unless loaded.
    func withMesh<T>(_ body: (DancerMesh) -> T) -> T? {
        lock.lock()
        defer { lock.unlock() }
        guard state == .ready, let core else { return nil }
        var scale: Float = 1
        var offset: (Float, Float, Float) = (0, 0, 0)
        withUnsafeMutableBytes(of: &offset) { DancerCore_placement(core, &scale, $0.baseAddress!.assumingMemoryBound(to: Float.self)) }
        var textureSize = 0
        let texture = DancerCore_texture(core, &textureSize)
        var color: (Float, Float, Float, Float) = (1, 1, 1, 1)
        withUnsafeMutableBytes(of: &color) { DancerCore_baseColor(core, $0.baseAddress!.assumingMemoryBound(to: Float.self)) }
        return body(DancerMesh(
            vertexCount: Int(DancerCore_vertexCount(core)), indexCount: Int(DancerCore_indexCount(core)),
            positions: DancerCore_positions(core), normals: DancerCore_normals(core),
            uvs: DancerCore_uvs(core), indices: DancerCore_indices(core),
            scale: scale, offset: offset, baseColor: color,
            texture: texture.map { UnsafeRawBufferPointer(start: $0, count: textureSize) },
            generation: frameGeneration, loadGeneration: loadGeneration))
    }

    /// Background queue, without the lock: nothing else touches the core while the state is
    /// `.loading`, and a render thread must not wait the second a load takes.
    private func load() {
        let chosen = Self.chosenCharacter
        // a chosen folder that is gone (a removed character) dances the default
        let character = DancerCharacters.directory(of: chosen) != nil ? chosen : Self.defaultCharacter
        let models = DancerCharacters.directory(of: character)?.path ?? ""
        let dance = DancerCharacters.bundledDirectory?.deletingLastPathComponent().appendingPathComponent("dance").path ?? ""
        var reason = [CChar](repeating: 0, count: 512)
        let ok = core.map { DancerCore_load($0, models, character, dance, &reason, reason.count) == 1 } ?? false
        lock.withLock {
            state = ok ? .ready : .failed
            loadGeneration &+= 1
            if ok, chosen != Self.chosenCharacter { replaceCoreLocked() }  // chosen while loading
        }
        guard !ok else {
            // SURI's beat trace (skills/dancer § Debugging): the tracker's input and output as CSV.
            if let trace = ProcessInfo.processInfo.environment["NULLPLAYER_DANCER_TRACE"], let core {
                lock.withLock { DancerCore_setTraceFile(core, trace) }
            }
            return
        }
        let why = String(cString: reason)
        NSLog("Dancer: %@", why)
        DispatchQueue.main.async {
            self.tap.stop()
            UserDefaults.standard.set(false, forKey: Self.enabledKey)
            let alert = NSAlert()
            alert.messageText = "Dancer: \(why.isEmpty ? "the figure could not be loaded" : why)"
            alert.runModal()
        }
    }

    // MARK: - Menu (main thread)

    /// The Dancer submenu of the shared visualization menu (`VisualizationContextMenu`).
    func menuItem() -> NSMenuItem {
        let menu = NSMenu()
        let toggle = NSMenuItem(title: "Show Dancer", action: #selector(toggleEnabled), keyEquivalent: "")
        toggle.target = self
        toggle.state = isEnabled ? .on : .off
        menu.addItem(toggle)
        let blend = NSMenuItem(title: "Blend into Visualization", action: #selector(toggleBlended), keyEquivalent: "")
        blend.target = self
        blend.state = isBlended ? .on : .off
        menu.addItem(blend)
        menu.addItem(.separator())

        let characterItem = NSMenuItem(title: "Character", action: nil, keyEquivalent: "")
        characterItem.submenu = characterMenu()
        menu.addItem(characterItem)

        let chosenStyle = UserDefaults.standard.string(forKey: Self.styleKey) ?? ""
        let styleMenu = NSMenu()
        for (id, name) in [("", "Auto")] + styles() {
            let item = NSMenuItem(title: name, action: #selector(selectStyle(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = id
            item.state = id == chosenStyle ? .on : .off
            styleMenu.addItem(item)
        }
        let styleItem = NSMenuItem(title: "Style", action: nil, keyEquivalent: "")
        styleItem.submenu = styleMenu
        menu.addItem(styleItem)

        let classic = UserDefaults.standard.bool(forKey: Self.classicKey)
        let modeMenu = NSMenu()
        for (title, isClassic) in [("Flow", false), ("Classic", true)] {
            let item = NSMenuItem(title: title, action: #selector(selectMode(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = isClassic
            item.state = isClassic == classic ? .on : .off
            modeMenu.addItem(item)
        }
        let modeItem = NSMenuItem(title: "Dance Mode", action: nil, keyEquivalent: "")
        modeItem.submenu = modeMenu
        menu.addItem(modeItem)

        let paintMenu = NSMenu()
        for paint in Self.paints {
            let item = NSMenuItem(title: paint.title, action: #selector(selectPaint(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = paint.id
            item.state = paint.id == Self.chosenPaint ? .on : .off
            paintMenu.addItem(item)
        }
        let paintItem = NSMenuItem(title: "Color", action: nil, keyEquivalent: "")
        paintItem.submenu = paintMenu
        menu.addItem(paintItem)

        let item = NSMenuItem(title: "Dancer", action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }

    /// Drops the loaded character; the next `advance` loads the chosen one. Caller holds `lock`.
    private func replaceCoreLocked() {
        if let core { DancerCore_destroy(core) }
        core = DancerCore_create()
        state = .idle
        started = false
    }

    /// The Character submenu: every character, then Add Character... and the Rocketbox avatars to fetch.
    private func characterMenu() -> NSMenu {
        let chosen = Self.chosenCharacter
        let menu = NSMenu()
        let characters = DancerCharacters.all().map {
            DancerCharacters.Entry(title: $0.label, value: $0.folder,
                                   state: $0.folder.caseInsensitiveCompare(chosen) == .orderedSame ? .on : .off)
        }
        DancerCharacters.grouped(characters, action: #selector(selectCharacter(_:)), target: self).forEach(menu.addItem)
        menu.addItem(.separator())
        let add = NSMenuItem(title: "Add Character…", action: #selector(addCharacter), keyEquivalent: "")
        add.target = self
        menu.addItem(add)
        let avatars = DancerCharacters.rocketboxAvatars().map { path -> DancerCharacters.Entry in
            let folder = DancerCharacters.rocketboxFolder(path)
            let busy = downloading.contains(path)
            return DancerCharacters.Entry(
                title: DancerCharacters.label((path as NSString).lastPathComponent) + (busy ? " (downloading…)" : ""),
                value: path, state: DancerCharacters.directory(of: folder) != nil ? .on : .off, enabled: !busy)
        }
        let rocketbox = NSMenu()
        DancerCharacters.grouped(avatars, action: #selector(downloadRocketbox(_:)), target: self).forEach(rocketbox.addItem)
        let rocketboxItem = NSMenuItem(title: "Rocketbox Characters", action: nil, keyEquivalent: "")
        rocketboxItem.submenu = rocketbox
        menu.addItem(rocketboxItem)
        return menu
    }

    /// The content's dance styles (id, name); empty until loaded.
    private func styles() -> [(String, String)] {
        lock.withLock {
            guard state == .ready, let core else { return [] }
            return (0..<DancerCore_styleCount(core)).map {
                (String(cString: DancerCore_styleId(core, $0)), String(cString: DancerCore_styleName(core, $0)))
            }
        }
    }

    @objc private func toggleEnabled() {
        UserDefaults.standard.set(!isEnabled, forKey: Self.enabledKey)
    }

    @objc private func toggleBlended() {
        UserDefaults.standard.set(isBlended, forKey: Self.solidKey)
    }

    @objc private func selectPaint(_ sender: NSMenuItem) {
        UserDefaults.standard.set(sender.representedObject as? String, forKey: Self.paintKey)
    }

    @objc private func selectCharacter(_ sender: NSMenuItem) {
        if let folder = sender.representedObject as? String { select(folder) }
    }

    private func select(_ folder: String) {
        guard folder != Self.chosenCharacter else { return }
        UserDefaults.standard.set(folder, forKey: Self.characterKey)
        // A load under way finishes first and then sees the choice changed (`load`).
        lock.withLock { if state != .loading { replaceCoreLocked() } }
    }

    /// Converts a model the person picks into a character of theirs, and dances it.
    @objc private func addCharacter() {
        let panel = NSOpenPanel()
        panel.message = "Choose a rigged character (.fbx or .glb), such as a Mixamo download"
        panel.allowedContentTypes = ["fbx", "glb"].compactMap { UTType(filenameExtension: $0) }
        guard panel.runModal() == .OK, let file = panel.url else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try DancerCharacters.add(file) }
            DispatchQueue.main.async {
                switch result {
                case .success(let added):
                    self.select(added.folder)
                    if let warning = added.warning { Self.alert("Dancer: \(file.lastPathComponent) was added, but \(warning)") }
                case .failure(let error):
                    Self.alert("Dancer: \(file.lastPathComponent) could not be added: \(error.localizedDescription)")
                }
            }
        }
    }

    /// Dances a Rocketbox avatar, fetching and converting it first when it is not yet here.
    @objc private func downloadRocketbox(_ sender: NSMenuItem) {
        guard let path = sender.representedObject as? String else { return }
        let folder = DancerCharacters.rocketboxFolder(path)
        if DancerCharacters.directory(of: folder) != nil { select(folder); return }
        downloading.insert(path)
        Task.detached(priority: .userInitiated) {
            let result: Result<String, Error>
            do { result = .success(try await DancerCharacters.downloadRocketbox(path)) } catch { result = .failure(error) }
            await MainActor.run {
                self.downloading.remove(path)
                switch result {
                case .success(let folder): self.select(folder)
                case .failure(let error):
                    Self.alert("Dancer: \((path as NSString).lastPathComponent) could not be downloaded: \(error.localizedDescription)")
                }
            }
        }
    }

    private static func alert(_ text: String) {
        let alert = NSAlert()
        alert.messageText = text
        alert.runModal()
    }

    @objc private func selectStyle(_ sender: NSMenuItem) {
        setStyle(sender.representedObject as? String ?? "")
    }

    private func setStyle(_ id: String) {
        UserDefaults.standard.set(id, forKey: Self.styleKey)
        lock.withLock { if state == .ready, let core { DancerCore_setStyle(core, id) } }
    }

    // MARK: - Keys (main thread)

    /// D / ⇧D in any visualization view: the next or previous dance Style (Auto first, wrapping), its
    /// name flashed over `view`. False when the dancer is hidden or the key is another, so the
    /// view's own keys still run.
    func handleKey(_ event: NSEvent, in view: NSView) -> Bool {
        guard isEnabled, event.keyCode == 2,  // D
              event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return false }
        let all = [("", "Auto")] + styles()
        let current = UserDefaults.standard.string(forKey: Self.styleKey) ?? ""
        let id = all.map(\.0).stepping(from: current, by: event.modifierFlags.contains(.shift) ? -1 : 1)
        setStyle(id)
        Self.flash("Dance: " + (all.first { $0.0 == id }?.1 ?? id), over: view)
        return true
    }

    private static let flashID = NSUserInterfaceItemIdentifier("DancerStyleFlash")

    /// The style's name in the view's lower-left corner for a moment; a newer one replaces it.
    private static func flash(_ text: String, over view: NSView) {
        view.subviews.first { $0.identifier == flashID }?.removeFromSuperview()
        let label = NSTextField(labelWithString: " \(text) ")
        label.identifier = flashID
        label.font = .boldSystemFont(ofSize: 13)
        label.textColor = .white
        label.drawsBackground = true
        label.backgroundColor = NSColor.black.withAlphaComponent(0.6)
        label.sizeToFit()
        label.setFrameOrigin(NSPoint(x: 8, y: 8))
        view.addSubview(label)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak label] in label?.removeFromSuperview() }
    }

    @objc private func selectMode(_ sender: NSMenuItem) {
        let classic = sender.representedObject as? Bool ?? false
        UserDefaults.standard.set(classic, forKey: Self.classicKey)
        lock.withLock { if state == .ready, let core { DancerCore_setFlow(core, classic ? 0 : 1) } }
    }
}

/// The mesh as `DancerSession.withMesh` lends it: the pointers are valid only inside that call.
struct DancerMesh {
    let vertexCount: Int
    let indexCount: Int
    let positions: UnsafePointer<Float>
    let normals: UnsafePointer<Float>
    let uvs: UnsafePointer<Float>
    let indices: UnsafePointer<UInt32>
    /// A model point p is drawn at p * scale + offset, where the view's height spans y in [-1, 1].
    let scale: Float
    let offset: (Float, Float, Float)
    let baseColor: (Float, Float, Float, Float)
    /// The embedded base-color image (PNG/JPEG); nil when the model has none.
    let texture: UnsafeRawBufferPointer?
    let generation: Int
    let loadGeneration: Int
}
