import AppKit

/// Skins ▸ Search Skins…: one window over every skin family. **This Mac** lists the skins installed
/// here, each with a preview, and a click applies one whatever family is on screen. **nullplayer.fyi**
/// lists the site's certified skins of every family but Classic, with its thumbnails. **Webamp
/// Classic** searches the Webamp Skin Museum's Classic skins; a click on one not installed here
/// downloads it into the Skins folder and applies it. On either server tab a card for a skin
/// installed here applies it, and on nullplayer.fyi any other card only shows the picture. A plain
/// macOS window in every family, like the sound effect windows: not skinned and not docked, so a
/// skin switch leaves it open.
final class SkinSearchWindowController: NSWindowController, NSWindowDelegate, NSSearchFieldDelegate,
    NSCollectionViewDataSource, NSCollectionViewDelegate {
    private static var shared: SkinSearchWindowController?

    static func show() {
        let controller = shared ?? SkinSearchWindowController()
        shared = controller
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
    }

    enum Source: Int {
        case mac, favorites, site, webamp
    }

    struct Card {
        let name: String
        /// The family's name: this Mac's family, or the server's.
        let family: String
        /// The installed skin a click applies.
        let local: SkinCatalog.LocalSkin?
        /// A server's picture of the skin, or where its saved copy is looked up when `mayDownload` is false.
        let thumbnail: URL?
        /// Whether a server lists the skin, so its picture may be fetched when no copy is saved.
        let mayDownload: Bool
        /// A Webamp museum skin, which a click installs when it is not installed here.
        let museum: WebampMuseum.Skin?
        var installed: Bool { local != nil }
        /// The picture's cache key: the installed skin's snapshot when there is one, else the server's picture.
        var previewKey: String { local?.previewKey ?? thumbnail?.absoluteString ?? name }
    }

    private let searchField = NSSearchField()
    /// All Families, then `SkinCatalog.filterFamilies` in order.
    private let familyPicker = NSPopUpButton()
    private let sourcePicker = NSSegmentedControl(labels: ["This Mac", "Favorites", "nullplayer.fyi", "Webamp Classic"],
                                                  trackingMode: .selectOne, target: nil, action: nil)
    private let status = NSTextField(labelWithString: "")
    private let loadMore = NSButton(title: "Load More", target: nil, action: nil)
    private let grid = NSCollectionView()
    private var cards: [Card] = []
    /// The skins installed here, read from disk when the window gains focus; typing only filters it.
    private var installed: [SkinCatalog.LocalSkin] = []
    private var serverSkins: [SkinCatalog.ServerSkin]?
    private var serverFetch: Task<Void, Never>?
    /// Why the last catalog request failed; shown on the site tab only.
    private var catalogError: String?

    /// The museum's results for `museumQuery`, one page or more.
    private var museumSkins: [WebampMuseum.Skin] = []
    private var museumQuery: String?
    private var museumHasMore = false
    private var museumSearch: Task<Void, Never>?
    /// What the Webamp tab's status line says instead of the count: a search, a download, or why one failed.
    private var museumNote: String?
    /// The installed Classic skins' files by the MD5 of their contents, so a museum skin installed here is matched exactly.
    private var installedByMD5: [String: URL] = [:]
    private var installing = false

    private var source: Source { Source(rawValue: sourcePicker.selectedSegment) ?? .mac }
    /// A museum request is in flight; `museumSearch` is cleared when the current one finishes or is cancelled.
    private var museumLoading: Bool { museumSearch != nil }
    /// The family picked in the filter; nil for all. The museum has only Classic skins, so its tab ignores it.
    private var family: PlayerUIMode? {
        let index = familyPicker.indexOfSelectedItem - 1
        return SkinCatalog.filterFamilies.indices.contains(index) ? SkinCatalog.filterFamilies[index] : nil
    }
    private var query: String { searchField.stringValue.trimmingCharacters(in: .whitespaces) }

    private init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 780, height: 520),
                              styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        window.title = "Search Skins"
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 740, height: 300)
        window.setAccessibilityIdentifier("SkinSearchWindow")
        super.init(window: window)
        window.delegate = self
        buildContent()
        window.center()
        NotificationCenter.default.addObserver(self, selector: #selector(favoritesChanged),
                                               name: SkinFavorites.didChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(skinRemoved),
                                               name: SkinCatalog.didRemoveSkin, object: nil)
    }

    @objc private func favoritesChanged() { refresh() }

    /// The window is key again before the removal its alert confirmed has started, so that reload still lists the skin.
    @objc private func skinRemoved() {
        reloadInstalled()
        refresh()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func buildContent() {
        guard let content = window?.contentView else { return }
        searchField.placeholderString = "Skin name"
        searchField.delegate = self
        familyPicker.addItems(withTitles: ["All Families"] + SkinCatalog.filterFamilies.map(\.displayName))
        familyPicker.target = self
        familyPicker.action = #selector(familyChanged)
        familyPicker.setAccessibilityLabel("Skin family")
        sourcePicker.selectedSegment = Source.mac.rawValue
        sourcePicker.target = self
        sourcePicker.action = #selector(sourceChanged)
        status.textColor = .secondaryLabelColor
        status.lineBreakMode = .byTruncatingTail
        loadMore.bezelStyle = .inline
        loadMore.controlSize = .small
        loadMore.target = self
        loadMore.action = #selector(loadMoreMuseumSkins)
        loadMore.isHidden = true

        let layout = NSCollectionViewFlowLayout()
        layout.itemSize = NSSize(width: 180, height: 150)
        layout.minimumInteritemSpacing = 10
        layout.minimumLineSpacing = 10
        layout.sectionInset = NSEdgeInsets(top: 10, left: 10, bottom: 10, right: 10)
        grid.collectionViewLayout = layout
        grid.isSelectable = true
        grid.dataSource = self
        grid.delegate = self
        grid.register(SkinCardItem.self, forItemWithIdentifier: SkinCardItem.identifier)
        let scroll = NSScrollView()
        scroll.documentView = grid
        scroll.hasVerticalScroller = true

        for view in [searchField, familyPicker, sourcePicker, status, loadMore, scroll] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        NSLayoutConstraint.activate([
            searchField.topAnchor.constraint(equalTo: content.topAnchor, constant: 12),
            searchField.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 12),
            sourcePicker.centerYAnchor.constraint(equalTo: searchField.centerYAnchor),
            familyPicker.centerYAnchor.constraint(equalTo: searchField.centerYAnchor),
            familyPicker.leadingAnchor.constraint(equalTo: searchField.trailingAnchor, constant: 10),
            sourcePicker.leadingAnchor.constraint(equalTo: familyPicker.trailingAnchor, constant: 10),
            sourcePicker.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -12),
            scroll.topAnchor.constraint(equalTo: searchField.bottomAnchor, constant: 10),
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            status.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 6),
            status.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 12),
            status.trailingAnchor.constraint(lessThanOrEqualTo: loadMore.leadingAnchor, constant: -8),
            status.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -8),
            loadMore.centerYAnchor.constraint(equalTo: status.centerYAnchor),
            loadMore.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -12),
        ])
    }

    // MARK: - Cards

    /// Reads the installed skins from disk. Called when the window gains focus, since a skin may
    /// have been applied or imported since; typing never scans.
    private func reloadInstalled() { installed = SkinCatalog.localSkins() }

    /// Rebuilds the cards from the in-memory lists, filtered by the search field and the family on the
    /// local and nullplayer.fyi tabs; the museum filters its own results.
    private func refresh() {
        familyPicker.isEnabled = source != .webamp
        let catalog = serverSkins ?? []
        switch source {
        case .mac, .favorites:
            let skins = source == .mac ? installed : SkinFavorites().among(installed)
            cards = Self.localCards(skins, serverSlugs: Set(catalog.map(\.slug)), family: family, matching: query)
            status.stringValue = source == .favorites && skins.isEmpty ? "Click the star on a skin to add it here."
                : Self.count(cards.count)
        case .site:
            cards = Self.serverCards(catalog, installed: installed, family: family, matching: query)
            status.stringValue = serverSkins == nil ? catalogError ?? "Loading nullplayer.fyi…"
                : family == .classic ? "Classic skins are on the Webamp Classic tab." : Self.count(cards.count)
        case .webamp:
            cards = Self.museumCards(museumSkins, installedByMD5: installedByMD5, installed: installed)
            status.stringValue = museumNote ?? Self.count(cards.count)
        }
        // A failed later page keeps its query and its pages, so Load More stays to retry it.
        loadMore.isHidden = source != .webamp || !museumHasMore || museumQuery == nil || museumLoading
        grid.reloadData()
    }

    private static func count(_ n: Int) -> String { "\(n) skin\(n == 1 ? "" : "s")" }

    /// A skin the fetched catalog lists can show the site's thumbnail here too (PRIVACY.md): nothing
    /// is downloaded before the nullplayer.fyi tab has loaded the catalog, but a thumbnail saved on an
    /// earlier launch shows without it.
    static func localCards(_ installed: [SkinCatalog.LocalSkin], serverSlugs: Set<String>, family: PlayerUIMode? = nil,
                           matching query: String) -> [Card] {
        installed.filter { SkinCatalog.isSlug($0.slug, of: family) && matches($0.name, query) }.map {
            Card(name: $0.name, family: $0.mode.displayName, local: $0,
                 thumbnail: SkinCatalog.thumbnailURL(slug: $0.slug), mayDownload: serverSlugs.contains($0.slug), museum: nil)
        }
    }

    /// Every family but Classic: Classic skins come from the Webamp museum.
    static func serverCards(_ listed: [SkinCatalog.ServerSkin], installed: [SkinCatalog.LocalSkin],
                            family: PlayerUIMode? = nil, matching query: String) -> [Card] {
        let bySlug = Dictionary(installed.map { ($0.slug, $0) }, uniquingKeysWith: { first, _ in first })
        return listed.filter {
            !SkinCatalog.isClassicSlug($0.slug) && SkinCatalog.isSlug($0.slug, of: family) && matches($0.name, query)
        }.map {
            Card(name: $0.name, family: $0.family, local: bySlug[$0.slug],
                 thumbnail: SkinCatalog.thumbnailURL(slug: $0.slug), mayDownload: true, museum: nil)
        }
    }

    /// A museum skin's installed row is looked up in `installed` (the current rows), never kept from an earlier read.
    static func museumCards(_ found: [WebampMuseum.Skin], installedByMD5: [String: URL],
                            installed: [SkinCatalog.LocalSkin]) -> [Card] {
        found.map { skin in
            let local = installedByMD5[skin.md5].flatMap { file in installed.first { $0.classicFile == file } }
            return Card(name: skin.name, family: PlayerUIMode.classic.displayName, local: local,
                        thumbnail: skin.screenshotURL, mayDownload: true, museum: skin)
        }
    }

    private static func matches(_ name: String, _ query: String) -> Bool {
        query.isEmpty || name.localizedCaseInsensitiveContains(query)
    }

    @objc private func familyChanged() { refresh() }

    @objc private func sourceChanged() {
        if source != .webamp { cancelMuseumSearch() }
        switch source {
        case .mac, .favorites: break
        case .site: if serverSkins == nil, serverFetch == nil { fetchServerCatalog() }
        case .webamp:
            refreshInstalledHashes()
            if museumQuery != query { fetchMuseumPage(query: query, offset: 0, replacing: true) }
        }
        refresh()
    }

    private func fetchServerCatalog() {
        catalogError = nil
        serverFetch = Task { @MainActor in
            defer { serverFetch = nil }
            do {
                serverSkins = try await SkinCatalog.fetchServerCatalog()
            } catch {
                catalogError = "Couldn't reach nullplayer.fyi: \(error.localizedDescription)"
            }
            refresh()
        }
    }

    // MARK: - Webamp museum

    /// Fetches one page of museum results for `text`: a first page replaces the list (`replacing`),
    /// a later one is appended to it. Typing waits a pause first (`delay`). Every page goes through
    /// here, so a newer request cancels the one before it, and a cancelled or stale page writes nothing.
    private func fetchMuseumPage(query text: String, offset: Int, replacing: Bool, delay: Bool = false) {
        museumSearch?.cancel()
        museumNote = "Searching the Webamp museum…"
        museumSearch = Task { @MainActor in
            if delay { try? await Task.sleep(for: .milliseconds(400)) }
            guard !Task.isCancelled else { return }
            let current = { [self] in !Task.isCancelled && text == (replacing ? query : museumQuery) }
            do {
                let found = try await WebampMuseum.search(text, offset: offset)
                guard current() else { return }
                if replacing {
                    museumSkins = found
                    museumQuery = text
                } else {
                    museumSkins += found.filter { skin in !museumSkins.contains { $0.md5 == skin.md5 } }
                }
                museumHasMore = found.count == WebampMuseum.pageSize
                museumNote = nil
            } catch {
                guard current() else { return }
                if replacing { museumQuery = nil }
                museumNote = "Couldn't reach the Webamp museum: \(error.localizedDescription)"
            }
            museumSearch = nil
            refresh()
        }
        // Set after the assignment, so Load More is hidden while this request is in flight.
        refresh()
    }

    /// Leaving the Webamp tab cancels its search: the museum is asked only while its tab is open (PRIVACY.md).
    private func cancelMuseumSearch() {
        museumSearch?.cancel()
        museumSearch = nil
        museumNote = nil
    }

    @objc private func loadMoreMuseumSkins() {
        guard let text = museumQuery else { return }
        fetchMuseumPage(query: text, offset: museumSkins.count, replacing: false)
    }

    /// Hashes the installed Classic skins off the main thread; a file is re-read only when it changed.
    private func refreshInstalledHashes() {
        let classic = installed.compactMap { skin in skin.classicFile.map { ($0, skin) } }
        let files = classic.map(\.0)
        Task { @MainActor in
            let hashes = await Task.detached { WebampMuseum.md5s(of: files) }.value
            installedByMD5 = Dictionary(classic.compactMap { file, _ in hashes[file].map { ($0, file) } },
                                        uniquingKeysWith: { first, _ in first })
            if source == .webamp { refresh() }
        }
    }

    /// Downloads a museum skin, checks it loads, imports it into the Skins folder and applies it,
    /// which switches to Classic from any family. A skin that fails anywhere leaves nothing behind.
    private func install(_ skin: WebampMuseum.Skin) {
        guard !installing else { return }
        // A build without Classic never writes a Classic skin (its rows are filtered out, so it could not apply one).
        guard AppCapabilities.supports(.classicMode) else {
            museumNote = "Classic skins are not available in this build."
            refresh()
            return
        }
        installing = true
        museumNote = "Downloading \(skin.name)…"
        refresh()
        Task { @MainActor in
            defer { installing = false }
            let folder = WindowManager.shared.skinsDirectoryURL
            let staging = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            defer { try? FileManager.default.removeItem(at: staging) }
            do {
                try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
                // The name check (which hashes an existing file), the download and the import run off the
                // main thread. The test load stays on it: it builds the skin's NSCursors, and applying the
                // skin a moment later decodes it here anyway.
                let file = try await Task.detached {
                    try await WebampMuseum.download(skin, into: staging)
                }.value
                _ = try SkinLoader.shared.load(from: file)
                let imported = try await Task.detached {
                    try WebampMuseum.install(file, as: skin, into: folder).standardizedFileURL
                }.value
                reloadInstalled()
                guard let local = installed.first(where: { $0.classicFile == imported }) else { throw CocoaError(.fileNoSuchFile) }
                installedByMD5[skin.md5] = imported
                museumNote = nil
                local.apply()
                reloadInstalled()
            } catch {
                museumNote = "Couldn't install \(skin.name): \(error.localizedDescription)"
            }
            refresh()
        }
    }

    func controlTextDidChange(_ notification: Notification) {
        if source == .webamp { fetchMuseumPage(query: query, offset: 0, replacing: true, delay: true) } else { refresh() }
    }

    /// Closing the window ends its museum search, so a query still waiting out its typing delay is never sent.
    func windowWillClose(_ notification: Notification) { cancelMuseumSearch() }

    /// Coming back to the window after picking a skin photographs that skin, so its card is current.
    /// A search the window's closing cancelled is asked again, so the results match the field.
    func windowDidBecomeKey(_ notification: Notification) {
        reloadInstalled()
        if source == .webamp {
            refreshInstalledHashes()
            if museumQuery != query, museumSearch == nil { fetchMuseumPage(query: query, offset: 0, replacing: true) }
        }
        // The cards show now, not once the snapshot is written; the second refresh reads them from memory.
        refresh()
        Task { @MainActor in
            await SkinPreviewStore.saveShownSkin(of: installed.first(where: \.isShown))
            refresh()
        }
    }

    // MARK: - Collection view

    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int { cards.count }

    func collectionView(_ collectionView: NSCollectionView,
                        itemForRepresentedObjectAt indexPath: IndexPath) -> NSCollectionViewItem {
        let item = collectionView.makeItem(withIdentifier: SkinCardItem.identifier, for: indexPath)
        (item as? SkinCardItem)?.show(cards[indexPath.item], notesInstalled: source == .site || source == .webamp)
        return item
    }

    /// A card that scrolled off gives up its picture's turn in the draw queue, even if no card reuses its item.
    func collectionView(_ collectionView: NSCollectionView, didEndDisplaying item: NSCollectionViewItem,
                        forRepresentedObjectAt indexPath: IndexPath) {
        (item as? SkinCardItem)?.cancelPreview()
    }

    func collectionView(_ collectionView: NSCollectionView, didSelectItemsAt indexPaths: Set<IndexPath>) {
        collectionView.deselectItems(at: indexPaths)
        guard let index = indexPaths.first?.item, cards.indices.contains(index) else { return }
        let card = cards[index]
        if let local = card.local {
            local.apply()
            // The skin applies in place, with no key-window event: re-read what is installed and shown.
            reloadInstalled()
            refresh()
        } else if let skin = card.museum {
            install(skin)
        }
    }
}

