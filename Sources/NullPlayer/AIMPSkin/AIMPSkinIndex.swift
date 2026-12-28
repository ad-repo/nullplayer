import Foundation

/// What a skin's forms and `Schema.xml` declare, looked up by name, and the forms themselves read
/// into typed items and controls (`AIMPSkinItem`, `AIMPSkinControl`): worked out once as the skin
/// loads (off the main thread) and never changed, so the dataflow, scripts and renderer read it
/// many times a frame without rescanning the trees or parsing properties again.
struct AIMPSkinIndex: Sendable {
    /// Each tabbed group's tabs, in order, and each tab's group and index.
    var groups: [String: [String]] = [:]
    var tabOf: [String: (group: String, index: Int)] = [:]
    /// Each page's `DisplayName`, through the language strings: the caption of its tab in a
    /// `TabControl` bound to the group's `Pages` (Bliss_AIO's "Now Playing", "Visualizations"…).
    var pageCaptions: [String: String] = [:]
    /// The page each tabbed group starts on: its first not saved hidden, else its first. A group
    /// always shows one page; its pages' `Visible`/`InitialVisible` only say which (Unsquareable
    /// starts on its playlist view, its second page; RealPlayer 11's equalizer window holds one
    /// page saved hidden, and shows it when it opens).
    var initialPages: [String: Int] = [:]
    /// A tabbed group's `ActivePage` binding, by group (Soot's playlist and lyrics pages follow
    /// `LyricsVisibility`).
    var pageLinks: [String: AIMPSkinLink] = [:]
    /// Pages of two groups that show each other: each one's `Visibility` bound to the other's.
    /// AIMP pushes such a binding as the page changes, so turning one group turns the other; read as
    /// gates, the pair would only ever wait on each other (Bento's side panel `EkoGroup` and the
    /// playlist's `GroupL`, `Eko1`…`Eko7` with `ArtList`…`ArtList7`).
    var mirrors: [String: String] = [:]
    /// Each page's own `Visibility` bindings less its mirror's, by group, for the groups where any
    /// page has one (`AIMPSkinDataflow.shownPage`): read at load, not each frame.
    var pageGates: [String: [[AIMPSkinLink]]] = [:]
    /// Items whose `Visibility` bindings read each other round a loop (Loreen's playlist and
    /// equalizer panels, each shown while the other is hidden), and, by reader, the loop's items it
    /// reads that come at or after it in the document. AIMP 5.40 runs such bindings once, in
    /// document order: each reads those as they stand before their own bindings run (as set, else
    /// as saved), and the earlier ones as their bindings left them (`AIMPSkinDataflow.gatesOpen`).
    var loopReads: [String: Set<String>] = [:]
    var loopItems: Set<String> = []
    /// By loop item, the others in loops with it: showing or hiding one by a key or script pushes
    /// on through their bindings, as AIMP's does (`AIMPSkinState.Held.visible`).
    var loopPartners: [String: Set<String>] = [:]
    /// The loops' items each one's `Visibility` bindings read directly.
    var loopGraph: [String: Set<String>] = [:]
    /// The companions' names.
    var companions: Set<String> { names.companions }
    /// The companion windows a counter shows and hides as it turns, by counter: `Schema.xml`'s entry
    /// for the form binds its `Visibility` to the counter's `Position` (TASCAM CD-RW750's EQUALIZER
    /// and PLST keys step `EQ_Counter` and `PL_Counter`). AIMP applies it as the counter moves, not
    /// at load: the form opens as its `InitialVisible` says (the playlist shown, its counter at 0).
    var windowCounters: [String: [WindowSwitch]] = [:]

