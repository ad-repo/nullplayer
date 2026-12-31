import Foundation

/// Answers what a binding reads: `source`'s `pin`, from the form (a tabbed group's page, an item's
/// visibility), the player (`AIMPSkinHostState.pin`), or `Schema.xml`'s providers, the skin's own
/// dataflow (`reference/layout.md` § *Providers*):
/// - `LogicalOperatorCommutator`: `Result` is its `Expression` over `value1…valueN`, each a link
///   (with none, `value1`);
/// - `LogicalOperatorCounter` / `ScriptableOperatorCounter`: `Position` is the skin state's, else a
///   bound `Position` link, else `PositionDefault`.
/// Anything else, and anything a script would set, reads 0. What a frame makes of a control from
/// these is `AIMPSkinDataflow+Controls.swift`.
struct AIMPSkinDataflow {
    let skin: AIMPSkin
    let host: AIMPSkinHostState
    let state: AIMPSkinState
    /// Each commutator's value, item's visibility, group's page and concatenator's text, worked out
    /// once for this state at each depth it is read from: one that reads others through shared inputs
    /// would otherwise be read again on every path to it, exponentially many in a crafted skin.
    let memo = Memo()

    final class Memo {
        struct Key: Hashable {
            let depth: Int
            let name: String
        }

        var values: [Key: Double] = [:]
        /// Each concatenator's inputs (`inputs(of:)`), by depth as its value is.
        var inputs: [Key: [Trigger]] = [:]
        var items: [Key: Double] = [:]
        var pages: [Key: Int] = [:]
        var texts: [Key: String] = [:]
        /// What scripts moved, and into what (`AIMPSkinState.Script.parents`), read for every item of a walk.
        /// A dataflow is built per state (`AIMPSkinRuntime.flow`), so this holds for that state only.
        var parents: [String: String]?

        /// What `table` holds for `name` at `depth`, else `make()`'s answer, kept there.
        func cached<Value>(_ table: ReferenceWritableKeyPath<Memo, [Key: Value]>, _ name: String, depth: Int,
                           _ make: () -> Value) -> Value {
            let key = Key(depth: depth, name: name)
            if let known = self[keyPath: table][key] { return known }
            let made = make()
            self[keyPath: table][key] = made
            return made
        }
    }

    /// How deep each read through the dataflow may go before it reads nothing: a skin's bindings
    /// can read through each other in a loop, and a crafted skin through thousands of levels.
    enum DepthLimit {
        /// Any value (`value(_:)`).
        static let value = 32
        /// A tabbed group turned by its pages' own `Visibility` gates.
        static let pageGates = 16
        /// Concatenators feeding concatenators, for their inputs and their text.
        static let concatenators = 8
        /// An animator following another's frame.
        static let animatorLeaders = 4
        /// Items and controls nested in one another, measured and tested down the tree: a script may move an
        /// item into its own child, so the walk stops here.
        static let structure = 8
    }

    /// Past this many numbers a concatenator's inputs are watched as one hash of them: a tree of
    /// concatenators sharing inputs would otherwise return lists that grow with every level.
    private static let mostInputs = 64

    /// Whether a form or item is shown: its `Visible` pin.
    func isVisible(_ name: String, depth: Int = 0) -> Bool { value(name, "Visible", depth: depth) != 0 }

    /// Whether the Mini Player holds a window of its own: one docked in the deck shows with the deck
    /// and has none (row 163): the deck swap and the context menu ask this.
    var miniPlayerIsWindowed: Bool { !isDocked(AIMPFormRole.miniPlayerForm) }

    /// Whether `form` is in its dock site now; a form no site holds never is.
    func isDocked(_ form: String) -> Bool {
        // A form with no site to dock into keeps its own window, whatever a script asked: AIMP Modern
        // v3.63 docks its library, which has none, and hid the library window's caption.
        guard let site = skin.index.siteOf[form] else { return false }
        return state.script[form].docked ?? skin.index.sites[site]?.initiallyDocked ?? false
    }

    /// The window NullPlayer keeps for form `name`, where the skin's own is the dock site's only (A4's
    /// `VisualizationForm`, its site `InitialDocked` False) and the site does not hold it now: nothing
    /// draws it then, so its key opens NullPlayer's window (`AIMPSkinRuntime.toggle`) and its `Visible`
    /// reads that window's.
    func standIn(for name: String) -> AIMPFormRole.WindowStand? {
        guard skin.companions.contains(where: { $0.name == name && !$0.ownWindow }), !isDocked(name) else { return nil }
        return AIMPFormRole(name).windowStand
    }

