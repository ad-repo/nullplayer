import CoreGraphics
import Foundation

// A skin's XML forms and `Schema.xml`, read into the index (`AIMPSkinIndex`): the tables links and
// scripts read, then the forms themselves.

extension AIMPSkinIndex {
    /// Each `SearchEdit` bound to a list's `QuickSearch`, by the box's name. A name two forms both
    /// declare keeps the first declaration, bound or not, as the index's other name tables do
    /// (`tabOf`, `groups`): a later namesake never stands in for an unbound first one. The box's
    /// links are its own `Bindings`, as `AIMPSkinBindings` reads them.
    static func searchBoxes(in nodes: [AIMPNode]) -> [String: AIMPSkinList] {
        var declared = Set<String>()
        var boxes: [String: AIMPSkinList] = [:]
        for node in nodes where node["class"] == "SearchEdit" {
            guard let name = node["name"], declared.insert(name).inserted else { continue }
            if let source = node.properties["Bindings"]?.children("link").first(where: { $0["SourcePin"] == "QuickSearch" })?["Source"],
               let list = AIMPSkinList(rawValue: source) {
                boxes[name] = list
            }
        }
        return boxes
    }

    /// `unopened`: the forms the skin declares that NullPlayer opens no window for, by name, with
    /// their document where the skin has one. Their items are known, though never laid out: what
    /// they hold still reads as AIMP keeps it (AIMP Modern v3.63's visualizer modes are the pages of
    /// a tabbed group in its hidden `QFI` form, the first shown).
    init(main: AIMPNode, companions: [AIMPSkin.Companion], forms: [String: AIMPNode] = [:], schema: AIMPNode?, sites: [String: AIMPSkinDockSites.Marked] = [:],
         resources: [String: AIMPSkinResource] = [:], strings: [String: String] = [:],
         unopened: [(name: String, form: AIMPNode?)] = [],
         dialect: AIMPSkinDialect = .modern) {
        self.init(names: Names(), companions: companions, sites: sites.mapValues(\.site),
                  sizing: Self.sizing(main: main, companions: companions, forms: forms, schema: schema),
                  resources: resources, strings: strings, dialect: dialect)
        initialSizes = Self.initialSizes(schema)
        let nodes = ([main] + companions.compactMap { forms[$0.name] }).flatMap { $0.descendants() }
        let schemaNodes = schema?.descendants() ?? []
        let movableForms = unopened.compactMap(\.form).filter { AIMPSkinLoader.role(of: $0) == .library }
        // Providers ask too (M5's delayer swaps its wave bar's times for its hover page while the
        // pointer is over `LayoutSplitView3`): read only from the forms, it read as always under it.
        hoverSources = Set((nodes + schemaNodes).filter { $0.tag == "link" && $0["SourcePin"] == "IsActive" }
            .compactMap { $0["Source"] })
        // A `SearchEdit` bound to a list's `QuickSearch`: its `Focused` and `Text` pins are the box's state.
        names.searchBoxes = Self.searchBoxes(in: nodes)
        for node in nodes + schemaNodes {
            let text = node.tag == "property" && node["name"] == "Expression" ? node["value"] : node["Expression"]
            if let text { names.compile(text) }
        }
        onLoaded = schemaNodes.first { $0.tag == "form" && $0["name"] == AIMPFormRole.mainForm }?.properties["OnLoaded"]?["value"]
        let providerNodes = schema?.child("providers")?.children("provider") ?? []
        for node in providerNodes {
            if let name = node["name"], names.providers[name] == nil { names.providers[name] = AIMPProviderClass(node["class"]) }
        }
        readGroups(nodes: nodes, unopened: unopened, strings: strings)
        names.groups = Set(groups.keys)
        // The first group of a name owns its `ActivePage` link, as `groups` reads them: a shown
        // form's before a later namesake, and an unopened form's only when no shown group came first.
        var shownGroups = Set<String>()
        for node in nodes where node.tag == "item" {
            guard let name = node["name"], AIMPSkinItem.Layout(node, parentIsRow: true).isTabbedGroup, shownGroups.insert(name).inserted else { continue }
            pageLinks[name] = Self.pageLink(node, names: names)
        }
        for node in unopened.compactMap(\.form).flatMap({ $0.descendants() }) where node.tag == "item" {
            guard let name = node["name"], AIMPSkinItem.Layout(node, parentIsRow: true).isTabbedGroup, shownGroups.insert(name).inserted else { continue }
            pageLinks[name] = Self.pageLink(node, names: names)
        }
        for node in providerNodes {
            guard let name = node["name"], providers[name] == nil else { continue }
            providers[name] = Provider(Self.fedByPlayback(node, name: name), names: names)
        }
        let sorted = providers.sorted { $0.key < $1.key }
        providersInOrder = sorted.map { ($0.key, $0.value) }
        timers = sorted.filter { $0.value.kind == .timer }.map { ($0.key, $0.value) }
        visualizationHandlers = sorted.filter { $0.value.kind == .visualizationHandler }.map { ($0.key, $0.value) }
        for variable in schema?.child("variables")?.children("variable") ?? [] {
            guard let name = variable["name"]?.lowercased() else { continue }
            variables[name] = Variable(value: variable["value"] ?? "", isText: variable["valueType"] == "String")
        }
        readCounters(nodes: nodes, schemaNodes: schemaNodes)
        let menuNodes = providerNodes.filter { $0["class"] == "CustomContextMenu" && $0["name"] != nil }
        menuNames = Set(menuNodes.compactMap { $0["name"] })
        for entry in schema?.child("forms")?.children("form") ?? [] {
            guard let form = entry["name"], self.companions.contains(form) else { continue }
            for link in entry.properties["Bindings"]?.children("link") ?? []
            where link["TargetPin"] == "Visibility" && link["SourcePin"] == "Position" {
                guard let source = link["Source"], counterModule(source) != nil else { continue }
                windowCounters[source, default: []].append(WindowSwitch(form: form, link: AIMPSkinLink(link, names: names)))
            }
        }

        // The forms, read with the tables above, every control numbered.
        let tables = self
        var controls = 0
        func compile(_ node: AIMPNode) -> AIMPSkinControl {
            let id = AIMPSkinControl.ID(value: controls)
            controls += 1
            let held = (node.child("controls")?.children("control") ?? []).map(compile)
            return AIMPSkinControl(node, id: id, index: tables, controls: held)
        }
        func read(_ form: AIMPNode) -> AIMPSkinItem {
            AIMPSkinItem(form, parentIsRow: true, compile: compile, names: names)
        }
        let mainForm = read(main)
        var named = Set<String>()
        let companionForms = companions.filter { named.insert($0.name).inserted }.compactMap { companion in
            forms[companion.name].map { (name: companion.name, form: read($0)) }
        }
        // An unopened library form's items are read too (`movableForms`): a script may move its lists into the deck
        // (Soot's all-in-one mode puts `liMlTreeView` and `liMlTable` in `liAioTreeViewHost` and
        // `liAioTableHost`, as AIMP 5.40 shows them). Only a library form: an unopened equalizer's
        // sliders would claim the bands they bind.
        hold(main: mainForm, companions: companionForms, holders: sites.mapValues { read($0.holder) }, movable: movableForms.map(read))
        for node in menuNodes {
            if let name = node["name"] { customMenus[name] = AIMPSkinCustomMenu(node, index: self) }
        }
        // What the forms NullPlayer does not open hold (M5's tray mini player, its lyrics window): a
        // key wired into one of them asks for what NullPlayer does not have. Not a tabbed group whose
        // pages the shown windows read: turning it changes what they show (AIMP Modern's visualizer
        // modes, kept in its hidden `QFI` form).
        for (name, form) in unopened {
            elsewhere.insert(name)
            elsewhere.formUnion(form?.descendants().compactMap { $0["name"] } ?? [])
        }
        let shownSources = Set(nodes.filter { $0.tag == "link" }.compactMap { $0["Source"] })
        for (group, pages) in groups where elsewhere.contains(group) && pages.contains(where: shownSources.contains) {
            elsewhere.subtract([group] + pages)
        }
        // A name a shown form holds is the shown one, as lookups find it.
        elsewhere.subtract(nodes.compactMap { $0["name"] })
    }

