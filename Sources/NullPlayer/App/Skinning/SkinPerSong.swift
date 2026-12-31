import AppKit

/// Skins ▸ Favorites ▸ Change Skin with Each Song: a new song changes to another favorite skin. Off by default.
/// Main thread only.
@MainActor
final class SkinPerSong {
    static let shared = SkinPerSong()
    static let defaultsKey = "changeSkinWithEachSong"
    /// Long enough that skipping through songs changes the skin once, for the song that stays.
    static let delay: TimeInterval = 1.5
    /// How long after a key press or scrolling in the app the windows are left alone, so a search is not cut off.
    static let inputPause: TimeInterval = 4

    enum Decision { case change, wait, skip }

    /// Which favorite a song changes to, stored by number.
    enum Order: Int, CaseIterable {
        case off, inOrder, random

        var title: String {
            switch self {
            case .off: return "Off"
            case .inOrder: return "In Order"
            case .random: return "Random"
            }
        }
    }

    private let defaults: UserDefaults
    private var song: String?
    private var pending: Timer?
    /// The favorites the random order has been through (`SkinFavorites.id`), until it has been through all.
    private var seen: Set<String> = []
    /// The favorite last changed to, and the one on screen right after (nil: none): another one if it did not load.
    private var last: (pick: String, shown: String?)?
    private var observer: NSObjectProtocol?

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    var order: Order {
        get { Order(rawValue: defaults.integer(forKey: Self.defaultsKey)) ?? .off }
        set {
            defaults.set(newValue.rawValue, forKey: Self.defaultsKey)
            if newValue == .off { cancel() }
        }
    }

    var isPending: Bool { pending != nil }

    /// Once, at launch. The song restored from the last session changes nothing.
    func start(engine: AudioEngine) {
        song = engine.currentTrack.map(Self.song)
        observer = NotificationCenter.default.addObserver(forName: .audioTrackDidChange, object: engine, queue: .main) { [weak self] note in
            let track = note.userInfo?["track"] as? Track
            MainActor.assumeIsolated { self?.songChanged(to: track) }
        }
    }

    /// A radio station by its stream: each reconnect makes a new track. A server's song by its id there: a restored
    /// one becomes a new track when its stream is found.
    private static func song(_ track: Track) -> String {
        track.isRadioOrigin ? track.url.absoluteString : track.streamingServiceIdentity ?? track.id.uuidString
    }

    /// A song following another. Not the first one, nor the same one again (repeat, a stream that reconnects).
    /// Nil when the queue is cleared.
    func songChanged(to track: Track?) {
        guard let new = track.map(Self.song) else { return cancel() }
        guard new != song else { return }
        defer { song = new }
        guard song != nil, order != .off else { return }
        cancel()
        // The default mode only: an open menu or a drag holds the clock.
        pending = Timer.scheduledTimer(withTimeInterval: Self.delay, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    private func cancel() {
        pending?.invalidate()
        pending = nil
    }

    private func tick() {
        let main = WindowManager.shared.mainWindowController?.window
        switch Self.decision(blockers: WindowStandIn.blockers, standsIn: WindowStandIn.current != nil,
                             mainIsShown: main?.isVisible == true, isOnActiveSpace: main?.isOnActiveSpace == true,
                             castsVisualization: VisualizationCast.shared.activeDevice != nil, isBusy: Self.isBusy) {
        case .wait: return
        case .skip: cancel()
        case .change:
            cancel()
            change()
        }
    }

    /// `wait` for what is over in a moment; `skip` this song where a change would bring windows back, or to the
    /// Space in use, or interrupt: another family's windows replace the Visualizations window, which ends its cast.
    static func decision(blockers: StandInBlockers, standsIn: Bool, mainIsShown: Bool, isOnActiveSpace: Bool,
                         castsVisualization: Bool, isBusy: Bool) -> Decision {
        if standsIn || castsVisualization || !mainIsShown || !isOnActiveSpace || !blockers.subtracting(.modal).isEmpty { return .skip }
        return isBusy || blockers.contains(.modal) ? .wait : .change
    }

    /// A button held down, a skin still loading, or typing or scrolling in the app. Not a click: the player's
    /// own Next button is one.
    private static var isBusy: Bool {
        NSEvent.pressedMouseButtons != 0 || SkinLoadingOverlay.shared.isShowing
            || (NSApp.isActive && [.keyDown, .scrollWheel].contains {
                CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) < inputPause
            })
    }

    /// Without the loader: it would come up over whatever app is in front.
    private func change() {
        func starred() -> [SkinCatalog.LocalSkin] { SkinFavorites().among(SkinCatalog.localSkins()) }
        guard let skin = next(order, among: starred()) else { return }
        NSLog("SkinPerSong: changing to %@", skin.name)
        SkinLoadingOverlay.shared.withoutPanel { skin.apply() }
        changed(to: skin, among: starred())
    }

    /// After a change, with the rows as they are then.
    func changed(to skin: SkinCatalog.LocalSkin, among starred: [SkinCatalog.LocalSkin]) {
        last = (SkinFavorites.id(skin), Self.shown(among: starred))
    }

    private static func shown(among starred: [SkinCatalog.LocalSkin]) -> String? { starred.first(where: \.isShown).map(SkinFavorites.id) }

    /// Nil when the only favorite is on screen already. By `isShown`, not the row's tick: each family
    /// ticks its own last skin, on screen or not. In order steps on from the skin on screen, or from the last
    /// pick if that did not load. Random goes through every favorite before one comes again.
    func next(_ order: Order, among starred: [SkinCatalog.LocalSkin]) -> SkinCatalog.LocalSkin? {
        let shown = Self.shown(among: starred)
        // One row per id: two Original skins of one name are both ticked, and picking either loads the first.
        var ids: Set<String> = []
        let skins = starred.filter { ids.insert(SkinFavorites.id($0)).inserted }
        let others = skins.filter { SkinFavorites.id($0) != shown }
        switch order {
        case .off: return nil
        case .inOrder:
            let from = last.flatMap { $0.shown == shown ? $0.pick : nil } ?? shown
            let after = skins.drop { SkinFavorites.id($0) != from }.dropFirst()
            return after.first { SkinFavorites.id($0) != shown } ?? others.first
        case .random:
            if let shown { seen.insert(shown) }
            var unseen = others.filter { !seen.contains(SkinFavorites.id($0)) }
            if unseen.isEmpty { (seen, unseen) = ([], others) }
            guard let skin = unseen.randomElement() else { return nil }
            seen.insert(SkinFavorites.id(skin))
            return skin
        }
    }
}

extension ContextMenuBuilder {
    @MainActor
    static func skinPerSongMenuItem(order: SkinPerSong.Order) -> NSMenuItem {
        let menu = NSMenu()
        for choice in SkinPerSong.Order.allCases {
            menu.addItem(skinMenuItem(choice.title, #selector(MenuActions.setSkinPerSong(_:)), representedObject: choice,
                                      isOn: choice == order))
        }
        let item = NSMenuItem(title: "Change Skin with Each Song", action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }
}

extension MenuActions {
    @MainActor @objc func setSkinPerSong(_ sender: NSMenuItem) {
        guard let order = sender.representedObject as? SkinPerSong.Order else { return }
        SkinPerSong.shared.order = order
    }
}