    /// The item `name` sits in now.
    func parent(of name: String) -> String? { state.script[name].parent ?? skin.index.parentOf[name] }

    /// The items written in `item`, less any a script moved out, plus any it moved in (`Parent :=`).
    func items(in item: AIMPSkinItem) -> [AIMPSkinItem] {
        moved(item.items, holder: item.name) { if case .item(let item) = $0 { item } else { nil } }
    }

    /// The controls an item or control holds now (`own` as written), as `items(in:)`.
    func controls(in element: AIMPSkinElement, own: [AIMPSkinControl]) -> [AIMPSkinControl] {
        moved(own, holder: element.name) { if case .control(let control) = $0 { control } else { nil } }
    }

    /// `own` less any a script moved out of `holder`, plus any it moved in, by name.
    private func moved<Element: AIMPSkinElement>(_ own: [Element], holder name: String?,
                                                 as kind: (AIMPSkinIndex.Element) -> Element?) -> [Element] {
        // Written back to the memo, so the walk reads the map once; the memo lives as long as this dataflow.
        let moved = memo.parents ?? state.script.parents
        memo.parents = moved
        guard !moved.isEmpty else { return own }
        // An unnamed holder (a form's root) keeps none it lost either, so an item moved under its own
        // descendant is not reached twice, round and round.
        let kept = own.filter { child in child.name.flatMap { moved[$0] }.map { $0 == name } ?? true }
        guard let name else { return kept }
        return kept + moved.filter { $0.value == name && skin.index.parentOf[$0.key] != name }.keys.sorted()
            .compactMap { skin.index.byName[$0].flatMap(kind) }
    }

    /// `value` as provider `name` holds it: wrapped by its `Module`, when it has one. A `Module` of 1
    /// holds it at 0, as AIMP does; `AIMPSkinIndex.counterModule`, the positions a control can show, has none then.
    func wrapped(_ value: Int, counter name: String) -> Int {
        guard let module = skin.index.providers[name]?.module, module > 0 else { return value }
        let remainder = value % module
        return remainder < 0 ? remainder + module : remainder
    }

    /// `page` of a group of `count` pages, wrapping both ways, as a click or a script turns it.
    static func wrappedPage(_ page: Int, count: Int) -> Int { ((page % count) + count) % count }

    /// The page a group shows: what a key or script turned it to, else what its `ActivePage`
    /// binding reads, else the first. A turn holds until the binding's page changes
    /// (`AIMPSkinState.handBack`).
    func activePage(_ group: String, depth: Int = 0) -> Int {
        memo.cached(\.pages, group, depth: depth) { readPage(group, depth: depth) }
    }

    private func readPage(_ group: String, depth: Int) -> Int {
        let count = skin.index.groups[group]?.count ?? 0
        guard count > 0 else { return 0 }
        let page = state.script[group].activePage ?? boundPage(group, depth: depth) ?? shownPage(group, depth: depth)
            ?? skin.index.initialPages[group] ?? 0
        return min(max(page, 0), count - 1)
    }

    /// The first of a group's pages whose own `Visibility` bindings are all on, when some are off:
    /// showing a page turns its group to it (M5's two transport rows, one shown for each value of
    /// `modernplaybtn`). A mirrored page's binding is a push, not a condition (`AIMPSkinIndex.mirrors`).
    private func shownPage(_ group: String, depth: Int) -> Int? {
        guard depth < DepthLimit.pageGates, let pages = skin.index.pageGates[group] else { return nil }
        let names = skin.index.groups[group] ?? []
        return pages.indices.first { page in
            pages[page].allSatisfy { value(of: $0, gating: names.indices.contains(page) ? names[page] : nil, depth: depth + 1) != 0 }
        }
    }

    /// An item's visibility (`value(.item)`).
    private func itemValue(_ name: String, depth: Int) -> Double {
        memo.cached(\.items, name, depth: depth) { readItemValue(name, depth: depth) }
    }

