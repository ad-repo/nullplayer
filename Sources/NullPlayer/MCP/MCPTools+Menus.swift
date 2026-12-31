import AppKit

/// window, skin, visualization, option: each lists and fires one of the app's own menus, so the
/// tools follow every skin family's rules (what a family hides, disables or routes elsewhere)
/// without restating them, and a new menu item reaches the model with no change here.
extension MCPTools {
    static var menus: [MCPTool] { [window, skin, visualization, option] }

    /// Each menu tool's menu, so a filter in one can point at matches in the others. The tool's
    /// name is set once, here.
    static let windowMenu = MCPMenu.Source(tool: "window", all: {
        WindowToggleItem.isWindowToggle($0.item) && $0.item.action != #selector(MenuActions.toggleMainWindow)
    }) { ContextMenuBuilder.buildMenuBarWindowsMenu() }
    static let skinMenu = MCPMenu.Source(tool: "skin", settle: MCPSkinLoad.settle) { ContextMenuBuilder.buildMenuBarUIMenu() }
    static let visualizationMenu = MCPMenu.Source(tool: "visualization") { ContextMenuBuilder.buildMenuBarVisualsMenu() }
    static let optionMenu = MCPMenu.Source(tool: "option") { ContextMenuBuilder.buildOptionsMenu() }
    static let menuSources = [windowMenu, skinMenu, visualizationMenu, optionMenu]

    static let window = MCPMenu.tool(
        menu: windowMenu,
        description: "Show or hide a window (playlist, equalizer...); name \"all\" is every one but main. ✓ = shown. Example: window {name:\"playlist\", show:true}",
        noun: "window", toggle: "show")

    static let skin = MCPMenu.tool(
        menu: skinMenu,
        description: "Families: Classic, Modern, Original, Media Player, Audion, Sonique, AIMP, Plexamp, cPro-Cube (a skin per face). filter finds. Example: skin {name:\"cpro cube\"}",
        noun: "skin", toggle: nil)

    static let visualization = MCPMenu.tool(
        menu: visualizationMenu,
        description: "Pick a visualization, engine or preset for any window. No arguments lists choices, ✓ = current. Example: visualization {name:\"Milkdrop\"}",
        noun: "visualization choice", toggle: nil)

    static let option = MCPMenu.tool(
        menu: optionMenu,
        description: "Playback options: gapless, crossfade, normalization and more. No arguments lists them, ✓ = on. Example: option {name:\"gapless\", on:true}",
        noun: "option", toggle: "on")
}

/// Reads and fires an app menu for a tool.
enum MCPMenu {
    struct Entry {
        let path: String
        let item: NSMenuItem
        /// Ticked and on the live branch: under the ticked submenu wherever siblings have one (the
        /// Skins menu ticks the family on screen; each family also ticks its own remembered skin).
        let isCurrent: Bool
    }

    /// Items a model can never reach: its own server switch.
    static let excludedTitles: Set<String> = [ContextMenuBuilder.mcpServerItemTitle]

