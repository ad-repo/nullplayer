import Foundation

struct WinampModernAdditionalMount {
    let logicalRoot: String
    let provider: WalResourceProvider
}

/// Headless Phase 2 result: validated resources, expanded XML, registries, and a retained graph.
/// It intentionally owns no renderer, host playback adapter, or MAKI interpreter.
final class WinampModernLoadedSkin {
    let archive: WalArchive
    let vfs: WalVirtualFileSystem
    let document: WalExpandedXMLDocument
    let runtime: WasabiSkinRuntime
    let configuration: WinampModernConfiguration
    /// What the skin declared, measured before the graph existed (Phase 13.2).
    let surfaceInventory: WinampModernSurfaceInventory
    /// Which missing surfaces got a synthetic window, and why the others did not.
    let surfaceSynthesis: WasabiSurfaceSynthesizer.Result

    init(archive: WalArchive, vfs: WalVirtualFileSystem,
         document: WalExpandedXMLDocument, runtime: WasabiSkinRuntime,
         configuration: WinampModernConfiguration,
         surfaceInventory: WinampModernSurfaceInventory,
         surfaceSynthesis: WasabiSurfaceSynthesizer.Result) {
        self.archive = archive
        self.vfs = vfs
        self.document = document
        self.runtime = runtime
        self.configuration = configuration
        self.surfaceInventory = surfaceInventory
        self.surfaceSynthesis = surfaceSynthesis
    }

    /// The skin's one active colour theme, shared by every renderer and hosted surface it owns
    /// (Phase 13.5). Lazily built so a headless load that never renders pays nothing.
    lazy var themeCoordinator = WinampModernThemeCoordinator(loadedSkin: self)

    func teardown() { runtime.teardown() }

    /// Per-skin compatibility report from load-time diagnostics (missing resources/groups, unresolved
    /// predefined bases, etc.). A successful load with warnings is `.degraded`. To include runtime
    /// unsupported-MAKI-method demand, fold in `scriptRuntime.unsupportedMethodCalls` via
    /// `compatibilityReport(withRuntime:)`.
    var compatibilityReport: WinampModernCompatibilityReport {
        WinampModernCompatibilityReport(diagnostics: runtime.diagnostics)
    }

    func compatibilityReport(withRuntime scriptRuntime: WinampModernScriptRuntime)
        -> WinampModernCompatibilityReport {
        WinampModernCompatibilityReport(diagnostics: runtime.diagnostics + scriptRuntime.scriptFailures,
                                        unsupportedMethodCalls: scriptRuntime.unsupportedMethodCalls)
    }
}

final class WinampModernSkinLoader {
    let archiveLimits: WalArchiveLimits
    let xmlLimits: WalXMLLimits
    let engineStore: ClassicProEngineStore?
    /// Where installed skins are searched for a sibling (`../<Skin>/`) after the archive's own
    /// directory. Tests pass their own so the user's installed skins cannot answer for them.
    let installedSkinsDirectory: URL

    init(archiveLimits: WalArchiveLimits = .production, xmlLimits: WalXMLLimits = .production,
         engineStore: ClassicProEngineStore? = .shared,
         installedSkinsDirectory: URL = WinampModernSkinImporter.defaultDestinationDirectory()) {
        self.archiveLimits = archiveLimits
        self.xmlLimits = xmlLimits
        self.engineStore = engineStore
        self.installedSkinsDirectory = installedSkinsDirectory
    }

