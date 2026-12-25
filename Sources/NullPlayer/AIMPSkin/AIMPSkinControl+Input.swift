import Foundation

extension AIMPSkinControl {
    /// What the pointer does to a control, worked out from its bindings and handlers as the skin
    /// loads: the click target the frame offers is built from it (`AIMPSkinLayout`).
    struct Input: Sendable {
        /// What a press does (`AIMPSkinControl.press`).
        let press: AIMPSkinTarget.Kind?
        /// A `ContextMenu` binding as what a right-click does, nil for a real menu.
        let rightClick: AIMPSkinTarget.Kind?
        /// What the wheel does where it is not what a press does (`AIMPSkinTarget.wheel`).
        let wheel: AIMPSkinTarget.Kind?
        /// What it repeats while held (`ActionOnHold`: PREV and NEXT wind, VOLUME − and + step).
        let holdAction: AIMPAction?
        /// Held, a key sets a skin counter its scripts wind by (Tascam 32's and the Akais' PREV and
        /// NEXT: `BtnPrevHold_Counter` to 1), and its `OnMouseUp` handler stops it.
        let longClick: AIMPSkinTarget.LongClick?
        /// `OnMouseUp`: the handler a key runs when let go.
        let onMouseUp: String?
        /// Handlers for the pointer passing over (the reel decks' position preview).
        let onMouseEnter: String?
        let onMouseMove: String?
        let onMouseLeave: String?
        let hint: Hint?
        /// What its `Action` binding names (`prvVolume`, a skin counter, a tabbed group), and the
        /// value a slider or knob over it moves.
        let source: String?
        let moves: Moves?
        /// A display bound to an `Action` is a key whose value picks its picture (Onkyo TA-2066's
        /// AMPLIFIER, MUSIC LIBRARY and TAPE SELECTOR keys).
        let isActionKey: Bool
        /// A lamp that lights at one position of a skin counter a control selects (Akai CS-F33's
        /// three reverse-mode LEDs over its REV SELECTOR) picks that position when clicked: a
        /// shortcut AIMP lacks. Counters scripts drive (REW/FF lamps) stay displays.
        let lamp: (counter: String, position: Int)?

        /// The value a slider, knob or key moves: a player value, or an equalizer band found on
        /// the player's scale as each frame draws (`AIMPSkinHostState.eqBand`).
        enum Moves: Sendable {
            case provider(AIMPSkinProvider)
            case equalizerBand(aimp: Int)
        }

        /// A tooltip: what its `Hint` binding names (an action, the playing track, a value), else
        /// its `Hint` text.
        enum Hint: Sendable {
            case text(String)
            case playingTrack
            /// The volume, after its label.
            case volume(String)
            /// A key that shows and hides a window: its name, then what a click does to it now
            /// (AIMP 5.40's `Form.Visible`, "Playlist - hide").
            case formVisible(name: String, item: String)
            /// A key running an action: AIMP's words for it, a switch's state, its key.
            case action(AIMPAction.Tooltip)
        }

        /// The script handlers and texts a control names, which what it does is worked out from with
        /// its bindings (`press`).
        struct Handlers: Sendable {
            var onClick: String?
            var onMouseDown: String?
            var onMouseUp: String?
            var onMouseEnter: String?
            var onMouseMove: String?
            var onMouseLeave: String?
            /// `PopupMenu`: a menu of AIMP's (`AIMPSkinPopup`) or one the skin builds.
            var popupMenu: String?
            /// `Hint`: a tooltip's text.
            var hint: String?
        }