    /// Actions that open a confirmation or a dialog, whatever their title says: "Recreate Windows
    /// (Debug)" has no ellipsis.
    #if DEBUG
    static let dialogSelectors: [Selector] = [#selector(MenuActions.recreateWindows)]
    #else
    static let dialogSelectors: [Selector] = []  // Recreate Windows exists only in debug builds.
    #endif

    /// The items that do something when chosen: titled, enabled, with an action and no custom
    /// view. An ellipsis in the title ("Custom… (1.10×)", "Play File…") means a dialog for a person,
    /// and those, plus `dialogSelectors`, are left out; a skin file's own name is never one (an
    /// Audion face is called "drop...").
    /// `includeDisabled` also lists the rows that are greyed out (a window shown behind a skin).
    @MainActor
    static func entries(_ menu: NSMenu, prefix: [String] = [], live: Bool = true, includeDisabled: Bool = false) -> [Entry] {
        menu.delegate?.menuNeedsUpdate?(menu)
        // Only a menu's top level picks a branch (the Skins menu's family on screen); deeper, a
        // ticked submenu means something else (the cube's face in front), and every face is live.
        // Window Toys' tick says only that one is on: the rows beside it are as live as ever.
        let picksABranch = prefix.isEmpty && menu.items.contains { $0.submenu != nil && $0.state == .on && $0.title != WindowToys.title }
        var result: [Entry] = []
        for item in menu.items where !item.isSeparatorItem && !item.isHidden {
            let title = item.title.trimmingCharacters(in: .whitespaces)
            guard !title.isEmpty else { continue }
            if let submenu = item.submenu {
                result += entries(submenu, prefix: prefix + [title], live: live && (!picksABranch || item.state == .on),
                                  includeDisabled: includeDisabled)
                continue
            }
            guard item.isEnabled || includeDisabled, item.view == nil,
                  !(title.contains("...") || title.contains("…")) || MCPSkinLoad.isSkinRow(item),
                  !excludedTitles.contains(title),
                  let action = item.action, !dialogSelectors.contains(action) else { continue }
            result.append(Entry(path: (prefix + [title]).joined(separator: " › "), item: item,
                                isCurrent: live && item.state == .on))
        }
        return result
    }

    /// "Also: skin {filter:"cube"} has 526 rows." for the other menu tools whose rows contain
    /// `text`, so a model looking in the wrong menu is sent to the right one.
    @MainActor
    static func elsewhere(_ text: String?, besides tool: String) -> String {
        guard let text, case let wanted = MCPMatch.normalize(text), !wanted.isEmpty,
              !["current", "checked", "selected", "active", "on"].contains(wanted) else { return "" }
        let hits = MCPTools.menuSources.filter { $0.tool != tool }.compactMap { other -> String? in
            let count = entries(other.menu()).filter { MCPMatch.normalize($0.path).contains(wanted) }.count
            return count == 0 ? nil : "\(other.tool) {filter:\"\(text)\"} has \(count) rows"
        }
        return hits.isEmpty ? "" : "\nAlso: " + hits.joined(separator: "; ") + "."
    }

    /// The entry a loosely typed name means: the best score against either the whole path or the
    /// item's own title, so "playlist" and "Windows › Playlist Editor" both land.
    @MainActor
    static func match(_ name: String, in entries: [Entry]) -> Entry? {
        let scored = entries.map { entry -> (Entry, Double) in
            let leaf = entry.path.components(separatedBy: " › ").last ?? entry.path
            return (entry, max(MCPMatch.score(name, entry.path), MCPMatch.score(name, leaf)))
        }
        guard let top = scored.max(by: { $0.1 < $1.1 }), top.1 >= 0.75 else { return nil }
        return top.0
    }

    @MainActor
    static func label(_ entry: Entry) -> String {
        entry.item.state == .on ? "✓ \(entry.path)" : entry.path
    }

    /// Skin and window changes land on the next turns of the main loop.
    @MainActor
    static func settleMainLoop() async {
        try? await Task.sleep(nanoseconds: 300_000_000)
    }

    /// One menu a tool can read: the tool's name, how to build the menu afresh, what a pick waits
    /// for before it answers (`settle`, `settleMainLoop` when not given), and the rows
    /// `name:"all"` sets at once (`all`; nil when the tool has no such group).
    struct Source {
        let tool: String
        let menu: @MainActor () -> NSMenu
        let settle: @MainActor (Entry) async throws -> String
        let all: (@MainActor (Entry) -> Bool)?

        init(tool: String, settle: (@MainActor (Entry) async throws -> String)? = nil,
             all: (@MainActor (Entry) -> Bool)? = nil, menu: @escaping @MainActor () -> NSMenu) {
            self.tool = tool
            self.menu = menu
            self.all = all
            self.settle = settle ?? { _ in
                await MCPMenu.settleMainLoop()
                return ""
            }
        }
    }

    /// A tool over one menu. No `name` lists it. A `name` or `ref` fires the closest item; with
    /// `toggle` (a boolean parameter) it fires only when the item's ✓ differs from what was asked.
    static func tool(menu source: Source, description: String, noun: String, toggle: String?) -> MCPTool {
        let name = source.tool
        let menu = source.menu
        let settle = source.settle
        let group = source.all
        var params: [MCPTool.Param] = [
            .init(name: "name", kind: .string, description: "The \(noun), loosely spelled, a ref, or \"random\" (one of filter's rows)"),
            .init(name: "filter", kind: .string, description: "List only rows containing this, or \"current\" for the ✓ ones; changes nothing"),
            .init(name: "offset", kind: .number, description: "First row to list"),
            .init(name: "limit", kind: .number, description: "Rows to list, default 10"),
        ]
        if let toggle {
            params.insert(.init(name: toggle, kind: .boolean, description: "true or false; omit to flip"), at: 1)
        }
        return MCPTool(name: name, description: description, params: params) { args in
            // One walk: the greyed rows too, and `all` the enabled ones.
            let named = entries(menu(), includeDisabled: true)
            let all = named.filter { $0.item.isEnabled }
            let rows = filtered(all, by: args.string("filter"))
            guard let typed = args.string("name") ?? args.string("ref") else {
                let list = try MCPRefs.list(rows.map { (label($0), MCPRefTarget.menuItem($0.path)) }, args: args,
                                            empty: "No \(noun) choices\(args.string("filter").map { " matching \"\($0)\"" } ?? " right now").")
                return list + elsewhere(args.string("filter"), besides: name)
            }
            if let group, let toggle, ["all", "every", "everything"].contains(MCPMatch.normalize(typed)) {
                guard let want = try args.bool(toggle) else {
                    throw MCPToolError("Say \(toggle):true or \(toggle):false with name \"all\".")
                }
                return try await setAll(group, to: want, menu: menu, settle: settle)
            }
            if ["random", "any", "surprise me", "shuffle"].contains(MCPMatch.normalize(typed)) {
                // A list of choices (a letter's skins, a face's skins, an engine's presets), never a
                // short setting group such as cPro-Cube › Size.
                // A letter group ("A", "B"…) is display only: a face's skins are one pool, not one per letter.
                let groups = Dictionary(grouping: rows) { entry -> String in
                    entry.path.components(separatedBy: " › ").dropLast().filter { $0.count != 1 }.joined(separator: " › ")
                }
                // In a group that lists skins only a skin is a choice, never a command beside them (Remove from Favorites).
                let choices = groups.values.filter { $0.count >= 8 }.flatMap { group in
                    let skins = group.filter { MCPSkinLoad.isSkinRow($0.item) }
                    return skins.isEmpty ? group : skins
                }
                guard let entry = choices.filter({ $0.item.state != .on }).randomElement() else {
                    throw MCPToolError("Nothing to pick at random\(args.string("filter").map { " among rows matching \"\($0)\"" } ?? ""). Pass a filter such as \"Face 2\".")
                }
                return try await fire(entry, menu: menu, settle: settle)
            }
            var wanted = typed
            var listedRef: Int?
            if let ref = Int(typed.trimmingCharacters(in: CharacterSet(charactersIn: "# "))) {
                guard case .menuItem(let path) = try MCPRefs.target(ref).target else {
                    throw MCPToolError("#\(ref) is not a \(noun). Call \(name) {} to list them.")
                }
                wanted = path
                listedRef = ref
            }
            // A ref names the row listed, so it must still be that row: a fuzzy match could fire another
            // (a grouping change moves a row's path). Rejected before anything is fired.
            if let listedRef, !all.contains(where: { $0.path == wanted }) {
                throw MCPToolError("#\(listedRef) (\(wanted)) is no longer in the \(noun) list. Call \(name) {} to list them again.")
            }
            // A name means the same row whether or not it is greyed: a skin that draws a window in place greys its
            // row while it shows, and the enabled rows alone would answer with another (Equalizer Studio for "eq").
            guard let entry = named.first(where: { $0.path == wanted }) ?? match(wanted, in: named) else {
                let near = MCPMatch.suggestions(wanted, in: all.map(\.path))
                throw MCPToolError("No \(noun) \"\(typed)\"." + (near.isEmpty ? " Call \(name) {} to list them." : " Did you mean: \(near.joined(separator: "; "))?")
                                   + elsewhere(typed, besides: name))
            }
            if let toggle, let want = try args.bool(toggle), (entry.item.state == .on) == want {
                return "\(entry.path) is already \(want ? "on" : "off")."
            }
            guard entry.item.isEnabled else {
                throw MCPToolError("\(entry.path) is greyed out in the app's menu right now, so it can't be changed.")
            }
            return try await fire(entry, menu: menu, settle: settle)
        }
    }

    /// Fires every enabled row of `group` whose ✓ differs from `want`, one at a time on a fresh
    /// menu, since one change can move another (a docked window closing with its neighbour). A row
    /// is fired at most once, so one that never changes cannot hold the loop.
    @MainActor
    static func setAll(_ group: @MainActor (Entry) -> Bool, to want: Bool, menu: @MainActor () -> NSMenu,
                       settle: @MainActor (Entry) async throws -> String) async throws -> String {
        var fired: [String] = []
        while let entry = entries(menu()).first(where: {
            group($0) && ($0.item.state == .on) != want && !fired.contains($0.path)
        }) {
            _ = try await fire(entry, menu: menu, settle: settle)
            fired.append(entry.path)
        }
        // A fired row can still be in the wrong state: it never changed, or it is greyed out while its
        // window is open (a skin-drawn surface). The reply names only the rows that did change.
        let unchanged = entries(menu(), includeDisabled: true).filter {
            group($0) && ($0.item.state == .on) != want
        }.map(\.path)
        let changed = fired.filter { !unchanged.contains($0) }
        if changed.isEmpty && unchanged.isEmpty { return "Nothing to change." }
        var reply = changed.isEmpty ? "Nothing changed." : "Done: \(want ? "showed" : "hid") \(changed.joined(separator: ", "))."
        if !unchanged.isEmpty { reply += " Not changed: \(unchanged.joined(separator: ", "))." }
        return reply
    }

    /// The rows whose path contains `filter`; "current" (or ✓) for the live ticked ones.
    @MainActor
    static func filtered(_ all: [Entry], by filter: String?) -> [Entry] {
        guard let filter else { return all }
        let wanted = MCPMatch.normalize(filter)
        if filter.contains("✓") || ["current", "checked", "selected", "active", "on"].contains(wanted) {
            return all.filter(\.isCurrent)
        }
        return wanted.isEmpty ? all : all.filter { MCPMatch.normalize($0.path).contains(wanted) }
    }

    @MainActor
    static func fire(_ entry: Entry, menu: @MainActor () -> NSMenu,
                     settle: @MainActor (Entry) async throws -> String) async throws -> String {
        let entry = try MCPSkinLoad.stepped(entry)
        NSApp.sendAction(entry.item.action!, to: entry.item.target, from: entry.item)
        let settled = try await settle(entry)
        // A row can grey out as it turns on: a window the skin draws in place.
        let after = entries(menu(), includeDisabled: true).first { $0.path == entry.path }
        return "Done: \(entry.path)" + (after.map { $0.item.state == .on ? " ✓" : "" } ?? "") + settled
    }
}
