import AppKit

/// The MCP Server switch and the Model Analysis Index, in the app menu (nullPlayer ▸) only. The MCP server is its own concern
/// (`skills/mcp-server`); the menu only shows and flips it, so the builder file stays about menus.
extension ContextMenuBuilder {
    static let mcpServerItemTitle = "MCP Server"

    /// The MCP Server switch, ticked while it runs.
    static func mcpServerItem() -> NSMenuItem {
        let item = NSMenuItem(title: mcpServerItemTitle, action: #selector(MenuActions.toggleMCPServer), keyEquivalent: "")
        item.target = MenuActions.shared
        item.state = MainActor.assumeIsolated { MCPServer.shared.isRunning } ? .on : .off
        return item
    }
}

extension ContextMenuBuilder {
    /// Model Analysis Index ▸ its status, Sync Now, and a checkbox per library: which of them
    /// AI clients can see. Shared libraries (a friend's Plex) start unticked.
    static func analysisIndexItem() -> NSMenuItem {
        let root = NSMenuItem(title: "Model Analysis Index", action: nil, keyEquivalent: "")
        let menu = NSMenu()
        let store = AnalysisIndexStore.shared
        let (syncing, libraries) = MainActor.assumeIsolated {
            store.open()
            return (AnalysisIndexSync.running != nil, store.libraries())
        }
        let status: String
        if syncing {
            status = "Syncing…"
        } else if let synced = store.lastSynced() {
            let items = libraries.filter(\.enabled).reduce(0) { $0 + $1.itemCount }
            status = "\(items.formatted()) items · synced \(RelativeDateTimeFormatter().localizedString(for: synced, relativeTo: Date()))"
        } else {
            status = "Not synced yet"
        }
        menu.addItem(NSMenuItem(title: status, action: nil, keyEquivalent: ""))
        let sync = NSMenuItem(title: "Sync Now", action: syncing ? nil : #selector(MenuActions.syncAnalysisIndex), keyEquivalent: "")
        sync.target = MenuActions.shared
        menu.addItem(sync)
        if !libraries.isEmpty { menu.addItem(.separator()) }
        for library in libraries {
            let item = NSMenuItem(title: library.label + (library.owned ? "" : " (shared)"),
                                  action: #selector(MenuActions.toggleAnalysisLibrary(_:)), keyEquivalent: "")
            item.target = MenuActions.shared
            item.representedObject = library.ref
            item.state = library.enabled ? .on : .off
            menu.addItem(item)
        }
        root.submenu = menu
        return root
    }
}

extension MenuActions {
    @objc func syncAnalysisIndex() {
        MainActor.assumeIsolated { AnalysisIndexSync.start(force: true) }
    }

    /// Ticking a library syncs it; unticking drops its rows, off the main thread.
    @objc func toggleAnalysisLibrary(_ sender: NSMenuItem) {
        guard let ref = sender.representedObject as? String else { return }
        MainActor.assumeIsolated {
            let enable = sender.state != .on
            try? AnalysisIndexStore.shared.setEnabled(enable, ref: ref)
            if enable { AnalysisIndexSync.start(force: true, only: [ref]) } else { AnalysisIndexSync.drop(ref: ref) }
        }
    }

    @objc func toggleMCPServer() {
        MainActor.assumeIsolated {
            let server = MCPServer.shared
            MCPServer.isEnabledPreference = !server.isRunning
            server.isRunning ? server.stop() : server.start()
        }
    }
}