    struct WindowSwitch: Sendable {
        let form: String
        let link: AIMPSkinLink
    }
    /// The forms the skin declares that NullPlayer does not open, and what they hold, by name.
    var elsewhere: Set<String> = []
    /// Items the form starts with hidden (`InitialVisible` False: Cassette-3D's VU meters), less
    /// tab pages and `AutoHide` items (`AIMPSkinAlignment.startsShown`).
    var hiddenItems: Set<String> = []
    /// Items a fixed form gives up its room for while hidden: an AIMP 3.0 deck's playlist dock
    /// site, which its playlist key hides (Crysis 2 Nanosuite: 415x558, 415x288 without it).
    var collapsibleItems: Set<String> = []
    /// `Schema.xml`'s providers, the skin's own dataflow, by name.
    var providers: [String: Provider] = [:]
    /// `Animator` controls in form order, and by name (one animator follows another's frame).
    var animatorList: [AIMPSkinControl] = []
    var animators: [String: AIMPSkinControl] = [:]
    /// `LogicalOperatorTimer` and `ScriptableVisualizationHandler` providers, by name order.
    var timers: [(name: String, provider: Provider)] = []
    /// Every provider by name order, read by each settle pass (`providers` sorted once, as the index is made).
    var providersInOrder: [(name: String, provider: Provider)] = []
    var visualizationHandlers: [(name: String, provider: Provider)] = []
    /// Skin counters some control sets through an `Action` binding (selectors and keys).
    var selectorCounters: Set<String> = []
    /// Counters a key only fires (its `Action` or `ActionOnHold` bound to their `Position`, no
    /// `Expression`) and nothing reads: commands, run on the press alone (Sony Media Tower Reborn's
    /// `S0` and `S1` set its source to the player or the tape; `bREW` shows it rewinding).
    var commandCounters: Set<String> = []
    /// The main form's `OnLoaded` handler, run once the forms' own scripts have (Nakamichi BX's).
    var onLoaded: String?
    /// The menus the skin builds itself (`CustomContextMenu` providers), by name, read once the rest
    /// of the index is (`AIMPSkinCustomMenu`); their names are known before any key that opens one.
    var menuNames: Set<String> = []
    var customMenus: [String: AIMPSkinCustomMenu] = [:]
    /// What links are read against: the expressions, and the groups, items and providers the
    /// skin names. Read before anything else, so every link resolves as it is read (`AIMPSkinSource`).
    var names = Names()

    struct Names: Sendable {
        /// Every `Expression` the forms and `Schema.xml` hold (on links and as provider properties),
        /// compiled; one that does not parse is absent, and in `rejectedExpressions`.
        private(set) var expressions: [String: AIMPSkinExpression] = [:]
        /// The skin's own expressions that do not parse: known failures, not parsed again each time
        /// a control reads one (a commutator's `value1 +`, every frame).
        private(set) var rejectedExpressions: Set<String> = []

        /// Compiles one of the skin's expressions, once.
        mutating func compile(_ text: String) {
            guard expressions[text] == nil, !rejectedExpressions.contains(text) else { return }
            if let compiled = AIMPSkinExpression(text) { expressions[text] = compiled } else { rejectedExpressions.insert(text) }
        }

        /// `text` compiled: the skin's own as it loaded (nil for one that did not), anything else
        /// (a wheel's step, a script's) now.
        func expression(_ text: String) -> AIMPSkinExpression? {
            if let compiled = expressions[text] { return compiled }
            return rejectedExpressions.contains(text) ? nil : AIMPSkinExpression(text)
        }
        var groups: Set<String> = []
        /// Each `SearchEdit` control's name, by the list its `QuickSearch` is bound to.
        var searchBoxes: [String: AIMPSkinList] = [:]
        /// Every form's items, and the companions: a companion's switches read and set the main
        /// form's, and the reverse.
        var items: Set<String> = []
        /// The companion forms' names (the main form is `AIMPFormRole.mainForm`): their `Active` is
        /// whether their window is the key one (`AIMPSkinSource.formActive`).
        var companions: Set<String> = []
        var providers: [String: AIMPProviderClass] = [:]
    }
    /// `Schema.xml`'s `<variables>`: names every script of the skin reads and writes (the GX-77
    /// 4K's reel diameters `D0`, `Dm`; Soot's `g_…` state and `gc_…` constants), by lowercased
    /// name, with the value they start at.
    var variables: [String: Variable] = [:]
    /// What the windows need of the forms before they draw, worked out here, off the main thread:
    /// each sizable form's sizing by name ("" the main form), the items and controls bindings read
    /// `IsActive` of (the window redraws as the pointer crosses them).
    var sizing: [String: Sizing] = [:]
    /// The size each form's window opens at before any is saved (`InitialSize`), by name as `sizing`,
    /// whether or not the user sizes it.
    var initialSizes: [String: CGSize] = [:]
    /// The main form's sizing (its key in `sizing` is "").
    var mainFormSizing: Sizing? { sizing[""] }
    var hoverSources: Set<String> = []
    /// The event handler each item runs as its laid-out size changes (`OnResize`), by item: Soot's
    /// tree pane works out the room for its large cover from its height (`OnResizeAIOTreePane`).
    var resizeHandlers: [String: String] = [:]