        /// `className`: a `SliderMasked` with press handlers is a key the wheel turns. The class is read as
        /// written, not the control's kind: a `Button` bound to a list is a list, yet its press still reads
        /// its class (`press`), so the class strings stay here.
        init(className: String?, handlers: Handlers, bindings: AIMPSkinBindings, index: AIMPSkinIndex) {
            let pressed = Self.press(bindings, handlers: handlers, index: index)
            var displacedMenu: AIMPSkinTarget.Kind?
            // A filmstrip selector with its own press handlers is a button the wheel turns: Soot's
            // big play/pause, prev and next (`cmfSbtn…`) play, pause or skip on a click and stop on
            // a long press through `SbtnOnDown` and `SbtnOnUp`, while the wheel steps
            // `SbtnVolumeRelay`, whose script turns the volume up or down.
            if className == "SliderMasked", case .counter? = pressed, let down = handlers.onMouseDown {
                press = .hold(down: down, up: handlers.onMouseUp)
                wheel = pressed
            } else if case .menu? = pressed, className != "Button", className != "Switch" {
                // AIMP 5.40 opens a `PopupMenu` on the left button only on a key (A4's + key, its
                // logo). On any other control it is the right-click menu, and a left press there
                // moves the form as on its bare face: A4's artist line and display panels across
                // its title bar, SL-1200's record label (`AIMPSkinTarget.Kind.face`).
                press = .face
                wheel = nil
                displacedMenu = pressed
            } else {
                press = pressed
                wheel = nil
            }
            // A control that acts on a left click and names a `PopupMenu` opens the menu on a right
            // click (Sony TC-RX80's EQUALIZER: on/off on the left, the skin's EQ menu on the right).
            let popup = handlers.popupMenu.map { AIMPSkinTarget.Kind.menu(Self.popupMenu($0, index: index)) }
            let pressOpensMenu: Bool = if case .menu = press { true } else { false }
            rightClick = Self.rightClick(bindings, index: index) ?? (pressOpensMenu ? nil : popup) ?? displacedMenu
            holdAction = bindings.all("ActionOnHold").first { $0.pin == "Action" && $0.expression == nil }?.source.flatMap(AIMPAction.init)
            longClick = bindings["ActionOnLongClick"].flatMap { long in
                long.source.flatMap { index.counterModule($0) != nil ? AIMPSkinTarget.LongClick(counter: $0, value: Int(long.expression ?? "") ?? 1) : nil }
            }
            onMouseUp = handlers.onMouseUp
            onMouseEnter = handlers.onMouseEnter
            onMouseMove = handlers.onMouseMove
            onMouseLeave = handlers.onMouseLeave
            hint = Self.hint(bindings, text: handlers.hint, strings: index.strings) ?? Self.actionHint(bindings)
                ?? Self.formHint(bindings) ?? handlers.popupMenu.flatMap { Self.menuHints[$0] }.map(Hint.text)
            let action = bindings["Action"]
            source = action?.source
            if let action, let source = action.source {
                if source == "prvEqualizer", let pin = action.pin {
                    // AIMP 4 has 18 bands (`Band1`–`Band18`), AIMP 5 has 20 (`Band0`–`Band19`).
                    // Neither a preamp nor a band: no value moves (nil, as a control with no `Action` source).
                    moves = pin == "Preamp" ? .provider(.preamp)
                        : pin.hasPrefix("Band") ? Int(pin.dropFirst(4)).map { .equalizerBand(aimp: $0) } : nil
                } else {
                    // A declared counter is the skin's own value, even under a `prv…` name: its drag moves
                    // the counter (`counter(of:)` takes only `.named`), not the player's effect.
                    moves = .provider(index.counterModule(source) != nil ? .named(source) : AIMPSkinProvider(source))
                }
            } else {
                moves = nil
            }
            isActionKey = action != nil
            if let link = bindings["DisplayValue"], let counter = link.source, link.pin == "Position",
               index.selectorCounters.contains(counter), let position = link.expression.flatMap(Self.selectedPosition) {
                lamp = (counter, position)
            } else {
                lamp = nil
            }
        }

        /// N in a lamp's `Value = N`.
        static func selectedPosition(_ expression: String) -> Int? {
            // `Value == N` is no lamp: the display parser rejects it too.
            let parts = expression.replacingOccurrences(of: " ", with: "").lowercased().split(separator: "=", omittingEmptySubsequences: false)
            guard parts.count == 2, parts[0] == "value" else { return nil }
            return Int(parts[1])
        }

