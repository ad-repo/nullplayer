import Foundation

/// What a script reaches beyond its own variables: the host calls that read the dataflow, and the
/// objects `FindObject` finds (the skin's controls, items and providers, and the player's), with
/// what `Set`, `Get` and `Execute` do to each.
extension AIMPSkinScript {
    /// The calls that read the skin or the player, resolved by name as the script compiles (the
    /// rest are `Builtin`s).
    enum HostCall: Sendable {
        /// `BindingsGetDataAsText(source, pin)`, and `…AsText3(source, pin, expression, format)`
        /// with a link's own `Expression` and `TextFormat` (DEFIX Hi-End's search links read `%T`,
        /// `%R` and `%A` of `prvPlayingFileInfo.FileInfo` this way).
        case dataAsText, dataAsText3
        /// `BindingsGetDataAsInteger`, `…AsFloat`, `…AsBoolean`.
        case dataAsNumber
        /// What scripts store with `ConfigSet` and read back with `ConfigGet(name, default)`.
        case configGet, configSet
        case findObject
        /// The object the script belongs to: the control or provider that runs it.
        case current

        init?(_ key: String) {
            switch key {
            case "bindingsgetdataastext": self = .dataAsText
            case "bindingsgetdataastext3": self = .dataAsText3
            case "bindingsgetdataasinteger", "bindingsgetdataasfloat", "bindingsgetdataasboolean": self = .dataAsNumber
            case "configget": self = .configGet
            case "configset": self = .configSet
            case "findobject": self = .findObject
            case "self": self = .current
            default: return nil
            }
        }
    }

    /// What `FindObject(name)` finds, resolved once: one of the player's values, read as a knob bound
    /// to it reads it (`AIMPSkinProvider`), or the skin's own (an item or control, a `Schema.xml`
    /// provider, an action, a list), whichever the name finds.
    struct HostObject {
        let name: String
        let kind: Kind
        let element: AIMPSkinIndex.Element?
        let provider: AIMPSkinIndex.Provider?

        enum Kind {
            /// The track's position, the volume, the balance, or the speed (AIMP's speed and tempo:
            /// NullPlayer's tempo-preserving speed is both).
            case player(AIMPSkinProvider)
            /// `prvEqualizer`: its `BandValue<n>` and `PreampValue`, in dB.
            case equalizer
            case skin
        }

        init(_ name: String, in skin: AIMPSkin) {
            self.name = name
            switch AIMPSkinProvider(name) {
            case .named:
                kind = name == "prvEqualizer" ? .equalizer : .skin
            case let provider:
                kind = .player(provider)
            }
            element = skin.index.byName[name]
            provider = skin.index.providers[name]
        }

        /// One of the lists the skin's windows draw from NullPlayer's: their style is the skin's to set.
        var list: AIMPSkinList? { AIMPSkinList(rawValue: name) }
        /// The control it names, if it names one.
        var control: AIMPSkinControl? { if case .control(let control)? = element { control } else { nil } }
    }

    /// A property a script sets or reads with `Set(name, value)` and `Get(name)`, its name read without
    /// regard to case, as AIMP 5.40 reads it: Himera 1.1's tone sliders write `'bandvalue1'`…, and AIMP
    /// saved the curve they make (2026-12-11, `[AIMPSoundOut.DSP] FFTEqualizer.Bands`).
    enum Property {
        case activePage, position, state, visible, enabled, interval, template, opacity, frameIndex, parent, name, tag
        /// A control's text as shown (`DisplayText`).
        case displayText
        /// `PlaceInfo.Margins.Left` … `Bottom`: 0 left, 1 top, 2 right, 3 bottom; nil for another side.
        case margin(Int?)
        /// `PlaceInfo.Size.Width` and `Height` (`vertical`).
        case size(vertical: Bool)
        /// A form's `Monitor.Width` and `Monitor.Height` (`vertical`): its screen's size.
        case monitor(vertical: Bool)
        /// An item's `AlignmentMargins.Left` … `Bottom`, sides as `margin`'s.
        case alignmentMargin(Int?)
        /// `ActualWidth` and `ActualHeight` (`vertical`): the size it is laid out at.
        case actual(vertical: Bool)
        /// The equalizer's `PreampValue` and `BandValue<n>` (AIMP's band n).
        case preamp
        case band(Int)
        /// A concatenator's `Expression`, its text's template.
        case expression
        /// A form window's `WindowState`: `wsNormal` or `wsMaximized`.
        case windowState
        /// A form window's `Left`, `Top`, `Width` or `Height` (of anything else, a property as `other`).
        case place(AIMPSkinFormSide)
        case other

