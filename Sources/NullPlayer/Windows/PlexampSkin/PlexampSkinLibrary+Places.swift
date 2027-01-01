import AppKit

/// Going into an entry and back out, and the screens of a library (language.md § *Going in and back*, § *Screens*).
extension PlexampSkinLibrary {
    /// An entry the listener went into, of the list it was picked in.
    struct Pick {
        let list: String, item: Item
        /// Made by a screen that `opens` on it: one step back leaves the screen too.
        var isOpening = false
    }

    /// Shows `name`'s screen in place of any other.
    func showScreen(_ name: String) {
        guard let screen = screenRequests[name] else { return }
        for other in screens.keys { screens[other]?.isUp = false }
        screens[name, default: .init()].isUp = true
        opensOn = screen.opens == nil ? nil : name
    }

    var upScreen: String? { screens.first { $0.value.isUp }?.key }

    /// A step back: out of the last pick, else off the screen; false with neither.
    func back() -> Bool {
        if let last = picks.popLast() {
            if last.isOpening { leaveScreen() }
            if let pick = picks.last { lastPicked = pick.item }
            return true
        }
        guard upScreen != nil else { return false }
        leaveScreen()
        return true
    }

    /// Puts the picked entry back: a screen that opened on it stays, at its list.
    func unpick() {
        _ = picks.popLast()
        if let pick = picks.last { lastPicked = pick.item }
    }

    private func leaveScreen() {
        for name in screens.keys { screens[name]?.isUp = false }
        opensOn = nil
    }

    /// Goes into an entry of `list`; another of a list already gone into takes the place of that one and of all since.
    func pick(_ item: Item, in list: String, isOpening: Bool = false) {
        var isOpening = isOpening
        if let i = picks.firstIndex(where: { $0.list == list }) {
            // One step in is one step out, whichever entry its page is on by then.
            isOpening = isOpening || picks[i].isOpening
            picks.removeSubrange(i...)
        }
        picks.append(Pick(list: list, item: item, isOpening: isOpening))
        lastPicked = item
    }

    /// The entry a swipe over the picked one's page came to rest on takes its place.
    func rest(on index: Int, of list: String) {
        guard let item = items[list].flatMap({ $0.indices.contains(index) ? $0[index] : nil }),
              let held = picks.first(where: { $0.list == list }), held.item.id != item.id else { return }
        pick(item, in: list)
    }

    /// Follows the up screen's `opens` and `opensWhen`: `holds` says whether the latter does.
    func followScreen(holds: (String) -> Bool, place: (String) -> Int?) {
        guard let name = upScreen, let request = screenRequests[name], let list = request.opens else { opensHeld = nil; return }
        let held = request.opensWhen.map(holds) ?? true
        defer { opensHeld = held }
        // Turned back from a page that suited it: the list shows again.
        if !held, picks.count == 1, picks[0].isOpening { picks = [] }
        // Turned to one that does, at its list: the entry it is at.
        if held, opensHeld == false, picks.isEmpty { opensOn = name }
        guard held, opensOn == name, let rows = items[list], lists[list]?.state == .ready else { return }
        opensOn = nil
        let current = startsAtCurrent.contains(list) ? max(0, lists[list]?.current ?? 0) : 0
        let index = opensHeld == false ? place(list) ?? current : current
        if picks.isEmpty, rows.indices.contains(index) { pick(rows[index], in: list, isOpening: true) }
    }

    /// Does what an entry's key, or one for the picked entry, says (language.md § *The library*); false for any other.
    func perform(_ key: String, on item: Item, in list: String?) -> Bool {
        switch key {
        case "pick":
            guard let list else { return false }
            pick(item, in: list)
        case "open":
            // ponytail: NullPlayer's browser has no page for a genre, so its key does nothing.
            if let track = item.track { WindowManager.shared.showInMediaLibrary(track, album: item.kind != .artist) }
        // A genre only opens.
        case _ where item.kind == .tag: break
        case "play": TrackVerb.playAndReplaceQueue.run({ try await item.songs() })
        case "playNext": TrackVerb.playNext.run({ try await item.songs() })
        case "addToQueue": TrackVerb.addToQueue.run({ try await item.songs() })
        case "menu":
            let menu = NSMenu()
            TrackVerb.addMenuItems(to: menu) { try await item.songs() }
            menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        default: return false
        }
        return true
    }
}