    private func readItemValue(_ name: String, depth: Int) -> Double {
        if let own = ownVisibility(name, depth: depth) { return own }
        // An item saved hidden (`InitialVisible` False) stays so whatever its bindings read, as AIMP
        // 5.40 opens Black & White, Metro Color and AIMPify: showing it (as a binding reading true
        // would suggest) drew their hidden mini player and second tab strip. One in a loop of
        // bindings shows as they leave it (Loreen's playlist panel, saved hidden, is the one AIMP
        // shows), as `isShown` draws it.
        if let open = gatesOpen(skin.index.byName[name]?.gates ?? [], of: name, depth: depth + 1) {
            if !open { return isShownPage(name, depth: depth + 1) ? 1 : 0 }
            if skin.index.loopItems.contains(name) { return isOnActivePage(name, depth: depth + 1) ? 1 : 0 }
        }
        return startValue(name, depth: depth)
    }

    /// An item's visibility before its bindings: hidden by `AutoHide`, a dock site without its
    /// form, or what a script set; nil when none of these decides.
    private func ownVisibility(_ name: String, depth: Int) -> Double? {
        if state.script[name].autoHidden { return 0 }
        // A dock site shows only while it holds its form, docked and shown, as the layout draws
        // it: Telos's `DockingState` counter watches its sites' `Visibility` to re-arrange its
        // columns when the playlist opens or closes.
        if let site = skin.index.sites[name], !(isDocked(site.form) && isVisible(site.form, depth: depth + 1)) { return 0 }
        // Ahead of what a script set: a stand-in's shown state is NullPlayer's window's, which a script's
        // `Visible` does not open or close.
        if let stand = standIn(for: name) { return stand.flag.isOpen(in: host.player) ? 1 : 0 }
        if let set = state.script[name].visible { return set ? 1 : 0 }
        return nil
    }

    /// An item's visibility as saved: shown unless `InitialVisible` False, on its group's active page.
    private func startValue(_ name: String, depth: Int) -> Double {
        (!skin.index.hiddenItems.contains(name) && isOnActivePage(name, depth: depth + 1)) ? 1 : 0
    }

    /// Whether `item` is its group's active page. Only its own group counts: Revox B-710 keeps its
    /// counter and meter modes (`TimeMode`, `Level`) as tabbed groups on a hidden page of an outer
    /// group, and their pages still read visible. Hidden-outright items are the layout's business.
    func isOnActivePage(_ item: String, depth: Int = 0) -> Bool {
        guard let tab = skin.index.tabOf[item] else { return true }
        return activePage(tab.group, depth: depth) == tab.index
    }

    /// Whether `item` is a tabbed group's page, and the one the group is on. Such a page shows with its own
    /// `Visibility` bindings off: a group always shows a page. CyberLink PowerPlayer's black and silver looks are
    /// two pages, each on by the page number of its colours, 0 as the skin opens, and
    /// AIMP 5.40 shows the one its group is on. Read off, everything drawn in either look was gone (#1299).
    func isShownPage(_ item: String?, depth: Int = 0) -> Bool {
        guard let item, skin.index.tabOf[item] != nil else { return false }
        return isOnActivePage(item, depth: depth)
    }

    /// Whether every one of `gates`, `item`'s `Visibility` bindings, reads non-zero, its mirror's
    /// link left out (`isMirror`); nil when there are none. Page gates do not go through this: their
    /// predicates (`pageIsOn`, `pagesShownByBindings`, `shownPage`) keep their own empty-gate and
    /// mirror policies, which AIMP 5.40 evidence has not settled, so they are not unified here.
    func gatesOpen(_ gates: [AIMPSkinLink], of item: String?, depth: Int = 0) -> Bool? {
        let gates = gates.filter { !isMirror($0, of: item) }
        guard !gates.isEmpty else { return nil }
        return gates.allSatisfy { value(of: $0, gating: item, depth: depth) != 0 }
    }