        /// What a press does, from the control's `Action` binding:
        /// - an AIMP action (`acPlayerPlay`);
        /// - a tabbed group's `ActivePage`, shaped by the link's `Expression` (`(value+1) mod 3`);
        /// - a tab's `Visibility`: show that tab (Vega's program keys);
        /// - the main form's `Minimize`, the playlist's or library's `Visible`.
        /// A button a script drives names its action on its `Hint` binding instead (Vega MP-120's
        /// transport), unless it has a `PopupMenu`. A `PopupMenu` opens the menu it names: one the
        /// skin builds (`AIMPSkinCustomMenu`), NullPlayer's like it, else the player menu.
        static func press(_ bindings: AIMPSkinBindings, handlers: Handlers, index: AIMPSkinIndex) -> AIMPSkinTarget.Kind? {
            if let link = bindings["Action"], let source = link.source {
                // What the skin declares under a name comes first: its own counter `acMode`, its page
                // group `prvPages`, an item it names `acPlayerPlay`, are not AIMP's action or player
                // value of that name. A control's own name is not among them: controls compile before
                // `byName` is filled, and a restyle reads the name as the load did.
                let declared = index.isDeclared(source)
                if !declared, let action = AIMPAction(source) { return .action(action) }
                if !declared, let kind = Self.playerKey(source, link.pin) { return kind }
                // AIMP providers count 0–100.
                if !declared, let provider = AIMPSkinProvider(player: source), let fixed = Self.fixedValue(link.expression) {
                    return .setValue(provider: provider, value: fixed)
                }
                // No `Expression`: a press turns to the next page, wrapping, as a counter's steps
                // (Kantaris-Teyp's settings: the `>` beside its speaker style number).
                if index.groups[source] != nil, link.pin == "ActivePage" {
                    return .page(group: source, step: AIMPSkinStep(link.expression ?? "Value + 1"))
                }
                if let tab = index.tabOf[source], link.pin == "Visibility" {
                    return .page(group: tab.group, step: AIMPSkinStep(String(tab.index)))
                }
                if index.names.items.contains(source), link.pin == "Visibility" { return .toggle(item: source) }
                // A companion window's key (Technicss' EQ and amplifier, Sony Media Tower's speakers).
                if index.companions.contains(source), link.pin == "Visible" { return .toggle(item: source) }
                if link.pin == "Position", index.providers[source]?.kind.isCounter == true {
                    // No `Expression`: a press steps it on one, wrapping at its `Module` (M5's gray-art
                    // switch toggles its two-position counter).
                    return .counter(name: source, step: AIMPSkinStep(link.expression ?? "Value + 1"))
                }
                // Pin names are matched without regard to case, as AIMP reads them (`AIMPSkinSource`).
                switch (source, link.pin?.lowercased()) {
                case (AIMPFormRole.mainForm, "minimize"): return .action(.mainMinimize)
                // The Mini Player's key back to the player: it hides, and the deck shows in its place.
                // `MinimizedToTray` is the state the Mini Player stands for, which a press turns back:
                // AIMP 5.40 brings 7themes' deck back on its Mini Player's `TCButtonRestore`.
                // (One `where` per pattern: a `where` binds only to the last pattern of a case.)
                case (AIMPFormRole.miniPlayerForm, "restorefromtray") where index.companions.contains(source): return .toggle(item: source)
                case (AIMPFormRole.miniPlayerForm, "minimizedtotray") where index.companions.contains(source): return .toggle(item: source)
                case (AIMPFormRole.miniPlayerForm, "pinchildren"): return .action(.miniPlayerPinChildren)
                // A window's own maximize key: the window fills the screen and back (the WMP skins'
                // main form, the playlist's or library's window).
                case (let frame, "maximize") where index.companions.contains(frame) || frame == AIMPFormRole.mainForm: return .maximize
                case (AIMPFormRole.mainForm, "stayontop"), (AIMPFormRole.miniPlayerForm, "stayontop"): return .action(.mainStayOnTop)
                case (let frame, "visible"): if let opens = AIMPFormRole(frame).opens { return opens }
                default: break
                }
            }
            // Not on a key with a `PopupMenu`: there the `Hint` is only its tooltip, and a left click
            // opens the menu (AIMP 5.40: Mayak-203's tone key, hinted "Equalizer [On]", and RealPlayer
            // 11's search key, hinted `acSearchAdvanced`, each open their menu and take no action).
            // A `Hint` is only the tooltip where a `PopupMenu` takes the click, hence the guard.
            if handlers.popupMenu == nil, let hint = bindings.all("Hint").lazy.compactMap({ $0.source.flatMap(AIMPAction.init) }).first {
                return .action(hint)
            }
            if let handler = handlers.onClick { return .handler(handler) }
            if let down = handlers.onMouseDown { return .hold(down: down, up: handlers.onMouseUp) }
            return handlers.popupMenu.map { .menu(Self.popupMenu($0, index: index)) }
        }

