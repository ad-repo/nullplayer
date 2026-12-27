import AppKit

/// Phone Remote ▸ in the app menu (nullPlayer ▸) only, beside the MCP Server: the other way in from outside.
extension ContextMenuBuilder {
    static func phoneRemoteItem() -> NSMenuItem {
        let running = MainActor.assumeIsolated { PhoneRemoteServer.shared.isRunning }
        let menu = NSMenu()
        menu.autoenablesItems = false
        func add(_ title: String, _ action: Selector, enabled: Bool = true) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = MenuActions.shared
            item.isEnabled = enabled
            menu.addItem(item)
            return item
        }
        add("Allow Phone Remote", #selector(MenuActions.togglePhoneRemote)).state = running ? .on : .off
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
            if server.isRunning {
                UserDefaults.standard.set(false, forKey: PhoneRemoteServer.enabledKey)
                server.stop()
                PhoneRemotePairingWindow.close()
                return
            }
            Task { @MainActor in
                do {
                    try await server.start()
                    UserDefaults.standard.set(true, forKey: PhoneRemoteServer.enabledKey)
                    PhoneRemotePairingWindow.show()
                } catch {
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