    /// One of `item`'s `Visibility` bindings' value. One that reads an item at or after `item` in
    /// a loop of such bindings (`AIMPSkinIndex.loopReads`) reads it as it stands before its own
    /// bindings run, as AIMP 5.40 runs them once in document order: Loreen's playlist panel, first,
    /// reads its equalizer panel as saved (hidden) and shows; the equalizer then reads the shown
    /// playlist and hides. Read round the loop instead, both came out alike.
    /// An item of the loop a key or script has set (`state.script[_].visible`) cuts it there
    /// instead: the change goes on round from it, as AIMP pushes it (Loreen's playlist key hides
    /// the playlist; the equalizer, reading it, shows; the playlist's own binding is not read).
    /// Only a loop that misses every set item is cut by document order.
    func value(of link: AIMPSkinLink, gating item: String?, depth: Int = 0) -> Double {
        guard let item, case .item(let other) = link.read, skin.index.loopReads[item]?.contains(other) == true,
              fileValue(link) == nil else { return value(of: link, depth: depth) }
        let set = (skin.index.loopPartners[item] ?? []).union([item]).filter { state.script[$0].visible != nil }
        if !set.isEmpty, !skin.index.loopReaches(other, item, avoiding: set) { return value(of: link, depth: depth) }
        return link.shaped(ownVisibility(other, depth: depth) ?? startValue(other, depth: depth))
    }

    /// Whether `gate` is `item`'s binding to its mirrored page (`AIMPSkinIndex.mirrors`): a push
    /// the pages' turning carries out, not a condition.
    func isMirror(_ gate: AIMPSkinLink, of item: String?) -> Bool {
        guard let item, let mirror = skin.index.mirrors[item] else { return false }
        return gate.source == mirror && gate.pin == "Visibility"
    }

    /// One link's value: what it reads, shaped by the link's own `Expression`. `owner` is the element the
    /// link binds, whose target pin's own value is the expression's `CurrentValue` (`currentValue`).
    func value(of link: AIMPSkinLink, owner: String? = nil, depth: Int = 0) -> Double {
        let current = owner.flatMap { currentValue(of: $0, pin: link.target) }
        return link.shaped(fileValue(link) ?? value(link.read, depth: depth), current: current)
    }

    /// The value `owner`'s `pin` holds before its link runs, as `CurrentValue` reads it: a counter's
    /// `Position` as it stands (held, else its `PositionDefault` wrapped by its `Module`, read here and
    /// not through its link, which reads this), an animator's `AnimationFrameIndex` (0 before any frame).
    /// Nil for any other pin.
    func currentValue(of owner: String, pin: String?) -> Double? {
        if let provider = skin.index.providers[owner], provider.kind.isCounter, pin?.lowercased() == "position" {
            return Double(heldOrDefaultPosition(owner, provider))
        }
        if pin?.lowercased() == "animationframeindex" { return Double(state.animation[owner].frame ?? 0) }
        return nil
    }

    /// A counter's position as it stands: the position it holds, else its `PositionDefault` wrapped by its `Module`.
    func heldOrDefaultPosition(_ name: String, _ provider: AIMPSkinIndex.Provider) -> Int {
        state.script[name].counter ?? wrapped(provider.positionDefault, counter: name)
    }

    /// A `FileInfo` link with a `TextFormat`, read as a number: the text the format gives for the
    /// playing track, as the number it spells; other text 1, none 0. FLAT DARK shows its artist and
    /// album rows only while `%IF(%Artist,1,0)` reads 1 in their visibility commutators; read as 0,
    /// they never showed. Soot shows its two-line title while the artist's text is there
    /// (`%UserTemplate2` bound to `Visibility`), as AIMP 5.40 shows "Funkorama" over "Kevin MacLeod".
    private func fileValue(_ link: AIMPSkinLink) -> Double? {
        guard link.pin?.lowercased() == "fileinfo", let format = link.textFormat, !format.isEmpty else { return nil }
        return Self.textValue(AIMPSkinTemplate.format(format, host: host).trimmingCharacters(in: .whitespaces))
    }

    /// Text read as a value: the number it spells, else 1 while there is any text and 0 for none. The one
    /// rule a text read, a concatenator and the expression literal `''` (`AIMPSkinExpression`) all share.
    static func textValue(_ text: String) -> Double { Double(text) ?? (text.isEmpty ? 0 : 1) }

    /// One input a trigger watches: a value, or a hash of text (a template's fields, a name, an
    /// expression) compared whole. A hash stays an `Int`: as a `Double`, two different ones could round
    /// to one and a change to the trigger would be missed.
    enum Trigger: Hashable, Sendable {
        case value(Double)
        case hash(Int)
    }

