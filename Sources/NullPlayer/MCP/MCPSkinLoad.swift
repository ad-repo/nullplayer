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

    /// For Next/Previous Skin and Next/Previous Favorite, the skin row the command steps to, chosen before it is
    /// fired, so `settle` waits for that skin and the answer names it. Any other entry as it is.
    @MainActor
    static func stepped(_ entry: MCPMenu.Entry) throws -> MCPMenu.Entry {
        let row: NSMenuItem?
        switch entry.item.action {
        case #selector(MenuActions.selectNextSkin): row = MenuActions.skinRow(steppingBy: 1)
        case #selector(MenuActions.selectPreviousSkin): row = MenuActions.skinRow(steppingBy: -1)
        case #selector(MenuActions.selectNextFavoriteSkin): row = MenuActions.favoriteSkinRow(steppingBy: 1)
        case #selector(MenuActions.selectPreviousFavoriteSkin): row = MenuActions.favoriteSkinRow(steppingBy: -1)
        default: return entry
        }
        guard let row else { throw MCPToolError("\(entry.path): there is no skin to step to.") }
        return MCPMenu.Entry(path: "\(entry.path): \(row.title)", item: row, isCurrent: false)
    }

    /// Whether `item` is a skin pick whose load `settle` waits for.
    @MainActor
    static func isSkinPick(_ item: NSMenuItem) -> Bool { picked(item) != nil }

    /// Whether `item` picks a skin, whether its load is waited for or not. Its title is then the
    /// skin's own name, so an ellipsis in it is no dialog ("drop...." is a Classic skin's menu title).
    @MainActor
    static func isSkinRow(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(MenuActions.selectClassicSkin(_:)), #selector(MenuActions.selectModernFamilySkin(_:)):
            return true
        default:
            return isSkinPick(item)
        }
    }

    /// Whether a loaded skin's path is the one `item` picks, for an item whose load can finish after
    /// the click; nil for any other item. The family's Skins menu puts the archive or the skin's name
    /// on the item (`ContextMenuBuilder+SkinFamilies`).
    @MainActor
    static func picked(_ item: NSMenuItem) -> ((String) -> Bool)? {
        switch item.action {
        case #selector(MenuActions.selectWinampModernSkin(_:)):
            guard let archive = item.representedObject as? URL else { return nil }
            return { $0 == archive.path }
        case #selector(MenuActions.selectAudionFace(_:)):
            guard let name = item.representedObject as? String else { return nil }
            // A face is a folder named in full: its dot is not an extension ("BiPolar 1.0").
            return { URL(fileURLWithPath: $0).lastPathComponent.caseInsensitiveCompare(name) == .orderedSame }
        case #selector(MenuActions.selectWMPSkin(_:)), #selector(MenuActions.selectSoniqueSkin(_:)),
             #selector(MenuActions.selectAIMPSkin(_:)), #selector(MenuActions.selectPlexampSkin(_:)):
            guard let name = item.representedObject as? String else { return nil }
            // Named by its file without the extension, so "corona.wmz.wmz" is "corona.wmz": matching
            // the full file name too would take corona.wmz's own file for that pick.
            return { URL(fileURLWithPath: $0).deletingPathExtension().lastPathComponent.caseInsensitiveCompare(name) == .orderedSame }
        default:
            return nil
        }
    }
}