    /// How the user sizes a form: how near its right and bottom edges a drag does
    /// (`SizingHitTestAreaWidth`), the largest the skin lets it grow (its root item's `SizeMaximal`; a side 0, or none given, four
    /// times the natural one), and the sides its root item locks (`AllowResizeByWidth`/`Height` False).
    struct Sizing: Sendable, Equatable {
        let edge: CGFloat
        var maximum: CGSize?
        var locksWidth = false
        var locksHeight = false
        /// Whether the tab shown decides it: some of the form's pages lock both sides and some neither
        /// (ZiX v3.6's equalizer window sizes on its Visualization page only).
        var pagesLock = false
    }

    /// `Schema.xml`'s resources by `ID`, and the `.lng` strings, which controls' fonts and texts
    /// are read through.
    var resources: [String: AIMPSkinResource] = [:]
    /// What the skin's file format decides (`AIMPSkinDialect`).
    var dialect = AIMPSkinDialect.modern
    var strings: [String: String] = [:]

    /// The main form's dock sites by name, and each docked form's site (`AIMPSkinDockSites`), and
    /// the item each site holds its form in while it is docked.
    var sites: [String: AIMPSkinDockSites.Site] = [:]
    var siteOf: [String: String] = [:]
    var holders: [String: AIMPSkinItem] = [:]

    /// Whether `form` starts docked in a site of the main form: part of the deck, shown or hidden as
    /// AIMP starts it (its `InitialVisible`), whatever NullPlayer's windows were before the skin.
    func startsDocked(_ form: String) -> Bool { siteOf[form].flatMap { sites[$0]?.initiallyDocked } ?? false }
    /// Every named item and control, and the item it sits in: a script may move one into another
    /// (`FindObject('liMlTable').Parent := FindObject('liAioTableHost')`: Soot's all-in-one mode).
    var byName: [String: Element] = [:]
    var parentOf: [String: String] = [:]
    /// Every control in the forms, named or not, in document order.
    private(set) var controls: [AIMPSkinControl] = []
    /// The main form (nil) and each companion's, read.
    private var forms: [String: AIMPSkinItem] = [:]
    /// The items of the forms the user cannot size (none in `sizing`), as written and as the item a
    /// dock site holds such a form in (`holders`): AIMP lays such a form out at what its pictures
    /// give it (`AIMPSkinLayout.layout`'s clients).
    private(set) var fixedItems: Set<ObjectIdentifier> = []
    /// Whether any form draws the playing track's waveform: a `WaveformDisplay`-style track
    /// waveform, or a control bound to the track's `Waveform` (DEFIX Hi-End's seek slider). A skin
    /// that draws none never asks NullPlayer to work one out, which for a Plex stream means
    /// downloading the whole track.
    var drawsTrackWaveform: Bool {
        // Controls nest in controls (DEFIX Hi-End's seek slider sits in a panel).
        func drawsTrack(_ control: AIMPSkinControl) -> Bool {
            if case .waveform = control.kind { return true }
            return control.bindings["Waveform"]?.source == "prvPlayingFileInfo" || control.controls.contains(where: drawsTrack)
        }
        func draws(_ item: AIMPSkinItem) -> Bool {
            item.controls.contains(where: drawsTrack) || item.items.contains(where: draws)
        }
        return forms.values.contains(where: draws)
    }
    /// Whether a display or provider reads the playing track's lyrics (`AIMPSkinSource.lyrics`). A skin
    /// that reads none never has them looked up, which for a server track is a request.
    var showsLiveLyrics: Bool {
        func reads(_ bindings: AIMPSkinBindings) -> Bool {
            bindings.links.contains { if case .lyrics = $0.read { true } else { false } }
        }
        // An item's own bindings count too: a layout item's `Visibility` can read the lyrics with no control behind it.
        func readsItem(_ item: AIMPSkinItem) -> Bool {
            reads(item.bindings) || item.items.contains(where: readsItem)
        }
        return controls.contains { reads($0.bindings) } || providers.values.contains { reads($0.bindings) }
            || forms.values.contains(where: readsItem)
    }
    /// Whether a control draws the playlists as tabs.
    var drawsPlaylistTabs: Bool { controls.contains { $0.kind.drawsPlaylistTabs } }
    /// Whether one does, or a click on one or an item of the skin's own menus lists them (`AIMPSkinPopup.listsPlaylists`).
    /// A skin without any never has the library source's looked up, which for a server is a request.
    var needsSourcePlaylists: Bool {
        func lists(_ kind: AIMPSkinTarget.Kind?) -> Bool { kind == .menu(.playlistList) || kind == .menu(.playlistTabs) }
        func lists(_ item: AIMPSkinCustomMenu.Item) -> Bool { lists(item.press) || item.items.contains(where: lists) }
        return drawsPlaylistTabs || controls.contains { lists($0.input.press) || lists($0.input.rightClick) }
            || customMenus.values.contains { $0.items.contains(where: lists) }
    }
    /// Controls a script restyled, read again once per set of properties (`control(_:restyledBy:)`):
    /// a theme a script picked stays picked frame after frame (Unsquareable's light theme), and is
    /// read once, not every frame.
    private let restyled = AIMPSkinCache<Restyle, AIMPSkinControl>(limit: 1024)