    /// What `link` reads, as a trigger watches it: a concatenator's inputs, and theirs (its text
    /// changes when any of them does), else its value. A `FileInfo` input's text moves while its
    /// number stays (a new title under `%T`), so every field of the playing track a template can show
    /// counts too, by their hash (not the formatted text: this is read every settle pass of every
    /// frame).
    /// Worked out once per concatenator and depth for this state, as commutators' values are: one read
    /// by many inputs is not expanded again on every path to it.
    func inputs(of link: AIMPSkinLink, depth: Int = 0) -> [Trigger] {
        // The EQ preset and the queue's name read 0 whatever they are named (`value`), so the name is what moves.
        if case .player(.equalizerPreset) = link.read { return [.value(value(of: link)), .hash(host.player.eqPreset.hashValue)] }
        if case .playlistName = link.read { return [.value(value(of: link)), .hash(host.player.playlistName.hashValue)] }
        if case .lyrics = link.read { return [.value(value(of: link)), .hash(host.player.lyricsKey)] }
        guard case .concatenator(let name) = link.read, depth < DepthLimit.concatenators else { return [.value(value(of: link))] }
        return memo.cached(\.inputs, name, depth: depth) {
            let provider = skin.index.providers[name]
            var numbers = (provider?.bindings.links ?? []).flatMap { input -> [Trigger] in
                let numbers = inputs(of: input, depth: depth + 1)
                guard input.pin == "FileInfo" else { return numbers }
                return numbers + [.hash(host.player.templateFingerprint(input.textFormat ?? "%T"))]
            }
            // Its own `Expression` too, as `concatenatorText` reads it: a script that replaces it
            // changes the text with no input moving, and one showing the playing track's fields
            // (`%TC`, `%T`) moves with them. Its inputs' fields (`%TextValue1`) are counted above.
            // Its fields as `concatenatorText` shows them, its `@Lng:N;` captions expanded: a caption
            // holding `%TC` moves with the clock.
            let expression = state.script[name].expression ?? provider?.template ?? AIMPSkinIndex.Provider.defaultTemplate
            numbers.append(.hash(expression.hashValue))
            let expanded = AIMPSkinLanguage.expanded(expression, strings: skin.strings)
            if expanded.replacingOccurrences(of: #"%(Text)?Value\d+"#, with: "", options: [.regularExpression, .caseInsensitive]).contains("%") {
                numbers.append(.hash(host.player.templateFingerprint(expanded)))
            }
            if numbers.count > Self.mostInputs {
                var hasher = Hasher()
                for number in numbers { hasher.combine(number) }
                numbers = [.hash(hasher.finalize())]
            }
            return numbers
        }
    }

    /// `source`'s `pin`, named at run time (a script's `BindingsGetDataAsInteger`, a counter's
    /// `Position`), resolved as a link's is.
    func value(_ source: String, _ pin: String, depth: Int = 0) -> Double {
        value(AIMPSkinSource(source, pin, names: skin.index.names), depth: depth)
    }