    /// The tabbed groups the shown forms and the unopened ones declare, their pages, and the pages each
    /// shows as another group's mirror (`groups`, `tabOf`, `pageCaptions`, `initialPages`, `mirrors`).
    private mutating func readGroups(nodes: [AIMPNode], unopened: [(name: String, form: AIMPNode?)], strings: [String: String]) {
        for node in nodes + unopened.compactMap(\.form).flatMap({ $0.descendants() }) where node.tag == "item" {
            guard let name = node["name"] else { continue }
            let layout = AIMPSkinItem.Layout(node, parentIsRow: true)
            // Its saved visibility is the first item's of the name, the one lookups find: an unopened
            // form's hidden namesake does not hide the main form's.
            if names.items.insert(name).inserted, !layout.savedShown { hiddenItems.insert(name) }
            // The forms shown first: a name an unopened form repeats is theirs.
            guard layout.isTabbedGroup, groups[name] == nil else { continue }
            // Only named pages are tabs: an unnamed one counts in neither `tabOf` nor the first shown.
            let pages = (node.child("items")?.children("item") ?? []).filter { $0["name"] != nil }
            let tabs = pages.compactMap { $0["name"] }
            groups[name] = tabs
            for (i, tab) in tabs.enumerated() where tabOf[tab] == nil { tabOf[tab] = (name, i) }
            for page in pages {
                guard let tab = page["name"], tabOf[tab]?.group == name, pageCaptions[tab] == nil, let caption = page.properties["DisplayName"]?["value"] else { continue }
                pageCaptions[tab] = AIMPSkinLanguage.expanded(caption, strings: strings)
            }
            initialPages[name] = pages.firstIndex { AIMPSkinItem.Layout($0, parentIsRow: true).savedShown } ?? 0
        }
        // A page shows while it is its group's active one, whatever it was saved as.
        hiddenItems.subtract(tabOf.keys)
        var shownWith: [String: Set<String>] = [:]
        for node in nodes where node.tag == "item" {
            guard let name = node["name"], let tab = tabOf[name] else { continue }
            for link in node.properties["Bindings"]?.children("link") ?? []
            where link["TargetPin"] == "Visibility" && link["SourcePin"] == "Visibility" {
                if let source = link["Source"], let other = tabOf[source], other.group != tab.group {
                    shownWith[name, default: []].insert(source)
                }
            }
        }
        for (page, sources) in shownWith {
            for source in sources where shownWith[source]?.contains(page) == true { mirrors[page] = source }
        }
    }

