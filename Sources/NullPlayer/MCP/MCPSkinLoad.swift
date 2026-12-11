import AppKit

/// What a `skin` pick waits for before it answers, so a caller (a model, or a script capturing the
/// skin) never acts on the skin that was on screen before.
///
/// A skin file whose load can finish after the click returns (a `.wal` archive; a `.wmz`, Audion
/// face, Sonique or AIMP skin, loaded off the main thread) is waited for until no load holds the
/// loader (`SkinLoadingOverlay`) and the skin on screen is the one picked
/// (`WindowManager.hostedSkinIdentity`). Every other pick (a Classic or Original skin, a family
/// switch, a setting) has loaded by the time the click returns. Reads shared state only: no family's
/// load path changes.
enum MCPSkinLoad {
    /// The longest a load is waited for: the corpus's largest AIMP decks load in about 5 s.
    static let limit: TimeInterval = 60

    @MainActor
    static func settle(_ entry: MCPMenu.Entry) async throws -> String {
        guard let isPicked = picked(entry.item) else {
            await MCPMenu.settleMainLoop()
            return ""
        }
        let deadline = Date().addingTimeInterval(limit)
        var shown: String?
        repeat {
            try? await Task.sleep(nanoseconds: 100_000_000)
            shown = WindowManager.shared.hostedSkinIdentity
            if !SkinLoadingOverlay.shared.isShowing, let shown, isPicked(shown) { return " (loaded)" }
        } while Date() < deadline
        let onScreen = shown.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "the family's fallback"
        throw MCPToolError("\(entry.path) did not load within \(Int(limit)) s; on screen: \(onScreen).")
    }

    /// Whether `item` is a skin pick whose load `settle` waits for.
    @MainActor
    static func isSkinPick(_ item: NSMenuItem) -> Bool { picked(item) != nil }

    /// Whether a loaded skin's path is the one `item` picks, for an item whose load can finish after
    /// the click; nil for any other item. The family's Skins menu puts the archive or the skin's name
    /// on the item (`ContextMenuBuilder+SkinFamilies`).
    @MainActor
    static func picked(_ item: NSMenuItem) -> ((String) -> Bool)? {
        switch item.action {
        case #selector(MenuActions.selectWinampModernSkin(_:)):
            guard let archive = item.representedObject as? URL else { return nil }
            return { $0 == archive.path }
        case #selector(MenuActions.selectWMPSkin(_:)), #selector(MenuActions.selectAudionFace(_:)),
             #selector(MenuActions.selectSoniqueSkin(_:)), #selector(MenuActions.selectAIMPSkin(_:)):
            guard let name = item.representedObject as? String else { return nil }
            // The file's name, with or without its extension: an Audion face is a folder whose name
            // can end in what reads as one ("BiPolar 1.0").
            return { path in
                let file = URL(fileURLWithPath: path)
                return [file.lastPathComponent, file.deletingPathExtension().lastPathComponent]
                    .contains { $0.caseInsensitiveCompare(name) == .orderedSame }
            }
        default:
            return nil
        }
    }
}