        private static let marginPrefix = "placeinfo.margins.", alignmentPrefix = "alignmentmargins.", bandPrefix = "bandvalue"

        init(_ name: String) {
            let name = name.lowercased()
            switch name {
            case "activepage": self = .activePage
            case "position": self = .position
            case "state": self = .state
            case "visible": self = .visible
            case "enabled": self = .enabled
            case "interval": self = .interval
            case "template": self = .template
            case "blendingmodeopacity": self = .opacity
            case "frameindex": self = .frameIndex
            case "parent": self = .parent
            case "name": self = .name
            case "tag": self = .tag
            case "displaytext": self = .displayText
            case "preampvalue": self = .preamp
            case "expression": self = .expression
            case "windowstate": self = .windowState
            case "actualwidth": self = .actual(vertical: false)
            case "actualheight": self = .actual(vertical: true)
            case "monitor.width": self = .monitor(vertical: false)
            case "monitor.height": self = .monitor(vertical: true)
            case "placeinfo.size.width": self = .size(vertical: false)
            case "placeinfo.size.height": self = .size(vertical: true)
            default:
                if let side = AIMPSkinFormSide.allCases.first(where: { $0.rawValue.lowercased() == name }) {
                    self = .place(side)
                } else if name.hasPrefix(Self.marginPrefix) {
                    self = .margin(["left", "top", "right", "bottom"].firstIndex(of: String(name.dropFirst(Self.marginPrefix.count))))
                } else if name.hasPrefix(Self.alignmentPrefix) {
                    self = .alignmentMargin(["left", "top", "right", "bottom"].firstIndex(of: String(name.dropFirst(Self.alignmentPrefix.count))))
                } else if name.hasPrefix(Self.bandPrefix), let band = Int(name.dropFirst(Self.bandPrefix.count)) {
                    self = .band(band)
                } else {
                    self = .other
                }
            }
        }
    }
}

extension AIMPSkinScript.Run {
    typealias Value = AIMPSkinScript.Value
    typealias Unsupported = AIMPSkinScript.Unsupported
    typealias HostObject = AIMPSkinScript.HostObject
    typealias Member = AIMPSkinScript.Member

    func host(_ call: AIMPSkinScript.HostCall, _ args: [Value]) throws -> Value {
        func arity(_ count: Int) throws {
            guard args.count == count else { throw Unsupported(what: "\(call) arguments") }
        }
        switch call {
        case .dataAsText:
            try arity(2)
            // Through the text reader the four-argument form uses: a page as its name (Mayak MP-140C
            // builds `Skin.VUAveraged` + 'Green' from its `Colour` group), `FileInfo` as the title, a
            // number as its digits.
            return .string(text(of: link(source: args[0].string, pin: args[1].string, expression: "", textFormat: "")))
        case .dataAsText3:
            try arity(4)
            return .string(text(of: link(source: args[0].string, pin: args[1].string, expression: args[2].string,
                                         textFormat: args[3].string)))
        case .dataAsNumber:
            try arity(2)
            return .number(flow.value(args[0].string, args[1].string))
        case .configGet:
            return .string(engine.state.script.config[args.first?.string ?? ""] ?? (args.count > 1 ? args[1].string : ""))
        case .configSet:
            // Held to `storedKeyLimit` keys of `storedTextLimit` bytes: the store is copied and
            // compared with every job, so a loop of fresh names would grow every frame's work.
            guard args.count >= 2 else { return .none }
            let key = args[0].string, text = args[1].string
            let config = engine.state.script.config
            guard key.utf8.count <= Self.longestPropertyPath, text.utf8.count <= Self.storedTextLimit,
                  config[key] != nil || config.count < Self.storedKeyLimit else { return .none }
            engine.state.script.config[key] = text
            return .none
        case .findObject:
            return .object(HostObject(skin.index.objectName(args.first?.string ?? ""), in: skin))
        case .current:
            return lookup("sender") ?? .none
        }
    }