    struct Variable: Sendable, Equatable {
        let value: String
        /// `String` (else a number; `Bool` reads `True` as 1).
        let isText: Bool
    }

    /// An item or a control, found by name.
    enum Element: Sendable {
        case item(AIMPSkinItem)
        case control(AIMPSkinControl)

        /// The item or control, as what the two share (its name, `class`, `Tag`, written
        /// margins and `Visibility` bindings).
        var element: any AIMPSkinElement {
            switch self {
            case .item(let item): return item
            case .control(let control): return control
            }
        }

        /// The `OnResize` handler of an item; a control has none.
        var resizeHandler: String? {
            if case .item(let item) = self { return item.resizeHandler }
            return nil
        }

        var name: String? { element.name }
        var className: String? { element.className }
        var tag: String? { element.tag }
        var writtenMargins: [Double] { element.writtenMargins }
        var gates: [AIMPSkinLink] { element.gates }
    }

    /// Whether the page tabbed group `group` shows follows an item `AutoHide` shows only in a large enough window
    /// (`AutoHideParentSizeThreshold`), directly or through providers: Soot's `MainTabbed` reads `AIOMode`, which
    /// reads `AioTrigger`, shown from 550 px.
    func pageFollowsWindowSize(_ group: String) -> Bool {
        var next = [pageLinks[group]?.source].compactMap { $0 }, seen: Set<String> = []
        while let name = next.popLast() {
            guard seen.insert(name).inserted else { continue }
            // A client its own `Visibility` binding decides is not hidden by its threshold (`decidesOwnVisibility`).
            if case .item(let item)? = byName[name], item.layout.autoHide, item.layout.autoHideThreshold != nil,
               !(item.layout.room == .shares && !item.gates.isEmpty) { return true }
            next += providers[name]?.bindings.links.compactMap(\.source) ?? []
        }
        return false
    }

    /// A `Schema.xml` provider, read once: its class, bindings and the settings the dataflow and
    /// scripts read.
    struct Provider: Sendable {
        let kind: AIMPProviderClass
        let bindings: AIMPSkinBindings
        /// The script a scriptable one runs, by name.
        let script: String?
        /// A commutator's `Expression` over `value1…valueN`.
        let expression: String?
        /// A concatenator's `Expression`, its text's template, read as a reference (a resource's
        /// `link`, or the value) as other templates are.
        let template: String?
        /// A timer's `Interval`, ms.
        let interval: Double?
        /// A counter's `Module` (its positions) and `PositionDefault`.
        let module: Int?
        let positionDefault: Int

        /// A concatenator's template when it gives none: its first input's text.
        static let defaultTemplate = "%TextValue1"
        /// A timer's `Interval` when it gives none, ms.
        static let defaultInterval: Double = 1_000
    }


    /// An index a reader builds itself: the names links resolve against, dock sites, sizing,
    /// resources and strings, and the items that start hidden (`hiddenItems`, with the companions
    /// that do); the forms follow, read against it (`hold`).
    init(names: Names, companions: [AIMPSkin.Companion] = [], sites: [String: AIMPSkinDockSites.Site] = [:],
         sizing: [String: Sizing] = [:], resources: [String: AIMPSkinResource] = [:], strings: [String: String] = [:],
         dialect: AIMPSkinDialect = .modern, hidden: Set<String> = []) {
        self.names = names
        self.resources = resources
        self.dialect = dialect
        self.strings = strings
        self.sites = sites
        self.sizing = sizing
        siteOf = Dictionary(sites.map { ($0.value.form, $0.key) }, uniquingKeysWith: { first, _ in first })
        hiddenItems = hidden
        for companion in companions {
            self.names.items.insert(companion.name)
            self.names.companions.insert(companion.name)
            if !companion.initiallyVisible { hiddenItems.insert(companion.name) }
        }
    }