        /// The menu a `PopupMenu` names: one the skin builds (`AIMPSkinCustomMenu`), else AIMP's own.
        static func popupMenu(_ name: String, index: AIMPSkinIndex) -> AIMPSkinPopup? {
            index.menuNames.contains(name) ? .custom(name) : AIMPSkinPopup(name)
        }

        /// A link's fixed `Expression` for a player value, AIMP's 0–100 as 0–1: nil for none or one
        /// that is not a finite number, held to the range (`150` is the top).
        private static func fixedValue(_ expression: String?) -> Double? {
            guard let fixed = expression.flatMap(Double.init), fixed.isFinite else { return nil }
            return min(1, max(0, fixed / 100))
        }

        /// A `ContextMenu` binding: a knob back to its middle (the Akais' bass and treble to 60),
        /// the balance keys to centre, an action.
        private static func rightClick(_ bindings: AIMPSkinBindings, index: AIMPSkinIndex) -> AIMPSkinTarget.Kind? {
            guard let link = bindings["ContextMenu"], let source = link.source else { return nil }
            if !index.isDeclared(source), let kind = Self.playerKey(source, link.pin) { return kind }
            if let fixed = link.expression.flatMap(Double.init) {
                // A reset no `Int` holds (`1e300`, `inf`) is none.
                if index.counterModule(source) != nil {
                    return Int(exactly: fixed.rounded(.towardZero)).map { .counter(name: source, step: AIMPSkinStep(String($0))) }
                }
                // The preamp knob's reset is the preamp, as its drag is (`moves`), not a value named
                // `prvEqualizer`.
                let player = source == "prvEqualizer" && link.pin == "Preamp" ? AIMPSkinProvider.preamp : AIMPSkinProvider(player: source)
                if let provider = player, let value = Self.fixedValue(link.expression) {
                    return .setValue(provider: provider, value: value)
                }
            }
            if let action = AIMPAction(source), link.pin == "Action" { return .action(action) }
            return nil
        }

        /// What a key bound to one of the player's pins does, as the maintainer assigned it
        /// (`docs/aimp/control-assignments.md`): the EQ curve opens the equalizer, its preset pin the
        /// presets, its `Enabled` and `Auto` switch the EQ and EQ Profiles; the bookmarks' menu is the
        /// playlist's, the visualization's the Visualizations menu; `FullScreen` the visualization
        /// window full screen; the playlist manager the playlist window. Nil for any other pin.
        static func playerKey(_ source: String, _ pin: String?) -> AIMPSkinTarget.Kind? {
            // AIMP reads a pin's name without regard to case, as `AIMPSkinHostState.pin` does.
            switch (source, pin?.lowercased()) {
            case ("prvEqualizer", "curve"): .action(.mainShowEqualizer)
            case ("prvEqualizer", "preset"): .menu(.equalizer)
            case ("prvEqualizer", "enabled"): .action(.equalizerSwitch)
            case ("prvEqualizer", "auto"): .action(.equalizerAuto)
            case ("prvBookmarks", "contextmenu"), ("prvBookmarks", nil): .menu(.playlist)
            case ("prvVisual", "contextmenu"): .menu(.visualization)
            case ("prvVisual", "fullscreen"): .action(.visualFullScreen)
            case ("prvVisual", nil): .action(.visualizationShow)
            case ("prvPlaylistManager", "action"): .action(.mainShowPlaylist)
            default: nil
            }
        }

        /// A key with no hint of its own that runs an AIMP action: AIMP 5.40 titles it by the action
        /// (IZOT's `StopBtn`, "Stop playback"; AIMP 2's VisPrev and VisNext), rather than the playing
        /// track the window shows over a bare control.
        private static func actionHint(_ bindings: AIMPSkinBindings) -> Hint? {
            guard let link = bindings["Action"], link.pin == "Action", let tooltip = link.source.flatMap(AIMPAction.tooltip(named:)) else { return nil }
            return .action(tooltip)
        }

        /// A key bound to a window's `Visible`, or to a docked one's `Visibility` (Aurorae's `PlsBtn`
        /// and `EQBtn`): AIMP 5.40 names the window and what a click does, "Playlist - hide" or
        /// "Equalizer - show".
        private static func formHint(_ bindings: AIMPSkinBindings) -> Hint? {
            guard let link = bindings["Action"], link.pin == "Visible" || link.pin == "Visibility", let frame = link.source else { return nil }
            let name: String
            switch AIMPFormRole(frame) {
            case .playlist: name = "Playlist"
            case .equalizer: name = "Equalizer"
            default: return nil
            }
            return .formVisible(name: name, item: frame)
        }

