import AppKit

/// Skins ▸ Search Skins…: one window over every skin family. **This Mac** lists the skins installed
/// here, each with a preview, and a click applies one whatever family is on screen. **nullplayer.fyi**
/// lists the site's certified skins with its thumbnails; a card for a skin installed here applies
/// it, and any other card only shows the picture. A plain macOS window in every family, like the
/// sound effect windows: not skinned and not docked, so a skin switch leaves it open.
final class SkinSearchWindowController: NSWindowController, NSWindowDelegate, NSSearchFieldDelegate,
    NSCollectionViewDataSource, NSCollectionViewDelegate {
    private static var shared: SkinSearchWindowController?

    static func show() {
        let controller = shared ?? SkinSearchWindowController()
        shared = controller
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
    }

    struct Card {
        let name: String
        /// The family's name: this Mac's family, or the site's family column.
        let family: String
        let slug: String
        /// The installed skin a click applies; nil when it is only listed on the site.
        let local: SkinCatalog.LocalSkin?
        let onServer: Bool
        var installed: Bool { local != nil }
        /// The installed skin's snapshot when there is one, else the site's thumbnail under `slug`.
        var previewKey: String { local?.previewKey ?? slug }
    }

    private let searchField = NSSearchField()
    private let sourcePicker = NSSegmentedControl(labels: ["This Mac", "nullplayer.fyi"], trackingMode: .selectOne,
                                                  target: nil, action: nil)
    private let status = NSTextField(labelWithString: "")
    private let grid = NSCollectionView()
    private var cards: [Card] = []
    /// The skins installed here, read from disk when the window gains focus; typing only filters it.
    private var installed: [SkinCatalog.LocalSkin] = []
    private var serverSkins: [SkinCatalog.ServerSkin]?
    private var serverFetch: Task<Void, Never>?
    /// Why the last catalog request failed; shown on the site tab only.
    private var catalogError: String?
    private var showsServer: Bool { sourcePicker.selectedSegment == 1 }

    private init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 520),
                              styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        window.title = "Search Skins"
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 420, height: 300)
        window.setAccessibilityIdentifier("SkinSearchWindow")
        super.init(window: window)
        window.delegate = self
        buildContent()
        window.center()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func buildContent() {
        guard let content = window?.contentView else { return }
        searchField.placeholderString = "Skin name"
        searchField.delegate = self
        sourcePicker.selectedSegment = 0
        sourcePicker.target = self
        sourcePicker.action = #selector(sourceChanged)
        status.textColor = .secondaryLabelColor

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

        for view in [searchField, sourcePicker, status, scroll] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        NSLayoutConstraint.activate([
            searchField.topAnchor.constraint(equalTo: content.topAnchor, constant: 12),
            searchField.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 12),
            sourcePicker.centerYAnchor.constraint(equalTo: searchField.centerYAnchor),
            sourcePicker.leadingAnchor.constraint(equalTo: searchField.trailingAnchor, constant: 10),
            sourcePicker.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -12),
            scroll.topAnchor.constraint(equalTo: searchField.bottomAnchor, constant: 10),
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            status.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 6),
            status.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 12),
            status.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -12),
            status.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -8),
        ])
    }

    // MARK: - Cards

    /// Reads the installed skins from disk. Called when the window gains focus, since a skin may
    /// have been applied or imported since; typing never scans.
    private func reloadInstalled() { installed = SkinCatalog.localSkins() }

    /// Rebuilds the cards from the in-memory lists, filtered by the search field.
    private func refresh() {
        let query = searchField.stringValue.trimmingCharacters(in: .whitespaces)
        cards = showsServer
            ? Self.serverCards(serverSkins ?? [], installed: installed, matching: query)
            : Self.localCards(installed, serverSlugs: Set((serverSkins ?? []).map(\.slug)), matching: query)
        grid.reloadData()
        if showsServer, serverSkins == nil {
            status.stringValue = catalogError ?? "Loading nullplayer.fyi…"
        } else {
            status.stringValue = "\(cards.count) skin\(cards.count == 1 ? "" : "s")"
        }
    }

    /// A skin the fetched catalog lists can show the site's thumbnail here too (PRIVACY.md): nothing
    /// is downloaded before the nullplayer.fyi tab has loaded the catalog.
    static func localCards(_ installed: [SkinCatalog.LocalSkin], serverSlugs: Set<String>, matching query: String) -> [Card] {
        installed.filter { matches($0.name, query) }.map {
            Card(name: $0.name, family: $0.mode.displayName, slug: $0.slug, local: $0,
                 onServer: serverSlugs.contains($0.slug))
        }
    }

    static func serverCards(_ listed: [SkinCatalog.ServerSkin], installed: [SkinCatalog.LocalSkin],
                            matching query: String) -> [Card] {
        let bySlug = Dictionary(installed.map { ($0.slug, $0) }, uniquingKeysWith: { first, _ in first })
        return listed.filter { matches($0.name, query) }.map {
            Card(name: $0.name, family: $0.family, slug: $0.slug, local: bySlug[$0.slug], onServer: true)
        }
    }

    private static func matches(_ name: String, _ query: String) -> Bool {
        query.isEmpty || name.localizedCaseInsensitiveContains(query)
    }

    @objc private func sourceChanged() {
        if showsServer, serverSkins == nil, serverFetch == nil { fetchServerCatalog() }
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

    func controlTextDidChange(_ notification: Notification) { refresh() }

    /// Coming back to the window after picking a skin photographs that skin, so its card is current.
    func windowDidBecomeKey(_ notification: Notification) {
        reloadInstalled()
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
        (item as? SkinCardItem)?.show(cards[indexPath.item], notesInstalled: showsServer)
        return item
    }

    func collectionView(_ collectionView: NSCollectionView, didSelectItemsAt indexPaths: Set<IndexPath>) {
        collectionView.deselectItems(at: indexPaths)
        guard let index = indexPaths.first?.item, cards.indices.contains(index) else { return }
        guard let local = cards[index].local else { return }
        local.apply()
        // The skin applies in place, with no key-window event: re-read what is installed and shown.
        reloadInstalled()
        refresh()
    }
}

