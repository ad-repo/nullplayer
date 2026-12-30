import AppKit

/// The skins the user starred, of any family. A star is kept by family and name, not by file, so it
/// outlives removing the skin and is there again when a skin of that name is installed.
@MainActor
struct SkinFavorites {
    static let defaultsKey = "favoriteSkins"
    static let didChange = Notification.Name("SkinFavoritesDidChange")

    var defaults = UserDefaults.standard

    private var ids: [String] { defaults.stringArray(forKey: Self.defaultsKey) ?? [] }

    /// The name in lowercase: installing `aqua.wsz` over `Aqua.wsz` renames the skin, which keeps its star.
    private static func id(_ skin: SkinCatalog.LocalSkin) -> String { "\(skin.mode.rawValue)/\(skin.name.lowercased())" }

    func contains(_ skin: SkinCatalog.LocalSkin) -> Bool { ids.contains(Self.id(skin)) }

    /// The starred ones of `skins`, in their order: Search Skins', family by family.
    func among(_ skins: [SkinCatalog.LocalSkin]) -> [SkinCatalog.LocalSkin] {
        let starred = Set(ids)
        return skins.filter { starred.contains(Self.id($0)) }
    }

    func toggle(_ skin: SkinCatalog.LocalSkin) {
        let id = Self.id(skin)
        defaults.set(contains(skin) ? ids.filter { $0 != id } : ids + [id], forKey: Self.defaultsKey)
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }
}

extension ContextMenuBuilder {
    /// The Skins menu's Favorites: star the skin on screen, step through the starred skins, or pick one.
    /// The commands are never greyed: the menu bar rebuilds this menu only when it opens, so a greyed row's
    /// shortcut would stay dead after the first star. Each reads the current state and may do nothing; the
    /// first row says so for a skin without a row to star (NullPlayer-Silver, an unskinned player, cPro-Cube).
    @MainActor
    static func favoriteSkinsMenuItem(skins: [SkinCatalog.LocalSkin], favorites: SkinFavorites) -> NSMenuItem {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let shown = skins.first(where: \.isShown)
        let title = shown.map { favorites.contains($0) ? "Remove “\($0.name)” from Favorites" : "Add “\($0.name)” to Favorites" }
        let star = skinMenuItem(title ?? "This Skin Can’t Be a Favorite", #selector(MenuActions.toggleFavoriteSkin))
        star.keyEquivalent = "d"
        menu.addItem(star)
        menu.addItem(.separator())
        let starred = favorites.among(skins)
        // ⇧⌘] and ⇧⌘[ by their shifted characters: a shifted "]" would answer ⌘], Next Skin's key.
        for (title, action, key) in [("Next Favorite", #selector(MenuActions.selectNextFavoriteSkin), "}"),
                                     ("Previous Favorite", #selector(MenuActions.selectPreviousFavoriteSkin), "{")] {
            let item = skinMenuItem(title, action)
            item.keyEquivalent = key
            item.keyEquivalentModifierMask = [.command, .shift]
            menu.addItem(item)
        }
        let perSong = skinMenuItem("Change Skin with Each Song", #selector(MenuActions.toggleSkinPerSong))
        perSong.state = SkinPerSong.shared.isOn ? .on : .off
        menu.addItem(perSong)
        if !starred.isEmpty { menu.addItem(.separator()) }
        for skin in starred {
            let row = skin.row.copy() as! NSMenuItem
            row.title = "\(skin.name) (\(skin.mode.displayName))"
            row.state = skin.isShown ? .on : .off
            menu.addItem(row)
        }
        let item = NSMenuItem(title: "Favorites", action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }
}

extension MenuActions {
    @MainActor @objc func toggleFavoriteSkin() {
        // The bundled NullPlayer-Silver, an unskinned window and cPro-Cube have no row to star.
        guard let shown = SkinCatalog.localSkins().first(where: \.isShown) else { return NSSound.beep() }
        SkinFavorites().toggle(shown)
    }

    @MainActor @objc func selectNextFavoriteSkin() { Self.pick(Self.favoriteSkinRow(steppingBy: 1)) }
    @MainActor @objc func selectPreviousFavoriteSkin() { Self.pick(Self.favoriteSkinRow(steppingBy: -1)) }

    @MainActor static func favoriteSkinRow(steppingBy step: Int) -> NSMenuItem? {
        favoriteSkin(steppingBy: step, among: SkinFavorites().among(SkinCatalog.localSkins()))?.row
    }

    /// The skin `step` from the one on screen among the starred skins of every family, wrapping; from a
    /// skin without a star, the first or the last. Nil without favorites.
    @MainActor static func favoriteSkin(steppingBy step: Int, among starred: [SkinCatalog.LocalSkin]) -> SkinCatalog.LocalSkin? {
        index(steppingBy: step, from: starred.firstIndex(where: \.isShown), count: starred.count).map { starred[$0] }
    }
}
