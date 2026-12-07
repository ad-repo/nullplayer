import AppKit

/// The MCP Server switch, in the Options menu and the app menu. The MCP server is its own concern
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

extension MenuActions {
    @objc func toggleMCPServer() {
        MainActor.assumeIsolated {
            let server = MCPServer.shared
            MCPServer.isEnabledPreference = !server.isRunning
            server.isRunning ? server.stop() : server.start()
        }
    }
}