/// One skin's card: its preview, name, and family. The shown skin is outlined.
private final class SkinCardItem: NSCollectionViewItem {
    static let identifier = NSUserInterfaceItemIdentifier("SkinCardItem")

    private let picture = NSImageView()
    private let name = NSTextField(labelWithString: "")
    private let detail = NSTextField(labelWithString: "")
    /// Stars an installed skin; hidden on the others.
    private let star = NSButton()
    private var skin: SkinCatalog.LocalSkin?
    /// The card last shown: a preview that arrives after the item was reused for another card is dropped.
    private var previewKey = ""
    /// The card's picture on its way; cancelled when the item is reused for another card or leaves the screen.
    private var loading: Task<Void, Never>?

    override func prepareForReuse() {
        super.prepareForReuse()
        cancelPreview()
    }

    func cancelPreview() { loading?.cancel() }

    override func loadView() {
        let card = NSView()
        card.wantsLayer = true
        card.layer?.cornerRadius = 6
        card.layer?.backgroundColor = NSColor.quaternaryLabelColor.cgColor
        picture.imageScaling = .scaleProportionallyDown
        // The picture takes the space the labels leave, never the reverse.
        picture.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        picture.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        name.lineBreakMode = .byTruncatingTail
        name.font = .systemFont(ofSize: 12, weight: .medium)
        detail.font = .systemFont(ofSize: 10)
        detail.textColor = .secondaryLabelColor
        detail.lineBreakMode = .byTruncatingTail
        star.isBordered = false
        star.target = self
        star.action = #selector(toggleFavorite)
        for view in [picture, name, detail, star] {
            view.translatesAutoresizingMaskIntoConstraints = false
            card.addSubview(view)
        }
        NSLayoutConstraint.activate([
            picture.topAnchor.constraint(equalTo: card.topAnchor, constant: 6),
            picture.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 6),
            picture.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -6),
            picture.bottomAnchor.constraint(equalTo: name.topAnchor, constant: -4),
            name.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 6),
            name.trailingAnchor.constraint(equalTo: star.leadingAnchor),
            detail.topAnchor.constraint(equalTo: name.bottomAnchor),
            detail.leadingAnchor.constraint(equalTo: name.leadingAnchor),
            detail.trailingAnchor.constraint(equalTo: star.leadingAnchor),
            detail.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -6),
            star.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -4),
            star.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -4),
            star.widthAnchor.constraint(equalToConstant: 24),
            star.heightAnchor.constraint(equalToConstant: 24),
        ])
        view = card
    }

    @objc private func toggleFavorite() {
        if let skin { SkinFavorites().toggle(skin) }
    }

    @MainActor
    /// `notesInstalled`: a server's tab, where a skin installed here says so; every card on This Mac is.
    func show(_ card: SkinSearchWindowController.Card, notesInstalled: Bool) {
        loading?.cancel()
        previewKey = card.previewKey
        skin = card.local
        let starred = card.local.map(SkinFavorites().contains) ?? false
        star.isHidden = card.local == nil
        star.toolTip = starred ? "Remove from Favorites" : "Add to Favorites"
        star.image = NSImage(systemSymbolName: starred ? "star.fill" : "star", accessibilityDescription: star.toolTip)
        star.contentTintColor = starred ? .systemYellow : .tertiaryLabelColor
        name.stringValue = card.name
        detail.stringValue = notesInstalled && card.installed ? "\(card.family) · Installed" : card.family
        view.toolTip = card.installed ? "\(card.name) — click to apply"
            : card.museum != nil ? "\(card.name) — click to download and apply" : card.name
        view.layer?.borderWidth = card.local?.isShown == true ? 2 : 0
        view.layer?.borderColor = NSColor.controlAccentColor.cgColor
        if let image = SkinPreviewStore.cached(key: card.previewKey) {
            picture.image = image
            return
        }
        // A drawn fallback stays up while a server picture is asked for; the server's replaces it.
        picture.image = SkinPreviewStore.drawnFallback(key: card.previewKey)
            ?? NSImage(systemSymbolName: "paintpalette", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 32, weight: .light))
        loading = Task { @MainActor in
            let image = await SkinPreviewStore.preview(key: card.previewKey, skin: card.local, thumbnail: card.thumbnail,
                                                       download: card.mayDownload ? card.thumbnail : nil)
            if let image, previewKey == card.previewKey { picture.image = image }
        }
    }
}