    func value(_ source: AIMPSkinSource, depth: Int = 0) -> Double {
        guard depth < DepthLimit.value else { return 0 }
        switch source {
        case .page(let group): return Double(activePage(group, depth: depth))
        case .pointerOver(let name, let otherwise):
            // Not drawn in the window's last frame, it is under no pointer the window has: Soot's
            // compact deck shows no sort key for its all-in-one playlist (`liAioPlaylist.IsActive`),
            // which it does not show. A form's root is never drawn as an item, so it has no rect: it
            // reads what the rest of the pin reads. Where the window has no pointer (the probe, a
            // measure), too.
            guard let rect = host.feedback.hoverRects[name] else {
                if skin.index.form(name) != nil { return value(otherwise, depth: depth) }
                if case .anywhere = host.feedback.pointer { return value(otherwise, depth: depth) }
                return 0
            }
            switch host.feedback.pointer {
            case .anywhere: return value(otherwise, depth: depth)
            case .outside: return 0
            case .at(let point): return rect.contains(point) ? 1 : 0
            }
        case .animatorFrame(let name, let otherwise):
            return state.animation[name].frame.map(Double.init) ?? value(otherwise, depth: depth)
        case .formActive(let form): return host.keyForm == form ? 1 : 0
        case .item(let name):
            return itemValue(name, depth: depth)
        case .value(let constant): return constant
        case .player(let pin): return host.value(pin)
        case .equalizerBand(let aimp):
            let band = host.player.eqBand(aimp: aimp, aimp5: skin.index.dialect.aimp5Equalizer)
            return band.map { host.player.eqGains[$0] * 100 } ?? 50
        // Before the list has been drawn, any rows count.
        case .docked(let form): return isDocked(form) ? 1 : 0
        case .searchBox(let list, let pin):
            switch pin {
            case .focused: return state.lists.isEditing(list) ? 1 : 0
            case .text, .cancel: return state.lists.search(list).isEmpty ? 0 : 1
            }
        case .playlistScrolls:
            let rows = host.playlistIndices(matching: state.lists.playlistSearch).count
            return rows > (host.feedback.playlistRowsShown ?? 0) ? 1 : 0
        // The library's table and grouping presets are the library browser's, which shows its own
        // totals and groups: the skin's read-outs of them read nothing.
        case .table, .text, .playlistName: return 0
        case .lyrics(let pin): return host.player.lyricsText(for: pin).isEmpty ? 0 : 1
        case .libraryScanning: return host.player.libraryScanning ? 1 : 0
        case .visualizationOn: return state.script.visualMode == .off ? 0 : 1
        // By depth as well: a value cut short near the depth limit is not one read from higher up.
        case .commutator(let name):
            return memo.cached(\.values, name, depth: depth) { commutatorValue(name, depth: depth) }
        // Text joined from its values, read as the number it spells (Antares' source digit:
        // `%IFEqual(…)` to 0 for a file, 2 for radio), else 1 while there is any and 0 for none, as a
        // file's text reads (`fileValue`): Soot shows its one-line title on `Value = ''` only while
        // its artist line is empty. A trigger watches its inputs (`inputs(of:)`).
        case .concatenator(let name):
            let text = concatenatorText(name, depth: depth + 1).trimmingCharacters(in: .whitespaces)
            return Self.textValue(text)
        // Read through its `Module`, as a position it holds is: `PositionDefault` 4 of 3 positions is 1.
        case .counter(let name):
            if let held = state.script[name].counter { return Double(held) }
            guard let provider = skin.index.providers[name] else { return 0 }
            // A scripted counter's push reading its own position takes hold once its source moves, not before: until
            // then the counter stands at its default (Flo 4K's slip rests at 0; a push of CurrentValue + 1 would read 1).
            // A plain counter's push is read through its binding, as any other value is.
            if let link = provider.bindings["Position"], !(provider.kind == .counter(scripted: true) && link.readsCurrentValue) {
                let pushed = value(of: link, owner: name, depth: depth + 1)
                return Double(wrapped(AIMPSkinFormat.integer(pushed), counter: name))
            }
            return Double(heldOrDefaultPosition(name, provider))
        }
    }

    /// A commutator's `Result`: its `Expression` over its values, or with none its first value. A
    /// multiplexer's: the value its `Switch` picks (`Value2` at 2), 0 at a `Switch` with no value.
    private func commutatorValue(_ name: String, depth: Int) -> Double {
        guard let provider = skin.index.providers[name] else { return 0 }
        let links = provider.bindings.links
        if provider.kind == .multiplexer {
            guard let selector = provider.bindings["Switch"] else { return 0 }
            let picked = "value" + String(AIMPSkinFormat.integer(value(of: selector, depth: depth + 1)))
            return links.first { $0.target?.lowercased() == picked }.map { value(of: $0, depth: depth + 1) } ?? 0
        }
        // No `Expression`: it passes its first value on (Office 2016's volume read-out; 28 corpus skins).
        guard let expression = provider.expression else {
            return links.first { $0.target?.lowercased() == "value1" }.map { value(of: $0, depth: depth + 1) } ?? 0
        }
        var variables: [String: Double] = [:]
        for link in links {
            guard let target = link.target?.lowercased() else { continue }
            variables[target] = value(of: link, depth: depth + 1)
        }
        // An input nothing is bound to reads 0: Luminescence's `Value1 = Value2 =Value3` names no
        // `Value1`, and AIMP 5.40 shows its playlist's backing by it.
        return skin.index.expression(expression)?.evaluate(variables: variables, unboundReadsZero: true) ?? 0
    }
}