    /// `target.member(args…)`.
    func method(_ target: Value, _ member: Member, _ args: [Value]) throws -> Value {
        if let handled = try bindingsMethod(target, member, args) { return handled }
        switch (target, member) {
        case (.resource(let id), .set) where args.count == 2:
            // A resource the skin declares is always repointed (A4 3.2's theme scripts repoint more
            // than `storedKeyLimit`); a name it does not declare is held as `ConfigSet`'s store is,
            // since `FindResource` answers any name and a loop of fresh ones would grow every job's state.
            let target = args[1].string, links = engine.state.script.resourceLinks
            if args[0].string == "ID", id.utf8.count <= Self.longestPropertyPath, target.utf8.count <= Self.longestPropertyPath,
               skin.resources[id] != nil || links[id] != nil || links.count < Self.storedKeyLimit {
                engine.state.script.resourceLinks[id] = target
            }
            // A resource's other settings are the skin's to keep; nothing here draws them yet.
            return .none
        case (.resource(let id), .get) where args.count == 1:
            if args[0].string == "ID" { return .string(engine.state.script.resourceLinks[id] ?? id) }
            // A resource's own setting (`FindResource('Skin.Default').Get('Value')`: a theme colour).
            let text = skin.resources[engine.state.script.resourceLinks[id] ?? id]?.settings[args[0].string] ?? ""
            return Double(text).map(Value.number) ?? .string(text)
        case (.object(let object), .set) where args.count == 2:
            try set(object, args[0].string, to: args[1])
            return .none
        case (.object(let object), .get) where args.count == 1:
            return get(object, args[0].string)
        case (.object(let object), .execute):
            try execute(object)
            return .none
        // Docking (`AIMPSkinDockSites`): a form into its site and out to its window, and an item or
        // control into another item (Soot's all-in-one mode, A4 3.2's layouts).
        case (.object(let object), .parent) where args.isEmpty:
            return flow.parent(of: object.name).map { .object(HostObject($0, in: skin)) } ?? .none
        // Only a form a site holds docks (`AIMPSkinDataflow.isDocked`); any other name would only grow the state.
        case (.object(let object), .dock) where args.isEmpty:
            if skin.index.siteOf[object.name] != nil { engine.state.script[object.name].docked = true }
            return .none
        case (.object(let object), .undock) where args.isEmpty:
            if skin.index.siteOf[object.name] != nil { engine.state.script[object.name].docked = false }
            return .none
        case (.object, .getResourceName), (.resource, .getResourceName):
            return .string(target.string)
        // Update batching and the clipboard: nothing to do here.
        case (_, .beginUpdate), (_, .endUpdate), (_, .copyToClipboard):
            return .none
        // A mouse handler's event: the window only passes the left button on, and whether a handler
        // took the event (`Handled`) changes nothing NullPlayer does next.
        case (.arguments, .get) where args.count == 1:
            if args[0].string == "Button" { return .string("mbLeft") }
            return .number(arguments[args[0].string] ?? 0)
        case (.arguments, .set) where args.count == 2:
            return .none
        // A form event's data (its new size, `PlaceInfo.ActualWidth`): NullPlayer's forms pass none.
        case (.eventData, .get) where args.count == 1:
            return .number(0)
        // A visualization handler's data: one band of the spectrum, 0–100. AIMP's 256 bands, low
        // to high, laid over however many the host has.
        case (.visualData, .spectrum):
            let spectrum = flow.host.feedback.spectra.mix
            guard !spectrum.isEmpty else { return .number(0) }
            let band = Int(Double(max(0, min(255, AIMPSkinFormat.integer(args.last?.number ?? 0)))) / 256 * Double(spectrum.count))
            return .number(spectrum[min(band, spectrum.count - 1)] * 100)
        default:
            throw Unsupported(what: "method \(member)(\(args.map(\.string).joined(separator: ","))) on \(target.described)")
        }
    }

