import AppKit

/// Skins ▸ Favorites ▸ Change Skin with Each Song: a new song changes to another favorite skin. Off by default.
/// Main thread only.
@MainActor
final class SkinPerSong {
    static let shared = SkinPerSong()
    static let defaultsKey = "changeSkinWithEachSong"
    /// Long enough that skipping through songs changes the skin once, for the song that stays.
    static let delay: TimeInterval = 1.5
    /// How long after a key press in the app the windows are left alone, so a search is not cut off.
    static let typingPause: TimeInterval = 4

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
    private var song: UUID?
    private var pending: Timer?
    /// The favorites the random order has been through (`SkinFavorites.id`), until it has been through all.
    private var seen: Set<String> = []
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
        song = engine.currentTrack?.id
        observer = NotificationCenter.default.addObserver(forName: .audioTrackDidChange, object: engine, queue: .main) { [weak self] note in
            let track = note.userInfo?["track"] as? Track
            MainActor.assumeIsolated { self?.songChanged(to: track?.id) }
        }
    }

    /// A song following another. Not the first one, nor the same one again (repeat, a stream that reconnects).
    func songChanged(to id: UUID?) {
        guard let id, id != song else { return }
        defer { song = id }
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
        switch Self.decision(blockers: WindowStandIn.blockers, standsIn: WindowStandIn.current != nil,
                             mainIsShown: WindowManager.shared.mainWindowController?.window?.isVisible == true,
                             isBusy: Self.isBusy) {
        case .wait: return
        case .skip: cancel()
        case .change:
            cancel()
            change()
        }
    }

    /// `wait` for what is over in a moment; `skip` this song where a change would bring windows back or interrupt.
    static func decision(blockers: StandInBlockers, standsIn: Bool, mainIsShown: Bool, isBusy: Bool) -> Decision {
        if standsIn || !mainIsShown || !blockers.subtracting(.modal).isEmpty { return .skip }
        return isBusy || blockers.contains(.modal) ? .wait : .change
    }

    /// A button held down, a skin still loading, or typing in the app.
    private static var isBusy: Bool {
        NSEvent.pressedMouseButtons != 0 || SkinLoadingOverlay.shared.isShowing
            || (NSApp.isActive && CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown) < typingPause)
    }

    /// Without the loader: it would come up over whatever app is in front.
    private func change() {
        guard let skin = next(order, among: SkinFavorites().among(SkinCatalog.localSkins())) else { return }
        NSLog("SkinPerSong: changing to %@", skin.name)
        SkinLoadingOverlay.shared.withoutPanel { MenuActions.pick(skin.row) }
    }

    /// Nil when the only favorite is on screen already. By `isShown`, not the row's tick: each family
    /// ticks its own last skin, on screen or not. Random goes through every favorite before one comes again.
    func next(_ order: Order, among starred: [SkinCatalog.LocalSkin]) -> SkinCatalog.LocalSkin? {
        switch order {
        case .off: return nil
        case .inOrder: return MenuActions.favoriteSkin(steppingBy: 1, among: starred).flatMap { $0.isShown ? nil : $0 }
        case .random:
            seen.formUnion(starred.filter(\.isShown).map(SkinFavorites.id))
            var unseen = starred.filter { !seen.contains(SkinFavorites.id($0)) }
            if unseen.isEmpty { (seen, unseen) = ([], starred.filter { !$0.isShown }) }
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
            menu.addItem(skinMenuItem(choice.title, #selector(MenuActions.setSkinPerSong(_:)), representedObject: choice.rawValue,
                                      isOn: choice == order))
        }
        let item = NSMenuItem(title: "Change Skin with Each Song", action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }
}

extension MenuActions {
    @MainActor @objc func setSkinPerSong(_ sender: NSMenuItem) {
        guard let order = (sender.representedObject as? Int).flatMap(SkinPerSong.Order.init) else { return }
        SkinPerSong.shared.order = order
    }
}