        /// A menu key's tooltip, AIMP 5.40's own for the menu it opens (`english.lng`'s `pm….h`):
        /// Aurorae's `MenuBtn` is "Main menu".
        static let menuHints = [
            "pmMainMenu": "Main menu", "pmMLMainMenu": "Main menu - music library", "pmQuickOptions": "Quick settings",
            "pmEqualizer": "Equalizer Settings", "pmAdd": "Add items menu", "pmDelete": "Remove items menu",
            "pmMLDelete": "Remove items menu", "pmMisc": "Misc menu", "pmMLMisc": "Misc menu", "pmSorting": "Sort items menu",
            "pmManagePlaylist": "Playlist management", "pmPlaylistList": "Playlists list", "pmNewPlaylist": "New Playlist...",
            "pmUtilities": "Utilities", "pmMLGroupingPresets": "Grouping Presets", "pmMLLabels": "Labels menu", "pmMLTableViews": "Views",
        ]

        /// The player values a hint may name, as AIMP's own menus call them.
        static let valueNames: [String: String] = {
            var names = [
                "prvVolume": "Volume", "prvBalance": "Balance", "prvSpeed": "Speed", "prvTempo": "Tempo",
                "prvPitch": "Pitch", "prvTrueBass": "Bass", "prvEnhancer": "Enhancer",
            ]
            for effect in SoundEffect.allCases { names[effect.wireName] = effect.title }
            return names
        }()

        private static func hint(_ bindings: AIMPSkinBindings, text: String?, strings: [String: String]) -> Hint? {
            if let link = bindings["Hint"], let source = link.source {
                if let tooltip = AIMPAction.tooltip(named: source) { return .action(tooltip) }
                if source == "prvPlayingFileInfo" || source == "prvQFI" { return .playingTrack }
                if AIMPSkinProvider(player: source) != nil, let format = link.textFormat, !format.contains("%") {
                    let label = AIMPSkinLanguage.expanded(format, strings: strings)
                    return source == "prvVolume" ? .volume(label) : .text(label)
                }
                // A player value with no text of its own: its name (Vega MP-120's program keys, each
                // naming the value it picks: Balance, Echo … Pitch), not the playing track.
                if let name = Self.valueNames[source] { return .text(name) }
            }
            return text.map { .text(AIMPSkinLanguage.expanded($0, strings: strings)) }
        }
    }
}

extension AIMPSkinControl {
    /// The playlist tabs a key scrolls (`PlaylistTabs.ScrollUp`, a `TabControl`'s `ScrollDown`), and
    /// which way.
    func tabsScrolled(index: AIMPSkinIndex) -> (name: String, tabs: Int)? {
        guard let link = bindings["Action"], link.pin == "ScrollUp" || link.pin == "ScrollDown",
              let source = link.source, case .control(let tabs)? = index.byName[source], tabs.kind.showsPlaylists
        else { return nil }
        return (source, link.pin == "ScrollUp" ? -1 : 1)
    }

    /// Such a key of a `PlaylistTabs`, which AIMP 5.40 turns off while nothing is hidden: MediaTower's
    /// ◂ ▸ either side of its "Default" tab show their disabled frame, nothing.
    func scrollsPlaylistTabs(index: AIMPSkinIndex) -> Bool {
        guard let source = tabsScrolled(index: index)?.name, case .control(let tabs)? = index.byName[source],
              case .playlistTabs = tabs.kind else { return false }
        return true
    }
}

extension AIMPSkinControl {
    /// What a right-click on it does: `input`'s, but for a spectrum or level meter asking for the visualization
    /// menu. The menu's modes draw only in a `VisualDisplay`, never in these, so NullPlayer's own menu opens
    /// there instead (the maintainer's call, 2026-12-23; AIMP 5.40 opens its visualization menu).
    var rightClick: AIMPSkinTarget.Kind? {
        switch kind {
        case .spectrum, .spectrogram, .gauge: input.rightClick == .menu(.visualization) ? nil : input.rightClick
        default: input.rightClick
        }
    }
}