    // MARK: - Objects

    /// The longest dotted property path a script may set, and how many names it may hold.
    static let longestPropertyPath = 256
    static let deepestPropertyPath = 8
    /// The most a script may keep: text per value (a caption, a colour, a template), and keys per
    /// store (`ConfigSet`'s, one object's `properties`). The busiest gate skin keeps a few dozen
    /// short values; the state is copied and compared with every job, so it stays small.
    static let storedTextLimit = AIMPSkinTemplate.textLimit
    static let storedKeyLimit = 256

    /// Whether the skin has anything of `object`'s name for a script to set: an element, a
    /// provider, a list, a group or an item. Anything else is no object of the skin's, and setting
    /// it would only grow the state.
    private func isKnown(_ object: HostObject) -> Bool {
        if case .skin = object.kind {
            let names = skin.index.names
            return object.element != nil || object.provider != nil || object.list != nil
                || names.groups.contains(object.name) || names.items.contains(object.name)
        }
        return true
    }

    /// Whether `name` is one of the skin's forms, each a window of its own: the main form or a companion.
    private func isForm(_ name: String) -> Bool {
        name == AIMPFormRole.mainForm || skin.index.companions.contains(name)
    }

    private func set(_ object: HostObject, _ path: String, to value: Value) throws {
        let name = object.name
        // A form's window moved or sized: the window's to do (Flo 4K widens its bar to the screen's
        // width this way). Asked before `isKnown`, which knows the main form by no name of its own.
        let property = AIMPSkinScript.Property(path)
        if case .place(let side) = property, isForm(name), value.number.isFinite {
            engine.ask(.place(form: name, side, value.number))
            return
        }
        guard isKnown(object) else { return }
        switch (object.kind, property) {
        case (_, .activePage):
            engine.state.turn(name, to: AIMPSkinFormat.integer(value.number), mirroring: false, flow: flow)
        case (.player(let provider), .position):
            setPlayer(provider, value.number)
        // The equalizer in dB: `BandValue<n>` (AIMP's band n) and `PreampValue` (the GX-F90's bass
        // and treble knobs shape the low and high bands this way). It has nothing else to set.
        case (.equalizer, .preamp):
            engine.setPreamp(AIMPSkinProvider.preamp.value(script: value.number))
        case (.equalizer, .band(let aimp)):
            if let band = flow.host.player.eqBand(aimp: aimp, aimp5: skin.index.dialect.aimp5Equalizer) {
                engine.setEqualizer(band: band, aimp: aimp, to: AIMPSkinProvider.equalizerBand(band).value(script: value.number))
            }
        case (.equalizer, _):
            break
        case (_, .position):
            // A scripted counter runs its script when it moves (Red Bias 2.0's layout switch sets
            // `ThemeSettingLayout`, whose script docks and undocks the library).
            // `movingCounter` writes the position itself, after keeping the old one: out of budget,
            // the counter stays where it was and this script stops too, so both run again.
            // Held through its `Module`, as a default, a binding or a key's step is: a scripted
            // counter's script runs on the wrapped position, and only when that moves.
            let position = flow.wrapped(AIMPSkinFormat.integer(value.number), counter: name)
            let moved = AIMPSkinFormat.integer(flow.value(name, "Position")) != position
            if moved, object.provider?.kind == .counter(scripted: true) {
                try engine.movingCounter(name, to: position)
            } else {
                engine.state.script[name].counter = position
            }
        case (_, .state) where object.element?.className == "StateDisplay":
            engine.state.animation[name].frame = AIMPSkinFormat.integer(value.number)
        case (_, .visible):
            // A group shows one page: shown, a page turns its group to it, the rest going. AIMP 5.40
            // shows Sharp GF-777's `FF`, then `Null`, in its seek group (shown beside the page the
            // group had, both seek timers ran and REW went down with FF, #939), steps Analogue's
            // display graph a view at a time, and swaps Unfavourable's `Group_Full` page for the one
            // its rail key's script shows (#1114).
            // Not as the skin sets up, in a group no page binding turns: the scripts keys fire run
            // at load here (`Engine.settle`), where AIMP does not run them (Unfavourable's two menu
            // scripts would leave its rail 282 wide; AIMP opens it narrow). Turned then, G.O.A.T.
            // opened on its compact caption and Unfavourable on its visualization page; AIMP 5.40
            // opens both on their first.
            // Only a group with no `ActivePage` binding (that turns it, unmeasured in AIMP over
            // one), to a page its bindings leave on (turned to one they hide, the group showed none).
            if value.isTrue, let tab = skin.index.tabOf[name], !engine.settingUp || skin.index.pageGates[tab.group] != nil,
               flow.pageLink(tab.group) == nil, flow.pageIsOn(tab.group, page: tab.index) {
                engine.state.showPage(tab, flow: flow)
            } else {
                // Holds until its `Visibility` bindings next change from where they stand now
                // (`AIMPSkinState+Overrides`).
                engine.state.override(.visible, of: name, to: value.isTrue, flow: flow)
            }
        case (_, .enabled):
            engine.state.script[name].timerEnabled = value.isTrue
            // As `Visible`'s: the timer's `Accessibility` gate as it stands now, so only a later
            // change of it takes the timer back (`Engine.fireTimers`).
            if object.provider?.kind == .timer, let gate = object.provider?.bindings["Accessibility"] {
                engine.state.script[name].timerGate = flow.value(of: gate)
            }
        case (_, .interval):
            engine.state.script[name].timerInterval = value.number
        case (_, .margin(let side)):
            if let side { engine.state.script[name].margins[side] = value.number }
        case (_, .size(let vertical)) where object.control?.placement != nil:
            engine.state.script[name].sizes[vertical ? 1 : 0] = value.number
        case (_, .template):
            let text = value.string
            guard text.utf8.count <= Self.storedTextLimit else { return }
            // A script's `'@Lng:48;'` reads through the skin's strings, as its markup's does (Telos's
            // options form). The expansion is held to the same limit: a few bytes of `@Lng:k;` each
            // name a string of the skin's, as long as it likes.
            let expanded = AIMPSkinLanguage.expanded(text, strings: skin.strings)
            guard expanded.utf8.count <= Self.storedTextLimit else { return }
            engine.state.script[name].text = expanded
        case (_, .opacity):
            engine.state.animation[name].opacity = min(255, max(0, value.number))
        case (_, .frameIndex):
            engine.state.animation[name].frame = AIMPSkinFormat.integer(value.number)
            // Outside a frame (a click's handler) there is no clock: the next frame starts the
            // interval (`Engine.stepAnimators`), so the frame set shows for its full delay.
            let clock = flow.host.feedback.clock
            engine.state.animation[name].stepped = clock > 0 ? clock : .infinity
        case (_, .parent):
            // Only into something the skin has that can hold it, and not under itself or anything it
            // holds: a holder that does not exist, or a loop, would take it out of every window. An
            // item goes only into an item; a control into an item or a control. The walk goes to the
            // top, however far.
            guard case .object(let parent) = value, let holder = skin.index.byName[parent.name] else { break }
            if case .item? = object.element, case .control = holder { break }
            var above: String? = parent.name, seen: Set<String> = []
            while let next = above {
                if next == name || !seen.insert(next).inserted { return }
                above = flow.parent(of: next)
            }
            engine.state.script[name].parent = parent.name
        case (_, .expression) where object.provider?.kind == .concatenator:
            let text = value.string
            guard text.utf8.count <= Self.storedTextLimit else { return }
            engine.state.script[name].expression = text
        default:
            // Any other property of a control, item or list: kept, and drawn
            // (`AIMPSkinState.Object.properties`). A colour given as a Delphi colour (`$F1F1F1`,
            // no alpha) is opaque. Of anything else (a form, a provider, a name the skin lacks) it
            // is AIMP's own, which nothing here draws: the run goes on.
            // A skin's paths are a few short names (`Resources.ItemBackgroundColors.Playing`); a
            // longer one is no property of AIMP's, and setting it would nest a property per name.
            guard object.element != nil || object.list != nil, path.utf8.count <= Self.longestPropertyPath,
                  path.split(separator: ".", omittingEmptySubsequences: false).count <= Self.deepestPropertyPath else { return }
            let text: String
            if case .number(let number) = value {
                let colour = path.hasSuffix("Color") || path.contains("Color.") || path.contains("Colors.")
                text = colour && !path.hasSuffix(".ID") && number >= 0 && number <= 0xFF_FFFF
                    ? String(AIMPSkinColor.argb(delphi: Int64(number))) : String(AIMPSkinFormat.integer(number))
            } else {
                text = value.string
            }
            // An item's size set as the skin loads is not kept: AIMP 5.40 opens G.O.A.T. at its
            // caption's written 136 px and Unfavourable with its menu shut, though the size scripts of
            // both run on their counters' first value (52 px; 282 px, open). Nor its margins, set with
            // them. Set later (Flo 4K's slip, a theme key, Soot's settings timer), they lay the frame
            // out (`AIMPSkinItem.Layout.scripted`).
            if engine.settingUp, case .item? = object.element, AIMPSkinItem.Layout.isScripted(path) { return }
            let properties = engine.state.script[name].properties
            guard text.utf8.count <= Self.storedTextLimit,
                  properties[path] != nil || properties.count < Self.storedKeyLimit else { return }
            engine.state.script[name].properties[path] = text
        }
    }

