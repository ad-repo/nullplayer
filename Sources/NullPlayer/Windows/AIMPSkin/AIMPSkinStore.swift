import AppKit

/// What AIMP mode keeps of each installed skin, by its file name through `SkinWindowStore.skinKey`
/// (never the name a skin embeds, which may be empty or shared by two skins): where each form window
/// was left (`SkinWindowStore`, as `.wmz` keeps its views'), whether each form other than the playlist
/// and library was last shown, the size the user gave a sizable form, the visualization screen's
/// mode, what its scripts keep with `ConfigSet`, where its counters were left, and the page each of
/// its layout groups was left on. Restored on the rule `.wal` follows: what the user last decided
/// wins over what the skin declares.
struct AIMPSkinStore {
    let defaults: UserDefaults

    /// One installed skin's records; `name` is its file name without the extension.
    func skin(_ name: String) -> Skin { Skin(defaults: defaults, name: name) }

    /// Whether the Mini Player's children are pinned shown, for every skin: AIMP keeps
    /// `TrayControl.PinChildren` with its shared skin settings (`[Skins.shared]`).
    var miniPlayerPinsChildren: Bool {
        get { defaults.bool(forKey: Keys.miniPlayerPinned) }
        nonmutating set { defaults.set(newValue, forKey: Keys.miniPlayerPinned) }
    }

    /// Whether the skins' own playlists show each track's number, second line and rating, for every
    /// skin: AIMP keeps its "Show second line with info" and the rest with the player, not the skin.
    /// Kept inverted, so AIMP's default, shown, is what no record reads as.
    var playlistShowsDetails: Bool {
        get { !defaults.bool(forKey: Keys.playlistHidesDetails) }
        nonmutating set { defaults.set(!newValue, forKey: Keys.playlistHidesDetails) }
    }

    struct Skin {
        let defaults: UserDefaults
        let name: String

        private var windows: SkinWindowStore { SkinWindowStore(defaults: defaults, keys: .aimp) }

        /// Where the user last left the form window: its canvas's top-left from the deck canvas's, in
        /// skin pixels (y up), as AIMP's windows are canvases (`AIMPSkinMainView.canvasTopLeft`). Kept beside the deck, not on the screen: the deck stays where it is
        /// across a skin switch, so a place on the screen put Kantaris's speakers on another monitor
        /// from the deck they were left docked to.
        func offset(window: String) -> CGPoint? { windows.origin(skin: name, window: window) }

        func setOffset(_ offset: CGPoint, window: String) { windows.setOrigin(offset, skin: name, window: window) }

        /// Whether each form was last shown or hidden, keyed by its lowercased name. A form with no
        /// entry has never been recorded, which is not the same as closed: the skin's own default applies.
        var visibility: [String: Bool] { record(Keys.visibility, SkinWindowStore.skinKey(name)) ?? [:] }

        func setVisibility(_ visible: Bool, window: String) {
            var values = visibility
            values[window.lowercased()] = visible
            setRecord(values, Keys.visibility, SkinWindowStore.skinKey(name))
        }

        /// The size the user last gave form `form` (nil: the main form), or a script a fixed one, in skin pixels.
        func size(form: String?) -> CGSize? {
            (record(Keys.sizes, SkinWindowStore.windowKey(name, form ?? "")) as String?).map(NSSizeFromString)
                .flatMap { $0.width > 0 && $0.height > 0 ? $0 : nil }
        }

        func setSize(_ size: CGSize, form: String?) {
            setRecord(NSStringFromSize(size), Keys.sizes, SkinWindowStore.windowKey(name, form ?? ""))
        }

        /// The visualization screen's mode last chosen (`acVisualNext` / `acVisualPrev`).
        var visualMode: AIMPVisualMode? {
            (record(Keys.visualModes, SkinWindowStore.skinKey(name)) as String?).flatMap(AIMPVisualMode.init(rawValue:))
        }

        func setVisualMode(_ mode: AIMPVisualMode) { setRecord(mode.rawValue, Keys.visualModes, SkinWindowStore.skinKey(name)) }

        /// What the skin's scripts keep with `ConfigSet`, as AIMP keeps it from one session to the
        /// next: Flo 4K works the screen's width out once, under its own `Display_Ok`, and reads it back.
        var config: [String: String] { record(Keys.config, SkinWindowStore.skinKey(name)) ?? [:] }

        func setConfig(_ config: [String: String]) { setRecord(config, Keys.config, SkinWindowStore.skinKey(name)) }

        /// Where the skin's counters were left, by name, as AIMP 5.40 keeps a counter's `Position` from
        /// one session to the next (Denon Classic Style's progress bar and running line). Which are
        /// kept is the runtime's (`AIMPSkinRuntime.keepCounters`).
        var counters: [String: Int] { record(Keys.counters, SkinWindowStore.skinKey(name)) ?? [:] }

        func setCounters(_ counters: [String: Int]) { setRecord(counters, Keys.counters, SkinWindowStore.skinKey(name)) }

        /// The page each of the skin's layout groups was left on, by group, as the page's name, as
        /// AIMP 5.40 keeps a group's `ActivePage` from one session to the next: Analogue's About,
        /// closed with its ✕, stays closed (#1130). Which are kept is the dataflow's
        /// (`AIMPSkinDataflow.keepsPage`).
        var pages: [String: String] { record(Keys.pages, SkinWindowStore.skinKey(name)) ?? [:] }

        func setPages(_ pages: [String: String]) { setRecord(pages, Keys.pages, SkinWindowStore.skinKey(name)) }

        /// True the first time the skin is shown, and from then on false: AIMP opens a skin's main form
        /// centred on its screen then, which Flo 4K's load script works the screen's width out from.
        func takeFirstShow() -> Bool {
            guard (record(Keys.shown, SkinWindowStore.skinKey(name)) as Bool?) != true else { return false }
            setRecord(true, Keys.shown, SkinWindowStore.skinKey(name))
            return true
        }

        private func record<Value>(_ key: String, _ id: String) -> Value? {
            defaults.dictionary(forKey: key)?[id] as? Value
        }

        private func setRecord(_ value: Any, _ key: String, _ id: String) {
            var values = defaults.dictionary(forKey: key) ?? [:]
            values[id] = value
            defaults.set(values, forKey: key)
        }
    }

    /// The defaults keys, one dictionary each, by skin (or by skin and form).
    private enum Keys {
        static let visibility = "aimpWindowVisibility"
        static let sizes = "aimpSkinSizes"
        static let visualModes = "aimpVisualModes"
        static let config = "aimpScriptConfig"
        static let counters = "aimpCounters"
        static let pages = "aimpLayoutPages"
        static let shown = "aimpSkinsShown"
        static let miniPlayerPinned = "aimpMiniPlayerPinsChildren"
        static let playlistHidesDetails = "aimpPlaylistHidesDetails"
    }
}

extension SkinWindowStore.Keys {
    /// AIMP's form-window offsets from the deck, each form's canvas from the deck's canvas in skin
    /// pixels (`AIMPSkinStore.Skin.offset(window:)`): a new key, as the screen-point offsets of the
    /// windows' drawn parts kept before would be read as the canvases', and not `.wmz`'s
    /// screen origins either, which read as offsets would scatter the windows. Which forms show is
    /// `AIMPSkinStore`'s visibility record, so the open-windows key is never written.
    static let aimp = Self(origins: "aimpFormCanvasPlaces", openWindows: "aimpOpenViews")
}