    /// The counters the forms' links drive (`selectorCounters`), and the commands that fire without a
    /// reader (`commandCounters`): the links are read over the tables `readGroups` and the page links filled.
    private mutating func readCounters(nodes: [AIMPNode], schemaNodes: [AIMPNode]) {
        for node in nodes where node.tag == "control" {
            for link in node.properties["Bindings"]?.children("link") ?? []
            where link["TargetPin"] == "Action" && link["SourcePin"] == "Position" {
                if let source = link["Source"], counterModule(source) != nil { selectorCounters.insert(source) }
            }
        }
        var fired = Set<String>(), readers = Set<String>()
        for node in nodes + schemaNodes where node.tag == "link" {
            guard let source = node["Source"] else { continue }
            let fires = node["TargetPin"] == "Action" || node["TargetPin"] == "ActionOnHold"
            if node["SourcePin"] == "Position", fires, node["Expression"] == nil { fired.insert(source) } else { readers.insert(source) }
        }
        // A tabbed group's `ActivePage` reads its counter, an unopened form's group as well.
        readers.formUnion(pageLinks.values.compactMap(\.source))
        commandCounters = fired.subtracting(readers)
    }

    /// A tabbed group's `ActivePage` link.
    private static func pageLink(_ node: AIMPNode, names: Names) -> AIMPSkinLink? {
        node.properties["Bindings"]?.children("link").first { $0["TargetPin"] == "ActivePage" }
            .map { AIMPSkinLink($0, names: names) }
    }

    /// Vega MP-120's tape counter, `CounterPosition`, is a counter bound to nothing that its script
    /// (`AnimatorIndexAndFindTrackNullPosition`) sets from the playback position. Until the script
    /// holds a position, the counter reads playback's through a `Position` link it is given here, so
    /// the dataflow reads it as any other bound counter.
    private static func fedByPlayback(_ node: AIMPNode, name: String) -> AIMPNode {
        guard name == "CounterPosition", node.properties["Bindings"] == nil else { return node }
        let link = AIMPNode.element("link", ["Source": "prvPlayerState", "SourcePin": "TrackPosition", "TargetPin": "Position"])
        let properties = node.children.first { $0.tag == "properties" }?.children ?? []
        return AIMPNode(tag: node.tag, attributes: node.attributes,
                        children: node.children.filter { $0.tag != "properties" } + [AIMPNode.propertyList(properties + [AIMPNode.bindings(link)])],
                        text: node.text)
    }

    /// A `SizingHitTestAreaWidth` as a band a drag sizes from: a positive width; `inf` and `nan`,
    /// which `Double` reads and no width is, are none (an endless band sized the window from every
    /// press, its keys out of reach). A finite band wider than the form is the skin's, as written.
    static func sizingEdge(_ width: Double) -> Double? { width.isFinite && width > 0 ? width : nil }