    /// What setting one of the player's values asks of it, from the script's units: the balance
    /// −1…1 (Mayak-232's left and right volume sliders), speed and tempo as multipliers (Kenwood's
    /// effects reset sets them to 1).
    private func setPlayer(_ provider: AIMPSkinProvider, _ value: Double) {
        switch provider {
        // The player's position is the track's: setting it seeks (Technics' counter reset rewinds
        // to 0), asked of the window as `AIMPSkinCommand.seek`.
        case .position: engine.ask(.seek(seconds: value))
        // AIMP centres pitch on 0 where speed and tempo sit on 1: the effect resets of Kenwood
        // KX-4520, Onkyo TA-2066 and Teac V-3RX set Speed 1, Tempo 1, Pitch 0.
        // Kenwood KX-4520's effect reset sets each effect's Position to 0: off.
        case .volume, .balance, .speed, .pitch, .trueBass, .enhancer, .soundEffect:
            engine.ask(.set(provider, provider.value(script: value)))
        // Never a `.player` object's (`HostObject` makes these four only).
        case .preamp, .equalizerBand, .named:
            break
        }
    }

    private func get(_ object: HostObject, _ path: String) -> Value {
        let name = object.name
        let property = AIMPSkinScript.Property(path)
        // A form window's place when the job was asked for: a `Set` of it is the window's to do,
        // after the job, so it reads back only in a job asked for after that.
        if case .place(let side) = property, let place = flow.host.places[name] {
            switch side {
            case .left: return .number(place.minX)
            case .top: return .number(place.minY)
            case .width: return .number(place.width)
            case .height: return .number(place.height)
            }
        }
        if case .monitor(let vertical) = property, let monitor = flow.host.monitors[name] {
            return .number(vertical ? monitor.height : monitor.width)
        }
        // A4's layout keys size the deck to the layout only while it is `wsNormal` (`ResetWindowSize`).
        if case .windowState = property, flow.host.places[name] != nil {
            return .string(flow.host.maximized.contains(name) ? "wsMaximized" : "wsNormal")
        }
        switch (object.kind, property) {
        case (.player(.balance), .position):
            return .number(AIMPSkinProvider.balance.script(value: flow.host.player.balance))
        // Speed (and tempo) as a multiplier, pitch about 0: what `Set` takes (`setPlayer`).
        case (.player(.speed), .position):
            return .number(AIMPSkinProvider.speed.script(value: flow.host.player.speed))
        case (.player(.pitch), .position):
            return .number(AIMPSkinProvider.pitch.script(value: flow.host.player.pitch))
        case (.equalizer, .preamp):
            return .number(AIMPSkinProvider.preamp.script(value: flow.host.player.preamp))
        case (.equalizer, .band(let aimp)):
            guard let band = flow.host.player.eqBand(aimp: aimp, aimp5: skin.index.dialect.aimp5Equalizer) else { return .number(0) }
            return .number(AIMPSkinProvider.equalizerBand(band).script(value: flow.host.player.eqGains[band]))
        case (.equalizer, _):
            return .number(0)
        case (_, .margin(let side)):
            guard let side else { return .number(0) }
            if let moved = engine.state.script[name].margins[side] { return .number(moved) }
            let margins = object.element?.writtenMargins ?? []
            return .number(margins.indices.contains(side) ? margins[side] : 0)
        // A control's size as a script set it, else as written (Soot's toggles row, 50 px high).
        case (_, .size(let vertical)):
            let axis = vertical ? 1 : 0
            if let set = engine.state.script[name].sizes[axis] { return .number(set) }
            guard let size = object.control?.placement?.size else { return .number(0) }
            return .number(Double(vertical ? size.height : size.width))
        // An item's margins as a script set them, else as written: Soot's settings timer adds its
        // content's side margins (25 and 18) to its rows' widths. Read as anything else, 0.
        case (_, .alignmentMargin(let side)):
            guard let side, case .item(let item)? = object.element,
                  let margins = item.layout.scripted(engine.state.script[name].properties).margins else { return .number(0) }
            return .number(Double([margins.left, margins.top, margins.right, margins.bottom][side]))
        // As laid out (`Engine.actualSize`): Soot's settings timer sizes its rows to its hidden
        // caption templates' text and its window to its side pane's width.
        // A window is at most 32,767 px a side (Windows' 16-bit coordinates): Soot's 400,000-px colour
        // bar reads short of the 380,000 it tests for, and AIMP 5.40 draws its bar plain.
        case (_, .actual(let vertical)):
            let size = engine.actualSize(of: name) ?? .zero
            return .number(min(Double(vertical ? size.height : size.width), Self.largestWindowSide))
        case (_, .parent):
            return flow.parent(of: name).map { .object(HostObject($0, in: skin)) } ?? .none
        case (_, .name):
            return .string(name)
        // The player's state reads as AIMP's enumeration names.
        case (.player(.position), .state):
            switch flow.host.player.playState {
            case .playing: return .string("opsPlay")
            case .paused: return .string("opsPause")
            case .stopped: return .string("opsStop")
            }
        case (_, .activePage):
            return .number(Double(flow.activePage(name)))
        case (_, .visible):
            // Without a script's say, whether it shows as drawn (its `Visibility` bindings, its
            // `InitialVisible`): a toggle that flips what it reads starts from what is seen.
            if let set = engine.state.script[name].visible { return .number(set ? 1 : 0) }
            switch object.element {
            case .control(let control)?: return .number(flow.isShown(control) ? 1 : 0)
            // An item as the engine reads it: its page, its dock site and AutoHide too.
            case .item?: return .number(flow.value(name, "Visibility"))
            case nil: return .number(1)
            }
        // A control's text as it shows: Soot reads its hidden language labels so (`dbLocalOffOn`'s
        // "Off|On") to build its settings' switch captions; read as a number, they said 0. A template
        // a script set (`Template`) is what shows.
        case (_, .displayText):
            guard case .control(let control)? = object.element else { return .string("") }
            return .string(flow.text(control))
        // A control's `Tag`, as the skin wrote it (Red Bias 2.0's layout switches: 0, 1, 2).
        case (_, .tag) where object.element?.tag != nil:
            let tag = object.element?.tag ?? ""
            return Double(tag).map { .number($0) } ?? .string(tag)
        // An animator's frame as it stands: Kenwood KX-4520's peak marker script reads it and moves
        // the marker only up; read as 0, the marker sat on the level, hidden in its bar.
        case (_, .frameIndex):
            return .number(flow.value(name, "AnimationFrameIndex"))
        default:
            if let colour = colour(of: object, path) { return .number(Double(colour)) }
            if let text = written(object, path) { return Double(text).map { .number($0) } ?? .string(text) }
            return .number(flow.value(name, path))
        }
    }

