import AppKit
import CryptoKit

/// The skins Skin Search and Favorites list and `SkinPerSong` picks from: every skin installed on this Mac and,
/// for Skin Search, nullplayer.fyi's catalog of certified skins. It knows nothing of any one family: a local skin is its
/// family's own Skins-menu row (`ContextMenuBuilder.allSkinRows`), applied by sending that row's action,
/// which switches to the family first when another is on screen. Preview pictures live in `SkinPreviewStore`.
@MainActor
enum SkinCatalog {
    /// Posted once a skin's removal is done, which can be after the menu command returns.
    nonisolated static let didRemoveSkin = Notification.Name("SkinCatalogDidRemoveSkin")

    struct LocalSkin {
        let mode: PlayerUIMode
        let row: NSMenuItem
        var name: String { row.title }
        var slug: String { SkinCatalog.slug(mode: mode, name: name) }
        /// Names this skin's snapshot. Family-qualified, so Original and Metal skins with one name stay apart,
        /// and prefixed, so it never equals a site slug. The name's digest keeps "Foo (Blue)" and "Foo-Blue",
        /// which share a slug, apart. The slug is capped so the snapshot's file name stays within 255 bytes;
        /// the digest still tells long names apart. A slug is ASCII, so the cap cannot split a character.
        var previewKey: String {
            let digest = SHA256.hash(data: Data(name.utf8)).prefix(4).map { String(format: "%02x", $0) }.joined()
            return "local-\(mode.rawValue)-\(slug.prefix(150))-\(digest)"
        }
        /// On screen now: a `.wal` row stays ticked while another family is shown.
        var isShown: Bool { row.state == .on && mode == WindowManager.shared.uiMode }
        /// The skin's file when it is a Classic `.wsz` in the Skins folder, read once from the row in `localSkins()`.
        let classicFile: URL?

        @MainActor func apply() {
            if let action = row.action { NSApp.sendAction(action, to: row.target, from: row) }
        }
    }

    /// One row of the site's `/app/skins.json`: `[slug, name, family, …]`; columns past the third are ignored.
    struct ServerSkin: Decodable, Equatable {
        let slug: String
        let name: String
        let family: String

        init(slug: String, name: String, family: String) {
            self.slug = slug
            self.name = name
            self.family = family
        }

        init(from decoder: Decoder) throws {
            var row = try decoder.unkeyedContainer()
            slug = try row.decode(String.self)
            name = try row.decode(String.self)
            family = try row.decode(String.self)
        }
    }

    /// `NULLPLAYER_SITE_URL` points it at a local build of the site (`npx @11ty/eleventy --serve`).
    static let siteURL = resolveSiteURL(ProcessInfo.processInfo.environment["NULLPLAYER_SITE_URL"])

    /// The override when it is an absolute http(s) URL with a host; `localhost:8000` parses as a URL too,
    /// with `localhost` as its scheme, so it falls back to the production site like any other bad value.
    nonisolated static func resolveSiteURL(_ override: String?) -> URL {
        let production = URL(string: "https://nullplayer.fyi")!
        guard let override, let url = URL(string: override), let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme), url.host != nil else { return production }
        return url
    }

    /// The site's thumbnail of a catalog skin; `slug` passed `decodeCatalog`, so it is a safe file name.
    static func thumbnailURL(slug: String) -> URL { siteURL.appending(path: "img/thumb/\(slug).webp") }

    /// A Classic row's `representedObject` is the skin's file URL (`ContextMenuBuilder.skinRows`); the
    /// one place that reads it.
    static func localSkins() -> [LocalSkin] {
        ContextMenuBuilder.allSkinRows().map { skin in
            let file = skin.mode == .classic ? (skin.row.representedObject as? URL)?.standardizedFileURL : nil
            return LocalSkin(mode: skin.mode, row: skin.row, classicFile: file)
        }
    }

    /// The family's slug prefix on nullplayer.fyi (`/img/thumb/<prefix>-<name>.webp`).
    nonisolated static func sitePrefix(_ mode: PlayerUIMode) -> String {
        switch mode {
        case .classic: return "classic"
        case .winampModern, .cube: return "modern"
        case .modern, .metal: return "original"
        case .wmp: return "wmp"
        case .audion: return "audion"
        case .sonique: return "sonique"
        case .aimp: return "aimp"
        case .plexamp: return "plexamp"
        }
    }

    /// The families the window's family filter offers. A family is its `sitePrefix`, the one name an installed
    /// skin and a listed one share, so Original stands for Original-Metal too, as in the Skins menu.
    nonisolated static let filterFamilies = PlayerUIMode.allCases.filter {
        $0.isAvailable && $0 != .cube && $0 != .metal
    }

    /// Whether the skin named by `slug` is of `family`; nil is every family.
    nonisolated static func isSlug(_ slug: String, of family: PlayerUIMode?) -> Bool {
        family.map { slug == sitePrefix($0) || slug.hasPrefix(sitePrefix($0) + "-") } ?? true
    }

    /// The site's slug: the family prefix, then the name lowercased with every run of other
    /// characters as one `-` ("Base 2.91" → `classic-base-2-91`).
    nonisolated static func slug(mode: PlayerUIMode, name: String) -> String {
        let words = name.lowercased().split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }
        return ([sitePrefix(mode)] + words.map(String.init)).joined(separator: "-")
    }

    /// Classic skins on nullplayer.fyi carry the Classic prefix; the Webamp Classic tab lists them instead.
    nonisolated static func isClassicSlug(_ slug: String) -> Bool { isSlug(slug, of: .classic) }

    /// A slug names a thumbnail file on disk, so only the characters `slug(mode:name:)` produces pass.
    /// Rows with any other slug are skipped; the rest of the catalog still loads.
    nonisolated static func decodeCatalog(_ data: Data) throws -> [ServerSkin] {
        try JSONDecoder().decode([ServerSkin].self, from: data).filter { row in
            !row.slug.isEmpty && row.slug.allSatisfy { ($0.isASCII && ($0.isLowercase || $0.isNumber)) || $0 == "-" }
        }
    }

    /// The only request Skin Search makes that is counted on the server: it carries no identifier
    /// beyond the app version in its User-Agent (see PRIVACY.md).
    static func fetchServerCatalog() async throws -> [ServerSkin] {
        var request = URLRequest(url: siteURL.appending(path: "app/skins.json"), timeoutInterval: 15)
        request.setValue("NullPlayer/\(BundleHelper.appVersion)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try decodeCatalog(data)
    }
}
