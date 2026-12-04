import CDancerCore
import QuartzCore

/// MilkDrop 3.0.S's dancing figure (skills/dancer): one dance per process, shared by every
/// `VisualizationGLView`, so all the Viz Cube's faces and every open window show the same figure on
/// the same beat. Each view draws it with its own `DancerOverlay`; this owns the C core, its clock
/// and the skinned mesh. Render threads call `advance`, which applies the settings the menu and keys
/// wrote to UserDefaults (`DancerMenu.swift`); main never takes `lock`.
final class DancerSession: @unchecked Sendable {  // `lock` guards `phase` and the render-side state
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
    static let paints: [(title: String, id: String, grey: Float?)] =
        [("Model's Own", "own", nil), ("White", "white", 0.9), ("Black", "black", 0.06)]
    static var chosenPaint: String { UserDefaults.standard.string(forKey: paintKey) ?? "white" }
    /// A character is a folder (`DancerCharacters`). The one default: `load` always names a folder
    /// that exists, so SURI's own fallback (`kDefaultFigureCharacter`) never runs.
    static let defaultCharacter = "rocketbox-female-adult-01"
    static var chosenCharacter: String {
        UserDefaults.standard.string(forKey: characterKey) ?? defaultCharacter
    }

    /// Faces of one Viz Cube turn render within microseconds of each other: a call this soon after
    /// the last one reuses its pose, so the clock and the tracker run on wall time.
    private static let minStep: CFTimeInterval = 1.0 / 120.0

    /// A C core, destroyed with its last reference. `folder` is the character it was started for.
    private final class Core {
        let pointer: OpaquePointer
        let folder: String

        init?(folder: String) {
            guard let pointer = DancerCore_create() else { return nil }
            self.pointer = pointer
            self.folder = folder
        }

        deinit { DancerCore_destroy(pointer) }
    }

    /// One core at a time: a load replaces it, a failed load keeps none, and a change of character
    /// drops the old one on the next `advance`.
    private enum Phase {
        case idle
        case loading(Core)
        case ready(Core)
        case running(Core)  // started: the dance is stepping
        case failed
    }

    private let lock = NSLock()
    private var phase = Phase.idle
    /// Counts loads, so a view rebuilds its buffers and texture for a new character.
    private var loadGeneration = 0
    private var lastAdvance: CFTimeInterval = 0
    /// Counts skins, so a view uploads the mesh only when it changed.
    private(set) var frameGeneration = 0
    /// The style and flow the core was last given; `applySettings` sends a change.
    private var appliedStyle = ""
    private var appliedClassic = false
    /// The music as SURI's tracker was tuned on: MilkDrop's consecutive 576-sample chunks, played out
    /// at the audio's own rate. The views' PCM is one decimated slice per ~100 ms tap buffer.
    private let tap = WinampModernWaveformTap(consumerId: "dancer")
    private var lastChunk: Int?
    private var lastLevels: (Float, Float, Float) = (0, 0, 0)
    private let spectrum = HostSpectrum()
    /// The style catalog (id, name, without Auto), written by a successful load, read by the menu.
    private let catalogLock = NSLock()
    private var styleCatalog: [(String, String)] = []
    /// Rocketbox avatars being fetched (main thread only), shown disabled in the menu.
    var downloading = Set<String>()

    private init() {}

    var isEnabled: Bool { UserDefaults.standard.bool(forKey: Self.enabledKey) }
    var isBlended: Bool { !UserDefaults.standard.bool(forKey: Self.solidKey) }
    /// The paint's grey level, or nil for the model's own colors.
    var paint: Float? { Self.paints.first { $0.id == Self.chosenPaint }?.grey }