    /// The forms, read against this index: the main form, the companions' by name, and the item
    /// each dock site holds its form in while docked. Every item and control is then found by name,
    /// and the pages' gates are gathered. `movable`: unopened forms whose items a script may move into
    /// a shown one (Soot's library tree and table, `Parent :=`), found by name after the shown forms'
    /// and laid out only where moved.
    mutating func hold(main: AIMPSkinItem, companions: [(name: String, form: AIMPSkinItem)], holders: [String: AIMPSkinItem],
                       movable: [AIMPSkinItem] = []) {
        forms[""] = main
        for (name, form) in companions where forms[name] == nil { forms[name] = form }
        self.holders = holders
        // In document order, as the skin wrote them: the first of a name is the one found.
        var order: [String: Int] = [:]
        // `form`: the form whose items are walked, nil for a movable one (no form shows it until a script
        // moves its items in, so its sliders are no equalizer's). `path`: the named items around the
        // element, items and controls alike, outermost first.
        func walk(_ element: Element, in parent: String?, form: String?, path: [String]) {
            let name = element.name.flatMap { $0.isEmpty ? nil : $0 }
            if let name, byName[name] == nil {
                byName[name] = element
                order[name] = order.count
                // The winner's handler, and none from a later namesake (`resizeHandlers`).
                resizeHandlers[name] = element.resizeHandler
                if let parent { parentOf[name] = parent }
            }
            if case .control(let control) = element {
                controls.append(control)
                if control.animator != nil { animatorList.append(control) }
                if case .equalizerBand(let aimp)? = control.input.moves {
                    controlledBands.insert(aimp)
                    if let form, equalizerPaths[form]?.contains(path) != true { equalizerPaths[form, default: []].append(path) }
                }
            }
            held(element, in: name ?? parent, form: form, path: name.map { path + [$0] } ?? path)
        }
        func held(_ element: Element, in holder: String?, form: String?, path: [String]) {
            switch element {
            case .item(let item):
                let items = item.items.map(Element.item), controls = item.controls.map(Element.control)
                for each in item.itemsFirst ? items + controls : controls + items {
                    walk(each, in: holder, form: form, path: path)
                }
            case .control(let control):
                for each in control.controls { walk(.control(each), in: holder, form: form, path: path) }
            }
        }
        for name in [""] + companions.map(\.name) {
            if let root = forms[name] { held(.item(root), in: nil, form: name, path: []) }
        }
        for root in movable { held(.item(root), in: nil, form: nil, path: []) }
        var fixed: [AIMPSkinItem] = forms.filter { sizing[$0.key] == nil }.map(\.value)
            + holders.compactMap { site, holder in sites[site].flatMap { sizing[$0.form] == nil ? holder : nil } }
        while let item = fixed.popLast() {
            fixedItems.insert(ObjectIdentifier(item))
            fixed += item.items
        }
        animators = Dictionary(animatorList.compactMap { control in control.name.map { ($0, control) } },
                               uniquingKeysWith: { first, _ in first })
        findLoops(order: order)
        for (group, pages) in groups {
            let gates = pages.map { page in
                (byName[page]?.gates ?? []).filter { !($0.source == mirrors[page] && $0.pin == "Visibility") }
            }
            if gates.contains(where: { !$0.isEmpty }) { pageGates[group] = gates }
        }
        foldedNames = Dictionary((Array(providers.keys) + Array(byName.keys)).map { ($0.lowercased(), $0) },
                                 uniquingKeysWith: { first, _ in first })
    }

    /// The AIMP equalizer bands a control moves itself (a slider bound to `prvEqualizer.Band<n>`).
    private(set) var controlledBands: Set<Int> = []
    /// Where each form (the main one's name empty) holds band sliders: the named items around them,
    /// outermost first, once per place (`AIMPSkinEqualizerPlace`).
    private(set) var equalizerPaths: [String: [[String]]] = [:]

