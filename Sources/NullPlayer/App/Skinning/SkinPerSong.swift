import AppKit

/// Skins ▸ Favorites ▸ Change Skin with Each Song: a new song steps to the next favorite skin. Off by default.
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

    private let defaults: UserDefaults
    private var song: UUID?
    private var pending: Timer?
    private var observer: NSObjectProtocol?

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    var isOn: Bool {
        get { defaults.bool(forKey: Self.defaultsKey) }
        set {
            defaults.set(newValue, forKey: Self.defaultsKey)
            if !newValue { cancel() }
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
        guard song != nil, isOn else { return }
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
            step()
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

    /// The next favorite, without the loader: it would come up over whatever app is in front.
    private func step() {
        guard let skin = Self.next(among: SkinFavorites().among(SkinCatalog.localSkins())) else { return }
        NSLog("SkinPerSong: changing to %@", skin.name)
        SkinLoadingOverlay.shared.withoutPanel { MenuActions.pick(skin.row) }
    }

    /// Nil when the only favorite is on screen already. By `isShown`, not the row's tick: each family
    /// ticks its own last skin, on screen or not.
    static func next(among starred: [SkinCatalog.LocalSkin]) -> SkinCatalog.LocalSkin? {
        MenuActions.favoriteSkin(steppingBy: 1, among: starred).flatMap { $0.isShown ? nil : $0 }
    }
}

extension MenuActions {
    @MainActor @objc func toggleSkinPerSong() { SkinPerSong.shared.isOn.toggle() }
}