    /// The longest side a Windows window has (`Int16.max`).
    static let largestWindowSide = 32_767.0

    /// A control's property as a script set it, else as its markup writes it, by dotted path
    /// (`Font.ID`: Soot's info strip reads its fonts' names to swap their suffix as it moves on and
    /// off the cover; read as 0, its title lost its font). Only a nested path is read from the markup:
    /// a flat one stays the flow's, which answers it with its links. Nil where neither has it.
    private func written(_ object: HostObject, _ path: String) -> String? {
        if let set = engine.state.script[object.name].properties[path] { return set }
        let parts = path.split(separator: ".").map(String.init)
        guard parts.count > 1, let node = object.control?.markup?.node, var property = node.properties[parts[0]] else { return nil }
        for part in parts.dropFirst() {
            guard let next = property.named[part] else { return nil }
            property = next
        }
        return property.reference
    }

    /// A control's colour property as a script reads it (`Color`, `Font.Color`), ARGB: what a script
    /// set, else the skin's own, a colour or font linked to a `Schema.xml` resource by `ID` read from
    /// that resource. FLAT DARK's track-info opacity scripts read `Font.Color` and `Color` this way and
    /// set them back at the alpha their counter holds; AIMP 5.40 then draws all four lines white,
    /// the colour of their font resource (`Font 00`), behind the clear black box of theirs. Nil for
    /// any other path, or a control with no markup.
    private func colour(of object: HostObject, _ path: String) -> UInt32? {
        guard path == "Color" || path == "Font.Color", case .control(let control)? = object.element,
              let node = control.markup?.node else { return nil }
        if let set = engine.state.script[object.name].properties[path], let number = Int64(set) {
            return UInt32(truncatingIfNeeded: number)
        }
        let links = engine.state.script.resourceLinks
        if path == "Font.Color" {
            let font = node.properties["Font"]
            if let id = font?.named["ID"]?["value"], let chain = AIMPSkin.resource(id, in: skin.resources, links: links)?.chain, !chain.isEmpty {
                return AIMPSkinFont(resource: chain).color
            }
            return AIMPSkinFont(font, resources: skin.resources).color
        }
        // A spectrum's flat colour is read as its format's, as the painter draws it (`AIMPControlClass.Spectrum`).
        let isSpectrum = ["SpectrumDisplay", "VisualDisplay"].contains(node["class"])
        switch AIMPSkinColor(node.properties["Color"], delphi: isSpectrum && skin.index.dialect.delphiFlatColors) {
        case .argb(let argb)?: return argb
        case .resource(let id)?: return AIMPSkin.color(id, in: skin.resources, links: links)
        case nil: return nil
        }
    }

    /// `FindObject(name).Execute`: an event handler runs in place, on this engine (Mayak-232's left
    /// and right volume knobs run `SetSettings`, which works out the volume and balance from both);
    /// an AIMP action asks the window for it. What the skin declares under a name comes first, as on
    /// a press (`AIMPSkinControl.press`): its own handler `acPlayerPlay` is not AIMP's Play, nor is
    /// its counter, group or item of that name. Anything else has nothing to execute.
    private func execute(_ object: HostObject) throws {
        if let provider = object.provider, provider.kind == .eventHandler {
            guard let script = provider.script, let program = engine.program(script) else { return }
            _ = try engine.budget.nested { try engine.run(program, sender: object.name) }
            return
        }
        let declared = object.provider != nil || object.element != nil || skin.index.groups[object.name] != nil
        if !declared, let action = AIMPAction(object.name) { engine.ask(.action(action)) }
    }
}