    /// Whether a script's write to AIMP band `aimp` lands on NullPlayer band `band` only as a band a
    /// control holds: the in-between band the script works out is that control's, not a new value.
    func isBandHeldByControl(_ band: Int, writtenAs aimp: Int, player: AIMPSkinPlayerSnapshot) -> Bool {
        !controlledBands.contains(aimp)
            && controlledBands.contains { player.eqBand(aimp: $0, aimp5: dialect.aimp5Equalizer) == band }
    }

    /// Every provider's and named element's name by its lowercase, for `objectName`.
    private(set) var foldedNames: [String: String] = [:]

    /// The name the skin declares for `name`, found without regard to case where no name matches it
    /// exactly, as AIMP 5.40's `FindObject` finds it: Himera 1.1's middle tone slider reads `'L_Low'`
    /// for its `L_low` counter. Anything the skin does not declare stays as given.
    func objectName(_ name: String) -> String {
        (byName[name] != nil || providers[name] != nil) ? name : (foldedNames[name.lowercased()] ?? name)
    }

    /// `loopReads` and `loopItems`: the items each one's `Visibility` bindings read directly (a
    /// mirrored page's binding to its mirror left out, as `AIMPSkinDataflow.gatesOpen` leaves it),
    /// and which of those reads close a loop back to the reader.
    private mutating func findLoops(order: [String: Int]) {
        var reads: [String: Set<String>] = [:]
        for (name, element) in byName {
            for gate in element.gates where !(gate.source == mirrors[name] && gate.pin == "Visibility") {
                if case .item(let other) = gate.read, byName[other] != nil { reads[name, default: []].insert(other) }
            }
        }
        guard !reads.isEmpty else { return }
        func reaches(_ from: String, _ target: String) -> Bool {
            var seen: Set<String> = [], queue = [from]
            while let next = queue.popLast() {
                if next == target { return true }
                guard seen.insert(next).inserted else { continue }
                queue += reads[next] ?? []
            }
            return false
        }
        for (reader, sources) in reads {
            guard let at = order[reader] else { continue }
            for source in sources where reaches(source, reader) {
                loopItems.insert(reader)
                if (order[source] ?? -1) >= at { loopReads[reader, default: []].insert(source) }
            }
        }
        for item in loopItems { loopGraph[item] = (reads[item] ?? []).intersection(loopItems) }
        // The rest of each one's loops: every other it reaches that reaches it back.
        for item in loopItems {
            loopPartners[item] = Set(loopItems.filter { $0 != item && reaches(item, $0) && reaches($0, item) })
        }
    }

    /// Whether `from` reads its way round to `target` through loop items other than `cut`.
    func loopReaches(_ from: String, _ target: String, avoiding cut: Set<String>) -> Bool {
        var seen: Set<String> = [], queue = [from]
        while let next = queue.popLast() {
            if next == target { return true }
            guard !cut.contains(next), seen.insert(next).inserted else { continue }
            queue += loopGraph[next] ?? []
        }
        return false
    }

    /// The form called `name`, read; the main form for nil.
    func form(_ name: String?) -> AIMPSkinItem? { forms[name ?? ""] }

    /// Whether the skin declares `name` under its own name: a provider, a group or an item. The one
    /// test a press, a right-click and a script's press all ask, so AIMP's name for it is the player's
    /// only where the skin declares nothing of that name. Controls are not among them: they compile
    /// before `byName` is filled, so a restyle reads a control's name as the load did.
    func isDeclared(_ name: String) -> Bool {
        providers[name] != nil || groups[name] != nil || names.items.contains(name)
    }

    /// `text` compiled: the skin's own as it loaded, anything else (a wheel's step) now.
    func expression(_ text: String) -> AIMPSkinExpression? { names.expression(text) }

    /// A counter provider's `Module` (its positions), nil for anything else.
    func counterModule(_ name: String) -> Int? {
        guard let provider = providers[name], provider.kind.isCounter else { return nil }
        return provider.module.flatMap { $0 > 1 ? $0 : nil }
    }

    /// A control as a script restyled it (`AIMPSkinState.Object.properties`), read again; as it loaded
    /// when none did.
    func control(_ control: AIMPSkinControl, restyledBy script: AIMPSkinState.Script) -> AIMPSkinControl {
        guard control.markup != nil, let key = control.styleKey, case let set = script[key].properties, !set.isEmpty else { return control }
        return restyled.value(Restyle(control: control.id, set: set)) { control.restyled(set, index: self) }
    }

    /// A control and the properties a script set on it.
    private struct Restyle: Hashable, Sendable {
        let control: AIMPSkinControl.ID
        let set: [String: String]
    }
}