    /// `settingsScope`: stores the skin's settings apart from its own, seeded from them — each cube
    /// face passes its own, so faces wearing one skin keep independent settings. Nil everywhere else.
    func load(from archiveURL: URL, additionalMounts: [WinampModernAdditionalMount] = [],
              settingsScope: String? = nil) throws -> WinampModernLoadedSkin {
        guard archiveURL.pathExtension.lowercased() == "wal" else {
            throw WalFailure(WalDiagnostic(.unsupportedContainer, "Winamp Modern skins must use the .wal extension."))
        }
        let archive = try WalArchive(url: archiveURL, limits: archiveLimits)
        let mountName = Self.mountName(of: archiveURL)
        let vfs = try WalVirtualFileSystem(skinName: mountName, skin: archive)
        // Attach the user-supplied ClassicPro engine (once, reused across all cPro skins) at the
        // logical path cPro-Bento's include resolves to. Non-cPro skins simply never reference it.
        var mounts = additionalMounts
        if let engineStore, engineStore.isInstalled {
            mounts.append(WinampModernAdditionalMount(
                logicalRoot: ClassicProEngineStore.logicalMountRoot,
                provider: try engineStore.provider(limits: archiveLimits)))
        }
        for mount in mounts { try vfs.mount(mount.provider, at: mount.logicalRoot) }
        vfs.siblingMountResolver = { [archiveLimits, installedSkinsDirectory] name in
            try Self.installedSkin(named: name, near: archiveURL, installedIn: installedSkinsDirectory,
                                   limits: archiveLimits)
        }
        let entryPath = "/Skins/\(mountName)/\(archive.skinXMLPath)"
        let loaded = try WalXMLDocumentLoader(vfs: vfs, limits: xmlLimits).load(entryPath: entryPath)
        WasabiXMLMacroResolver.resolve(in: loaded)
        // Take stock of the skin's declared surfaces and append windows for the ones it leaves out,
        // *before* initialization, so synthetic XML is registered, validated, instantiated, and
        // script-bound by exactly the same passes as everything the skin wrote (Phase 13.2).
        let inventory = WinampModernSurfaceInventory.build(document: loaded)
        let synthesis = WasabiSurfaceSynthesizer.synthesize(
            document: loaded, inventory: inventory, limits: xmlLimits,
            // Choosing a standard frame means asking whether its script actually builds a client
            // area, and that answer is in the compiled MAKI rather than in the markup. Resolution
            // mirrors `WasabiSkinInitializer.resolveSkinResource`: XML-relative first, then the
            // fixed `@SKINPATH@` mount.
            scriptReader: { rawPath, source in
                let resolved = (try? vfs.resolve(rawPath, relativeTo: source.path, location: source))
                    ?? (try? vfs.resolve("@SKINPATH@/\(rawPath)", relativeTo: source.path,
                                         location: source))
                guard let resolved else { return nil }
                return try? vfs.data(at: resolved.logicalPath, location: source)
            })
        let document = synthesis.document
        let runtime = try WasabiSkinInitializer(vfs: vfs,
                                                maximumObjectCount: xmlLimits.maximumExpandedNodeCount)
            .initialize(document: document)
        for diagnostic in archive.diagnostics + inventory.diagnostics { runtime.record(diagnostic) }
        // Before anything can read it: a skin's scripts lay its windows out from these values inside
        // `onScriptLoaded`, so a first-run seed applied afterwards would arrive a whole layout late.
        let configuration = settingsScope.map {
            WinampModernConfiguration(namespace: "\(mountName)_\($0)", seededFrom: mountName)
        } ?? WinampModernConfiguration(namespace: mountName)
        WinampModernConfigDefaults.apply(document: document, configuration: configuration)
        // Claim the holders the skin left open for a host component, before any script can read
        // `hold` (BB18). This is the whole of what makes Big Bento's waveform-seeker strip reachable
        // — the skin's own gate is that param. After the configuration exists, because the claim is
        // the user's per-skin choice to decline.
        WinampModernAvailableComponents.claim(in: runtime.graph) { kind in
            switch kind {
            case .waveformSeeker:
                return WinampModernSkinState.waveformSeekerEnabled(in: configuration)
            default:
                return true
            }
        }
        return WinampModernLoadedSkin(archive: archive, vfs: vfs, document: document, runtime: runtime,
                                      configuration: configuration,
                                      surfaceInventory: inventory, surfaceSynthesis: synthesis)
    }

    /// Finds the installed `.wal` whose mount name is `name` — the overlay skins (Big Bento Modern
    /// Light and the Windows 10 Light edition) pull most of their includes out of the base skin's
    /// directory by name. The archive's own directory is searched first so a `.wal` opened from
    /// `~/Downloads`, or by the render-dump harness, finds the sibling sitting next to it.
    ///
    /// Matching is done on the *sanitized* mount name, case-insensitively, so no string the skin
    /// supplies is ever turned into a host path.
    private static func installedSkin(named name: String, near archiveURL: URL, installedIn installed: URL,
                                      limits: WalArchiveLimits) throws -> WalResourceProvider? {
        let wanted = name.lowercased()
        var searched: Set<String> = []
        for directory in [archiveURL.deletingLastPathComponent(), installed] {
            guard searched.insert(directory.standardizedFileURL.path).inserted else { continue }
            let contents = (try? FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: nil)) ?? []
            for candidate in contents where candidate.pathExtension.lowercased() == "wal" {
                let mountName = Self.mountName(of: candidate)
                guard mountName.lowercased() == wanted,
                      candidate.standardizedFileURL != archiveURL.standardizedFileURL else { continue }
                return try WalArchive(url: candidate, limits: limits)
            }
        }
        return nil
    }

    /// The name a `.wal` mounts under, which is also its configuration namespace.
    static func mountName(of archiveURL: URL) -> String {
        safeMountName(archiveURL.deletingPathExtension().lastPathComponent)
    }

    private static func safeMountName(_ name: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " ._-"))
        let scalars = name.unicodeScalars.map { allowed.contains($0) ? Character(String($0)) : "_" }
        let result = String(scalars).trimmingCharacters(in: .whitespacesAndNewlines)
        return result.isEmpty ? "ImportedSkin" : result
    }
}
