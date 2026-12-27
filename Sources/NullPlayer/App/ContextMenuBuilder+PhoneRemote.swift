import AppKit

/// Phone Remote ▸ in the app menu (nullPlayer ▸) only, beside the MCP Server: the other way in from outside.
extension ContextMenuBuilder {
    static func phoneRemoteItem() -> NSMenuItem {
        let (allowed, running) = MainActor.assumeIsolated {
            (PhoneRemoteServer.shared.isAllowed, PhoneRemoteServer.shared.isRunning)
        }
        let menu = NSMenu()
        menu.autoenablesItems = false
        func add(_ title: String, _ action: Selector?, enabled: Bool = true) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = MenuActions.shared
            item.isEnabled = enabled
            menu.addItem(item)
            return item
        }
        add("Allow Phone Remote", #selector(MenuActions.togglePhoneRemote)).state = allowed ? .on : .off
        if allowed, !running {
            let port = MainActor.assumeIsolated { PhoneRemoteServer.port }
            _ = add("Not running: port \(port) may be in use", nil, enabled: false)
        }
        _ = add("Show QR Code…", #selector(MenuActions.showPhoneRemoteCode), enabled: running)
        menu.addItem(.separator())
        _ = add("Unpair All Phones", #selector(MenuActions.unpairPhones))

        let root = NSMenuItem(title: "Phone Remote", action: nil, keyEquivalent: "")
        root.submenu = menu
        return root
    }
}

extension MenuActions {
    /// Switching it on shows the code, since a phone needs it next.
    @objc func togglePhoneRemote() {
        MainActor.assumeIsolated {
            let server = PhoneRemoteServer.shared
            if server.isAllowed {
                server.isAllowed = false
                server.stop()
                PhoneRemotePairingWindow.close()
                return
            }
            server.isAllowed = true
            let change = server.switchChanges
            Task { @MainActor in
                do {
                    try await server.start()
                    // It can be switched off again while it starts. Then there is no code to show, and nothing failed.
                    if server.switchChanges == change { PhoneRemotePairingWindow.show() }
                } catch {
                    // Switched off and on again, the switch is the next start's to clear.
                    guard server.switchChanges == change else { return }
                    server.isAllowed = false
                    let alert = NSAlert()
                    alert.messageText = "Phone Remote couldn't start"
                    alert.informativeText = "Another app may be using port \(PhoneRemoteServer.port)."
                    alert.runModal()
                }
            }
        }
    }

    @objc func showPhoneRemoteCode() {
        MainActor.assumeIsolated { PhoneRemotePairingWindow.show() }
    }

    /// Every paired phone is refused from its next request. The new code shows, if phones can still connect.
    @objc func unpairPhones() {
        MainActor.assumeIsolated {
            PhoneRemoteServer.renewPairingKey()
            if PhoneRemoteServer.shared.isRunning { PhoneRemotePairingWindow.show() }
        }
    }
}