    /// Render thread, once per drawn frame of any view. Applies the settings, steps the dance through
    /// the music played out since the last step and skins it; true when there is a mesh to draw. The
    /// first call after the dancer is turned on starts loading in the background; a call after it is
    /// turned off stops it.
    func advance(now: CFTimeInterval) -> Bool {
        let enabled = isEnabled
        lock.lock()
        defer { lock.unlock() }
        guard enabled else {
            switch phase {
            case .running(let core):
                DancerCore_stop(core.pointer)
                phase = .ready(core)
                DispatchQueue.main.async { self.tap.stop() }  // the consumer table is main's
            case .failed:
                phase = .idle  // a failed load is tried again when the dancer is turned back on
            case .idle, .loading, .ready:
                break
            }
            return false
        }
        let folder = Self.chosenCharacter
        let core: Core
        switch phase {
        case .idle:
            guard let made = Core(folder: folder) else { phase = .failed; return false }
            phase = .loading(made)
            DispatchQueue.main.async { self.tap.start() }
            DispatchQueue.global(qos: .userInitiated).async { self.load(made) }
            return false
        case .loading, .failed:
            return false
        case .ready(let ready) where ready.folder == folder:
            core = ready
            start(ready, now: now)
        case .running(let running) where running.folder == folder:
            core = running
        case .ready, .running:
            phase = .idle  // the chosen character changed: the next call loads it
            return false
        }
        applySettings(core)
        let c = core.pointer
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
                for _ in 0..<missed { DancerCore_update(c, lastLevels.0, lastLevels.1, lastLevels.2, chunkDt) }
                lastLevels = bands(left: chunk.left, right: chunk.right)
                DancerCore_update(c, lastLevels.0, lastLevels.1, lastLevels.2, chunkDt)
                lastChunk = chunk.number
            }
        } else {
            DancerCore_update(c, 0, 0, 0, wallDt)  // no music: the dance idles on wall time
        }
        DancerCore_skin(c)
        frameGeneration &+= 1
        return true
    }

    /// Starts the dance on a ready core. Caller holds `lock`.
    private func start(_ core: Core, now: CFTimeInterval) {
        DispatchQueue.main.async { self.tap.start() }  // a no-op unless turned off and on again
        lastChunk = nil
        lastAdvance = now
        let defaults = UserDefaults.standard
        appliedClassic = defaults.bool(forKey: Self.classicKey)
        appliedStyle = defaults.string(forKey: Self.styleKey) ?? ""
        DancerCore_setFlow(core.pointer, appliedClassic ? 0 : 1)
        // 0.65: SURI's Medium activity (tuning.json activityLevels.medium), its default.
        DancerCore_start(core.pointer, appliedStyle, UInt64.random(in: 0...UInt64.max), 0.65)
        phase = .running(core)
    }

    /// Sends the style and flow when the menu or a key changed them. Caller holds `lock`.
    private func applySettings(_ core: Core) {
        let defaults = UserDefaults.standard
        let classic = defaults.bool(forKey: Self.classicKey)
        if classic != appliedClassic {
            DancerCore_setFlow(core.pointer, classic ? 0 : 1)
            appliedClassic = classic
        }
        let style = defaults.string(forKey: Self.styleKey) ?? ""
        if style != appliedStyle {
            DancerCore_setStyle(core.pointer, style)
            appliedStyle = style
        }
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
    /// and the indices. Does nothing unless a character is loaded.
    func withMesh(_ body: (DancerMesh) -> Void) {
        lock.lock()
        defer { lock.unlock() }
        guard let core = loaded?.pointer else { return }
        var scale: Float = 1
        var offset: (Float, Float, Float) = (0, 0, 0)
        withUnsafeMutableBytes(of: &offset) { DancerCore_placement(core, &scale, $0.baseAddress!.assumingMemoryBound(to: Float.self)) }
        var textureSize = 0
        let texture = DancerCore_texture(core, &textureSize)
        var color: (Float, Float, Float, Float) = (1, 1, 1, 1)
        withUnsafeMutableBytes(of: &color) { DancerCore_baseColor(core, $0.baseAddress!.assumingMemoryBound(to: Float.self)) }
        body(DancerMesh(
            vertexCount: Int(DancerCore_vertexCount(core)), indexCount: Int(DancerCore_indexCount(core)),
            positions: DancerCore_positions(core), normals: DancerCore_normals(core),
            uvs: DancerCore_uvs(core), indices: DancerCore_indices(core),
            scale: scale, offset: offset, baseColor: color,
            texture: texture.map { UnsafeRawBufferPointer(start: $0, count: textureSize) },
            generation: frameGeneration, loadGeneration: loadGeneration))
    }

    /// The core a character is loaded into and dancing on, if any. Caller holds `lock`.
    private var loaded: Core? {
        switch phase {
        case .ready(let core), .running(let core): return core
        case .idle, .loading, .failed: return nil
        }
    }

    /// Background queue, without the lock: nothing else touches the core while it is `.loading`, and
    /// a render thread must not wait the second a load takes.
    private func load(_ core: Core) {
        // a chosen folder that is gone (a removed character) dances the default
        let character = DancerCharacters.directory(of: core.folder) != nil ? core.folder : Self.defaultCharacter
        let models = DancerCharacters.directory(of: character)?.path ?? ""
        let dance = DancerCharacters.bundledDirectory?.deletingLastPathComponent().appendingPathComponent("dance").path ?? ""
        var reason = [CChar](repeating: 0, count: 512)
        let ok = DancerCore_load(core.pointer, models, character, dance, &reason, reason.count) == 1
        if ok {
            let styles = (0..<DancerCore_styleCount(core.pointer)).map {
                (String(cString: DancerCore_styleId(core.pointer, $0)), String(cString: DancerCore_styleName(core.pointer, $0)))
            }
            catalogLock.withLock { styleCatalog = styles }
        }
        let current = lock.withLock { () -> Bool in
            loadGeneration &+= 1
            guard Self.chosenCharacter == core.folder else {  // chosen while loading: the next call loads it
                phase = .idle
                return false
            }
            if ok, let trace = ProcessInfo.processInfo.environment["NULLPLAYER_DANCER_TRACE"] {
                DancerCore_setTraceFile(core.pointer, trace)  // SURI's beat trace (skills/dancer § Debugging)
            }
            phase = ok ? .ready(core) : .failed
            return true
        }
        guard !ok, current else { return }
        let why = String(cString: reason)
        NSLog("Dancer: %@", why)
        DispatchQueue.main.async {
            self.tap.stop()
            UserDefaults.standard.set(false, forKey: Self.enabledKey)
            Self.alert("Dancer: \(why.isEmpty ? "the figure could not be loaded" : why)")
        }
    }

    /// The content's dance styles (id, name), without Auto; empty until a character has loaded.
    func styles() -> [(String, String)] {
        catalogLock.withLock { styleCatalog }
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