/// One skin's card: its preview, name, and family. The shown skin is outlined.
private final class SkinCardItem: NSCollectionViewItem {
    static let identifier = NSUserInterfaceItemIdentifier("SkinCardItem")

    private let picture = NSImageView()
    private let name = NSTextField(labelWithString: "")
    private let detail = NSTextField(labelWithString: "")
    /// The card last shown: a preview that arrives after the item was reused for another card is dropped.
    private var previewKey = ""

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
        for view in [picture, name, detail] {
            view.translatesAutoresizingMaskIntoConstraints = false
            card.addSubview(view)
        }
        NSLayoutConstraint.activate([
            picture.topAnchor.constraint(equalTo: card.topAnchor, constant: 6),
            picture.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 6),
            picture.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -6),
            picture.bottomAnchor.constraint(equalTo: name.topAnchor, constant: -4),
            name.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 6),
            name.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -6),
            detail.topAnchor.constraint(equalTo: name.bottomAnchor),
            detail.leadingAnchor.constraint(equalTo: name.leadingAnchor),
            detail.trailingAnchor.constraint(equalTo: name.trailingAnchor),
            detail.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -6),
        ])
        view = card
    }

    @MainActor
    /// `notesInstalled`: the site's tab, where a skin installed here says so; every card on This Mac is.
    func show(_ card: SkinSearchWindowController.Card, notesInstalled: Bool) {
        previewKey = card.previewKey
        name.stringValue = card.name
        detail.stringValue = notesInstalled && card.installed ? "\(card.family) · Installed" : card.family
        view.toolTip = card.installed ? "\(card.name) — click to apply" : card.name
        view.layer?.borderWidth = card.local?.isShown == true ? 2 : 0
        view.layer?.borderColor = NSColor.controlAccentColor.cgColor
        picture.image = NSImage(systemSymbolName: "paintpalette", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 32, weight: .light))
        Task { @MainActor in
            let image = await SkinPreviewStore.preview(key: card.previewKey, slug: card.slug, onServer: card.onServer)
            if let image, previewKey == card.previewKey { picture.image = image }
        }
    }
}