    /// Each form's `InitialSize`, from its `Schema.xml` entry (Pandemic's and Red Bias's 920×640; a
    /// side given as 0 the natural one), the main form's as "".
    private static func initialSizes(_ schema: AIMPNode?) -> [String: CGSize] {
        let sizes = (schema?.child("forms")?.children("form") ?? []).compactMap { form in
            form["name"].flatMap { name in
                AIMPNode.size(form.properties["InitialSize"]?.reference).map { (name == AIMPFormRole.mainForm ? "" : name, $0) }
            }
        }
        return Dictionary(sizes, uniquingKeysWith: { first, _ in first })
    }

    /// Each sizable form's sizing. The main form says how near its edges a drag sizes it on its
    /// root item (Vega AIO), or on `Schema.xml`'s entry (RealPlayer 11); a skin's playlist and
    /// library windows on their `Schema.xml` entry.
    ///
    /// The deck's other windows are decided one by one, as `.wal` layouts and `.wmz` views are: a
    /// band alone does not make one sizable (Gilly gives every form of its schema one, its tray and
    /// drop wheel too), the band and a `SizeMaximal` on its root item do, unless that item locks both
    /// sides. Its limits are then the skin's: AIMP 5.40 sizes Gilly Matt&Glossy's `VIS` (root
    /// `SizeMaximal=600,500`) both ways and stops its width at 600. A side the root item locks keeps
    /// its natural size. Without a maximum it keeps its size: the photo-real decks' speakers and
    /// amplifiers, one picture each.
    ///
    /// A window with a page that locks both sides, and one with a visualization screen that locks neither, is
    /// sizable by its band alone on the pages that do not lock it, up to what they hold (`Sizing.pagesLock`): AIMP 5.40 sizes ZiX v3.6's
    /// equalizer window on its Visualization page, to 670 wide, and not on its other two.
    ///
    /// The Mini Player is sizable by its band alone, less the sides its root item or its start page
    /// locks: AIMP 5.40 sizes Analogue's and AimpModern's across (239 to 539, 596 to 746) and not
    /// down, which their start pages lock; the photo-real decks' trays lock both sides (#1161).
    private static func sizing(main: AIMPNode, companions: [AIMPSkin.Companion], forms: [String: AIMPNode],
                               schema: AIMPNode?) -> [String: Sizing] {
        let entries = schema?.child("forms")?.children("form") ?? []
        func entry(_ name: String) -> AIMPNode? { entries.first { $0["name"] == name } }
        func number(_ node: AIMPNode?, _ name: String) -> Double? {
            node?.number(name).flatMap(Self.sizingEdge)
        }
        func made(_ edge: Double?) -> Sizing? { edge.map { Sizing(edge: CGFloat($0)) } }
        /// A window's sizing: its band, its maximum, and the sides `lockItems` lock (`AllowResizeByWidth`
        /// and `AllowResizeByHeight` "False"); nil where both sides are locked.
        func sized(_ name: String, lockItems: [AIMPNode], maximum: CGSize?) -> Sizing? {
            func locks(_ side: String) -> Bool { lockItems.contains { $0.properties[side]?.reference == "False" } }
            var sizing = made(number(entry(name), "SizingHitTestAreaWidth"))
            sizing?.maximum = maximum
            sizing?.locksWidth = locks("AllowResizeByWidth")
            sizing?.locksHeight = locks("AllowResizeByHeight")
            return sizing.flatMap { $0.locksWidth && $0.locksHeight ? nil : $0 }
        }
        /// A deck window's own sizing, from its root item: nil where the skin does not say it grows.
        func declared(_ name: String) -> Sizing? {
            guard let root = forms[name]?.descendants().first(where: { $0.tag == "item" }) else { return nil }
            if let maximum = AIMPNode.size(root.properties["SizeMaximal"]?.reference), maximum.width > 0 || maximum.height > 0 {
                return sized(name, lockItems: [root], maximum: maximum)
            }
            guard forms[name]?.descendants().contains(where: pagesLock) == true else { return nil }
            var sizing = sized(name, lockItems: [root], maximum: nil)
            sizing?.pagesLock = true
            return sizing
        }
        /// Whether `node` is a tabbed group with a named page that locks both sides, and one with a
        /// visualization screen that locks neither.
        func pagesLock(_ node: AIMPNode) -> Bool {
            guard node.tag == "item", AIMPSkinItem.Layout(node, parentIsRow: true).isTabbedGroup else { return false }
            let pages = (node.child("items")?.children("item") ?? []).filter { $0["name"] != nil }
            func locks(_ page: AIMPNode) -> Int {
                ["AllowResizeByWidth", "AllowResizeByHeight"].filter { page.properties[$0]?.reference == "False" }.count
            }
            return pages.contains { locks($0) == 2 } && pages.contains { page in
                locks(page) == 0 && page.descendants().contains { $0["class"] == "VisualDisplay" }
            }
        }
        /// The only `laClient` item shown in `node`.
        func soleClient(_ node: AIMPNode) -> AIMPNode? {
            let clients = (node.child("items")?.children("item") ?? []).filter {
                let laid = AIMPSkinItem.Layout($0, parentIsRow: true)
                return laid.savedShown && laid.dock == .client
            }
            return clients.count == 1 ? clients[0] : nil
        }
        func miniPlayer(_ name: String) -> Sizing? {
            guard let root = forms[name]?.descendants().first(where: { $0.tag == "item" }) else { return nil }
            // The one item that fills `node`: a tabbed group's start page, else its only `laClient` item shown.
            func filling(_ node: AIMPNode) -> AIMPNode? {
                let children = (node.child("items")?.children("item") ?? []).map { (node: $0, laid: AIMPSkinItem.Layout($0, parentIsRow: true)) }
                // Only a named group has a start page: an unnamed one shows every shown child (`AIMPSkinAlignment.participants`).
                if AIMPSkinItem.Layout(node, parentIsRow: true).isTabbedGroup, node["name"] != nil {
                    // Only named pages are tabs, as the tab index counts them (`initialPages`).
                    let pages = children.filter { $0.node["name"] != nil }
                    return (pages.first { $0.laid.savedShown } ?? pages.first)?.node
                }
                return soleClient(node)
            }
            // Any of them locks the window: M5's height lock is on an item three levels under its start page (#1384).
            let items = Array(sequence(first: root, next: filling))
            return sized(name, lockItems: items, maximum: AIMPNode.size(root.properties["SizeMaximal"]?.reference))
        }
        var sizing: [String: Sizing] = [:]
        let root = main.descendants().first { $0.tag == "item" }
        let mainEntry = entry(AIMPFormRole.mainForm)
        // The root item's value is read as written: one that is not a number reads no sizing.
        let rootEdge = root?.properties["SizingHitTestAreaWidth"]?.reference ?? mainEntry?.properties["SizingHitTestAreaWidth"]?.reference
        sizing[""] = made(rootEdge.flatMap(Double.init).flatMap(Self.sizingEdge))
        // A deck of nothing but side panels, one locking its height, keeps its own: AIMP 5.40 sizes LP, a 300-px
        // cover beside its playlist, by its right edge and not its bottom (#1382).
        let panels = (root?.child("items")?.children("item") ?? []).map { AIMPSkinItem.Layout($0, parentIsRow: true) }
        sizing[""]?.locksHeight = panels.allSatisfy { $0.dock == .left || $0.dock == .right } && panels.contains(where: \.fixedHeight)
        // One item filling the deck and locking both sides holds the window: AIMP 5.40 moves CYBERWAVE and Nexus by
        // their edges, never sizes them. Kept with both locks, not nil as `sized` gives: a nil root sizing skips
        // the window's fitting (`AIMPSkinWindowMeasure.fittedSize`).
        let panelsLock = sizing[""]?.locksHeight ?? false
        let client = root.flatMap(soleClient).map { AIMPSkinItem.Layout($0, parentIsRow: true) }
        let holds = (client?.fixedWidth ?? false) && (client?.fixedHeight ?? false)
        sizing[""]?.locksWidth = holds
        sizing[""]?.locksHeight = panelsLock || holds
        for companion in companions {
            switch AIMPFormRole(companion.name) {
            case .miniPlayer: sizing[companion.name] = miniPlayer(companion.name)
            default: sizing[companion.name] = companion.role == .other ? declared(companion.name) : made(number(entry(companion.name), "SizingHitTestAreaWidth"))
            }
        }
        return sizing
    }
}

extension AIMPSkinIndex.Provider {
    init(_ node: AIMPNode, names: AIMPSkinIndex.Names) {
        let props = node.properties
        kind = AIMPProviderClass(node["class"])
        bindings = AIMPSkinBindings(node, names: names)
        script = props["Script"]?["value"]
        expression = props["Expression"]?["value"]
        template = props["Expression"]?.reference
        interval = Double(props["Interval"]?["value"] ?? "")
        module = props["Module"]?["value"].flatMap { Int($0) }
        positionDefault = props["PositionDefault"]?["value"].flatMap { Int($0) } ?? 0
    }
}
