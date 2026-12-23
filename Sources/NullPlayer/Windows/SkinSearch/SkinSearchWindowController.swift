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
        let family: String
        let slug: String
        let local: SkinCatalog.LocalSkin?
        let onServer: Bool
    }

    private let searchField = NSSearchField()
    private let sourcePicker = NSSegmentedControl(labels: ["This Mac", "nullplayer.fyi"], trackingMode: .selectOne,
                                                  target: nil, action: nil)
    private let status = NSTextField(labelWithString: "")
    private let grid = NSCollectionView()
    private var cards: [Card] = []
    private var serverSkins: [SkinCatalog.ServerSkin]?
    private var serverFetch: Task<Void, Never>?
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

    /// Rebuilds the cards from the installed skins (read fresh: a skin may have been applied or
    /// imported since) and, on the server tab, the fetched catalog.
    private func refresh() {
        let query = searchField.stringValue.trimmingCharacters(in: .whitespaces)
        let matches = { (name: String) in query.isEmpty || name.localizedCaseInsensitiveContains(query) }
        let local = SkinCatalog.localSkins()
        let serverSlugs = Set((serverSkins ?? []).map(\.slug))
        if showsServer {
            let localBySlug = Dictionary(local.map { ($0.slug, $0) }, uniquingKeysWith: { first, _ in first })
            cards = (serverSkins ?? []).filter { matches($0.name) }.map {
                let installed = localBySlug[$0.slug]
                return Card(name: $0.name, family: installed == nil ? $0.family : "\($0.family) · Installed",
                            slug: $0.slug, local: installed, onServer: true)
            }
        } else {
            cards = local.filter { matches($0.name) }.map {
                Card(name: $0.name, family: $0.mode.displayName, slug: $0.slug, local: $0,
                     onServer: serverSlugs.contains($0.slug))
            }
        }
        grid.reloadData()
        if showsServer, serverSkins == nil { return } // the fetch sets the status
        status.stringValue = "\(cards.count) skin\(cards.count == 1 ? "" : "s")"
    }

    @objc private func sourceChanged() {
        if showsServer, serverSkins == nil, serverFetch == nil { fetchServerCatalog() }
        refresh()
    }

    private func fetchServerCatalog() {
        status.stringValue = "Loading nullplayer.fyi…"
        serverFetch = Task { @MainActor in
            defer { serverFetch = nil }
            do {
                serverSkins = try await SkinCatalog.fetchServerCatalog()
                refresh()
            } catch {
                status.stringValue = "Couldn't reach nullplayer.fyi: \(error.localizedDescription)"
            }
        }
    }

    func controlTextDidChange(_ notification: Notification) { refresh() }

    /// Coming back to the window after picking a skin photographs that skin, so its card is current.
    func windowDidBecomeKey(_ notification: Notification) {
        _ = SkinCatalog.snapshotShownSkin()
        refresh()
    }

    // MARK: - Collection view

    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int { cards.count }

    func collectionView(_ collectionView: NSCollectionView,
                        itemForRepresentedObjectAt indexPath: IndexPath) -> NSCollectionViewItem {
        let item = collectionView.makeItem(withIdentifier: SkinCardItem.identifier, for: indexPath)
        (item as? SkinCardItem)?.show(cards[indexPath.item])
        return item
    }

    func collectionView(_ collectionView: NSCollectionView, didSelectItemsAt indexPaths: Set<IndexPath>) {
        collectionView.deselectItems(at: indexPaths)
        guard let index = indexPaths.first?.item, cards.indices.contains(index) else { return }
        cards[index].local?.apply()
    }
}

/// One skin's card: its preview, name, and family. The shown skin is outlined.
private final class SkinCardItem: NSCollectionViewItem {
    static let identifier = NSUserInterfaceItemIdentifier("SkinCardItem")

    private let picture = NSImageView()
    private let name = NSTextField(labelWithString: "")
    private let detail = NSTextField(labelWithString: "")
    private var slug = ""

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
    func show(_ card: SkinSearchWindowController.Card) {
        slug = card.slug
        name.stringValue = card.name
        detail.stringValue = card.family
        view.toolTip = card.local == nil ? card.name : "\(card.name) — click to apply"
        view.layer?.borderWidth = card.local?.isShown == true ? 2 : 0
        view.layer?.borderColor = NSColor.controlAccentColor.cgColor
        picture.image = NSImage(systemSymbolName: "paintpalette", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 32, weight: .light))
        Task { @MainActor in
            let image = await SkinCatalog.preview(slug: card.slug, onServer: card.onServer)
            if let image, slug == card.slug { picture.image = image }
        }
    }
}
